import Foundation
import simd

/// How a fire is laid: one thing after the other, now with the one hand and now with the other,
/// first the stones and then the wood, and in the end it is lit. It is taken apart the other way
/// round.
///
/// **This is the only clock there is for it.** When a hand is down (`Hands`), when something leaves
/// it and lands (`CampfireNode`), when there is one less of it on their back and what there is to
/// hear (`Errand`): all of them ask here, so that no two of them can come apart.
enum Laying {
    /// When a hand is down with stones, and when with wood: seconds from the first time. The right
    /// one begins, and it is the turn of the other one each time.
    static let stones: [Double] = [0, 0.25, 0.5, 0.75, 1, 1.25], wood: [Double] = [1.5, 1.75, 2, 2.25]
    /// When they are done with it, and it is lit. From the last of the wood back to where they began
    /// takes them longer than from one stone to the next: that is the farthest they reach.
    static let seconds = 2.85
    /// How long it takes from their hands to where it belongs, because the ring is too wide to reach
    /// all of it; and how much later the next one leaves the same hand.
    static let fall = 0.25, apart = 0.06

    /// How much farther a hand reaches each time than to the stones in front of them, in metres: out
    /// to its own side, up, and ahead. Along the ring first, and then in to where the wood goes.
    static func reach(_ time: Int) -> SIMD3<Float> {
        if time < stones.count { return SIMD3(0.07, 0.02, 0.13) * Float(time / 2) }
        return time < stones.count + wood.count ? SIMD3(-0.08, 0.12, 0.26) + SIMD3(0, 0.05, 0.04) * Float((time - stones.count) / 2) : .zero
    }

    /// How something lies that is so much of the way from their hand to where it belongs, as anything goes that is let go of: from how it lies there.
    ///
    /// - Parameters:
    ///   - middle: of it, where it belongs.
    ///   - away: how far from there that palm was when it let go of it. If nobody did it comes down there.
    ///   - most: how far it may be turned in their hand.
    static func flight(_ part: Float, to middle: SIMD3<Float>, from away: SIMD3<Float>?, turned most: Float) -> simd_float4x4 {
        guard part < 1 else { return matrix_identity_float4x4 }
        let up = SIMD3<Float>(0, 1, 0), away = away ?? up * 0.1
        let left = 1 - part, high = min(simd_length(away) * 0.15, 0.08) * 4 * part * left, axis = simd_cross(up, away), much = simd_length(axis)
        let turn = simd_quatf(angle: min(much, most) * left, axis: much > 1e-3 ? axis / much : up)
        return simd_float4x4(translation: middle + away * left + up * high) * simd_float4x4(turn) * simd_float4x4(translation: -middle)
    }

    /// So many stones and so many sticks have left their hands when that much of it is done, 0 to 1.
    static func laid(by share: Double) -> Stock {
        func count(_ times: [Double]) -> Int { times.filter { $0 <= share * seconds }.count }
        return Stock(wood: count(wood), stone: count(stones))
    }
}
