import Foundation
import Testing
@testable import FarshoreKit

/// What the one button offers, and why it is allowed to.
///
/// All pure, so the balance is arguable in a test rather than felt for on a
/// phone this project is not allowed to automate.
struct PlacementRulesTests {
    private func fire(_ x: Double, _ z: Double, id: UUID = UUID()) -> FirePosition {
        FirePosition(id: id, x: x, z: z)
    }
    private let dryLand = (playerHeight: 10.0, seaLevel: 0.0)

    // MARK: - The cap

    /// **Unlimited fires would undo slice 2 entirely.** "Get back to the fire
    /// before dark" means nothing if you can carpet the island in them, and
    /// the cap is what keeps a camp a decision about *where* rather than a
    /// chore about *how many*.
    @Test func youMayNotExceedTheCap() {
        let spread = (0..<PlacementRules.maxCampfires).map { fire(Double($0) * 1_000, 0) }
        #expect(spread.count == PlacementRules.maxCampfires)
        #expect(PlacementRules.canBuild(atX: 50_000, z: 0,
                                        playerHeight: dryLand.playerHeight,
                                        seaLevel: dryLand.seaLevel,
                                        fires: spread) == false)
    }

    @Test func belowTheCapYouMayBuild() {
        let spread = (0..<(PlacementRules.maxCampfires - 1)).map { fire(Double($0) * 1_000, 0) }
        #expect(PlacementRules.canBuild(atX: 50_000, z: 0,
                                        playerHeight: dryLand.playerHeight,
                                        seaLevel: dryLand.seaLevel,
                                        fires: spread))
    }

    // MARK: - Spacing

    /// A fire closer than one warmth radius would sit INSIDE the area the
    /// first one already keeps warm, which makes the second one free real
    /// estate rather than a decision. (Note: their warm discs still overlap
    /// heavily at this spacing, 39% of each disc; they merely touch at TWO
    /// radii. The rule is "not inside", not "not overlapping".)
    @Test func youMayNotBuildInsideAnotherFiresWarmth() {
        let existing = [fire(0, 0)]
        let inside = ProximityRules.fireWarmthRadius - 0.01
        #expect(PlacementRules.canBuild(atX: inside, z: 0,
                                        playerHeight: dryLand.playerHeight,
                                        seaLevel: dryLand.seaLevel,
                                        fires: existing) == false)
    }

    /// **The boundary itself.** Probing only either side of it passes
    /// identically whether the code says `<` or `<=` — the exact blindness
    /// that let slice 2's warmth-radius test claim something it never checked.
    /// Inclusive: at exactly one radius apart, you may build.
    @Test func theSpacingBoundaryIsInclusive() {
        let existing = [fire(0, 0)]
        let r = ProximityRules.fireWarmthRadius
        #expect(PlacementRules.canBuild(atX: r, z: 0,
                                        playerHeight: dryLand.playerHeight,
                                        seaLevel: dryLand.seaLevel,
                                        fires: existing))
        #expect(PlacementRules.canBuild(atX: r + 0.01, z: 0,
                                        playerHeight: dryLand.playerHeight,
                                        seaLevel: dryLand.seaLevel,
                                        fires: existing))
    }

    // MARK: - Ground

    @Test func youMayNotBuildAFireInTheSea() {
        #expect(PlacementRules.canBuild(atX: 0, z: 0, playerHeight: -1, seaLevel: 0,
                                        fires: []) == false)
    }

    // MARK: - Putting one out

    @Test func standingAtAFireOffersToPutItOut() {
        let id = UUID()
        let fires = [fire(0, 0, id: id), fire(500, 500)]
        #expect(PlacementRules.fireToPutOut(atX: 0.5, z: 0, fires: fires) == id)
    }

    /// **Two fires, because with one the answer is `nil` before distance is
    /// ever looked at** — the last fire can never be put out. Written with one
    /// fire this passed with the reach rule deleted, which would have offered
    /// "put it out" everywhere on the island.
    @Test func standingNowhereNearAFireOffersNothing() {
        #expect(PlacementRules.fireToPutOut(atX: 9_000, z: 9_000,
                                            fires: [fire(0, 0), fire(5_000, 0)]) == nil)
    }

    /// The boundary itself, not only either side of it: inclusive, the same as
    /// a bush or a spring, because it is the same rule.
    @Test func theReachForPuttingAFireOutIsInclusive() {
        let id = UUID()
        let fires = [fire(0, 0, id: id), fire(5_000, 0)]
        let reach = ProximityRules.reachDistance
        #expect(PlacementRules.fireToPutOut(atX: reach, z: 0, fires: fires) == id)
        #expect(PlacementRules.fireToPutOut(atX: reach + 0.01, z: 0, fires: fires) == nil)
    }

    /// Nearest, not first in the list.
    @Test func theNearerOfTwoFiresInReachIsTheOnePutOut() {
        let near = UUID()
        let fires = [fire(2, 0), fire(-1, 0, id: near)]
        #expect(PlacementRules.fireToPutOut(atX: 0, z: 0, fires: fires) == near)
    }

    /// **You cannot put out your last fire.** Death wakes you at a fire; with
    /// none left there is nowhere to wake, and a player who has just removed
    /// their only camp has no way to understand what went wrong.
    @Test func theLastFireCannotBePutOut() {
        #expect(PlacementRules.fireToPutOut(atX: 0, z: 0, fires: [fire(0, 0)]) == nil)
    }

    // MARK: - Home

    /// Oldest surviving fire, which is the spawn one unless the player
    /// deliberately moved camp — in which case moving camp *meant* something,
    /// for free.
    @Test func homeIsTheFirstFireInTheList() {
        let first = fire(1, 1)
        #expect(PlacementRules.homeFire(among: [first, fire(2, 2)]) == first)
        #expect(PlacementRules.homeFire(among: []) == nil)
    }

    // MARK: - Which verb

    /// **Forage wins.** Standing at a bush means you meant to eat; offering
    /// "build a fire" there would take the player's most obvious intent away
    /// from them to make room for the newer feature.
    ///
    /// A fire sits at the player's own position (with a second fire so
    /// `fireToPutOut` would not be vacuously nil for having too few fires),
    /// so this test actually distinguishes "offer checked first" from
    /// "putOut checked first" — with no fires in reach, both orderings
    /// happen to answer `.take(berries)` and the precedence goes unproven.
    @Test func forageBeatsBuilding() {
        let berries = ForagePoint(id: 3, x: 0, z: 0, kind: .berries)
        let fires = [fire(5_000, 0), fire(0, 0)]
        let action = PlacementRules.action(offer: berries, playerX: 5_000, playerZ: 0,
                                           playerHeight: dryLand.playerHeight,
                                           seaLevel: dryLand.seaLevel, fires: fires)
        #expect(action == .take(berries))
    }

    @Test func withNothingInReachYouAreOfferedTheFire() {
        let action = PlacementRules.action(offer: nil, playerX: 5_000, playerZ: 0,
                                           playerHeight: dryLand.playerHeight,
                                           seaLevel: dryLand.seaLevel, fires: [])
        #expect(action == .buildFire)
    }

    @Test func standingAtAFireTheVerbIsToPutItOut() {
        let id = UUID()
        let fires = [fire(0, 0, id: id), fire(5_000, 0)]
        let action = PlacementRules.action(offer: nil, playerX: 0, playerZ: 0,
                                           playerHeight: dryLand.playerHeight,
                                           seaLevel: dryLand.seaLevel, fires: fires)
        #expect(action == .putOut(id))
    }

    @Test func inTheSeaWithNothingInReachThereIsNoVerbAtAll() {
        let action = PlacementRules.action(offer: nil, playerX: 0, playerZ: 0,
                                           playerHeight: -1, seaLevel: 0, fires: [])
        #expect(action == nil)
    }
}
