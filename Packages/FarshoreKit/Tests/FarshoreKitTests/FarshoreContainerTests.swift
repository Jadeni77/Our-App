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
        // `.automatic` has no name to show either, on a phone or here. It can only be told
        // apart by what it says it is.
        let none = "\(ModelConfiguration.CloudKitDatabase.none)"
        #expect(none != "\(ModelConfiguration.CloudKitDatabase.automatic)")
        #expect(!container.configurations.isEmpty && container.configurations.allSatisfy { "\($0.cloudKitDatabase)" == none })
    }

    /// Once there is a step from one version to another, a file of a version that the plan
    /// does not name is not opened at all: the one being written, and every one that has
    /// ever been.
    @Test func theMigrationPlanNamesEveryVersion() {
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV1.self })
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV2.self })
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV3.self })
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV4.self })
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV5.self })
        #expect(FarshoreMigrationPlan.stages.count == FarshoreMigrationPlan.schemas.count - 1)
    }

    private func names(_ models: [any PersistentModel.Type]) -> [String] { models.map { String(describing: $0) }.sorted() }

    /// **What a version was is written down, and not looked up.** Pointed at the list of what
    /// is kept today, it would change with that list, and the islands that were saved by it
    /// would be of no version at all.
    ///
    /// Not to be brought into line with what the code says when it fails. What fails here is
    /// a version that people's islands are already in.
    @Test func everyVersionStaysWhatItWas() {
        #expect(names(FarshoreSchemaV1.models) == ["FarshorePlacement", "FarshoreWorld"])
        #expect(names(FarshoreSchemaV2.models) == ["FarshoreGather", "FarshorePlacement", "FarshoreSpend", "FarshoreWorld"])
        #expect(names(FarshoreSchemaV3.models) == ["FarshoreGather", "FarshorePlacement", "FarshoreSpend", "FarshoreTerrainEdit", "FarshoreWorld"])
        #expect(names(FarshoreSchemaV4.models) == ["FarshoreCrop", "FarshoreGather", "FarshorePlacement", "FarshoreSpend", "FarshoreTerrainEdit", "FarshoreWorld"])
        #expect(names(FarshoreSchemaV5.models) == ["FarshoreCrop", "FarshoreGather", "FarshorePlacement", "FarshoreSpend", "FarshoreTally", "FarshoreTerrainEdit", "FarshoreWorld"])
    }

    /// And the newest one is what is kept today. With one record more, it is time for another.
    @Test func theNewestVersionIsWhatIsKept() throws {
        let newest = try #require(FarshoreMigrationPlan.schemas.last)
        #expect(names(newest.models) == names(FarshoreStore.models))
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

    /// The rest of what was in it, which the game does not show and would not miss: the world
    /// itself, which `resolve` would have made again under the same name, and that a fire was
    /// put out and when, without which a second phone would bring it back.
    @Test func nothingInAnIslandFromTheVersionBeforeIsMadeAnew() throws {
        let container = try oneAtATime { try FarshoreStore.makeContainer(at: try OldIsland.copy()) }, context = ModelContext(container)
        let worlds = try context.fetch(FetchDescriptor<FarshoreWorld>()), rows = try context.fetch(FetchDescriptor<FarshorePlacement>())
        let world = try #require(worlds.first)
        #expect(worlds.count == 1 && abs(world.createdAt.timeIntervalSince1970 - OldIsland.began) < 0.001)
        #expect(rows.count == 3)
        let out = rows.filter { $0.deletedAt != nil }
        #expect(out.map(\.id) == [OldIsland.putOutID])
        #expect(out.map(\.deletedAt?.timeIntervalSince1970) == [1_766_600_800])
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

    // MARK: - An island that was played on since

    /// A property more on a record, and every island anybody has would be closed to them. It
    /// needs a version of its own, and nothing but a file from before it can say that it has
    /// none.
    @Test func anIslandWithWoodOnItOpensWithAllOfIt() throws {
        let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: try IslandWithWood.copy()) },
                                                     islandAsset: IslandDefinition.farshore02.assetName))
        #expect(try opened.store.stock(worldID: opened.worldID) == IslandWithWood.left)
        #expect(try opened.store.livePlacements(worldID: opened.worldID).map(\.id) == [IslandWithWood.secondID])
    }

    /// And somebody can dig on it, as if it had always known about that.
    @Test(arguments: [true, false]) func anIslandFromBeforeCanBeDugOn(hasWood: Bool) throws {
        let url = try hasWood ? IslandWithWood.copy() : OldIsland.copy(), asset = IslandDefinition.farshore02.assetName
        var hole = Earthwork()
        hole[1_000, 1_000] = -0.4
        do {
            let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
            #expect(try opened.store.earth(worldID: opened.worldID, within: 512) == Earthwork())
            try opened.store.dig(hole, at: Set(hole.plots.keys), worldID: opened.worldID, now: Date())
        }
        let again = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
        #expect(try again.store.earth(worldID: again.worldID, within: 512) == hole)
        #expect(try again.store.livePlacements(worldID: again.worldID).count == (hasWood ? 1 : 2))
    }

    /// Or plant something on it, and it is there the next time.
    @Test(arguments: [true, false]) func anIslandFromBeforeCanBePlantedOn(hasWood: Bool) throws {
        let url = try hasWood ? IslandWithWood.copy() : OldIsland.copy(), asset = IslandDefinition.farshore02.assetName, crop = Crop(CellIndex(x: 250, z: 250), plantedAt: Date(timeIntervalSince1970: 1_800_000_000))
        do {
            let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
            #expect(try opened.store.crops(worldID: opened.worldID, within: 512).isEmpty)
            try opened.store.plant(crop, worldID: opened.worldID, now: crop.plantedAt)
        }
        let again = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
        #expect(try again.store.crops(worldID: again.worldID, within: 512) == [crop])
        #expect(try again.store.livePlacements(worldID: again.worldID).count == (hasWood ? 1 : 2))
    }

    /// Or build a rack on it.
    @Test(arguments: [true, false]) func anIslandFromBeforeCanHaveARack(hasWood: Bool) throws {
        let url = try hasWood ? IslandWithWood.copy() : OldIsland.copy(), asset = IslandDefinition.farshore02.assetName, place = Rack.Place(x: 250, z: 250, yaw: 1), now = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
            #expect(try opened.store.racks(worldID: opened.worldID).isEmpty)
            let rack = try opened.store.build(rackAt: place, worldID: opened.worldID, now: now)
            try opened.store.put(Stock(stone: 2), into: rack, by: UUID(), worldID: opened.worldID, now: now)
        }
        let again = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset))
        #expect(try again.store.racks(worldID: again.worldID).map(\.holds) == [Stock(stone: 2)])
        #expect(try again.store.livePlacements(worldID: again.worldID).count == (hasWood ? 2 : 3))
    }

    /// **And an island that somebody has dug on still has every hole in it.** It was saved by a version that had never heard of anything planted, or by one that had.
    @Test(arguments: [false, true]) func anIslandWithAHoleInItOpensWithThatHole(hasCrops: Bool) throws {
        let url = try TemporaryStores.newStoreURL(), asset = IslandDefinition.farshore02.assetName, now = Date(timeIntervalSince1970: 1_790_000_000), world = FarshoreWorld.derivedID(islandAsset: asset)
        var hole = Earthwork()
        for n in 0..<9 { hole[1_000 + n, 1_003] = -0.05 * Double(n) }
        do {
            let schema = hasCrops ? Schema(versionedSchema: FarshoreSchemaV4.self) : Schema(versionedSchema: FarshoreSchemaV3.self)
            let before = try oneAtATime { try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]) }
            let store = WorldStore(context: ModelContext(before)), id = try store.world(islandAsset: asset).id
            #expect(id == world)
            try store.dig(hole, at: Set(hole.plots.keys), worldID: world, now: now)
            try store.gather(Stock(stone: 3), worldID: world, now: now)
        }
        let opened = try #require(WorldStore.resolve(in: try oneAtATime { try FarshoreStore.makeContainer(at: url) }, islandAsset: asset)), crop = Crop(CellIndex(x: 250, z: 250), plantedAt: now)
        #expect(try opened.store.earth(worldID: world, within: 512) == hole)
        #expect(try opened.store.stock(worldID: world) == Stock(stone: 3))
        try opened.store.plant(crop, worldID: world, now: now)
        #expect(try opened.store.crops(worldID: world, within: 512) == [crop])
    }
}
