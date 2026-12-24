import Foundation
import Testing
@testable import FarshoreKit

/// **The same swipe must turn you the same amount however many events it
/// arrives in.** That was once false here. A drag reports how far it has come
/// since it *began*, and adding those up integrates it: the turn grew with how
/// long the finger was down and how often the screen reported, and not with how
/// far it went. Nothing could catch that while the arithmetic lived inside a
/// gesture closure, which is why this is a type.
struct LookFingerTests {
    /// How far a stroke turns the view, reported in this many pieces.
    private func turn(across: Double, down: Double = 0, inSteps steps: Int) -> (heading: Double, pitch: Double) {
        var finger = LookFinger(at: SIMD2(100, 100), when: 0)
        var total = (heading: 0.0, pitch: 0.0)
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let turned = LookFinger.turn(finger.move(to: SIMD2(100 + across * t, 100 + down * t), when: t))
            total.heading += turned.heading
            total.pitch += turned.pitch
        }
        return total
    }

    /// 30 events is a swipe over half a second on an ordinary screen; 120 is the
    /// same swipe over a whole one on a screen that reports twice as often.
    @Test func theSameSwipeTurnsTheSameAmountHoweverManyEventsItArrivesIn() {
        let once = turn(across: 200, down: 80, inSteps: 1)
        for steps in [2, 5, 30, 60, 120, 400] {
            let often = turn(across: 200, down: 80, inSteps: steps)
            #expect(abs(often.heading - once.heading) < 0.000_000_1)
            #expect(abs(often.pitch - once.pitch) < 0.000_000_1)
        }
    }

    /// The clearest statement of the same bug: the world used to keep spinning
    /// for as long as you did not move.
    @Test func holdingStillTurnsNothing() {
        var finger = LookFinger(at: .zero, when: 0)
        _ = finger.move(to: SIMD2(200, 40), when: 0.1)
        for event in 1...60 { #expect(finger.move(to: SIMD2(200, 40), when: 0.1 + Double(event) / 60) == .zero) }
    }

    @Test func aStrokeThatComesBackLeavesTheViewWhereItWas() {
        var finger = LookFinger(at: .zero, when: 0), heading = 0.0
        for (event, x) in [40.0, 90, 160, 120, 60, 0].enumerated() {
            heading += LookFinger.turn(finger.move(to: SIMD2(x, 0), when: Double(event) / 60)).heading
        }
        #expect(abs(heading) < 0.000_000_1)
    }

    /// A second touch starts from where it lands. Starting from where the last
    /// one ended would swing the view by the distance between them.
    @Test func aNewTouchStartsFromNothing() {
        var first = LookFinger(at: .zero, when: 0)
        _ = first.move(to: SIMD2(300, 0), when: 0.2)
        var second = LookFinger(at: SIMD2(40, 0), when: 1)
        #expect(second.move(to: SIMD2(50, 0), when: 1.02) == SIMD2(10, 0))
    }

    /// Dragging right swings the view right, which is the world going the other
    /// way; dragging down looks down. Both have been the wrong way round once.
    @Test func theViewGoesTheWayTheFingerDoes() {
        #expect(LookFinger.turn(SIMD2(100, 0)).heading < 0)
        #expect(LookFinger.turn(SIMD2(-100, 0)).heading > 0)
        #expect(LookFinger.turn(SIMD2(0, 100)).pitch > 0)
        #expect(LookFinger.turn(SIMD2(0, 100), isInverted: true).pitch < 0)
        #expect(LookFinger.turn(SIMD2(100, 0), isInverted: true).heading < 0, "only up and down is inverted")
    }

    @Test func theSettingIsHowMuchFasterItIs() {
        let usual = LookFinger.turn(SIMD2(50, 50)), twice = LookFinger.turn(SIMD2(50, 50), speed: 2)
        #expect(abs(twice.heading - usual.heading * 2) < 0.000_000_1)
        #expect(abs(twice.pitch - usual.pitch * 2) < 0.000_000_1)
    }

    // MARK: - Letting go

    /// What the view coasts on after the finger lifts.
    @Test func aFlickLeavesWithTheSpeedItHad() {
        var finger = LookFinger(at: .zero, when: 0)
        for event in 1...12 { _ = finger.move(to: SIMD2(Double(event) * 10, 0), when: Double(event) / 60) }
        let speed = finger.speed(when: 12.0 / 60)
        #expect(abs(speed.x - 600) < 1)
        #expect(speed.y == 0)
    }

    /// Somebody who has come to rest has finished turning, and the view must not
    /// then slide off what they were looking at.
    @Test func aFingerThatHadStoppedLeavesWithNone() {
        var finger = LookFinger(at: .zero, when: 0)
        for event in 1...12 { _ = finger.move(to: SIMD2(Double(event) * 10, 0), when: Double(event) / 60) }
        #expect(finger.speed(when: 12.0 / 60 + 0.3) == .zero)
        #expect(LookFinger(at: .zero, when: 0).speed(when: 0) == .zero)
    }
}
