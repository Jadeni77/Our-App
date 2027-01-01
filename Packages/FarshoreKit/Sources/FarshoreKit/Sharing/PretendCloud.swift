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
        /// How somebody else gets at it, what whoever keeps it calls themselves, and who has come. Each time that somebody does is another one.
        var link: String?, host = "", guests: [String: Int] = [:], visits = 0
    }
    /// One for each place. The one without a name is there from the beginning, for whoever wants nothing but a cloud.
    private let shelves = OSAllocatedUnfairLock(initialState: ["": Shelf()])
    /// In a file, two simulators get at the same one.
    private let file: URL?
    /// How many it tells of at a time.
    let page: Int

    init(at file: URL? = nil, page: Int = 200) { (self.file, self.page) = (file, page) }

    func with<Result: Sendable>(_ body: @Sendable (inout Shelf) throws -> Result) rethrows -> Result { try all { try body(&$0["", default: Shelf()]) } }

    /// One after another, whoever it is that asks.
    func all<Result: Sendable>(_ body: @Sendable (inout [String: Shelf]) throws -> Result) rethrows -> Result {
        try shelves.withLock { shelves in
            guard let file else { return try body(&shelves) }
            let lock = open(file.path + ".lock", O_CREAT | O_RDWR, 0o644)
            flock(lock, LOCK_EX)
            defer { flock(lock, LOCK_UN); close(lock) }
            var there = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Shelf].self, from: $0) } ?? ["": Shelf()]
            let result = try body(&there)
            try? JSONEncoder().encode(there).write(to: file, options: .atomic)
            return result
        }
    }

    /// It can be on the way there, or on the way back.
    enum Moment: Sendable { case before, after }
    enum Call: CaseIterable, Sendable { case me, news, put, makeRoom, open, look, accept, close }

    static func name(of place: Place, for name: String) -> String { (place.owner ?? name) + "/" + place.zone }
}

/// One phone's way to it.
struct PretendCloud: Cloud {
    let server: PretendServer, name: String
    var place: Place?
    /// What goes wrong this time, if anything. When an answer is lost everything has been done all the same.
    var trouble: @Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble? = { _, _ in nil }
    /// Those are refused, for no reason that anybody is told.
    var refuses: @Sendable (Parcel) -> Bool = { _ in false }
    /// How long it takes to get there.
    var wait: @Sendable () async throws -> Void = { await Task.yield() }

    private func through<Result: Sendable>(_ call: PretendServer.Call, _ body: @Sendable (inout PretendServer.Shelf) throws -> Result) async throws -> Result {
        try await wait()
        if let trouble = trouble(call, .before) { throw trouble }
        let result = try server.all { shelves in
            let key = place.map { PretendServer.name(of: $0, for: name) } ?? ""
            guard call != .me else { return try body(&shelves["", default: .init()]) }
            guard let shelf = shelves[key], !shelf.isGone, place?.owner == nil || shelf.link != nil && shelf.guests[name] != nil else { throw CloudTrouble.gone }
            return try body(&shelves[key]!)
        }
        if let trouble = trouble(call, .after) { throw trouble }
        return result
    }

    func me() async throws -> String { try await through(.me) { _ in name } }

    func news(since bookmark: Data?) async throws -> CloudNews {
        try await through(.news) { shelf in
            let visit = place?.owner == nil ? 0 : shelf.guests[name]!, mark = bookmark.map { String(decoding: $0, as: UTF8.self).split(separator: " ").compactMap { Int($0) } } ?? [shelf.forgot, visit, 0]
            guard mark.count == 3, mark[0] == shelf.forgot else { throw CloudTrouble.forgotten }
            // What it says to somebody who was there before and has left in between is written nowhere. So it says the worst that it could: that there is nothing new.
            if mark[1] != visit { return CloudNews(parcels: [], bookmark: bookmark!, isMore: false) }
            let since = mark[2]
            let new = shelf.kept.filter { $0.value.version > since }.sorted { $0.value.version < $1.value.version }, told = new.prefix(server.page)
            return CloudNews(parcels: told.map { (Parcel(id: UUID(uuidString: $0.key)!, kind: $0.value.kind, format: $0.value.format, body: $0.value.body), Self.version($0.value.version)) },
                             bookmark: Data("\(shelf.forgot) \(visit) \(told.count < new.count ? told.last!.value.version : shelf.changes)".utf8), isMore: told.count < new.count)
        }
    }

    func put(_ changes: [CloudChange]) async throws -> [UUID: CloudAnswer] {
        try await through(.put) { shelf in
            var answers: [UUID: CloudAnswer] = [:]
            for change in changes {
                let parcel = change.parcel, key = parcel.id.uuidString
                if refuses(parcel) { answers[parcel.id] = .refused("?"); continue }
                if let there = shelf.kept[key], change.version != Self.version(there.version) {
                    answers[parcel.id] = .other(Parcel(id: parcel.id, kind: there.kind, format: there.format, body: there.body), Self.version(there.version))
                    continue
                }
                // Of something that is not there any more nobody can have another version.
                if shelf.kept[key] == nil, change.version != nil { answers[parcel.id] = .refused("it is not there"); continue }
                shelf.changes += 1
                shelf.kept[key] = .init(kind: parcel.kind, format: parcel.format, body: parcel.body, version: shelf.changes)
                answers[parcel.id] = .kept(Self.version(shelf.changes))
            }
            return answers
        }
    }

    private static func version(_ n: Int) -> CloudVersion { CloudVersion(data: Data(String(n).utf8)) }
}

/// What one phone can do there with whole islands.
struct PretendAccount: CloudAccount {
    let server: PretendServer, name: String
    var trouble: @Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble? = { _, _ in nil }
    var refuses: @Sendable (Parcel) -> Bool = { _ in false }
    var wait: @Sendable () async throws -> Void = { await Task.yield() }

    /// What a script has instead of iCloud: see `Stage`.
    static func staged() -> PretendAccount? {
        guard let file = UserDefaults.standard.string(forKey: "cloud") else { return nil }
        let troubles: [String: CloudTrouble] = ["offline": .offline, "busy": .busy(30), "noAccount": .noAccount, "otherAccount": .otherAccount, "full": .full]
        return PretendAccount(server: PretendServer(at: URL(fileURLWithPath: file)), name: UserDefaults.standard.string(forKey: "me") ?? "_me",
                              trouble: { _, moment in moment == .before ? Stage.current?.word("trouble").flatMap { troubles[$0] } : nil },
                              wait: { try await Task.sleep(for: .seconds(Stage.current?["slow"] ?? 0)) })
    }

    func cloud(at place: Place) -> any Cloud { PretendCloud(server: server, name: name, place: place, trouble: trouble, refuses: refuses, wait: wait) }

    private func through<Result: Sendable>(_ call: PretendServer.Call, _ body: @Sendable (inout [String: PretendServer.Shelf]) throws -> Result) async throws -> Result {
        try await wait()
        if let trouble = trouble(call, .before) { throw trouble }
        let result = try server.all(body)
        if let trouble = trouble(call, .after) { throw trouble }
        return result
    }

    func makeRoom(at place: Place) async throws {
        try await through(.makeRoom) { shelves in
            guard place.owner == nil else { throw CloudTrouble.gone }
            let key = PretendServer.name(of: place, for: name)
            if shelves[key] == nil { shelves[key] = .init() }
        }
    }

    func open(_ place: Place, as host: String) async throws -> URL {
        try await through(.open) { shelves in
            let key = PretendServer.name(of: place, for: name)
            guard var shelf = shelves[key], !shelf.isGone else { throw CloudTrouble.gone }
            shelf.link = shelf.link ?? "https://www.icloud.com/share/\(UUID().uuidString)"
            shelf.host = host
            shelves[key] = shelf
            return URL(string: shelf.link!)!
        }
    }

    func invitation(at link: URL) async throws -> Invitation {
        try await through(.look) { shelves in
            guard let (key, shelf) = shelves.first(where: { $0.value.link == link.absoluteString && !$0.value.isGone }) else { throw CloudTrouble.gone }
            let parts = key.split(separator: "/").map(String.init)
            return Invitation(place: Place(zone: parts[1], owner: parts[0] == name ? nil : parts[0]), link: link, host: shelf.host, isIn: parts[0] == name || shelf.guests[name] != nil, ticket: key)
        }
    }

    func accept(_ invitation: Invitation) async throws {
        try await through(.accept) { shelves in
            guard let key = invitation.ticket as? String, shelves[key]?.link == invitation.link.absoluteString else { throw CloudTrouble.gone }
            guard invitation.place.owner != nil, shelves[key]!.guests[name] == nil else { return }
            shelves[key]!.visits += 1
            shelves[key]!.guests[name] = shelves[key]!.visits
        }
    }

    func close(_ place: Place) async throws {
        try await through(.close) { shelves in
            let key = PretendServer.name(of: place, for: name)
            guard shelves[key]?.link != nil, shelves[key]?.isGone == false, place.owner == nil || shelves[key]!.guests[name] != nil else { throw CloudTrouble.gone }
            if place.owner == nil { shelves[key] = nil } else { shelves[key]!.guests[name] = nil }
        }
    }
}
#endif
