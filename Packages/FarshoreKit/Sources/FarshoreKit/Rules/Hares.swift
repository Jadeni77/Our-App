import Foundation
import simd

/// All the hares there are, and what each of them does from one moment to the next. None of it needs a scene.
///
/// They live in the grass, each of them round its own place. One that somebody comes near to lies down flat, and is off when they come nearer still. **All of them are
/// there every morning**, whoever has taken one the day before. Only one that is in a trap is there and nowhere else.
struct Hares: Sendable {
    private(set) var all: [Hare] = []
    let homes: [SIMD2<Double>]
    private var minds: [Mind] = []
    /// What the real clock said in the last moment.
    private var last: Date?

    /// What one of them has in mind, besides what can be seen.
    private struct Mind: Sendable {
        var random: SeededRandom
        /// Where somebody was when it noticed them last, or something that frightened it. `nil` if there is nothing to look at.
        var scare: SIMD2<Double>?
        /// Seconds that it listens this time, and seconds that nobody has been near.
        var long = 0.0, calm = 0.0
        /// As it runs: which way it wants to, to which side it turns next, for how many seconds yet it goes straight on, and how many metres there are left.
        var way = 0.0, side = 1.0, turn = 0.0, left = 0.0
        /// Where it has run, every few metres. It goes home the way that it has come.
        var trail: [SIMD2<Double>] = []
        /// The middle of where it goes about today, and whether that is only because it has not got back to its own place.
        var middle = SIMD2<Double>.zero, isAway = false
        /// The trap that it is on its way into, and how often yet it tries to get round to the front of that. And whether one has come down over it since the last moment.
        var bait: Trap?, tries = 0, isNews = false
    }

    /// - Parameter ground: the island as a hare knows it: `DeerGround.forAHare`.
    init(_ homes: [SIMD2<Double>], day: Int, on ground: DeerGround) {
        self.homes = homes
        settle(day: day, on: ground)
    }

    /// Another day: all of them are there, and nothing has happened yet.
    mutating func settle(day: Int, on ground: DeerGround) {
        (all, minds) = ([], [])
        for (n, home) in homes.enumerated() {
            var random = SeededRandom(seed: 0x4A6E &+ UInt64(n) &* 7_919 &+ UInt64(max(day, 0)) &* 104_729)
            // The first few numbers of two seeds that are alike are alike as well.
            for _ in 0..<8 { _ = random.next() }
            minds.append(Mind(random: random))
            all.append(Hare(id: n, place: home, heading: 0, doing: .sits(0)))
            come(n, ground)
        }
    }

    /// It is at home, and has been for a while. If people live wherever it could go, there is none that day.
    private mutating func come(_ i: Int, _ ground: DeerGround) {
        guard let spot = spot(for: i, on: ground) else { return take(i) }
        (all[i].place, all[i].heading, all[i].speed) = (spot, minds[i].random.nextDouble() * 2 * .pi, 0)
        all[i].doing = .nibbles(span(HareRules.eating, i))
        (minds[i].scare, minds[i].trail) = (nil, [])
        // If somebody lives at its place it stays round where it has found grass.
        (minds[i].middle, minds[i].isAway) = (simd_distance(spot, homes[i]) > HareRules.roams ? spot : homes[i], false)
    }

    /// Grass round its place. If somebody lives there it is some way off.
    private mutating func spot(for i: Int, on ground: DeerGround) -> SIMD2<Double>? {
        for wide in [1.0, 2, 4, 6].map({ $0 * HareRules.roams }) {
            for _ in 0..<60 {
                let way = minds[i].random.nextDouble() * 2 * .pi, spot = homes[i] + SIMD2(sin(way), cos(way)) * (wide * minds[i].random.nextDouble().squareRoot())
                if isGood(spot, ground), ground.isWild(spot, for: HareRules.shy), others(than: i).allSatisfy({ simd_distance($0.at, spot) > $0.reach }) { return spot }
            }
        }
        return nil
    }
    private func isGood(_ spot: SIMD2<Double>, _ ground: DeerGround) -> Bool {
        ground.isDry(spot) && ground.isGrass(spot) && ground.canStand(spot, steepest: 0.45) && ground.isClear(spot, 0.4)
    }
    /// Where the others are, and where they are on their way to.
    private func others(than i: Int) -> [DeerGround.Bar] {
        all.filter { $0.id != i }.flatMap { one -> [SIMD2<Double>] in if case .hops(let goal) = one.doing { [one.place, goal] } else { [one.place] } }
            .map { .init(at: $0, reach: HareRules.between) }
    }

    // MARK: - Somebody hunts them

    /// Something comes down there.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) {
        for i in all.indices where simd_distance(all[i].place, place) < HareRules.shock(of: racket) {
            switch all[i].doing {
            case .sits, .nibbles, .listens, .hops, .lies: if !startle(i) { flee(i, from: place) }
            case .flees, .falls, .isGone, .isCaught: break
            }
        }
    }

    /// A spear has hit that one.
    mutating func strike(_ id: Int) { (all[id].doing, minds[id].bait) = (.falls(0), nil) }

    /// The nearest one that lies there and that somebody who stands there can get hold of.
    func nearest(to place: SIMD2<Double>, where isMeant: (Int) -> Bool = { _ in true }) -> Hare? {
        all.filter { $0.isDown && isMeant($0.id) && simd_distance($0.place, place) <= ProximityRules.reachDistance }
            .min { simd_distance($0.place, place) < simd_distance($1.place, place) }
    }

    /// Somebody has it now. There is one again a day later.
    mutating func take(_ id: Int) { all[id].doing = .isGone(SessionClock.dayLength) }

    // MARK: - One moment

    /// - Parameters:
    ///   - somebody: `nil` if there is nobody whom they could notice.
    ///   - traps: as they are just now.
    ///   - late: those that have come down on the other phone already. It is time for them, whatever they say themselves.
    ///   - now: what the real clock says. Traps go by that, and so does how long one is gone that somebody has taken: also if there has been no picture for hours.
    /// - Returns: those that have come down over one of them just now. By the next moment they have to be shut.
    @discardableResult
    mutating func step(_ seconds: Double, near somebody: Wildlife.Somebody?, traps: [Trap] = [], late: Set<UUID> = [], now: Date = .distantPast, on ground: DeerGround) -> [UUID] {
        keep(to: traps, seconds)
        let passed = max(last.map { now.timeIntervalSince($0) } ?? 0, seconds)
        last = now
        for i in all.indices {
            guard case .isGone(let left) = all[i].doing else { continue }
            all[i].doing = .isGone(max(left - passed, 0))
            if left <= passed, isUnseen(homes[i], by: somebody?.place) { come(i, ground) }
        }
        let due = traps.filter { !$0.isShut && (late.contains($0.id) || TrapRules.due($0) <= now) && TrapRules.isWild($0, on: ground) }
        // While nobody is there it does not have to go anywhere first.
        for trap in due where !isToBeSeen(goingInto: trap, by: somebody?.place) { next(into: trap).map { put($0, into: trap) } }
        for i in all.indices {
            minds[i].calm += seconds
            if let somebody { notice(i, somebody) }
            live(i, somebody?.place, seconds, due, ground)
        }
        defer { for i in all.indices { minds[i].isNews = false } }
        return all.indices.filter { minds[$0].isNews }.compactMap { all[$0].trap }
    }

    private mutating func notice(_ i: Int, _ somebody: Wildlife.Somebody) {
        let away = simd_distance(somebody.place, all[i].place)
        switch all[i].doing {
        case .falls, .isGone, .isCaught: return
        case .flees:
            if away < HareRules.safe { minds[i].scare = somebody.place }
        case .sits, .nibbles, .listens, .hops, .lies:
            guard away < HareRules.ears(speed: somebody.speed), !startle(i) else { return }
            minds[i].scare = somebody.place
            if away < HareRules.off(speed: somebody.speed) { return flee(i, from: somebody.place) }
            // One that lies there does not get up as long as they are about.
            if away < HareRules.flat(speed: somebody.speed) || all[i].doing == .lies {
                (all[i].doing, minds[i].calm) = (.lies, 0)
            } else if case .listens = all[i].doing {
                minds[i].calm = 0
            } else {
                listen(i, for: HareRules.listening.upperBound)
            }
        }
    }

    private mutating func listen(_ i: Int, for long: Double) {
        all[i].doing = .listens(0)
        (minds[i].long, minds[i].calm) = (long, 0)
    }

    private mutating func flee(_ i: Int, from scare: SIMD2<Double>) {
        all[i].doing = .flees(0)
        minds[i].scare = scare
        (minds[i].left, minds[i].turn) = (span(HareRules.far, i), 0)
        if minds[i].random.nextDouble() < 0.5 { minds[i].side = -minds[i].side }
    }

    private mutating func live(_ i: Int, _ somebody: SIMD2<Double>?, _ seconds: Double, _ due: [Trap], _ ground: DeerGround) {
        switch all[i].doing {
        case .sits(let left):
            stop(i, seconds, ground)
            all[i].doing = .sits(left - seconds)
            if left <= seconds { think(i, somebody, due, ground) }
        case .nibbles(let left):
            stop(i, seconds, ground)
            all[i].doing = .nibbles(left - seconds)
            if left <= seconds { think(i, somebody, due, ground) }
        case .listens(let long):
            stop(i, seconds, ground)
            if let sight = minds[i].bait?.middle ?? minds[i].scare { face(i, sight, seconds) }
            all[i].doing = .listens(long + seconds)
            guard minds[i].calm > minds[i].long else { return }
            if let trap = minds[i].bait { return all[i].doing = .hops(trap.middle) }
            // From where it has run to it goes home, but not at once.
            all[i].doing = .sits(span(minds[i].trail.isEmpty ? HareRules.sitting : HareRules.waiting, i))
            minds[i].scare = nil
        case .hops(let goal):
            hop(i, to: goal, seconds, ground)
        case .lies:
            stop(i, seconds, ground)
            if minds[i].calm > HareRules.hiding { listen(i, for: span(HareRules.listening, i)) }
        case .flees(let long):
            all[i].doing = .flees(long + seconds)
            run(i, seconds, ground)
            if minds[i].left <= 0 { listen(i, for: HareRules.listening.upperBound) }
        case .falls(let long):
            all[i].doing = .falls(long + seconds)
            stop(i, seconds, ground)
        case .isGone, .isCaught: break
        }
    }
    private func isUnseen(_ spot: SIMD2<Double>, by somebody: SIMD2<Double>?) -> Bool { somebody.map { simd_distance($0, spot) > HareRules.unseen } ?? true }

    // MARK: - Traps

    /// What the traps say goes. Whoever has taken one out of there has it, and there is one in each that is shut, whoever was about when that came down.
    private mutating func keep(to traps: [Trap], _ seconds: Double) {
        for i in all.indices {
            if let bait = minds[i].bait, !traps.contains(where: { $0.id == bait.id && !$0.isShut }) { minds[i].bait = nil }
            guard case .isCaught(let id) = all[i].doing, !minds[i].isNews else { continue }
            guard let trap = traps.first(where: { $0.id == id && $0.isShut }) else { take(i); continue }
            let off = trap.middle - all[i].place, left = simd_length(off), leap = HareRules.leap * seconds
            all[i].place = left > leap ? all[i].place + off / left * leap : trap.middle
        }
        for trap in traps where trap.isShut && !all.contains(where: { $0.trap == trap.id }) {
            guard let who = all.indices.filter({ isAbout($0) || all[$0].isGone }).min(by: { far(from: trap, $0) < far(from: trap, $1) }) else { continue }
            put(who, into: trap)
            minds[who].isNews = false
        }
    }

    /// Who goes into that one while nobody is there.
    private func next(into trap: Trap) -> Int? { all.indices.filter { isAbout($0) && lives($0, near: trap) }.min { far(from: trap, $0) < far(from: trap, $1) } }
    /// Whether somebody there sees how one of them gets into that. Not if there is none that could.
    func isToBeSeen(goingInto trap: Trap, by somebody: SIMD2<Double>?) -> Bool {
        next(into: trap).map { !isUnseen(trap.middle, by: somebody) || !isUnseen(all[$0].place, by: somebody) } ?? false
    }

    private func isAbout(_ i: Int) -> Bool {
        switch all[i].doing {
        case .sits, .nibbles, .listens, .hops, .lies, .flees: true
        case .falls, .isGone, .isCaught: false
        }
    }
    private func lives(_ i: Int, near trap: Trap) -> Bool { simd_distance(homes[i], trap.middle) < TrapRules.range }
    /// How far from there it lives. One that is gone comes after all the others that could go in.
    private func far(from trap: Trap, _ i: Int) -> Double { simd_distance(homes[i], trap.middle) + (all[i].isGone ? TrapRules.range : 0) }

    /// Whether that is where it goes next. Not if one of the others is on its way there, nor if somebody is so near that they would only see it turn back.
    private func isDrawn(_ i: Int, to trap: Trap, past somebody: SIMD2<Double>?) -> Bool {
        guard lives(i, near: trap), !minds[i].isAway, minds.allSatisfy({ $0.bait?.id != trap.id }) else { return false }
        return somebody.map { simd_distance($0, trap.middle) > HareRules.ears(speed: LocomotionRules.walkSpeed) } ?? true
    }

    /// The next thing on its way into that one: round to the front of it, and a look. Then it goes in, and eats.
    private mutating func goOn(_ i: Int, into trap: Trap, _ ground: DeerGround) {
        let place = all[i].place, front = TrapRules.before(trap), side = trap.own(place).x < 0 ? -1.0 : 1
        if trap.covers(place) { return all[i].doing = .nibbles(HareRules.bite) }
        if simd_distance(place, front) < 0.2 { return listen(i, for: HareRules.looking) }
        minds[i].tries -= 1
        if minds[i].tries < 0 {
            minds[i].bait = nil
            return arrive(i, ground)
        }
        // From behind it goes past one of its sides.
        let beside = TrapRules.beside(trap, side)
        all[i].doing = .hops([front, beside, TrapRules.beside(trap, -side)].first { simd_distance($0, place) > 0.2 && ground.isOpen(from: place, to: $0) } ?? beside)
    }

    /// Something has frightened it, and it does not go into a trap now. **Only under the cage there is no way back:** it jumps up, and the stick is gone.
    /// - Returns: whether that is what has happened.
    private mutating func startle(_ i: Int) -> Bool {
        guard let trap = minds[i].bait else { return false }
        minds[i].bait = nil
        guard trap.covers(all[i].place) else { return false }
        shut(trap, over: i)
        return true
    }

    /// The cage comes down over it.
    private mutating func shut(_ trap: Trap, over i: Int) {
        (all[i].doing, all[i].speed) = (.isCaught(trap.id), 0)
        (minds[i].bait, minds[i].isNews) = (nil, true)
    }
    /// It is in there, and has been for a while.
    private mutating func put(_ i: Int, into trap: Trap) {
        (all[i].place, all[i].heading) = (trap.middle, trap.place.yaw + minds[i].random.nextDouble() - 0.5)
        shut(trap, over: i)
    }

    // MARK: - How it goes

    private mutating func go(_ i: Int, _ seconds: Double, _ ground: DeerGround) {
        guard all[i].speed > 0 else { return }
        all[i].place = ground.step(from: all[i].place, by: all[i].ahead * (all[i].speed * seconds), facing: all[i].ahead)
    }
    private mutating func stop(_ i: Int, _ seconds: Double, _ ground: DeerGround) {
        all[i].hurry(to: 0, seconds: seconds)
        go(i, seconds, ground)
    }
    private mutating func face(_ i: Int, _ at: SIMD2<Double>, _ seconds: Double) {
        let way = at - all[i].place
        if way != .zero { all[i].turn(to: atan2(way.x, way.y), HareRules.wheeling, seconds: seconds) }
    }

    private mutating func hop(_ i: Int, to goal: SIMD2<Double>, _ seconds: Double, _ ground: DeerGround) {
        let way = goal - all[i].place, far = simd_length(way), was = all[i].place, trap = minds[i].bait.flatMap { $0.middle == goal ? $0 : nil }
        // In the middle of the cage it has to be more exact. But with few pictures it would step over that spot again and again.
        guard far > (trap == nil ? 0.12 : max(0.03, 0.6 * HareRules.hop * seconds)) else { return arrive(i, ground) }
        var ground = ground
        // It goes in between the sticks of it.
        if let trap { ground.obstacles.built.removeAll(where: trap.obstacles.contains) }
        let off = all[i].turn(to: atan2(way.x, way.y), HareRules.wheeling, seconds: seconds)
        // It turns round before it goes anywhere.
        all[i].hurry(to: abs(off) > 0.7 ? 0 : HareRules.hop, seconds: seconds)
        go(i, seconds, ground)
        if all[i].speed > 0.5 * HareRules.hop, simd_distance(all[i].place, was) < 0.3 * all[i].speed * seconds { goAside(i, from: way, ground) }
    }

    /// Something stands in its way there. It does without that spot, and goes a few steps to one side, so that it gets past.
    private mutating func goAside(_ i: Int, from way: SIMD2<Double>, _ ground: DeerGround) {
        let place = all[i].place, ahead = atan2(way.x, way.y), far = 1.4
        guard let off = [0.7, 1.1, 1.5, 2.0].flatMap({ [$0, -$0] }).first(where: { ground.room(from: place, along: ahead + $0, upTo: far) == far }) else {
            minds[i].bait = nil
            return arrive(i, ground)
        }
        all[i].doing = .hops(place + SIMD2(sin(ahead + off), cos(ahead + off)) * far)
    }

    /// On its way home it goes on after a bite.
    private mutating func arrive(_ i: Int, _ ground: DeerGround) {
        if let trap = minds[i].bait { return goOn(i, into: trap, ground) }
        all[i].doing = minds[i].trail.isEmpty ? .nibbles(span(HareRules.eating, i)) : .nibbles(minds[i].random.nextDouble() < 0.25 ? span(HareRules.eating, i) / 2 : 0)
    }
    /// Metres from one spot of its trail to the next.
    private static let apart = 3.0

    /// For its life: straight on for a moment, a sharp turn, and straight on again.
    private mutating func run(_ i: Int, _ seconds: Double, _ ground: DeerGround) {
        let was = all[i].place
        remember(i)
        minds[i].turn -= seconds
        if minds[i].turn <= 0 || ground.room(from: was, along: minds[i].way, upTo: 2.8) < 2.8 {
            minds[i].way = course(i, ground)
            minds[i].turn = span(HareRules.straight, i)
        }
        let off = all[i].turn(to: minds[i].way, HareRules.turning, seconds: seconds)
        all[i].hurry(to: abs(off) > 1.4 ? HareRules.run / 3 : HareRules.run, seconds: seconds)
        go(i, seconds, ground)
        // Whether it has got anywhere or not. Or one that has something on all sides would run for good.
        minds[i].left -= all[i].speed * seconds
    }

    /// Which way it goes on: as far to one side of straight away as the last time to the other. If there is something there, whichever way it gets farthest.
    private mutating func course(_ i: Int, _ ground: DeerGround) -> Double {
        let place = all[i].place, scare = minds[i].scare ?? place - all[i].ahead, from = place - scare, away = from == .zero ? all[i].heading : atan2(from.x, from.y)
        minds[i].side = -minds[i].side
        let side = minds[i].side, wanted = side * span(HareRules.turns, i) / 2, far = 8.0
        let others: [Double] = [0.9, 1.3, 1.7, 2.1, 2.5, 2.8, .pi].flatMap { [$0 * side, -$0 * side] }
        let bar = DeerGround.Bar(at: scare, reach: 1.5)
        // At the edge of a cliff nearly every way is too steep. It gets away from there first.
        if !ground.canStand(place), let way = ground.wayOut(from: place, past: [bar]) { return way }
        // In a bow round whoever is there. If they have it in a corner, right past their feet.
        for bars in [[bar], []] {
            var best: (way: Double, worth: Double)?
            for off in [wanted, -wanted, 0] + others {
                let room = ground.room(from: place, along: away + off, upTo: far, past: bars), worth = room - 1.5 * abs(off)
                if room >= far { return away + off }
                // Not even one leap is no way.
                if room > 0.6, worth > best?.worth ?? -.infinity { best = (away + off, worth) }
            }
            if let best { return best.way }
        }
        return away
    }

    /// So that it finds home again. Where it has been before it need not go round again.
    private mutating func remember(_ i: Int) {
        let place = all[i].place
        guard minds[i].trail.last.map({ simd_distance($0, place) > Self.apart }) ?? true else { return }
        if let before = minds[i].trail.firstIndex(where: { simd_distance($0, place) < Self.apart }) { minds[i].trail.removeSubrange((before + 1)...) } else { minds[i].trail.append(place) }
    }

    // MARK: - What it does when nobody is about

    private mutating func think(_ i: Int, _ somebody: SIMD2<Double>?, _ due: [Trap], _ ground: DeerGround) {
        let place = all[i].place
        // It has had its bite.
        if let trap = minds[i].bait { return shut(trap, over: i) }
        if let next = minds[i].trail.popLast() {
            if isWilder(next, than: place, ground) { return all[i].doing = .hops(next) }
            minds[i].trail = []
        }
        // It has not found its way back, or somebody lives there by now. It stays round here, until nobody can see that it is at home again.
        if simd_distance(place, minds[i].middle) > HareRules.roams + 1 { (minds[i].middle, minds[i].isAway) = (place, true) }
        if minds[i].isAway, isUnseen(place, by: somebody), isUnseen(homes[i], by: somebody) { return come(i, ground) }
        if let trap = due.first(where: { isDrawn(i, to: $0, past: somebody) }) {
            (minds[i].bait, minds[i].tries) = (trap, 8)
            return goOn(i, into: trap, ground)
        }
        let dice = minds[i].random.nextDouble()
        if dice < 0.45, let goal = somewhere(i, ground) {
            all[i].doing = .hops(goal)
        } else if dice < 0.60 {
            listen(i, for: span(HareRules.listening, i))
        } else if dice < 0.85 {
            all[i].doing = .sits(span(HareRules.sitting, i))
        } else {
            all[i].doing = .nibbles(span(HareRules.eating, i))
        }
    }

    /// Other grass near by, with nothing in between and none of the others there. If somebody has come to live beside it, it goes as far as it takes.
    private mutating func somewhere(_ i: Int, _ ground: DeerGround) -> SIMD2<Double>? {
        let place = all[i].place, reach = ground.isWild(place, for: HareRules.shy) ? HareRules.roams : .infinity, others = others(than: i)
        for _ in 0..<12 {
            let way = minds[i].random.nextDouble() * 2 * .pi, far = span(HareRules.stretch, i), goal = place + SIMD2(sin(way), cos(way)) * far
            if simd_distance(goal, minds[i].middle) < reach, isGood(goal, ground), isWilder(goal, than: place, ground), ground.room(from: place, along: way, upTo: far, past: others) == far { return goal }
        }
        return nil
    }
    /// Whether it is far enough from where people live, or at least farther than it is now.
    private func isWilder(_ goal: SIMD2<Double>, than place: SIMD2<Double>, _ ground: DeerGround) -> Bool { ground.wildness(goal) > min(ground.wildness(place), HareRules.shy) }

    private mutating func span(_ range: ClosedRange<Double>, _ i: Int) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * minds[i].random.nextDouble() }
}
