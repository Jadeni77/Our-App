import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What is written down of a trap, and of the hare in it.
struct TrapStoreTests {
    private static let now = Date(timeIntervalSinceReferenceDate: 820_000_000), world = FarshoreWorld.derivedID(islandAsset: IslandDefinition.farshore02.assetName)
    private static let place = Trap.Place(x: 284.3, z: 266.1, yaw: 2.4), meat = Stock(meat: HareRules.pieces)

    /// Somebody who has got that much, and has set one up.
    private func phone(having stock: Stock = Stock(wood: 2)) throws -> (phone: Phone, trap: UUID) {
        let phone = try Phone(world: Self.world)
        try phone.store.gather(stock + TrapRules.price, worldID: Self.world, now: Self.now - 900)
        return (phone, try phone.store.set(trapAt: Self.place, worldID: Self.world, now: Self.now))
    }
    private func trap(_ phone: Phone) throws -> Trap? { try phone.again().traps(worldID: Self.world).first }
    private func carried(_ phone: Phone) throws -> Stock { try phone.again().stock(worldID: Self.world) }
    private func exchange(_ one: Phone, _ two: Phone) throws {
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try one.store.take(in: two.store.shared(worldID: Self.world))
        #expect(try one.sees() == two.sees())
    }
    /// Two who know of the same trap.
    private func two() throws -> (one: Phone, two: Phone, trap: UUID) {
        let (one, trap) = try phone(), two = try Phone(world: Self.world)
        try exchange(one, two)
        return (one, two, trap)
    }

    /// **It is there tomorrow,** and whoever set it up has that much less on their back.
    @Test func itIsStillThere() throws {
        let (phone, id) = try phone()
        #expect(try phone.again().traps(worldID: Self.world) == [Trap(id: id, place: Self.place, since: Self.now, isShut: false)])
        #expect(try carried(phone) == Stock(wood: 2))
        #expect(try phone.again().traps(worldID: UUID()).isEmpty, "each island has its own")
        let other = try phone.store.set(trapAt: Trap.Place(x: 100, z: 90, yaw: 0), worldID: Self.world, now: Self.now + 60)
        #expect(try phone.again().traps(worldID: Self.world).map(\.id) == [id, other], "the oldest comes first")
    }

    /// From then on there is a hare in it, whenever that is written down. Once is enough.
    @Test func aHareIsInItSinceThen() throws {
        let (phone, id) = try phone(), since = Self.now + 500
        for later in [0.0, 90] {
            try phone.store.shut(trap: id, since: since + later, worldID: Self.world)
            #expect(try trap(phone) == Trap(id: id, place: Self.place, since: since, isShut: true))
        }
        #expect(try carried(phone) == Stock(wood: 2), "and nobody has it yet")
    }

    /// **Whoever takes it out has its meat, and the trap is set again in the same moment.** Nobody has to do that by hand.
    @Test func whoeverTakesItOutSetsItAgain() throws {
        let (phone, id) = try phone()
        try phone.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
        try phone.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + 700)
        #expect(try trap(phone) == Trap(id: id, place: Self.place, since: Self.now + 700, isShut: false))
        #expect(try carried(phone) == Stock(wood: 2, meat: 2))
        try phone.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
        #expect(try trap(phone)?.isShut == false, "what was before that is over")
        try phone.store.shut(trap: id, since: Self.now + 1_300, worldID: Self.world)
        #expect(try trap(phone)?.isShut == true)
    }

    /// Down again, and it does not cost anything.
    @Test func whatIsTakenDownIsGone() throws {
        let (phone, id) = try phone()
        #expect(try phone.store.takeDown(trap: id, givingBack: TrapRules.price, worldID: Self.world, now: Self.now + 60))
        #expect(try phone.again().traps(worldID: Self.world).isEmpty)
        #expect(try carried(phone) == Stock(wood: 8))
        #expect(throws: WorldStoreError.self) { try phone.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + 90) }
        #expect(try carried(phone) == Stock(wood: 8))
    }

    /// Not with a hare in it. It may have come from the other phone that there is one, and nobody has seen it here yet.
    @Test func oneWithAHareInItStays() throws {
        let (one, two, id) = try two()
        try two.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
        try one.store.take(in: two.store.shared(worldID: Self.world))
        #expect(try !one.store.takeDown(trap: id, givingBack: TrapRules.price, worldID: Self.world, now: Self.now + 510))
        #expect(try trap(one)?.isShut == true && carried(one) == Stock(wood: 2))
    }

    // MARK: - Two phones

    /// **Both of them know when it happens, and write down the same.** Nothing has to go from one to the other for that, and nothing comes of it if it does.
    @Test func bothWriteDownTheSame() throws {
        let (one, two, id) = try two(), since = TrapRules.due(try #require(try trap(one)))
        for phone in [one, two] { try phone.store.shut(trap: id, since: since, worldID: Self.world) }
        #expect(try one.store.shared(worldID: Self.world) == two.store.shared(worldID: Self.world))
        #expect(try !one.store.take(in: two.store.shared(worldID: Self.world)))
    }

    /// The one takes it out, and then there is nothing in it for the other one either. Also if that one writes down only then that there was: it has not been looked at there for a
    /// day.
    @Test(arguments: [true, false]) func whatOneTakesOutIsGoneForBoth(isKnown: Bool) throws {
        let (one, two, id) = try two(), since = Self.now + 500
        try one.store.shut(trap: id, since: since, worldID: Self.world)
        if isKnown { try two.store.shut(trap: id, since: since, worldID: Self.world) }
        try one.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + 600)
        try two.store.take(in: one.store.shared(worldID: Self.world))
        if !isKnown { try two.store.shut(trap: id, since: since, worldID: Self.world) }
        #expect(try trap(two) == Trap(id: id, place: Self.place, since: Self.now + 600, isShut: false))
        try exchange(one, two)
        #expect(try trap(one)?.isShut == false && carried(two) == .none)
    }

    /// **Nobody loses anything.** Both of them took it out while they were out of touch, and both have the meat. The trap is set since the later one of them.
    @Test func bothTakeItOut() throws {
        let (one, two, id) = try two()
        for (phone, at) in [(one, 620.0), (two, 600)] {
            try phone.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
            try phone.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + at)
        }
        try exchange(one, two)
        #expect(try trap(two) == Trap(id: id, place: Self.place, since: Self.now + 620, isShut: false))
        #expect(try carried(one) == Stock(wood: 2, meat: 2) && carried(two) == Self.meat)
    }

    /// The one has slept, and there was something in it in the morning. So there is for the other one.
    @Test func whatTheNightHasBroughtIsForBoth() throws {
        let (one, two, id) = try two()
        try one.store.shut(trap: id, since: Self.now + 90, worldID: Self.world)
        try exchange(one, two)
        #expect(try trap(two) == Trap(id: id, place: Self.place, since: Self.now + 90, isShut: true))
    }

    /// Gone is gone, and whoever had the hare out of it meanwhile has that.
    @Test func itIsTakenDownAndEmptiedAtOnce() throws {
        let (one, two, id) = try two()
        #expect(try one.store.takeDown(trap: id, givingBack: TrapRules.price, worldID: Self.world, now: Self.now + 400))
        try two.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
        try two.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + 900)
        try exchange(one, two)
        #expect(try trap(one) == nil && trap(two) == nil && carried(two) == Self.meat && carried(one) == Stock(wood: 8))
    }

    /// **A clock that is behind does not bring the hare back.** What somebody does comes after what they have found.
    @Test func aClockThatIsBehindDoesNoHarm() throws {
        let (one, two, id) = try two()
        try one.store.shut(trap: id, since: Self.now + 500, worldID: Self.world)
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try two.store.empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now - 3_600)
        try exchange(one, two)
        #expect(try trap(one)?.isShut == false)
    }

    /// Two rows for one trap are one trap, and whatever becomes of it becomes of both.
    @Test func itIsOneHoweverOftenItIsWrittenDown() throws {
        let (phone, id) = try phone(), context = ModelContext(phone.container)
        context.insert(FarshorePlacement(id: id, worldID: Self.world, kind: .trap, x: Self.place.x, z: Self.place.z, yaw: Self.place.yaw, createdAt: Self.now))
        try context.save()
        #expect(try phone.again().traps(worldID: Self.world).count == 1)
        try phone.again().shut(trap: id, since: Self.now + 500, worldID: Self.world)
        #expect(try phone.again().livePlacements(worldID: Self.world, of: [.sprung]).count == 2)
        try phone.again().empty(trap: id, for: Self.meat, worldID: Self.world, now: Self.now + 600)
        #expect(try phone.again().livePlacements(worldID: Self.world, of: [.trap]).map(\.updatedAt) == [Self.now + 600, Self.now + 600])
        #expect(try phone.again().takeDown(trap: id, givingBack: .none, worldID: Self.world, now: Self.now + 700))
        #expect(try phone.again().traps(worldID: Self.world).isEmpty)
    }
}
