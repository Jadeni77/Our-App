import Foundation
import simd

/// All the deer there are, and what each of them does from one moment to the next.
///
/// Three things, one after the other, and each knows nothing of how the next one is done: what a deer wants, which way it gets there,
/// and how it goes. None of it needs a scene, so that a whole day of it can be looked at in a moment.
struct Wildlife: Sendable {
    /// Whoever is about, on their feet. How fast they go is how much there is to be noticed of them.
    struct Somebody {
        var place: SIMD2<Double>
        var speed: Double
    }

    private(set) var deer: [Deer] = []
    let herds: [Herd]
    /// What each of them has in mind, besides what can be seen.
    private var minds: [Mind] = []

    private struct Mind: Sendable {
        var random: SeededRandom
        /// Which way it wants to go, and when it thinks about that again.
        var way: Double
        var again = 0.0
        /// Seconds until it runs because another one does.
        var alarm: Double?
        /// How near it has got to where it is going, and how long ago that was.
        var nearest = Double.infinity, stuck = 0.0
    }

    init(_ herds: [Herd], day: Int, hour: Double, on ground: DeerGround) {
        self.herds = herds
        settle(day: day, hour: hour, on: ground)
    }

    /// Another day: all of them are where they are at that hour, and nothing has happened yet.
    mutating func settle(day: Int, hour: Double, on ground: DeerGround) {
        (deer, minds) = ([], [])
        for (n, herd) in herds.enumerated() {
            let home = home(of: herd, at: hour, on: ground)
            for kind in herd.members {
                var random = SeededRandom(seed: 0xDEE5 &+ UInt64(deer.count) &* 7_919 &+ UInt64(max(day, 0)) &* 104_729)
                // The first few numbers of two seeds that are alike are alike as well.
                for _ in 0..<8 { _ = random.next() }
                let place = spot(near: home, within: 7, for: nil, on: ground, &random) ?? home, heading = random.nextDouble() * 2 * .pi
                deer.append(Deer(id: deer.count, kind: kind, herd: n, place: place, heading: heading, doing: .grazes(1 + random.nextDouble() * 8)))
                minds.append(Mind(random: random, way: heading))
            }
        }
    }

    #if DEBUG
    /// These and no others, for a picture.
    mutating func put(_ deer: [Deer]) {
        self.deer = deer
        minds = deer.map { Mind(random: SeededRandom(seed: UInt64($0.id) + 1), way: $0.heading) }
    }
    #endif

    // MARK: - One moment

    /// - Parameter somebody: `nil` if there is nobody whom they could notice.
    /// - Returns: where one has just taken flight before any other of its group: that one snorts.
    @discardableResult
    mutating func step(_ seconds: Double, hour: Double, near somebody: Somebody?, on ground: DeerGround) -> [SIMD2<Double>] {
        var snorts: [SIMD2<Double>] = []
        for i in deer.indices {
            notice(i, somebody, hour, seconds)
            if decide(i, seconds, hour, ground) { snorts.append(deer[i].place) }
        }
        // A picture that took long is several short steps, or they would be through a tree in one of them.
        let steps = max((seconds * 30).rounded(.up), 1)
        for i in deer.indices { for _ in 0..<Int(steps) { go(i, seconds / steps, hour, ground) } }
        return snorts
    }

    /// Something that everybody hears.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) {
        for i in deer.indices where simd_distance(deer[i].place, place) < racket.reach && !isRunning(i) {
            deer[i].minds = place
            guard racket.fright >= 1 else {
                deer[i].fear = max(deer[i].fear, racket.fright)
                continue
            }
            minds[i].alarm = minds[i].alarm ?? 0.35 * minds[i].random.nextDouble()
        }
    }

    private func isRunning(_ i: Int) -> Bool { if case .flees = deer[i].doing { true } else { false } }

    private mutating func notice(_ i: Int, _ somebody: Somebody?, _ hour: Double, _ seconds: Double) {
        deer[i].nerves = max(deer[i].nerves - seconds / 150, 0)
        guard let somebody else {
            deer[i].fear = DeerRules.fear(deer[i].fear, reach: 0, away: 1, seconds: seconds)
            return
        }
        let way = somebody.place - deer[i].place, away = simd_length(way), side = Self.apart(atan2(way.x, way.y), deer[i].heading)
        let reach = DeerRules.reach(speed: somebody.speed, doing: deer[i].doing, side: side, isDark: hour > SessionClock.duskFraction, nerves: deer[i].nerves)
        deer[i].fear = away < DeerRules.tooNear ? 1 : DeerRules.fear(deer[i].fear, reach: reach, away: away, seconds: seconds)
        if reach > away || isRunning(i) && away < 60 { deer[i].minds = somebody.place }
    }

    // MARK: - What it wants

    /// - Returns: whether it has just taken flight, and was the first one to.
    private mutating func decide(_ i: Int, _ seconds: Double, _ hour: Double, _ ground: DeerGround) -> Bool {
        if let alarm = minds[i].alarm {
            minds[i].alarm = alarm - seconds
            if alarm <= seconds { deer[i].fear = 1 }
        }
        if !isRunning(i), deer[i].fear >= 1 { return run(i) }

        switch deer[i].doing {
        case .grazes(let left):
            if deer[i].fear >= DeerRules.looking { return look(i) }
            if left > seconds { deer[i].doing = .grazes(left - seconds) } else { moveOn(i, hour, ground, after: true) }
        case .minds(let left):
            if deer[i].fear >= DeerRules.looking { return look(i) }
            if left > seconds { deer[i].doing = .minds(left - seconds) } else { moveOn(i, hour, ground, after: false) }
        case .walks(let goal):
            if deer[i].fear >= DeerRules.looking { return look(i) }
            let far = simd_distance(goal, deer[i].place)
            if far < minds[i].nearest - 0.1 { (minds[i].nearest, minds[i].stuck) = (far, 0) } else { minds[i].stuck += seconds }
            // There, or as near as it gets.
            if far < 0.5 { graze(i) } else if minds[i].stuck > 4 { moveOn(i, hour, ground, after: false) }
        case .looks(let long):
            deer[i].doing = .looks(long + seconds)
            guard long > DeerRules.look, deer[i].fear < DeerRules.easy else { return false }
            deer[i].minds = nil
            graze(i)
        case .flees(let long):
            deer[i].doing = .flees(long + seconds)
            let away = deer[i].minds.map { simd_distance($0, deer[i].place) } ?? .infinity
            // Far enough, or it has run for so long that it is out of breath and nobody is right behind it.
            guard DeerRules.running(from: away) == 0 || long > 14 && away > 30 else { return false }
            deer[i].fear = 0.6
            deer[i].doing = .looks(0)
        }
        return false
    }

    private mutating func look(_ i: Int) -> Bool {
        deer[i].doing = .looks(0)
        return false
    }

    private mutating func graze(_ i: Int) { deer[i].doing = .grazes(5 + 9 * minds[i].random.nextDouble()) }

    /// Its tail up and away. The others of its group see that, the nearer ones first.
    private mutating func run(_ i: Int) -> Bool {
        let isFirst = !deer.indices.contains { $0 != i && deer[$0].herd == deer[i].herd && isRunning($0) }
        deer[i].doing = .flees(0)
        (deer[i].nerves, minds[i].alarm, minds[i].again) = (1, nil, 0)
        guard isFirst else { return false }
        for other in deer.indices where other != i && deer[other].herd == deer[i].herd && !isRunning(other) && minds[other].alarm == nil {
            let far = simd_distance(deer[other].place, deer[i].place)
            guard far < 40 else { continue }
            minds[other].alarm = 0.12 + min(far * 0.012, 0.25) + 0.2 * minds[other].random.nextDouble()
            deer[other].minds = deer[i].minds
        }
        return true
    }

    /// Done with that. It has a look round, goes on to the next bit of grass, or all the way to where its group is by now.
    private mutating func moveOn(_ i: Int, _ hour: Double, _ ground: DeerGround, after grazing: Bool) {
        let home = home(of: herds[deer[i].herd], at: hour, on: ground), far = simd_distance(home, deer[i].place)
        let isAway = far > 16
        if grazing, !isAway, minds[i].random.nextDouble() < 0.55 {
            deer[i].doing = .minds(1.6 + 2.6 * minds[i].random.nextDouble())
            return
        }
        // While it still has the last fright in its bones it does not go back there.
        if isAway, deer[i].nerves > 0.55 {
            if grazing { deer[i].doing = .minds(2 + 3 * minds[i].random.nextDouble()) } else { graze(i) }
            return
        }
        var random = minds[i].random
        let goal = isAway ? spot(near: home, within: 7, for: i, on: ground, &random)
            : spot(near: deer[i].place + (home - deer[i].place) * min(far / 14, 1) * 0.6, within: 5, for: i, on: ground, &random)
        minds[i].random = random
        guard let goal else { return graze(i) }
        (minds[i].nearest, minds[i].stuck, minds[i].again) = (.infinity, 0, 0)
        deer[i].doing = .walks(goal)
    }

    /// Where that group is at that hour. If somebody lives there by now it is the nearest place like it that is far enough from them.
    private func home(of herd: Herd, at hour: Double, on ground: DeerGround) -> SIMD2<Double> {
        let place = herd.place(at: hour), room = 8.0, isGrass = ground.isGrass(place)
        guard !ground.isWild(place, round: room) else { return place }
        for far in stride(from: 4.0, through: 44, by: 4) {
            for n in 0..<16 {
                let way = Double(n) * .pi / 8, there = place + SIMD2(sin(way), cos(way)) * far
                if ground.isWild(there, round: room), ground.isDry(there), ground.canStand(there), ground.isGrass(there) || !isGrass, ground.isClear(there, 1) { return there }
            }
        }
        return place
    }

    /// Somewhere near there with room for a deer, something to eat if there is any, and nobody else.
    private func spot(near middle: SIMD2<Double>, within far: Double, for one: Int?, on ground: DeerGround, _ random: inout SeededRandom) -> SIMD2<Double>? {
        var second: SIMD2<Double>?
        for _ in 0..<24 {
            let way = random.nextDouble() * 2 * .pi, there = middle + SIMD2(sin(way), cos(way)) * far * (0.25 + 0.75 * random.nextDouble().squareRoot())
            guard ground.isDry(there), ground.canStand(there), ground.isClear(there, 0.6), ground.isWild(there) else { continue }
            let isTaken = deer.contains { other in
                guard other.id != one else { return false }
                if case .walks(let goal) = other.doing, simd_distance(goal, there) < 2.6 { return true }
                return simd_distance(other.place, there) < 2.6
            }
            if isTaken { continue }
            if ground.isGrass(there) { return there }
            second = second ?? there
        }
        return second
    }

    // MARK: - Which way it gets there

    /// Which way is best just now: a few times a second it looks at all of them, as far as there is room.
    private mutating func look(_ i: Int, _ ground: DeerGround) {
        let me = deer[i], around = 24
        switch me.doing {
        case .walks(let goal):
            let way = goal - me.place, far = simd_length(way), straight = atan2(way.x, way.y), sight = min(far, 5)
            if ground.room(from: me.place, along: straight, upTo: sight) >= sight - 0.71 { minds[i].way = straight; return }
            minds[i].way = best(around) { heading in
                let room = ground.room(from: me.place, along: heading, upTo: 5)
                return (cos(heading - straight) + 0.3 * cos(heading - me.heading) + room * 0.25, room)
            } ?? straight
        case .flees:
            let danger = me.minds ?? me.place - SIMD2(sin(me.heading), cos(me.heading)), off = me.place - danger, away = atan2(off.x, off.y)
            let others = deer.indices.filter { $0 != i && deer[$0].herd == me.herd && isRunning($0) && simd_distance(deer[$0].place, me.place) < 30 }
            // Where they mean to go, and not where they are looking as they set off.
            let theirs = others.reduce(SIMD2<Double>.zero) { $0 + SIMD2(sin(minds[$1].way), cos(minds[$1].way)) }
            let along = simd_length(theirs) > 0.1 ? atan2(theirs.x, theirs.y) : me.heading, together = others.isEmpty ? 0.0 : 0.6
            minds[i].way = best(around) { heading in
                let room = ground.room(from: me.place, along: heading, upTo: 14, above: DeerGround.leap)
                let crowd = others.map { other -> Double in
                    let to = deer[other].place - me.place, near = simd_length(to)
                    return near < 3 ? max(cos(atan2(to.x, to.y) - heading), 0) * (3 - near) * 0.35 : 0
                }.reduce(0, +)
                // Back past whoever is after it only if there is no other way out.
                let off = cos(heading - away), worth = (off < -0.3 ? 3 : 1.4) * off + 1.5 * room / 14
                return (worth + 0.4 * cos(heading - me.heading) + together * cos(heading - along) - crowd, room)
            } ?? away
        case .grazes, .minds, .looks: break
        }
    }

    /// The heading that is worth the most, if there is any that leads anywhere.
    private func best(_ many: Int, _ worth: (Double) -> (worth: Double, room: Double)) -> Double? {
        var best: (heading: Double, worth: Double)?
        for n in 0..<many {
            let heading = Double(n) * 2 * .pi / Double(many), found = worth(heading)
            if found.room > 0.6, found.worth > best?.worth ?? -.infinity { best = (heading, found.worth) }
        }
        return best?.heading
    }

    // MARK: - And how it goes

    private mutating func go(_ i: Int, _ seconds: Double, _ hour: Double, _ ground: DeerGround) {
        var wanted = 0.0, isRunning = false
        switch deer[i].doing {
        case .grazes, .minds, .looks: break
        case .walks: wanted = DeerRules.walk
        case .flees:
            isRunning = true
            wanted = DeerRules.running(from: deer[i].minds.map { simd_distance($0, deer[i].place) } ?? .infinity)
        }
        minds[i].again -= seconds
        if wanted > 0, minds[i].again <= 0 {
            look(i, ground)
            minds[i].again = isRunning ? 0.16 : 0.3
        }

        // Round to where it wants to go. As long as that is somewhere else altogether it hardly gets on.
        let off = Self.apart(minds[i].way, deer[i].heading), most = (isRunning ? DeerRules.turning(deer[i].speed) : DeerRules.strolling) * seconds
        if wanted > 0 {
            deer[i].heading += min(max(off, -most), most)
            wanted *= max(cos(min(abs(off), .pi / 2)), isRunning ? 0.35 : 0.1)
            if isRunning {
                // There is no galloping into a wall.
                let room = ground.room(from: deer[i].place, along: deer[i].heading, upTo: 7, above: DeerGround.leap)
                wanted = min(wanted, 1.2 + room * 1.3)
            }
        }
        let change = isRunning ? DeerRules.haste : DeerRules.ease
        deer[i].speed += min(max(wanted - deer[i].speed, -change.slower * seconds), change.faster * seconds)
        guard deer[i].speed > 0 else { return }

        let above = deer[i].speed > 4 ? DeerGround.leap : 0, was = deer[i].place
        let goal = was + SIMD2(sin(deer[i].heading), cos(deer[i].heading)) * deer[i].speed * seconds
        let next = ground.obstacles.step(from: was, to: goal, body: DeerGround.body, above: above)
        guard ground.canStand(next) else {
            // An edge. It stops there, and thinks again.
            (deer[i].speed, minds[i].again) = (deer[i].speed * 0.3, 0)
            return
        }
        deer[i].place = next
        // Past a trunk it goes the way that is left to it, and not on sideways.
        let went = next - was, far = simd_length(went)
        guard far > 1e-4, simd_dot(went / far, goal - was) < 0.9 * simd_distance(goal, was) else { return }
        deer[i].heading += min(max(Self.apart(atan2(went.x, went.y), deer[i].heading), -0.5), 0.5)
        (deer[i].speed, minds[i].again) = (min(deer[i].speed, max(far / seconds, 1)), 0)
    }

    /// How far it is from one heading to another, the short way round.
    private static func apart(_ one: Double, _ other: Double) -> Double {
        let off = (one - other).truncatingRemainder(dividingBy: 2 * .pi)
        return off > .pi ? off - 2 * .pi : off < -.pi ? off + 2 * .pi : off
    }
}
