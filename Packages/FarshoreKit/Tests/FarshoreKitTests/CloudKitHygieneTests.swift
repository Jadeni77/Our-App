import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// The check an in-memory suite structurally cannot perform.
///
/// A container mirroring an on-disk store to CloudKit requires every
/// attribute to carry a default and forbids unique constraints — and it
/// validates that only when a real store is created on a real file. An
/// in-memory container skips the whole path, which is why the app shipped
/// twenty non-defaulted attributes across five models and only found out when
/// an iCloud entitlement turned them into a store that refused to load, and
/// `OurAppApp` turned that into a `fatalError`.
///
/// **`.private("iCloud.test.farshore")`, not `.automatic`.** This package's
/// test bundle carries no CloudKit entitlement at all (`codesign -d
/// --entitlements -` on the built `.xctest` prints none), unlike
/// `OurAppTests`, which runs hosted inside `OurApp.app` and inherits its real
/// entitlement. Proven empirically before writing this test: with
/// `.automatic`, three different illegal schemas — a non-defaulted `Double`,
/// a non-defaulted `String`, and an `@Attribute(.unique)` id — all loaded
/// without error, because `.automatic` cannot resolve *which* CloudKit
/// container to mirror to without an entitlement to read, and silently
/// behaves as if mirroring were off. `.private(_:)` needs no entitlement to
/// name a container — `CKContainer(identifier:)` is a lazy, local handle —
/// so it reaches Core Data's local, synchronous schema-legality pass
/// regardless of whether that container is real or reachable. With the
/// identical non-defaulted-`Double` schema and `.private("iCloud.test.farshore")`,
/// the store failed to load with exactly the expected Core Data error:
/// "CloudKit integration requires that all attributes be optional, or have a
/// default value set. The following attributes are marked non-optional but
/// do not have a default value: FarshorePlacement: x" (NSCocoaErrorDomain
/// code 134060). With a legal schema and the same fake identifier, the store
/// loads and the `try` succeeds; the mirroring delegate's "store was removed
/// from the coordinator" teardown appears only afterward, asynchronously, in
/// the console — never as a thrown error. That is the same claim
/// `OurAppTests/CloudKitSchemaTests.swift` makes for `.automatic` in a
/// properly-entitled host: not being signed into (or, here, not being able to
/// reach) iCloud is fine and expected, because it surfaces later as a
/// recoverable account error, long after this validation has already run.
///
/// So: a temporary file, a real container, and the assertion that it opens.
@MainActor
struct CloudKitHygieneTests {

    @Test func theSchemaLoadsFromDiskWithMirroringConfigured() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("farshore-hygiene-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }

        let schema = Schema(FarshoreStore.models)
        let configuration = ModelConfiguration(schema: schema, url: url,
                                               cloudKitDatabase: .private("iCloud.test.farshore"))
        // Throws if any attribute is non-optional without a default, or if
        // any attribute is marked unique. The container name is fictitious
        // and reachability/sign-in status is irrelevant here — see the type
        // doc comment for why that doesn't matter for this assertion.
        let container = try oneAtATime { try ModelContainer(for: schema, configurations: [configuration]) }
        #expect(container.schema.entities.isEmpty == false)
    }

    /// Round-trips through a real file, so the models are exercised the way
    /// they will be in the app rather than only in memory.
    ///
    /// `.none` here, deliberately: this test is about persistence
    /// round-tripping, not mirroring legality, and CloudKit mirroring has
    /// nothing to add to a save/close/reopen/fetch check.
    @Test func rowsSurviveClosingAndReopeningTheStore() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("farshore-reopen-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }

        let worldID = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        do {
            let container = try oneAtATime { try ModelContainer(
                for: Schema(FarshoreStore.models),
                configurations: [ModelConfiguration(schema: Schema(FarshoreStore.models),
                                                    url: url, cloudKitDatabase: .none)]) }
            let context = ModelContext(container)
            context.insert(FarshoreWorld(islandAsset: "farshore-01"))
            context.insert(FarshorePlacement(worldID: worldID, kind: .campfire, x: 12, z: 34))
            try context.save()
        }

        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(schema: Schema(FarshoreStore.models),
                                                url: url, cloudKitDatabase: .none)]) }
        let context = ModelContext(container)
        let placements = try context.fetch(FetchDescriptor<FarshorePlacement>())
        #expect(placements.count == 1)
        #expect(placements.first?.x == 12)
        #expect(placements.first?.worldID == worldID)
    }
}
