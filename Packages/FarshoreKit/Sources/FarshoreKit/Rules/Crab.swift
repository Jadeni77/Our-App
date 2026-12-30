import Foundation
import simd

/// A crab, as far as the rules of the island go: where it is, and what it is about.
struct Crab: Identifiable, Equatable, Sendable {
    enum Doing: Equatable, Sendable {
        /// On the sand, at nothing in particular, or picking at it for so many seconds so far.
        case sits, feeds(Double)
        /// On its way to there, because it likes to.
        case goes(SIMD2<Double>)
        /// On its way into the sea, to there, because of somebody.
        case flees(SIMD2<Double>)
        /// It holds up its claws, for so many seconds so far.
        case threatens(Double)
        /// Somebody reaches for it, or has it in their hands. It holds up its claws and stays where it is.
        case isCaught
        /// In the sand under the sea, for so many seconds yet.
        case hides(Double)
    }

    let id: Int
    var place: SIMD2<Double>
    /// As `LocomotionRules` has them. That is where its claws are, and where it never goes.
    var heading: Double
    var doing: Doing = .sits
    /// Metres a second, to its left. Below nought it goes to its right.
    var speed = 0.0
    /// How far it has dug itself in, 0 to 1.
    var sunk = 0.0

    var isCaught: Bool { doing == .isCaught }

    /// Where its left side is.
    private var left: SIMD2<Double> { SIMD2(cos(heading), -sin(heading)) }

    /// Some of the way to there, **with one of its sides ahead**: whichever needs less turning. If it has to turn it does that first.
    /// - Returns: whether it is there.
    mutating func go(to goal: SIMD2<Double>, at pace: Double, seconds: Double) -> Bool {
        let way = goal - place, far = simd_length(way)
        guard far > 0.03 else {
            stop(seconds)
            return true
        }
        let toLeft = (atan2(-way.y, way.x) - heading).remainder(dividingBy: 2 * .pi), isLeft = abs(toLeft) <= .pi / 2
        let off = isLeft ? toLeft : toLeft - (toLeft < 0 ? -Double.pi : Double.pi)
        turn(by: off, seconds)
        // It does not run past it either.
        let wanted = abs(off) > 0.5 ? 0 : min(pace, 0.05 + 4 * far) * (isLeft ? 1 : -1)
        hurry(to: wanted, seconds)
        place += left * speed * seconds
        return false
    }

    /// It stays there, and turns to whoever that is.
    mutating func face(_ somebody: SIMD2<Double>, seconds: Double) {
        let way = somebody - place
        if way != .zero { turn(by: (atan2(way.x, way.y) - heading).remainder(dividingBy: 2 * .pi), seconds) }
        stop(seconds)
    }

    mutating func stop(_ seconds: Double) {
        hurry(to: 0, seconds)
        place += left * speed * seconds
    }

    private mutating func turn(by off: Double, _ seconds: Double) {
        let most = CrabRules.turning * seconds
        heading += min(max(off * 8 * seconds, -most), most)
    }
    private mutating func hurry(to wanted: Double, _ seconds: Double) {
        let most = CrabRules.haste * seconds
        speed += min(max(wanted - speed, -most), most)
    }
}
