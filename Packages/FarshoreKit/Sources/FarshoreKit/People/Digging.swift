import Foundation
import simd

/// How somebody digs.
///
/// **The body is a recording, and the spade is not**, as it is with an axe: see `Chopping`. Whoever was recorded shovelled with nothing in their
/// hands. So the spade goes a way of its own, worked out here: down into the ground, the last bit of it pushed in, out of there and up with what is
/// on it, and at the top of that it throws it. Their hands hold on to it: see `Hands`.
struct Digging {
    /// They begin with the spade up in front of them. Asked to stop they first throw what they have on it.
    static let times = Strokes.Times(start: 0.66, committed: 0.74, late: 0.95, out: 0.60, onward: (0.58, 0.82), draw: 0.90)
    /// When in a stroke what they have on it leaves it.
    static let toss = 0.54

    /// In which pictures of the recording the spade was in the ground. It is two strokes, and goes round.
    private static let hits = [0.0, 71, 141]
    /// They were not up again equally soon in both of them. So much of a stroke the first one runs ahead of itself half way, and the second behind.
    private static let bend = [0.045, -0.045]
    /// It takes them that much longer than whoever was recorded: earth weighs something.
    private static let heavy = 1.18

    /// Where the spade is now and then in a stroke for as long as it is in the air: where the right hand has it, which way it goes from there, and
    /// how far up it the right and the left hand are. In their own space, for hips that are where they were as that was recorded.
    ///
    /// As with an axe, these and `elbows` were looked for: a way on which the blade goes where it should, and no arm of either of them has to do what
    /// it cannot.
    private static let ways = Course(isRound: false, [
        (0.14, [[-0.323, 0.723, 0.114], [0.671, -0.409, 0.619], [0.200, 0.598, 0]]),
        (0.24, [[-0.328, 0.710, 0.092], [0.649, -0.374, 0.663], [0.152, 0.556, 0]]),
        (0.34, [[-0.349, 0.704, 0.076], [0.654, -0.197, 0.730], [0.140, 0.592, 0]]),
        (0.44, [[-0.347, 0.766, 0.088], [0.653, 0.034, 0.757], [0.138, 0.625, 0]]),
        (0.52, [[-0.356, 0.828, 0.143], [0.651, 0.280, 0.705], [0.129, 0.619, 0]]),
        (0.62, [[-0.329, 0.855, 0.200], [0.631, 0.380, 0.676], [0.200, 0.658, 0]]),
        (0.76, [[-0.281, 0.882, 0.252], [0.662, 0.083, 0.745], [0.200, 0.521, 0]])])
    /// Which way their elbows point, now and then in a stroke, as their chest has it.
    private static let elbows = Course(isRound: true, [
        (0.00, [[-0.99, -0.04, -0.11], [0.07, -1.00, 0.05]]),
        (0.14, [[-0.99, -0.10, 0.04], [0.10, -0.99, 0.08]]),
        (0.28, [[-0.98, -0.15, -0.16], [0.18, -0.98, -0.12]]),
        (0.42, [[-0.86, -0.26, -0.43], [-0.01, -0.95, -0.33]]),
        (0.56, [[-0.82, -0.27, -0.50], [-0.12, -0.95, -0.28]]),
        (0.70, [[-0.92, -0.22, -0.32], [-0.15, -0.96, -0.24]]),
        (0.86, [[-0.94, 0.33, 0.08], [0.04, -1.00, 0.05]])])

    /// How they have it with the blade in the ground: where the right hand is, how far it is from there to the left one, and where the stick meets
    /// the ground, seen from above.
    private struct Grip {
        var hand: SIMD3<Float>, apart: Float, meets: SIMD2<Float>
        /// From this one to that one, and on from there.
        func toward(_ other: Grip, _ t: Float) -> Grip {
            Grip(hand: hand + (other.hand - hand) * t, apart: apart + (other.apart - apart) * t, meets: meets + (other.meets - meets) * t)
        }
    }
    /// On ground that is as high as their feet, and in a hole that is so deep.
    private static let flat = Grip(hand: [-0.266, 0.889, 0.240], apart: 0.42, meets: [0.377, 0.773]), low = Grip(hand: [-0.209, 0.685, 0.286], apart: 0.31, meets: [0.305, 0.718]), deep: Float = 0.37
    /// What they dig at was there then, seen from above.
    private static let aside = Float(DiggingRules.aside), middle = SIMD2(sin(aside), cos(aside)) * Float(DiggingRules.ahead)
    /// How far the stick goes on from there to the edge of the stone, and from how far back they push it in.
    private static let bite: Float = 0.20, off: Float = 0.24

    /// The recording, with both feet where they stay.
    private let clip: Figure.Clip
    /// Every joint of their arms.
    private let arms: [Int]

    init?(_ figure: Figure) {
        guard let idle = figure.clips["idle"], var clip = figure.clips["dig"], clip.frames == Int(Self.hits[2]) else { return nil }
        // Whatever hangs from a joint comes after it.
        var arms = Set(["R UpperArm", "L UpperArm"].compactMap(figure.bone))
        for (i, bone) in figure.bones.enumerated() where arms.contains(bone.parent) { arms.insert(i) }
        self.arms = arms.sorted()
        // The left foot stays where it is when they stand at ease, and all the rest of them goes along with it. The right one is as far from
        // there as it was on the whole, and both of them stay down: in the studio they stepped from the one to the other.
        let toes = ["L Toe0", "R Toe0"].compactMap(figure.bone), count = clip.frames, stand = figure.joints(of: idle.frame(0)).places
        guard toes.count == 2 else { return nil }
        let were = (0..<count).map { n -> [SIMD3<Float>] in
            let places = figure.joints(of: clip.frame(n)).places
            return toes.map { places[$0] }
        }
        let apart = were.map { $0[1] - $0[0] }.reduce(SIMD3<Float>.zero, +), wide = apart / Float(count), left = stand[toes[0]]
        let goals = [left, SIMD3(left.x + wide.x, stand[toes[1]].y, left.z + wide.z)]
        let along = (0..<count).map { n -> SIMD3<Float> in
            let near = (-4...4).map { left - were[(n + $0 + count) % count][0] }
            return near.reduce(.zero, +) / Float(near.count) * SIMD3(1, 0, 1)
        }
        for n in 0..<count { clip.hips[n] += along[n] }
        clip.shifts = (0..<count).map { n in zip(goals, were[n]).map { $0 - $1 - along[n] } }
        self.clip = clip
    }

    /// What they dig at, with how high the ground is where the blade goes into it, and where they throw what comes out of there.
    typealias Goal = (at: SIMD3<Float>, onto: SIMD3<Float>)

    // MARK: - After so many strokes

    /// How many of them go by in a second. With a whole one the blade is in the ground.
    func rate(at beat: Double) -> Double {
        let i = Int(beat) % 2
        return clip.fps / (Self.hits[i + 1] - Self.hits[i]) / Self.heavy
    }

    /// Which moment of the recording that is.
    private func time(_ beat: Double) -> Double {
        let i = Int(beat) % 2, u = beat - beat.rounded(.down), up = sin(.pi * u)
        return (Self.hits[i] + (u + Self.bend[i] * up * up) * (Self.hits[i + 1] - Self.hits[i])) / clip.fps
    }

    /// How they are held then, if so much of them is in it. Their arms stay as they are: a hand comes along once it is on the stick.
    func body(at beat: Double, over pose: Figure.Pose, _ part: Float) -> Figure.Pose {
        var body = clip.pose(at: time(beat))
        for bone in arms { body.turns[bone] = pose.turns[bone] }
        var now = pose.toward(body, part)
        // Until they stand like that it is a step to the side, and one back when they are done.
        now.ankles[1].y += 0.08 * sin(.pi * part)
        return now
    }

    /// How far down they are for it then, 0 to 1: they straighten up with it, and bend again for the next one.
    private static func down(_ u: Float) -> Float { 1 - simd_smoothstep(0.30, 0.50, u) + simd_smoothstep(0.74, 0.95, u) }
    private static func part(_ beat: Double) -> Float { Float(beat - beat.rounded(.down)) }

    /// How far to the left of how it was recorded they are turned: to what they dig at, and with what they have on it to where that goes. Their feet
    /// stay where they are, so there is an end to that.
    private func turned(at beat: Double, _ goal: Goal) -> Float {
        func off(_ spot: SIMD3<Float>) -> Float { remainder(atan2(spot.x, spot.z) - Self.aside, 2 * .pi) }
        let u = Self.part(beat), over = beat < 1 ? 0 : simd_smoothstep(0.12, 0.42, u) * (1 - simd_smoothstep(0.60, 0.85, u))
        return simd_mix(min(max(off(goal.at), -0.5), 0.5), min(max(off(goal.onto) * 0.6, -0.5), 0.5), over)
    }

    /// How far they lean over more than it was recorded, about which axis, as long as the angle, and how much lower their hips are. That was
    /// recorded on a floor, and a hole gets deeper.
    func lean(at beat: Double, _ goal: Goal) -> (turn: SIMD3<Float>, low: Float) {
        let low = min(max(-goal.at.y / Self.deep, 0), 1.3) * Self.down(Self.part(beat))
        return (SIMD3(0.944, 0, -0.330) * (0.26 * low) + SIMD3(0, turned(at: beat, goal), 0), 0.10 * low)
    }

    /// Where the stick meets the ground, seen from above, if that is so high there.
    private static func meets(_ goal: SIMD3<Float>) -> SIMD2<Float> {
        let grip = flat.toward(low, min(max(-goal.y / deep, -1.2), 1.3)), way = min(max(atan2(goal.x, goal.z) - aside, -0.5), 0.5), off = grip.meets - middle
        return SIMD2(goal.x + off.x * cos(way) + off.y * sin(way), goal.z - off.x * sin(way) + off.y * cos(way))
    }
    /// How high the ground is where the blade goes into it, for whoever digs at that spot. That is a little nearer to them than the middle, and the
    /// deeper the hole is the nearer.
    static func height(at spot: SIMD2<Float>, on ground: (SIMD2<Float>) -> Float) -> Float {
        var high = ground(spot)
        for _ in 0..<2 { high = ground(meets(SIMD3(spot.x, high, spot.y))) }
        return high
    }

    /// Where the spade is then.
    /// - Parameter hips: where theirs are. On a slope that is not where they were as it was recorded, and all of it goes along with them.
    func held(at beat: Double, from hips: SIMD3<Float>, to goal: Goal) -> Chopping.Held {
        let u = Self.part(beat), turn = simd_quatf(angle: turned(at: beat, goal), axis: SIMD3(0, 1, 0)), meets = Self.meets(goal.at)
        let stood = clip.pose(at: time(beat)).hips - SIMD3(0, lean(at: beat, goal).low, 0), there = stood + turn.inverse.act(SIMD3(meets.x, goal.at.y, meets.y) - hips)
        // Into the ground: from where they have it then straight to there, and the last bit along itself.
        let grip = Self.flat.toward(Self.low, min(max(-there.y / Self.deep, -1.2), 1.3)), way = there - grip.hand, into = simd_normalize(way)
        let own = Spade.long - simd_length(way) - Self.bite, short = max(0.05 - own, 0), push = min(max((u - 0.86) / 0.14, 0), 1)
        let back = u < 0.5 ? 0 : Self.off * (1 - pow(push, 1.7)), near = u < 0.5 ? 1 - simd_smoothstep(0.05, 0.20, u) : simd_smoothstep(0.78, 0.90, u)
        // And as it is in the air.
        let air = Self.ways.at(u), hand = simd_mix(air[0], grip.hand + into * (short - back), SIMD3(repeating: near)), along = Chopping.arc(simd_normalize(air[1]), into, near)
        let right = simd_mix(air[2].x, own + short, near), apart = simd_mix(air[2].y - air[2].x, grip.apart, near)
        return Chopping.Held(grip: hips + turn.act(hand - stood), turn: turn * Chopping.turned(along, SIMD3(0, 1, 0)), right: right, left: right + apart)
    }

    /// Which way their elbows point then, the right one first, as their chest has it.
    func elbows(at beat: Double) -> [SIMD3<Float>] { Self.elbows.at(Self.part(beat)) }

    /// What they look at: where the blade goes in, and then where they throw it.
    func look(at beat: Double, _ goal: Goal) -> SIMD3<Float> {
        let u = Self.part(beat)
        return simd_mix(goal.at, goal.onto, SIMD3(repeating: beat < 1 ? 0 : simd_smoothstep(0.35, 0.52, u) * (1 - simd_smoothstep(0.66, 0.84, u))))
    }
}
