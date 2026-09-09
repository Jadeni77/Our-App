import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// The shapes that go to CloudKit, and therefore the shapes that are about to
/// be frozen — a mirrored schema is additive-only once deployed, so a field
/// that is wrong here is wrong forever, and a field that is missing costs a
/// migration to add.
struct FarshoreModelsTests {

    /// **The two-devices bug, in one assertion.**
    ///
    /// These rows mirror to the user's own private CloudKit database from the
    /// day they exist, so "first launch" happens on the phone AND on the iPad.
    /// With a random `UUID()` both launches write a world, the two rows merge,
    /// and each device's placements point at a different one — load either and
    /// half the player's fires are gone. Deriving the id from the island makes
    /// the two launches converge on one row instead.
    ///
    /// This is the parent spec §5.1's own rule (*derive ids wherever two
    /// people could independently create the same thing*); the only new
    /// observation is that one person with two devices is the same case.
    @Test func theWorldIdIsTheSameOnEveryDeviceThatCreatesIt() {
        let first = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        let second = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        #expect(first == second)
    }

    @Test func differentIslandsGetDifferentWorldIds() {
        #expect(FarshoreWorld.derivedID(islandAsset: "farshore-01")
                != FarshoreWorld.derivedID(islandAsset: "farshore-02"))
    }

    /// A world built without arguments must already carry its derived id —
    /// otherwise the convergence above depends on every future call site
    /// remembering to pass one.
    @Test func aWorldCarriesItsDerivedIdByDefault() {
        let world = FarshoreWorld(islandAsset: "farshore-01")
        #expect(world.id == FarshoreWorld.derivedID(islandAsset: "farshore-01"))
    }

    /// **`kind` is stored as a String on purpose.** A row written by a later
    /// build carrying a placement this build has never heard of has to degrade
    /// — render nothing, stay in the store, survive to be understood by the
    /// build that knows it. Decoding it into an enum would either crash or
    /// silently drop the row.
    @Test func anUnknownKindDegradesInsteadOfFailing() {
        #expect(PlacementKind(storing: "campfire") == .campfire)
        #expect(PlacementKind(storing: "watchtower-from-slice-9") == .unknown)
    }

    @Test func aPlacementExposesItsKindAsAnEnum() {
        let placement = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 1, z: 2)
        #expect(placement.placementKind == .campfire)
        #expect(placement.kind == "campfire")
    }

    /// **The F3 tripwire.** Needs, the session clock and forage availability
    /// must never reach a store: the whole reason this island can be shared
    /// asynchronously is that time away costs you nothing. Adding a third
    /// model is a legitimate thing to do — this test exists so it has to be
    /// done deliberately, by someone who reads this comment first.
    @Test func onlyTheWorldAndItsPlacementsArePersisted() {
        let names = FarshoreStore.models.map { String(describing: $0) }.sorted()
        #expect(names == ["FarshorePlacement", "FarshoreWorld"])
    }

    /// A new placement is live. Tombstoning is `deletedAt`, and nothing else.
    @Test func aNewPlacementIsNotTombstoned() {
        let placement = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 0, z: 0)
        #expect(placement.deletedAt == nil)
        #expect(placement.authorID == nil)
    }
}
