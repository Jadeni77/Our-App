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
    /// When in a stroke what they have on it leaves it. From then on the spade is held back harder than earth falls.
    static let toss = 0.50

    /// In which pictures of the recording the spade was in the ground. It is two strokes, and goes round.
    private static let hits = [0.0, 71, 141]
    /// They were not up again equally soon in both of them. So much of a stroke the first one runs ahead of itself half way, and the second behind.
    private static let bend = [0.045, -0.045]
    /// So many seconds a stroke takes them. Whoever was recorded was quicker: earth weighs something.
    private static let long = 1.55
    /// How much longer than on the whole it takes them there. They prise it loose quickly, get up slowly with it, throw it, and bend down slowly
    /// for the next one.
    private static func slow(_ u: Double) -> Double {
        func near(_ at: Double, _ wide: Double) -> Double {
            let off = remainder(u - at, 1) / wide
            return exp(-off * off)
        }
        return 0.90 - 0.11 * near(0.15, 0.09) + 0.47 * near(0.38, 0.09) - 0.08 * near(0.52, 0.06) + 0.12 * near(0.78, 0.09) + 0.32 * near(0.94, 0.08)
    }

    /// Where the spade is now and then in a stroke for as long as it is in the air: where the right hand has it, which way it goes from there, and
    /// how far up it the right and the left hand are. In their own space, for hips that are where they were as that was recorded.
    ///
    /// As with an axe, these and `elbows` were looked for: a way on which the blade goes where it should, and no arm of either of them has to do what
    /// it cannot.
    private static let ways = Course(isRound: false, [
        (0.14, [[-0.333, 0.749, 0.105], [0.661, -0.462, 0.591], [0.200, 0.597, 0]]),
        (0.24, [[-0.338, 0.743, 0.086], [0.627, -0.446, 0.639], [0.136, 0.540, 0]]),
        (0.34, [[-0.360, 0.732, 0.076], [0.654, -0.257, 0.711], [0.121, 0.565, 0]]),
        (0.44, [[-0.322, 0.780, 0.141], [0.659, -0.033, 0.751], [0.160, 0.629, 0]]),
        (0.51, [[-0.290, 0.832, 0.250], [0.652, 0.172, 0.738], [0.084, 0.526, 0]]),
        (0.57, [[-0.264, 0.906, 0.327], [0.644, 0.235, 0.728], [0.070, 0.451, 0]]),
        (0.65, [[-0.258, 1.006, 0.350], [0.655, 0.295, 0.695], [0.200, 0.470, 0]])])
    /// Which way their elbows point, now and then in a stroke, as their chest has it.
    private static let elbows = Course(isRound: true, [
        (0.00, [[-0.98, -0.10, -0.17], [0.08, -1.00, 0.06]]),
        (0.14, [[-0.99, -0.12, 0.06], [0.11, -0.99, 0.06]]),
        (0.28, [[-0.99, -0.13, -0.10], [0.16, -0.99, -0.01]]),
        (0.42, [[-0.88, -0.25, -0.41], [-0.03, -0.96, -0.27]]),
        (0.56, [[-0.81, -0.29, -0.51], [-0.12, -0.97, -0.21]]),
        (0.70, [[-0.99, 0.08, 0.04], [-0.15, -0.97, -0.17]]),
        (0.86, [[-0.98, 0.18, 0.08], [0.02, -1.00, 0.07]])])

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
    private static let flat = Grip(hand: [-0.268, 0.871, 0.232], apart: 0.42, meets: [0.403, 0.827]), low = Grip(hand: [-0.197, 0.674, 0.293], apart: 0.31, meets: [0.307, 0.760]), deep: Float = 0.37
    /// What they dig at was there then, seen from above.
    private static let aside = Float(DiggingRules.aside), middle = SIMD2(sin(aside), cos(aside)) * Float(DiggingRules.ahead)
    /// How far the stick goes on from there to the edge of the stone, and from how far back they push it in.
    private static let bite: Float = 0.20, off: Float = 0.20

    /// The recording, with both feet on the ground.
    private let clip: Figure.Clip
    /// Every joint of their arms.
    private let arms: [Int]

    init?(_ figure: Figure) {
        guard let idle = figure.clips["idle"], var clip = figure.clips["dig"], clip.frames == Int(Self.hits[2]) else { return nil }
        // Whatever hangs from a joint comes after it.
        var arms = Set(["R UpperArm", "L UpperArm"].compactMap(figure.bone))
        for (i, bone) in figure.bones.enumerated() where arms.contains(bone.parent) { arms.insert(i) }
        self.arms = arms.sorted()
        // The left foot stays where it is when they stand at ease, and all the rest of them goes along with it.
        //
        // **With the right one they step up to throw, and back again to dig.** In the studio they bent over with that leg in the air behind
        // them. Nobody does with a spade in the ground, so it is down there. With both feet nailed down they went to and fro like a hinge.
        let toes = ["L Toe0", "R Toe0"].compactMap(figure.bone), count = clip.frames, stand = figure.joints(of: idle.frame(0)).places
        guard toes.count == 2 else { return nil }
        let were = (0..<count).map { n -> [SIMD3<Float>] in
            let places = figure.joints(of: clip.frame(n)).places
            return toes.map { places[$0] }
        }
        let left = stand[toes[0]], beats = (0..<count).map { Self.beat(of: $0) }
        /// How far the right one is from there on the whole in that part of a stroke.
        func apart(_ part: ClosedRange<Float>) -> SIMD3<Float> {
            let all = (0..<count).filter { part.contains(Self.part(beats[$0])) }.map { were[$0][1] - were[$0][0] }
            return all.reduce(.zero, +) / Float(max(all.count, 1)) * SIMD3(0.95, 0, 0.95) + SIMD3(left.x, stand[toes[1]].y, left.z)
        }
        let behind = apart(0.05...0.30), beside = apart(0.60...0.80)
        let steps = beats.map { beat -> SIMD3<Float> in
            let step = Self.stepped(Self.part(beat))
            return simd_mix(behind, beside, SIMD3(repeating: step.far)) + SIMD3(0, 0.06 * step.up, 0)
        }
        let along = (0..<count).map { n -> SIMD3<Float> in
            let near = (-4...4).map { left - were[(n + $0 + count) % count][0] }
            return near.reduce(.zero, +) / Float(near.count) * SIMD3(1, 0, 1)
        }
        for n in 0..<count { clip.hips[n] += along[n] }
        clip.shifts = (0..<count).map { n in zip([left, steps[n]], were[n]).map { $0 - $1 - along[n] } }
        self.clip = Self.onTheirToes(clip, figure, steps) ?? clip
    }

    /// How far they have stepped up with the right foot by then, 0 to 1, and how much of its way up that is in the air: off the ground first and then
    /// over there. It is down behind them again before the blade goes in.
    private static func stepped(_ u: Float) -> (far: Float, up: Float) {
        func arch(_ from: Float, _ to: Float) -> Float { pow(sin(.pi * min(max((u - from) / (to - from), 0), 1)), 2) }
        return (simd_smoothstep(0.41, 0.56, u) * (1 - simd_smoothstep(0.80, 0.94, u)), arch(0.37, 0.60) + arch(0.76, 0.98))
    }

    /// The foot behind them is on its toes, and they are a little lower at the hips: otherwise that leg is too short.
    /// - Parameter toes: where those are, in every picture.
    private static func onTheirToes(_ clip: Figure.Clip, _ figure: Figure, _ toes: [SIMD3<Float>]) -> Figure.Clip? {
        let legs = ["L", "R"].map { side in ["Thigh", "Calf", "Foot", "Toe0"].compactMap { figure.bone("\(side) \($0)") } }, count = clip.frames
        guard legs.allSatisfy({ $0.count == 4 }) else { return nil }
        // Not quite straight.
        let long = legs.map { leg -> Float in (simd_length(figure.bones[leg[1]].offset) + simd_length(figure.bones[leg[2]].offset)) * 0.985 }
        let stands = (0..<count).map { n -> (pose: Figure.Pose, joints: Figure.Joints, after: SIMD3<Float>) in
            let pose = clip.pose(at: Double(n) / clip.fps)
            return (pose, figure.joints(of: pose), after(part(beat(of: n)), aside))
        }
        /// How they turn that foot about its toes for its heel to be so far up.
        func turn(_ n: Int, _ up: Float) -> simd_quatf {
            let places = stands[n].joints.places, back = (places[legs[1][2]] - places[legs[1][3]]) * SIMD3(1, 0, 1)
            return simd_quatf(angle: up, axis: simd_normalize(simd_cross(back, SIMD3(0, 1, 0))))
        }
        /// Where the ankle is then.
        func ankle(_ n: Int, _ up: Float) -> SIMD3<Float> {
            let places = stands[n].joints.places
            return toes[n] + turn(n, up).act(places[legs[1][2]] - places[legs[1][3]])
        }
        /// How much lower the hips have to be for a leg to get there.
        func low(_ n: Int, _ i: Int, _ ankle: SIMD3<Float>) -> Float {
            let way: SIMD3<Float> = ankle - stands[n].joints.places[legs[i][0]] - stands[n].after, flat = simd_length(SIMD2(way.x, way.z))
            return max(-way.y - max(long[i] * long[i] - flat * flat, 0).squareRoot(), 0)
        }
        /// In good time, and not all at once.
        func smooth(_ all: [Float]) -> [Float] {
            var all = (0..<count).map { n in (-5...5).map { all[(n + $0 + count) % count] }.max()! }
            for _ in 0..<8 {
                all = (0..<count).map { n -> Float in
                    let before = all[(n + count - 1) % count], next = all[(n + 1) % count]
                    return all[n] / 2 + (before + next) / 4
                }
            }
            return all
        }
        let front = (0..<count).map { n in low(n, 0, stands[n].pose.ankles[0]) }
        // So low they are at least: their left hand has a long way down to the stick.
        let least: Float = 0.045, tried = (0...14).map { Float($0) * 0.05 }
        let ups = smooth((0..<count).map { n -> Float in
            let enough = max(front[n], least)
            return tried.first { up in low(n, 1, ankle(n, up)) <= enough } ?? tried.last!
        })
        let sunk = smooth((0..<count).map { n in max(front[n], low(n, 1, ankle(n, ups[n])), least) })
        var clip = clip
        for n in 0..<count {
            let turns = stands[n].joints.turns, up = turn(n, ups[n]), foot = up * turns[legs[1][2]], first = n * figure.bones.count
            clip.hips[n].y -= sunk[n]
            clip.shifts[n][1] += ankle(n, ups[n]) - stands[n].pose.ankles[1]
            // Their feet stay where they are.
            for i in 0...1 { clip.shifts[n][i].y += sunk[n] }
            clip.turns[first + legs[1][2]] = turns[legs[1][1]].inverse * foot
            clip.turns[first + legs[1][3]] = foot.inverse * turns[legs[1][3]]
        }
        return clip
    }

    /// What they dig at, with how high the ground is where the blade goes into it, and where they throw what comes out of there.
    typealias Goal = (at: SIMD3<Float>, onto: SIMD3<Float>)

    // MARK: - After so many strokes

    /// How many of them go by in a second. With a whole one the blade is in the ground.
    func rate(at beat: Double) -> Double { 1 / (Self.long * Self.slow(beat - beat.rounded(.down))) }

    /// How many it is by a picture of the recording.
    private static func beat(of frame: Int) -> Double {
        let i = frame < Int(hits[1]) ? 0 : 1, over = (Double(frame) - hits[i]) / (hits[i + 1] - hits[i])
        var u = over
        for _ in 0..<12 { u = over - bend[i] * sin(.pi * u) * sin(.pi * u) }
        return Double(i) + u
    }
    /// And which moment of the recording that is.
    private func time(_ beat: Double) -> Double {
        let i = Int(beat) % 2, u = beat - beat.rounded(.down), up = sin(.pi * u)
        return (Self.hits[i] + (u + Self.bend[i] * up * up) * (Self.hits[i + 1] - Self.hits[i])) / clip.fps
    }

    /// How they stand then.
    func stance(at beat: Double) -> Figure.Pose { clip.pose(at: time(beat)) }

    /// How they are held then, if so much of them is in it. Their arms stay as they are: a hand comes along once it is on the stick.
    func body(at beat: Double, over pose: Figure.Pose, _ part: Float) -> Figure.Pose {
        var body = clip.pose(at: time(beat))
        for bone in arms { body.turns[bone] = pose.turns[bone] }
        var now = pose.toward(body, part)
        // Until they stand like that it is a step to the side, and one back when they are done.
        now.ankles[1].y += 0.10 * sin(.pi * part)
        return now
    }

    /// How far down they are for it then, 0 to 1: they straighten up with it, and bend again for the next one.
    private static func down(_ u: Float) -> Float { 1 - simd_smoothstep(0.30, 0.50, u) + simd_smoothstep(0.64, 0.92, u) }
    /// How far they are into a throw: with a step's worth of all their weight, and back again.
    private static func thrown(_ u: Float) -> Float { simd_smoothstep(0.38, 0.57, u) * (1 - simd_smoothstep(0.60, 0.86, u)) }
    /// How far their hips go along with that, if they throw it that way.
    private static func after(_ u: Float, _ way: Float) -> SIMD3<Float> { SIMD3(sin(way), 0, cos(way)) * (0.10 * thrown(u)) }
    private static func part(_ beat: Double) -> Float { Float(beat - beat.rounded(.down)) }

    /// How far to the left of how it was recorded they are turned: to what they dig at, and with what they have on it to where that goes. Their feet
    /// stay where they are, so there is an end to that.
    private func turned(at beat: Double, _ goal: Goal) -> Float {
        func off(_ spot: SIMD3<Float>) -> Float { remainder(atan2(spot.x, spot.z) - Self.aside, 2 * .pi) }
        let u = Self.part(beat), over = beat < 1 ? 0 : simd_smoothstep(0.12, 0.42, u) * (1 - simd_smoothstep(0.60, 0.85, u))
        return simd_mix(min(max(off(goal.at), -0.5), 0.5), min(max(off(goal.onto) * 0.6, -0.5), 0.5), over)
    }

    /// How far they lean over more than it was recorded, about which axis, as long as the angle, and how far their hips are from where they were.
    /// That was recorded on a floor, and a hole gets deeper. And there was no earth to throw: whoever throws some goes along with it.
    func lean(at beat: Double, _ goal: Goal) -> (turn: SIMD3<Float>, hips: SIMD3<Float>) {
        let u = Self.part(beat), low = min(max(-goal.at.y / Self.deep, 0), 1.3) * Self.down(u), turn = turned(at: beat, goal), way = turn + Self.aside
        let over = SIMD3<Float>(0.944, 0, -0.330) * (0.26 * low), after = SIMD3<Float>(cos(way), 0, -sin(way)) * (0.22 * Self.thrown(u))
        return (over + after + SIMD3(0, turn, 0), Self.after(u, way) - SIMD3(0, 0.10 * low, 0))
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
        let stood = clip.pose(at: time(beat)).hips + turn.inverse.act(lean(at: beat, goal).hips), there = stood + turn.inverse.act(SIMD3(meets.x, goal.at.y, meets.y) - hips)
        // Into the ground: from where they have it then straight to there, and the last bit along itself.
        let grip = Self.flat.toward(Self.low, min(max(-there.y / Self.deep, -1.2), 1.3)), way = there - grip.hand, into = simd_normalize(way)
        let own = Spade.long - simd_length(way) - Self.bite, short = max(0.05 - own, 0), push = min(max((u - 0.90) / 0.10, 0), 1)
        let back = u < 0.5 ? 0 : Self.off * (1 - pow(push, 1.7)), near = u < 0.5 ? 1 - simd_smoothstep(0.05, 0.20, u) : simd_smoothstep(0.62, 0.94, u)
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
