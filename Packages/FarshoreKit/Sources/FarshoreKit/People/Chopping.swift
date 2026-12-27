import Foundation
import simd

/// How somebody fells a tree.
///
/// **The body is a recording, and the axe is not.** Whoever was recorded had nothing in their hands
/// and no tree in front of them. So the axe goes a way of its own, worked out here: up over the right
/// shoulder, and down from there into the wood, faster and faster. Their hands hold on to it: see
/// `Hands`.
struct Chopping {
    /// An axe in somebody's hands, in their own space.
    struct Held {
        /// The middle of the right palm.
        var grip: SIMD3<Float>
        /// Its x is where the edge looks, and its y goes up the handle to the stone: see `Axe`.
        var turn: simd_quatf
        /// How far up the handle each hand has it.
        var right: Float, left: Float

        var along: SIMD3<Float> { turn.act(SIMD3(0, 1, 0)) }
        /// What is that far up the handle.
        func at(_ up: Float) -> SIMD3<Float> { grip + along * (up - right) }
        var lie: simd_float4x4 { simd_float4x4(translation: at(0)) * simd_float4x4(turn) }

        func toward(_ other: Held, _ t: Float) -> Held {
            Held(grip: simd_mix(grip, other.grip, SIMD3(repeating: t)), turn: Figure.between(turn, other.turn, t), right: simd_mix(right, other.right, t), left: simd_mix(left, other.left, t))
        }
    }

    /// How high up a tree they strike it, from their feet, and how deep the edge is in the wood then.
    static let high: Float = 0.84, deep: Float = 0.03
    /// Where in a stroke they begin: with the axe up in front of them.
    static let start = 0.42

    /// In which pictures of the recording something was hit. It is two strokes, and goes round.
    private static let hits = [0.0, 53, 108]
    /// The body is so many pictures further than the axe: it has gone over by the time that it hits.
    private static let ahead = 2.0
    /// When in a stroke the axe comes out of the wood, when it is out of it, and when it comes down.
    /// From then on it is not where `ways` has it at once: it runs out, in so much of a stroke.
    private static let stuck: Float = 0.07, free: Float = 0.30, top: Float = 0.72, slack: Float = 0.05
    /// Where on the handle the way of it is counted from: between the hands.
    private static let middle: Float = 0.22
    /// Where the lower hand is. The upper one goes up from there and comes down again.
    static let lower: Float = 0.13

    /// How it hits: which way the handle goes and where the edge looks, in their own space.
    private static let hit = turned([-0.68, -0.14, 0.70], [0.56, -0.72, 0.40])
    /// How steeply the edge goes down into the wood: so much for every metre that it goes in. A notch has
    /// a roof that is as steep.
    static let steep: Float = {
        let way = hit.act(SIMD3(1, 0, 0))
        return -way.y / simd_length(SIMD2(way.x, way.z))
    }()

    private struct Way {
        let at: Float, middle: SIMD3<Float>, along: SIMD3<Float>, edge: SIMD3<Float>
        init(_ at: Float, _ middle: SIMD3<Float>, _ along: SIMD3<Float>, _ edge: SIMD3<Float>) { (self.at, self.middle, self.along, self.edge) = (at, middle, along, edge) }
    }
    private struct Elbows {
        let at: Float, right: SIMD3<Float>, left: SIMD3<Float>
        init(_ at: Float, _ right: SIMD3<Float>, _ left: SIMD3<Float>) { (self.at, self.right, self.left) = (at, right, left) }
    }
    /// Where the axe is now and then in a stroke for as long as it is in the air, out of the wood and up
    /// over the right shoulder: how far the middle of it is from the middle between their shoulders,
    /// which way the handle goes, and where the edge looks. All of it as their chest has it, for arms
    /// as long as `usualArm`.
    ///
    /// **Whoever was recorded had nothing in their hands**, and at the top of it held them as nobody can
    /// who has an axe in them. So these, and `elbows`, were looked for: a way that is smooth, that goes
    /// past the head and the body, and on which no wrist, elbow or forearm of either of them has to do
    /// what it cannot.
    private static let ways: [Way] = [
        Way(0.10, [0.093, -0.339, 0.558], [0.80, 0.16, -0.58], [0.57, -0.26, 0.78]),
        Way(0.22, [-0.104, -0.206, 0.369], [-0.17, 0.97, -0.18], [0.27, 0.15, 0.95]),
        Way(0.34, [-0.133, -0.137, 0.358], [-0.17, 0.93, -0.33], [0.02, 0.26, 0.97]),
        Way(0.46, [-0.163, -0.036, 0.352], [-0.10, 0.79, -0.61], [-0.38, 0.53, 0.76]),
        Way(0.60, [-0.193, 0.090, 0.308], [-0.08, 0.56, -0.82], [-0.61, 0.63, 0.48]),
        Way(0.78, [-0.200, 0.198, 0.252], [-0.22, 0.58, -0.79], [-0.85, 0.28, 0.45])]
    /// Which way their elbows point, now and then in a stroke, as their chest has it.
    private static let elbows: [Elbows] = [
        Elbows(0.00, [0.02, -0.95, 0.32], [0.84, 0.16, -0.51]),
        Elbows(0.14, [-0.09, -0.97, 0.24], [0.75, -0.66, 0.03]),
        Elbows(0.28, [-0.24, -0.94, -0.24], [0.57, -0.79, -0.23]),
        Elbows(0.42, [-0.26, -0.95, 0.18], [0.41, -0.91, -0.07]),
        Elbows(0.56, [-0.26, -0.80, 0.54], [0.24, -0.91, 0.34]),
        Elbows(0.70, [-0.05, -0.91, 0.40], [-0.07, -0.76, 0.65]),
        Elbows(0.86, [-0.18, -0.57, 0.80], [0.01, -0.70, 0.71])]
    private static let usualArm: Float = 0.4928

    /// The recording, with both feet where they are when somebody stands at ease.
    private let clip: Figure.Clip
    /// Where the middle of a tree is that is as thick as `usual`.
    private let place: SIMD2<Float>
    private static let usual: Float = 0.145
    /// How long their arms are, of what is usual, and every joint of them.
    private let size: Float, arms: [Int]

    init?(_ figure: Figure) {
        guard let idle = figure.clips["idle"], var clip = figure.clips["chop"], clip.frames == Int(Self.hits[2]), let fore = figure.bone("R Forearm"), let hand = figure.bone("R Hand") else { return nil }
        size = (simd_length(figure.bones[fore].offset) + simd_length(figure.bones[hand].offset)) / Self.usualArm
        // Whatever hangs from a joint comes after it.
        var arms = Set(["R UpperArm", "L UpperArm"].compactMap(figure.bone))
        for (i, bone) in figure.bones.enumerated() where arms.contains(bone.parent) { arms.insert(i) }
        self.arms = arms.sorted()
        // In the studio they stood somewhere else, and rocked back and forth. Here it is the toes that
        // stay, and the rest of them goes along with what both feet did.
        let stand = figure.toes(of: idle.frame(0)), count = clip.frames
        let off = (0..<count).map { n in zip(stand, figure.toes(of: clip.frame(n))).map { $0 - $1 } }
        let along = (0..<count).map { n -> SIMD3<Float> in
            let near = (-4...4).map { off[(n + $0 + count) % count] }
            return near.reduce(SIMD3<Float>.zero) { $0 + $1[0] + $1[1] } / Float(2 * near.count)
        }
        for n in 0..<count { clip.hips[n] += along[n] }
        clip.shifts = (0..<count).map { n in off[n].map { $0 - along[n] } }
        self.clip = clip
        let hits = Self.hits.dropLast().map { along[Int($0 + Self.ahead)] }, at = hits.reduce(SIMD3<Float>.zero, +) / Float(hits.count)
        place = SIMD2(-0.16 + at.x, 0.80 + at.z)
    }

    /// Where the middle of a tree so thick is best, from where they stand. A little to the right of
    /// them: they strike it from there.
    func stand(by thick: Float) -> SIMD2<Float> {
        let flat = Self.flat
        return place + SIMD2(flat.x, flat.z) * (thick - Self.usual)
    }

    /// Which way the edge goes into the wood, seen from above.
    private static let flat: SIMD3<Float> = {
        let way = hit.act(SIMD3(1, 0, 0))
        return simd_normalize(SIMD3(way.x, 0, way.z))
    }()

    /// The same as an angle from where they look, as headings go.
    static let strike = Double(atan2(flat.x, flat.z))

    /// What they have to strike at for the edge to go in there.
    func aim(for edge: SIMD3<Float>, _ thick: Float) -> Hands.Aim { Hands.Aim(at: edge + Self.flat * (thick - Self.deep), wide: thick) }

    // MARK: - After so many strokes

    /// How many of them go by in a second. With a whole one the edge is in the wood.
    func rate(at beat: Double) -> Double {
        let i = Int(beat) % 2
        return clip.fps / (Self.hits[i + 1] - Self.hits[i])
    }

    /// Which picture of the recording that is.
    private func frame(_ beat: Double) -> Double {
        let i = Int(beat) % 2
        return Self.hits[i] + (beat - beat.rounded(.down)) * (Self.hits[i + 1] - Self.hits[i]) + Self.ahead
    }

    /// How they are held then. Their arms stay as they are: whoever was recorded had both of them up, and
    /// here a hand comes along once it is on the handle.
    func body(at beat: Double, over pose: Figure.Pose) -> Figure.Pose {
        var body = clip.pose(at: frame(beat) / clip.fps)
        for bone in arms { body.turns[bone] = pose.turns[bone] }
        return body
    }

    /// How far their back is turned more than it was recorded: away from the tree, and with the axe
    /// back to it.
    func twist(at beat: Double) -> Float {
        let u = Float(beat - beat.rounded(.down))
        let back = simd_smoothstep(0.12, 0.6, u) * (1 - simd_smoothstep(0.78, 1, u)), on = 1 - simd_smoothstep(0.1, 0.4, u) + simd_smoothstep(0.8, 1, u)
        return (8 * on - 22 * back) * .pi / 180
    }

    /// Where the axe is then.
    ///
    /// - Parameters:
    ///   - shoulders: the middle between them.
    ///   - chest: how it is turned from how it is when they stand at ease.
    ///   - trunk: the middle of it, as high as the notch, and how thick it is.
    func held(at beat: Double, from shoulders: SIMD3<Float>, chest: simd_quatf, to trunk: (at: SIMD3<Float>, thick: Float)) -> Held {
        let u = Float(beat - beat.rounded(.down)), isComing = u > Self.top
        // From the shoulder it comes down into the wood: the body first, then the hands, and the stone
        // last of all and fastest. Out of the wood it comes with them.
        let come = max(u - Self.top, 0) / (1 - Self.top), go = beat >= 1 ? 1 - simd_smoothstep(Self.stuck, Self.free, u) : 0
        let near = isComing ? come * come : go, late = isComing ? pow(come, 3.8) : go
        let air = way(isComing ? Self.top + Self.slack * (1 - exp((Self.top - u) / Self.slack)) : u)
        let off = chest.act(air.middle) * size, turn = chest * air.turn, along = Self.hit.act(SIMD3(0, 1, 0)), out = Self.hit.act(SIMD3(1, 0, 0))
        // Back the way that it came, and only then up.
        let pulled = isComing ? 0 : 0.12 * simd_smoothstep(0.05, 0.16, u)
        let edge = trunk.at - Self.flat * (trunk.thick - Self.deep) - out * pulled, there = edge - out * Axe.edge - along * (Axe.head - Self.middle) - shoulders
        let from = Self.arc(simd_normalize(off), simd_normalize(there), near) * simd_mix(simd_length(off), simd_length(there), near)
        let turned = Self.turned(Self.arc(turn.act(SIMD3(0, 1, 0)), along, late), simd_mix(turn.act(SIMD3(1, 0, 0)), out, SIMD3(repeating: late)))
        let right = 0.30 + 0.13 * simd_smoothstep(0.12, 0.45, u) * (1 - simd_smoothstep(0.80, 1, u))
        return Held(grip: shoulders + from + turned.act(SIMD3(0, right - Self.middle, 0)), turn: turned, right: right, left: Self.lower)
    }

    /// Which way their elbows point then, the right one first, as their chest has it.
    func elbows(at beat: Double) -> [SIMD3<Float>] {
        let u = Float(beat - beat.rounded(.down)), all = Self.elbows, i = all.lastIndex { $0.at <= u } ?? 0
        // Round and round.
        let near = (-1...2).map { all[(i + $0 + all.count) % all.count] }, long = (near[2].at > near[1].at ? near[2].at : 1) - near[1].at, t = (u - near[1].at) / long
        return [Self.through(near.map(\.right), t), Self.through(near.map(\.left), t)]
    }

    /// Where `ways` has it.
    private func way(_ u: Float) -> (middle: SIMD3<Float>, turn: simd_quatf) {
        let all = Self.ways, i = min(all.lastIndex { $0.at <= u } ?? 0, all.count - 2)
        let near = (-1...2).map { all[min(max(i + $0, 0), all.count - 1)] }, t = min(max((u - near[1].at) / (near[2].at - near[1].at), 0), 1)
        return (Self.through(near.map(\.middle), t), Self.turned(Self.through(near.map(\.along), t), Self.through(near.map(\.edge), t)))
    }

    /// Smoothly from the second one to the third one.
    private static func through(_ all: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
        let (a, b, c, d) = (all[0], all[1], all[2], all[3])
        let once: SIMD3<Float> = c - a, early: SIMD3<Float> = a * 2 - b * 5, late: SIMD3<Float> = c * 4 - d
        let twice: SIMD3<Float> = early + late, across: SIMD3<Float> = (b - c) * 3, ends: SIMD3<Float> = d - a
        let thrice: SIMD3<Float> = across + ends
        let steep: SIMD3<Float> = thrice * t + twice
        let bent: SIMD3<Float> = steep * t + once
        return b + bent * (t / 2)
    }

    /// The handle this way, and the edge that way as nearly as it can.
    static func turned(_ along: SIMD3<Float>, _ edge: SIMD3<Float>) -> simd_quatf {
        let y = simd_normalize(along), x = simd_normalize(edge - y * simd_dot(edge, y))
        return simd_quatf(simd_float3x3(x, y, simd_cross(x, y)))
    }

    /// From one way to another, round the shortest way.
    private static func arc(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        let angle = acos(min(max(simd_dot(a, b), -1), 1))
        return angle < 1e-4 ? a : (a * sin((1 - t) * angle) + b * sin(t * angle)) / sin(angle)
    }
}

/// On its way from one end of something to the other. It sets off, stops and turns round like something
/// that weighs something: never at once.
struct Slide {
    private(set) var at: Float
    private var speed: Float = 0

    init(at: Float = 0) { self.at = at }

    /// - Parameter long: how many seconds all of the way takes.
    mutating func go(to end: Float, in long: Double, on seconds: Double) {
        let push = 4 / Float(long * long), t = Float(seconds), left = end - at
        // No faster than it can still stop from.
        let fit = push * ((t * t + 2 * abs(left) / push).squareRoot() - t)
        speed += min(max((left < 0 ? -fit : fit) - speed, -push * t), push * t)
        at += speed * t
        if abs(end - at) < 1e-4, abs(speed) <= push * t { (at, speed) = (end, 0) }
    }
}

/// How far somebody has got with felling a tree: the axe off their back, so many strokes, and back
/// where it was.
///
/// All of it goes from 0 to 1 and back in its own time, so that whatever they are asked for, and
/// whenever, they go on from where they are.
struct Strokes {
    private var ways = (right: Slide(), left: Slide(), drawn: Slide(), body: Slide(), swing: Slide())
    /// How far each hand is on its way to the handle, how far the axe is on its way from their back to
    /// where they strike from, and how much of the body is in it.
    var right: Float { ways.right.at }
    var left: Float { ways.left.at }
    var drawn: Float { ways.drawn.at }
    var body: Float { ways.body.at }
    /// How many strokes it has been. With a whole one the edge is in the wood.
    private(set) var beat = Chopping.start
    /// Whether it is on their back, or will be there next.
    private(set) var isLeaving = false
    private var isAskedAgain = false
    /// After which stroke they are done, and how long they have it in their hands then.
    private var last: Int?, pause = 0.0

    /// Seconds until a hand is on the handle, and beside them again, until the axe is in front of them or
    /// on their back again, and until the body is in it.
    static let reach = 0.52, back = 0.58, draw = 0.70, lean = 0.60
    /// How far through a stroke they finish it if they are asked to stop, how far through one it is as
    /// good as there and nobody holds it back any more, and how far after one it is out of the wood.
    private static let committed = 0.55, late = 0.92, out = 0.20
    /// Whether they are off as soon as the one that is as good as there has hit.
    private var isOff = false

    /// How far they have gone on from where the last stroke went in to where the next one will. Not
    /// before the axe is out of the wood, and it is settled by the time that it comes down.
    var onward: Float { beat < 1 ? 1 : simd_smoothstep(0.30, 0.72, Float(beat - beat.rounded(.down))) }

    /// Whether the axe is anywhere but on their back.
    var isAtWork: Bool { !isLeaving || drawn > 0 || isAskedAgain }
    var isOver: Bool { !isAtWork && max(right, left, body) == 0 }

    /// They have it in front of them already, and it goes over their shoulder.
    static var away: Strokes {
        var strokes = Strokes()
        (strokes.ways.right, strokes.ways.drawn, strokes.isLeaving) = (Slide(at: 1), Slide(at: 1), true)
        return strokes
    }

    /// That was the last one. A stroke that is on its way they finish.
    /// - Parameter seconds: how long they stay like that. What they are told last counts.
    mutating func finish(after seconds: Double) {
        if last != nil { pause = seconds }
        guard !isLeaving, last == nil else { return }
        let whole = Int(beat), isOnItsWay = ways.swing.at > 0 && beat - Double(whole) > Self.committed
        if whole == 0, !isOnItsWay { return leave() }
        (last, pause) = (isOnItsWay ? whole + 1 : whole, seconds)
    }

    /// Back where it was, from wherever it is. Only what is as good as in the wood gets there.
    mutating func leave() {
        isAskedAgain = false
        if ways.swing.at > 0.5, beat - beat.rounded(.down) > Self.late { isOff = true } else { isLeaving = true }
    }

    /// It has to be on their back before they can take it from there.
    mutating func again() {
        if isLeaving { isAskedAgain = true } else { (last, isOff) = (nil, false) }
    }

    /// - Returns: whether they have just got hold of it, and whether it has just hit.
    mutating func go(on seconds: Double, rate: Double) -> (isThere: Bool, hasStruck: Bool) {
        if isLeaving, isAskedAgain, drawn == 0 {
            let was = ways
            self = Strokes()
            ways = was
        }
        let hadIt = right == 1, whole = Int(beat), isDone = last.map { beat >= Double($0) + Self.out } ?? false
        let letsGo = isLeaving && drawn == 0
        ways.right.go(to: letsGo ? 0 : 1, in: letsGo ? Self.back : Self.reach, on: seconds)
        if hadIt { ways.drawn.go(to: isLeaving ? 0 : 1, in: Self.draw, on: seconds) }
        ways.left.go(to: !isLeaving && drawn > 0.25 ? 1 : 0, in: Self.reach, on: seconds)
        // They stand up straight for as long as it is on their back. Bent over backwards, they had the
        // stone in it.
        ways.body.go(to: !isLeaving && drawn > 0.1 ? 1 : 0, in: Self.lean, on: seconds)
        ways.swing.go(to: !isLeaving && !isDone && drawn > 0.55 ? 1 : 0, in: isLeaving ? 0.2 : 0.3, on: seconds)
        beat += seconds * rate * Double(ways.swing.at)
        if isDone, ways.swing.at == 0, !isLeaving {
            pause -= seconds
            if pause <= 0 { leave() }
        }
        let isThere = !hadIt && right == 1 && !isLeaving, hasStruck = Int(beat) > whole && !isLeaving
        if isOff, hasStruck { (isLeaving, isOff) = (true, false) }
        return (isThere, hasStruck)
    }
}
