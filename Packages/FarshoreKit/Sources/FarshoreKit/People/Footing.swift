import Foundation
import simd

/// Puts a figure's feet on ground that is not flat.
///
/// Every clip was recorded on a studio floor. On a hillside that leaves one
/// foot inside the hill and the other in the air, so after the pose is chosen
/// the hips come down to where the lower foot can reach, and each leg is bent
/// so its foot meets the ground under it. The swing of the step is untouched: a
/// foot that was ten centimetres up is still ten centimetres up.
///
/// On the flat as well: a pose may be half way between two, and the legs are bent until
/// the ankles are where they belong in it (`Figure.Pose.ankles`).
struct Footing {
    private struct Leg {
        let thigh, calf, foot: Int
        /// The points of the skin that make the underside of the boot.
        let sole: [Int]
    }
    private let legs: [Leg]
    private let figure: Figure

    /// Hips never drop farther than this, however steep it is.
    static let reach: Float = 0.42

    init?(_ figure: Figure) {
        let legs = ["L", "R"].compactMap { side -> Leg? in
            guard let thigh = figure.bone("\(side) Thigh"), let calf = figure.bone("\(side) Calf"),
                  let foot = figure.bone("\(side) Foot") else { return nil }
            let sole = figure.points.indices.filter { figure.points[$0].y < 0.02 && (figure.points[$0].x > 0) == (side == "L") }
            return Leg(thigh: thigh, calf: calf, foot: foot, sole: sole)
        }
        guard legs.count == 2 else { return nil }
        self.legs = legs
        self.figure = figure
    }

    /// `rise` says how far above the figure's own feet the ground is, at a
    /// spot given in the figure's own space.
    func settle(_ pose: Figure.Pose, on rise: (SIMD2<Float>) -> Float) -> Figure.Pose {
        var pose = pose
        let joints = figure.joints(of: pose), (turns, places) = joints
        let feet = zip(legs, pose.ankles).map { leg, ankle -> (goal: SIMD3<Float>, lie: simd_quatf) in
            // How high the ankle is over the lowest point of its boot, tipped as that is. Any
            // lower, and the boot is in the ground.
            let high = places[leg.foot].y - (leg.sole.map { figure.skin($0, joints).y }.min() ?? 0)
            let up = max(ankle.y - high, 0)

            // A boot on the ground lies along it, and is taller then, measured straight up. One
            // that is well up in the air does not care.
            let at = SIMD2(ankle.x, ankle.z), step: Float = 0.12
            let slope = simd_normalize(SIMD3(rise(at - SIMD2(step, 0)) - rise(at + SIMD2(step, 0)), 2 * step,
                                             rise(at - SIMD2(0, step)) - rise(at + SIMD2(0, step))))
            let planted = 1 - simd_smoothstep(0.05, 0.25, up)
            let lie = Figure.between(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(from: SIMD3(0, 1, 0), to: slope), planted)
            return (SIMD3(at.x, rise(at) + up + high * (1 + (1 / slope.y - 1) * planted), at.y), lie)
        }
        // As far down as the lower foot has to go.
        let drop = max(min(zip(feet, pose.ankles).map { $0.goal.y - $1.y }.min() ?? 0, 0), -Self.reach)
        pose.hips.y += drop
        for (leg, foot) in zip(legs, feet) {
            let way = foot.goal - (places[leg.thigh] + SIMD3(0, drop, 0))
            let (thigh, knee) = bend(leg, turns[leg.thigh], along: way) ?? (turns[leg.thigh], pose.turns[leg.calf])
            let calf = thigh * knee

            let above = figure.bones[leg.thigh].parent
            pose.turns[leg.thigh] = (above >= 0 ? turns[above].inverse : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) * thigh
            pose.turns[leg.calf] = knee
            pose.turns[leg.foot] = calf.inverse * foot.lie * turns[leg.foot]
        }
        return pose
    }

    /// How to hold a leg so that it goes from the hip along `way` and ends there: the thigh in
    /// the figure's own space, and the calf within the thigh. What is out of reach is reached
    /// toward.
    ///
    /// **A knee is a hinge.** Everything recorded turns it about the thigh's z axis and no
    /// other. So does this, and it need not ask a leg that is straight which way it bends.
    private func bend(_ leg: Leg, _ thigh: simd_quatf, along way: SIMD3<Float>) -> (thigh: simd_quatf, calf: simd_quatf)? {
        let upper = figure.bones[leg.calf].offset, lower = figure.bones[leg.foot].offset
        let a = simd_length(upper), b = simd_length(lower), far = simd_length(way)
        guard far > 1e-4 else { return nil }
        let reach = min(max(far, abs(a - b) + 0.01), (a + b) * 0.9995)
        let inside = acos(min(max((a * a + b * b - reach * reach) / (2 * a * b), -1), 1))
        let calf = simd_quatf(angle: inside - .pi, axis: SIMD3(0, 0, 1))
        let foot = thigh.act(upper + calf.act(lower))
        return (simd_quatf(from: simd_normalize(foot), to: way / far) * thigh, calf)
    }
}
