import Foundation
import simd

/// How a piece of meat is roasted and eaten, down on one knee at a fire: a stick off their back in the one hand and the meat out of the
/// sack in the other, the one onto the other, out over the flames until it is brown, and up to the mouth.
///
/// **This is the only clock there is for it**, as `Making` is for a tool. All in seconds from when the stick is in front of them.
enum Roasting {
    /// When the left hand has the meat, when that is at the point of the stick, and when it is where it stays.
    static let taken = -0.23, point = 0.42, on = 0.66
    /// From when to when it is over the flames.
    static let over = 1.35...4.45
    /// When fat drips out of it into them, once it is hot enough for that. It goes on hissing for most of a second each time.
    static let drips = [1.60, 2.25, 2.80, 3.30, 3.75]
    /// There is none in a root. But once it is hot right through what is sweet about it comes out at the ends.
    static func drips(of food: Supply) -> [Double] { food == .root ? Array(drips.suffix(2)) : drips }
    /// When they bite into it. After the last time there is none of it left.
    static let bites = [5.20, 5.85, 6.50]
    /// When they begin to put the stick away, when it is up beside their head for that, and when it is where it came from.
    static let back = 6.75, beside = 7.10, seconds = 7.55

    /// How brown it is, 0 to 1. It takes a moment until it begins.
    static func brown(at now: Double) -> Float { simd_smoothstep(Float(over.lowerBound) + 0.3, Float(over.upperBound), Float(now)) }
    /// How many times they have bitten into it.
    static func eaten(at now: Double) -> Int { bites.count { $0 <= now } }

    /// How far the stick is on its way from in front of them to the flames, and from there to the mouth, 0 to 1.
    static func out(at now: Double) -> Float { simd_smoothstep(Float(on) + 0.02, Float(over.lowerBound), Float(now)) }
    static func up(at now: Double) -> Float { simd_smoothstep(Float(over.upperBound), Float(bites[0]) - 0.12, Float(now)) }
    /// And from there to beside their head. It has to be past their face before it can go over the shoulder.
    static func away(at now: Double) -> Float { simd_smoothstep(Float(back), Float(beside), Float(now)) }
    /// How far the meat is from the end of the stick to where it stays on it.
    static func along(at now: Double) -> Float { simd_smoothstep(Float(point), Float(on), Float(now)) }
    /// How far they turn it over the flames, in radians: a little to the one side, and to the other.
    static func turned(at now: Double) -> Float {
        let since = Float(now - over.lowerBound), long = Float(over.upperBound - over.lowerBound)
        return 0.55 * sin(since / long * 4 * .pi) * simd_smoothstep(0, 0.4, since) * simd_smoothstep(0, 0.4, long - since)
    }
    /// How far it is from their teeth, 0 to 1: with each bite it is there, and in between they have it a little way off.
    static func off(at now: Double) -> Float {
        1 - bites.map { bite in
            let since = Float(now - bite)
            return since < 0 ? simd_smoothstep(-0.16, 0, since) : 1 - simd_smoothstep(0.06, 0.24, since)
        }.max()!
    }
    /// How far their left hand is closed: round the meat, and then hardly at all, on their thigh.
    static func grip(at now: Double) -> Float { now < taken ? 0 : now < on ? 0.45 : 0.12 }
    /// How much of them looks at it, 0 to 1. Not at what is in front of their mouth.
    static func look(at now: Double) -> Float { simd_smoothstep(-0.3, 0.3, Float(now)) * (1 - simd_smoothstep(Float(over.upperBound), Float(over.upperBound) + 0.5, Float(now))) }
}
