import Foundation

/// Which way the character is pointing, and how it catches up with where it
/// is actually walking.
///
/// Pure — no SceneKit, no UIKit: a rotation formula does not need a scene graph
/// to be correct, and keeping it out of one means "it spun the wrong way round"
/// is debuggable by reading numbers, not by walking in circles on a phone.
enum FacingRules {
    /// How somebody turns round.
    struct Haste: Sendable {
        /// How soon they are at it, and how soon they come to rest again: the higher, the sooner.
        let eager: Double
        /// Radians per second, at the most.
        let most: Double

        /// With a thumb on the stick, which does not want to wait.
        static let steered = Haste(eager: 14, most: 3 * .pi)
        /// By themselves, to something that they are going to do.
        static let unhurried = Haste(eager: 8, most: 4.4)
        /// With a log on their shoulder.
        static let laden = Haste(eager: 9, most: 3.0)
        /// After what they aim at.
        static let aiming = Haste(eager: 14, most: 3.3)
    }

    /// The angle of that way.
    ///
    /// **The convention is `LocomotionRules`', restated here on purpose so the
    /// two files cannot quietly disagree.** `FollowCamera`'s forward is
    /// `(sin heading, cos heading)` in world `(x, z)`. So the angle that makes
    /// `(sin angle, cos angle)` point along `way` is `atan2(x, z)`: **`x`
    /// first**, and not the `atan2(y, x)` a reader might paste in from habit.
    /// Swapped, it compiles, still turns smoothly and takes the shortest way
    /// round: the character would just face 90° off from the way it is
    /// walking, silently, forever.
    static func bearing(of way: SIMD2<Double>) -> Double { atan2(way.x, way.y) }

    /// How far it is from the one to the other, the shortest way round. Without that, turning from
    /// just under +pi to just over -pi, which is a hair's turn, would be almost a full circle.
    static func left(from facing: Double, to bearing: Double) -> Double {
        let far = (bearing - facing).remainder(dividingBy: 2 * .pi)
        return far == -.pi ? .pi : far
    }

    /// One picture of it: from rest faster and faster, and gently to rest again where they want to look, and never past it.
    ///
    /// Like a door with a good closer on it. What pulls does not see farther than it takes for the
    /// highest speed, and how long the picture took makes no difference.
    static func turn(_ facing: Double, at speed: Double, to bearing: Double, _ haste: Haste, dt: Double) -> (facing: Double, speed: Double) {
        let sight = 2 * haste.most / haste.eager, off = min(max(-left(from: facing, to: bearing), -sight), sight)
        let push = speed + haste.eager * off, fade = exp(-haste.eager * dt)
        let next = facing - off + (off + push * dt) * fade, now = (speed - haste.eager * push * dt) * fade, last = left(from: next, to: bearing)
        // By itself it would never quite be over.
        return abs(last) < Self.over && abs(now) < Self.over * haste.eager * 2 ? (next + last, 0) : (next, now)
    }
    /// What nobody sees of a turn: a millimetre at their toes.
    private static let over = 0.002
}
