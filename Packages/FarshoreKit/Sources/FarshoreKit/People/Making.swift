import Foundation
import simd

/// How an axe is made, down on one knee: a stick off their back in the one hand and a stone out of the
/// sack in the other, the stone into the end of the stick, and a cord round both of them.
///
/// **This is the only clock there is for it**, as `Laying` is for a fire. All in seconds from when the
/// stick is in front of them.
enum Making {
    /// When the left hand has the stone, and when the stick in the right one is a handle. That is on the way
    /// to the front, with the whole arm moving: nobody sees that it was longer, and had bark on it.
    static let taken = -0.23, handle = -0.2
    /// When the stone is in it, from when to when the cord goes round, and when they are done with it and
    /// put it on their back.
    static let stone = 0.55, cord = 0.8...3.0, seconds = 3.4
    /// How many times their left hand goes round.
    private static let rounds = 4.0
    /// When the cord is heard: a little into every time round, and as it is pulled tight in the end.
    static let pulls: [Double] = {
        let times = stride(from: cord.lowerBound, to: cord.upperBound, by: 0.01)
        return stride(from: 0.1, to: rounds, by: 1).compactMap { round in times.first { Making.round(at: $0) >= round } } + [cord.upperBound - 0.05]
    }()

    /// How much of the cord is round it by then, 0 to 1. They begin slowly, and slow down for the last of it.
    private static func share(at now: Double) -> Double { simd_smoothstep(cord.lowerBound, cord.upperBound, now) }
    /// How many times their hand has gone round.
    static func round(at now: Double) -> Double { share(at: now) * rounds }

    /// How much there is of the axe: see `PackKit.axes`.
    static func parts(at now: Double) -> Int { now < stone ? 0 : 1 + Int(share(at: now) * Double(Axe.turns.count)) }

    /// How far from the middle of the handle the left hand is, in metres: at the stone, then as wide as it can go
    /// round, and in the end it pulls the cord tight.
    static func wide(at now: Double) -> Float {
        0.05 + 0.04 * low(at: now) + 0.08 * Float(simd_smoothstep(cord.upperBound - 0.05, cord.upperBound + 0.12, now))
    }
    /// How far it has gone from the stone down to where it goes round, 0 to 1. The edge would be in its way.
    static func low(at now: Double) -> Float { Float(simd_smoothstep(stone, cord.lowerBound, now)) }

    /// How much of them looks at it, 0 to 1.
    static func look(at now: Double) -> Float { Float(simd_smoothstep(-0.3, 0.3, now) * (1 - simd_smoothstep(seconds - 0.4, seconds, now))) }
}
