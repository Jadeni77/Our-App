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
        let thigh, calf, foot, toes: Int
        /// The points of the skin that make the underside of the boot.
        let sole: [Int]
    }
    private let legs: [Leg]
    private let figure: Figure
    /// How high the toes of somebody are who stands there.
    private let low: Float

    /// Hips never drop farther than this, however steep it is.
    static let reach: Float = 0.42

    init?(_ figure: Figure) {
        let legs = ["L", "R"].compactMap { side -> Leg? in
            guard let thigh = figure.bone("\(side) Thigh"), let calf = figure.bone("\(side) Calf"),
                  let foot = figure.bone("\(side) Foot"), let toes = figure.bone("\(side) Toe0") else { return nil }
            let sole = figure.points.indices.filter { figure.points[$0].y < 0.02 && (figure.points[$0].x > 0) == (side == "L") }
            return Leg(thigh: thigh, calf: calf, foot: foot, toes: toes, sole: sole)
        }
        guard legs.count == 2 else { return nil }
        self.legs = legs
        self.figure = figure
        let stood = figure.clips["idle"]?.pose(at: 0)
        low = stood.map { pose in zip(pose.ankles, figure.feet(of: pose)).map { $0.y + $1.y }.max() ?? 0 } ?? 0
    }

    /// Where their feet are to be, and how much each of them is in the air. It is the toes that count: the heel comes up long before those do.
    func places(in pose: Figure.Pose) -> [Boots.Place] {
        zip(pose.ankles, figure.feet(of: pose)).map { ankle, foot in
            let toes = ankle + foot
            return Boots.Place(at: SIMD2(Double(toes.x), Double(toes.z)), up: Double(simd_smoothstep(0.02, 0.05, toes.y - low)))
        }
    }

    /// Their feet where they really are, before they are put on the ground. Each leg goes round with its foot, and with its knee.
    /// Off the ground the toes hang down, and the hips are over the other foot. A foot that is far behind stands on its toes, and
    /// for one that is far ahead the hips come down.
    func put(_ pose: Figure.Pose, at boots: [Boots.Boot], _ stood: inout Stood, seconds: Double) -> Figure.Pose {
        var pose = pose
        let (turns, places) = figure.joints(of: pose), up = SIMD3<Float>(0, 1, 0)
        var short: Float = 0
        for (i, (leg, boot)) in zip(legs, boots).enumerated() {
            let round = simd_quatf(angle: Float(boot.way), axis: up), high = Float(boot.lift), hip = places[leg.thigh], was = pose.ankles[i]
            let foot = places[leg.toes] - places[leg.foot], toes = SIMD3(Float(boot.at.x), was.y + foot.y + high * Self.step, Float(boot.at.y))
            // No leg is straighter than it was, or than any leg.
            let long = max(simd_distance(hip, was), 0.985 * (simd_length(figure.bones[leg.calf].offset) + simd_length(figure.bones[leg.foot].offset)))
            var tip = stood.heels[i] * exp(-Float(seconds) * (high > 0 ? min(24 * high, 8) : 3)), ankle = SIMD3<Float>.zero
            func turned() -> simd_quatf { round * simd_quatf(angle: tip + high * 0.35, axis: SIMD3(1, 0, 0)) }
            for _ in 0..<3 {
                ankle = toes - turned().act(foot)
                // The more it is behind them, the more of it: all at once, and the knee gave a start as the foot went by under the hip.
                // And it begins a little before the leg is straight, or the knee stops dead when it is.
                let far = Self.over(simd_distance(hip, ankle) - long) * simd_smoothstep(0, 0.12, hip.z - toes.z)
                tip = min(tip + far / 0.15, 0.9)
            }
            ankle = toes - turned().act(foot)
            stood.heels[i] = tip
            pose.ankles[i] = ankle
            pose.turns[leg.thigh] = turns[figure.bones[leg.thigh].parent].inverse * round * turns[leg.thigh]
            pose.turns[leg.foot] = turns[leg.calf].inverse * simd_quatf(angle: tip + high * 0.35, axis: SIMD3(1, 0, 0)) * turns[leg.foot]
            let far = simd_distance(SIMD2(hip.x, hip.z), SIMD2(ankle.x, ankle.z))
            short = max(short, hip.y - ankle.y - max(long * long - far * far, 0).squareRoot())
        }
        let off = stood.low - min(short, 0.12), push = stood.sinking + Self.eager * off, fade = exp(-Self.eager * Float(seconds))
        (stood.low, stood.sinking) = (max(min(short, 0.12) + (off + push * Float(seconds)) * fade, 0), (stood.sinking - Self.eager * push * Float(seconds)) * fade)
        let lifts = boots.map { Float($0.lift) }
        pose.hips += SIMD3((lifts[1] - lifts[0]) * 0.025, -stood.low, 0)
        return pose
    }
    /// What there is to it that takes longer than a picture. A leg that is all but straight makes centimetres at the knee of millimetres at the hips.
    struct Stood {
        /// How far each heel is up, as an angle. It comes down again slowly, and not while the foot is just being lifted: the leg stayed straight for as long
        /// as that lasted, and then the knee made up for it all at once.
        var heels = SIMD2<Float>.zero
        /// How far their hips have come down, and how fast they do.
        var low: Float = 0, sinking: Float = 0
    }
    private static let eager: Float = 14
    /// What is above nought, and round the corner there, for as long as it is two centimetres from it.
    private static func over(_ much: Float) -> Float {
        let soft: Float = 0.02, near = min(max(much + soft, 0), 2 * soft)
        return max(much - soft, 0) + near * near / (4 * soft)
    }
    /// How high an ankle goes for a wide step of its own.
    private static let step: Float = 0.085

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
