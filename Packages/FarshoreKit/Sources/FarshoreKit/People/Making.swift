import Foundation
import simd

/// How a tool is made, down on one knee: a stick off their back in the one hand and a stone out of
/// the sack in the other, the stone into the end of the stick, and a cord round both of them.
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

    /// How far it is from the lower end of it to the middle of its stone, and to where the right hand has it. And how many
    /// turns of cord go round it.
    static func measures(of tool: Tool) -> (head: Float, right: Float, turns: Int) {
        switch tool {
        case .axe: (Axe.head, 0.21, Axe.turns.count)
        case .spear: (Spear.head, 1.10, Spear.turns.count)
        case .spade: (Spade.head, 0.75, Spade.turns.count)
        case .rod: (Rod.head, Rod.right, Rod.turns.count)
        }
    }
    /// How much there is of it: see `PackKit.tools`.
    static func parts(of tool: Tool, at now: Double) -> Int { now < stone ? 0 : 1 + Int(share(at: now) * Double(measures(of: tool).turns)) }
    /// How long a pole is by then, of all that it will be, and how far up it their hand has it. It is longer than what they have on their
    /// back: they take it where they take any other stick, and it comes out of the bundle as they draw it to the front.
    static func pole(of tool: Tool, at now: Double) -> (long: Float, right: Float) {
        // The one gets its stone at the end that they took it by, and the other one below that.
        let isBelow = tool == .spear, long = isBelow ? Spear.stick : tool == .rod ? Rod.long : Spade.stick, taken = PackKit.half + (isBelow ? Harness.top.y : -Harness.top.y)
        let part = Float(simd_smoothstep(handle, 0.15, now))
        return (simd_mix(2 * PackKit.half / long, 1, part), simd_mix(taken, measures(of: tool).right, part))
    }

    /// How far from the middle of the handle the left hand is, in metres: at the stone, then as wide as it can go
    /// round, and in the end it pulls the cord tight.
    static func wide(at now: Double) -> Float {
        0.05 + 0.04 * low(at: now) + 0.08 * Float(simd_smoothstep(cord.upperBound - 0.05, cord.upperBound + 0.12, now))
    }
    /// How far it has gone from the stone down to where it goes round, 0 to 1. The edge would be in its way.
    static func low(at now: Double) -> Float { Float(simd_smoothstep(stone, cord.lowerBound, now)) }

    /// How far their back turns with it, about their left, up and ahead. **Nobody only does that with their hands**: they press the stone in,
    /// bend over it as the cord goes round, a little to and fro with every time, and pull it tight with their shoulders.
    static func sway(at now: Double) -> SIMD3<Float> {
        func near(_ at: Double, _ before: Double, _ after: Double) -> Double { simd_smoothstep(at - before, at, now) * (1 - simd_smoothstep(at, at + after, now)) }
        let turn = 2 * .pi * round(at: now), winds = simd_smoothstep(cord.lowerBound - 0.1, cord.lowerBound + 0.4, now) * (1 - simd_smoothstep(cord.upperBound - 0.5, cord.upperBound - 0.05, now))
        let bent = 0.08 * near(stone + 0.05, 0.35, 0.3) + 0.05 * simd_smoothstep(cord.lowerBound, 1.8, now) * (1 - simd_smoothstep(cord.upperBound - 0.35, cord.upperBound, now)) - 0.09 * near(cord.upperBound + 0.08, 0.3, 0.3)
        return SIMD3(Float(bent + 0.02 * winds * sin(turn)), Float(-0.035 * winds * sin(turn) - 0.05 * near(stone + 0.05, 0.35, 0.3)), Float(-0.015 * winds * cos(turn)))
    }

    /// How much of them looks at it, 0 to 1.
    static func look(at now: Double) -> Float { Float(simd_smoothstep(-0.3, 0.3, now) * (1 - simd_smoothstep(seconds - 0.4, seconds, now))) }
}
