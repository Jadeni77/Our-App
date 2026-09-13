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
