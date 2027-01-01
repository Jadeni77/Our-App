import Foundation
import os
import SwiftData
import Testing
@testable import FarshoreKit

/// An island that is nothing but what is on it. A thousand of those drift apart and come together in the time that one takes to be opened.
final class BareIsland: SharedIsland {
    struct State { var there: [UUID: SharedRecord] = [:], isFull = false, taken = 0 }
    let state = OSAllocatedUnfairLock(initialState: State())

    func shared() async throws -> [SharedRecord] { state.withLock { $0.there.values.sorted { $0.id.uuidString < $1.id.uuidString } } }
    func take(in news: [SharedRecord]) async throws {
        await Task.yield()
        try state.withLock { state in
            if state.isFull { throw CocoaError(.fileWriteOutOfSpace) }
            state.taken += news.count
            for record in news where state.there[record.id].map(record.counts) != false { state.there[record.id] = record }
        }
    }
    func set(_ record: SharedRecord) { state.withLock { $0.there[record.id] = record } }
    var prints: [String] { state.withLock { $0.there.values.map(\.print).sorted() } }
}

/// Two phones and iCloud between them, or something like it.
struct ExchangeTests {
    private static let world = UUID(), now = Date(timeIntervalSinceReferenceDate: 820_000_000), ids = (0..<9).map { _ in UUID() }

    private static func fire(_ n: Int, x: Double = 5, down: Double? = nil) -> SharedRecord {
        SharedRecord(id: ids[n], worldID: world, content: .placement(.init(kind: "campfire", x: x, z: 7, yaw: 0, createdAt: now, updatedAt: now + (down ?? 0), deletedAt: down.map { now + $0 })))
    }
    private static func log(_ n: Int, x: Double, moved: Double) -> SharedRecord {
        SharedRecord(id: ids[n], worldID: world, content: .placement(.init(kind: "log", x: x, z: 7, yaw: 0, createdAt: now, updatedAt: now + moved)))
    }
    private static func here(_ name: String = "Mei", isHere: Bool = true, at later: Double = 0) -> Presence { Presence(name: name, isHost: name == "Mei", isHere: isHere, at: now + later) }

    /// One phone: an island, a way to iCloud, and a file with what it remembers.
    private final class End {
        let island = BareIsland(), notes: URL, cloud: PretendCloud, name: String
        var exchange: Exchange
        init(_ name: String, _ server: PretendServer, trouble: @escaping @Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble? = { _, _ in nil }, refuses: @escaping @Sendable (Parcel) -> Bool = { _ in false }) throws {
            (self.name, notes) = (name, try TemporaryStores.newStoreURL().deletingLastPathComponent().appendingPathComponent("notes"))
            cloud = PretendCloud(server: server, name: "_" + name, trouble: trouble, refuses: refuses)
            exchange = Exchange(with: cloud, worldID: ExchangeTests.world, island: island, notes: notes)
        }
        /// The game is closed and opened again. Maybe it is another version by then, or somebody else is signed in.
        func reopen(as other: String? = nil) { exchange = Exchange(with: other.map { PretendCloud(server: cloud.server, name: $0) } ?? cloud, worldID: ExchangeTests.world, island: island, notes: notes) }
        func round(_ later: Double = 0, isHere: Bool = true) async throws { try await exchange.round(ExchangeTests.here(name, isHere: isHere, at: later)) }
    }

    /// What is asked of it, and how often.
    private final class Asked: Sendable {
        private let calls = OSAllocatedUnfairLock(initialState: [String]())
        func add(_ call: PretendServer.Call, _ moment: PretendServer.Moment) { if moment == .before { calls.withLock { $0.append("\(call)") } } }
        func since() -> [String] { calls.withLock { all in defer { all = [] }; return all } }
    }

    /// **Whatever is on one of them is on the other one as well,** also what was there before they shared it.
    @Test func bothHaveTheSameIslandThen() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for record in [Self.fire(0), Self.fire(1, down: 4), Self.log(2, x: 1, moved: 5)] { one.island.set(record) }
        for record in [Self.fire(3), Self.log(2, x: 2, moved: 9), Self.fire(1)] { two.island.set(record) }
        for end in [one, two, one] { try await end.round() }
        #expect(one.island.prints == two.island.prints)
        #expect(one.island.prints == [Self.fire(0), Self.fire(1, down: 4), Self.log(2, x: 2, moved: 9), Self.fire(3)].map(\.print).sorted())
    }

    /// What iCloud has is not sent again, and not when the game is opened again either. Nor does anybody have to take in what they sent themselves.
    @Test func nothingIsSentTwice() async throws {
        let asked = Asked(), one = try End("Mei", PretendServer(), trouble: { asked.add($0, $1); return nil })
        for n in 0..<5 { one.island.set(Self.fire(n)) }
        try await one.round()
        #expect(asked.since() == ["me", "news", "put"])
        for n in 0..<3 {
            if n == 1 { one.reopen() }
            try await one.round(5)
            #expect(asked.since() == ["me", "news"])
        }
        #expect(one.island.state.withLock { $0.taken } == 0)
        // One thing is different, and only that one goes there.
        for (n, x) in [6.0, 7].enumerated() {
            one.island.set(Self.log(8, x: x, moved: x))
            try await one.round(6)
            #expect(asked.since() == ["me", "news", "put"])
            #expect(one.cloud.server.with { $0.changes } == 5 + 1 + 1 + n)
        }
        // When the game is opened again nobody knows which version of it is there. The first time it is asked for twice.
        try await one.round(6)
        one.reopen()
        _ = asked.since()
        for (n, x) in [8.0, 9].enumerated() {
            one.island.set(Self.log(8, x: x, moved: x))
            try await one.round(6)
            #expect(asked.since() == ["me", "news", "put"] + (n == 0 ? ["put"] : []))
            #expect(one.cloud.server.with { $0.changes } == 5 + 1 + 3 + n)
        }
        #expect(one.island.state.withLock { $0.taken } == 1, "as far as anybody knows then it could be from somebody else")
    }

    /// **One round after another,** whoever asks for the next one, and also if the first one comes to nothing.
    @Test(arguments: [false, true]) func twoRoundsAreNeverUnderWayAtOnce(isLost: Bool) async throws {
        let asked = Asked(), calls = OSAllocatedUnfairLock(initialState: 0)
        let one = try End("Mei", PretendServer(), trouble: { call, moment in
            asked.add(call, moment)
            return isLost && call == .news && calls.withLock { $0 += 1; return $0 == 1 } ? .offline : nil
        })
        one.island.set(Self.fire(0))
        let exchange = one.exchange, here = Self.here()
        async let first: Void? = try? exchange.round(here)
        async let second: Void? = try? exchange.round(here)
        _ = await (first, second)
        #expect(asked.since() == (isLost ? ["me", "news", "me", "news", "put"] : ["me", "news", "put", "me", "news"]))
    }

    /// **An answer that never came is no reason for anything to be there twice, or not at all.** It is worse than none: everything has been done, and nobody knows.
    @Test(arguments: [PretendServer.Call.me, .news, .put], [PretendServer.Moment.before, .after]) func aLostAnswerChangesNothing(_ call: PretendServer.Call, _ moment: PretendServer.Moment) async throws {
        let server = PretendServer(), left = OSAllocatedUnfairLock(initialState: 2)
        let one = try End("Mei", server, trouble: { now, when in now == call && when == moment && left.withLock { $0 -= 1; return $0 >= 0 } ? .offline : nil }), two = try End("Jade", server)
        two.island.set(Self.log(2, x: 1, moved: 3))
        try await two.round()
        for record in [Self.fire(0), Self.log(2, x: 2, moved: 9)] { one.island.set(record) }
        for n in 0..<2 {
            // If everything was done, although nobody knew, there is nothing left to go wrong the second time.
            do { try await one.round() } catch { #expect(error as? CloudTrouble == .offline) }
            #expect(left.withLock { $0 } < 2 - (n == 0 ? 0 : call == .put && moment == .after ? 0 : 1))
        }
        // Meanwhile somebody goes on.
        one.island.set(Self.log(2, x: 3, moved: 12))
        for _ in 0..<2 where left.withLock({ $0 > 0 }) { _ = try? await one.round() }
        try await one.round()
        try await two.round()
        #expect(one.island.prints == two.island.prints && one.island.prints == [Self.fire(0), Self.log(2, x: 3, moved: 12)].map(\.print).sorted())
        #expect(server.with { $0.kept.count } == 2 + 2)
    }

    /// **It has not arrived until it is written down here.** A phone that is full hears of it again, and does not go on as if it knew.
    @Test func whatCouldNotBeWrittenDownComesAgain() async throws {
        let server = PretendServer(page: 2), (one, two) = (try End("Mei", server), try End("Jade", server))
        for n in 0..<5 { one.island.set(Self.fire(n)) }
        try await one.round()
        two.island.state.withLock { $0.isFull = true }
        for n in 0..<3 {
            if n == 1 { two.reopen() }
            await #expect(throws: CocoaError.self) { try await two.round() }
            #expect(await two.exchange.isComplete == false)
        }
        two.island.state.withLock { $0.isFull = false }
        try await two.round()
        #expect(two.island.prints == one.island.prints)
        #expect(await two.exchange.isComplete)
    }

    /// And what is there is not written over by a phone that has not heard of it. It has something else to say of that log, but it does not know that yet.
    @Test func aFullPhoneDoesNotWriteOverWhatItHasNotTakenIn() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for end in [one, two] { end.island.set(Self.log(2, x: 1, moved: 1)); try await end.round() }
        one.island.set(Self.log(2, x: 2, moved: 50))
        try await one.round()
        two.island.set(Self.log(2, x: 3, moved: 20))
        two.island.state.withLock { $0.isFull = true }
        await #expect(throws: CocoaError.self) { try await two.round() }
        two.island.state.withLock { $0.isFull = false }
        try await two.round()
        try await one.round()
        #expect(one.island.prints == two.island.prints && one.island.prints == [Self.log(2, x: 2, moved: 50).print])
    }

    /// Both put the same log somewhere else before either has heard of the other. Whoever comes second is told so, and the one that counts is there for both.
    @Test(arguments: [true, false]) func theSameThingAtTheSameTime(isFirstLater: Bool) async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for end in [one, two] { end.island.set(Self.log(2, x: 1, moved: 1)); try await end.round() }
        one.island.set(Self.log(2, x: 2, moved: isFirstLater ? 50 : 40))
        two.island.set(Self.log(2, x: 3, moved: isFirstLater ? 40 : 50))
        // Side by side.
        let (here, there) = (one.exchange, two.exchange)
        async let first: () = here.round(Self.here("Mei")), second: () = there.round(Self.here("Jade"))
        _ = try await (first, second)
        for end in [one, two] { try await end.round() }
        #expect(one.island.prints == two.island.prints && one.island.prints == [Self.log(2, x: isFirstLater ? 2 : 3, moved: 50).print])
    }

    /// The island is going to be shared somewhere else, and a round that was still under way has written down once more what it saw where it was before. Nothing is known by that.
    @Test func whatWasSeenElsewhereIsNotKnown() async throws {
        let one = try End("Mei", PretendServer())
        one.island.set(Self.fire(1))
        try await one.round()
        #expect(try await !one.exchange.isOwing())
        let elsewhere = PretendServer(), next = Exchange(with: PretendCloud(server: elsewhere, name: "_Mei"), at: .new(for: "farshore"), worldID: Self.world, island: one.island, notes: one.notes)
        #expect(try await next.isOwing())
        try await next.round(Self.here())
        #expect(elsewhere.with { $0.kept[Self.ids[1].uuidString] != nil })
    }

    /// It does not remember how far somebody has read. Everything is read again, and that does no harm. Whatever is not there is sent again, even if it once was there.
    @Test(arguments: [false, true]) func whatIsForgottenIsReadFromTheBeginning(isEmptied: Bool) async throws {
        let server = PretendServer(page: 2), (one, two) = (try End("Mei", server), try End("Jade", server))
        for n in 0..<3 { one.island.set(Self.fire(n)); two.island.set(Self.fire(n + 3)) }
        for end in [one, two, one] { try await end.round() }
        server.with { shelf in
            shelf.forgot += 1
            if isEmptied { shelf.kept = [:] }
        }
        one.island.set(Self.fire(1, down: 3))
        for end in [one, two, one] { try await end.round() }
        #expect(one.island.prints == two.island.prints && one.island.prints.count == 6)
        #expect(server.with { $0.kept.count } == 6 + 2)
    }

    /// It says so every time. Then it is for another day, and not for this round to go on asking.
    @Test func whoeverForgetsAgainAndAgainIsNotAskedForEver() async throws {
        let isRough = OSAllocatedUnfairLock(initialState: false), one = try End("Mei", PretendServer(), trouble: { call, _ in call == .news && isRough.withLock { $0 } ? .forgotten : nil })
        one.island.set(Self.fire(0))
        try await one.round()
        isRough.withLock { $0 = true }
        await #expect(throws: CloudTrouble.forgotten) { try await one.round() }
        isRough.withLock { $0 = false }
        try await one.round()
        #expect(one.cloud.server.with { $0.kept.count } == 2)
    }

    /// The island on this phone is older than what it remembers of iCloud, because somebody has put it back from a backup, or the last things were not saved. It
    /// would never hear of those again.
    @Test func whatIsMissingHereIsFetchedAgain() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for n in 0..<4 { one.island.set(Self.fire(n)) }
        for end in [one, two] { try await end.round() }
        two.island.state.withLock { $0.there[Self.ids[2]] = nil }
        two.reopen()
        try await two.round()
        #expect(two.island.prints == one.island.prints)
    }

    /// Nor does it take back what somebody else has done since: a log that lies where it lay before, and is older than what iCloud has.
    @Test func whatIsOlderHereDoesNotGoThere() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        one.island.set(Self.log(2, x: 1, moved: 1))
        for end in [one, two] { try await end.round() }
        one.island.set(Self.log(2, x: 5, moved: 20))
        for end in [one, two] { try await end.round() }
        two.island.set(Self.log(2, x: 1, moved: 1))
        two.reopen()
        try await two.round()
        #expect(two.island.prints == [Self.log(2, x: 5, moved: 20).print])
        #expect(server.with { $0.kept[Self.ids[2].uuidString]?.body } == (try Self.log(2, x: 5, moved: 20).packed().body))
    }

    /// Notes that cannot be read are none.
    @Test func withoutItsNotesItStartsFromTheBeginning() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for n in 0..<4 { one.island.set(Self.fire(n)) }
        for end in [one, two] { try await end.round() }
        try Data("{".utf8).write(to: two.notes)
        two.reopen()
        #expect(await two.exchange.isComplete == false)
        one.island.set(Self.fire(1, down: 3))
        for end in [one, two] { try await end.round() }
        #expect(two.island.prints == one.island.prints)
        #expect(await two.exchange.isComplete)
    }

    /// **The other one has the next version of the game already.** What is new in it is not for this one to read, nor to write over with what it knows, and it is read once
    /// this one has that version too.
    @Test func whatANewerVersionHasWrittenIsLeftAloneAndReadLater() async throws {
        let server = PretendServer(), asked = Asked(), one = try End("Mei", server, trouble: { asked.add($0, $1); return nil })
        let raft = try Self.fire(4, x: 9).packed(), known = try Self.log(2, x: 8, moved: 90).packed()
        one.island.set(Self.log(2, x: 1, moved: 1))
        try await one.round()
        #expect(await one.exchange.isBehind == false)
        // Two things from there: one that this phone has never heard of, and one that it has something to say about as well.
        let newer = PretendCloud(server: server, name: "_Jade"), next = SharedRecord.format + 1, there = try await newer.news(since: nil).parcels.first { $0.parcel.id == known.id }?.version
        _ = try await newer.put([CloudChange(parcel: Parcel(id: raft.id, kind: "raft", format: next, body: raft.body), version: nil), CloudChange(parcel: Parcel(id: known.id, kind: known.kind, format: next, body: known.body), version: there)])
        one.island.set(Self.log(2, x: 2, moved: 95))
        for _ in 0..<2 {
            _ = asked.since()
            try await one.round()
            #expect(asked.since() == ["me", "news"], "it is no use to send that")
        }
        #expect(await one.exchange.isBehind)
        #expect(one.island.prints == [Self.log(2, x: 2, moved: 95).print])
        #expect(server.with { shelf in [raft.id, known.id].map { shelf.kept[$0.uuidString]?.format } } == [next, next])

        // It has it now: the same words are this version's. As far as its notes go it was another one that wrote them.
        server.with { shelf in
            for (id, kind) in [(raft.id, raft.kind), (known.id, known.kind)] { (shelf.kept[id.uuidString]!.format, shelf.kept[id.uuidString]!.kind) = (SharedRecord.format, kind) }
        }
        var notes = try ExchangeNotes(at: one.notes)
        notes.format -= 1
        try notes.write(to: one.notes)
        one.reopen()
        try await one.round()
        #expect(await one.exchange.isBehind == false)
        #expect(one.island.prints == [Self.fire(4, x: 9), Self.log(2, x: 2, moved: 95)].map(\.print).sorted())
        #expect(server.with { $0.kept[known.id.uuidString]?.body } == (try Self.log(2, x: 2, moved: 95).packed().body))
    }

    /// And the other way round: what was there before this version is as good as what it writes itself, and nobody has to send it again.
    @Test func whatAnOlderVersionHasWrittenIsRead() async throws {
        let server = PretendServer(), asked = Asked(), one = try End("Mei", server, trouble: { asked.add($0, $1); return nil }), (old, known) = (try Self.fire(4).packed(), try Self.log(2, x: 8, moved: 90).packed())
        _ = try await PretendCloud(server: server, name: "_Jade").put([old, known].map { CloudChange(parcel: Parcel(id: $0.id, kind: $0.kind, format: SharedRecord.format - 1, body: $0.body), version: nil) })
        one.island.set(Self.log(2, x: 1, moved: 1))
        try await one.round()
        #expect(one.island.prints == [Self.fire(4), Self.log(2, x: 8, moved: 90)].map(\.print).sorted())
        #expect(await one.exchange.isBehind == false)
        _ = asked.since()
        try await one.round()
        #expect(asked.since() == ["me", "news"])
        // It can be changed as well.
        one.island.set(Self.log(2, x: 3, moved: 99))
        try await one.round()
        #expect(server.with { $0.kept[known.id.uuidString]?.body } == (try Self.log(2, x: 3, moved: 99).packed().body))
    }

    /// Somebody with a newer version may put something in its place that this one can read.
    @Test func whatCanBeReadAgainIsReadAgain() async throws {
        let server = PretendServer(), one = try End("Mei", server), newer = PretendCloud(server: server, name: "_Jade"), fire = try Self.fire(4).packed()
        let answers = try await newer.put([CloudChange(parcel: Parcel(id: fire.id, kind: "raft", format: SharedRecord.format + 1, body: fire.body), version: nil)])
        try await one.round()
        #expect(await one.exchange.isBehind)
        guard case .kept(let version)? = answers[fire.id] else { throw CloudTrouble.other("not kept") }
        _ = try await newer.put([CloudChange(parcel: fire, version: version)])
        try await one.round()
        #expect(await one.exchange.isBehind == false)
        #expect(one.island.prints == [Self.fire(4).print])
        // And what is not there any more is nothing that is new.
        _ = try await newer.put([CloudChange(parcel: Parcel(id: Self.ids[5], kind: "raft", format: SharedRecord.format + 1, body: fire.body), version: nil)])
        try await one.round()
        #expect(await one.exchange.isBehind)
        server.with { ($0.kept, $0.forgot) = ([:], $0.forgot + 1) }
        try await one.round()
        #expect(await one.exchange.isBehind == false)
    }

    /// Nobody can make sense of that. It is neither here nor in the way.
    @Test func nonsenseIsLeftWhereItIs() async throws {
        let server = PretendServer(), one = try End("Mei", server), other = PretendCloud(server: server, name: "_Jade"), elsewhere = SharedRecord(id: Self.ids[7], worldID: UUID(), content: Self.fire(7).content)
        _ = try await other.put([CloudChange(parcel: Parcel(id: Self.ids[5], kind: "placement", format: SharedRecord.format, body: Data("?".utf8)), version: nil), CloudChange(parcel: try elsewhere.packed(), version: nil)])
        one.island.set(Self.fire(0))
        for n in 0..<2 { try await one.round(Double(n)) }
        #expect(one.island.prints == [Self.fire(0).print])
        #expect(await one.exchange.isBehind == false)
        #expect(await one.exchange.isComplete)
        #expect(server.with { $0.kept.count } == 4)
    }

    /// Somebody else has signed in on this phone. The island is not theirs to send, nor to be changed by what they have.
    @Test func withAnotherAccountNothingGoesAnywhere() async throws {
        let server = PretendServer(), asked = Asked(), one = try End("Mei", server, trouble: { asked.add($0, $1); return nil })
        one.island.set(Self.fire(0))
        try await one.round()
        _ = try await PretendCloud(server: server, name: "_Jade").put([CloudChange(parcel: try Self.fire(1).packed(), version: nil)])
        one.reopen(as: "_somebody")
        let before = server.with { $0.changes }
        await #expect(throws: CloudTrouble.otherAccount) { try await one.round() }
        #expect(server.with { $0.changes } == before && one.island.prints.count == 1)
        one.reopen()
        try await one.round()
        #expect(one.island.prints.count == 2)
    }

    /// More than it takes at once, and then even less.
    @Test func aBigIslandGoesInPieces() async throws {
        let server = PretendServer(), sizes = OSAllocatedUnfairLock(initialState: 0), many = 730
        let one = try End("Mei", server, trouble: { call, moment in call == .put && moment == .before && sizes.withLock { $0 += 1; return $0 <= 2 } ? .tooMany : nil })
        for n in 0..<many { one.island.set(SharedRecord(id: UUID(), worldID: Self.world, content: .placement(.init(kind: "campfire", x: Double(n), z: 1, yaw: 0, createdAt: Self.now, updatedAt: Self.now)))) }
        try await one.round()
        #expect(server.with { $0.kept.count } == many + 1)
        // Two hundred were too many, and a hundred. Fifty are not.
        #expect(sizes.withLock { $0 } == 2 + (many + 1 + 49) / 50)
        let two = try End("Jade", server)
        try await two.round()
        #expect(two.island.prints == one.island.prints)
    }

    /// Only that one has to be tried again. The others are there. **And it is not kept quiet:** who is asked whether all of it is there has to know.
    @Test func oneThatIsRefusedDoesNotHoldUpTheOthers() async throws {
        let server = PretendServer(), left = OSAllocatedUnfairLock(initialState: 1)
        let one = try End("Mei", server, refuses: { $0.id == Self.ids[1] && left.withLock { $0 -= 1; return $0 >= 0 } })
        for n in 0..<3 { one.island.set(Self.fire(n)) }
        await #expect(throws: CloudTrouble.other("?")) { try await one.round() }
        #expect(server.with { $0.kept.count } == 3)
        try await one.round()
        #expect(server.with { $0.kept.count } == 4)
    }

    /// Nor if it is refused every time, and the ones after it are more than it takes at once.
    @Test func norIfTheRestIsTooMuch() async throws {
        let server = PretendServer(), puts = OSAllocatedUnfairLock(initialState: 0), first = OSAllocatedUnfairLock<UUID?>(initialState: nil), many = 250
        let one = try End("Mei", server, trouble: { call, moment in call == .put && moment == .before && puts.withLock { $0 += 1; return $0 == 2 } ? .tooMany : nil },
                          refuses: { parcel in first.withLock { $0 = $0 ?? parcel.id; return $0 == parcel.id } })
        for n in 0..<many { one.island.set(SharedRecord(id: UUID(), worldID: Self.world, content: Self.fire(0, x: Double(n)).content)) }
        await #expect(throws: CloudTrouble.other("?")) { try await one.round() }
        // All but that one, and herself.
        #expect(server.with { $0.kept.count } == many - 1 + 1)
    }

    /// It is not there any more, or not for them. The island here is as it was.
    @Test func whenItIsGoneThisOneStays() async throws {
        let server = PretendServer(), one = try End("Mei", server)
        one.island.set(Self.fire(0))
        try await one.round()
        server.with { $0.isGone = true }
        one.island.set(Self.fire(1))
        await #expect(throws: CloudTrouble.gone) { try await one.round() }
        #expect(one.island.prints == [Self.fire(0), Self.fire(1)].map(\.print).sorted())
    }

    /// **When it is over, what is here counts as done,** also if it has never got there: whoever built it did so for all of them. What comes after that is somebody's own.
    @Test func whatWasBuiltBeforeTheEndIsNotTheirs() async throws {
        let server = PretendServer(), one = try End("Mei", server)
        for n in 0..<2 { one.island.set(Self.fire(n)) }
        try await one.round()
        server.with { $0.isGone = true }
        one.island.set(Self.fire(1, down: 9))
        one.island.set(Self.fire(2))
        #expect(try await one.exchange.isOwing())
        await one.exchange.end()
        one.reopen()
        #expect(try await !one.exchange.isOwing())
        one.island.set(Self.fire(2, down: 30))
        #expect(try await one.exchange.isOwing())
    }

    // MARK: - Who is there

    /// Each of them says so themselves, and the other one knows it. Once a minute is enough of that: nothing else is written there if nobody does anything.
    @Test func everybodySaysThatTheyAreThere() async throws {
        let server = PretendServer(), (one, two) = (try End("Mei", server), try End("Jade", server))
        for end in [one, two, one] { try await end.round() }
        let others = await one.exchange.others
        #expect(others == [.init(author: "_Jade", name: "Jade", isHost: false, isHere: true, seenAt: Self.now)])
        #expect(await two.exchange.others == [.init(author: "_Mei", name: "Mei", isHost: true, isHere: true, seenAt: Self.now)])
        let before = server.with { $0.changes }
        for later in [10.0, 30, 59] { try await one.round(later) }
        #expect(server.with { $0.changes } == before)
        try await one.round(60)
        #expect(server.with { $0.changes } == before + 1)
        // They leave, and that is worth telling at once.
        try await one.round(65, isHere: false)
        try await two.round(70)
        #expect(await two.exchange.others == [.init(author: "_Mei", name: "Mei", isHost: true, isHere: false, seenAt: Self.now + 65)])
        // The clock is set back by an hour, and from then on that is what she goes by.
        for (later, isHere) in [(-3_600.0, false), (-3_590, true), (-3_525, true)] {
            try await one.round(later, isHere: isHere)
            try await two.round(80)
            let seen = await two.exchange.others
            #expect(seen.map(\.seenAt) == [Self.now + later] && seen.map(\.isHere) == [isHere])
        }
        // It is known the next time, before anybody has asked iCloud.
        two.reopen()
        #expect(await two.exchange.others.map(\.name) == ["Mei"])
        #expect(one.island.prints.isEmpty && two.island.prints.isEmpty, "it is not on the island")
    }

    /// Whoever they are, they are always in the same order.
    @Test func theOthersComeByTheirNames() async throws {
        let server = PretendServer(), one = try End("Mei", server), names = ["Kim", "Ada", "Jade", "Lin", "Bo", "Noor"]
        for name in names { try await End(name, server).round() }
        try await one.round()
        #expect(await one.exchange.others.map(\.name) == names.sorted())
    }

    // MARK: - Whatever goes wrong

    /// **Three phones that change the same few things, and anything can go wrong at any time.** The game is closed in the middle of it, answers are lost, iCloud forgets, the phone is
    /// full. Once nothing goes wrong any more it is the same island on all of them, and what counts most of all that anybody ever did.
    @Test(arguments: 0..<60) func whateverGoesWrongTheyComeTogetherAgain(_ seed: Int) async throws {
        let chance = OSAllocatedUnfairLock(initialState: Chance(seed: seed + 5_000)), isRough = OSAllocatedUnfairLock(initialState: true), server = PretendServer(page: 3)
        func roll(_ n: Int) -> Int { chance.withLock { Int.random(in: 0..<n, using: &$0) } }
        let trouble: @Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble? = { call, _ in
            guard isRough.withLock({ $0 }), chance.withLock({ Int.random(in: 0..<7, using: &$0) }) == 0 else { return nil }
            return [.offline, .busy(3), call == .news ? .forgotten : .offline, call == .put ? .tooMany : .offline][chance.withLock { Int.random(in: 0..<4, using: &$0) }]
        }
        let ends = try ["Mei", "Jade", "Lin"].map { try End($0, server, trouble: trouble, refuses: { _ in isRough.withLock { $0 } && chance.withLock { Int.random(in: 0..<6, using: &$0) } == 0 }) }
        var best: [UUID: SharedRecord] = [:], failed = 0, clock = 0.0
        for _ in 0..<120 {
            let end = ends[roll(3)]
            clock += Double(roll(30))
            switch roll(10) {
            case 0...4:
                let n = roll(9), old = end.island.state.withLock { $0.there[Self.ids[n]] }
                var new = n < 4 ? Self.fire(n, x: Double(roll(5)), down: roll(4) == 0 ? clock : nil) : Self.log(n, x: Double(roll(99)), moved: clock + Double(roll(200)) - 100)
                if let old, !new.counts(over: old) { new = old }
                end.island.set(new)
                if best[new.id].map(new.counts) != false { best[new.id] = new }
            case 5: end.reopen()
            case 6: end.island.state.withLock { $0.isFull.toggle() }
            default: do { try await end.round(clock) } catch { failed += 1 }
            }
        }
        #expect(failed > 5)
        isRough.withLock { $0 = false }
        for end in ends { end.island.state.withLock { $0.isFull = false } }
        for _ in 0..<2 { for end in ends { try await end.round(clock) } }
        for end in ends { #expect(end.island.prints == best.values.map(\.print).sorted()) }
        #expect(server.with { $0.kept.count } == best.count + 3)
        #expect(await ends[0].exchange.others.map(\.name).sorted() == ["Jade", "Lin"])
    }

    /// The same with real islands and what somebody can really do on them.
    @Test(arguments: 0..<8) func realIslandsComeTogetherAsWell(_ seed: Int) async throws {
        var chance = Chance(seed: seed + 300), clock = Self.now
        let isRough = OSAllocatedUnfairLock(initialState: true), dice = OSAllocatedUnfairLock(initialState: Chance(seed: seed + 301)), server = PretendServer(page: 5), world = Self.world
        let phones = try (0..<2).map { _ in try Phone(world: world) }
        let ends = try phones.enumerated().map { n, phone in
            Exchange(with: PretendCloud(server: server, name: "_\(n)", trouble: { _, _ in isRough.withLock { $0 } && dice.withLock { Int.random(in: 0..<8, using: &$0) } == 0 ? .offline : nil }),
                     worldID: world, island: phone, notes: try TemporaryStores.newStoreURL())
        }
        try phones[0].begin(at: clock)
        for _ in 0..<60 {
            clock += Double.random(in: 1...60, using: &chance)
            let i = Int.random(in: 0..<2, using: &chance)
            if Int.random(in: 0..<4, using: &chance) == 0 { try? await ends[i].round(Self.here("\(i)", at: clock.timeIntervalSince(Self.now))) } else { _ = try phones[i].doSomething(at: clock, &chance) }
        }
        isRough.withLock { $0 = false }
        for i in [0, 1, 0, 1] { try await ends[i].round(Self.here("\(i)", at: clock.timeIntervalSince(Self.now))) }
        let seen = try phones.map { try $0.sees() }
        #expect(seen[0] == seen[1])
        #expect(try phones[0].store.shared(worldID: world).map(\.print) == phones[1].store.shared(worldID: world).map(\.print))
    }
}

extension Phone: SharedIsland, @unchecked Sendable {
    func shared() async throws -> [SharedRecord] { try again().shared(worldID: world) }
    func take(in news: [SharedRecord]) async throws { try store.take(in: news) }
}
