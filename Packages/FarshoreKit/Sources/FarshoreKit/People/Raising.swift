import Foundation
import simd

/// How a log gets from somebody's shoulder to where it belongs in a shelter: a post, which they stand up in front
/// of them and ram into the ground; the beam, which they lay across two of those; and one of the roof, which goes
/// over the beam with its front end first. And how it gets back from there.
///
/// **It ends exactly where it is to be,** which is for `Carpentry` to say. The way there is made up here, and what
/// their hands do on it. All of it is in their own space, where +z is in front of them and +x on their left, and in
/// seconds from when they begin.
struct Raising {
    typealias Place = Carrying.Place
    typealias Grip = Carrying.Grip

    enum Kind: Equatable, CaseIterable { case post, beam, roof }
    let kind: Kind
    /// From its middle to either of its ends.
    let half: Float
    /// Where it is in the end. Its x goes to the end that is behind them as long as it is on their shoulder: up, or to their left.
    var end: Place
    /// What it is put on: the ground where a post goes in, and the middle of the beam below a log of the roof.
    var on: SIMD3<Float>
    /// Whether they take it from there. It goes the same way back, only that a post comes out of the ground in two pulls.
    var isBack = false

    // MARK: - When

    /// From when to when they stand a post up, and from when to when it goes from beside them to in front of them. For each thrust they take hold
    /// of it farther up, lift it, and ram it down, and that is when each of them is over.
    private static let tips: ClosedRange<Double> = 0.15...0.95, crosses: ClosedRange<Double> = 0.62...1.08, thrusts = [1.62, 2.24, 2.86]
    private static let reaching = 0.14, lifting = 0.28, ramming = 0.20
    /// How much of the way into the ground it is after each of them, and how far they lift it for the next one.
    private static let sinks: [Float] = [0.46, 0.80, 1], lift: Float = 0.24
    /// From when to when the beam comes off their shoulder, from when to when it goes out over the posts, and when it is on them.
    private static let comes: ClosedRange<Double> = 0.10...0.70, goes: ClosedRange<Double> = 0.60...1.05, lands = 1.17
    /// When a log of the roof is on the beam, and when its lower end is on the ground. The last of the way it goes by itself.
    private static let touches = 0.52, falls = 1.52, opens = 1.12
    /// How long it takes them to get hold of it when they take it back, and to pull a post out: from when to when they do that, once their hands are
    /// on it. And how much longer than there the way back is.
    private static let holds = 0.40, pulls: [ClosedRange<Double>] = [0...0.42, 0.62...1.04], slower = 1.3

    /// When it is where it belongs.
    var isThere: Double {
        switch kind {
        case .post: return Self.thrusts[2]
        case .beam: return Self.lands
        case .roof: return Self.falls
        }
    }
    /// When they let go of it, and when their hands are beside them again.
    var letsGo: Double { isThere + 0.08 }
    var over: Double { letsGo + 0.5 }

    /// When it hits something, and what, or comes off that.
    enum Hit: Equatable { case ground, wood }
    var hits: [(at: Double, on: Hit)] {
        guard !isBack else { return kind == .post ? Self.pulls.map { (Self.holds + $0.lowerBound + 0.05, .ground) } : [(Self.holds + 0.05, .wood)] }
        switch kind {
        case .post: return Self.thrusts.map { ($0, .ground) }
        case .beam: return [(Self.lands, .wood)]
        case .roof: return [(Self.touches, .wood), (Self.falls, .ground)]
        }
    }

    /// From where on they have a post out of the ground, or the others off what they are on.
    private var start: Double { kind == .post ? Self.crosses.upperBound : isThere }
    private var pull: Double { kind == .post ? Self.pulls[1].upperBound : 0 }
    /// When they have it on their shoulder again.
    var isUp: Double { Self.holds + pull + start * Self.slower }
    /// How far they are on the way there. Taking it back they come from the end of that.
    private func when(_ now: Double) -> Double { isBack ? start * Double(1 - Self.part(Self.holds + pull, isUp, now)) : now }
    /// How deep a post is in the ground still, of how deep it was, how far they are bent over for that, and how far their hands are down again for
    /// the second pull.
    private func pulled(_ now: Double) -> (sunk: Float, bent: Float, again: Float) {
        let (first, second) = (Self.pulls[0], Self.pulls[1]), since = now - Self.holds
        let one = Self.part(first.lowerBound, first.upperBound, since), again = Self.part(first.upperBound, second.lowerBound, since), two = Self.part(second.lowerBound, second.upperBound, since)
        return (1 - (one + two) / 2, 1 - one + again - two, again)
    }

    private static func part(_ from: Double, _ to: Double, _ now: Double) -> Float { Float(simd_smoothstep(from, to, now)) }
    /// How much of that time is over, 0 to 1.
    private static func share(_ from: Double, _ to: Double, _ now: Double) -> Float { Float(min(max((now - from) / (to - from), 0), 1)) }

    // MARK: - Where it is

    /// - Parameters:
    ///   - shoulder: where it is on their shoulder, `front` in front of their chest, and `by` round their head from the one to the other.
    func place(at since: Double, from shoulder: Place, by: Place, front: Place) -> Place {
        let now = when(since)
        var place: Place
        switch kind {
        case .post:
            place = standing(at: now, from: shoulder)
            if isBack { place.at.y -= deep * pulled(since).sunk }
        case .beam: place = lying(at: now, from: shoulder, by: by, front: front)
        case .roof: place = leaning(at: now, from: shoulder)
        }
        // Which side of it is up in the end is up to the log. It turns in their hands.
        place.roll = end.roll * Self.part(0.1, min(isThere, 1.2), now)
        return place
    }

    /// How deep a post is in the ground in the end.
    private var deep: Float { on.y + half - end.at.y }

    /// How much of that way it is down, how high they have lifted it, and how much they are over it for that.
    private static func ram(_ now: Double) -> (deep: Float, up: Float, push: Float) {
        var before: Float = 0
        for (over, sunk) in zip(thrusts, sinks) {
            if now >= over { before = sunk; continue }
            let up = part(over - ramming - lifting, over - ramming, now)
            guard now > over - ramming else { return (before, up, before == 0 ? 0 : 1 - up) }
            // Faster and faster.
            let down = share(over - ramming, over, now), gone = down * down
            return (simd_mix(before, sunk, gone), 1 - gone, gone)
        }
        return (1, 0, 1)
    }

    /// Its front end goes down until it is on the ground. As long as that takes it lies on their shoulder, and slides over that.
    private func standing(at now: Double, from shoulder: Place) -> Place {
        let up = Self.part(Self.tips.lowerBound, Self.tips.upperBound, now), (sunk, lifted, _) = Self.ram(now), upright = on.y + half - deep * sunk + Self.lift * lifted
        var place = Place(at: shoulder.at, turn: Figure.between(shoulder.turn, end.turn, up))
        // The spot of it that is as high as their shoulder goes away from there, and past their head first, and then in front of it.
        let way = place.turn.act(SIMD3(1, 0, 0)), over = SIMD3(simd_mix(shoulder.at.x, end.at.x, Self.part(Self.crosses.lowerBound, Self.crosses.upperBound, now)), shoulder.at.y, simd_mix(shoulder.at.z, end.at.z, Self.part(0.30, 0.95, now)))
        place.at = over - way * (shoulder.at.y - upright) * up
        return place
    }

    private func lying(at now: Double, from shoulder: Place, by: Place, front: Place) -> Place {
        let over = 1 - Self.part(Self.comes.lowerBound, Self.comes.upperBound, now), out = Self.part(Self.goes.lowerBound, Self.goes.upperBound, now), down = Self.share(Self.goes.upperBound, Self.lands, now)
        var place = front.toward(by, over).toward(by.toward(shoulder, over), over)
        // Over the posts, and down onto them.
        place = place.toward(Place(at: end.at + SIMD3(0, Self.above, 0), turn: end.turn), out)
        place.at.y -= Self.above * down * down
        return place
    }
    private static let above: Float = 0.07

    /// A log of the roof tips over on their shoulder until it touches the beam. From there on it lies on that and slides, more and more steeply,
    /// until its lower end is on the ground.
    private func leaning(at now: Double, from shoulder: Place) -> Place {
        /// Which way it goes, up and toward them, when it is as steep as that, and which way the beam pushes against it.
        func along(_ angle: Float) -> SIMD3<Float> { SIMD3(0, sin(angle), -cos(angle)) }
        func off(_ angle: Float) -> SIMD3<Float> { SIMD3(0, cos(angle), sin(angle)) }
        let way = end.turn.act(SIMD3(1, 0, 0)), steep = asin(min(max(way.y, 0), 1)), far = simd_dot(on - end.at, way), apart = simd_distance(SIMD2(on.y, on.z), SIMD2(end.at.y + way.y * far, end.at.z + way.z * far))
        // How steep it is when it touches the beam and is still on their shoulder, and which spot of it is on the beam then.
        let back = SIMD2(on.z - shoulder.at.z, shoulder.at.y - on.y), first = max(acos(min(apart / max(simd_length(back), 1e-3), 1)) - atan2(back.x, back.y), 0)
        let start = simd_dot(SIMD3(0, on.y, on.z) + off(first) * apart - SIMD3(0, shoulder.at.y, shoulder.at.z), along(first))

        let tipped = Self.part(0.12, Self.touches, now), slid = Self.share(Self.touches, Self.falls, now)
        let angle = first * tipped + (steep - first) * slid * slid, spot = simd_mix(start, far, pow(slid, 1.6))
        var place = Place(at: shoulder.at, turn: Figure.between(shoulder.turn, end.turn, steep > 0 ? angle / steep : 1))
        if slid > 0 { place.at = SIMD3(0, on.y, on.z) + off(angle) * apart - along(angle) * spot }
        place.at.x = simd_mix(shoulder.at.x, end.at.x, Self.part(Self.touches, Self.falls, now))
        // It is bent, and does not lie exactly in line with them. In the end it is where it belongs.
        let last = Self.part(1.0, Self.falls, now)
        if last > 0 { place = place.toward(end, last * last) }
        return place
    }

    // MARK: - Their hands on it

    /// How much of each hand is on it, 0 to 1. The right one has to get there first.
    func right(at now: Double) -> Float {
        // The end of one of the roof is beside another one, and too far away for it.
        let reaches = isBack && kind == .roof ? Self.part(Self.holds + 0.3, Self.holds + 0.7, now) : 1
        return Self.part(0, 0.35, when(now)) * reaches * left(at: now)
    }
    func left(at now: Double) -> Float {
        if isBack { return Self.part(0, Self.holds, now) }
        return 1 - (kind == .roof ? Self.part(Self.opens, Self.falls, now) : Self.part(letsGo, over, now))
    }

    /// How far up from its middle they have hold of a post for that thrust: as high as their chest.
    private func hold(_ thrust: Int) -> Float { hold(thrust == 0 ? 0 : Self.sinks[thrust - 1], high: 1.17) }
    /// The same with so much of what goes into the ground in there. So high over that their hands are, if there is as much of it.
    private func hold(_ sunk: Float, high: Float) -> Float { min(high, 2 * half - deep * sunk - 0.13) - (half - deep * sunk) }

    /// How near to its end they still have hold of a log of the roof.
    private var last: Float { half - 0.09 }
    /// The beam is under those: on the way between there and beside them their hands go over it, so far from the middle of that way. The left one
    /// goes up along the log, or it would get into that.
    func detour(isLeft: Bool) -> SIMD3<Float>? { kind == .roof ? SIMD3(0, isLeft ? 0.62 : 0.30, -0.08) : nil }

    /// - Parameters:
    ///   - place: where it is now.
    ///   - shoulder: how that hand had it on their shoulder, and `front` with it in front of their chest.
    func grip(isLeft: Bool, at since: Double, on place: Place, from shoulder: Grip, front: Grip) -> Grip {
        let side: Float = isLeft ? 1 : -1, degree = Float.pi / 180, now = when(since)
        switch kind {
        case .beam:
            // From below and from this side of it: right under a thick one their arms would not get out there.
            return front.toward(shoulder, 1 - Self.part(Self.comes.lowerBound, Self.comes.upperBound, now))
                .toward(Grip(far: front.far, round: -125 * degree, elbow: front.elbow), Self.part(Self.goes.lowerBound, Self.goes.upperBound, now))
        case .post:
            var far = isBack ? simd_mix(hold(1, high: 0.92), hold(0.5, high: 0.92), pulled(since).again) : hold(0)
            for n in 1..<3 { far = simd_mix(far, hold(n), Self.part(Self.thrusts[n - 1] + 0.02, Self.thrusts[n - 1] + Self.reaching, now)) }
            // One on either side of it, with the thumbs up. The right one comes to the front end of it, across their chest.
            let up = Self.part(Self.tips.lowerBound, Self.tips.upperBound, now)
            if isLeft { return shoulder.toward(Grip(far: far, round: -25 * degree, elbow: SIMD3(0.8, -0.6, -0.2)), up) }
            return Grip(far: simd_mix(-0.34, far - 0.07, up), round: 205 * degree, elbow: SIMD3(-0.8, -0.6, -0.2), sense: -1)
        case .roof:
            // It slides through them.
            // It slides through them, on this side of the beam. That is where nothing else is beside it.
            let way = place.turn.act(SIMD3(1, 0, 0)), far = min((place.at.z - (isLeft ? 0.40 : 0.36)) / max(-way.z, 0.3), last), slid = Self.part(0.1, Self.touches + 0.2, now)
            if isLeft { return shoulder.toward(Grip(far: far, round: 5 * degree, elbow: SIMD3(1, -0.15, 0)), slid) }
            return Grip(far: simd_mix(-0.30, far, slid), round: 195 * degree, elbow: SIMD3(0.6, 0.8, 0) * side, sense: -1)
        }
    }

    // MARK: - The rest of them

    /// How far they lean forward, how far they go down in their knees, and how far their head is still out of its way, from 1 to 0.
    func body(at since: Double) -> (lean: Float, low: Float, aside: Float) {
        let now = when(since), gone = isBack ? Self.part(0, Self.holds, since) : 1 - Self.part(letsGo, over, now)
        switch kind {
        case .post:
            let up = Self.part(Self.tips.lowerBound, Self.tips.upperBound, now), push = isBack ? pulled(since).bent : Self.ram(now).push
            return ((0.10 * up + 0.28 * push) * gone, (0.02 + 0.11 * push) * gone, 1 - up)
        case .beam:
            let over = 1 - Self.part(Self.comes.lowerBound, Self.comes.upperBound, now), out = Self.part(Self.goes.lowerBound, Self.lands, now)
            return ((-0.10 * (1 - over) * (1 - out) + 0.20 * out) * gone, (0.02 * over + 0.05 * out) * gone, over)
        case .roof:
            let after = Self.part(Self.touches, Self.falls - 0.15, now)
            // To get at the end of one they have to bend over the beam, the more the shorter it is.
            let far = end.at.z + end.turn.act(SIMD3(last, 0, 0)).z, bent = isBack ? min(max((far - 0.42) / 0.5, 0), 0.5) * Self.part(1.05, 1.45, now) : 0
            return ((0.05 * Self.part(0.1, Self.touches, now) + 0.22 * after + bent) * gone, (0.02 + 0.05 * after) * gone, 1 - Self.part(0.9, 1.3, now))
        }
    }
}
