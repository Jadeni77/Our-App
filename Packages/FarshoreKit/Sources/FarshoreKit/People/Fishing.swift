import Foundation
import simd

/// How somebody fishes.
///
/// **They swing the rod out as it was recorded, and the rest is worked out here.** All of them is in that but for their arms: whoever was recorded had nothing
/// in their hands, and held them behind their neck with the thumbs to the front. No rod goes back over a shoulder like that. Here the right hand goes back
/// beside their ear, and out over their shoulder, as people throw one out. Waiting for a fish they stand as anybody does. Nobody in any recording pulls at one.
struct Fishing {
    /// In which pictures of the recording they set off, have the rod behind them, let the float go, and stand as anybody does again.
    static let begins = 14.0, letsGo = 79.0, ends = 200.0
    /// From where on the tip is heard to go through the air. It is as fast as it gets a ninth of a second later, and the float is off right after that.
    static let whips = 70.0
    /// How many of its pictures go by in a second. Their arms stayed up there for a while, and after that they held them over their head for a moment: there
    /// is nothing to do there, and so it goes by more quickly.
    private static let paces: [(at: Double, rate: Double)] = [(14, 52), (30, 60), (56, 58), (66, 62), (86, 62), (96, 84), (130, 130), (176, 120), (200, 70)]
    static func rate(at picture: Double) -> Double {
        guard let next = paces.firstIndex(where: { $0.at > picture }) else { return paces[paces.count - 1].rate }
        guard next > 0 else { return paces[0].rate }
        let (a, b) = (paces[next - 1], paces[next])
        return a.rate + (b.rate - a.rate) * (picture - a.at) / (b.at - a.at)
    }

    /// How the rod is held: where the lower end of it is, from the middle of their hips, and which way it goes from there, in their own space.
    struct Way {
        var end: SIMD3<Float>, along: SIMD3<Float>
        func toward(_ other: Way, _ t: Float) -> Way {
            Way(end: simd_mix(end, other.end, SIMD3(repeating: t)), along: Chopping.arc(simd_normalize(along), simd_normalize(other.along), t))
        }
    }
    /// With nothing in the water. Pulled up out of it. Leaning against a fish, and giving way to it, for one that goes to their left. The end of it is at their right
    /// hip: in front of the middle of them their right arm would have to be straight.
    static let ready = Way(end: [-0.10, 0.07, 0.155], along: [0.05, 0.74, 0.67]), up = Way(end: [-0.10, 0.15, 0.15], along: [0, 0.93, 0.36])
    static func pulled(_ side: Float) -> Way { Way(end: [-0.10, 0.05, 0.165], along: [0.25 * side, 0.90, 0.40]) }
    static func given(_ side: Float) -> Way { Way(end: [-0.08, 0.12, 0.17], along: [0.35 * side, 0.55, 0.80]) }
    /// Where the hook is with a fish on it that is out of the water, from between their feet. Their left hand gets hold of the cord so far over that.
    static let hangs = SIMD3<Float>(-0.02, 0.95, 0.42), held: Float = 0.12
    /// And how they hold the rod then: beside their face, and with the tip right over that.
    static let landing: Way = {
        let end = SIMD3<Float>(-0.26, 0.08, 0.17), off = SIMD2(hangs.x - end.x, hangs.z - end.z) / Rod.long
        return Way(end: end, along: SIMD3(off.x, (1 - simd_length_squared(off)).squareRoot(), off.y))
    }()
    /// With the float out there: the farther it is the lower, or the cord would not be long enough.
    /// - Parameter float: where that is, from the middle of their hips.
    static func waiting(for float: SIMD3<Float>) -> Way {
        let far = simd_length(SIMD2(float.x, float.z)), way = SIMD2(float.x, float.z) / max(far, 1e-3)
        func held(_ rise: Float) -> Way {
            let low = 1 - simd_smoothstep(0.15, 0.75, rise)
            return Way(end: SIMD3(-0.10, 0.05 + 0.07 * low, 0.16), along: SIMD3(way.x * cos(rise), sin(rise), way.y * cos(rise)))
        }
        // From a rock over the water it points down to it.
        var (least, most) = (Float(-0.10), Float(0.75))
        for _ in 0..<12 {
            let middle = (least + most) / 2, way = held(middle)
            if simd_distance(way.end + way.along * Rod.long, float) > Float(AnglingRules.cord) - 0.25 { most = middle } else { least = middle }
        }
        return held(least)
    }

    /// Where their right hand is as they swing it out, by the picture of the recording, and which way the rod goes there. The hand is counted from the middle
    /// between their shoulders, in lengths of their arm.
    private static let swing: Course = {
        /// So many degrees up from straight ahead, over their head and down behind them, and a little to one side.
        func up(_ degrees: Float, _ aside: Float = 0) -> SIMD3<Float> {
            let turn = degrees * .pi / 180
            return simd_normalize(SIMD3(aside, sin(turn), cos(turn)))
        }
        return Course(isRound: false, [
            (14, [[-0.22, -0.56, 0.84], up(48, 0.05)]), (26, [[-0.32, -0.30, 0.66], up(66, -0.03)]), (38, [[-0.52, 0.06, 0.30], up(100, -0.08)]), (50, [[-0.52, 0.30, -0.08], up(140, -0.10)]),
            (62, [[-0.50, 0.36, -0.20], up(152, -0.08)]), (68, [[-0.47, 0.60, -0.08], up(138, -0.05)]), (74, [[-0.35, 0.78, 0.40], up(97, -0.02)]), (80, [[-0.20, 0.47, 1.00], up(51)]),
            (86, [[-0.12, 0.26, 1.10], up(31)]), (92, [[-0.10, 0.10, 1.10], up(25)]), (104, [[-0.10, 0.02, 1.06], up(24)]), (116, [[-0.10, 0, 1.04], up(25)])])
    }()
    /// How much of that is in how they hold it.
    static func swung(at picture: Double) -> Float { simd_smoothstep(Float(begins), 24, Float(picture)) * (1 - simd_smoothstep(92, 150, Float(picture))) }
    /// How much of the recording is in how they stand. They leaned back once more at the end of it, and there is nothing to do that for.
    static func moved(at picture: Double) -> Float { simd_smoothstep(Float(begins), 34, Float(picture)) * (1 - simd_smoothstep(110, 175, Float(picture))) }

    /// The recording, with both feet where they are when somebody stands at ease.
    private let clip: Figure.Clip
    /// Every joint of their arms.
    private let arms: [Int]

    init?(_ figure: Figure) {
        let bones = ["R UpperArm", "L UpperArm"].compactMap(figure.bone)
        guard bones.count == 2, let idle = figure.clips["idle"], var clip = figure.clips["fish"], clip.frames > Int(Self.ends) else { return nil }
        // Whatever hangs from a joint comes after it.
        var arms = Set(bones)
        for (i, bone) in figure.bones.enumerated() where arms.contains(bone.parent) { arms.insert(i) }
        self.arms = arms.sorted()
        // Neither foot left its place.
        let stand = figure.toes(of: idle.frame(0)), toes = (0..<clip.frames).map { figure.toes(of: clip.frame($0)) }
        let middle = (stand[0] + stand[1]) / 2
        let along = toes.indices.map { n -> SIMD3<Float> in
            let near = toes[max(n - 4, 0)...min(n + 4, toes.count - 1)].map { ($0[0] + $0[1]) / 2 }
            return middle - near.reduce(.zero, +) / Float(near.count)
        }
        for n in toes.indices { clip.hips[n] += along[n] }
        clip.shifts = toes.indices.map { n in [stand[0] - toes[n][0] - along[n], stand[1] - toes[n][1] - along[n]] }
        self.clip = clip
    }

    /// How they are held then, if they would stand like that otherwise. Their arms stay as they are: a hand comes along once it is on the rod.
    func body(at picture: Double, over ease: Figure.Pose) -> Figure.Pose {
        let part = Self.moved(at: picture)
        guard part > 0 else { return ease }
        var body = clip.pose(at: picture / clip.fps)
        for bone in arms { body.turns[bone] = ease.turns[bone] }
        return ease.toward(body, part)
    }

    /// Where their right palm is as they swing it, from the middle between their shoulders and in lengths of their arm, and which way the rod goes there.
    static func swing(at picture: Double) -> (hand: SIMD3<Float>, along: SIMD3<Float>) {
        let now = swing.at(Float(picture))
        return (now[0], simd_normalize(now[1]))
    }

    /// How far they lean over, and how far their hips are from where they were: back against a fish, and a little toward it when they give way. And over to the cord that their
    /// other hand has to get hold of.
    static func lean(_ fisher: Fisher) -> (turn: SIMD3<Float>, hips: SIMD3<Float>) {
        let reaches = fisher.lands * (1 - fisher.raises) * (fisher.stows > 0 ? 0 : 1), over = 0.10 * fisher.gives - 0.20 * fisher.pulls - 0.05 * fisher.up * (1 - fisher.lands) + 0.12 * reaches
        let round = 0.15 * fisher.low + 0.20 * fisher.side * max(fisher.pulls, fisher.gives) - 0.45 * fisher.lands
        return (SIMD3(over, round, 0), SIMD3(-0.03 * fisher.side * fisher.pulls, -0.05 * fisher.pulls - 0.01 * fisher.gives, -0.07 * fisher.pulls + 0.03 * fisher.gives))
    }
    /// Where they hold a cord up to look at what hangs on it, from the middle between their shoulders.
    static let seen = SIMD3<Float>(-0.06, -0.05, 0.40)

    /// What is at the other end of the cord, for whoever has the rod.
    struct Line: Equatable {
        /// Whether they pull at a fish, and whether that fights. And which way it goes then, −1 to their right and 1 to their left.
        var isPulling = false, isDashing = false, side: Float = 0
        /// Where their other hand gets hold of the cord, above a fish that hangs on it.
        var cord: SIMD3<Float>?
    }
}

/// How far somebody has got with fishing: the rod off their back, out over the water, whatever they do with it there, and back where it was.
///
/// As with `Strokes`, all of it goes on from where it is, whatever they are asked for and whenever.
struct Fisher {
    enum Stage: Equatable {
        /// They swing it out. They wait. They have pulled it up, and there was nothing. They pull at a fish. They have got it out of the water and put it away.
        /// They stand there with it. They put it back.
        case swings, waits, lifts, fights, lands, holds, puts
    }
    private(set) var stage = Stage.swings
    private var ways = (hand: Slide(), left: Slide(), drawn: Slide(), low: Slide(), up: Slide(), pulls: Slide(), gives: Slide(), side: Slide(), lands: Slide(), takes: Slide(), raises: Slide(), stows: Slide(), looks: Slide())
    /// How far their right hand is on its way to the rod, and their left one, and how far that is on its way from their back to in front of them.
    var hand: Float { ways.hand.at }
    var left: Float { ways.left.at }
    var drawn: Float { ways.drawn.at }
    /// How far down it is to where the float is, how far up they have pulled it, how much they lean against a fish and how much they give way to it, and how
    /// far to one side that is. And how far they are in front of them with one that they have out of the water.
    var low: Float { ways.low.at }
    var up: Float { ways.up.at }
    var pulls: Float { ways.pulls.at }
    var gives: Float { ways.gives.at }
    var side: Float { ways.side.at }
    var lands: Float { ways.lands.at }
    /// How far their left hand is on its way from the rod to the cord, from there up in front of them, and from there to the sack.
    var takes: Float { ways.takes.at }
    var raises: Float { ways.raises.at }
    var stows: Float { ways.stows.at }
    /// How much they look at what is at the other end.
    var looks: Float { ways.looks.at }
    /// Which picture of the recording it is, and how many of them go by in a second just now.
    private(set) var picture = Fishing.begins
    private var rate = 0.0
    /// Whether that is the end of the last time that they swung it, and they have not begun again yet.
    private var isRunningOut = false
    /// For how many seconds they have been at that.
    private(set) var since = 0.0
    /// Whether the float has left, and whether the fish is theirs and in their hand.
    private(set) var isOut = false, hasFish = false
    /// Whether the rod goes back as soon as that fish is in the sack.
    private var isDone = false

    /// Seconds until a hand is on the rod, and beside them again, and until that is in front of them, or on their back.
    static let reach = 0.50, back = 0.58, draw = 0.90
    /// How long they have it in their hands after that, for another go.
    static let patience = 4.0
    /// Seconds until their other hand sets off for the cord, and for which they look at what hangs on it.
    private static let sets = 0.40, admires = 1.9
    private static let haste = 600.0
    /// Until when they can still take it back in front of them. After that the rod is on its way, and goes out over the water whether they want it to or not.
    private static let turns = 48.0

    init() {}
    /// They have just made one, and have it in front of them. It goes onto their back.
    static var made: Fisher {
        var fisher = Fisher()
        (fisher.ways.hand, fisher.ways.drawn, fisher.stage, fisher.picture) = (Slide(at: 1), Slide(at: 1), .puts, Fishing.ends)
        return fisher
    }

    var isAtWork: Bool { stage != .puts || drawn > 0 }
    var isOver: Bool { !isAtWork && max(hand, left, stows) == 0 }
    /// Whether they can swing it out again from where they are.
    var isIdle: Bool { stage == .holds || stage == .lifts }

    private mutating func go(to next: Stage) { (stage, since) = (next, 0) }

    /// They pull it up. If there is a fish on it, that is what they have to do with from now on.
    mutating func strike(_ isOn: Bool) {
        guard stage == .waits || stage == .swings && isOut else { return }
        go(to: isOn ? .fights : .lifts)
        isOut = isOn
    }
    /// The fish has got away.
    mutating func lose() {
        guard stage == .fights else { return }
        go(to: .lifts)
        isOut = false
    }
    /// They have it out of the water.
    mutating func land() {
        guard stage == .fights else { return }
        go(to: .lands)
        isOut = false
    }
    /// Out with it once more.
    mutating func again() {
        guard isIdle || stage == .puts else { return }
        go(to: .swings)
        (isRunningOut, isOut) = (picture > Fishing.begins && picture < Fishing.ends, false)
        if !isRunningOut { (picture, rate) = (Fishing.begins, 0) }
    }
    /// Back where it was. A fish they put away first.
    mutating func leave() {
        guard stage != .lands else { return (since, isDone) = (max(since, 60), true) }
        drop()
    }
    /// The same without the fish: whoever passes out has no hand for it.
    mutating func drop() {
        guard stage != .puts else { return }
        go(to: .puts)
        (isOut, hasFish) = (false, false)
    }

    /// - Returns: whether the float has just left, whether they have just got hold of the cord, and whether what was on it is in their sack.
    mutating func go(on seconds: Double, _ line: Fishing.Line) -> (hasThrown: Bool, hasTaken: Bool, hasStowed: Bool, noise: Noise?) {
        since += seconds
        let hadIt = hand == 1, isLeaving = stage == .puts, isHung = drawn > 0, hadCord = takes == 1, isFighting = stage == .fights, before = picture
        ways.hand.go(to: isLeaving && drawn == 0 ? 0 : 1, in: isLeaving && drawn == 0 ? Self.back : Self.reach, on: seconds)
        // It goes onto their back from in front of them, and not from behind their shoulder.
        let isSwung = picture > 30 && picture < 96
        if hadIt { ways.drawn.go(to: isLeaving && !isSwung ? 0 : 1, in: Self.draw, on: seconds) }
        ways.left.go(to: !isLeaving && drawn > 0.35 ? 1 : 0, in: Self.reach, on: seconds)
        // Back with their weight first, and then out: for as long as they swing it there is nothing out there.
        if stage == .swings && !isRunningOut ? drawn > 0.72 : picture > Fishing.begins { run(for: seconds, isBack: isLeaving && picture < Self.turns) }
        if isRunningOut, picture == Fishing.ends || picture == Fishing.begins { (isRunningOut, picture, rate) = (false, Fishing.begins, 0) }
        let hasThrown = stage == .swings && !isRunningOut && !isOut && picture >= Fishing.letsGo
        if hasThrown { isOut = true }
        if stage == .swings, picture == Fishing.ends { go(to: .waits) }

        ways.low.go(to: isOut && !isFighting ? 1 : 0, in: isOut ? 0.9 : 0.5, on: seconds)
        ways.up.go(to: stage == .lifts && since < 0.55 || isFighting || stage == .lands ? 1 : 0, in: stage == .lifts || isFighting ? 0.34 : 0.8, on: seconds)
        ways.pulls.go(to: isFighting && line.isPulling ? 1 : 0, in: 0.50, on: seconds)
        ways.gives.go(to: isFighting && line.isDashing && !line.isPulling ? 1 : 0, in: 0.42, on: seconds)
        ways.side.go(to: isFighting ? line.side * (line.isDashing ? 1 : 0.4) : 0, in: 0.9, on: seconds)
        ways.lands.go(to: stage == .lands ? 1 : 0, in: 0.9, on: seconds)
        // Into the sack they only glance after it.
        ways.looks.go(to: isLeaving || stage == .holds || drawn <= 0.1 ? 0 : stows > 0 ? 0.3 : 1, in: 0.6, on: seconds)
        if stage == .lifts, since > 0.9 { go(to: .holds) }
        if stage == .holds, since > Self.patience { leave() }

        var hasStowed = false
        if stage == .lands {
            if since > Self.sets, lands > 0.8 { ways.takes.go(to: 1, in: 0.55, on: seconds) }
            if takes == 1 {
                if !hadCord { (hasFish, since) = (true, max(since, Self.sets)) }
                ways.raises.go(to: 1, in: 0.70, on: seconds)
            }
            if raises == 1, since > Self.sets + 0.55 + Self.admires { ways.stows.go(to: 1, in: 0.80, on: seconds) }
            if stows == 1 {
                (ways.takes, ways.raises, hasFish, hasStowed) = (Slide(), Slide(), false, true)
                go(to: isDone ? .puts : .holds)
                isDone = false
            }
        } else {
            ways.stows.go(to: 0, in: 0.60, on: seconds)
            ways.takes.go(to: 0, in: 0.50, on: seconds)
            ways.raises.go(to: 0, in: 0.50, on: seconds)
        }
        let isBack = isLeaving && isHung && drawn == 0, whips = stage == .swings && before < Fishing.whips && picture >= Fishing.whips
        return (hasThrown, !hadCord && takes == 1, hasStowed, whips ? .swish : !hadIt && hand == 1 && !isLeaving || isBack ? .cord : nil)
    }

    private mutating func run(for seconds: Double, isBack: Bool) {
        let wanted = Fishing.rate(at: picture) * (isBack ? -1 : 1)
        rate += min(max(wanted - rate, -Self.haste * seconds), Self.haste * seconds)
        picture = min(max(picture + rate * seconds, Fishing.begins), Fishing.ends)
    }
}
