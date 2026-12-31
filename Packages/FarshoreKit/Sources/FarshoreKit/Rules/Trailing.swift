import Foundation
import simd

/// The vines of a plant that somebody pulls out of the ground. **They come along after the stalks that a hand is closed round**: what is in the air
/// hangs down, what is on the ground is dragged over it, and once it is let go all of it falls and lies there.
///
/// Each of them is a string of points, from the stalks outwards, and every point follows the one before it at the distance that it always had. So none
/// of them gets any longer, however hard somebody pulls.
struct Trailing: Sendable {
    /// Where every point is. The first of each is where they all come from.
    private(set) var strings: [[SIMD3<Float>]]
    /// Whether they have been let go, and have come to lie.
    private(set) var isAtRest = false

    /// How far each has moved in the last step, and which of them have come down since all of it was let go. Those stay down: in the air a vine is
    /// stiff and on the ground it is not, and between the two it would tremble for ever.
    private var moved: [[SIMD3<Float>]], isDown: [[Bool]]
    /// From each point to the one before it, and how high over the ground it lay: its leaves hold it up.
    private let gaps: [[Float]], high: [[Float]]
    /// Which way each of them comes out of the stalks.
    private let ways: [SIMD3<Float>]
    /// Where the stalks are. As long as nobody has pulled at them, that is at nought.
    private(set) var stalks = SIMD3<Float>.zero
    /// How far those have moved in the last step, and whether they have been pulled at all.
    private var gone = SIMD3<Float>.zero, isLoose = false
    /// What there was of the last picture that is not a whole step, and for how many steps nothing has moved.
    private var left = 0.0, still = 0

    /// Seconds. However long a picture is, all of this goes by in steps that are as long as that.
    private static let step = 1.0 / 120
    /// The most that one bends from one leaf to the next, in radians, and how much of what is over that it makes good in one step while it is
    /// in the air. Without that they fell in a heap, like string.
    private static let bends: Float = 0.8, eager: Float = 0.06
    /// How much of its speed something keeps in the air from one step to the next, and how much of it once nobody pulls any more: all of those leaves
    /// do not fall like a stone. And how stiff a vine is there, 0 to 1.
    private static let keeps: Float = 0.985, falls: Float = 0.965, stiff: Float = 0.02

    /// - Parameters:
    ///   - strings: as they lie there.
    ///   - height: how high the ground is there.
    init(_ strings: [[SIMD3<Float>]], over height: (SIMD2<Float>) -> Float) {
        self.strings = strings
        moved = strings.map { $0.map { _ in .zero } }
        isDown = strings.map { $0.map { _ in false } }
        gaps = strings.map { string in [0] + zip(string, string.dropFirst()).map { simd_distance($0, $1) } }
        high = strings.map { $0.map { max($0.y - height(SIMD2($0.x, $0.z)), 0.004) } }
        ways = strings.map { $0.count > 1 ? simd_normalize($0[1] - $0[0]) : SIMD3(0, 0, 1) }
    }

    /// One picture.
    ///
    /// - Parameters:
    ///   - hand: where it has the stalks. `nil` once it has let them go.
    ///   - height: how high the ground is there.
    mutating func go(with hand: SIMD3<Float>?, over height: (SIMD2<Float>) -> Float, on seconds: Double) {
        // Nothing of it moves for as long as nobody has pulled.
        if let hand, !isLoose, simd_distance(hand, stalks) < 0.001 { return }
        if hand == nil, isAtRest || !isLoose { return }
        (isLoose, isAtRest) = (true, false)
        left += min(seconds, 0.1)
        let steps = Int(left / Self.step + 1e-6), from = stalks
        left -= Double(steps) * Self.step
        for step in 0..<steps {
            var most: Float = 0
            let was = stalks
            if let hand { stalks = simd_mix(from, hand, SIMD3(repeating: Float(step + 1) / Float(steps))) } else { fall(over: height) }
            gone = stalks - was
            most = simd_length(gone)
            for i in strings.indices { most = max(most, follow(i, isFree: hand == nil, over: height)) }
            still = hand == nil && most < 1e-4 ? still + 1 : 0
        }
        isAtRest = still > 24
    }

    /// The stalks by themselves, when nobody has them.
    private mutating func fall(over height: (SIMD2<Float>) -> Float) {
        let low = height(SIMD2(stalks.x, stalks.z)) + 0.015
        var next = stalks + gone * Self.falls - SIMD3(0, Self.drop, 0)
        // It does not slide on from where it comes down.
        if next.y < low { next = SIMD3(simd_mix(stalks.x, next.x, 0.3), low, simd_mix(stalks.z, next.z, 0.3)) }
        stalks = next
    }
    private static let drop = Float(9.81 * step * step)

    /// - Returns: how far the one of its points has moved that has moved farthest.
    private mutating func follow(_ i: Int, isFree: Bool, over height: (SIMD2<Float>) -> Float) -> Float {
        var most = simd_distance(stalks, strings[i][0]), along = ways[i]
        moved[i][0] = stalks - strings[i][0]
        strings[i][0] = stalks
        for k in strings[i].indices.dropFirst() {
            let was = strings[i][k], lead = strings[i][k - 1], gap = gaps[i][k], isLying = isDown[i][k] || was.y < height(SIMD2(was.x, was.z)) + high[i][k] + 0.001
            var next = was + moved[i][k] * (isDown[i][k] ? 0 : isFree ? Self.falls : Self.keeps) - SIMD3(0, Self.drop, 0)
            let free = next
            // As far from the one before it as ever, and in the air rather straight on than round a corner.
            let away = next - lead, far = simd_length(away)
            var way = simd_normalize((far > 1e-6 ? away / far : along) + along * (isLying ? 0 : Self.stiff))
            let ahead = simd_dot(way, along), side = way - along * ahead, wide = simd_length(side)
            if !isLying, ahead < cos(Self.bends), wide > 1e-6 {
                let round = acos(max(ahead, -1)), now = round - (round - Self.bends) * Self.eager
                way = along * cos(now) + side / wide * sin(now)
            }
            next = lead + way * gap
            let low = height(SIMD2(next.x, next.z)) + high[i][k]
            if next.y < low { isDown[i][k] = isFree }
            let stops = next.y < low || isDown[i][k]
            if stops {
                let drop = min(max(low - lead.y, -gap), gap), across = SIMD2(way.x, way.z), round = simd_length(across), out = (gap * gap - drop * drop).squareRoot()
                let over = round > 1e-6 ? across / round * out : SIMD2(ways[i].x, ways[i].z) * out
                next = lead + SIMD3(over.x, drop, over.y)
            }
            // What pulls at it pulls at the one before it as well, or it would swing for ever. On the ground it only goes where it is dragged.
            if k > 1 { moved[i][k - 1] -= (next - free) * 0.9 }
            moved[i][k] = stops ? SIMD3(0, min(next.y - was.y, 0), 0) : next - was
            most = max(most, simd_distance(next, was))
            strings[i][k] = next
            along = simd_normalize(next - lead)
        }
        return most
    }
}
