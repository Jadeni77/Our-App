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
        // Those words are in the store, and are never other ones.
        #expect(PlacementKind(storing: "felled") == .felled && PlacementKind(storing: "log") == .log)
        #expect(PlacementKind(storing: "watchtower-from-slice-9") == .unknown)
    }

    @Test func aPlacementExposesItsKindAsAnEnum() {
        let placement = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 1, z: 2)
        #expect(placement.placementKind == .campfire)
        #expect(placement.kind == "campfire")
    }

    /// **The F3 tripwire.** Needs, the session clock and forage availability
    /// must never reach a store: the whole reason this island can be shared
    /// asynchronously is that time away costs you nothing. Nor how far a fire has
    /// burnt down, nor where somebody dropped what they carried. Adding another
    /// model is a legitimate thing to do — this test exists so it has to be
    /// done deliberately, by someone who reads this comment first.
    @Test func onlyWhatIsBuiltDugPlantedGatheredAndStoredIsPersisted() {
        let names = FarshoreStore.models.map { String(describing: $0) }.sorted()
        #expect(names == ["FarshoreCrop", "FarshoreGather", "FarshorePlacement", "FarshoreSpend", "FarshoreTally", "FarshoreTerrainEdit", "FarshoreWorld"])
    }

    /// What was picked up and what was used are two kinds of record and one shape, which
    /// is what lets one be taken from the other. The kind is a word, for the same reason
    /// that a placement's is.
    @Test func gatheringAndSpendingAreWrittenTheSameWay() {
        let world = UUID(), moment = Date(timeIntervalSince1970: 1_000)
        let gathered = FarshoreGather(worldID: world, supply: .wood, amount: 1, createdAt: moment)
        let spent = FarshoreSpend(worldID: world, supply: .stone, amount: 5, createdAt: moment)
        #expect(gathered.worldID == world && gathered.kind == "wood" && gathered.amount == 1 && gathered.createdAt == moment)
        #expect(spent.worldID == world && spent.kind == "stone" && spent.amount == 5 && spent.createdAt == moment)
        #expect(gathered.authorID == nil && spent.authorID == nil)
        // Two sticks are two sticks, on however many phones they were picked up.
        #expect(gathered.id != FarshoreGather(worldID: world, supply: .wood, amount: 1, createdAt: moment).id)
        #expect(spent.id != FarshoreSpend(worldID: world, supply: .stone, amount: 5, createdAt: moment).id)
    }

    /// A new placement is live. Tombstoning is `deletedAt`, and nothing else.
    @Test func aNewPlacementIsNotTombstoned() {
        let placement = FarshorePlacement(worldID: UUID(), kind: .campfire, x: 0, z: 0)
        #expect(placement.deletedAt == nil)
        #expect(placement.authorID == nil)
    }

    // MARK: - The spawn fire's id

    /// **The same bug one level down, in one assertion.** The world id converges
    /// the two devices' worlds; the placements under it still have to converge,
    /// and the spawn fire is the one that both devices write on their own. Its
    /// id is a function of the world and of nothing else — not a clock, not a
    /// device, not a random number.
    @Test func theSpawnFireIdIsTheSameOnEveryDeviceThatWritesIt() {
        let world = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        let first = FarshorePlacement.spawnFireID(worldID: world)
        let second = FarshorePlacement.spawnFireID(worldID: world)
        #expect(first == second)
    }

    /// And it is *this world's* fire: two worlds' spawn fires must not collide,
    /// or the day there is a second world its fire would be mistaken for this
    /// one's.
    @Test func differentWorldsGetDifferentSpawnFireIds() {
        #expect(FarshorePlacement.spawnFireID(worldID: FarshoreWorld.derivedID(islandAsset: "farshore-01"))
                != FarshorePlacement.spawnFireID(worldID: FarshoreWorld.derivedID(islandAsset: "farshore-02")))
    }

    /// A spawn fire is never mistaken for the world it is in. That is what the
    /// namespace of its own is for.
    @Test func aSpawnFireIdIsNeverTheWorldId() {
        let world = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        #expect(FarshorePlacement.spawnFireID(worldID: world) != world)
    }

    /// **Pinned, because a derived id is frozen the moment a row carries it.**
    /// Every other test here compares a derivation with itself, which a changed
    /// namespace, a different name encoding or a swapped hash would all pass.
    /// These literals were computed by a different implementation entirely,
    /// Python's `uuid.uuid5` (RFC 4122 §4.3), with the namespaces in
    /// `FarshoreWorld.derivedID`, `FarshorePlacement.spawnFireID`,
    /// `FarshoreGather.returnedID`, `FarshorePlacement.treeID`, `.logID` and
    /// `FarshoreGather.toolID`:
    ///
    ///     uuid5(F0A25000-0000-4000-8000-000000000001, "farshore-01")
    ///     uuid5(F0A25000-0000-4000-8000-000000000002, <that world id, uppercase>)
    ///     uuid5(F0A25000-0000-4000-8000-000000000003, <that fire's id, uppercase>/wood) and /stone
    ///     uuid5(F0A25000-0000-4000-8000-000000000004, <that world id, uppercase>/659)
    ///     uuid5(F0A25000-0000-4000-8000-000000000005, <that tree's id, uppercase>/2)
    ///     uuid5(F0A25000-0000-4000-8000-000000000006, <that world id, uppercase>)
    ///     uuid5(F0A25000-0000-4000-8000-000000000007, <that world id, uppercase>)
    ///     uuid5(F0A25000-0000-4000-8000-000000000009, <that world id, uppercase>)
    ///     uuid5(F0A25000-0000-4000-8000-00000000000F, <that world id, uppercase>)
    ///
    /// If this fails, do not update the literals: a row already written under
    /// the old id can never be converged with one written under the new.
    @Test func theDerivedIdsAreExactlyWhatRFC4122SaysTheyAre() throws {
        let world = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        #expect(world == UUID(uuidString: "157BC339-F56B-5B46-82D1-01BB3CBED99D"))
        let fire = FarshorePlacement.spawnFireID(worldID: world)
        #expect(fire == UUID(uuidString: "C9B61D79-CCF8-5769-890E-919EBFD4C462"))
        #expect(FarshoreGather.returnedID(from: fire, .wood) == UUID(uuidString: "E6B0CEB6-4427-516B-8AE1-05F8DD12B7F4"))
        #expect(FarshoreGather.returnedID(from: fire, .stone) == UUID(uuidString: "12BDDF96-CC23-5608-BB6A-353B56672BAC"))
        let tree = FarshorePlacement.treeID(659, worldID: world)
        #expect(tree == UUID(uuidString: "E7138DD5-D74E-523D-A6CB-525BE9D4382D"))
        #expect(FarshorePlacement.logID(2, of: tree) == UUID(uuidString: "0904B8E8-9260-5251-95E8-E63BBDAFD832"))
        #expect(FarshoreGather.toolID(.axe, worldID: world) == UUID(uuidString: "2AB6AC83-5EE4-5619-A7F4-3F4EEA5FB7D8"))
        #expect(FarshoreGather.toolID(.spear, worldID: world) == UUID(uuidString: "CD80D2BD-C83E-5E96-BEC0-CF425B3B0888"))
        #expect(FarshoreGather.toolID(.spade, worldID: world) == UUID(uuidString: "F54A2E5B-31C1-5FDF-8198-CC65502148F8"))
        #expect(FarshoreGather.toolID(.rod, worldID: world) == UUID(uuidString: "394049FA-22C0-5EF6-B1AB-82E7E53D4E25"))
    }

    /// **A placement is random unless it is told otherwise**, so a fire built
    /// anywhere is its own fire: the same world, the same spot and the same
    /// instant still make two ids.
    @Test func aPlacementIsGivenARandomIdUnlessToldOtherwise() {
        let world = FarshoreWorld.derivedID(islandAsset: "farshore-01")
        let moment = Date(timeIntervalSince1970: 1_000)
        let first = FarshorePlacement(worldID: world, kind: .campfire, x: 1, z: 2, createdAt: moment)
        let second = FarshorePlacement(worldID: world, kind: .campfire, x: 1, z: 2, createdAt: moment)
        #expect(first.id != second.id)

        let given = UUID()
        #expect(FarshorePlacement(id: given, worldID: world, kind: .campfire, x: 1, z: 2).id == given)
    }
}
