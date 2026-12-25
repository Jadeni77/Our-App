import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// The file the island is kept in, opened the way the app opens it.
struct FarshoreContainerTests {
    /// **The whole promise, through the real door.** Put a fire down, close
    /// everything, open the same file again through the same function the app
    /// calls: it is still there.
    @Test func aFireIsStillThereWhenTheIslandIsOpenedAgain() throws {
        let url = try TemporaryStores.newStoreURL()
        do {
            let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) },
                                                         islandAsset: "farshore-01"))
            try opened.store.place(kind: .campfire, x: 12, z: 34, worldID: opened.worldID, now: Date())
        }
        let again = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) },
                                                    islandAsset: "farshore-01"))
        let live = try again.store.livePlacements(worldID: again.worldID)
        #expect(live.map(\.x) == [12])
        #expect(live.map(\.z) == [34])
    }

    /// The container holds what the package persists, and all of it: a model
    /// missing here is a game that quietly refuses to let you build.
    @Test func theContainerKnowsEveryModelThePackagePersists() throws {
        let container = try oneAtATime { try FarshoreStore.makeContainer(at: try TemporaryStores.newStoreURL()) }
        let known = Set(container.schema.entitiesByName.keys)
        #expect(FarshoreStore.models.allSatisfy { known.contains(String(describing: $0)) })
    }

    /// Mirroring is a decision, not a side effect of an entitlement.
    @Test func nothingLeavesThePhoneByDefault() throws {
        let container = try oneAtATime { try FarshoreStore.makeContainer(at: try TemporaryStores.newStoreURL()) }
        #expect(container.configurations.allSatisfy { $0.cloudKitContainerIdentifier == nil })
    }

    /// A plan that does not name a version refuses every store carrying it: the one being
    /// written, and every one that has ever been.
    @Test func theMigrationPlanNamesEveryVersion() {
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV1.self })
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV2.self })
        #expect(FarshoreMigrationPlan.stages.count == FarshoreMigrationPlan.schemas.count - 1)
    }

    /// **What the first version was is written down, and not looked up.** Pointed at the
    /// list of what is kept today, it would change with that list, and the first island
    /// anybody made would be of no version at all.
    @Test func theFirstVersionStaysWhatItWas() {
        #expect(FarshoreSchemaV1.models.map { String(describing: $0) }.sorted() == ["FarshorePlacement", "FarshoreWorld"])
        #expect(FarshoreSchemaV2.models.map { String(describing: $0) }.sorted() == FarshoreStore.models.map { String(describing: $0) }.sorted())
    }

    // MARK: - An island that was played on before there was wood

    /// **Nobody loses their island by getting the next version of the game.** Every fire is
    /// where it was and as old as it was, what was put out is still out, and it is the same
    /// world.
    @Test func anIslandFromTheVersionBeforeOpensWithEveryFireWhereItWas() throws {
        let url = try OldIsland.copy()
        let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) },
                                                     islandAsset: IslandDefinition.farshore02.assetName))
        #expect(opened.worldID == FarshoreWorld.derivedID(islandAsset: IslandDefinition.farshore02.assetName))
        let live = try opened.store.livePlacements(worldID: opened.worldID)
        #expect(live.map(\.id) == [FarshorePlacement.spawnFireID(worldID: opened.worldID), OldIsland.secondID])
        #expect(live.map(\.x) == [OldIsland.landing.x, OldIsland.second.x] && live.map(\.z) == [OldIsland.landing.z, OldIsland.second.z])
        #expect(live.map(\.createdAt.timeIntervalSince1970) == [1_766_600_000, 1_766_600_600])
        #expect(try opened.store.stock(worldID: opened.worldID) == .none)
    }

    /// And it goes on from there, as if it had always known about wood.
    @Test func anIslandFromTheVersionBeforeCanBeGatheredOnAndBuiltOn() throws {
        let url = try OldIsland.copy(), asset = IslandDefinition.farshore02.assetName, now = Date()
        do {
            let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
            try opened.store.gather(Stock(wood: 6, stone: 5), worldID: opened.worldID, now: now)
            try opened.store.place(kind: .campfire, x: 300, z: 300, worldID: opened.worldID, for: Stock(wood: 4, stone: 5), now: now)
        }
        let again = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
        #expect(try again.store.livePlacements(worldID: again.worldID).map(\.x) == [OldIsland.landing.x, OldIsland.second.x, 300])
        #expect(try again.store.stock(worldID: again.worldID) == Stock(wood: 2))
    }
}
