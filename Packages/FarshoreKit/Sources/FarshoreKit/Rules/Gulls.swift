import Foundation
import simd

/// All the gulls there are, and what each of them does from one moment to the next.
///
/// It is to them what `Wildlife` is to the deer: none of it needs a scene.
struct Gulls: Sendable {
    private(set) var all: [Gull] = []
    let flocks: [Flock]
    private var minds: [Mind] = []
    private var plans: [Plan] = []

    /// What one of them has in mind, besides what can be seen.
    private struct Mind: Sendable {
        var random: SeededRandom
        /// How soon it notices somebody, against the others: 1 is as soon as the rules have it.
        let nerves: Double
        /// How far from straight into the wind it stands, in radians.
        let stance: Double
        var isTurning = false
        /// Seconds until it thinks of something else.
        var again: Double
        /// Seconds until it is off because another one is.
        var alarm: Double?
        /// Which way leads out to sea from where it stood.
        var out = 0.0
        /// The circle that it flies: how wide, and metres above the sea.
        var radius = 18.0, level: Double
        var isBeating = false
        /// Seconds until it means to come down, and where that will be.
        var left = 0.0, spot: SIMD2<Double>?
    }

    /// What all of a flock are about.
    private struct Plan: Sendable {
        var random: SeededRandom
        /// Which of their places they are at, or on their way to.
        var place: Int
        /// Which way round they fly: 1 is to the left.
        var side: Double
        /// Where something was that has just frightened them.
        var scare: SIMD2<Double>?
        /// Seconds until one of them calls, until another one answers it, and until one flies a round because it likes to.
        var call: Double, answer: Double? = nil, outing: Double
    }

    init(_ flocks: [Flock], day: Int, hour: Double, on shore: Shore) {
        self.flocks = flocks
        settle(day: day, hour: hour, on: shore)
    }

    // MARK: - Another day

    /// They are where they are at that hour, and nothing has happened yet.
    mutating func settle(day: Int, hour: Double, on shore: Shore) {
        (all, minds, plans) = ([], [], [])
        for (n, flock) in flocks.enumerated() {
            var random = Self.dice(0x6011, n, day)
            let wild = flock.places.indices.filter { shore.isWild(flock.places[$0].sand) }, places = wild.isEmpty ? Array(flock.places.indices) : wild
            let place = places[Int(random.nextDouble() * Double(places.count))], side = random.nextDouble() < 0.5 ? 1.0 : -1
            let call = 6 + 40 * random.nextDouble(), outing = 6 + 12 * random.nextDouble()
            plans.append(Plan(random: random, place: place, side: side, call: call, outing: outing))
            for k in 0..<flock.many {
                let id = all.count
                var random = Self.dice(0x9A75, id, day)
                let stance = 0.7 * (2 * random.nextDouble() - 1), nerves = 0.85 + 0.3 * random.nextDouble(), again = 1 + 6 * random.nextDouble()
                let level = 7 + 1.9 * Double(k) + 0.6 * random.nextDouble(), sand = flock.places[place].sand
                minds.append(Mind(random: random, nerves: nerves, stance: stance, again: again, level: level))
                all.append(Gull(id: id, flock: n, place: sand, height: 0, heading: Self.windward + stance))
                all[id].place = spot(for: id, near: sand, on: shore) ?? sand
                all[id].height = shore.ground(all[id].place)
            }
            // One of them is up already, somewhere on its round.
            if Self.isDay(hour), flock.many > 1 { put(all.count - 1, on: flock.places[place], shore) }
        }
    }

    /// The first few numbers of two seeds that are alike are alike as well.
    private static func dice(_ kind: UInt64, _ n: Int, _ day: Int) -> SeededRandom {
        var random = SeededRandom(seed: kind &+ UInt64(n) &* 7_919 &+ UInt64(max(day, 0)) &* 104_729)
        for _ in 0..<8 { _ = random.next() }
        return random
    }

    private mutating func put(_ i: Int, on place: Flock.Place, _ shore: Shore) {
        let side = plans[all[i].flock].side, way = minds[i].random.nextDouble() * 2 * .pi
        minds[i].radius = 14 + 8 * minds[i].random.nextDouble()
        minds[i].left = 8 + 40 * minds[i].random.nextDouble()
        all[i].place = place.sea + SIMD2(sin(way), cos(way)) * minds[i].radius
        (all[i].height, all[i].heading, all[i].speed, all[i].doing) = (shore.sea + minds[i].level, way + side * .pi / 2, GullRules.cruise, .flies(30))
    }

    /// Straight into the wind.
    private static let windward = atan2(-Breeze.way.x, -Breeze.way.y)
    private static func isDay(_ hour: Double) -> Bool { SoundMix.day(hour) > 0.5 }
    /// Metres round the middle of a place that all of them stand within.
    private static let wide = 3.6

    /// Sand somewhere round there, with room on it for one more.
    /// - Parameter isRight: what else it has to be.
    private mutating func spot(for i: Int, near middle: SIMD2<Double>, on shore: Shore, where isRight: (SIMD2<Double>) -> Bool = { _ in true }) -> SIMD2<Double>? {
        let others = all.indices.filter { $0 != i }.flatMap(taken)
        for _ in 0..<40 {
            let way = minds[i].random.nextDouble() * 2 * .pi, spot = middle + SIMD2(sin(way), cos(way)) * (Self.wide * minds[i].random.nextDouble().squareRoot())
            if shore.isSand(spot), isRight(spot), others.allSatisfy({ simd_distance($0, spot) > GullRules.apart }) { return spot }
        }
        return nil
    }

    /// The sand that one of them takes up, now and in a moment: all of the way that it walks, and where it comes down with the last few metres before that,
    /// where it is low.
    private func taken(by i: Int) -> [SIMD2<Double>] {
        let from: SIMD2<Double>, to: SIMD2<Double>
        switch all[i].doing {
        case .walks(let goal): (from, to) = (all[i].place, goal)
        case .flies: return [minds[i].spot].compactMap { $0 }
        case .lands(let descent):
            to = SIMD2(descent.to.x, descent.to.z)
            let way = all[i].place - to
            from = to + way * min(Self.low / max(simd_length(way), 1e-6), 1)
        default: return [all[i].place]
        }
        return (0...6).map { from + (to - from) * Double($0) / 6 }
    }
    /// Metres before its feet are on the sand: so low that it would brush against one that stands there.
    private static let low = 4.0

    /// Whether nothing on the way from there to there is taken by another one.
    private func isFree(_ i: Int, from: SIMD2<Double>, to goal: SIMD2<Double>) -> Bool {
        let way = goal - from, long = max(simd_length_squared(way), 1e-9)
        return all.indices.allSatisfy { k in
            k == i || taken(by: k).allSatisfy { other in
                let along = min(max(simd_dot(other - from, way) / long, 0), 1)
                return simd_distance(from + way * along, other) > GullRules.passing
            }
        }
    }

    // MARK: - One moment

    /// - Parameter somebody: `nil` if there is nobody whom they could notice.
    /// - Returns: what there is to hear of them, and where.
    @discardableResult
    mutating func step(_ seconds: Double, hour: Double, near somebody: Wildlife.Somebody?, on shore: Shore) -> [(what: Noise, at: SIMD2<Double>)] {
        let isDay = Self.isDay(hour)
        var noises: [(what: Noise, at: SIMD2<Double>)] = []
        for i in all.indices where all[i].isStanding { notice(i, somebody, seconds, shore) }
        for n in flocks.indices {
            if let scare = plans[n].scare { move(n, from: scare, shore) }
            plans[n].scare = nil
            guard isDay else { continue }
            if let caller = call(n, seconds) { noises.append((.gull, all[caller].place)) }
            goOut(n, seconds)
        }
        for i in all.indices {
            if live(i, seconds, isDay, somebody, shore) { noises.append((.wings, all[i].place)) }
        }
        makeRoom(seconds)
        return noises
    }

    /// Something that everybody hears, or sees.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) { startle(within: GullRules.reach(of: racket), of: place) }

    /// All that stand within so many metres of there are off, and the rest of their flock with them.
    mutating func startle(within far: Double, of place: SIMD2<Double>) {
        for n in flocks.indices {
            let near = all.indices.filter { all[$0].flock == n && all[$0].isStanding && simd_distance(all[$0].place, place) < far }
            guard let first = near.min(by: { simd_distance(all[$0].place, place) < simd_distance(all[$1].place, place) }) else { continue }
            startle(first, by: place)
        }
    }

    // MARK: - What they notice

    private mutating func notice(_ i: Int, _ somebody: Wildlife.Somebody?, _ seconds: Double, _ shore: Shore) {
        if let alarm = minds[i].alarm {
            minds[i].alarm = alarm - seconds
            if alarm <= seconds { return spring(i) }
        }
        let place = all[i].place, away = somebody.map { simd_distance($0.place, place) } ?? .infinity, reach = GullRules.reach(speed: somebody?.speed ?? 0)
        let looks = reach.looks * minds[i].nerves, flies = reach.flies * minds[i].nerves
        if let somebody, away < flies { return startle(i, by: somebody.place) }
        switch all[i].doing {
        case .looks(let long):
            if away < looks { all[i].minds = somebody?.place }
            if away > looks * 1.2, long > 1.5 {
                (all[i].doing, all[i].minds, minds[i].again) = (.stands, nil, 1 + 2 * minds[i].random.nextDouble())
            } else if long > 1.3, let somebody, away < (looks + flies) / 2 {
                // It would rather walk than fly.
                all[i].doing = .walks(place + (place - somebody.place) / max(away, 0.1) * 1.6)
            }
        case .walks where all[i].minds != nil: break
        default:
            guard away < looks, let somebody else { return }
            (all[i].doing, all[i].minds) = (.looks(0), somebody.place)
        }
    }

    /// It is off, and so are the others of its flock, the nearer ones first.
    private mutating func startle(_ i: Int, by place: SIMD2<Double>) {
        let n = all[i].flock, first = all[i].place
        for k in all.indices where all[k].flock == n && all[k].isStanding {
            all[k].minds = place
            guard k != i else { continue }
            minds[k].alarm = min(minds[k].alarm ?? 1, 0.08 + min(0.06 * simd_distance(all[k].place, first), 0.3) + 0.17 * minds[k].random.nextDouble())
        }
        // And one that is just coming down to them.
        for k in all.indices where all[k].flock == n {
            if case .lands(let descent) = all[k].doing, descent.left > Self.late { turnBack(k, from: place) }
        }
        plans[n].scare = place
        // Up there they complain about it.
        plans[n].call = 1.6 + 2.5 * plans[n].random.nextDouble()
        spring(i)
    }

    /// Where a flock settles after that: the nearest of its places that is far enough from there.
    private mutating func move(_ n: Int, from scare: SIMD2<Double>, _ shore: Shore) {
        let places = flocks[n].places, here = places[plans[n].place].sand
        let free = places.indices.filter { simd_distance(places[$0].sand, scare) > GullRules.far && shore.isWild(places[$0].sand) }
        let nearest = free.min { simd_distance(places[$0].sand, here) < simd_distance(places[$1].sand, here) }
        plans[n].place = nearest ?? places.indices.max { simd_distance(places[$0].sand, scare) < simd_distance(places[$1].sand, scare) } ?? 0
    }

    // MARK: - What a flock does

    /// - Returns: which of them has just begun to call.
    private mutating func call(_ n: Int, _ seconds: Double) -> Int? {
        plans[n].call -= seconds
        var isDue = plans[n].call <= 0
        if isDue {
            plans[n].call = 26 + 54 * plans[n].random.nextDouble()
            plans[n].answer = plans[n].random.nextDouble() < 0.35 ? 1.5 + 2 * plans[n].random.nextDouble() : nil
        } else if let answer = plans[n].answer {
            plans[n].answer = answer > seconds ? answer - seconds : nil
            isDue = answer <= seconds
        }
        guard isDue else { return nil }
        let able = all.indices.filter { i in
            guard all[i].flock == n else { return false }
            switch all[i].doing {
            case .stands: return true
            case .flies(let long): return long > 1
            default: return false
            }
        }
        guard !able.isEmpty else { return nil }
        let caller = able[Int(plans[n].random.nextDouble() * Double(able.count))]
        if !all[caller].isAloft { all[caller].doing = .calls(0) }
        return caller
    }

    /// Now and then one of them flies a round for no reason, if none of them is up.
    private mutating func goOut(_ n: Int, _ seconds: Double) {
        let members = all.indices.filter { all[$0].flock == n }
        guard !members.contains(where: { !all[$0].isStanding }) else { return }
        plans[n].outing -= seconds
        let able = members.filter { if case .stands = all[$0].doing { true } else { false } }
        guard plans[n].outing <= 0, !able.isEmpty else { return }
        plans[n].outing = 4 + 14 * plans[n].random.nextDouble()
        spring(able[Int(plans[n].random.nextDouble() * Double(able.count))])
    }

    // MARK: - What each of them does

    /// - Returns: whether it has just left the ground.
    private mutating func live(_ i: Int, _ seconds: Double, _ isDay: Bool, _ somebody: Wildlife.Somebody?, _ shore: Shore) -> Bool {
        switch all[i].doing {
        case .stands: stand(i, seconds, isDay, shore)
        case .walks(let goal): walk(i, to: goal, seconds, shore)
        case .pecks(let long): all[i].doing = long + seconds < GullRules.pecking ? .pecks(long + seconds) : .stands
        case .calls(let long): all[i].doing = long + seconds < GullRules.calling ? .calls(long + seconds) : .stands
        case .looks(let long): all[i].doing = .looks(long + seconds)
        case .springs(let long):
            turn(i, toward: course(i, 0), 8, seconds)
            all[i].doing = .springs(long + seconds)
            guard long + seconds >= GullRules.springing else { return false }
            (all[i].doing, all[i].speed, all[i].climb, all[i].beats) = (.flies(0), 1.6, 2.4, 1)
            all[i].height = shore.ground(all[i].place) + GullRules.leap
            return true
        case .flies(let long): fly(i, long, seconds, isDay, somebody, shore)
        case .lands(let descent): land(i, descent, seconds, somebody, shore)
        case .folds(let long):
            all[i].speed = max(all[i].speed - 4.5 * seconds, 0)
            all[i].place += SIMD2(sin(all[i].heading), cos(all[i].heading)) * all[i].speed * seconds
            all[i].height = shore.ground(all[i].place)
            all[i].doing = .folds(long + seconds)
            guard long + seconds >= GullRules.settling else { return false }
            (all[i].doing, all[i].speed, minds[i].spot, minds[i].again) = (.stands, 0, nil, 1.5 + 3 * minds[i].random.nextDouble())
        }
        return false
    }

    private mutating func turn(_ i: Int, toward heading: Double, _ most: Double, _ seconds: Double) {
        let off = (heading - all[i].heading).remainder(dividingBy: 2 * .pi)
        all[i].heading += min(max(off * 6 * seconds, -most * seconds), most * seconds)
    }

    /// It comes round into the wind, and thinks of something to do.
    private mutating func stand(_ i: Int, _ seconds: Double, _ isDay: Bool, _ shore: Shore) {
        all[i].speed = 0
        let windward = Self.windward + minds[i].stance, off = (windward - all[i].heading).remainder(dividingBy: 2 * .pi)
        // It does not mind a little, and once it turns it turns all the way.
        if abs(off) > 0.5 { minds[i].isTurning = true } else if abs(off) < 0.06 { minds[i].isTurning = false }
        if minds[i].isTurning { turn(i, toward: windward, 1.4, seconds) }
        minds[i].again -= seconds
        guard minds[i].again <= 0, isDay else { return }
        minds[i].again = 2 + 6 * minds[i].random.nextDouble()
        let dice = minds[i].random.nextDouble(), home = flocks[all[i].flock].places[plans[all[i].flock].place].sand
        if dice < 0.35 {
            guard let goal = spot(for: i, near: home, on: shore), simd_distance(goal, all[i].place) < 3, isFree(i, from: all[i].place, to: goal) else { return }
            all[i].doing = .walks(goal)
        } else if dice < 0.65 {
            all[i].doing = .pecks(0)
        }
    }

    private mutating func walk(_ i: Int, to goal: SIMD2<Double>, _ seconds: Double, _ shore: Shore) {
        let way = goal - all[i].place, far = simd_length(way), course = atan2(way.x, way.y), off = (course - all[i].heading).remainder(dividingBy: 2 * .pi)
        let isHurried = all[i].minds != nil, ahead = SIMD2(sin(all[i].heading), cos(all[i].heading)), next = all[i].place + ahead * 0.3
        let isBlocked = !shore.isSand(next) || all.contains { $0.id != all[i].id && !$0.isAloft && simd_distance($0.place, next) < 0.55 && simd_dot($0.place - all[i].place, ahead) > 0 }
        guard far > 0.06, !isBlocked || abs(off) > 0.3 else {
            (all[i].speed, all[i].doing) = (0, isHurried ? .looks(0) : .stands)
            return
        }
        turn(i, toward: course, 3.2, seconds)
        // It turns to where it wants to go before it goes, and does not run past it.
        let pace = abs(off) > 0.5 ? 0 : min(isHurried ? GullRules.hurry : GullRules.walk, 0.1 + 2 * far)
        all[i].speed += min(max(pace - all[i].speed, -2.5 * seconds), 2.5 * seconds)
        all[i].place += SIMD2(sin(all[i].heading), cos(all[i].heading)) * all[i].speed * seconds
        all[i].height = shore.ground(all[i].place)
    }

    // MARK: - On the wing

    private mutating func spring(_ i: Int) {
        plan(i, for: all[i].minds == nil ? 20...60 : 10...25)
        (all[i].doing, all[i].speed, minds[i].alarm) = (.springs(0), 0, nil)
    }

    /// So many seconds up there, on another circle than the last time.
    private mutating func plan(_ i: Int, for long: ClosedRange<Double>) {
        // Out to sea from the place that it is at, which may not be the one that they go to.
        let place = all[i].place, places = flocks[all[i].flock].places
        let nearest = places.min { simd_distance($0.sand, place) < simd_distance($1.sand, place) } ?? places[0], way = nearest.sea - place
        (minds[i].out, minds[i].spot) = (atan2(way.x, way.y), nil)
        minds[i].radius = 14 + 8 * minds[i].random.nextDouble()
        minds[i].left = long.lowerBound + (long.upperBound - long.lowerBound) * minds[i].random.nextDouble()
    }

    /// Which way it wants to go, so many seconds after its feet have left the ground: out over the sea first, and then round and round.
    private func course(_ i: Int, _ long: Double) -> Double {
        let one = all[i], plan = plans[one.flock], off = one.place - flocks[one.flock].places[plan.place].sea, radius = minds[i].radius
        guard long < 2.4 else { return atan2(off.x, off.y) + plan.side * (.pi / 2 + atan(2.5 * (simd_length(off) - radius) / radius)) }
        guard let scare = one.minds else { return minds[i].out }
        // Not back over the land, wherever somebody comes from: there are trees.
        let away = atan2(one.place.x - scare.x, one.place.y - scare.y), aside = (away - minds[i].out).remainder(dividingBy: 2 * .pi)
        return minds[i].out + min(max(aside, -0.8), 0.8)
    }

    private mutating func fly(_ i: Int, _ long: Double, _ seconds: Double, _ isDay: Bool, _ somebody: Wildlife.Somebody?, _ shore: Shore) {
        minds[i].left = isDay ? minds[i].left - seconds : min(minds[i].left - seconds, 0)
        minds[i].again -= seconds
        if minds[i].again <= 0 {
            minds[i].isBeating.toggle()
            minds[i].again = minds[i].isBeating ? 1 + 1.4 * minds[i].random.nextDouble() : 2 + 4 * minds[i].random.nextDouble()
        }
        // Lower, but still one above the other, once it means to come down.
        let isComing = minds[i].left <= 0 && long > 6, level = shore.sea + (isComing ? 4.6 + 0.35 * (minds[i].level - 7) : minds[i].level)
        let course = course(i, long), off = (course - all[i].heading).remainder(dividingBy: 2 * .pi)
        // It is slow for as long as it has to turn round: the faster it is, the wider it goes, and behind the beach there are trees.
        let pace = abs(off) > 1 ? GullRules.turning : all[i].minds == nil ? GullRules.cruise : GullRules.flight
        all[i].fly(course, to: level, at: pace, up: long < 1.5 ? 3.4 : 2.2, seconds: seconds, isBeating: minds[i].isBeating)
        all[i].doing = .flies(long + seconds)
        // It has got over it.
        if long > 8 { all[i].minds = nil }
        if isComing { comeDown(i, somebody, shore) }
    }

    /// They keep out of each other's way up there: a little to the side, and in good time.
    private mutating func makeRoom(_ seconds: Double) {
        let aloft = all.indices.filter { all[$0].isAloft }, spots = all.map { SIMD3($0.place.x, $0.height, $0.place.y) }
        for i in aloft {
            guard case .flies = all[i].doing else { continue }
            var aside = SIMD3<Double>.zero
            for k in aloft where k != i {
                let off = spots[i] - spots[k], far = max(simd_length(off), 1e-6)
                if far < Self.clear { aside += off / far * (1 - far / Self.clear) }
            }
            all[i].place += SIMD2(aside.x, aside.z) * 1.6 * seconds
            all[i].height += aside.y * 1.6 * seconds
        }
    }
    /// Metres from the middle of one to the middle of another one: with open wings each is a metre and a half wide.
    private static let clear = 3.0

    /// Once in every round it flies straight toward where it is going to stand. That is when it goes there.
    private mutating func comeDown(_ i: Int, _ somebody: Wildlife.Somebody?, _ shore: Shore) {
        let n = all[i].flock, sand = flocks[n].places[plans[n].place].sand
        // Whoever walks may be there before it is, and it keeps farther from them than from whoever stands still.
        let room = somebody.map { GullRules.reach(speed: $0.speed).flies + 4 + 8 * $0.speed } ?? 0
        let isQuiet = { (spot: SIMD2<Double>) in somebody.map { simd_distance($0.place, spot) > room } ?? true }
        if let spot = minds[i].spot, !isQuiet(spot) { minds[i].spot = nil }
        guard let spot = minds[i].spot ?? spot(for: i, near: sand, on: shore, where: isQuiet) else {
            minds[i].left = 1
            // It waits up there for as long as others of them stand there. If none does they all go somewhere else.
            let isDeserted = !all.contains { $0.flock == n && !$0.isAloft && simd_distance($0.place, sand) < Self.wide + 2 }
            if let somebody, !isQuiet(sand), isDeserted { move(n, from: somebody.place, shore) }
            return
        }
        minds[i].spot = spot
        let way = spot - all[i].place, far = simd_length(way), off = (atan2(way.x, way.y) - all[i].heading).remainder(dividingBy: 2 * .pi), foot = shore.ground(spot)
        guard abs(off) < 0.08, all[i].height - foot < far * 0.32 else { return }
        // One after the other, and the lowest one first: no one comes down through the others.
        let isItsTurn = all.indices.allSatisfy { k in
            guard k != i, all[k].flock == n else { return true }
            switch all[k].doing {
            case .lands: return false
            case .flies: return minds[k].left > 0 || all[k].height > all[i].height
            default: return true
            }
        }
        guard isItsTurn, isFree(i, from: spot - way * min(Self.low / max(far, 1e-6), 1), to: spot) else { return minds[i].spot = nil }
        all[i].doing = .lands(Gull.Descent(of: all[i], to: SIMD3(spot.x, foot + GullRules.touch, spot.y)))
    }

    /// Metres before it is down from where it does not turn back any more.
    private static let late = 2.0

    /// It was about to be down, and goes up again as from the ground.
    private mutating func turnBack(_ i: Int, from place: SIMD2<Double>) {
        (all[i].doing, all[i].minds) = (.flies(0.4), place)
        plan(i, for: 8...15)
    }

    private mutating func land(_ i: Int, _ descent: Gull.Descent, _ seconds: Double, _ somebody: Wildlife.Somebody?, _ shore: Shore) {
        if let somebody, descent.left > Self.late, simd_distance(somebody.place, SIMD2(descent.to.x, descent.to.z)) < GullRules.reach(speed: somebody.speed).flies + 3 {
            return turnBack(i, from: somebody.place)
        }
        all[i].land(descent, seconds: seconds)
        guard case .lands(let now) = all[i].doing, now.left <= 0 else { return }
        (all[i].doing, all[i].climb, all[i].bank, all[i].beats) = (.folds(0), 0, 0, 0)
        all[i].height = shore.ground(all[i].place)
    }
}
