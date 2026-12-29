import Foundation
import simd

/// How somebody throws their spear.
///
/// **The body is a recording, and the arms and the spear are not**, as it is with an axe: see `Chopping`. Whoever was recorded threw something
/// from over their shoulder, and it was nothing that is as long as they are. A hand has a spear with the thumb toward the blunt end, and with
/// their arm the way it was their wrist would have had to turn half a round farther than one does. So the arm that throws goes a way of its own,
/// with the elbow out to the side and the hand beside the head. See `Hands`.
struct Throwing {
    /// In which pictures of the recording they set off, have drawn back as far as they go, cannot stop any more, let go of it, are as good
    /// as standing again, and are done.
    static let begins = 8.0, drawn = 70.0, late = 88.0, letsGo = 100.0, stands = 186.0, ends = 192.0
    /// How many of its pictures go by in a second as they draw back, and as they lower it again. They were recorded at sixty.
    static let back = 66.0, down = 90.0
    /// The same from there on. They took their time over it, and stood there for a while with their arm down.
    private static let paces: [(at: Double, rate: Double)] = [(66, 50), (80, 108), (100, 120), (112, 75), (126, 80), (138, 150), (150, 150), (164, 75), (192, 75)]

    /// How far their chest is back toward what they aim at, from where it was recorded: that was with their back half turned to it.
    static let turned: Float = 0.86

    /// How much of them stands there and aims, with their chest that far back and their other arm out ahead.
    static func aims(at picture: Double) -> Float { simd_smoothstep(30, 66, Float(picture)) * (1 - simd_smoothstep(74, 90, Float(picture))) }

    /// Where the hand is that has the spear, from its shoulder, in arms' lengths and in their own space: beside their head, from there a little
    /// farther back, and then ahead, faster and faster until it lets go.
    static func hand(at picture: Double) -> SIMD3<Float> {
        let held = SIMD3<Float>(-0.42, 0.58, -0.11), back = SIMD3<Float>(-0.58, 0.78, -0.55), ahead = SIMD3<Float>(-0.32, 0.75, 0.55)
        let gone = max((Float(picture) - 82) / 18, 0)
        return simd_mix(held, back, SIMD3(repeating: simd_smoothstep(70, 84, Float(picture)))) + (ahead - back) * pow(min(gone, 1.3), 2.2)
    }
    /// Which way the elbow of that arm points.
    static func elbow(at picture: Double) -> SIMD3<Float> {
        simd_mix(SIMD3(-0.78, 0.35, 0.64), SIMD3(-1.01, 0.19, 0.68), SIMD3(repeating: simd_smoothstep(74, Float(letsGo), Float(picture))))
    }

    /// The recording, with both feet where they are when somebody stands at ease, before it and after it.
    private let clip: Figure.Clip

    init?(_ figure: Figure) {
        guard let idle = figure.clips["idle"], var clip = figure.clips["throw"], clip.frames > Int(Self.ends) else { return nil }
        // The left foot never leaves the ground, and all the rest of them goes along with it. With the right one they step back, and
        // after the throw to where it was.
        let stand = figure.toes(of: idle.frame(0)), toes = (0..<clip.frames).map { figure.toes(of: clip.frame($0)) }
        let along = toes.indices.map { n in
            let near = toes[max(n - 4, 0)...min(n + 4, toes.count - 1)]
            return near.reduce(.zero) { $0 + stand[0] - $1[0] } / Float(near.count)
        }
        for n in toes.indices { clip.hips[n] += along[n] }
        clip.shifts = toes.indices.map { n in
            let left = stand[0] - toes[n][0], away = simd_smoothstep(10, 62, Float(n)) * (1 - simd_smoothstep(165, Float(Self.ends), Float(n)))
            return [left - along[n], simd_mix(stand[1] - toes[n][1], left, SIMD3(repeating: away)) - along[n]]
        }
        self.clip = clip
    }

    /// How they are held then, if they would stand like that otherwise. The recording begins and ends in the middle of a movement, so they go
    /// over to it and back while their right foot is in the air.
    func body(at picture: Double, over ease: Figure.Pose) -> Figure.Pose {
        let n = Float(picture)
        return ease.toward(clip.pose(at: picture / clip.fps), simd_smoothstep(Float(Self.begins), 30, n) * (1 - simd_smoothstep(168, Float(Self.ends), n)))
    }

    static func rate(at picture: Double) -> Double {
        guard let next = paces.firstIndex(where: { $0.at > picture }) else { return paces[paces.count - 1].rate }
        guard next > 0 else { return paces[0].rate }
        let (a, b) = (paces[next - 1], paces[next])
        return a.rate + (b.rate - a.rate) * (picture - a.at) / (b.at - a.at)
    }
}

/// How far somebody has got with throwing their spear: off their back, over their shoulder, and away. Or back to where it was. And with getting it
/// again from where it came down: out of that, over their shoulder, and onto their back.
///
/// As with `Strokes`, all of it goes on from where it is, whatever they are asked for and whenever.
struct Cast {
    private enum Stage { case takes, draws, throwsIt, lowers }
    private var stage = Stage.draws
    private var ways = (hand: Slide(), drawn: Slide(), body: Slide(), raised: Slide(), lifted: Slide())
    /// Whether they get it from where it is, and whether it lies flat on the ground there. For how many seconds they do not reach for it yet, how
    /// much of the way out of what it is in, or up from the ground, is behind it, and how much of the way from there to over their shoulder.
    private(set) var isFetching = false, isLow = false
    private var waits = 0.0
    var raised: Float { ways.raised.at }
    var lifted: Float { ways.lifted.at }
    /// How far their right hand is on its way to the spear, how far that is on its way from their back to where it is thrown from, and how
    /// much of them minds what they throw it at.
    var hand: Float { ways.hand.at }
    var drawn: Float { ways.drawn.at }
    var body: Float { ways.body.at }
    /// Which picture of the recording it is.
    private(set) var picture = Throwing.begins
    /// How many of them go by in a second just now, and for how long they have stood there drawn back.
    private var rate = 0.0, waited = 0.0
    /// Whether it is in the air by now, and whether they have walked off since.
    private(set) var isAway = false
    private var hasLeft = false

    /// Seconds until their hand is on it, and beside them again, until it is over their shoulder, or on their back, and until they look at
    /// what they throw it at. And until the hand that has let go of it is where it was recorded.
    static let reach = 0.50
    private static let back = 0.56, draw = 0.55, turn = 0.50, opens = 0.22
    /// Until it is out of the ground, or up from it as they get up themselves. And until it is over their shoulder from there. None of that waits for
    /// what is before it to be over: how much of it is, when it goes over their shoulder, and how much of that when it goes onto their back.
    private static let pulls = 0.32, rises = 0.80, lifts = 0.81
    private static let pulled: Float = 0.52, risen: Float = 0.85, over: Float = 0.82
    /// How much faster the pictures may go by a second later. No arm sets off all at once.
    private static let haste = 800.0

    init() {}

    /// They get it from where it is, and have their hand on it so many seconds from now.
    init(fetching isLow: Bool, in seconds: Double) {
        (stage, isFetching, self.isLow, waits) = (.takes, true, isLow, max(seconds - Self.reach, 0))
        ways.drawn = Slide(at: 1)
    }

    /// They have just made it, and it is in their hand.
    static var made: Cast {
        var cast = Cast(fetching: false, in: 0)
        (cast.ways.hand, cast.ways.raised) = (Slide(at: 1), Slide(at: 1))
        return cast
    }

    /// Whether it is not in their hand yet.
    var isReaching: Bool { stage == .takes && hand < 1 }
    /// Whether they have their hand on it, and it is not out of what it is in yet, or not up from the ground. And whether it is on its way onto their back from there.
    var isStuck: Bool { isFetching && hand == 1 && raised < 1 }
    var isSwung: Bool { isFetching && hand == 1 && drawn > 0 }
    /// Whether it goes off if they let go of it now.
    var isReady: Bool { stage == .draws && waited > 0 }
    /// Whether they are not back on both feet yet, with the spear on their back, or without one.
    var isAtWork: Bool {
        switch stage {
        case .takes, .draws: return true
        case .throwsIt: return picture < Throwing.stands
        case .lowers: return drawn > 0 || picture > Throwing.begins + 4
        }
    }
    var isOver: Bool { max(hand, body) == 0 && (stage == .lowers ? drawn == 0 && picture == Throwing.begins : isAway && (hasLeft || picture == Throwing.ends)) }
    /// Whether it goes off now, and is not away yet.
    var isThrowing: Bool { stage == .throwsIt && !isAway }
    /// Whether their hand is closed round it.
    var isHeld: Bool { hand > 0.9 && !isAway }

    /// It goes off. If they have not drawn back by then it does not, and they put it back.
    mutating func letGo() {
        guard stage == .draws else { return }
        if isReady { stage = .throwsIt } else { lower() }
    }

    /// Back to where it was. Not once their arm is on its way.
    mutating func lower() {
        guard stage != .throwsIt || picture < Throwing.late else { return }
        stage = .lowers
    }

    mutating func again() {
        // What they have fetched is on their back first.
        guard stage == .lowers, !isFetching || drawn == 0 else { return }
        (stage, waited, isFetching) = (.draws, 0, false)
    }

    /// Off again, to somewhere else.
    mutating func leave() {
        lower()
        hasLeft = true
    }

    /// - Returns: whether they have just got hold of it, whether they have just let go of it, and what there is to hear of it.
    mutating func go(on seconds: Double) -> (hasTaken: Bool, hasThrown: Bool, noise: Noise?) {
        guard waits <= 0 else { waits -= seconds; return (false, false, nil) }
        let hadIt = hand == 1, isComing = stage == .draws || stage == .takes, letsGo = isAway || stage == .lowers && drawn == 0, before = (drawn: drawn, picture: picture)
        ways.hand.go(to: letsGo ? 0 : 1, in: isAway ? Self.opens : letsGo ? Self.back : Self.reach, on: seconds)
        if hadIt, !isAway { ways.drawn.go(to: stage == .lowers ? 0 : 1, in: Self.draw, on: seconds) }
        if hadIt, isFetching {
            ways.raised.go(to: 1, in: isLow ? Self.rises : Self.pulls, on: seconds)
            if raised > (isLow ? Self.risen : Self.pulled) { ways.lifted.go(to: 1, in: Self.lifts, on: seconds) }
        }
        ways.body.go(to: isAway || isFetching || stage == .lowers ? 0 : 1, in: Self.turn, on: seconds)
        switch stage {
        case .takes:
            if lifted > Self.over { stage = .lowers }
        case .draws where waited > 0 || drawn == 1 && picture == Throwing.drawn:
            // Nobody stands like that without moving at all.
            waited += seconds
            (picture, rate) = (Throwing.drawn - 1.5 * (1 - cos(2.1 * waited)), 0)
        case .draws:
            run(at: picture > Throwing.drawn ? -Throwing.down : Throwing.back, to: Throwing.drawn, for: seconds)
        case .throwsIt:
            run(at: Throwing.rate(at: picture), to: Throwing.ends, for: seconds)
        case .lowers:
            run(at: -Throwing.down, to: Throwing.begins, for: seconds)
        }
        let hasThrown = stage == .throwsIt && !isAway && picture >= Throwing.letsGo
        if hasThrown { isAway = true }
        let hasTaken = isComing && !hadIt && hand == 1, isHung = before.drawn > 0 && drawn == 0, isOff = stage == .throwsIt && before.picture < Throwing.late && picture >= Throwing.late
        return (hasTaken, hasThrown, isOff ? .swish : hasTaken && !isFetching || isHung ? .cord : nil)
    }

    /// On to that picture, forward or back.
    private mutating func run(at wanted: Double, to end: Double, for seconds: Double) {
        rate += min(max(wanted - rate, -Self.haste * seconds), Self.haste * seconds)
        let next = picture + rate * seconds
        if wanted > 0 ? next >= end : next <= end { (picture, rate) = (end, 0) } else { picture = max(next, Throwing.begins) }
    }
}
