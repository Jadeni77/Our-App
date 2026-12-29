import Foundation
import simd

/// Where a deer's hooves are. A hoof that is on the ground stays there, whatever the deer does meanwhile.
///
/// With its head in the grass it stands on other spots than with its head up: it puts one leg forward to get down there. So on its way from
/// the one to the other it takes a step with each leg that belongs somewhere else, one after the other, and stands on
/// the other three. Without that they would slide there.
///
/// Under way its legs are lifted anyhow, and in the air a hoof comes to where the walk has it. When it sets out, when it stops, and all
/// the time while it turns, that is somewhere else than where it was put down.
struct Stance {
    /// In the deer's own space, as `Figure.Pose.ankles` has them.
    private(set) var spots: [SIMD3<Float>]
    private var step: (hoof: Int, from: SIMD3<Float>, part: Float)?
    /// Under way: how far each of them is from where the walk has it.
    private var off: [SIMD3<Float>]?

    /// Metres that a hoof may be off its place, and how high it goes for a step. Seconds that one takes.
    private static let near: Float = 0.012, high: Float = 0.055, long: Float = 0.26
    /// Under way a hoof that is no higher than that is on the ground, and no leg reaches farther than so far from where the walk has it.
    private static let down: Float = 0.039, most: Float = 0.27

    init(_ spots: [SIMD3<Float>]) { self.spots = spots }

    /// - Parameter wanted: where they belong.
    mutating func stand(toward wanted: [SIMD3<Float>], seconds: Double) {
        off = nil
        if step == nil {
            let off = zip(spots, wanted).map { simd_distance(SIMD2($0.x, $0.z), SIMD2($1.x, $1.z)) }
            if let most = off.max(), most > Self.near, let hoof = off.firstIndex(of: most) { step = (hoof, spots[hoof], 0) }
        }
        for i in spots.indices where i != step?.hoof { spots[i].y = wanted[i].y }
        guard var step else { return }
        // A long one takes longer.
        let far = simd_distance(step.from, wanted[step.hoof])
        step.part = min(step.part + Float(seconds) / (Self.long * (0.7 + min(far, 0.3) * 1.5)), 1)
        let there = simd_smoothstep(0, 1, step.part), goal = wanted[step.hoof]
        spots[step.hoof] = simd_mix(step.from, goal, SIMD3(repeating: there)) + SIMD3(0, Self.high * sin(step.part * .pi) * min(far / 0.06, 1), 0)
        self.step = step.part < 1 ? step : nil
    }

    /// - Parameter wanted: where the walk has them.
    mutating func go(toward wanted: [SIMD3<Float>], seconds: Double) {
        step = nil
        var off = self.off ?? zip(spots, wanted).map { $0 - $1 }
        for i in spots.indices {
            off[i] = wanted[i].y > Self.down ? off[i] * exp(-Float(seconds) * 14) : spots[i] - wanted[i]
            off[i].y = 0
            let far = simd_length(off[i])
            if far > Self.most { off[i] *= Self.most / far }
            spots[i] = wanted[i] + off[i]
        }
        self.off = off
    }

    /// It has been put there.
    mutating func put(_ spots: [SIMD3<Float>]) { self = Stance(spots) }

    /// It has gone that far and turned by that much, in its own space, and they have stayed where they were.
    mutating func leave(_ way: SIMD2<Float>, turning angle: Float) {
        let back = simd_quatf(angle: -angle, axis: SIMD3(0, 1, 0)), way = SIMD3(way.x, 0, way.y)
        for i in spots.indices { spots[i] = back.act(spots[i]) - way }
        if let from = step?.from { step?.from = back.act(from) - way }
    }
}
