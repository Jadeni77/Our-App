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
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 50_000, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: spread) == false)
    }

    @Test func belowTheCapYouMayBuild() {
        let spread = (0..<(PlacementRules.maxCampfires - 1)).map { fire(Double($0) * 1_000, 0) }
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 50_000, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: spread))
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
        #expect(PlacementRules.canBuild(at: BuildSpot(x: inside, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing) == false)
    }

    /// **The boundary itself.** Probing only either side of it passes
    /// identically whether the code says `<` or `<=` — the exact blindness
    /// that let slice 2's warmth-radius test claim something it never checked.
    /// Inclusive: at exactly one radius apart, you may build.
    @Test func theSpacingBoundaryIsInclusive() {
        let existing = [fire(0, 0)]
        let r = ProximityRules.fireWarmthRadius
        #expect(PlacementRules.canBuild(at: BuildSpot(x: r, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing))
        #expect(PlacementRules.canBuild(at: BuildSpot(x: r + 0.01, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing))
    }

    // MARK: - Ground

    @Test func youMayNotBuildAFireInTheSea() {
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 0, z: 0, height: -1), seaLevel: 0, fires: []) == false)
    }

    /// A tree in the way, or a hillside too steep to lay a fire on.
    @Test func youMayNotBuildWhereThereIsNoRoom() {
        let spot = BuildSpot(x: 0, z: 0, height: 1, isOpen: false)
        #expect(PlacementRules.canBuild(at: spot, seaLevel: 0, fires: []) == false)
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

    /// What the button says to somebody standing at the origin with open ground ahead of
    /// them, unless told otherwise.
    private func offer(_ point: ForagePoint? = nil, dropped: SIMD2<Double>? = nil, hearths: [Hearth] = [], carried: Stock = Stock(wood: 8, stone: 8),
                       height: Double = 10) -> Offer {
        PlacementRules.offer(point, dropped: dropped, playerX: 0, playerZ: 0, spot: BuildSpot(x: 0, z: BuildSpot.ahead, height: height),
                             seaLevel: 0, hearths: hearths, carried: carried)
    }
    private func hearth(_ x: Double, _ z: Double, id: UUID = UUID(), left: Double = FireRules.full) -> Hearth { Hearth(fire(x, z, id: id), left: left) }
    private func berries(_ x: Double) -> ForagePoint { ForagePoint(id: 3, x: x, z: 0, kind: .berries) }
    private let elsewhere = FirePosition(id: UUID(), x: 5_000, z: 0)

    @Test func withNothingInReachYouAreOfferedTheFire() {
        #expect(offer() == Offer(hold: .buildFire))
    }

    /// The offer is about the place. What is missing is for the button to say, and it could
    /// not say it of something it did not offer.
    @Test func theFireIsOfferedToWhoeverHasNothingToBuildItWith() {
        #expect(offer(carried: .none) == Offer(hold: .buildFire))
    }

    @Test func inTheSeaWithNothingInReachThereIsNoVerbAtAll() {
        #expect(offer(height: -1) == .nothing)
    }

    /// **What can be taken comes before what can be changed.** Standing at a bush means you
    /// meant to eat, and neither building a fire nor putting one out gets to take that away.
    @Test func whatIsInReachBeatsBuildingAndPuttingOut() {
        #expect(offer(berries(1)) == Offer(tap: .take(berries(1))))
        #expect(offer(berries(2), hearths: [hearth(0, 1), Hearth(elsewhere, left: 100)]) == Offer(tap: .take(berries(2))))
    }

    /// **The nearer of the two**, when there is wood for the fire and something to eat
    /// beside it. Whoever wants the other takes a step toward it.
    @Test func ofAFireAndABushTheNearerIsMeant() {
        let id = UUID()
        let low = hearth(0, 1.5, id: id, left: 100)
        #expect(offer(berries(1), hearths: [low]).tap == .take(berries(1)))
        #expect(offer(berries(2), hearths: [low]).tap == .feed(id, isOut: false))
    }

    /// Where they fell is one more thing in reach, and the same goes for it.
    @Test func whatWasDroppedIsTakenBack() {
        #expect(offer(dropped: SIMD2(0, 1)) == Offer(tap: .takeBack))
        #expect(offer(dropped: SIMD2(0, ProximityRules.reachDistance)).tap == .takeBack)
        #expect(offer(dropped: SIMD2(0, ProximityRules.reachDistance + 0.01)) == Offer(hold: .buildFire))
        #expect(offer(berries(1), dropped: SIMD2(0, 2)).tap == .take(berries(1)))
        #expect(offer(berries(2), dropped: SIMD2(0, 1)).tap == .takeBack)
    }

    /// **A tap gives it wood and holding puts it out.** With wood on their back and no way
    /// to put a fire out, somebody who wants to move camp would have to burn it all first.
    @Test func atAFireATapAddsWoodAndHoldingPutsItOut() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id, left: 300), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(tap: .feed(id, isOut: false), hold: .putOut(id, isOut: false)))
        // The last one there is can be fed, and that is all.
        #expect(offer(hearths: [fires[0]]) == Offer(tap: .feed(id, isOut: false)))
    }

    @Test func aFireThatWillHoldNoMoreIsNotOfferedWood() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(hold: .putOut(id, isOut: false)))
        // And no fire is built on top of it.
        #expect(offer(hearths: [fires[0]]) == .nothing)
    }

    /// With nothing to give it, a fire that burns well says nothing. One that is going out
    /// says what it wants.
    @Test func onlyALowFireAsksForWoodYouHaveNot() {
        let id = UUID()
        let stones = Stock(stone: 8)
        #expect(offer(hearths: [hearth(0, 1, id: id, left: FireRules.low)], carried: stones) == .nothing)
        #expect(offer(hearths: [hearth(0, 1, id: id, left: FireRules.low - 1)], carried: stones).tap == .feed(id, isOut: false))
        #expect(offer(hearths: [hearth(0, 1, id: id, left: 0)], carried: stones).tap == .feed(id, isOut: true))
    }

    /// One that is out is lit, or cleared away.
    @Test func aFireThatIsOutIsLitAgain() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id, left: 0), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(tap: .feed(id, isOut: true), hold: .putOut(id, isOut: true)))
    }

    // MARK: - What each verb is

    /// **What is taken or given is a tap, what is changed is held.** Three fires are all
    /// there will ever be, and putting one out is the only thing here that takes something
    /// away.
    @Test func onlyWhatChangesTheIslandHasToBeHeld() {
        let id = UUID()
        #expect([ContextualAction.buildFire, .putOut(id, isOut: false), .putOut(id, isOut: true)].allSatisfy { $0.isHeld })
        #expect(![ContextualAction.take(berries(0)), .takeBack, .feed(id, isOut: false), .feed(id, isOut: true)].contains { $0.isHeld })
    }

    /// Asked by the button, which shows it, and by the engine, which takes it.
    @Test func everyVerbKnowsWhatItTakes() {
        let id = UUID()
        #expect(ContextualAction.buildFire.price == FireRules.price)
        #expect(ContextualAction.feed(id, isOut: true).price == Stock(wood: 1))
        #expect([ContextualAction.take(berries(0)), .takeBack, .putOut(id, isOut: false)].allSatisfy { $0.price == .none })
    }
}
