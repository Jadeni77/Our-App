import Foundation
import simd

/// All the hares there are, and what each of them does from one moment to the next. None of it needs a scene.
///
/// They live in the grass, each of them round its own place. One that somebody comes near to lies down flat, and is off when they come nearer still. **All of them are
/// there every morning**, whoever has taken one the day before.
struct Hares: Sendable {
    private(set) var all: [Hare] = []
    let homes: [SIMD2<Double>]
    private var minds: [Mind] = []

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
        /// Metres from its home that it goes today: farther than usual if somebody lives there and it had to find grass somewhere else.
        var reach = 0.0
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

    /// It is at home, and has been for a while.
    private mutating func come(_ i: Int, _ ground: DeerGround) {
        (all[i].place, all[i].heading, all[i].speed) = (spot(for: i, on: ground) ?? homes[i], minds[i].random.nextDouble() * 2 * .pi, 0)
        all[i].doing = .nibbles(span(HareRules.eating, i))
        (minds[i].scare, minds[i].trail) = (nil, [])
        minds[i].reach = max(HareRules.roams, simd_distance(all[i].place, homes[i]))
    }

    /// Grass round its place. If somebody lives there it is some way off.
    private mutating func spot(for i: Int, on ground: DeerGround) -> SIMD2<Double>? {
        for wide in [1.0, 2, 4, 6].map({ $0 * HareRules.roams }) {
            for _ in 0..<60 {
                let way = minds[i].random.nextDouble() * 2 * .pi, spot = homes[i] + SIMD2(sin(way), cos(way)) * (wide * minds[i].random.nextDouble().squareRoot())
                if isGood(spot, ground) { return spot }
            }
        }
        return nil
    }
    private func isGood(_ spot: SIMD2<Double>, _ ground: DeerGround) -> Bool {
        ground.isDry(spot) && ground.isGrass(spot) && ground.canStand(spot, steepest: 0.45) && ground.isClear(spot, 0.4) && ground.isWild(spot, for: HareRules.shy)
    }

    // MARK: - Somebody hunts them

    /// Something comes down there.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) {
        for i in all.indices where simd_distance(all[i].place, place) < HareRules.shock(of: racket) {
            switch all[i].doing {
            case .sits, .nibbles, .listens, .hops, .lies: flee(i, from: place)
            case .flees, .falls, .isGone: break
            }
        }
    }

    /// A spear has hit that one.
    mutating func strike(_ id: Int) { all[id].doing = .falls(0) }

    /// The nearest one that lies there and that somebody who stands there can get hold of.
    func nearest(to place: SIMD2<Double>, where isMeant: (Int) -> Bool = { _ in true }) -> Hare? {
        all.filter { $0.isDown && isMeant($0.id) && simd_distance($0.place, place) <= ProximityRules.reachDistance }
            .min { simd_distance($0.place, place) < simd_distance($1.place, place) }
    }

    /// Somebody has it now. There is one again a day later.
    mutating func take(_ id: Int) { all[id].doing = .isGone(SessionClock.dayLength) }

    // MARK: - One moment

    /// - Parameter somebody: `nil` if there is nobody whom they could notice.
    mutating func step(_ seconds: Double, near somebody: Wildlife.Somebody?, on ground: DeerGround) {
        for i in all.indices {
            minds[i].calm += seconds
            if let somebody { notice(i, somebody) }
            live(i, somebody?.place, seconds, ground)
        }
    }

    private mutating func notice(_ i: Int, _ somebody: Wildlife.Somebody) {
        let away = simd_distance(somebody.place, all[i].place)
        switch all[i].doing {
        case .falls, .isGone: return
        case .flees:
            if away < HareRules.safe { minds[i].scare = somebody.place }
        case .sits, .nibbles, .listens, .hops, .lies:
            guard away < HareRules.ears(speed: somebody.speed) else { return }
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

    private mutating func live(_ i: Int, _ somebody: SIMD2<Double>?, _ seconds: Double, _ ground: DeerGround) {
        switch all[i].doing {
        case .sits(let left):
            stop(i, seconds, ground)
            all[i].doing = .sits(left - seconds)
            if left <= seconds { think(i, ground) }
        case .nibbles(let left):
            stop(i, seconds, ground)
            all[i].doing = .nibbles(left - seconds)
            if left <= seconds { think(i, ground) }
        case .listens(let long):
            stop(i, seconds, ground)
            if let scare = minds[i].scare { face(i, scare, seconds) }
            all[i].doing = .listens(long + seconds)
            guard minds[i].calm > minds[i].long else { return }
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
        case .isGone(let left):
            all[i].doing = .isGone(max(left - seconds, 0))
            if left <= seconds, somebody.map({ simd_distance($0, homes[i]) > HareRules.unseen }) ?? true { come(i, ground) }
        }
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
        let way = goal - all[i].place, far = simd_length(way), was = all[i].place
        guard far > 0.12 else { return arrive(i) }
        let off = all[i].turn(to: atan2(way.x, way.y), HareRules.wheeling, seconds: seconds)
        // It turns round before it goes anywhere.
        all[i].hurry(to: abs(off) > 0.7 ? 0 : HareRules.hop, seconds: seconds)
        go(i, seconds, ground)
        // Something has come to stand there since. It does without that spot.
        if all[i].speed > 0.5 * HareRules.hop, simd_distance(all[i].place, was) < 0.3 * all[i].speed * seconds { arrive(i) }
    }

    /// On its way home it goes on after a bite.
    private mutating func arrive(_ i: Int) {
        _ = minds[i].trail.popLast()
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
        minds[i].left -= simd_distance(all[i].place, was)
    }

    /// Which way it goes on: as far to one side of straight away as the last time to the other. If there is something there, whichever way it gets farthest.
    private mutating func course(_ i: Int, _ ground: DeerGround) -> Double {
        let place = all[i].place, scare = minds[i].scare ?? place - all[i].ahead, from = place - scare, away = from == .zero ? all[i].heading : atan2(from.x, from.y)
        minds[i].side = -minds[i].side
        let wanted = minds[i].side * span(HareRules.turns, i) / 2, bar = DeerGround.Bar(at: scare, reach: 1.5), far = 8.0
        var best = (way: away + wanted, worth: -Double.infinity)
        let side = minds[i].side, others: [Double] = [0.9, 1.3, 1.7, 2.1, 2.6].flatMap { [$0 * side, -$0 * side] }
        for off in [wanted, -wanted, 0] + others {
            let room = ground.room(from: place, along: away + off, upTo: far, past: [bar])
            if room >= far { return away + off }
            let worth = room - 1.5 * abs(off)
            if worth > best.worth { best = (away + off, worth) }
        }
        return best.way
    }

    /// So that it finds home again. Where it has been before it need not go round again.
    private mutating func remember(_ i: Int) {
        let place = all[i].place
        guard minds[i].trail.last.map({ simd_distance($0, place) > Self.apart }) ?? true else { return }
        if let before = minds[i].trail.firstIndex(where: { simd_distance($0, place) < Self.apart }) { minds[i].trail.removeSubrange((before + 1)...) } else { minds[i].trail.append(place) }
    }

    // MARK: - What it does when nobody is about

    private mutating func think(_ i: Int, _ ground: DeerGround) {
        if let next = minds[i].trail.last { return all[i].doing = .hops(next) }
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

    /// Other grass near by, with nothing in between. One that is farther from home than it goes never gets any farther.
    private mutating func somewhere(_ i: Int, _ ground: DeerGround) -> SIMD2<Double>? {
        let reach = max(minds[i].reach, simd_distance(all[i].place, homes[i]))
        for _ in 0..<12 {
            let way = minds[i].random.nextDouble() * 2 * .pi, far = span(HareRules.stretch, i), goal = all[i].place + SIMD2(sin(way), cos(way)) * far
            if simd_distance(goal, homes[i]) < reach, isGood(goal, ground), ground.room(from: all[i].place, along: way, upTo: far) == far { return goal }
        }
        return nil
    }

    private mutating func span(_ range: ClosedRange<Double>, _ i: Int) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * minds[i].random.nextDouble() }
}
