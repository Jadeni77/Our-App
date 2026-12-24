import Foundation
import Testing
@testable import FarshoreKit

/// Movement maths, kept out of SceneKit so it can be argued with directly.
struct LocomotionRulesTests {
    @Test func fullForwardInputMovesAtWalkSpeed() {
        let move = LocomotionRules.displacement(input: SIMD2(0, 1), heading: 0, dt: 1)
        #expect(abs(move.y - LocomotionRules.walkSpeed) < 0.0001)
        #expect(abs(move.x) < 0.0001)
    }

    /// **Diagonal input must not be faster than straight input.** Normalising
    /// is the fix, and forgetting it is the single most common movement bug in
    /// the genre — it makes running diagonally objectively correct play.
    @Test func diagonalIsNotFasterThanStraight() {
        let straight = LocomotionRules.displacement(input: SIMD2(0, 1), heading: 0, dt: 1)
        let diagonal = LocomotionRules.displacement(input: SIMD2(1, 1), heading: 0, dt: 1)
        let straightLength = sqrt(straight.x * straight.x + straight.y * straight.y)
        let diagonalLength = sqrt(diagonal.x * diagonal.x + diagonal.y * diagonal.y)
        #expect(abs(straightLength - diagonalLength) < 0.0001)
    }

    /// Partial deflection stays partial — a thumb half-over is a walk, not a run.
    @Test func partialInputMovesProportionally() {
        let half = LocomotionRules.displacement(input: SIMD2(0, 0.5), heading: 0, dt: 1)
        #expect(abs(half.y - LocomotionRules.walkSpeed * 0.5) < 0.0001)
    }

    @Test func headingRotatesTheMovement() {
        let east = LocomotionRules.displacement(input: SIMD2(0, 1), heading: .pi / 2, dt: 1)
        #expect(abs(east.x - LocomotionRules.walkSpeed) < 0.0001)
        #expect(abs(east.y) < 0.0001)
    }

    @Test func noInputIsNoMovement() {
        let still = LocomotionRules.displacement(input: SIMD2(0, 0), heading: 0, dt: 1)
        #expect(still.x == 0)
        #expect(still.y == 0)
    }

    /// Uphill is slower, downhill is not faster. Terrain that costs nothing to
    /// climb is terrain the player never reads.
    @Test func slopeSlowsTheClimbButNotTheDescent() {
        #expect(LocomotionRules.slopeFactor(from: 0, to: 0, over: 1) == 1.0)
        #expect(LocomotionRules.slopeFactor(from: 0, to: 1, over: 1) < 1.0)
        #expect(LocomotionRules.slopeFactor(from: 1, to: 0, over: 1) == 1.0)
    }

    /// The steepest there is to climb takes its time, and it can be done.
    @Test func theSteepestClimbIsSlow() {
        let factor = LocomotionRules.slopeFactor(from: 0, to: LocomotionRules.steepest, over: 1)
        #expect(factor < 0.2 && factor > 0)
    }

    /// Strafing must move the player along the camera's actual screen-right,
    /// not its opposite. `FollowCamera.follow` places the camera so its
    /// forward direction is `(sin heading, cos heading)`; for a right-handed
    /// world with `up = (0, 1, 0)`, screen-right is
    /// `cross(forward, up) = (-cos heading, sin heading)`, for every heading.
    /// A previous version of this rule had strafe pointing the exact
    /// opposite way at every angle: pushing the stick right walked the
    /// character left. Checked at a non-axis-aligned heading too, so a
    /// future sign flip cannot pass by coincidence at 0 or pi/2.
    @Test func strafeMovesAlongScreenRight() {
        let headings: [Double] = [0, .pi / 6, .pi / 2, .pi, 5 * .pi / 4]
        for heading in headings {
            let move = LocomotionRules.displacement(input: SIMD2(1, 0), heading: heading, dt: 1)
            let length = sqrt(move.x * move.x + move.y * move.y)
            let normalized = SIMD2(move.x / length, move.y / length)
            let screenRight = SIMD2(-cos(heading), sin(heading))
            let dot = normalized.x * screenRight.x + normalized.y * screenRight.y
            #expect(dot > 0.999)
        }
    }

    // MARK: - Weight

    private func speed(after seconds: Double, every dt: Double, from start: Double, toward end: Double) -> Double {
        var velocity = SIMD2(0, start)
        for _ in 0..<Int((seconds / dt).rounded()) { velocity = LocomotionRules.velocity(velocity, toward: SIMD2(0, end), dt: dt) }
        return velocity.y
    }

    /// Off the mark in a few frames: not in one, which has no weight, and not
    /// in many, which is lag.
    @Test func gettingGoingTakesAMomentAndNoMore() {
        #expect(speed(after: 1.0 / 30, every: 1.0 / 30, from: 0, toward: 2.8) < 2.8 * 0.5)
        #expect(speed(after: 0.3, every: 1.0 / 30, from: 0, toward: 2.8) > 2.8 * 0.95)
    }

    /// Stopping ends. An ease that never quite arrives has somebody creeping
    /// across the island at a millimetre a second with their legs still.
    @Test func stoppingEndsInBeingStopped() {
        #expect(speed(after: 0.5, every: 1.0 / 30, from: 2.8, toward: 0) == 0)
        // …but setting off slowly is not mistaken for stopping.
        #expect(speed(after: 1.0 / 120, every: 1.0 / 120, from: 0, toward: 0.3) > 0)
    }

    /// The same at thirty frames a second and at a hundred and twenty.
    @Test func howItFeelsDoesNotDependOnTheFrameRate() {
        let slow = speed(after: 0.2, every: 1.0 / 30, from: 0, toward: 2.8)
        let quick = speed(after: 0.2, every: 1.0 / 120, from: 0, toward: 2.8)
        #expect(abs(slow - quick) < 0.0001)
    }

    // MARK: - Water

    @Test func waterSlowsYouMoreTheDeeperItIs() {
        #expect(LocomotionRules.wadingFactor(depth: -3) == 1)
        #expect(LocomotionRules.wadingFactor(depth: 0) == 1)
        let depths = stride(from: 0.0, through: LocomotionRules.wadingDepth, by: 0.1).map(LocomotionRules.wadingFactor)
        #expect(zip(depths, depths.dropFirst()).allSatisfy { $0 > $1 })
        // Slow, and never so slow that you could not walk back out.
        #expect(LocomotionRules.wadingFactor(depth: 50) > 0.3)
    }
}
