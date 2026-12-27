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
        #expect(try next.shelters(among: 0..<1_000, worldID: world) == [built])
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
        #expect(try store.shelters(among: 0..<1_000, worldID: world) == [BuiltShelter(id: one, place: Self.place, logs: [Self.log(0), Self.log(3)]), BuiltShelter(id: two, place: other, logs: [Self.log(1), Self.log(2)])])
    }

    /// **Taken down it is gone for good, and all of its wood is there again.**
    @Test func takenDownItIsLogsAgain() throws {
        let (store, container, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        try store.build(Self.log(1), into: id, worldID: world, now: Self.now + 1)
        let lie = [Self.names[4]: FelledTree.Log(x: 243, z: 266, yaw: 1), Self.names[1]: FelledTree.Log(x: 244, z: 265, yaw: -2)]
        try store.takeDown(id, leaving: lie, worldID: world, now: Self.now + 2)
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.shelters(among: 0..<1_000, worldID: world).isEmpty)
        let there = try lying(next, world)
        #expect(there.count == Self.names.count)
        #expect(there[Self.names[4]] == lie[Self.names[4]] && there[Self.names[1]] == lie[Self.names[1]])
        // A mark in its place, for whoever has not heard of that yet.
        let rows = try ModelContext(container).fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id }))
        #expect(rows.map(\.deletedAt) == [Self.now + 2])
        // It cannot be taken down twice, and the same logs make another one.
        #expect(throws: WorldStoreError.self) { try store.takeDown(id, leaving: lie, worldID: world, now: Self.now + 3) }
        #expect(try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now + 4) != id)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(4)]])
    }

    /// It is in one place at a time.
    @Test func aLogInAShelterIsNothingElse() throws {
        let (store, _, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now), name = Self.names[4]
        #expect(throws: WorldStoreError.self) { try store.move(name, to: FelledTree.Log(x: 1, z: 1, yaw: 0), worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.burn(name, worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.build(Self.log(4), into: id, worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.begin(Shelter.Place(x: 9, z: 9, yaw: 0), with: Self.log(4), worldID: world, now: Self.now + 1) }
        #expect(throws: WorldStoreError.self) { try store.build(Self.log(5), into: UUID(), worldID: world, now: Self.now + 1) }
        #expect(try store.shelters(among: 0..<1_000, worldID: world) == [BuiltShelter(id: id, place: Self.place, logs: [Self.log(4)])])
        #expect(try lying(store, world)[Self.names[5]] == Self.trees[2].logs[0])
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

    /// Another phone has taken it down without having heard of the last log. That lies where the shelter was, and is not lost.
    @Test func aLogWhoseShelterIsGoneLiesThere() throws {
        let (store, _, world) = try withLogs(), id = try store.begin(Self.place, with: Self.log(4), worldID: world, now: Self.now)
        try store.build(Self.log(1), into: id, worldID: world, now: Self.now + 1)
        try store.takeDown(id, leaving: [Self.names[4]: FelledTree.Log(x: 1, z: 2, yaw: 3)], worldID: world, now: Self.now + 2)
        let there = try lying(store, world)[Self.names[1]]
        #expect(there?.x == Self.place.x && there?.z == Self.place.z)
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
        try store.takeDown(id, leaving: [Self.names[4]: FelledTree.Log(x: 1, z: 2, yaw: 3), Self.names[1]: FelledTree.Log(x: 1, z: 2, yaw: 3)], worldID: world, now: Self.now + 2)
        #expect(saves == [2, 1, 3])
    }

    /// Two copies of a log, off two phones: both go into it, or the older one would have it back where it was.
    @Test func everyCopyOfALogGoesIntoIt() throws {
        let (store, _, world) = try withLogs()
        try store.fell(Self.trees[0], worldID: world, now: Self.now - 60)
        let id = try store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now + 1)
        #expect(try store.shelters(among: 0..<1_000, worldID: world).map(\.logs) == [[Self.log(0)]])
        #expect(try lying(store, world)[Self.names[0]] == nil)
        try store.takeDown(id, leaving: [Self.names[0]: FelledTree.Log(x: 5, z: 6, yaw: 0)], worldID: world, now: Self.now + 2)
        #expect(try lying(store, world)[Self.names[0]] == FelledTree.Log(x: 5, z: 6, yaw: 0))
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

    /// A disk that is full: nothing is begun, nothing is built, nothing is taken down.
    @Test func whatCannotBeSavedHasNotHappened() throws {
        let kept = try UnwritableStore(fireAtX: 1, z: 1, with: .none, felled: UnwritableStore.felled), log = BuiltShelter.Log(name: LogName(tree: 7, n: 0), isThinUp: true)
        for _ in 0..<2 {
            #expect(throws: (any Error).self) { try kept.store.begin(Self.place, with: log, worldID: kept.worldID, now: Self.now) }
            #expect(try kept.store.shelters(among: 0..<100, worldID: kept.worldID).isEmpty)
            #expect(try kept.store.felled(among: 0..<100, worldID: kept.worldID) == [UnwritableStore.felled])
        }
    }
}
