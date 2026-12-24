import Foundation
import simd

/// Puts a figure's feet on ground that is not flat.
///
/// Every clip was recorded on a studio floor. On a hillside that leaves one
/// foot inside the hill and the other in the air, so after the pose is chosen
/// the hips come down to where the lower foot can reach, and each leg is bent
/// so its foot meets the ground under it. The swing of the step is untouched: a
/// foot that was ten centimetres up is still ten centimetres up.
struct Footing {
    private struct Leg { let thigh, calf, foot: Int }
    private let legs: [Leg]
    private let figure: Figure

    /// Hips never drop farther than this, however steep it is.
    static let reach: Float = 0.42

    init?(_ figure: Figure) {
        let legs = ["L", "R"].compactMap { side -> Leg? in
            guard let thigh = figure.bone("\(side) Thigh"), let calf = figure.bone("\(side) Calf"),
                  let foot = figure.bone("\(side) Foot") else { return nil }
            return Leg(thigh: thigh, calf: calf, foot: foot)
        }
        guard legs.count == 2 else { return nil }
        self.legs = legs
        self.figure = figure
    }

    /// `rise` says how far above the figure's own feet the ground is, at a
    /// spot given in the figure's own space.
    func settle(_ pose: Figure.Pose, on rise: (SIMD2<Float>) -> Float) -> Figure.Pose {
        var pose = pose
        let (turns, places) = figure.joints(of: pose)
        let lifts = legs.map { rise(SIMD2(places[$0.foot].x, places[$0.foot].z)) }
        let drop = max(min(lifts.min() ?? 0, 0), -Self.reach)
        pose.hips.y += drop
        for (leg, lift) in zip(legs, lifts) {
            let hip = places[leg.thigh] + SIMD3(0, drop, 0)
            let knee = places[leg.calf] + SIMD3(0, drop, 0)
            let ankle = places[leg.foot] + SIMD3(0, drop, 0)
            let goal = places[leg.foot] + SIMD3(0, lift, 0)
            let (thighTurn, calfTurn) = Self.bend(hip: hip, knee: knee, ankle: ankle, to: goal)
            let thigh = thighTurn * turns[leg.thigh], calf = calfTurn * turns[leg.calf]

            // A planted foot lies along the slope; one in the air does not care.
            let at = SIMD2(places[leg.foot].x, places[leg.foot].z), step: Float = 0.12
            let slope = simd_normalize(SIMD3(rise(at - SIMD2(step, 0)) - rise(at + SIMD2(step, 0)), 2 * step,
                                             rise(at - SIMD2(0, step)) - rise(at + SIMD2(0, step))))
            let planted = 1 - simd_smoothstep(0.12, 0.26, places[leg.foot].y)
            let lie = Figure.between(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(from: SIMD3(0, 1, 0), to: slope), planted)
            let foot = lie * turns[leg.foot]

            let above = figure.bones[leg.thigh].parent
            pose.turns[leg.thigh] = (above >= 0 ? turns[above].inverse : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) * thigh
            pose.turns[leg.calf] = thigh.inverse * calf
            pose.turns[leg.foot] = calf.inverse * foot
        }
        return pose
    }

    /// The turns, in the figure's space, that bring an ankle to `goal` by
    /// bending the knee and swinging the hip. A goal out of reach is reached
    /// toward.
    static func bend(hip: SIMD3<Float>, knee: SIMD3<Float>, ankle: SIMD3<Float>,
                     to goal: SIMD3<Float>) -> (thigh: simd_quatf, calf: simd_quatf) {
        let upper = simd_distance(hip, knee), lower = simd_distance(knee, ankle)
        guard upper > 1e-4, lower > 1e-4, simd_distance(goal, hip) > 1e-4 else {
            return (simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        }
        let want = min(max(simd_distance(goal, hip), abs(upper - lower) + 0.01), (upper + lower) * 0.9995)
        let up = (hip - knee) / upper, down = (ankle - knee) / lower
        let now = acos(min(max(simd_dot(up, down), -1), 1))
        let then = acos(min(max((upper * upper + lower * lower - want * want) / (2 * upper * lower), -1), 1))
        // A dead-straight leg has no plane of its own; knees bend forward.
        let across = simd_cross(up, down)
        let axis = simd_length(across) > 0.02 ? simd_normalize(across) : SIMD3<Float>(-1, 0, 0)
        let fold = simd_quatf(angle: then - now, axis: axis)
        let reached = knee + fold.act(ankle - knee)
        let swing = simd_quatf(from: simd_normalize(reached - hip), to: simd_normalize(goal - hip))
        return (swing, swing * fold)
    }
}
