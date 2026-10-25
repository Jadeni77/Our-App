import Foundation
import Testing
@testable import FarshoreKit

/// The three questions the survival rules ask about the world. Pure, so the
/// answers can be pinned without a scene.
struct ProximityRulesTests {
    @Test func standingAtTheFireIsNearIt() {
        let fire = FirePosition(id: UUID(), x: 100, z: 100)
        #expect(ProximityRules.isNearAnyFire(playerX: 100, playerZ: 100, fires: [fire]))
    }

    @Test func acrossTheIslandIsNotNearTheFire() {
        let fire = FirePosition(id: UUID(), x: 100, z: 100)
        #expect(ProximityRules.isNearAnyFire(playerX: 400, playerZ: 400, fires: [fire]) == false)
    }

    /// The boundary itself, because "near the fire" is the difference between
    /// surviving a night and not, and an off-by-one here is a death the player
    /// cannot account for. The circle is **exclusive**: at exactly
    /// `distance == fireWarmthRadius` you are not near the fire (`isNearAnyFire`
    /// uses a strict `<`). The `r - 0.01` / `r + 0.01` probes only bracket
    /// the boundary — they pass identically whether the implementation uses
    /// `<` or `<=`, so on their own they are blind to the one distinction
    /// this test exists to pin. The `r` probe below is the one that actually
    /// distinguishes the two.
    @Test func theWarmthRadiusIsAnExclusiveCircle() {
        let r = ProximityRules.fireWarmthRadius
        let fire = FirePosition(id: UUID(), x: 0, z: 0)
        #expect(ProximityRules.isNearAnyFire(playerX: r - 0.01, playerZ: 0, fires: [fire]))
        #expect(ProximityRules.isNearAnyFire(playerX: r + 0.01, playerZ: 0, fires: [fire]) == false)
        #expect(ProximityRules.isNearAnyFire(playerX: r, playerZ: 0, fires: [fire]) == false)
    }

    /// Warmth comes from the NEAREST fire, not the first one in the array —
    /// with three fires on the island, "whichever the store happened to
    /// return first" would let a player freeze while standing in one.
    ///
    /// The in-range fire is probed in BOTH positions. `[far, near]` alone
    /// fails a read of `fires.first` but passes a read of `fires.last`, and
    /// "the newest fire only" is as wrong as "the oldest fire only".
    @Test func anyFireInRangeKeepsYouWarm() {
        let far = FirePosition(id: UUID(), x: 5_000, z: 0)
        let near = FirePosition(id: UUID(), x: 1, z: 0)
        #expect(ProximityRules.isNearAnyFire(playerX: 0, playerZ: 0, fires: [far, near]))
        #expect(ProximityRules.isNearAnyFire(playerX: 0, playerZ: 0, fires: [near, far]))
        #expect(ProximityRules.isNearAnyFire(playerX: 0, playerZ: 0, fires: [far]) == false)
    }

    @Test func withNoFiresAtAllNothingKeepsYouWarm() {
        #expect(ProximityRules.isNearAnyFire(playerX: 0, playerZ: 0, fires: []) == false)
    }

    /// A fire's `x` and `z` are not interchangeable. Every other fire in this
    /// file sits on `z == 0` or on `x == z`, which cannot tell `$0.x` from
    /// `$0.z` — so a copy-paste slip in the distance would leave a fire whose
    /// `z` offset is ignored, and nothing here would notice. Standing ON the
    /// fire is near; standing at its transpose is not.
    @Test func aFiresXAndZAreNotInterchangeable() {
        let fire = FirePosition(id: UUID(), x: 40, z: 90)
        #expect(ProximityRules.isNearAnyFire(playerX: 40, playerZ: 90, fires: [fire]))
        #expect(ProximityRules.isNearAnyFire(playerX: 90, playerZ: 40, fires: [fire]) == false)
    }

    /// The boundary itself, for the same reason the fire's is pinned: this
    /// one gates a 6× warmth drain off a height sampled from real terrain,
    /// so a player standing exactly at the waterline either freezes six
    /// times faster or does not, and "whichever the `<` happened to be"
    /// is not an answer. Exclusive — at sea level you are dry.
    @Test func belowSeaLevelIsInTheSeaAndTheWaterlineItselfIsDry() {
        #expect(ProximityRules.isInSea(playerHeight: 1.0, seaLevel: 3.0))
        #expect(ProximityRules.isInSea(playerHeight: 5.0, seaLevel: 3.0) == false)
        #expect(ProximityRules.isInSea(playerHeight: 3.0, seaLevel: 3.0) == false)
    }

    @Test func theNearestPointInReachIsTheOneOffered() {
        // NOTE: the brief's original values (near at x:10, far at x:11, player
        // at x:10.5) are exactly equidistant (0.5 each) — a tie, not a
        // nearest/farthest pair. `.min(by: <)` keeps the first element it
        // sees on a tie, so with `[far, near]` that tie silently resolved to
        // `far`, and this test failed even against the brief's own
        // unmutated implementation. Moved the player to x:10.2 so `near`
        // (distance 0.2) is unambiguously closer than `far` (distance 0.8),
        // while keeping `far` first in the array so the test still exercises
        // "nearest, not first."
        let near = ForagePoint(id: 1, x: 10, z: 0, kind: .berries)
        let far = ForagePoint(id: 2, x: 11, z: 0, kind: .berries)
        let chosen = ProximityRules.reachable(from: (x: 10.2, z: 0), among: [far, near])
        #expect(chosen?.id == near.id)
    }

    @Test func nothingOutOfReachIsOffered() {
        let far = ForagePoint(id: 1, x: 500, z: 500, kind: .berries)
        #expect(ProximityRules.reachable(from: (x: 0, z: 0), among: [far]) == nil)
    }

    @Test func anEmptyIslandOffersNothing() {
        #expect(ProximityRules.reachable(from: (x: 0, z: 0), among: []) == nil)
    }
}
