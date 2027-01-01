import Foundation
import simd

/// A hare, as far as the rules of the island go: where it is, and what it is about.
struct Hare: Identifiable, Equatable, Sendable {
    enum Doing: Equatable, Sendable {
        /// In the grass, at nothing in particular or with its nose in that, for so many seconds yet.
        case sits(Double), nibbles(Double)
        /// Up on its haunches, for so many seconds so far.
        case listens(Double)
        /// On its way to there, in hops.
        case hops(SIMD2<Double>)
        /// Flat on the ground, because of somebody.
        case lies
        /// It has been running for so many seconds.
        case flees(Double)
        /// A spear has hit it, so many seconds ago. It falls, and then it lies there.
        case falls(Double)
        /// Somebody has it. There is one again in so many seconds.
        case isGone(Double)
        /// It is in that trap, flat on the ground. There is no room for its ears in there as it sits.
        case isCaught(UUID)
    }

    let id: Int
    var place: SIMD2<Double>
    /// As `LocomotionRules` has them.
    var heading: Double
    var doing: Doing
    /// Metres a second.
    var speed = 0.0

    /// Whether it lies there for somebody to take it. By then it has come to a stop, however fast it was.
    var isDown: Bool { if case .falls(let long) = doing { long >= HareRules.falling } else { false } }
    var isGone: Bool { if case .isGone = doing { true } else { false } }
    /// The trap that it is in.
    var trap: UUID? { if case .isCaught(let id) = doing { id } else { nil } }

    var ahead: SIMD2<Double> { SIMD2(sin(heading), cos(heading)) }

    /// - Parameter most: radians that it turns in a second.
    /// - Returns: how much it had to turn still.
    @discardableResult
    mutating func turn(to way: Double, _ most: Double, seconds: Double) -> Double {
        let off = (way - heading).remainder(dividingBy: 2 * .pi)
        heading += min(max(off * min(12 * seconds, 1), -most * seconds), most * seconds)
        return off
    }
    mutating func hurry(to wanted: Double, seconds: Double) {
        let most = HareRules.haste * seconds
        speed += min(max(wanted - speed, -most), most)
    }
}
