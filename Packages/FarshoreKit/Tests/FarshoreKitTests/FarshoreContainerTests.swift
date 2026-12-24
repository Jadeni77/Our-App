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

    /// A plan that does not name a version refuses every store carrying it.
    @Test func theMigrationPlanNamesTheVersionBeingWritten() {
        #expect(FarshoreMigrationPlan.schemas.contains { $0 == FarshoreSchemaV1.self })
    }
}
