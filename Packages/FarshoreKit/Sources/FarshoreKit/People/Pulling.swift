import Foundation
import simd

/// Pulling a plant up out of the ground, in seconds from when both of their hands are round its stalks.
///
/// They take those from above, one hand beside the other, two hands' breadths over the ground. With one over the other, their thumbs up and right down at the ground
/// his head was in the leaves.
///
/// **It does not want to come.** They tug at it twice, and it gives a little and goes back. The third time they put their back into it, and it comes all at once. They
/// get up with it, and as they do they have it in front of them, the left hand takes the root off it, and the right one throws the rest of it aside.
enum Pulling {
    /// When it is out of the ground, and when it is up in front of them. When the left hand is at the root and when that is off, when the right hand lets go of the rest,
    /// and when the root is in the sack.
    static let gives = 1.0, up = 1.36, root = 1.72, off = 1.90, flung = 2.24, seconds = 2.64
    /// When they are pulling hardest, both of the times before that.
    static let tugs = [0.24, 0.60]
    /// When they get up again. That is what it gives way to, more than to their arms.
    static let rises = 1.15

    /// How high over the ground their hands are round the stalks, in metres, and how far each of them is off to its own side.
    static let high: Float = 0.18, wide: Float = 0.05
    /// Once it is up in front of them the left one is so far under the right one, and then it goes down to the root, which is so far under that.
    static let below: Float = 0.055, under: Float = 0.25
    /// How far it is on its way up to there, 0 to 1.
    static func risen(at now: Double) -> Float { Float(simd_smoothstep(gives, up, now)) }

    /// How hard they pull, 0 to 1, at each of the tugs and then until it gives.
    private static func pull(at now: Double) -> (tugs: Double, last: Double) {
        var all = 0.0
        for (n, at) in tugs.enumerated() {
            let comes: Double = simd_smoothstep(at - 0.16, at, now), goes: Double = simd_smoothstep(at, at + 0.15, now)
            all += (n == 0 ? 0.75 : 1) * comes * (1 - goes)
        }
        let comes: Double = simd_smoothstep(gives - 0.2, gives, now), goes: Double = simd_smoothstep(gives, up, now)
        return (all, comes * (1 - goes))
    }

    /// How far their hands get up with it as long as it is in the ground, in metres.
    static func lifted(at now: Double) -> Float { let (tugs, last) = pull(at: now); return Float(0.03 * tugs + 0.04 * last) }

    /// How far their back turns with it, about their left, up and ahead. They are close over it with their arms bent, lean back against it until those are straight, and
    /// when it gives a little farther than they meant to. And round to the right after what they throw.
    static func sway(at now: Double) -> SIMD3<Float> {
        /// There and back again.
        func swing(_ from: Double, _ to: Double, _ back: Double, _ end: Double) -> Double { simd_smoothstep(from, to, now) * (1 - simd_smoothstep(back, end, now)) }
        let (tugs, last) = pull(at: now), over = swing(gives, gives + 0.12, gives + 0.12, up + 0.2), throwing = swing(off, flung, flung + 0.05, seconds + 0.2)
        let close: Double = 0.08 * swing(-0.4, 0, gives, up), back: Double = 0.16 * tugs + 0.20 * last + 0.06 * over
        return SIMD3(Float(close - back), Float(-0.22 * throwing), 0)
    }

    /// How far each hand is closed, the right one first.
    static func grips(at now: Double) -> SIMD2<Float> {
        SIMD2(now >= 0 && now < flung ? 1 : 0, now >= 0 && now < up || now >= root && now < seconds ? 1 : 0)
    }

    /// How much of the earth that was heaped up over it has gone down when so much of it is done, both from 0 to 1.
    static func broken(by share: Double) -> Double { simd_smoothstep(gives, up, share * seconds) }

    /// How much of them looks at it, 0 to 1.
    static func look(at now: Double) -> Float { Float(simd_smoothstep(-0.3, 0.2, now) * (1 - simd_smoothstep(off, flung, now))) }
}
