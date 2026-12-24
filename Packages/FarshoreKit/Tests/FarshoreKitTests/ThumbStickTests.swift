import Foundation
import Testing
@testable import FarshoreKit

/// Walking, from the thumb's side. Points on the screen, y growing downwards.
struct ThumbStickTests {
    private let down = SIMD2(200.0, 300.0)

    private func pushed(_ x: Double, _ y: Double) -> ThumbStick {
        var stick = ThumbStick(at: down)
        stick.move(to: down + SIMD2(x, y))
        return stick
    }
    private func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }

    @Test func whereverTheThumbComesDownIsTheMiddle() {
        #expect(ThumbStick(at: down).push == .zero)
        #expect(ThumbStick(at: SIMD2(5, 900)).push == .zero)
    }

    /// A resting thumb is never perfectly still, and must not creep.
    @Test func aThumbThatIsOnlyRestingDoesNotWalk() {
        let hair = ThumbStick.reach * ThumbStick.slack
        #expect(pushed(hair * 0.9, 0).push == .zero)
        #expect(pushed(4, -3).push == .zero, "the wobble of a thumb that means to stay where it is")
        #expect(length(pushed(hair * 1.1, 0).push) > 0)
        // And it sets off from nothing, and not with a jump.
        #expect(length(pushed(hair * 1.1, 0).push) < 0.05)
    }

    @Test func upTheScreenIsForward() {
        #expect(pushed(0, -40).push.y > 0)
        #expect(pushed(0, 40).push.y < 0)
        #expect(pushed(40, 0).push.x > 0)
        #expect(abs(pushed(0, -40).push.x) < 0.000_001)
    }

    /// The corners are no faster than the sides.
    @Test func noWayIsFasterThanAnother() {
        for angle in stride(from: 0.0, to: 6.28, by: 0.3) {
            #expect(abs(length(pushed(cos(angle) * 500, sin(angle) * 500).push) - 1) < 0.000_001)
        }
    }

    /// **Turning back is one short move, however far the thumb has slid.** With a
    /// middle that stays put, a thumb that has drifted two inches has two inches
    /// to come back before anything happens.
    @Test func theMiddleComesAlongBehind() {
        var stick = pushed(400, 0)
        #expect(abs(stick.thumb.x - stick.middle.x - ThumbStick.reach) < 0.000_001)
        stick.move(to: stick.thumb - SIMD2(ThumbStick.reach * 1.5, 0))
        #expect(stick.push.x < 0, "it has turned round")
    }

    @Test func allTheWayIsARun() {
        #expect(!pushed(0, -ThumbStick.reach * 0.6).isRunning)
        #expect(pushed(0, -ThumbStick.reach).isRunning)
    }
}
