import Foundation
import os

/// An island on this phone that somebody else has as well.
protocol SharedIsland: Sendable {
    /// Everything on it that both of them have.
    func shared() async throws -> [SharedRecord]
    /// It comes back once that is written down.
    func take(in news: [SharedRecord]) async throws
}

/// What whoever has this phone says of themselves.
struct Presence: Equatable, Sendable {
    var name: String, isHost: Bool
    /// Whether they are on the island, and when that was so.
    var isHere: Bool, at: Date
    /// Whether they do not want to be on it any more.
    var hasLeft = false
}

/// Keeps an island the same on this phone and in iCloud, and so on every phone that has it.
///
/// **It is one round after another,** and each is the same: what is new there comes here, and then what is not there yet goes there. A round that was broken off has done no
/// harm, wherever that was. The next one does the rest.
actor Exchange {
    private let cloud: any Cloud, worldID: UUID, island: any SharedIsland, file: URL
    private var notes: ExchangeNotes
    /// The version that is there of everything that was heard of since the game was opened, and that is part of the island here. Nothing else may be written over.
    private var versions: [UUID: CloudVersion] = [:]
    private var last: Task<Void, Never>?
    private static let log = Logger(subsystem: "FarshoreKit", category: "Exchange")

    /// So many at once, and as many seconds until somebody says again that they are still there.
    private static let portion = 200, again = 60.0

    /// - Parameters:
    ///   - place: where that cloud is. What was seen at another one says nothing about it.
    ///   - notes: where it keeps what it remembers.
    init(with cloud: any Cloud, at place: Place? = nil, worldID: UUID, island: any SharedIsland, notes file: URL) {
        (self.cloud, self.worldID, self.island, self.file) = (cloud, worldID, island, file)
        notes = (try? ExchangeNotes(at: file)) ?? ExchangeNotes()
        if notes.place != place {
            notes = ExchangeNotes()
            notes.place = place
        }
    }

    /// Whether everything that was there has been here at least once.
    var isComplete: Bool { notes.isComplete }
    /// Whether the other one has a newer version of the game, with things in it that this one cannot show.
    var isBehind: Bool { !notes.unread.isEmpty }
    /// Everybody but whoever has this phone, and whoever has left.
    var others: [SharedRecord.Member] { notes.members.filter { $0.key != notes.account && !$0.value.hasLeft }.values.sorted { $0.name < $1.name } }
    /// Whether there is anything here that is not there yet. What somebody has in their sack is nobody else's business, and neither is it a reason to ask iCloud.
    func isOwing() async throws -> Bool { try await !owed(besides: []).isEmpty }

    /// It is over. **Whatever is here now was still built for all of them,** also if it has not got there any more. Only what comes after that is not.
    func end() async {
        var next = notes
        for record in (try? await island.shared()) ?? [] { next.confirmed[record.id.uuidString] = try? record.packed().print }
        keep(next)
    }

    /// One round. If there is one already this one comes after it: what somebody has just built was maybe too late for that.
    ///
    /// It throws if anything did not get there, also if that was only one thing of many.
    func round(_ presence: Presence) async throws {
        let before = last
        let task = Task { [self] in
            await before?.value
            try await go(presence)
        }
        last = Task { _ = try? await task.value }
        try await task.value
    }

    private func go(_ presence: Presence) async throws {
        let me = try await cloud.me()
        guard notes.account == nil || notes.account == me else { throw CloudTrouble.otherAccount }
        notes.account = me
        // A newer version of the game may read what the last one could not. And if something is not here that has been, this is an older copy of the island.
        let here = Set(try await island.shared().map(\.id.uuidString))
        if notes.format != SharedRecord.format || !notes.confirmed.keys.allSatisfy({ here.contains($0) || notes.isMember($0, worldID) }) { startOver() }
        try await hear()
        try await tell(as: me, presence)
    }

    /// What is new there comes here.
    private func hear() async throws {
        var hasStartedOver = false
        while true {
            let news: CloudNews
            do { news = try await cloud.news(since: notes.bookmark) } catch CloudTrouble.forgotten where notes.bookmark != nil && !hasStartedOver {
                startOver()
                hasStartedOver = true
                continue
            }
            try await take(news.parcels) { notes in
                notes.bookmark = news.bookmark
                if !news.isMore { notes.isComplete = true }
            }
            if !news.isMore { return }
        }
    }

    /// Everything is read again. What was there may not be there any more, and iCloud takes no other version of something that it does not have.
    private func startOver() {
        notes.startOver()
        versions = [:]
    }

    /// Those are there. Whatever counts of them is on this phone as well from now on, and only then does it count as heard.
    /// - Parameter sent: if that is what came of sending something, those that are there now as they are here.
    private func take(_ parcels: [(parcel: Parcel, version: CloudVersion)], sent: Set<UUID>? = nil, and then: (inout ExchangeNotes) -> Void = { _ in }) async throws {
        var next = notes, seen: [UUID: CloudVersion] = [:], arrived: [SharedRecord] = []
        for (parcel, version) in parcels {
            let key = parcel.id.uuidString
            guard let record = SharedRecord(parcel), record.worldID == worldID else {
                if parcel.format > SharedRecord.format { next.unread.insert(key) }
                continue
            }
            // What was sent from here comes back once.
            let print = try record.packed().print, isNew = next.confirmed[key] != print
            (next.confirmed[key], seen[parcel.id]) = (print, version)
            next.unread.remove(key)
            switch record.content {
            case .member(let member): next.members[member.author] = member
            // If somebody was faster it is looked at again, also if it has been here before. What is here can be older than that: the last that was written down may be lost.
            default: if sent.map({ !$0.contains(parcel.id) }) ?? isNew { arrived.append(record) }
            }
        }
        then(&next)
        if !arrived.isEmpty { try await island.take(in: arrived) }
        versions.merge(seen) { $1 }
        keep(next)
    }

    /// What is not there yet, or is something else there, goes there.
    private func tell(as me: String, _ presence: Presence) async throws {
        var portion = Self.portion
        // Somebody can be faster, and that more than once. It does not have to be settled today.
        for _ in 0..<8 {
            let open = try await owed(besides: [member(me, presence)])
            guard !open.isEmpty else { return }
            var refused: String?, isTooMany = false
            for start in stride(from: 0, to: open.count, by: portion) {
                let some = open[start..<min(start + portion, open.count)], answers: [UUID: CloudAnswer]
                do { answers = try await cloud.put(some.map { CloudChange(parcel: $0, version: versions[$0.id]) }) } catch CloudTrouble.tooMany where portion > 1 {
                    (portion, isTooMany) = (portion / 2, true)
                    break
                }
                var there: [(parcel: Parcel, version: CloudVersion)] = [], sent: Set<UUID> = []
                for parcel in some {
                    switch answers[parcel.id] {
                    case .kept(let version):
                        there.append((parcel, version))
                        sent.insert(parcel.id)
                    case .other(let theirs, let version): there.append((theirs, version))
                    case .refused(let why): refused = why
                    case nil: refused = "no answer"
                    }
                }
                try await take(there, sent: sent)
            }
            guard let refused, !isTooMany else { continue }
            Self.log.error("iCloud does not take everything: \(refused)")
            throw CloudTrouble.other(refused)
        }
    }

    /// What is not there as it is here. What a newer version of the game has put there is left alone.
    private func owed(besides more: [SharedRecord]) async throws -> [Parcel] {
        try (await island.shared() + more).compactMap { record in
            let parcel = try record.packed(), key = parcel.id.uuidString
            return notes.confirmed[key] == parcel.print || notes.unread.contains(key) ? nil : parcel
        }
    }

    /// Whoever has this phone. As long as nothing else is different it is enough to say that once in a while.
    private func member(_ me: String, _ presence: Presence) -> SharedRecord {
        var member = SharedRecord.Member(author: me, name: String(presence.name.prefix(SharedRecord.Member.longestName)), isHost: presence.isHost, isHere: presence.isHere, seenAt: presence.at,
                                         hasLeft: presence.hasLeft)
        if let last = notes.members[me], presence.at < last.seenAt + Self.again {
            let now = member.seenAt
            member.seenAt = last.seenAt
            // By a clock that was set back they would never be there again.
            if member != last { member.seenAt = max(now, last.seenAt + 0.001) }
        }
        return SharedRecord(id: SharedRecord.Member.id(me, worldID: worldID), worldID: worldID, content: .member(member))
    }

    private func keep(_ next: ExchangeNotes) {
        guard next != notes else { return }
        notes = next
        // If they cannot be kept it is all read again the next time.
        do { try notes.write(to: file) } catch { Self.log.error("could not keep what was heard: \(error.localizedDescription)") }
    }
}

private extension ExchangeNotes {
    /// They are not on the island: nobody has to look for them there.
    func isMember(_ key: String, _ worldID: UUID) -> Bool { members.keys.contains { SharedRecord.Member.id($0, worldID: worldID).uuidString == key } }
}
