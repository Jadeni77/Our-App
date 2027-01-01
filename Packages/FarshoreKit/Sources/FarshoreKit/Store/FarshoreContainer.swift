import Foundation
import os
import SwiftData

/// The store's shape, version one: worlds, and what is built on them.
///
/// **Named from the first release, because the alternative is expensive later.**
/// A game that ships unversioned has to rescue its earliest players' islands with a
/// fallback. Starting at V1 costs these lines and never needs one.
///
/// **It says what it is made of and does not look it up**, and so does every version.
/// `FarshoreStore.models` is what is kept today, and a version that followed it would turn
/// into another one with every record that is added.
///
/// The records in it are the live types, because none of them has changed its shape
/// since. The first change to one, even a new property with a default, needs a new version,
/// and needs every version before it to carry a pinned copy of the old shape. Without the
/// new version, every island there is would be of a version the plan has never heard of, and
/// SwiftData does not open those. Without the copies, two versions come out as the same
/// shape, and SwiftData throws "Duplicate version checksums detected", which nothing can
/// catch.
public enum FarshoreSchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] { [FarshoreWorld.self, FarshorePlacement.self] }
}

/// Version two: and what has been gathered, and what has been used.
public enum FarshoreSchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    public static var models: [any PersistentModel.Type] { [FarshoreWorld.self, FarshorePlacement.self, FarshoreGather.self, FarshoreSpend.self] }
}

/// Version three: and what somebody has done to the ground.
public enum FarshoreSchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    public static var models: [any PersistentModel.Type] { [FarshoreWorld.self, FarshorePlacement.self, FarshoreGather.self, FarshoreSpend.self, FarshoreTerrainEdit.self] }
}

/// Version four: and what somebody has planted.
public enum FarshoreSchemaV4: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [FarshoreWorld.self, FarshorePlacement.self, FarshoreGather.self, FarshoreSpend.self, FarshoreTerrainEdit.self, FarshoreCrop.self]
    }
}

/// Version five: and what there is in the racks.
public enum FarshoreSchemaV5: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [FarshoreWorld.self, FarshorePlacement.self, FarshoreGather.self, FarshoreSpend.self, FarshoreTerrainEdit.self, FarshoreCrop.self, FarshoreTally.self]
    }
}

/// How an island gets from one version to the next. Every version there has ever been
/// stays in here for good, because somebody can come back after a year.
enum FarshoreMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [FarshoreSchemaV1.self, FarshoreSchemaV2.self, FarshoreSchemaV3.self, FarshoreSchemaV4.self, FarshoreSchemaV5.self] }
    static var stages: [MigrationStage] {
        // Some more kinds of record each time, and nothing changed about the others.
        [.lightweight(fromVersion: FarshoreSchemaV1.self, toVersion: FarshoreSchemaV2.self),
         .lightweight(fromVersion: FarshoreSchemaV2.self, toVersion: FarshoreSchemaV3.self),
         .lightweight(fromVersion: FarshoreSchemaV3.self, toVersion: FarshoreSchemaV4.self),
         .lightweight(fromVersion: FarshoreSchemaV4.self, toVersion: FarshoreSchemaV5.self)]
    }
}

extension FarshoreStore {
    private static let log = Logger(subsystem: "FarshoreKit", category: "Store")

    /// Opens an island, or says it could not.
    ///
    /// **`nil` rather than a crash.** The player's phone being full, or a file
    /// that will not open, is not a reason for the game not to start: without a
    /// store you can still walk the island, warm yourself and forage. You just
    /// cannot leave a fire behind.
    static func openContainer(at url: URL) -> ModelContainer? {
        do {
            // Not there on a fresh install, and SwiftData will not make it.
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            return try makeContainer(at: url)
        } catch {
            log.error("could not open the island: \(error.localizedDescription)")
            return nil
        }
    }

    /// **`cloudKitDatabase: .none`, said out loud.** The default is
    /// `.automatic`, which starts mirroring the day the app gains an iCloud
    /// entitlement — and a mirrored schema can only ever be added to. That is a
    /// decision to make on purpose. The models already satisfy its rules
    /// (`CloudKitHygieneTests`), so making it is this one word.
    static func makeContainer(at url: URL) throws -> ModelContainer {
        try oneAtATime {
            let schema = Schema(versionedSchema: FarshoreSchemaV5.self)
            return try ModelContainer(for: schema, migrationPlan: FarshoreMigrationPlan.self,
                                      configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        }
    }

    /// Opens a file while no other one is being opened.
    ///
    /// Core Data keeps what it has worked out about our models in one place for every file that is opened with them. Two opened at the same moment both write there, and
    /// now and then that is the end of the whole process.
    static func oneAtATime<Opened>(_ open: () throws -> Opened) rethrows -> Opened {
        door.lock()
        defer { door.unlock() }
        return try open()
    }
    private static let door = NSRecursiveLock()
}
