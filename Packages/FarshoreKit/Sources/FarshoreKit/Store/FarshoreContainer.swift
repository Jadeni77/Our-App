import Foundation
import os
import SwiftData

/// The store's shape, version one.
///
/// **Named from the first release, because the alternative is expensive later.**
/// A migration plan refuses any store whose version it does not name, so a game
/// that ships unversioned has to rescue its earliest players' islands with a
/// fallback. Starting at V1 costs these lines and never needs one.
///
/// `models` follows the live types. The first change to a model's shape, even
/// a new property with a default, needs this version to carry a pinned copy of
/// the old shape: two versions that resolve to the same shape make SwiftData
/// throw "Duplicate version checksums detected", which nothing can catch.
public enum FarshoreSchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] { FarshoreStore.models }
}

enum FarshoreMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [FarshoreSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

extension FarshoreStore {
    private static let log = Logger(subsystem: "FarshoreKit", category: "Store")

    /// The island's file, in the app's own Application Support.
    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Farshore.store")
    }

    /// Opens the island, or says it could not.
    ///
    /// **`nil` rather than a crash.** The player's phone being full, or a file
    /// that will not open, is not a reason for the game not to start: without a
    /// store you can still walk the island, warm yourself and forage. You just
    /// cannot leave a fire behind.
    public static func openContainer() -> ModelContainer? {
        do {
            let url = defaultURL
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
        let schema = Schema(versionedSchema: FarshoreSchemaV1.self)
        return try ModelContainer(for: schema, migrationPlan: FarshoreMigrationPlan.self,
                                  configurations: [ModelConfiguration(schema: schema, url: url,
                                                                      cloudKitDatabase: .none)])
    }
}
