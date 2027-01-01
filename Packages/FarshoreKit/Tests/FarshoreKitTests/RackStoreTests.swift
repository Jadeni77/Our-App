import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What is written down of a rack and of what is in it.
struct RackStoreTests {
    private static let now = Date(timeIntervalSinceReferenceDate: 820_000_000), world = FarshoreWorld.derivedID(islandAsset: IslandDefinition.farshore02.assetName)
    private static let place = Rack.Place(x: 244.3, z: 266.1, yaw: 2.4), mine = UUID(), theirs = UUID()

    /// Somebody who has got that much, and has built one.
    private func phone(having stock: Stock = Stock(wood: 8, stone: 8, meat: 8, root: 8)) throws -> (phone: Phone, rack: UUID) {
        let phone = try Phone(world: Self.world)
        try phone.store.gather(stock + RackRules.price, worldID: Self.world, now: Self.now - 900)
        return (phone, try phone.store.build(rackAt: Self.place, worldID: Self.world, now: Self.now))
    }
    /// What is in the one rack on that phone, when the game is opened again.
    private func holds(_ phone: Phone) throws -> Stock? { try phone.again().racks(worldID: Self.world).first?.holds }
    private func exchange(_ one: Phone, _ two: Phone) throws {
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try one.store.take(in: two.store.shared(worldID: Self.world))
        #expect(try one.sees() == two.sees())
    }

    /// **It is there tomorrow, with everything in it,** and that is not on anybody's back any more.
    @Test func whatSomebodyPutsInIsStillThere() throws {
        let (phone, rack) = try phone(), load = Stock(wood: 5, meat: 2)
        #expect(try phone.again().racks(worldID: Self.world) == [Rack(id: rack, place: Self.place, holds: .none)])
        #expect(try phone.again().stock(worldID: Self.world) == Stock(wood: 8, stone: 8, meat: 8, root: 8), "it has cost what it costs")
        try phone.store.put(load, into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        #expect(try phone.again().racks(worldID: Self.world) == [Rack(id: rack, place: Self.place, holds: load)])
        #expect(try phone.again().stock(worldID: Self.world) == Stock(wood: 3, stone: 8, meat: 6, root: 8))
        #expect(try phone.again().racks(worldID: UUID()).isEmpty, "each island has its own")
    }

    /// And out of it again onto somebody's back.
    @Test func whatIsTakenOutIsTheirs() throws {
        let (phone, rack) = try phone()
        try phone.store.put(Stock(wood: 6, root: 4), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try phone.store.take(Stock(wood: 2, root: 4), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 9)
        #expect(try holds(phone) == Stock(wood: 4))
        #expect(try phone.again().stock(worldID: Self.world) == Stock(wood: 4, stone: 8, meat: 8, root: 8))
    }

    /// Each rack has its own, and they come in the order in which they were built.
    @Test func whatIsInOneIsNotInTheOther() throws {
        let (phone, first) = try phone(), store = phone.store
        try store.gather(Stock(wood: 8, stone: 4), worldID: Self.world, now: Self.now)
        let second = try store.build(rackAt: Rack.Place(x: 100, z: 90, yaw: 0), worldID: Self.world, now: Self.now + 60)
        try store.put(.one(.wood), into: second, by: Self.mine, worldID: Self.world, now: Self.now + 70)
        try store.put(.one(.meat), into: first, by: Self.mine, worldID: Self.world, now: Self.now + 80)
        #expect(try phone.again().racks(worldID: Self.world).map(\.id) == [first, second])
        #expect(try phone.again().racks(worldID: Self.world).map(\.holds) == [.one(.meat), .one(.wood)])
    }

    private func new(_ phone: Phone, to who: UUID) throws -> Stock? { try phone.again().racks(worldID: Self.world, for: who).first?.new }

    /// **What the other one has put in is new to them, until they have looked.** What they have put in themselves is not, and nobody else hears whether they have looked.
    @Test func whatTheOtherOneHasPutInIsNewOnce() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world)
        try one.store.put(Stock(wood: 3), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try exchange(one, two)
        try two.store.put(Stock(stone: 2, meat: 1), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 6)
        try exchange(one, two)
        #expect(try new(one, to: Self.mine) == Stock(stone: 2, meat: 1) && new(two, to: Self.theirs) == Stock(wood: 3))
        #expect(try one.again().racks(worldID: Self.world).first?.new == Stock.none, "nobody has asked")
        let before = try one.store.shared(worldID: Self.world)
        try one.store.look(into: rack, worldID: Self.world)
        #expect(try new(one, to: Self.mine) == Stock.none && new(two, to: Self.theirs) == Stock(wood: 3))
        #expect(try one.store.shared(worldID: Self.world) == before)
        // There is more of it. Only that is new.
        try two.store.put(Stock(wood: 2, stone: 1), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 90)
        try exchange(one, two)
        #expect(try new(one, to: Self.mine) == Stock(wood: 2, stone: 1))
        // Whoever looks into one of them has not looked into the other.
        try two.store.gather(RackRules.price, worldID: Self.world, now: Self.now + 95)
        let other = try two.store.build(rackAt: Rack.Place(x: 100, z: 90, yaw: 0), worldID: Self.world, now: Self.now + 95)
        try two.store.put(.one(.root), into: other, by: Self.theirs, worldID: Self.world, now: Self.now + 96)
        try exchange(one, two)
        try one.store.look(into: rack, worldID: Self.world)
        #expect(try one.again().racks(worldID: Self.world, for: Self.mine).map(\.new) == [.none, .one(.root)])
    }

    /// What is not there any more is not new, whoever has taken it. And there is never more of it than is there.
    @Test func whatIsGoneAgainIsNotNew() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world)
        // With some of their own in there, so that more of it could be new than is.
        try one.store.put(Stock(wood: 4), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 4)
        try exchange(one, two)
        try two.store.put(Stock(wood: 5, meat: 2), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 5)
        try two.store.take(Stock(wood: 2), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 6)
        try exchange(one, two)
        #expect(try new(one, to: Self.mine) == Stock(wood: 3, meat: 2))
        try one.store.take(Stock(wood: 6, meat: 2), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 7)
        #expect(try new(one, to: Self.mine) == Stock(wood: 1))
    }

    /// **Whoever takes something out and comes back with more has brought that,** also if there was more in there before, and whosever it was that they took.
    @Test(arguments: [1, 8, 12]) func whatTheyBringNextIsNewAgain(_ taken: Int) throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world)
        try one.store.put(Stock(wood: 8), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try two.store.put(Stock(wood: 8), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 6)
        try exchange(one, two)
        try one.store.look(into: rack, worldID: Self.world)
        try two.store.take(Stock(wood: taken), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 7)
        try exchange(one, two)
        #expect(try new(one, to: Self.mine) == Stock.none)
        try two.store.put(Stock(wood: 3), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 8)
        try exchange(one, two)
        #expect(try new(one, to: Self.mine) == Stock(wood: 3) && holds(one) == Stock(wood: 19 - taken))
    }

    /// **Nobody is told of their own things,** also when they have come back from iCloud because the game was deleted in between, or when iOS calls the phone something else than
    /// it did when they put them in.
    @Test func whatTheyPutInThemselvesIsNeverNew() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world), three = try Phone(world: Self.world)
        try one.store.put(Stock(wood: 6, stone: 2), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try one.store.take(Stock(wood: 2), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 6)
        try one.store.put(Stock(wood: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 7)
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try two.store.put(Stock(meat: 2), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 8)
        try exchange(one, two)
        #expect(try new(one, to: UUID()) == Stock(meat: 2))
        try three.store.take(in: two.store.shared(worldID: Self.world))
        #expect(try new(three, to: Self.mine) == Stock(meat: 2))
    }

    /// **However often somebody goes to and fro, it is two numbers for each kind of thing.** Every record there is goes to iCloud, and stays there for good.
    @Test func itDoesNotGrowWithEveryTap() throws {
        let (phone, rack) = try phone()
        for n in 0..<40 {
            try phone.store.put(Stock(wood: 3, root: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + Double(n))
            try phone.store.take(Stock(wood: 2), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + Double(n) + 0.5)
        }
        let rows = try ModelContext(phone.container).fetch(FetchDescriptor<FarshoreTally>()).sorted { $0.kind < $1.kind }
        #expect(rows.map(\.kind) == ["sweetpotato", "wood"] && rows.map(\.put) == [40, 120] && rows.map(\.took) == [0, 80])
        #expect(try holds(phone) == Stock(wood: 40, root: 40))
        #expect(try phone.store.shared(worldID: Self.world).count == 3)
    }

    /// **The sack and the rack are one save.** Between two there would be a moment in which the phone can go flat, and six sticks are in both of them, or in neither.
    @Test func bothAreWrittenDownTogetherOrNotAtAll() throws {
        let (phone, rack) = try phone(), saved = phone.saves()
        try phone.store.put(Stock(wood: 6, meat: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        #expect(saved.count == 1)
        try phone.store.take(Stock(wood: 2), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 6)
        #expect(saved.count == 2)
        let full = try UnwritableStore(fireAtX: 40, z: 40, rack: (Self.place, .one(.wood))), before = try full.store.stock(worldID: full.worldID), racks = try full.store.racks(worldID: full.worldID)
        let there = try #require(racks.first).id
        #expect(throws: (any Error).self) { try full.store.put(.one(.wood), into: there, by: Self.mine, worldID: full.worldID, now: Self.now) }
        #expect(throws: (any Error).self) { try full.store.take(.one(.wood), outOf: there, by: Self.mine, worldID: full.worldID, now: Self.now) }
        #expect(throws: (any Error).self) { _ = try full.store.build(rackAt: Self.place, worldID: full.worldID, now: Self.now) }
        #expect(try full.store.stock(worldID: full.worldID) == before && full.store.racks(worldID: full.worldID) == racks && racks.map(\.holds) == [.one(.wood)])
    }

    // MARK: - Two phones

    /// **Both put something in while they are out of touch, and all of it is there.** A total that each of them changes would be wrong on one of them.
    @Test func whatBothOfThemPutInIsThere() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world)
        try one.store.put(Stock(wood: 5), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try exchange(one, two)
        try two.store.put(Stock(wood: 8, root: 2), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 9)
        try one.store.put(Stock(wood: 3, meat: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 9)
        try two.store.take(Stock(wood: 1), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 10)
        try exchange(one, two)
        #expect(try holds(one) == Stock(wood: 15, meat: 1, root: 2) && holds(two) == Stock(wood: 15, meat: 1, root: 2))
    }

    /// **Both take the last stick.** There is none then, and not less than none. And whoever puts in next sees all of what they put in.
    @Test func whatBothOfThemTakeIsGone() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world)
        try one.store.put(Stock(wood: 2, stone: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try exchange(one, two)
        for (phone, name) in [(one, Self.mine), (two, Self.theirs)] { try phone.store.take(Stock(wood: 2), outOf: rack, by: name, worldID: Self.world, now: Self.now + 9) }
        try exchange(one, two)
        #expect(try holds(one) == Stock(stone: 1))
        try two.store.put(Stock(wood: 3), into: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 20)
        #expect(try holds(two) == Stock(wood: 3, stone: 1))
        try exchange(one, two)
        #expect(try holds(one) == Stock(wood: 3, stone: 1))
    }

    /// And if each of them puts something in before they hear of the other again, there is what they have put in. What was missing is made up for once, however often that is, and
    /// whoever does it.
    @Test func whatIsMissingIsMadeUpForOnce() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world), both = [(one, Self.mine), (two, Self.theirs)]
        try one.store.put(Stock(wood: 4), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        for (n, (lie, whoBrings)) in [(4, 0..<2), (8, 0..<1), (4, 1..<2), (4, 0..<2)].enumerated() {
            try exchange(one, two)
            for (phone, name) in both {
                #expect(try holds(phone) == Stock(wood: lie))
                try phone.store.take(Stock(wood: lie), outOf: rack, by: name, worldID: Self.world, now: Self.now + Double(10 * n + 6))
            }
            try exchange(one, two)
            #expect(try holds(one) == Stock.none)
            for (phone, name) in both[whoBrings] {
                try phone.store.put(Stock(wood: 1), into: rack, by: name, worldID: Self.world, now: Self.now + Double(10 * n + 8))
                try phone.store.put(Stock(wood: 3), into: rack, by: name, worldID: Self.world, now: Self.now + Double(10 * n + 9))
                #expect(try holds(phone) == Stock(wood: 4))
            }
        }
        try exchange(one, two)
        #expect(try holds(one) == Stock(wood: 8))
    }

    /// **Nobody takes more out than there is,** whatever they believe. They have on their back what the store says.
    @Test func whatIsNotThereIsNotTaken() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world), saved = one.saves()
        try one.store.put(Stock(wood: 4, meat: 1), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        try exchange(one, two)
        try two.store.take(Stock(wood: 3), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 6)
        try exchange(one, two)
        let before = try one.again().stock(worldID: Self.world), count = saved.count
        #expect(try one.store.take(Stock(wood: 4, stone: 2), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 7) == Stock(wood: 1))
        #expect(try one.again().stock(worldID: Self.world) == before + Stock(wood: 1) && holds(one) == .one(.meat) && saved.count == count + 1)
        #expect(try one.store.take(Stock(wood: 4), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 8) == Stock.none)
        // The other one has taken that as well, and then there is less than nothing.
        try two.store.take(Stock(wood: 1), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 8)
        try one.store.take(in: two.store.shared(worldID: Self.world))
        #expect(try one.store.take(Stock(wood: 4), outOf: rack, by: Self.mine, worldID: Self.world, now: Self.now + 9) == Stock.none)
        #expect(try one.again().stock(worldID: Self.world) == before + Stock(wood: 1) && saved.count == count + 2)
    }

    /// **Nobody takes down what somebody has put something into,** also if that was on the other phone, and nobody here has seen it yet.
    @Test func itStandsForAsLongAsThereIsSomethingInIt() throws {
        let (one, rack) = try phone(), two = try Phone(world: Self.world), back = Stock(wood: 8, stone: 4)
        try exchange(one, two)
        try one.store.put(.one(.meat), into: rack, by: Self.mine, worldID: Self.world, now: Self.now + 5)
        #expect(try !one.store.takeDown(rack: rack, givingBack: back, worldID: Self.world, now: Self.now + 6))
        #expect(try holds(one) == .one(.meat))
        // They are out of touch: to the other one it is empty.
        #expect(try two.store.takeDown(rack: rack, givingBack: back, worldID: Self.world, now: Self.now + 7))
        #expect(try two.sees().racks.isEmpty && two.again().stock(worldID: Self.world) == back)
        try exchange(one, two)
        #expect(try holds(one) == .one(.meat) && holds(two) == .one(.meat))
        // And then it is down for good.
        try two.store.take(.one(.meat), outOf: rack, by: Self.theirs, worldID: Self.world, now: Self.now + 20)
        try exchange(one, two)
        #expect(try one.sees().racks.isEmpty)
    }

    @Test func anEmptyOneIsTakenDown() throws {
        let (phone, rack) = try phone(having: .none)
        #expect(try phone.store.takeDown(rack: rack, givingBack: Stock(wood: 8, stone: 4), worldID: Self.world, now: Self.now + 5))
        #expect(try phone.sees().racks.isEmpty && phone.again().stock(worldID: Self.world) == Stock(wood: 8, stone: 4))
        // Once.
        #expect(try !phone.store.takeDown(rack: rack, givingBack: Stock(wood: 8, stone: 4), worldID: Self.world, now: Self.now + 6))
        #expect(try phone.again().stock(worldID: Self.world) == Stock(wood: 8, stone: 4))
    }

    /// Two phones are two, whoever has them, and so are two racks, and two kinds of thing. Nobody can tell from it which phone that was.
    @Test func everyPhoneHasItsOwn() {
        let racks = [UUID(), UUID()], ids = racks.flatMap { rack in [Self.mine, Self.theirs].flatMap { phone in Supply.allCases.map { FarshoreTally.derivedID(rack: rack, phone: phone, $0) } } }
        #expect(Set(ids).count == 16 && ids.allSatisfy { !$0.uuidString.contains(Self.mine.uuidString.prefix(8)) })
        // By another implementation: Python's uuid5.
        let (rack, phone) = (UUID(uuidString: "E7138DD5-D74E-523D-A6CB-525BE9D4382D")!, UUID(uuidString: "157BC339-F56B-5B46-82D1-01BB3CBED99D")!)
        #expect(FarshoreTally.derivedID(rack: rack, phone: phone, .root).uuidString == "58FEE6E9-1849-5846-993D-2DB6EEFA0A20")
    }
}
