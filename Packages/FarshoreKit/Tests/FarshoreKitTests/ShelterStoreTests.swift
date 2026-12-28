import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What is written down of a shelter, and of the logs that it is made of.
struct ShelterStoreTests {
    private func storeAndContainer() throws -> (store: WorldStore, container: ModelContainer) {
        let container = try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        return (WorldStore(context: ModelContext(container)), container)
    }

    private static let place = Shelter.Place(x: 244.3, z: 266.1, yaw: 2.4), now = Date(timeIntervalSince1970: 1_800_000_000)
    /// Three trees with eight logs, and what each of those was called.
    private static let trees = [7, 40, 659].map { tree in
        FelledTree(tree: tree, mark: SIMD2(Double(tree), 30), way: 0.8, logs: (0..<(tree == 7 ? 2 : 3)).map { FelledTree.Log(x: Double(tree) + Double($0), z: 34, yaw: 0.2) })
    }
    private static let names = trees.flatMap { tree in tree.logs.indices.map { LogName(tree: tree.tree, n: $0) } }
    private static func log(_ i: Int, isThinUp: Bool = true) -> BuiltShelter.Log { BuiltShelter.Log(name: names[i], isThinUp: isThinUp) }

    private func withLogs() throws -> (store: WorldStore, container: ModelContainer, world: UUID) {
        let (store, container) = try storeAndContainer(), world = UUID()
        for tree in Self.trees { try store.fell(tree, worldID: world, now: Self.now) }
        return (store, container, world)
    }
    /// What there is, whenever somebody was there last: that is in `whenSomebodyWasThereLast`.
    private func built(_ store: WorldStore, _ world: UUID) throws -> [BuiltShelter] {
        try store.shelters(among: 0..<1_000, worldID: world).map { BuiltShelter(id: $0.id, place: $0.place, logs: $0.logs) }
    }
    private func lying(_ store: WorldStore, _ world: UUID) throws -> [LogName: FelledTree.Log] {
        var all: [LogName: FelledTree.Log] = [:]
        for tree in try store.felled(among: 0..<1_000, worldID: world) { for (n, log) in tree.logs.enumerated() { all[LogName(tree: tree.tree, n: n)] = log } }
        return all
    }

    /// **It stands there tomorrow,** half done or done, and out of the same logs in the same order. Those are not lying about any more.
    @Test func whatIsBuiltStandsThereForWhoeverOpensTheIslandNext() throws {
        let (store, container, world) = try withLogs()
        #expect(try store.shelters(among: 0..<1_000, worldID: world).isEmpty)
        let id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now + 10)
        for (n, i) in [1, 6, 0].enumerated() { try store.build(Self.log(i, isThinUp: n == 1), into: id, worldID: world, now: Self.now + 20 + Double(n)) }
        let next = WorldStore(context: ModelContext(container))
        let built = BuiltShelter(id: id, place: Self.place, logs: [Self.log(4), Self.log(1, isThinUp: false), Self.log(6), Self.log(0, isThinUp: false)])
        #expect(try self.built(next, world) == [built])
        #expect(Set(try lying(next, world).keys) == Set([2, 3, 5, 7].map { Self.names[$0] }))
        #expect(try next.shelters(among: 0..<1_000, worldID: UUID()).isEmpty)
    }

    /// What a log is in it comes from the order alone. A phone whose clock was set back in between would come back to another shelter.
    @Test func theOrderDoesNotDependOnTheClock() throws {
        let (store, _, world) = try withLogs()
        let id = try store.begin(Self.place, with: Self.log(3), worldID: world, now: Self.now)
        for (i, later) in [(5, 0.0), (0, -9_000), (7, -500_000), (2, 60)] { try store.build(Self.log(i), into: id, worldID: world, now: Self.now + later) }
        #expect(try store.shelters(among: 0..<1_000, worldID: world).first?.logs == [3, 5, 0, 7, 2].map { Self.log($0) })
    }

    /// Each keeps its own.
    @Test func twoShelters() throws {
        let (store, _, world) = try withLogs(), other = Shelter.Place(x: 100, z: 90, yaw: 0)
        let one = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now), two = try store.begin(other, with: Self.log(1), worldID: world, now: Self.now + 5)
        try store.build(Self.log(2), into: two, worldID: world, now: Self.now + 6)
        try store.build(Self.log(3), into: one, worldID: world, now: Self.now + 7)
        #expect(one != two)
        #expect(try built(store, world) == [BuiltShelter(id: one, place: Self.place, logs: [Self.log(0), Self.log(3)]), BuiltShelter(id: two, place: other, logs: [Self.log(1), Self.log(2)])])
    }

    /// **Where they built or slept last is where they are at home** (`Home`), and so that is known of each of them. A clock that was set back does not
    /// make it any earlier.
    @Test func whenSomebodyWasThereLast() throws {
        let (store, container, world) = try withLogs(), one = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now)
        let two = try store.begin(Shelter.Place(x: 100, z: 90, yaw: 0), with: Self.log(1), worldID: world, now: Self.now + 5)
        func used() throws -> [UUID: Date] {
            let all = try WorldStore(context: ModelContext(container)).shelters(among: 0..<1_000, worldID: world)
            return Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.used) })
        }
        #expect(try used() == [one: Self.now, two: Self.now + 5])
        try store.build(Self.log(2), into: one, worldID: world, now: Self.now + 20)
        #expect(try used() == [one: Self.now + 20, two: Self.now + 5])
        try store.sleep(in: two, worldID: world, now: Self.now + 60)
        for id in [one, two] { try store.sleep(in: id, worldID: world, now: Self.now - 900) }
        #expect(try used() == [one: Self.now + 20, two: Self.now + 60])
        // It is the same shelter as before, and what is in it can come out again.
        #expect(try built(store, world) == [BuiltShelter(id: one, place: Self.place, logs: [Self.log(0), Self.log(2)]), BuiltShelter(id: two, place: Shelter.Place(x: 100, z: 90, yaw: 0), logs: [Self.log(1)])])
        try store.move(Self.names[2], to: FelledTree.Log(x: 1, z: 2, yaw: 3), worldID: world, now: Self.now + 70)
        #expect(throws: WorldStoreError.self) { try store.sleep(in: UUID(), worldID: world, now: Self.now) }
    }

    /// Two copies of a shelter, off two phones, are one shelter, and whoever slept in either of them was there.
    @Test func whoWasAtEitherCopyWasThere() throws {
        let (store, container, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now)
        for (since, until) in [(-5.0, 30.0), (5, 60)] {
            let context = ModelContext(container), copy = FarshorePlacement(id: id, worldID: world, kind: .shelter, x: Self.place.x, z: Self.place.z, yaw: Self.place.yaw, createdAt: Self.now + since)
            copy.updatedAt = Self.now + until
            context.insert(copy)
            try context.save()
            let all = try WorldStore(context: ModelContext(container)).shelters(among: 0..<1_000, worldID: world)
            #expect(all.map(\.id) == [id] && all.map(\.used) == [Self.now + until])
        }
    }

    /// **It comes apart the way it went together, and its wood is there again,** where it was put down or on a fire. With its last log it is gone for good.
    @Test func takenApartItIsLogsAgain() throws {
        let (store, container, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        for (n, i) in [1, 6].enumerated() { try store.build(Self.log(i), into: id, worldID: world, now: Self.now + 1 + Double(n)) }
        let spot = FelledTree.Log(x: 243, z: 266, yaw: 1), other = FelledTree.Log(x: 244, z: 265, yaw: -2)
        try store.move(Self.names[6], to: spot, worldID: world, now: Self.now + 5)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(4), Self.log(1)]])
        try store.burn(Self.names[1], worldID: world, now: Self.now + 6)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(4)]])
        try store.move(Self.names[4], to: other, worldID: world, now: Self.now + 7)
        let next = WorldStore(context: ModelContext(container)), there = try lying(next, world)
        #expect(try next.shelters(among: 0..<1_000, worldID: world).isEmpty)
        #expect(there.count == Self.names.count - 1 && there[Self.names[6]] == spot && there[Self.names[4]] == other && there[Self.names[1]] == nil)
        // A mark in its place, for whoever has not heard of that yet.
        let rows = try ModelContext(container).fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id }))
        #expect(rows.map(\.deletedAt) == [Self.now + 7])
        // And the same logs make another one.
        #expect(try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now + 8) != id)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(4)]])
    }

    /// The only log of one is all of it: on a fire it takes the shelter along.
    @Test func withItsLastLogOnAFireItIsGone() throws {
        let (store, _, world) = try withLogs()
        _ = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        try store.burn(Self.names[4], worldID: world, now: Self.now + 1)
        #expect(try store.livePlacements(worldID: world, of: [.shelter, .built]).isEmpty)
    }

    /// Off one shelter and into another, or back into the same one.
    @Test func aLogGoesFromOneShelterIntoAnother() throws {
        let (store, _, world) = try withLogs(), other = Shelter.Place(x: 100, z: 90, yaw: 0)
        let one = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now)
        try store.build(Self.log(2), into: one, worldID: world, now: Self.now + 1)
        // The other way round, and with a clock that is behind.
        try store.build(Self.log(2, isThinUp: false), into: one, worldID: world, now: Self.now - 50)
        #expect(try built(store, world) == [BuiltShelter(id: one, place: Self.place, logs: [Self.log(0), Self.log(2, isThinUp: false)])])
        let two = try store.begin(other, with: Self.log(2), worldID: world, now: Self.now + 2)
        #expect(try built(store, world) == [BuiltShelter(id: one, place: Self.place, logs: [Self.log(0)]), BuiltShelter(id: two, place: other, logs: [Self.log(2)])])
        // The only one of it, back where it was: the shelter is still that one.
        try store.build(Self.log(0, isThinUp: false), into: one, worldID: world, now: Self.now + 3)
        #expect(try built(store, world).first == BuiltShelter(id: one, place: Self.place, logs: [Self.log(0, isThinUp: false)]))
        // And into the other one, which leaves nothing of it.
        try store.build(Self.log(0), into: two, worldID: world, now: Self.now + 4)
        #expect(try built(store, world) == [BuiltShelter(id: two, place: other, logs: [Self.log(2), Self.log(0)])])
        #expect(try lying(store, world).count == Self.names.count - 2)
    }

    /// What holds the others up stays where it is: without it they would all be something else.
    @Test func onlyTheLastOneComesOutOfAShelter() throws {
        let (store, _, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now), name = Self.names[4]
        try store.build(Self.log(5), into: id, worldID: world, now: Self.now)
        #expect(throws: WorldStoreError.self) { try store.move(name, to: FelledTree.Log(x: 1, z: 1, yaw: 0), worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.burn(name, worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.build(Self.log(4), into: id, worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.begin(Shelter.Place(x: 9, z: 9, yaw: 0), with: Self.log(4), worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.build(Self.log(6), into: UUID(), worldID: world, now: Self.now + 1) }
        #expect(try built(store, world) == [BuiltShelter(id: id, place: Self.place, logs: [Self.log(4), Self.log(5)])])
        #expect(try lying(store, world)[Self.names[6]] == Self.trees[2].logs[1])
    }

    /// A log that has burnt makes no shelter, and there is none without it.
    @Test func thereIsNoShelterWithoutItsLog() throws {
        let (store, _, world) = try withLogs()
        try store.burn(Self.names[2], worldID: world, now: Self.now)
        #expect(throws: WorldStoreError.self) { try store.begin(Self.place, with: Self.log(2), worldID: world, now: Self.now + 1) }
        #expect(try store.shelters(among: 0..<1_000, worldID: world).isEmpty)
        // And neither does that one come to be with the next save.
        try store.gather(Stock(wood: 1), worldID: world, now: Self.now + 2)
        #expect(try store.livePlacements(worldID: world, of: [.shelter]).isEmpty)
    }

    /// Another phone has taken it apart without having heard of the last logs. Those lie where the shelter was, for anybody to pick up.
    @Test func aLogWhoseShelterIsGoneLiesThere() throws {
        let (store, _, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        for i in [1, 2] { try store.build(Self.log(i), into: id, worldID: world, now: Self.now + Double(i)) }
        let shelter = try #require(try store.livePlacements(worldID: world, of: [.shelter]).first)
        try store.remove(shelter, now: Self.now + 4)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).isEmpty)
        for i in [1, 2, 4] {
            let there = try lying(store, world)[Self.names[i]]
            #expect(there?.x == Self.place.x && there?.z == Self.place.z)
        }
        try store.move(Self.names[1], to: FelledTree.Log(x: 1, z: 2, yaw: 3), worldID: world, now: Self.now + 5)
        #expect(try lying(store, world)[Self.names[1]] == FelledTree.Log(x: 1, z: 2, yaw: 3))
    }

    /// **Every step is one save.** With two, a phone that goes flat in between has a log less, or one twice.
    @Test func everyStepIsOneSave() throws {
        let (store, container, world) = try withLogs()
        nonisolated(unsafe) var saves: [Int] = []
        let token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
            guard let context = note.object as? ModelContext, context.container === container else { return }
            saves.append([ModelContext.NotificationKey.insertedIdentifiers, .updatedIdentifiers].reduce(0) { $0 + ((note.userInfo?[$1.rawValue] as? [PersistentIdentifier])?.count ?? 0) })
        }
        defer { NotificationCenter.default.removeObserver(token) }
        let id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        #expect(saves == [2])
        try store.build(Self.log(1), into: id, worldID: world, now: Self.now + 1)
        #expect(saves == [2, 1])
        try store.sleep(in: id, worldID: world, now: Self.now + 2)
        #expect(saves == [2, 1, 1])
        try store.move(Self.names[1], to: FelledTree.Log(x: 1, z: 2, yaw: 3), worldID: world, now: Self.now + 3)
        #expect(saves == [2, 1, 1, 1])
        try store.move(Self.names[4], to: FelledTree.Log(x: 1, z: 2, yaw: 3), worldID: world, now: Self.now + 4)
        #expect(saves == [2, 1, 1, 1, 2])
    }

    /// Two copies of a log, off two phones: both go into it, or the older one would have it back where it was.
    @Test func everyCopyOfALogGoesIntoIt() throws {
        let (store, _, world) = try withLogs()
        try store.fell(Self.trees[0], worldID: world, now: Self.now - 60)
        _ = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now + 1)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(0)]])
        #expect(try lying(store, world)[Self.names[0]] == nil)
        try store.move(Self.names[0], to: FelledTree.Log(x: 5, z: 6, yaw: 0), worldID: world, now: Self.now + 2)
        #expect(try lying(store, world)[Self.names[0]] == FelledTree.Log(x: 5, z: 6, yaw: 0))
        #expect(try store.livePlacements(worldID: world, of: [.shelter, .built]).isEmpty)
    }

    /// **Two phones cut down the same tree, and one of them has put a log of it into a shelter** before it hears of the other. That log is where somebody
    /// put it last, whoever cut the tree down first, and it is there for all who ask: it does not lie about as well.
    @Test(arguments: [-500.0, 0, 5, 500]) func aLogIsWhereItWasPutLast(_ later: Double) throws {
        let (store, container, world) = try withLogs(), name = Self.names[4], id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now + 10)
        let context = ModelContext(container), tree = FarshorePlacement.treeID(name.tree, worldID: world)
        context.insert(FarshorePlacement(id: tree, worldID: world, kind: .felled, x: 40, z: 31, yaw: 1, createdAt: Self.now + later))
        for n in 0..<3 { context.insert(FarshorePlacement(id: FarshorePlacement.logID(n, of: tree), worldID: world, kind: .log, x: 48, z: 50 + Double(n), yaw: 0, createdAt: Self.now + later)) }
        try context.save()

        let next = WorldStore(context: ModelContext(container)), others = try lying(next, world)
        #expect(try built(next, world) == [BuiltShelter(id: id, place: Self.place, logs: [Self.log(4)])])
        #expect(others[name] == nil && others.count == Self.names.count - 1)
        // Those that nobody has touched belong to the tree that was there first.
        if later != 0 { #expect(others[Self.names[2]]?.x == (later < 0 ? 48 : Self.trees[1].logs[0]?.x)) }
        // It holds another one, and comes out again after that.
        try next.build(Self.log(0), into: id, worldID: world, now: Self.now + 20)
        #expect(throws: WorldStoreError.self) { try next.move(name, to: .init(x: 1, z: 2, yaw: 0), worldID: world, now: Self.now + 30) }
        try next.burn(Self.names[0], worldID: world, now: Self.now + 40)
        try next.move(name, to: .init(x: 1, z: 2, yaw: 0), worldID: world, now: Self.now + 50)
        #expect(try next.shelters(among: 0..<1_000, worldID: world).isEmpty)
        #expect(try lying(next, world)[name] == .init(x: 1, z: 2, yaw: 0))
        #expect(try next.livePlacements(worldID: world, of: [.shelter]).isEmpty, "there is one without a log")
    }

    /// The other phone has had it out of there since. What is left is no shelter: nobody could see it, and it would be one of three.
    @Test func aShelterWithoutALogIsNone() throws {
        let (store, container, world) = try withLogs(), other = Shelter.Place(x: 90, z: 80, yaw: 0)
        _ = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now + 10)
        let still = try store.begin(other, with: Self.log(1), worldID: world, now: Self.now + 12)
        let context = ModelContext(container), row = FarshorePlacement(id: FarshorePlacement.logID(Self.names[4].n, of: FarshorePlacement.treeID(Self.names[4].tree, worldID: world)), worldID: world, kind: .log, x: 5, z: 6, yaw: 0, createdAt: Self.now)
        row.updatedAt = Self.now + 60
        context.insert(row)
        try context.save()
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.shelters(among: 0..<1_000, worldID: world).map(\.id) == [still])
        #expect(try lying(next, world)[Self.names[4]] == .init(x: 5, z: 6, yaw: 0))
    }

    /// The words are in stores on phones, and so they stay what they are. A build before this one keeps them and shows nothing.
    @Test func whatItIsCalledInTheStoreStaysThat() throws {
        let (store, _, world) = try withLogs()
        _ = try store.begin(Self.place, with: Self.log(4, isThinUp: false), worldID: world, now: Self.now)
        let rows = try store.livePlacements(worldID: world), log = try #require(rows.first { $0.kind == "built" }), shelter = try #require(rows.first { $0.kind == "shelter" })
        #expect(log.id == FarshorePlacement.logID(Self.names[4].n, of: FarshorePlacement.treeID(Self.names[4].tree, worldID: world)))
        #expect(log.x == shelter.x && log.z == shelter.z && log.yaw == .pi)
        #expect(shelter.x == Self.place.x && shelter.z == Self.place.z && shelter.yaw == Self.place.yaw)
    }

    /// A disk that is full: nothing is begun.
    @Test func whatCannotBeSavedHasNotHappened() throws {
        let kept = try UnwritableStore(fireAtX: 1, z: 1, with: .none, felled: UnwritableStore.felled), log = BuiltShelter.Log(name: LogName(tree: 7, n: 0), isThinUp: true)
        for _ in 0..<2 {
            #expect(throws: (any Error).self) { try kept.store.begin(Self.place, with: log, worldID: kept.worldID, now: Self.now) }
            #expect(try kept.store.shelters(among: 0..<100, worldID: kept.worldID).isEmpty)
            #expect(try kept.store.felled(among: 0..<100, worldID: kept.worldID) == [UnwritableStore.felled])
        }
    }
}
