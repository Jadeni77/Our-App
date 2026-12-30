import Foundation
import simd

/// All the crabs there are, and what each of them does from one moment to the next. None of it needs a scene.
///
/// They sit at the edge of the water, run into it when somebody comes, and come out again when nobody is there any more. **Each of them is there every
/// morning**, whoever has taken it the day before.
struct Crabs: Sendable {
    private(set) var all: [Crab] = []
    let homes: [SIMD2<Double>]
    private var minds: [Mind] = []

    /// What one of them has in mind, besides what can be seen.
    private struct Mind: Sendable {
        var random: SeededRandom
        /// Seconds until it thinks of something else, until it looks for a better way out, and until it dares to threaten somebody again.
        var again: Double, look = 0.0, shy = 0.0
    }

    init(_ homes: [SIMD2<Double>], day: Int, on shore: Shore) {
        self.homes = homes
        settle(day: day, on: shore)
    }

    /// Another day: all of them are there, and nothing has happened yet.
    mutating func settle(day: Int, on shore: Shore) {
        (all, minds) = ([], [])
        for (n, home) in homes.enumerated() {
            var random = SeededRandom(seed: 0xC4AB &+ UInt64(n) &* 7_919 &+ UInt64(max(day, 0)) &* 104_729)
            // The first few numbers of two seeds that are alike are alike as well.
            for _ in 0..<8 { _ = random.next() }
            let heading = random.nextDouble() * 2 * .pi, again = 1 + 5 * random.nextDouble()
            minds.append(Mind(random: random, again: again))
            all.append(Crab(id: n, place: home, heading: heading))
            if let spot = spot(for: n, on: shore) { all[n].place = spot.place } else { stayAway(n) }
        }
    }

    /// Wet sand round its place, with a way into the sea. If there is no room on it, because somebody has built something there, it is some way off.
    /// - Returns: that, and where the way ends. `nil` if there is something everywhere.
    private mutating func spot(for i: Int, on shore: Shore) -> (place: SIMD2<Double>, sea: SIMD2<Double>)? {
        for wide in [CrabRules.wide, 3 * CrabRules.wide] {
            for _ in 0..<60 {
                let way = minds[i].random.nextDouble() * 2 * .pi, spot = homes[i] + SIMD2(sin(way), cos(way)) * (wide * minds[i].random.nextDouble().squareRoot())
                if shore.isWet(spot), let sea = shore.wayOut(from: spot, past: nil) { return (spot, sea) }
            }
        }
        return nil
    }
    /// It is under the sand in the sea, and looks again after a while.
    private mutating func stayAway(_ i: Int) { (all[i].doing, all[i].speed, all[i].sunk) = (.hides(span(CrabRules.hiding, i)), 0, 1) }

    // MARK: - Somebody takes one

    /// The nearest one that somebody who stands there can get hold of.
    func nearest(to place: SIMD2<Double>, on shore: Shore) -> Crab? {
        all.filter { one in
            guard !one.isCaught, one.sunk == 0, simd_distance(one.place, place) <= ProximityRules.reachDistance else { return false }
            return shore.sea - shore.ground(one.place) < CrabRules.outOfReach
        }.min { simd_distance($0.place, place) < simd_distance($1.place, place) }
    }

    /// Somebody reaches for that one.
    mutating func reach(for id: Int) { all[id].doing = .isCaught }

    /// And now they have it. The next one comes out of the sea a day later.
    mutating func take(_ id: Int) { (all[id].doing, all[id].speed, all[id].sunk) = (.hides(SessionClock.dayLength), 0, 1) }

    /// Or they have gone away before they had it.
    mutating func letGo(_ id: Int) { if all[id].isCaught { all[id].doing = .sits } }

    /// Something comes down there. Whatever sits beside that is off.
    mutating func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>, on shore: Shore) {
        for i in all.indices where simd_distance(all[i].place, place) < CrabRules.shock(of: racket) {
            switch all[i].doing {
            case .sits, .feeds, .goes: flee(i, from: place, shore)
            case .flees, .threatens, .isCaught, .hides: break
            }
        }
    }

    // MARK: - One moment

    /// - Parameter somebody: `nil` if there is nobody whom they could notice.
    mutating func step(_ seconds: Double, near somebody: Wildlife.Somebody?, on shore: Shore) {
        for i in all.indices {
            minds[i].shy = max(minds[i].shy - seconds, 0)
            escape(i, shore)
            if let somebody { notice(i, somebody, seconds, shore) }
            live(i, somebody?.place, seconds, shore)
        }
    }

    private mutating func notice(_ i: Int, _ somebody: Wildlife.Somebody, _ seconds: Double, _ shore: Shore) {
        let away = simd_distance(somebody.place, all[i].place), isOut = shore.ground(all[i].place) > shore.sea - 0.15
        switch all[i].doing {
        case .isCaught, .threatens, .hides: return
        case .flees where away < CrabRules.tooNear && isOut && minds[i].shy == 0: all[i].doing = .threatens(0)
        case .flees:
            minds[i].look -= seconds
            if minds[i].look <= 0 { flee(i, from: somebody.place, shore) }
        case .sits, .feeds, .goes:
            if away < CrabRules.reach(speed: somebody.speed) { flee(i, from: somebody.place, shore) }
        }
    }

    /// Somebody has built something right on top of it. It does not stay in there.
    private mutating func escape(_ i: Int, _ shore: Shore) {
        switch all[i].doing {
        case .sits, .feeds: if !shore.isFree(all[i].place) { flee(i, from: nil, shore) }
        case .goes, .flees, .threatens, .isCaught, .hides: break
        }
    }

    /// Off into the sea. If there is no way there, it does what it can.
    private mutating func flee(_ i: Int, from somebody: SIMD2<Double>?, _ shore: Shore) {
        minds[i].look = 0.3
        all[i].doing = shore.wayOut(from: all[i].place, past: somebody).map { .flees($0) } ?? .threatens(0)
    }

    private mutating func live(_ i: Int, _ somebody: SIMD2<Double>?, _ seconds: Double, _ shore: Shore) {
        let isHidden = if case .hides = all[i].doing { true } else { false }
        all[i].sunk = min(max(all[i].sunk + (isHidden ? 1 : -1) * seconds / CrabRules.digging, 0), 1)
        // It comes out of the sand before it goes anywhere.
        guard isHidden || all[i].sunk == 0 else { return }
        switch all[i].doing {
        case .sits:
            all[i].stop(seconds)
            minds[i].again -= seconds
            if minds[i].again <= 0 { think(i, shore) }
        case .feeds(let long):
            all[i].stop(seconds)
            all[i].doing = long + seconds < CrabRules.feeding ? .feeds(long + seconds) : .sits
        case .goes(let goal):
            let isOut = shore.ground(all[i].place) > shore.sea
            if all[i].go(to: goal, at: isOut ? CrabRules.stroll : CrabRules.home, seconds: seconds) { all[i].doing = .sits }
        case .flees(let goal):
            if all[i].go(to: goal, at: CrabRules.flight, seconds: seconds) { all[i].doing = .hides(span(CrabRules.hiding, i)) }
        case .threatens(let long):
            if let somebody { all[i].face(somebody, seconds: seconds) } else { all[i].stop(seconds) }
            all[i].doing = .threatens(long + seconds)
            guard long + seconds >= CrabRules.threat else { return }
            minds[i].shy = CrabRules.courage
            // Whoever has gone away in the meantime is nobody to run from.
            let isThere = somebody.map { simd_distance($0, all[i].place) < CrabRules.reach(speed: LocomotionRules.walkSpeed) } ?? false
            if isThere { flee(i, from: somebody, shore) } else { all[i].doing = .sits }
        case .isCaught:
            if let somebody { all[i].face(somebody, seconds: seconds) } else { all[i].stop(seconds) }
        case .hides(let left):
            all[i].stop(seconds)
            all[i].doing = .hides(max(left - seconds, 0))
            guard left <= seconds, all[i].sunk == 1, somebody.map({ simd_distance($0, homes[i]) > CrabRules.alone }) ?? true else { return }
            guard let spot = spot(for: i, on: shore) else { return stayAway(i) }
            // Nobody sees where in the sand it is. It comes out where nothing is between the sea and its place, whatever has been built since.
            (all[i].place, all[i].doing) = (spot.sea, .goes(spot.place))
        }
    }

    /// Something else to do, or nothing for a while longer.
    private mutating func think(_ i: Int, _ shore: Shore) {
        minds[i].again = 1.5 + 5 * minds[i].random.nextDouble()
        let dice = minds[i].random.nextDouble()
        if dice < 0.55 {
            all[i].doing = .feeds(0)
        } else if dice < 0.8 {
            let way = minds[i].random.nextDouble() * 2 * .pi, goal = all[i].place + SIMD2(sin(way), cos(way)) * span(CrabRules.stretch, i)
            if shore.isWet(goal), simd_distance(goal, homes[i]) < CrabRules.wide, shore.isFree(from: all[i].place, to: goal) { all[i].doing = .goes(goal) }
        }
    }

    private mutating func span(_ range: ClosedRange<Double>, _ i: Int) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * minds[i].random.nextDouble() }
}
