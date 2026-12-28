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
        /// How near it has got to where it is going, how long ago that was, and which way round a camp it goes there.
        var nearest = Double.infinity, stuck = 0.0, side: Double?
        /// Seconds since there was anybody after it, as it runs, and until it has got past what it has just run against.
        var alone = 0.0, pushed = 0.0
        /// Where it has run, every few metres. It goes home the way it has come: straight on there may be a cliff.
        var trail: [SIMD2<Double>] = [], isHomeward = false
        /// Which ways there was no getting on, for as long as it is where it found out.
        var vain: [Double] = []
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
                let place = spot(near: home, within: 7, for: nil, on: ground, &random) ?? home
                var heading = random.nextDouble() * 2 * .pi
                for _ in 0..<8 where !ground.hasHeadroom(place, heading) { heading = random.nextDouble() * 2 * .pi }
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
        for i in deer.indices { go(i, seconds, somebody, ground) }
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
        minds[i].alone += seconds
        guard let somebody else {
            deer[i].fear = DeerRules.fear(deer[i].fear, reach: 0, away: 1, seconds: seconds)
            return
        }
        let way = somebody.place - deer[i].place, away = simd_length(way), side = Self.apart(atan2(way.x, way.y), deer[i].heading)
        let reach = DeerRules.reach(speed: somebody.speed, doing: deer[i].doing, side: side, isDark: hour > SessionClock.duskFraction, nerves: deer[i].nerves)
        deer[i].fear = away < DeerRules.tooNear ? 1 : DeerRules.fear(deer[i].fear, reach: reach, away: away, seconds: seconds)
        if reach > away || isRunning(i) && away < 60 { (deer[i].minds, minds[i].alone) = (somebody.place, 0) }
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
            walk(i, on: seconds, to: goal, ground)
        case .looks(let long):
            deer[i].doing = .looks(long + seconds)
            guard long > DeerRules.look, deer[i].fear < DeerRules.easy else { return false }
            deer[i].minds = nil
            graze(i, ground)
        case .flees(let long):
            deer[i].doing = .flees(long + seconds)
            // It slows down first, and looks where it goes until then.
            guard pace(i, ground) == 0, deer[i].speed < DeerRules.walk else { return false }
            deer[i].fear = 0.6
            deer[i].doing = .looks(0)
        }
        return false
    }

    /// How fast it means to run. Not at all once it is far enough away, and once it is out of breath and there is nobody right behind it any more.
    private func pace(_ i: Int, _ ground: DeerGround) -> Double {
        guard case .flees(let long) = deer[i].doing else { return 0 }
        let away = deer[i].minds.map { simd_distance($0, deer[i].place) } ?? .infinity, isDone = long > 14 && (away > 30 || minds[i].alone > 4)
        let pace = isDone ? 0 : DeerRules.running(from: away)
        // Where it is too steep to stand about it goes on to where it is not, if there is anywhere like that.
        return pace == 0 && long < 30 && !ground.canStand(deer[i].place) ? DeerRules.trot : pace
    }

    private mutating func look(_ i: Int) -> Bool {
        deer[i].doing = .looks(0)
        return false
    }

    /// Its head goes down, where there is room for that. Or else it takes a few steps first.
    private mutating func graze(_ i: Int, _ ground: DeerGround) {
        let me = deer[i], hasRoom = ground.canStand(me.place) && ground.hasHeadroom(me.place, me.heading)
        if !hasRoom, walk(i, to: me.place, within: 3, ground) || walk(i, to: me.place, within: 12, ground) { return }
        deer[i].doing = .grazes(5 + 9 * minds[i].random.nextDouble())
    }

    /// Off to somewhere round there.
    /// - Returns: whether there is anywhere to go.
    private mutating func walk(_ i: Int, to middle: SIMD2<Double>, within far: Double, isHomeward: Bool = false, _ ground: DeerGround) -> Bool {
        var random = minds[i].random
        let goal = spot(near: middle, within: far, for: i, on: ground, &random)
        minds[i].random = random
        guard let goal else { return false }
        (minds[i].nearest, minds[i].stuck, minds[i].again, minds[i].vain, minds[i].isHomeward) = (.infinity, 0, 0, [], isHomeward)
        // Somebody may live by now where it came through.
        if isHomeward { minds[i].trail.removeAll { !ground.isWild($0) } }
        deer[i].doing = .walks(goal)
        return true
    }

    /// The next spot on its trail, on its way home from wherever it has run.
    private func back(_ i: Int) -> SIMD2<Double>? { minds[i].isHomeward ? minds[i].trail.last : nil }

    /// On its way there: from one spot of its trail to the next, and then to where it wants to be.
    private mutating func walk(_ i: Int, on seconds: Double, to goal: SIMD2<Double>, _ ground: DeerGround) {
        let back = back(i), way = DeerWays.toward(back ?? goal, from: deer[i].place, round: ground.camps, minds[i].side)
        if way.far < minds[i].nearest - 0.1 { (minds[i].nearest, minds[i].stuck) = (way.far, 0) } else { minds[i].stuck += seconds }
        let isThere = way.far < (back == nil ? 0.5 : 2)
        guard isThere || minds[i].stuck > 4 else { return }
        if back != nil { minds[i].trail.removeLast() }
        // As near as it gets it eats what there is, and sets out again later: the other way round, if there was one.
        minds[i].side = isThere ? nil : way.side.map { -$0 }
        if back != nil, isThere { minds[i].nearest = .infinity } else { graze(i, ground) }
    }

    /// Its tail up and away. The others of its group see that, the nearer ones first.
    private mutating func run(_ i: Int) -> Bool {
        let isFirst = !deer.indices.contains { $0 != i && deer[$0].herd == deer[i].herd && isRunning($0) }
        deer[i].doing = .flees(0)
        (deer[i].nerves, minds[i].alarm, minds[i].again, minds[i].alone, minds[i].side) = (1, nil, 0, 0, nil)
        minds[i].trail.append(deer[i].place)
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
        if !isAway { minds[i].trail = [] }
        if grazing, !isAway, minds[i].random.nextDouble() < 0.55 {
            deer[i].doing = .minds(1.6 + 2.6 * minds[i].random.nextDouble())
            return
        }
        // While it still has the last fright in its bones it does not go back there.
        if isAway, deer[i].nerves > 0.55 {
            if grazing { deer[i].doing = .minds(2 + 3 * minds[i].random.nextDouble()) } else { graze(i, ground) }
            return
        }
        let isGoing = isAway ? walk(i, to: home, within: 7, isHomeward: true, ground) : walk(i, to: deer[i].place + (home - deer[i].place) * min(far / 14, 1) * 0.6, within: 5, ground)
        if !isGoing { graze(i, ground) }
    }

    /// Where that group is at that hour. If somebody lives there by now it is the nearest place like it that is far enough from them.
    private func home(of herd: Herd, at hour: Double, on ground: DeerGround) -> SIMD2<Double> {
        let place = herd.place(at: hour), afar = DeerGround.afar, isGrass = ground.isGrass(place)
        guard !ground.isWild(place, for: afar) else { return place }
        for far in stride(from: 4.0, through: 72, by: 4) {
            for n in 0..<16 {
                let way = Double(n) * .pi / 8, there = place + SIMD2(sin(way), cos(way)) * far
                if ground.isWild(there, for: afar), ground.isDry(there), ground.canStand(there), ground.isGrass(there) || !isGrass, ground.isClear(there, 1) { return there }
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
            // As it gets there its head is where it goes.
            if let one, case let way = there - deer[one].place, !ground.hasHeadroom(there, atan2(way.x, way.y)) { continue }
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

    /// It chooses the best way, as it does a few times a second.
    private mutating func choose(_ i: Int, _ somebody: Somebody?, _ ground: DeerGround) {
        let me = deer[i]
        if case .walks(let goal) = me.doing {
            let way = DeerWays.toward(back(i) ?? goal, from: me.place, round: ground.camps, minds[i].side)
            minds[i].side = way.side
            minds[i].way = DeerWays.walking(me, toward: way.heading, way.far, past: bars(i, nil, ground), not: minds[i].vain, steepest: steepest(i, ground), on: ground)
                ?? ground.wayOut(from: me.place) ?? way.heading
        } else {
            let danger = me.minds ?? me.place - SIMD2(sin(me.heading), cos(me.heading))
            // Where they mean to go, and not where they are looking as they set off.
            let others = deer.indices.filter { $0 != i && deer[$0].herd == me.herd && isRunning($0) && simd_distance(deer[$0].place, me.place) < 30 }
                .map { (place: deer[$0].place, way: minds[$0].way) }
            // Done with running, it goes to where it can stand about.
            let rest = pace(i, ground) < DeerRules.canter && !ground.canStand(me.place) ? ground.wayOut(from: me.place) : nil
            let way = rest ?? DeerWays.running(me, meaning: minds[i].way, from: danger, with: others, past: bars(i, somebody, ground), not: minds[i].vain, on: ground)
            // In a corner, and they are upon it: out of there, and be it right past them.
            let isCaught = simd_distance(danger, me.place) < 5 && way.map { ground.room(from: me.place, along: $0, upTo: 2, steepest: DeerGround.steepest) < 2 } ?? true
            minds[i].way = (isCaught ? DeerWays.out(me, past: bars(i, nil, ground), not: minds[i].vain, on: ground) : nil) ?? way ?? minds[i].way
            // None at all: then all of them once more.
            if way == nil { minds[i].vain = [] }
        }
    }

    /// Metres. In a corner it squeezes past whoever is after it, but not through them.
    private static let touch = 0.9

    /// The steepest ground that it goes on just now: where it has run it gets back as well.
    private func steepest(_ i: Int, _ ground: DeerGround) -> Double {
        if case .walks = deer[i].doing, back(i) == nil, ground.canStand(deer[i].place) { return DeerGround.level }
        return DeerGround.steepest
    }

    /// What else there is in its way: others that are not on the run with it, whoever is after it, and where somebody lives.
    private func bars(_ i: Int, _ somebody: Somebody?, _ ground: DeerGround) -> [DeerGround.Bar] {
        let runs = isRunning(i)
        var bars = deer.indices.filter { $0 != i && !(runs && isRunning($0)) && simd_distance(deer[$0].place, deer[i].place) < 16 }.map { DeerGround.Bar(at: deer[$0].place, reach: 1.2) }
        bars += ground.camps.map { DeerGround.Bar(at: $0, reach: runs ? 3 : DeerGround.shy) }
        if runs, let somebody { bars.append(DeerGround.Bar(at: somebody.place, reach: Self.touch)) }
        return bars
    }

    // MARK: - And how it goes

    private mutating func go(_ i: Int, _ seconds: Double, _ somebody: Somebody?, _ ground: DeerGround) {
        var wanted = 0.0, runs = false
        switch deer[i].doing {
        case .grazes, .minds, .looks: break
        case .walks: wanted = DeerRules.walk
        case .flees:
            runs = true
            wanted = pace(i, ground)
        }
        guard wanted > 0 || deer[i].speed > 0 else { return }
        minds[i].pushed -= seconds
        if wanted > 0 || runs {
            minds[i].again -= seconds
            if minds[i].again <= 0 {
                choose(i, somebody, ground)
                minds[i].again = runs ? 0.16 : 0.3
            }
            // Round to where it wants to go. As long as that is somewhere else altogether it hardly gets on.
            let off = Self.apart(minds[i].way, deer[i].heading), quick = runs ? DeerRules.turning(minds[i].pushed > 0 ? 0 : deer[i].speed) : DeerRules.strolling
            deer[i].heading += min(max(off, -quick * seconds), quick * seconds)
            wanted *= max(cos(min(abs(off), .pi / 2)), runs ? 0.35 : 0.1)
            // There is no galloping into a wall.
            if runs { wanted = min(wanted, 1.2 + 1.3 * ground.room(from: deer[i].place, along: deer[i].heading, upTo: 7, steepest: DeerGround.steepest)) }
        }
        let change = runs ? DeerRules.haste : DeerRules.ease
        deer[i].speed += min(max(wanted - deer[i].speed, -change.slower * seconds), change.faster * seconds)
        guard deer[i].speed > 0 else { return }

        let was = deer[i].place, ahead = SIMD2(sin(deer[i].heading), cos(deer[i].heading)), move = ahead * deer[i].speed * seconds + aside(i, somebody, seconds)
        let next = ground.step(from: was, by: move, facing: ahead, steepest: steepest(i, ground))
        deer[i].place = next
        if runs { mark(i, ground) }
        // Past a trunk or along an edge it goes the way that is left to it, and thinks again.
        let went = next - was, far = simd_length(went), meant = simd_length(move)
        if far > meant * 0.3 { minds[i].vain = [] } else if abs(Self.apart(minds[i].way, deer[i].heading)) < 0.2 { minds[i].vain.append(deer[i].heading) }
        guard far < meant * 0.98 else { return }
        (minds[i].again, minds[i].pushed) = (0, 0.15)
        deer[i].speed = min(deer[i].speed, max(far / seconds, 0.5))
    }

    /// One more spot on its trail. Where it has been before it cuts off all that is in between.
    private mutating func mark(_ i: Int, _ ground: DeerGround) {
        let at = deer[i].place
        guard minds[i].trail.last.map({ simd_distance($0, at) > 6 }) ?? true else { return }
        let known = minds[i].trail.firstIndex { spot in
            let way = spot - at, far = simd_length(way)
            return far < 9 && ground.room(from: at, along: atan2(way.x, way.y), upTo: far, steepest: DeerGround.steepest) == far
        }
        if let known { minds[i].trail.removeSubrange((known + 1)...) }
        minds[i].trail.append(at)
    }

    /// How far it is pushed out of the way of the others that are too near to it, and of whoever is after it: no farther to one side than its steps take it.
    private func aside(_ i: Int, _ somebody: Somebody?, _ seconds: Double) -> SIMD2<Double> {
        let me = deer[i], ahead = SIMD2(sin(me.heading), cos(me.heading)), gone = me.speed * seconds
        func push(from place: SIMD2<Double>, _ room: Double) -> SIMD2<Double> {
            let off = me.place - place, near = simd_length(off)
            return near < room && near > 0 ? off / near * (room - near) : .zero
        }
        let others = deer.reduce(SIMD2<Double>.zero) { $1.id == me.id ? $0 : $0 + push(from: $1.place, 0.95) }
        let all = others + (somebody.map { push(from: $0.place, Self.touch) } ?? .zero)
        // Behind another one it holds back. Past whoever is after it, it does not.
        let back = min(max(simd_dot(others, ahead), -gone), 0), side = all - ahead * simd_dot(all, ahead), far = simd_length(side)
        return ahead * back + (far > 0 ? side / far * min(far, (gone + back) * 0.5) : .zero)
    }

    /// How far it is from one heading to another, the short way round.
    private static func apart(_ one: Double, _ other: Double) -> Double {
        let off = (one - other).truncatingRemainder(dividingBy: 2 * .pi)
        return off > .pi ? off - 2 * .pi : off < -.pi ? off + 2 * .pi : off
    }
}
