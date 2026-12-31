import Foundation
import simd

/// Setting a root into the ground, in seconds from when the hand that has it is there.
///
/// **By hand, and with both of them.** The left one presses it down into the loose earth. Then they draw more of that over it from both sides, twice, and pat
/// it down.
///
/// This is the only clock there is for it, as `Laying` is for a fire: where a hand is (`Hands`), how much of the heap is there (`IslandEngine`) and what there
/// is to hear (`Errand`) all ask here.
enum Planting {
    /// When it is in the ground and the left hand lets go of it. When they have drawn the earth over it, both of the times. When they pat it, and when they
    /// are done.
    static let set = 0.40, draws = [1.05, 1.65], pats = [2.01, 2.35], seconds = 2.55
    /// When there is something to be heard of that: the earth, each time that they draw at it, and under their hands.
    static let noises = [0.76, 1.38, 2.01]

    /// Where a hand is.
    enum Stage: Int, CaseIterable {
        /// The left one, with the root over the place and then in it. The right one is on the ground beside that until then, and they lean on it.
        case over, within, beside
        /// Out to its own side, and in again with the earth. The second time it comes from their own side of it.
        case out, drawn, outAgain, drawnAgain
        /// Over the heap, and on it.
        case above, on

        /// Where that is from the middle of the place, in metres: out to its own side, up, and ahead.
        var reach: SIMD3<Float> {
            switch self {
            case .over: SIMD3(0, 0.06, 0)
            case .within: SIMD3(0, -0.05, 0)
            case .beside: SIMD3(0.16, 0.02, 0)
            case .out: SIMD3(0.25, 0.035, 0.09)
            case .drawn: SIMD3(0.085, 0.055, 0.03)
            case .outAgain: SIMD3(0.22, 0.035, -0.11)
            case .drawnAgain: SIMD3(0.075, 0.08, -0.01)
            case .above: SIMD3(0.06, 0.13, 0.02)
            case .on: SIMD3(0.06, 0.08, 0.02)
            }
        }
        /// Which way the fingers point, and the palm, for the hand on that side: −1 is the right one.
        func turned(_ side: Float) -> (fingers: SIMD3<Float>, palm: SIMD3<Float>) {
            switch self {
            case .over, .within: (SIMD3(-side * 0.35, -0.5, 0.8), SIMD3(-side * 0.25, -0.95, 0))
            case .beside, .above, .on: (SIMD3(-side * 0.35, -0.35, 0.87), SIMD3(-side * 0.2, -0.95, 0))
            case .out, .drawn: (SIMD3(-side * 0.3, -0.4, 0.87), SIMD3(-side * 0.8, -0.35, -0.45))
            case .outAgain, .drawnAgain: (SIMD3(-side * 0.35, -0.45, 0.82), SIMD3(-side * 0.85, -0.4, 0.2))
            }
        }
    }
    /// When the left hand has it out of the sack.
    static let has = -0.28
    /// What both hands do once it is in there, and when they are at each of those.
    static let both: [(at: Double, stage: Stage)] = [(0.72, .out), (draws[0], .drawn), (1.32, .outAgain), (draws[1], .drawnAgain), (1.85, .above), (pats[0], .on), (2.19, .above), (pats[1], .on), (seconds, .on)]
    /// How high a hand is lifted on the way from the one to the other, in metres. With earth in front of it it stays on the ground.
    static func lifted(from: Stage, to: Stage) -> Float {
        switch (from, to) {
        case (.within, .out), (.drawn, .outAgain): 0.08
        case (.beside, .out): 0.05
        default: 0
        }
    }

    /// How far each hand is closed, the right one first.
    static func grips(at now: Double) -> SIMD2<Float> { SIMD2(now > -0.3 && now < seconds ? 0.2 : 0, now >= seconds ? 0 : now > has && now < set ? 0.8 : now > 0 ? 0.2 : 0) }

    /// Whether it is in the ground when so much of it is done, 0 to 1.
    static func isSet(by share: Double) -> Bool { share * seconds >= set }

    /// How much of the heap is there when so much of it is done, both from 0 to 1.
    static func heaped(by share: Double) -> Double {
        let now = share * seconds, first: Double = simd_smoothstep(0.72, draws[0], now), second: Double = simd_smoothstep(1.32, draws[1], now)
        return 0.6 * first + 0.4 * second
    }
}
