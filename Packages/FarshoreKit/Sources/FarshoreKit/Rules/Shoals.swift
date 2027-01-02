import Foundation
import simd

/// All the fish round the island, and what each of them does from one moment to the next. None of it needs a scene.
///
/// They live in schools, in water that is so shallow that they can be seen from the beach. **Each of them is there every morning**, whoever has caught it the day
/// before.
struct Shoals: Sendable {
    /// Those that live somewhere, one school after the other. The one after the last of them lives nowhere: it only comes by.
    private(set) var all: [Fish] = []
    let homes: [SIMD2<Double>]
    private var schools: [School] = [], minds: [Mind] = []
    /// Where one of them has come out of the water in the last step, or gone back into it, and how hard.
    private(set) var splashes: [(at: SIMD2<Double>, hard: Double, isDown: Bool)] = []

    private struct School: Sendable {
        var random: SeededRandom
        /// Where in their way round it they are, and seconds until one of them jumps.
        var clock: Double, leap: Double
        let turns: [Double]
    }
    /// Where in its school one of them swims, how deep, and how it strays from that.
    private struct Mind: Sendable { var off = SIMD2<Double>.zero, under = 0.45, phase = 0.0 }

    init(_ homes: [SIMD2<Double>], day: Int, on shore: Shore) {
        self.homes = homes
        settle(day: day, on: shore)
    }

    /// Another day: all of them are there, and nothing has happened yet.
    mutating func settle(day: Int, on shore: Shore) {
        (all, schools, minds, splashes) = ([], [], [], [])
        for n in homes.indices {
            var random = SeededRandom(seed: 0xF154 &+ UInt64(n) &* 6_007 &+ UInt64(max(day, 0)) &* 130_363)
            for _ in 0..<8 { _ = random.next() }
            func between(_ range: ClosedRange<Double>) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * random.nextDouble() }
            let turns = (0..<4).map { _ in between(0...2 * .pi) }, clock = between(0...100), leap = between(4...FishRules.calm.upperBound)
            var spots: [SIMD2<Double>] = []
            for k in 0..<FishRules.school {
                // Anywhere among the others where there is room.
                var spot = SIMD2(between(-0.9...0.9), between(-0.9...0.9))
                for _ in 0..<60 where spots.contains(where: { simd_distance($0, spot) < FishRules.apart }) { spot = SIMD2(between(-0.9...0.9), between(-0.9...0.9)) }
                spots.append(spot)
                minds.append(Mind(off: spot, under: between(FishRules.under), phase: between(0...2 * .pi)))
                all.append(Fish(id: n * FishRules.school + k, place: homes[n], under: 0.45, heading: 0, beat: between(0...6)))
            }
            schools.append(School(random: random, clock: clock, leap: leap, turns: turns))
            for i in members(n) {
                let there = target(i, shore)
                (all[i].place, all[i].heading, all[i].under) = (there.at, atan2(there.way.x, there.way.y), depth(i, shore))
            }
        }
    }

    private func members(_ n: Int) -> Range<Int> { n * FishRules.school..<(n + 1) * FishRules.school }
    private func lives(_ i: Int) -> Bool { i < homes.count * FishRules.school }

    /// Where the middle of a school is, and how it goes on from there: round and round, and never twice the same way.
    private func middle(_ n: Int, at clock: Double) -> SIMD2<Double> {
        let turns = schools[n].turns, wide = FishRules.wide
        return homes[n] + SIMD2(0.72 * sin(clock * 0.27 + turns[0]) + 0.28 * sin(clock * 0.61 + turns[1]), 0.72 * sin(clock * 0.22 + turns[2]) + 0.28 * sin(clock * 0.53 + turns[3])) * wide
    }

    /// Where one of them would be now if it were with the others, and how fast that goes on.
    private func target(_ i: Int, _ shore: Shore) -> (at: SIMD2<Double>, way: SIMD2<Double>) {
        let n = i / FishRules.school, clock = schools[n].clock, mind = minds[i]
        func there(_ clock: Double) -> SIMD2<Double> {
            let at = middle(n, at: clock) + mind.off + SIMD2(sin(clock * 0.83 + mind.phase), sin(clock * 0.71 + 2 * mind.phase)) * 0.11
            // Not as far as that where the beach begins.
            let dry = min(max((FishRules.shallow + 0.1 - (shore.sea - shore.ground(at))) / 0.5, 0), 1)
            return at + (homes[n] - at) * (0.8 * dry)
        }
        let at = there(clock)
        return (at, (there(clock + 0.25) - at) / 0.25)
    }
    private func depth(_ i: Int, _ shore: Shore) -> Double {
        let under = lives(i) ? minds[i].under + 0.05 * sin(schools[i / FishRules.school].clock * 0.4 + minds[i].phase) : 0.5
        return max(min(under, shore.sea - shore.ground(all[i].place) - FishRules.sand), 0.16)
    }

    // MARK: - Who is where

    /// How many there are within so many metres of that.
    func near(_ place: SIMD2<Double>, within far: Double) -> Int { all.filter { $0.doing != .isGone && simd_distance($0.place, place) < far }.count }

    /// The nearest one that has nothing better to do than to have a look at what hangs there. `nil` if none of them lives near that, or if all of them are off.
    func curious(about hook: SIMD2<Double>) -> Int? {
        all.filter { lives($0.id) && $0.doing == .swims && simd_distance(homes[$0.id / FishRules.school], hook) < FishRules.near && simd_distance($0.place, hook) < FishRules.near }
            .min { simd_distance($0.place, hook) < simd_distance($1.place, hook) }?.id
    }

    /// One that lives nowhere near, out where it is deep. There is only one of that kind at a time, and no other one before the last one is out of sight.
    mutating func stray(to hook: SIMD2<Double>, on shore: Shore) -> Int? {
        let id = homes.count * FishRules.school
        guard all.count <= id || all[id].doing == .isGone, let from = refuge(from: hook, past: nil, shore) else { return nil }
        let one = Fish(id: id, place: from, under: max(shore.sea - shore.ground(from) - FishRules.sand, 0.3), heading: atan2(hook.x - from.x, hook.y - from.y), doing: .hides(0))
        if all.count > id { all[id] = one } else { all.append(one); minds.append(Mind()) }
        return id
    }

    /// It has seen what hangs there.
    mutating func lure(_ id: Int, to hook: SIMD2<Double>, under: Double) { all[id].doing = .comes(to: hook, under: under) }
    /// And has its mouth in front of it now.
    func isThere(_ id: Int) -> Bool {
        guard case .comes(let hook, let under) = all[id].doing else { return false }
        let way = hook - all[id].place, far = simd_length(way)
        return abs(far - FishRules.nose) < 0.04 && abs(all[id].under - under) < 0.06 && simd_dot(way / far, all[id].ahead) > 0.95
    }

    /// It does not care for that any more, and goes back to the others. If it only came by it is off to where it came from.
    mutating func forget(_ id: Int, on shore: Shore) {
        guard case .comes(let hook, _) = all[id].doing else { return }
        if lives(id) { all[id].doing = .swims } else { flee(id, from: hook, shore) }
    }

    /// It is on the hook, and wherever that is pulled.
    mutating func pull(_ id: Int, to place: SIMD2<Double>, under: Double, heading: Double, pitch: Double, speed: Double, _ seconds: Double) {
        let turn = remainder(heading - all[id].heading, 2 * .pi) / max(seconds, 1e-6)
        (all[id].doing, all[id].place, all[id].under, all[id].heading, all[id].pitch, all[id].speed) = (.isOn, place, under, heading, pitch, speed)
        all[id].row(turn, seconds)
    }

    /// Somebody has it now.
    mutating func take(_ id: Int) { (all[id].doing, all[id].speed) = (.isGone, 0) }

    /// It has had enough of it, or has got away. It is off, and so is whoever is right beside it.
    mutating func lose(_ id: Int, from place: SIMD2<Double>, on shore: Shore) { flee(id, from: place, shore) }

    // MARK: - What frightens them

    /// Something comes down there.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>, on shore: Shore) {
        let far = FishRules.shock(of: racket)
        guard far > 0 else { return }
        for n in homes.indices where members(n).contains(where: { simd_distance(all[$0].place, place) < far }) { scatter(n, from: place, shore) }
    }

    /// A float comes down there, and that is a small thing: those right beside it make room, and go on as before.
    mutating func startle(at place: SIMD2<Double>, on shore: Shore) {
        for i in all.indices where all[i].doing == .swims && simd_distance(all[i].place, place) < FishRules.start {
            let way = all[i].place - place, far = simd_length(way)
            (all[i].doing, all[i].speed) = (.starts(0.55), 2.2)
            all[i].heading = far > 0.02 ? atan2(way.x, way.y) : all[i].heading
        }
    }

    /// One of them has seen it, and all of them go.
    private mutating func scatter(_ n: Int, from place: SIMD2<Double>, _ shore: Shore) {
        for i in members(n) {
            switch all[i].doing {
            case .swims, .starts, .comes: flee(i, from: place, shore)
            case .leaps, .flees, .hides, .isOn, .isGone: break
            }
        }
    }

    private mutating func flee(_ i: Int, from place: SIMD2<Double>, _ shore: Shore) {
        let away = all[i].place - place, far = simd_length(away)
        var goal = refuge(from: all[i].place, past: place, shore) ?? all[i].place + (far > 0.02 ? away / far : all[i].ahead) * 5
        // Not all of them to the same spot.
        if lives(i) { goal += minds[i].off * 1.1 }
        all[i].doing = .flees(to: goal)
    }

    /// The nearest place where it is deep enough for nobody to see a fish there, with nothing in the way, and not past whoever it runs from.
    private func refuge(from place: SIMD2<Double>, past somebody: SIMD2<Double>?, _ shore: Shore) -> SIMD2<Double>? {
        var best: (spot: SIMD2<Double>, far: Double)?
        // Somebody may have pulled it to where there is less than half a metre, and it has to get away from there as well.
        let least = min(0.5, shore.sea - shore.ground(place) - 0.02)
        for k in 0..<32 {
            let angle = Double(k) * .pi / 16, way = SIMD2(sin(angle), cos(angle))
            for far in stride(from: 0.5, through: FishRules.wander, by: 0.5) {
                let spot = place + way * far
                guard shore.sea - shore.ground(spot) > least, shore.obstacles.isClear(x: spot.x, z: spot.y, radius: 0.2) else { break }
                guard far >= 4.5, shore.sea - shore.ground(spot) > FishRules.deep else { continue }
                var long = far
                if let somebody {
                    let along = min(max(simd_dot(somebody - place, way), 0), far)
                    long += 4 * max(FishRules.shy + 0.6 - simd_distance(place + way * along, somebody), 0)
                }
                if long < best?.far ?? .infinity { best = (spot, long) }
                break
            }
        }
        return best?.spot
    }

    // MARK: - One moment

    /// - Parameter somebody: `nil` if there is nobody who could see them, or be seen.
    mutating func step(_ seconds: Double, near somebody: Wildlife.Somebody?, on shore: Shore) {
        splashes = []
        guard let somebody, seconds > 0 else { return }
        let wades = shore.sea - shore.ground(somebody.place) > FishRules.wades
        for n in homes.indices where simd_distance(homes[n], somebody.place) < FishRules.seen {
            schools[n].clock += seconds
            // The one on the hook is pulled right up to them, and that is no business of the others.
            if wades, members(n).contains(where: { simd_distance(all[$0].place, somebody.place) < FishRules.shy && all[$0].doing != .isGone && all[$0].doing != .isOn }) { scatter(n, from: somebody.place, shore) }
            jump(n, seconds, shore)
            for i in members(n) { live(i, isAlone: !wades || simd_distance(homes[n], somebody.place) > FishRules.alone, seconds, shore) }
        }
        let last = homes.count * FishRules.school
        if all.count > last { live(last, isAlone: false, seconds, shore) }
    }

    /// Whether it is time for one of them to come out of the water, and which.
    private mutating func jump(_ n: Int, _ seconds: Double, _ shore: Shore) {
        schools[n].leap -= seconds
        guard schools[n].leap <= 0 else { return }
        schools[n].leap = span(FishRules.calm, n)
        let i = members(n).lowerBound + Int(schools[n].random.nextDouble() * Double(FishRules.school)) % FishRules.school, fast = span(FishRules.leap, n)
        // Back into water that is deep enough for it, not too far from home, and with nobody else off already.
        let end = all[i].place + all[i].ahead * (FishRules.along * Self.long(fast, from: all[i].under))
        guard members(n).allSatisfy({ all[$0].doing == .swims || all[$0].doing == .isGone }), all[i].doing == .swims, simd_distance(end, homes[n]) < FishRules.wide + 1.3, shore.sea - shore.ground(end) > FishRules.shallow,
              shore.obstacles.isClear(x: end.x, z: end.y, radius: 0.3) else { return schools[n].leap = 2 }
        all[i].doing = .leaps(0, fast: fast)
    }
    /// How many seconds one jump takes from so far under the water, up, through the air and down again.
    private static func long(_ fast: Double, from under: Double) -> Double { 4 * under / fast + 2 * fast / 9.8 }

    private mutating func live(_ i: Int, isAlone: Bool, _ seconds: Double, _ shore: Shore) {
        switch all[i].doing {
        case .isGone, .isOn: return
        case .swims:
            let there = target(i, shore), way = there.at - all[i].place, far = simd_length(way), fast = far > 1.5 ? FishRules.home : 0.55
            var wanted = there.way + way * 0.9
            // Whoever comes back from somewhere goes round the others.
            for other in members(i / FishRules.school) where other != i && all[other].doing != .isGone {
                let off = all[i].place - all[other].place, near = simd_length(SIMD3(off.x, off.y, all[i].under - all[other].under))
                if near < FishRules.apart { wanted += off / max(near, 0.05) * (2.2 * (FishRules.apart - near)) }
            }
            if simd_length(wanted) > fast { wanted *= fast / simd_length(wanted) }
            all[i].swim(toward: wanted, at: simd_length(wanted), turning: 1.9, haste: 0.9, seconds)
            all[i].sink(to: depth(i, shore), at: 0.16, seconds)
        case .starts(let left):
            all[i].swim(toward: all[i].ahead, at: 0.5, turning: 6, haste: 3.4, seconds)
            all[i].sink(to: depth(i, shore), at: 0.3, seconds)
            all[i].doing = left > seconds ? .starts(left - seconds) : .swims
        case .flees(let goal):
            let way = goal - all[i].place, far = simd_length(way)
            all[i].swim(toward: way, at: min(FishRules.flight, 0.5 + far * 2.2), turning: 9, haste: 16, seconds)
            all[i].sink(to: max(shore.sea - shore.ground(all[i].place) - FishRules.sand, 0.2), at: 1.1, seconds)
            if far < 0.35 { all[i].doing = lives(i) ? .hides(span(FishRules.hiding, i / FishRules.school)) : .isGone }
        case .hides(let left):
            all[i].swim(toward: all[i].ahead, at: 0.03, turning: 1, haste: 2, seconds)
            all[i].doing = left > seconds || !isAlone ? .hides(max(left - seconds, 0)) : .swims
        case .comes(let hook, let under):
            let way = hook - all[i].place, far = simd_length(way) - FishRules.nose
            // Right in front of it it goes back a little rather than past it.
            all[i].swim(toward: way, at: far > 0.005 ? min(FishRules.curious, 0.08 + far * 0.9) : 0, turning: 2.6, haste: 1.1, seconds)
            if far < -0.005 { all[i].place += way / max(simd_length(way), 1e-6) * max(far, -0.3 * seconds) }
            all[i].sink(to: under, at: 0.35, seconds)
        case .leaps(let was, let fast):
            leap(i, from: was, to: was + seconds, fast, shore)
        }
    }

    private mutating func leap(_ i: Int, from was: Double, to now: Double, _ fast: Double, _ shore: Shore) {
        let under = depth(i, shore), up = 2 * under / fast, air = 2 * fast / 9.8
        // Up with all its might, through the air like anything that is thrown, and then the water stops it as fast as it got up.
        func high(_ t: Double) -> (at: Double, rises: Double) {
            if t < up { return (-under + fast / up * t * t / 2, fast / up * t) }
            if t < up + air { return (fast * (t - up) - 4.9 * (t - up) * (t - up), fast - 9.8 * (t - up)) }
            let left = max(2 * up + air - t, 0)
            return (-under + fast / up * left * left / 2, -fast / up * left)
        }
        let next = high(now), seconds = now - was
        all[i].speed = FishRules.along
        all[i].place += all[i].ahead * (FishRules.along * seconds)
        (all[i].under, all[i].pitch) = (-next.at, atan2(next.rises, FishRules.along))
        all[i].row(now > up && now < up + air ? 4 * cos(now * 21) : 0, seconds)
        for moment in [up, up + air] where was < moment && now >= moment { splashes.append((all[i].place, fast / FishRules.leap.upperBound, moment > up)) }
        all[i].doing = now < 2 * up + air ? .leaps(now, fast: fast) : .swims
    }

    private mutating func span(_ range: ClosedRange<Double>, _ n: Int) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * schools[n].random.nextDouble() }
}
