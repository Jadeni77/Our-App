import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// The only place that knows what "live" means. Everything above it asks;
/// nothing above it filters `deletedAt` for itself, because the moment two
/// callers do that independently one of them will forget.
struct WorldStoreTests {
    private func store() throws -> WorldStore {
        try storeAndContainer().store
    }

    /// The container as well, for a test that has to see past `WorldStore`'s
    /// live filter: the store will not show a tombstone, so "marked, not
    /// deleted" can only be read by a context of its own.
    private func storeAndContainer() throws -> (store: WorldStore, container: ModelContainer) {
        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        return (store: WorldStore(context: ModelContext(container)), container: container)
    }

    /// A row as a device would hold it, unattached to any store: which of
    /// several rows wins is a function of the rows, not of what SQLite does.
    private func row(_ id: UUID, x: Double, z: Double = 0, yaw: Double = 0,
                     at created: TimeInterval) -> FarshorePlacement {
        FarshorePlacement(id: id, worldID: UUID(), kind: .campfire, x: x, z: z, yaw: yaw,
                          createdAt: Date(timeIntervalSince1970: created))
    }

    private func permutations<T>(_ items: [T]) -> [[T]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { index -> [[T]] in
            var rest = items
            let head = rest.remove(at: index)
            return permutations(rest).map { [head] + $0 }
        }
    }

    /// **Idempotent, and it has to be.** `world(islandAsset:)` runs on every
    /// launch. If it wrote a row each time, a week of play would leave seven
    /// worlds and six of them holding placements nobody can see.
    @Test func theWorldIsCreatedOnceAndFoundThereafter() throws {
        let store = try store()
        let first = try store.world(islandAsset: "farshore-01")
        let second = try store.world(islandAsset: "farshore-01")
        #expect(first.id == second.id)
        #expect(first.persistentModelID == second.persistentModelID)
    }

    @Test func placingWritesALiveRow() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        _ = try store.place(kind: .campfire, x: 10, z: 20, worldID: world.id, now: Date())

        let live = try store.livePlacements(worldID: world.id)
        #expect(live.count == 1)
        #expect(live.first?.placementKind == .campfire)
        #expect(live.first?.x == 10)
    }

    /// **Removal is a tombstone, not a delete** (P21). The row stays so that
    /// slice 6 can tell "I tore this down" apart from "I have never heard of
    /// this", which is the difference between a shelter staying gone and a
    /// shelter coming back from a device that was offline.
    @Test func removingTombstonesTheRowRatherThanDeletingIt() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world.id, now: Date())

        try store.remove(fire, now: Date())

        #expect(try store.livePlacements(worldID: world.id).isEmpty)
        #expect(fire.deletedAt != nil)
    }

    /// Placements belong to their world. Trivially true with one world, and
    /// the filter is what stops it becoming false the day there are two.
    @Test func placementsFromAnotherWorldAreNotReturned() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        _ = try store.place(kind: .campfire, x: 1, z: 2, worldID: world.id, now: Date())
        _ = try store.place(kind: .campfire, x: 3, z: 4, worldID: UUID(), now: Date())

        #expect(try store.livePlacements(worldID: world.id).count == 1)
    }

    /// Oldest first, because `PlacementRules.homeFire` reads position zero and
    /// "you wake at your camp" must not depend on fetch order.
    ///
    /// Three placements, inserted out of `createdAt` order and in a sequence
    /// that does not match insertion order either (middle, newest, oldest) —
    /// two placements left this discriminating only against a sort that
    /// happened to reverse insertion order; three in a shuffled order rules
    /// out every accidental order (insertion order, reverse insertion order,
    /// primary-key order) which two data points cannot.
    @Test func livePlacementsComeBackOldestFirst() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        let old = Date(timeIntervalSince1970: 1_000)
        let middle = Date(timeIntervalSince1970: 2_000)
        let new = Date(timeIntervalSince1970: 3_000)
        _ = try store.place(kind: .campfire, x: 2, z: 2, worldID: world.id, now: middle)
        _ = try store.place(kind: .campfire, x: 9, z: 9, worldID: world.id, now: new)
        _ = try store.place(kind: .campfire, x: 1, z: 1, worldID: world.id, now: old)

        let live = try store.livePlacements(worldID: world.id)
        #expect(live.map(\.x) == [1, 2, 9])
    }

    // MARK: - Ids, and rows that share one

    /// The id a placement is written with is the one it is given — which is
    /// all the spawn fire's convergence rests on.
    @Test func placingWithAnIdWritesThatId() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        let id = UUID()

        let placed = try store.place(kind: .campfire, x: 1, z: 2, worldID: world.id,
                                     id: id, now: Date())

        #expect(placed.id == id)
        #expect(try store.livePlacements(worldID: world.id).map(\.id) == [id])
    }

    /// **And with none given, every placement is its own.** The same world,
    /// the same spot and the same instant, twice: two ids. This is what a
    /// built fire gets, and the reason it must not be derived is in
    /// `FarshorePlacement.spawnFireID`.
    @Test func placingWithoutAnIdWritesAFreshOneEachTime() throws {
        let store = try store()
        let world = try store.world(islandAsset: "farshore-01")
        let moment = Date(timeIntervalSince1970: 1_000)

        let first = try store.place(kind: .campfire, x: 1, z: 2, worldID: world.id, now: moment)
        let second = try store.place(kind: .campfire, x: 1, z: 2, worldID: world.id, now: moment)

        #expect(first.id != second.id)
        #expect(try store.livePlacements(worldID: world.id).count == 2)
    }

    /// **Removing a placement removes every row that is that placement.** Put
    /// out a fire that two devices both wrote and tombstone one copy, and the
    /// next read finds the other: the fire is burning still.
    ///
    /// Both stay in the store, marked — a tombstone, not a delete (P21) — and a
    /// row with a different id is none of its business.
    @Test func removingTombstonesEveryRowThatSharesTheId() throws {
        let (store, container) = try storeAndContainer()
        let world = try store.world(islandAsset: "farshore-01")
        let shared = UUID()
        let bystander = try store.place(kind: .campfire, x: 50, z: 50, worldID: world.id,
                                        now: Date(timeIntervalSince1970: 1_000))
        let first = try store.place(kind: .campfire, x: 1, z: 1, worldID: world.id,
                                    id: shared, now: Date(timeIntervalSince1970: 2_000))
        _ = try store.place(kind: .campfire, x: 1, z: 1, worldID: world.id,
                            id: shared, now: Date(timeIntervalSince1970: 3_000))
        let bystanderID = bystander.id

        try store.remove(first, now: Date(timeIntervalSince1970: 4_000))

        #expect(try store.livePlacements(worldID: world.id).map(\.id) == [bystanderID])
        let copies = try ModelContext(container).fetch(
            FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == shared }))
        #expect(copies.count == 2)
        #expect(copies.allSatisfy { $0.deletedAt != nil })
    }

    /// A copy that was already torn down keeps the moment it was torn down. A
    /// fire put out, written again under the same id and put out once more has
    /// two tombstones, and the second does not rewrite the first — which, on a
    /// mirrored row, would also be a needless write to someone's iCloud.
    @Test func removingLeavesAnAlreadyTombstonedRowAsItWas() throws {
        let (store, container) = try storeAndContainer()
        let world = try store.world(islandAsset: "farshore-01")
        let id = UUID()
        let earlier = try store.place(kind: .campfire, x: 1, z: 1, worldID: world.id,
                                      id: id, now: Date(timeIntervalSince1970: 1_000))
        try store.remove(earlier, now: Date(timeIntervalSince1970: 2_000))
        let later = try store.place(kind: .campfire, x: 1, z: 1, worldID: world.id,
                                    id: id, now: Date(timeIntervalSince1970: 3_000))

        try store.remove(later, now: Date(timeIntervalSince1970: 4_000))

        let rows = try ModelContext(container).fetch(FetchDescriptor<FarshorePlacement>(
            predicate: #Predicate { $0.id == id }, sortBy: [SortDescriptor(\.createdAt)]))
        #expect(rows.map(\.deletedAt) == [Date(timeIntervalSince1970: 2_000),
                                          Date(timeIntervalSince1970: 4_000)])
    }

    // MARK: - Wood and stone

    /// **Worked out, never kept** (F5): everything gathered, less everything used.
    @Test func whatThereIsIsWhatWasGatheredLessWhatWasUsed() throws {
        let store = try store(), world = UUID(), now = Date()
        #expect(try store.stock(worldID: world) == .none)
        try store.gather(Stock(wood: 1), worldID: world, now: now)
        try store.gather(Stock(wood: 1), worldID: world, now: now)
        try store.gather(Stock(stone: 3), worldID: world, now: now)
        #expect(try store.stock(worldID: world) == Stock(wood: 2, stone: 3))
        try store.spend(Stock(wood: 1), worldID: world, now: now)
        #expect(try store.stock(worldID: world) == Stock(wood: 1, stone: 3))
    }

    /// Only ever added to. A record that could be changed is one that two phones could
    /// change differently.
    @Test func everyStickIsARecordOfItsOwn() throws {
        let (store, container) = try storeAndContainer()
        let world = UUID(), now = Date(timeIntervalSince1970: 5_000)
        try store.gather(Stock(wood: 1), worldID: world, now: now)
        try store.gather(Stock(wood: 1), worldID: world, now: now)
        try store.spend(Stock(wood: 1), worldID: world, now: now)
        let context = ModelContext(container)
        let gathered = try context.fetch(FetchDescriptor<FarshoreGather>()), spent = try context.fetch(FetchDescriptor<FarshoreSpend>())
        #expect(gathered.map(\.amount) == [1, 1] && gathered.allSatisfy { $0.createdAt == now && $0.kind == "wood" })
        // And none for the kind there was nothing of.
        #expect(spent.map(\.kind) == ["wood"])
    }

    @Test func whatIsOnAnotherIslandIsNotCounted() throws {
        let store = try store(), here = UUID(), there = UUID(), now = Date()
        try store.gather(Stock(wood: 3, stone: 3), worldID: there, now: now)
        try store.spend(Stock(stone: 1), worldID: there, now: now)
        try store.gather(Stock(wood: 1), worldID: here, now: now)
        #expect(try store.stock(worldID: here) == Stock(wood: 1))
        #expect(try store.stock(worldID: there) == Stock(wood: 3, stone: 2))
    }

    /// Written by a version that knows of something this one does not. It is not wood, and
    /// it is not lost either.
    @Test func aKindThisVersionDoesNotKnowIsLeftAlone() throws {
        let (store, container) = try storeAndContainer()
        let world = UUID(), context = ModelContext(container)
        let rope = FarshoreGather(worldID: world, supply: .wood, amount: 7, createdAt: Date()), used = FarshoreSpend(worldID: world, supply: .wood, amount: 3, createdAt: Date())
        rope.kind = "rope"
        used.kind = "rope"
        context.insert(rope)
        context.insert(used)
        try context.save()
        try store.gather(Stock(wood: 1), worldID: world, now: Date())
        #expect(try store.stock(worldID: world) == Stock(wood: 1))
        #expect(try ModelContext(container).fetch(FetchDescriptor<FarshoreGather>()).map(\.kind).sorted() == ["rope", "wood"])
        #expect(try ModelContext(container).fetch(FetchDescriptor<FarshoreSpend>()).map(\.kind) == ["rope"])
    }

    /// Two people can each spend the last of it while out of touch. The store says so, and
    /// who reads it makes nothing of it (`Stock.atLeastNothing`).
    @Test func moreCanBeUsedThanThereWas() throws {
        let store = try store(), world = UUID(), now = Date()
        try store.gather(Stock(wood: 1), worldID: world, now: now)
        try store.spend(Stock(wood: 2), worldID: world, now: now)
        #expect(try store.stock(worldID: world) == Stock(wood: -1))
    }

    @Test func buildingUsesWhatItCosts() throws {
        let store = try store(), world = UUID(), now = Date()
        try store.gather(Stock(wood: 6, stone: 6), worldID: world, now: now)
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, for: Stock(wood: 4, stone: 5), now: now)
        #expect(try store.livePlacements(worldID: world).map(\.id) == [fire.id])
        #expect(try store.stock(worldID: world) == Stock(wood: 2, stone: 1))
        // The one at the landing was there before anybody had anything.
        try store.place(kind: .campfire, x: 100, z: 2, worldID: world, now: now)
        #expect(try store.stock(worldID: world) == Stock(wood: 2, stone: 1))
    }

    /// The ring of stones goes back on whoever takes the fire away, and every fire has one.
    @Test func puttingAFireOutGivesTheStonesBack() throws {
        let store = try store(), world = UUID(), now = Date()
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, now: now), other = try store.place(kind: .campfire, x: 50, z: 2, worldID: world, now: now)
        try store.remove(fire, givingBack: Stock(stone: 5), now: now)
        #expect(try store.livePlacements(worldID: world).map(\.id) == [other.id])
        #expect(try store.stock(worldID: world) == Stock(stone: 5))
        try store.remove(other, givingBack: Stock(wood: 1, stone: 5), now: now)
        #expect(try store.stock(worldID: world) == Stock(wood: 1, stone: 10))
    }

    /// Asked twice about one fire. It was out already, and its stones are not lying there any
    /// more.
    @Test func aFireThatIsAlreadyOutGivesNothingBack() throws {
        let (store, container) = try storeAndContainer()
        let world = UUID(), now = Date()
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, now: now)
        for _ in 0..<2 { try store.remove(fire, givingBack: Stock(stone: 5), now: now) }
        #expect(try store.stock(worldID: world) == Stock(stone: 5))
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<FarshoreGather>()) == 1)
    }

    /// **Two phones, one island, and one fire that both of them put out** before either had
    /// heard of the other. There was one ring of stones, and once the two have come together
    /// both of them count it once, though they had not both had room for all of it. The one
    /// that put it out first is the one that counts, and if neither did, the one that got more.
    @Test(arguments: [60.0, 0]) func aFireThatTwoPhonesPutOutGivesItsStonesOnce(_ apart: Double) throws {
        let (here, container) = try storeAndContainer(), (there, other) = try storeAndContainer()
        let world = UUID(), fire = FarshorePlacement.spawnFireID(worldID: world), now = Date()
        for (store, stones, later) in [(here, 2, apart), (there, 5, 0)] {
            let row = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, id: fire, now: now)
            try store.remove(row, givingBack: Stock(stone: stones), now: now + later)
        }
        func bring(_ rows: [FarshoreGather], to container: ModelContainer) throws {
            let context = ModelContext(container)
            for row in rows {
                let copy = FarshoreGather(worldID: row.worldID, supply: .stone, amount: row.amount, createdAt: row.createdAt)
                copy.id = row.id
                context.insert(copy)
            }
            try context.save()
        }
        let ours = ModelContext(container), theirs = ModelContext(other)
        let mine = try ours.fetch(FetchDescriptor<FarshoreGather>()), yours = try theirs.fetch(FetchDescriptor<FarshoreGather>())
        try bring(mine, to: other)
        try bring(yours, to: container)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<FarshoreGather>()) == 2, "or this proves nothing")
        #expect(try here.stock(worldID: world) == Stock(stone: 5))
        #expect(try there.stock(worldID: world) == Stock(stone: 5))
    }

    // MARK: - One save

    /// What went into a file each time something was saved there.
    private final class Saves: @unchecked Sendable {
        private(set) var all: [[String]] = []
        private var token: (any NSObjectProtocol)?

        init(in container: ModelContainer) {
            token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] note in
                guard let context = note.object as? ModelContext, context.container === container else { return }
                let changed = [ModelContext.NotificationKey.insertedIdentifiers, .updatedIdentifiers].flatMap { note.userInfo?[$0.rawValue] as? [PersistentIdentifier] ?? [] }
                self?.all.append(changed.map(\.entityName).sorted())
            }
        }
        deinit { token.map(NotificationCenter.default.removeObserver) }
    }

    /// **A fire and what it cost are one save.** Two would leave a moment between them in
    /// which the phone can go flat: a fire for nothing, or nothing for a fire's worth of
    /// wood. And the same with a fire that is put out, and the stones that come back.
    @Test func aFireAndWhatItCostAreOneSave() throws {
        let (store, container) = try storeAndContainer()
        let world = UUID(), now = Date(), saves = Saves(in: container)
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, for: Stock(wood: 4, stone: 5), now: now)
        #expect(saves.all == [["FarshorePlacement", "FarshoreSpend", "FarshoreSpend"]])
        try store.remove(fire, givingBack: Stock(stone: 5), now: now)
        #expect(saves.all.dropFirst() == [["FarshoreGather", "FarshorePlacement"]])
    }

    // MARK: - Trees

    private static let slim = FelledTree(tree: 7, mark: SIMD2(31.4, 32.6), way: 0.8, logs: [.init(x: 33, z: 34, yaw: 0.8), .init(x: 34, z: 35.5, yaw: 0.7)])
    private static let big = FelledTree(tree: 659, mark: SIMD2(272, 275), way: -2.9, logs: [.init(x: 270, z: 273, yaw: -2.9), .init(x: 269.6, z: 271.4, yaw: -2.8), .init(x: 269, z: 269.8, yaw: -3)])

    /// Everything that is needed to have it lie there again tomorrow, and nothing about any other tree.
    @Test func whatIsCutDownStaysCutDown() throws {
        let (store, container) = try storeAndContainer(), world = UUID()
        #expect(try store.felled(among: 0..<2_000, worldID: world).isEmpty)
        try store.fell(Self.slim, worldID: world, now: Date())
        try store.fell(Self.big, worldID: world, now: Date())
        // Whoever opens it next.
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.felled(among: 0..<2_000, worldID: world) == [Self.slim, Self.big])
        // Of the trees that somebody asks about.
        #expect(try next.felled(among: [3, 659, 1_999], worldID: world) == [Self.big])
        #expect(try next.felled(among: 0..<2_000, worldID: UUID()).isEmpty)
    }

    /// One of its logs has been put on a fire. The others are still the ones they were.
    @Test func aLogThatIsGoneLeavesTheOthersWhereTheyAre() throws {
        let store = try store(), world = UUID()
        try store.fell(Self.big, worldID: world, now: Date())
        let middle = FarshorePlacement.logID(1, of: FarshorePlacement.treeID(Self.big.tree, worldID: world))
        try store.remove(try #require(try store.livePlacements(worldID: world).first { $0.id == middle }), now: Date())
        #expect(try store.felled(among: [659], worldID: world).first?.logs == [Self.big.logs[0], nil, Self.big.logs[2]])
    }

    private static let middle = LogName(tree: big.tree, n: 1), elsewhere = FelledTree.Log(x: 240.5, z: 260, yaw: 1.1)

    /// **A log lies where it was last put down**, for whoever opens the island next, and the others lie where
    /// they did.
    @Test func aLogLiesWhereItWasPutDown() throws {
        let (store, container) = try storeAndContainer(), world = UUID(), now = Date()
        try store.fell(Self.big, worldID: world, now: now)
        try store.move(Self.middle, to: Self.elsewhere, worldID: world, now: now + 9)
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.felled(among: [659], worldID: world).first?.logs == [Self.big.logs[0], Self.elsewhere, Self.big.logs[2]])
        // When that was is what two phones will have to go by.
        let id = FarshorePlacement.logID(1, of: FarshorePlacement.treeID(659, worldID: world))
        #expect(try next.livePlacements(worldID: world, of: [.log]).filter { $0.updatedAt == now + 9 && $0.createdAt == now }.map(\.id) == [id])
    }

    /// **What has burnt is gone**, and does not come back by being put down somewhere.
    @Test func aLogThatHasBurntIsGone() throws {
        let store = try store(), world = UUID(), now = Date()
        try store.fell(Self.big, worldID: world, now: now)
        try store.burn(Self.middle, worldID: world, now: now)
        #expect(try store.felled(among: [659], worldID: world).first?.logs == [Self.big.logs[0], nil, Self.big.logs[2]])
        #expect(throws: WorldStoreError.self) { try store.move(Self.middle, to: Self.elsewhere, worldID: world, now: now) }
        #expect(throws: WorldStoreError.self) { try store.burn(Self.middle, worldID: world, now: now) }
        #expect(throws: WorldStoreError.self) { try store.burn(LogName(tree: 3, n: 0), worldID: world, now: now) }
        #expect(try store.felled(among: [659], worldID: world).first?.logs == [Self.big.logs[0], nil, Self.big.logs[2]])
    }

    /// Every copy that there is of it, or the oldest of them would have it back where it was.
    @Test func everyCopyOfALogGoesWithIt() throws {
        let store = try store(), world = UUID(), now = Date()
        try store.fell(Self.big, worldID: world, now: now + 60)
        try store.fell(Self.big, worldID: world, now: now)
        try store.move(Self.middle, to: Self.elsewhere, worldID: world, now: now + 90)
        #expect(try store.felled(among: [659], worldID: world).first?.logs[1] == Self.elsewhere)
        try store.burn(Self.middle, worldID: world, now: now + 95)
        #expect(try store.felled(among: [659], worldID: world).first?.logs == [Self.big.logs[0], nil, Self.big.logs[2]])
    }

    /// **Two phones, one island, and one tree that both of them cut down** before either had heard of the
    /// other. There was one tree, and it lies the way that it was cut down first, with its logs where they
    /// came to lie then.
    @Test func aTreeThatTwoPhonesCutDownIsOneTree() throws {
        let store = try store(), world = UUID(), now = Date()
        let theirs = FelledTree(tree: 7, mark: SIMD2(30.9, 31.2), way: -1.2, logs: [.init(x: 29, z: 30, yaw: -1.2), .init(x: 27.5, z: 29.5, yaw: -1.3), .init(x: 26, z: 29, yaw: -1.2)])
        try store.fell(Self.slim, worldID: world, now: now + 60)
        try store.fell(theirs, worldID: world, now: now)
        #expect(try store.felled(among: 0..<100, worldID: world) == [theirs])
    }

    /// Asked about fires, the store says nothing about trees, and it does not have to read them either.
    @Test func whoeverAsksAboutFiresHearsNothingOfTrees() throws {
        let store = try store(), world = UUID()
        let fire = try store.place(kind: .campfire, x: 1, z: 2, worldID: world, now: Date())
        try store.fell(Self.slim, worldID: world, now: Date())
        #expect(try store.livePlacements(worldID: world, of: [.campfire]).map(\.id) == [fire.id])
        #expect(try store.livePlacements(worldID: world).map(\.placementKind.rawValue).sorted() == ["campfire", "felled", "log", "log"])
    }

    /// With the last stroke the tree is gone and its wood lies there. A phone that goes flat in between would
    /// leave a stump and nothing beside it.
    @Test func aTreeAndItsLogsAreOneSave() throws {
        let (store, container) = try storeAndContainer(), saves = Saves(in: container)
        try store.fell(Self.slim, worldID: UUID(), now: Date())
        #expect(saves.all == [["FarshorePlacement", "FarshorePlacement", "FarshorePlacement"]])
    }

    // MARK: - An axe

    @Test func anAxeIsTheirsForGood() throws {
        let (store, container) = try storeAndContainer(), world = UUID(), now = Date()
        try store.gather(Stock(wood: 3, stone: 1), worldID: world, now: now)
        #expect(try store.tools(worldID: world).isEmpty)
        try store.make(.axe, for: Stock(wood: 2, stone: 1), worldID: world, now: now)
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.tools(worldID: world) == [.axe] && next.tools(worldID: UUID()).isEmpty)
        // It is neither wood nor stone, and what it was made of is used up.
        #expect(try next.stock(worldID: world) == Stock(wood: 1))
    }

    /// And a spear, which can be made again when they have left theirs behind. That is the same one, for as much again.
    @Test func aSpearIsWrittenDownAsOften() throws {
        let (store, container) = try storeAndContainer(), world = UUID(), now = Date()
        try store.gather(Stock(wood: 8, stone: 4), worldID: world, now: now)
        try store.make(.axe, for: Tool.axe.price, worldID: world, now: now)
        #expect(try store.tools(worldID: world) == [.axe])
        for n in 1...2 {
            try store.make(.spear, for: Tool.spear.price, worldID: world, now: now + Double(n))
            let next = WorldStore(context: ModelContext(container))
            #expect(try next.tools(worldID: world) == [.axe, .spear])
            #expect(try next.stock(worldID: world) == Stock(wood: 6 - 3 * n, stone: 3 - n))
        }
    }

    // MARK: - A deer

    /// **A deer that somebody has taken is gone for a while.** Which one it was is written down, and when.
    @Test func aDeerThatWasTakenIsWrittenDown() throws {
        let (store, container) = try storeAndContainer(), world = UUID(), now = Date()
        try store.take(Stock(meat: 4), ofDeer: 7, worldID: world, now: now - 100)
        try store.take(Stock(meat: 2), ofDeer: 0, worldID: world, now: now - 50)
        let next = WorldStore(context: ModelContext(container))
        #expect(try next.takenDeer(worldID: world) == [7: now - 100, 0: now - 50])
        #expect(try next.takenDeer(worldID: UUID()).isEmpty)
        // A deer is no piece of meat, and no tool either.
        #expect(try next.stock(worldID: world) == Stock(meat: 6))
        #expect(try next.tools(worldID: world).isEmpty)
        // Another one has come in its place, and that was taken as well.
        try next.take(Stock(meat: 1), ofDeer: 7, worldID: world, now: now)
        #expect(try next.takenDeer(worldID: world) == [7: now, 0: now - 50])
        try next.spend(Stock(meat: 5), worldID: world, now: now)
        #expect(try next.stock(worldID: world) == Stock(meat: 2))
    }

    /// The phone goes flat, and there is meat for nothing, or a deer is gone and nobody has had anything of it.
    @Test func aDeerAndItsMeatAreOneSave() throws {
        let (store, container) = try storeAndContainer(), saves = Saves(in: container)
        try store.take(Stock(meat: 4), ofDeer: 3, worldID: UUID(), now: Date())
        #expect(saves.all == [["FarshoreGather", "FarshoreGather"]])
    }

    /// The phone goes flat, and there is an axe for nothing, or no axe and the sticks are gone.
    @Test func anAxeAndWhatItIsMadeOfAreOneSave() throws {
        let (store, container) = try storeAndContainer(), saves = Saves(in: container)
        try store.make(.axe, for: Stock(wood: 2, stone: 1), worldID: UUID(), now: Date())
        #expect(saves.all == [["FarshoreGather", "FarshoreSpend", "FarshoreSpend"]])
    }

    // MARK: - Copies

    /// **Oldest wins** — and by `createdAt`, not by anything the row says
    /// about itself: the oldest here has the *larger* `x`, so a rule that
    /// looked at content first would pick the other.
    @Test func collapsingKeepsTheOldestRowOfEachId() {
        let id = UUID()
        let newest = row(id, x: 1, at: 3_000)
        let oldest = row(id, x: 9, at: 1_000)
        let middle = row(id, x: 5, at: 2_000)

        // Handed over in no particular order.
        let kept = WorldStore.collapsingDuplicates([newest, oldest, middle])

        #expect(kept.count == 1)
        #expect(kept.first === oldest)
    }

    /// **It only removes.** Rows with different ids are never touched, and
    /// what is left stays in the order it came in — `homeFire` is the first of
    /// it, and "you wake at your camp" depends on that order surviving.
    @Test func collapsingNeitherReordersNorTouchesRowsWithDifferentIds() {
        let first = row(UUID(), x: 1, at: 1_000)
        let second = row(UUID(), x: 2, at: 2_000)
        let third = row(UUID(), x: 3, at: 3_000)
        #expect(WorldStore.collapsingDuplicates([first, second, third]).map(\.x) == [1, 2, 3])

        // A fire stored twice, the older copy first and the newer one in the
        // middle of everything else: the older copy stays where it was, and
        // the newer one simply goes.
        let spawn = UUID()
        let spawnOlder = row(spawn, x: 10, at: 500)
        let spawnNewer = row(spawn, x: 10, at: 4_000)
        let mixed = WorldStore.collapsingDuplicates([spawnOlder, first, second, spawnNewer, third])
        #expect(mixed.map(\.x) == [10, 1, 2, 3])
        #expect(mixed.first === spawnOlder)
    }

    /// **Both devices keep the same row.** Each collapses on its own, from the
    /// same rows, handed over in whatever order its own store happens to
    /// return them — so the answer may not depend on that order, including
    /// when `createdAt` cannot decide. Four rows made at the same instant that
    /// differ only in position and facing, in all twenty-four orders: one
    /// winner, always the same row.
    @Test func collapsingPicksTheSameRowWhateverOrderTheRowsArriveIn() {
        let id = UUID()
        let rows = [
            row(id, x: 2, z: 0, at: 1_000),
            row(id, x: 1, z: 9, at: 1_000),
            row(id, x: 1, z: 3, yaw: 0.5, at: 1_000),
            row(id, x: 1, z: 3, yaw: 0, at: 1_000),
        ]

        let outcomes = permutations(rows).map { WorldStore.collapsingDuplicates($0) }

        #expect(outcomes.count == 24)
        #expect(outcomes.allSatisfy { $0.count == 1 })
        let winner = outcomes[0][0]
        #expect(outcomes.allSatisfy { $0[0] === winner })
        // And it is the one the rule names, which is pinned on purpose: two
        // devices on different builds must still agree.
        #expect(winner.x == 1 && winner.z == 3 && winner.yaw == 0)
    }
}

/// A model this package has never heard of, standing in for the rest of the
/// app's schema — so a container can be one that holds *other* things and
/// not Farshore's.
@Model private final class Unrelated {
    var name: String = ""
    init() {}
}

/// **What a failed save leaves behind.**
///
/// `save()` throwing is not the end of the story, because the context it threw
/// from still holds what it was asked to write. Slice 2's hardest-won lesson
/// is that a picture disagreeing with the rules is worse than a visible
/// failure, and on an island with no meters the player cannot find out — so a
/// fire that was never saved must not be drawn, must not be counted, and must
/// not be quietly written by the next save that happens to work.
struct WorldStoreSaveFailureTests {
    /// One fire in the store and nothing else, and then no more writes — see `UnwritableStore`.
    private func unwritable(hasLogs: Bool = false) throws -> UnwritableStore {
        try UnwritableStore(fireAtX: 1, z: 1, with: .none, felled: hasLogs ? UnwritableStore.felled : nil)
    }

    /// The row that was refused must not be in the live set afterwards — not
    /// after the first failure, and not after the second either: the gentle
    /// clean-ups that were tried first worked once and then stopped.
    @Test func aFailedPlaceLeavesNothingBehind() throws {
        let camp = try unwritable()

        #expect(throws: (any Error).self) {
            try camp.store.place(kind: .campfire, x: 99, z: 99, worldID: camp.worldID, now: Date())
        }
        #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])

        #expect(throws: (any Error).self) {
            try camp.store.place(kind: .campfire, x: 98, z: 98, worldID: camp.worldID, now: Date())
        }
        #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
    }

    /// The mirror image: a tombstone that was refused must not hide a fire
    /// that the store still has — which is a fire that would vanish from the
    /// island and come back on the next launch.
    @Test func aFailedRemoveLeavesTheRowLive() throws {
        let camp = try unwritable()
        let row = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)

        #expect(throws: (any Error).self) { try camp.store.remove(row, now: Date()) }

        #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
    }

    /// **Trying again must not succeed by accident.** A failed save replaces
    /// the context, so the object the caller is still holding belongs to the
    /// one that was thrown away. If `remove` tombstoned that object and saved
    /// the fresh context, the second attempt would find nothing to write, "save"
    /// it, and return as though the fire were out.
    @Test func aRetriedRemoveDoesNotSucceedWhereTheFirstFailed() throws {
        let camp = try unwritable()
        let row = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)

        #expect(throws: (any Error).self) { try camp.store.remove(row, now: Date()) }
        #expect(throws: (any Error).self) { try camp.store.remove(row, now: Date()) }

        #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
    }

    /// **A stick is theirs when the store says so, and not before.** One that was not saved
    /// is not counted now, and is not written with the next thing that is.
    @Test func aStickThatWasNotSavedWasNotGathered() throws {
        let kept = try unwritable()
        for _ in 0..<2 {
            #expect(throws: (any Error).self) { try kept.store.gather(Stock(wood: 1), worldID: kept.worldID, now: Date()) }
            #expect(throws: (any Error).self) { try kept.store.spend(Stock(wood: 1), worldID: kept.worldID, now: Date()) }
            #expect(try kept.store.stock(worldID: kept.worldID) == .none)
        }
    }

    /// Neither the fire nor what it cost.
    @Test func aFireThatWasNotSavedCostNothing() throws {
        let kept = try unwritable()
        #expect(throws: (any Error).self) {
            try kept.store.place(kind: .campfire, x: 50, z: 50, worldID: kept.worldID, for: Stock(wood: 4, stone: 5), now: Date())
        }
        #expect(try kept.store.livePlacements(worldID: kept.worldID).map(\.id) == [kept.seededID])
        #expect(try kept.store.stock(worldID: kept.worldID) == .none)
    }

    /// And a fire that could not be put out has given nothing back.
    @Test func aFireThatWasNotPutOutGaveNothingBack() throws {
        let kept = try unwritable()
        let row = try #require(try kept.store.livePlacements(worldID: kept.worldID).first)
        #expect(throws: (any Error).self) { try kept.store.remove(row, givingBack: Stock(stone: 5), now: Date()) }
        #expect(try kept.store.livePlacements(worldID: kept.worldID).map(\.id) == [kept.seededID])
        #expect(try kept.store.stock(worldID: kept.worldID) == .none)
    }

    /// The tree stands, all of it, and there is no log of it anywhere.
    @Test func aTreeThatWasNotSavedStillStands() throws {
        let kept = try unwritable()
        for _ in 0..<2 {
            #expect(throws: (any Error).self) {
                try kept.store.fell(FelledTree(tree: 7, mark: .zero, way: 0, logs: [.init(x: 1, z: 1, yaw: 0)]), worldID: kept.worldID, now: Date())
            }
            #expect(try kept.store.felled(among: 0..<100, worldID: kept.worldID).isEmpty)
            #expect(try kept.store.livePlacements(worldID: kept.worldID).map(\.id) == [kept.seededID])
        }
    }

    /// It lies where it lay.
    @Test func aLogThatWasNotSavedIsWhereItWas() throws {
        let kept = try unwritable(hasLogs: true), log = LogName(tree: 7, n: 0)
        for _ in 0..<2 {
            #expect(throws: (any Error).self) { try kept.store.move(log, to: FelledTree.Log(x: 240.5, z: 260, yaw: 1.1), worldID: kept.worldID, now: Date()) }
            #expect(throws: (any Error).self) { try kept.store.burn(log, worldID: kept.worldID, now: Date()) }
            #expect(try kept.store.felled(among: 0..<100, worldID: kept.worldID) == [UnwritableStore.felled])
        }
    }

    /// Neither the axe nor what it takes.
    @Test func anAxeThatWasNotSavedWasNotMade() throws {
        let kept = try unwritable()
        for _ in 0..<2 {
            #expect(throws: (any Error).self) { try kept.store.make(.axe, for: Stock(wood: 2, stone: 1), worldID: kept.worldID, now: Date()) }
            #expect(try kept.store.tools(worldID: kept.worldID).isEmpty)
            #expect(try kept.store.stock(worldID: kept.worldID) == .none)
        }
    }

    /// `remove` is asked about a row by id, so a placement this store has never
    /// held is an error rather than a silent success.
    @Test func removingAPlacementTheStoreDoesNotHaveIsAnError() throws {
        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        let store = WorldStore(context: ModelContext(container))
        let stranger = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 0, z: 0)

        #expect(throws: WorldStoreError.placementNotFound(stranger.id)) {
            try store.remove(stranger, now: Date())
        }
    }

    // MARK: - resolve

    @Test func resolveOpensTheIslandsWorld() throws {
        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }

        let opened = try #require(WorldStore.resolve(in: container, islandAsset: "farshore-01"))

        #expect(opened.worldID == FarshoreWorld.derivedID(islandAsset: "farshore-01"))
        // And it is a working store, not merely a non-nil one.
        _ = try opened.store.place(kind: .campfire, x: 1, z: 2,
                                   worldID: opened.worldID, now: Date())
        #expect(try opened.store.livePlacements(worldID: opened.worldID).count == 1)
    }

    /// A host's container holds the whole app's models, ours among them — the
    /// check is "does it know these", not "is it exactly these".
    @Test func resolveAcceptsAContainerThatHoldsOtherModelsToo() throws {
        let container = try oneAtATime { try ModelContainer(
            for: Schema([Unrelated.self] + FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }

        #expect(WorldStore.resolve(in: container, islandAsset: "farshore-01") != nil)
    }

    /// **The case that does not throw.** Ask a container that has never heard
    /// of `FarshoreWorld` for a world and it hands one back and saves it —
    /// into nothing. The player would build a fire, see it, quit, and find it
    /// gone. Refusing up front is what turns that into "playable, not
    /// placeable", which is the fail-soft the spec asks for.
    @Test func resolveRefusesAContainerThatDoesNotKnowOurModels() throws {
        let container = try oneAtATime { try ModelContainer(
            for: Schema([Unrelated.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }

        #expect(WorldStore.resolve(in: container, islandAsset: "farshore-01") == nil)
    }

    /// The world row cannot be created: not a crash, not a half-open store.
    @Test func resolveGivesUpWhenTheWorldCannotBeWritten() throws {
        let url = try TemporaryStores.newStoreURL()
        let schema = Schema(FarshoreStore.models)
        // Created once so the file exists, then reopened unwritable and empty.
        _ = try oneAtATime { try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]) }
        let readOnly = try oneAtATime { try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)]) }

        #expect(WorldStore.resolve(in: readOnly, islandAsset: "farshore-01") == nil)
    }
}
