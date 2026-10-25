import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// The only place that knows what "live" means. Everything above it asks;
/// nothing above it filters `deletedAt` for itself, because the moment two
/// callers do that independently one of them will forget.
struct WorldStoreTests {
    private func store() throws -> WorldStore {
        let container = try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        return WorldStore(context: ModelContext(container))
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
    /// A store with one fire in it that has stopped accepting writes.
    ///
    /// Seeded through an ordinary container, then reopened `allowsSave: false`
    /// — which, to `save()`, is what a full disk or a locked file looks like: it
    /// throws `NSCocoaErrorDomain` 513. On disk rather than in memory, because
    /// a read-only in-memory store has nothing to be read-only about.
    private struct Unwritable {
        let store: WorldStore
        let worldID: UUID
        /// The one fire that really is in the store.
        let seededID: UUID
        let directory: URL

        func cleanUp() { try? FileManager.default.removeItem(at: directory) }
    }

    private func unwritable() throws -> Unwritable {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("worldstore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("farshore.store")
        let schema = Schema(FarshoreStore.models)

        var worldID = UUID()
        var seededID = UUID()
        do {
            let writable = try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let seeding = WorldStore(context: ModelContext(writable))
            let world = try seeding.world(islandAsset: "farshore-01")
            worldID = world.id
            seededID = try seeding.place(kind: .campfire, x: 1, z: 1,
                                         worldID: world.id, now: Date()).id
        }

        let readOnly = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)])
        return Unwritable(store: WorldStore(context: ModelContext(readOnly)),
                          worldID: worldID, seededID: seededID, directory: directory)
    }

    /// The row that was refused must not be in the live set afterwards — not
    /// after the first failure, and not after the second either: the gentle
    /// clean-ups that were tried first worked once and then stopped.
    @Test func aFailedPlaceLeavesNothingBehind() throws {
        let camp = try unwritable()
        defer { camp.cleanUp() }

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
        defer { camp.cleanUp() }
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
        defer { camp.cleanUp() }
        let row = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)

        #expect(throws: (any Error).self) { try camp.store.remove(row, now: Date()) }
        #expect(throws: (any Error).self) { try camp.store.remove(row, now: Date()) }

        #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
    }

    /// `remove` is asked about a row by id, so a placement this store has never
    /// held is an error rather than a silent success.
    @Test func removingAPlacementTheStoreDoesNotHaveIsAnError() throws {
        let container = try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let store = WorldStore(context: ModelContext(container))
        let stranger = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 0, z: 0)

        #expect(throws: WorldStoreError.placementNotFound(stranger.id)) {
            try store.remove(stranger, now: Date())
        }
    }

    // MARK: - resolve

    @Test func resolveOpensTheIslandsWorld() throws {
        let container = try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])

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
        let container = try ModelContainer(
            for: Schema([Unrelated.self] + FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])

        #expect(WorldStore.resolve(in: container, islandAsset: "farshore-01") != nil)
    }

    /// **The case that does not throw.** Ask a container that has never heard
    /// of `FarshoreWorld` for a world and it hands one back and saves it —
    /// into nothing. The player would build a fire, see it, quit, and find it
    /// gone. Refusing up front is what turns that into "playable, not
    /// placeable", which is the fail-soft the spec asks for.
    @Test func resolveRefusesAContainerThatDoesNotKnowOurModels() throws {
        let container = try ModelContainer(
            for: Schema([Unrelated.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])

        #expect(WorldStore.resolve(in: container, islandAsset: "farshore-01") == nil)
    }

    /// The world row cannot be created: not a crash, not a half-open store.
    @Test func resolveGivesUpWhenTheWorldCannotBeWritten() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("worldstore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("farshore.store")
        let schema = Schema(FarshoreStore.models)
        // Created once so the file exists, then reopened unwritable and empty.
        _ = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        let readOnly = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)])

        #expect(WorldStore.resolve(in: readOnly, islandAsset: "farshore-01") == nil)
    }
}
