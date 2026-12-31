#if DEBUG
import Foundation
import os

/// Something that keeps an island as iCloud does, for tests and for two simulators beside each other, and that can go wrong in every way that iCloud can.
///
/// What is said of iCloud here is from Apple's documentation: every change has a version, whoever comes too late is told what is there, what has been changed twice is told once,
/// an answer can be lost, and it can forget how far somebody has read.
final class PretendServer: Sendable {
    struct Shelf: Codable {
        struct Kept: Codable { var kind: String, format: Int, body: Data, version: Int }
        var kept: [String: Kept] = [:]
        /// Goes up with every change. A version is the number that was next then.
        var changes = 0
        /// How often it has forgotten how far anybody has read. Nobody can go on from a bookmark that is from before that.
        var forgot = 0
        var isGone = false
    }
    private let shelf = OSAllocatedUnfairLock(initialState: Shelf())
    /// In a file, two simulators get at the same one.
    private let file: URL?
    /// How many it tells of at a time.
    let page: Int

    init(at file: URL? = nil, page: Int = 200) { (self.file, self.page) = (file, page) }

    /// One after another, whoever it is that asks.
    func with<Result: Sendable>(_ body: @Sendable (inout Shelf) throws -> Result) rethrows -> Result {
        try shelf.withLock { shelf in
            guard let file else { return try body(&shelf) }
            let lock = open(file.path + ".lock", O_CREAT | O_RDWR, 0o644)
            flock(lock, LOCK_EX)
            defer { flock(lock, LOCK_UN); close(lock) }
            var there = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Shelf.self, from: $0) } ?? Shelf()
            let result = try body(&there)
            try? JSONEncoder().encode(there).write(to: file, options: .atomic)
            return result
        }
    }

    /// It can be on the way there, or on the way back.
    enum Moment: Sendable { case before, after }
    enum Call: Sendable { case me, news, put }
}

/// One phone's way to it.
struct PretendCloud: Cloud {
    let server: PretendServer, name: String
    /// What goes wrong this time, if anything. When an answer is lost everything has been done all the same.
    var trouble: @Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble? = { _, _ in nil }
    /// Those are refused, for no reason that anybody is told.
    var refuses: @Sendable (Parcel) -> Bool = { _ in false }

    private func through<Result: Sendable>(_ call: PretendServer.Call, _ body: @Sendable (inout PretendServer.Shelf) throws -> Result) async throws -> Result {
        await Task.yield()
        if let trouble = trouble(call, .before) { throw trouble }
        let result = try server.with(body)
        if let trouble = trouble(call, .after) { throw trouble }
        return result
    }

    func me() async throws -> String { try await through(.me) { _ in name } }

    func news(since bookmark: Data?) async throws -> CloudNews {
        try await through(.news) { shelf in
            guard !shelf.isGone else { throw CloudTrouble.gone }
            let mark = bookmark.map { String(decoding: $0, as: UTF8.self).split(separator: " ").compactMap { Int($0) } } ?? [shelf.forgot, 0]
            guard mark.count == 2, mark[0] == shelf.forgot else { throw CloudTrouble.forgotten }
            let since = mark[1]
            let new = shelf.kept.filter { $0.value.version > since }.sorted { $0.value.version < $1.value.version }, told = new.prefix(server.page)
            return CloudNews(parcels: told.map { (Parcel(id: UUID(uuidString: $0.key)!, kind: $0.value.kind, format: $0.value.format, body: $0.value.body), Self.version($0.value.version)) },
                             bookmark: Data("\(shelf.forgot) \(told.count < new.count ? told.last!.value.version : shelf.changes)".utf8), isMore: told.count < new.count)
        }
    }

    func put(_ changes: [CloudChange]) async throws -> [UUID: CloudAnswer] {
        try await through(.put) { shelf in
            guard !shelf.isGone else { throw CloudTrouble.gone }
            var answers: [UUID: CloudAnswer] = [:]
            for change in changes {
                let parcel = change.parcel, key = parcel.id.uuidString
                if refuses(parcel) { answers[parcel.id] = .refused; continue }
                if let there = shelf.kept[key], change.version != Self.version(there.version) {
                    answers[parcel.id] = .other(Parcel(id: parcel.id, kind: there.kind, format: there.format, body: there.body), Self.version(there.version))
                    continue
                }
                shelf.changes += 1
                shelf.kept[key] = .init(kind: parcel.kind, format: parcel.format, body: parcel.body, version: shelf.changes)
                answers[parcel.id] = .kept(Self.version(shelf.changes))
            }
            return answers
        }
    }

    private static func version(_ n: Int) -> CloudVersion { CloudVersion(data: Data(String(n).utf8)) }
}
#endif
