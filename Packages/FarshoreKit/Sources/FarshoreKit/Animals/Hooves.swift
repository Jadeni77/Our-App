import Foundation
import simd

/// Puts a deer's hooves on ground that is not flat.
///
/// What `Footing` is for people. A deer is longer than it is wide, and it is on a hillside with its fore end higher than its hind end:
/// so first its trunk comes to lie along the ground, and then every leg is bent until its hoof is as high over the ground
/// under it as it was over the flat.
struct Hooves {
    private struct Leg {
        /// The bones that move, from the shoulder or the hip down to the hoof.
        let chain: [Int]
        /// The way from each of their joints to the next one, in its own frame.
        let along: [SIMD3<Float>]
        /// How much each of them bends when the leg is to be shorter or longer. The elbow in front; behind, stifle and hock open
        /// and close together, because the same cord goes over both.
        let gives: [Float]
        /// Its place in `Figure.Pose.ankles`.
        let foot: Int
    }
    private let legs: [Leg]
    private let figure: Figure
    /// How far in front of its hips it stands on its forelegs, and on its hind legs.
    private let fore: Float, hind: Float

    init?(_ figure: Figure) {
        let ways: [(names: [String], gives: [Float])] = [(["humerus", "radius", "fore", "forepastern", "forehoof"], [0, 1, 0, 0]),
                                                         (["femur", "tibia", "hind", "hindpastern", "hindhoof"], [0, 1, -1, 0])]
        let sides = ["L", "R"]
        legs = ways.flatMap { way in
            sides.compactMap { side -> Leg? in
                let bones = way.names.compactMap { figure.bone($0 + side) }
                guard bones.count == way.names.count, let foot = Figure.feet.filter({ figure.bone($0) != nil }).firstIndex(of: way.names[4] + side) else { return nil }
                return Leg(chain: bones, along: bones.dropFirst().map { figure.bones[$0].offset }, gives: way.gives, foot: foot)
            }
        }
        guard legs.count == 4, let stand = figure.clips["stand"]?.pose(at: 0), stand.ankles.count == 4 else { return nil }
        self.figure = figure
        fore = (stand.ankles[0].z + stand.ankles[1].z) / 2 - stand.hips.z
        hind = (stand.ankles[2].z + stand.ankles[3].z) / 2 - stand.hips.z
    }

    /// - Parameters:
    ///   - low: how much lower than on the flat it was in the last picture, and is in this one. It goes down as soon as a leg needs
    ///     it and comes up slowly: up and down with every step it would hobble.
    ///   - rise: how far above the deer's own feet the ground is, at a spot given in the deer's own space.
    func settle(_ pose: Figure.Pose, low: inout Float, seconds: Double, on rise: (SIMD2<Float>) -> Float) -> Figure.Pose {
        var pose = pose
        let source = figure.joints(of: pose).turns
        // The trunk along the ground, from where its hind legs are to where its forelegs are.
        let middle = pose.hips.z, (front, back) = (rise(SIMD2(0, middle + fore)), rise(SIMD2(0, middle + hind)))
        let slope = (front - back) / (fore - hind)
        pose.hips.y += back - hind * slope
        pose.turns[0] = simd_quatf(angle: -atan(slope), axis: SIMD3(1, 0, 0)) * pose.turns[0]
        var joints = figure.joints(of: pose)
        let goals = legs.map { leg -> SIMD3<Float> in
            let ankle = pose.ankles[leg.foot]
            return SIMD3(ankle.x, rise(SIMD2(ankle.x, ankle.z)) + ankle.y, ankle.z)
        }
        // On a hillside a leg at the end of its step would have to be longer than it is. A deer goes lower there: as low as the leg
        // that carries it needs.
        let drop = zip(legs, goals).map { leg, goal -> Float in
            let top = leg.chain[0], way = goal - joints.places[top], beside = simd_length_squared(SIMD2(way.x, way.z))
            let long = longest(leg, pose, joints.turns[figure.bones[top].parent]), carries = 1 - simd_smoothstep(0.045, 0.10, pose.ankles[leg.foot].y)
            return (-way.y - max(long * long - beside, 0).squareRoot()) * carries
        }.max() ?? 0
        low = min(max(drop, low - Self.up * Float(seconds), 0), Self.lowest)
        pose.hips.y -= low
        for i in joints.places.indices { joints.places[i].y -= low }

        for (leg, goal) in zip(legs, goals) {
            guard let first = leg.chain.first, let hoof = leg.chain.last else { continue }
            let ankle = pose.ankles[leg.foot], at = SIMD2(ankle.x, ankle.z), step: Float = 0.08
            let up = simd_normalize(SIMD3(rise(at - SIMD2(step, 0)) - rise(at + SIMD2(step, 0)), 2 * step, rise(at - SIMD2(0, step)) - rise(at + SIMD2(0, step))))
            let above = joints.turns[figure.bones[first].parent], way = goal - joints.places[first]
            bend(leg, &pose, above, along: way)

            // Its hoof lies along the ground while it is on it.
            let planted = 1 - simd_smoothstep(0.06, 0.2, ankle.y)
            let lie = Figure.between(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(from: SIMD3(0, 1, 0), to: up), planted)
            let last = leg.chain.dropLast().reduce(above) { $0 * pose.turns[$1] }
            pose.turns[hoof] = last.inverse * lie * source[hoof]
        }
        return pose
    }

    /// Metres: no lower than that for any hillside. And how much of it a second it comes up again.
    private static let lowest: Float = 0.14, up: Float = 0.03

    /// From its first joint to its hoof, bent that much more.
    private func span(_ leg: Leg, _ pose: Figure.Pose, _ above: simd_quatf, bent flex: Float) -> SIMD3<Float> {
        var turn = above, at = SIMD3<Float>.zero
        for i in leg.along.indices {
            turn = turn * pose.turns[leg.chain[i]]
            if leg.gives[i] != 0 { turn = turn * simd_quatf(angle: leg.gives[i] * flex, axis: SIMD3(1, 0, 0)) }
            at += turn.act(leg.along[i])
        }
        return at
    }

    /// How long it is once it is as good as straight.
    private func longest(_ leg: Leg, _ pose: Figure.Pose, _ above: simd_quatf) -> Float {
        func long(_ flex: Float) -> Float { simd_length(span(leg, pose, above, bent: flex)) }
        let step: Float = 0.07, way: Float = long(step) > long(-step) ? step : -step
        var last = long(0), most = last
        for n in 1...7 {
            last = long(way * Float(n))
            if last <= most { break }
            most = last
        }
        return most
    }

    /// Holds a leg so that it goes along `way` and ends there. Where that is out of its reach it goes toward it.
    private func bend(_ leg: Leg, _ pose: inout Figure.Pose, _ above: simd_quatf, along way: SIMD3<Float>) {
        func span(_ flex: Float) -> SIMD3<Float> { self.span(leg, pose, above, bent: flex) }
        let far = simd_length(way)
        guard far > 1e-3 else { return }
        // It is off by a few centimetres at the most, and each guess is made from the last two.
        var (one, other) = (Float(0), Float(0.06)), short = simd_length(span(one)) - far
        for _ in 0..<6 where abs(short) > 1e-4 {
            let next = simd_length(span(other)) - far
            guard abs(next - short) > 1e-6 else { break }
            let guess = other - next * (other - one) / (next - short)
            (one, short, other) = (other, next, min(max(guess, other - 0.35), other + 0.35))
        }
        // The better one of the last two.
        let flex = abs(simd_length(span(other)) - far) < abs(short) ? other : one
        if abs(flex) > 1e-5 {
            for i in leg.gives.indices where leg.gives[i] != 0 {
                pose.turns[leg.chain[i]] = pose.turns[leg.chain[i]] * simd_quatf(angle: leg.gives[i] * flex, axis: SIMD3(1, 0, 0))
            }
        }
        let now = span(0), first = leg.chain[0]
        pose.turns[first] = above.inverse * simd_quatf(from: simd_normalize(now), to: way / far) * above * pose.turns[first]
    }
}
