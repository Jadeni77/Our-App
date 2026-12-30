import Foundation
import simd

/// All that somebody does to the ground in one go, worked out before they begin: where they stand for every stroke of the spade, and how the
/// ground is after it.
public struct Dig: Equatable, Sendable {
    /// One load of earth: where they stand, where the blade goes in, and where it comes down.
    public struct Stroke: Equatable, Sendable {
        public let stand: SIMD2<Double>, into: SIMD2<Double>, onto: SIMD2<Double>
    }
    public let strokes: [Stroke]

    /// A point of the ground, as `Earthwork` counts them: whether something is taken away there, and how many metres higher it is than the
    /// island was made. That is before the first stroke and after every one, and `nil` as long as nobody has touched it.
    struct Point: Equatable, Sendable {
        let i: Int, j: Int, isCut: Bool, heights: [Double?]
        var at: SIMD2<Double> { SIMD2(Double(i), Double(j)) / Double(Earthwork.fine) }
    }
    let points: [Point]

    /// The ground when so many loads are out of it, and so many have come down on it again. Between two whole numbers one of them is on its way:
    /// it goes down while the blade comes out of it, and gets higher when the earth lands somewhere else. That is later, and by then the next
    /// one can be out.
    ///
    /// The ground breaks up from where the blade is, and a heap begins where the earth lands. From there it goes on to every side.
    func earth(_ earth: Earthwork, cut: Double, filled: Double) -> Earthwork {
        func way(_ done: Double, isCut: Bool) -> (whole: Int, part: Double, middle: SIMD2<Double>, reach: Double) {
            let done = min(done, Double(strokes.count)), whole = Int(done), part = done - Double(whole)
            guard part > 0 else { return (whole, 0, .zero, 1) }
            return (whole, part, isCut ? strokes[whole].into : strokes[whole].onto, max(reach(of: whole, isCut: isCut), 0.1))
        }
        let out = way(cut, isCut: true), down = way(filled, isCut: false)
        var earth = earth
        for point in points {
            let (whole, all, middle, reach) = point.isCut ? out : down, from = point.heights[whole]
            let part = all > 0 ? min(max(all * 1.5 - simd_distance(point.at, middle) / reach, 0) * 2, 1) : 0
            if part > 0, let to = point.heights[whole + 1] {
                earth[point.i, point.j] = (from ?? 0) + (to - (from ?? 0)) * part
            } else if let from {
                earth[point.i, point.j] = from
            }
        }
        return earth
    }
    /// How many metres from where the blade goes in for that stroke, or from where the earth lands, the ground is no more as it was.
    func reach(of stroke: Int, isCut: Bool) -> Double {
        let middle = isCut ? strokes[stroke].into : strokes[stroke].onto
        return points.reduce(0) { far, point in
            guard point.isCut == isCut, point.heights[stroke] != point.heights[stroke + 1] else { return far }
            return max(far, simd_distance(point.at, middle))
        }
    }
    /// And when all of that is over with so many of them.
    func earth(_ earth: Earthwork, after strokes: Int) -> Earthwork { self.earth(earth, cut: Double(strokes), filled: Double(strokes)) }

    /// A load of earth in the air, from when it leaves the blade.
    struct Load: Equatable, Sendable {
        let from: SIMD3<Double>, speed: SIMD3<Double>
        /// How long it takes to come down.
        let seconds: Double
        /// By how much faster it falls every second. That is more than it would be: they throw it up so high that it would come down just as the
        /// blade goes in again, and nobody could tell the one from the other.
        static let drop = 15.0

        /// - Parameters:
        ///   - to: where it comes down.
        ///   - rising: how fast the blade goes up as it leaves that. Whoever has walked off gives it a push.
        init(from: SIMD3<Double>, to: SIMD3<Double>, rising: Double) {
            let way = to - from, least = max(2 * Self.drop * (way.y + 0.15), 0).squareRoot(), up = max(min(max(rising, 1.6), 3.4), least)
            seconds = (up + (up * up - 2 * Self.drop * way.y).squareRoot()) / Self.drop
            (self.from, speed) = (from, SIMD3(way.x / seconds, up, way.z / seconds))
        }

        func place(_ after: Double) -> SIMD3<Double> { from + speed * after - SIMD3(0, Self.drop * after * after / 2, 0) }
    }
}

/// What a hole looks like that somebody digs, where the earth goes that comes out of it, how a place is made level, and what all of that
/// leaves alone.
public enum DiggingRules {
    /// How far ahead of them the middle of the hole is: they stand at its edge. And how far beyond that the earth comes down. The heap begins
    /// about where the hole ends.
    static let ahead = 1.1, beyond = 1.6
    /// How far to the left of where they look all of that is. Whoever plays looks at it from behind them, and straight ahead they would be in
    /// front of it themselves.
    static let aside = 0.55
    /// How far to every side of them it is level when they are through with that. A shelter has room on it.
    static let round = 1.7

    /// How deep a hole gets from one place, and how much earth can come out of the ground in one go. With more it would not be a spade.
    private static let deep = 0.5, deepInSand = 0.4, most = 0.45, load = 0.07
    /// How far below and above how the island was made the ground can be at the most. Somebody can still look out of it, and over it.
    private static let limit = 1.2
    /// How high over the sea the lowest of it is. It is under all of the island and would be there to be seen.
    private static let dry = 0.4
    /// How far off a trunk or a fire nothing of the ground moves, and how much of it stays where they stand themselves.
    private static let clear = 0.35, stand = 0.35

    /// So much up for every metre along: the sides of a hole, the sides of a heap, and the bank round a level place. Nobody gets stuck in one
    /// of them, because all of it is less than they can walk on (`LocomotionRules.steepest`). Sand does not hold as well as earth.
    private struct Soil {
        let hole: Double, heap: Double, bank: Double, lumps: Double, deep: Double

        static let earth = Soil(hole: 1.05, heap: 0.7, bank: 0.95, lumps: 0.035, deep: DiggingRules.deep)
        static let sand = Soil(hole: 0.65, heap: 0.55, bank: 0.6, lumps: 0.012, deep: deepInSand)
    }
    private static func soil(_ kind: GroundCover.Kind) -> Soil? {
        switch kind {
        case .grass, .leaves: return .earth
        case .sand: return .sand
        case .rock, .water: return nil
        }
    }

    /// The same number between -1 and 1 for a point on every phone: no ground is as even as what is worked out.
    private static func roll(_ i: Int, _ j: Int) -> Double {
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(j)) &* 0xC2B2_AE3D_27D4_EB4F)
        _ = random.next()
        return random.nextDouble() * 2 - 1
    }

    // MARK: - The ground round them

    /// Every point of the ground that is near enough, and how low and how high it can get.
    private struct Patch {
        /// How far it goes to every side. Whatever does not end within that is on a hillside that is too steep for it.
        static let reach = 5.0
        let first: SIMD2<Int>, side: Int
        /// How high the island was made there, and how high it is now.
        private(set) var was: [Double] = [], now: [Double] = []
        /// Whether somebody has been at it, and whether it has to stay as it is.
        private(set) var isTouched: [Bool] = [], isKept: [Bool] = []
        private(set) var low: [Double] = [], high: [Double] = []

        init(round middle: SIMD2<Double>, on terrain: Terrain, keeping kept: [(at: SIMD2<Double>, reach: Double)], kind: (Double, Double) -> GroundCover.Kind) {
            let fine = Double(Earthwork.fine)
            first = SIMD2(Int(((middle.x - Self.reach) * fine).rounded(.up)), Int(((middle.y - Self.reach) * fine).rounded(.up)))
            side = Int(2 * Self.reach * fine)
            let sea = terrain.definition.seaLevel + dry
            for b in 0..<side {
                for a in 0..<side {
                    let i = first.x + a, j = first.y + b, x = Double(i) / fine, z = Double(j) / fine
                    let was = terrain.original(atX: x, z: z), change = terrain.earth[i, j], now = was + (change ?? 0)
                    self.was.append(was)
                    self.now.append(now)
                    isTouched.append(change != nil)
                    isKept.append(soil(kind(x, z)) == nil)
                    low.append(min(now, max(was - limit, sea)))
                    high.append(max(now, was + limit))
                }
            }
            for (at, reach) in kept { each(within: reach, of: at) { spot, _ in isKept[spot] = true } }
            keep(isKept, steep: Soil.earth.hole)
        }

        func at(_ spot: Int) -> SIMD2<Double> { SIMD2(Double(first.x + spot % side), Double(first.y + spot / side)) / Double(Earthwork.fine) }

        /// Every point within so many metres of a spot, and how far from it that is.
        func each(within far: Double, of middle: SIMD2<Double>, _ body: (Int, Double) -> Void) {
            let fine = Double(Earthwork.fine), a = middle.x * fine - Double(first.x), b = middle.y * fine - Double(first.y), wide = far * fine
            let left = max(Int((a - wide).rounded(.up)), 0), right = min(Int((a + wide).rounded(.down)), side - 1)
            let top = max(Int((b - wide).rounded(.up)), 0), bottom = min(Int((b + wide).rounded(.down)), side - 1)
            guard left <= right, top <= bottom else { return }
            for v in top...bottom {
                for u in left...right {
                    let away = ((Double(u) - a) * (Double(u) - a) + (Double(v) - b) * (Double(v) - b)).squareRoot() / fine
                    if away <= far { body(v * side + u, away) }
                }
            }
        }

        /// None of these moves, and what is round them gets no steeper than that toward them.
        mutating func keep(_ some: [Bool], steep: Double) {
            // Farther off than that the ground can be as low and as high as it ever gets.
            let far = 2 * limit / steep
            var low = low, high = high
            for spot in some.indices where some[spot] {
                (low[spot], high[spot]) = (now[spot], now[spot])
                let a = spot % side, b = spot / side
                // Of all of them only those at the edge have anything beside them.
                guard (a > 0 && !some[spot - 1]) || (a < side - 1 && !some[spot + 1]) || (b > 0 && !some[spot - side]) || (b < side - 1 && !some[spot + side]) else { continue }
                let height = now[spot]
                each(within: far, of: at(spot)) { other, away in
                    guard !some[other] else { return }
                    low[other] = max(low[other], min(now[other], height - steep * away))
                    high[other] = min(high[other], max(now[other], height + steep * away))
                }
            }
            (self.low, self.high) = (low, high)
        }

        /// Whether that point is one of the last there are.
        func isAtTheEnd(_ spot: Int) -> Bool { spot % side == 0 || spot % side == side - 1 || spot / side == 0 || spot / side == side - 1 }
        /// How much higher it would be than it was made, if it was so high.
        func change(_ spot: Int, _ height: Double?) -> Double? { height.map { $0 - was[spot] } ?? (isTouched[spot] ? now[spot] - was[spot] : nil) }
        func lump(_ spot: Int) -> Double { roll(first.x + spot % side, first.y + spot / side) }
    }

    /// What is not moved: all that stands there, and that they do not walk through, and whatever else.
    private static func kept(near place: SIMD2<Double>, among obstacles: Obstacles, besides others: [Obstacle]) -> [(at: SIMD2<Double>, reach: Double)] {
        (obstacles.near(place, within: Patch.reach * 1.5) + others).map { (SIMD2($0.x, $0.z), $0.radius + clear) }
    }

    // MARK: - A hole

    /// What there is to dig for somebody who stands there: a hole in front of them, and beyond it the earth that comes out of it. `nil` if
    /// nothing comes of that, or if there is no room for the earth.
    ///
    /// - Parameters:
    ///   - others: what else keeps the ground it is on, besides all that is in somebody's way.
    ///   - kind: what grows or lies there.
    static func hole(from place: SIMD2<Double>, facing: Double, on terrain: Terrain, among obstacles: Obstacles, besides others: [Obstacle] = [],
                     kind: (Double, Double) -> GroundCover.Kind) -> Dig? {
        guard terrain.height(atX: place.x, z: place.y) > terrain.definition.seaLevel else { return nil }
        let kept = kept(near: place, among: obstacles, besides: others)
        func ahead(_ turn: Double) -> SIMD2<Double> { place + SIMD2(sin(facing + turn), cos(facing + turn)) * DiggingRules.ahead }
        let turns = [0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2].map { aside + $0 }
        func isFree(_ spot: SIMD2<Double>) -> Bool { soil(kind(spot.x, spot.y)) != nil && kept.allSatisfy { simd_distance($0.at, spot) > $0.reach + 0.3 } }
        // There, or beside whatever is in the way. Beside a hole that is as deep as they get they do not begin another one.
        guard let turn = turns.first(where: { isFree(ahead($0)) }) else { return nil }
        let middle = ahead(turn), patch = Patch(round: middle, on: terrain, keeping: kept + [(place, stand)], kind: kind)
        guard let soil = soil(kind(middle.x, middle.y)), let hole = hole(at: middle, from: place, in: patch, on: terrain, soil) else { return nil }
        for other in [0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8] {
            let way = facing + turn + other, heap = middle + SIMD2(sin(way), cos(way)) * beyond
            if let dig = dig(hole, heap: heap, from: place, in: patch, soil) { return dig }
        }
        return nil
    }

    /// A hole that can be dug: where it is, all of its points and how high the ground would be there if its floor was at nothing, and how
    /// high that is after every stroke.
    private struct Hole {
        let middle: SIMD2<Double>
        let points: [(spot: Int, over: Double)], floors: [Double], loads: [Double]
    }

    private static func hole(at middle: SIMD2<Double>, from place: SIMD2<Double>, in patch: Patch, on terrain: Terrain, _ soil: Soil) -> Hole? {
        let now = terrain.height(atX: middle.x, z: middle.y), was = terrain.original(atX: middle.x, z: middle.y), feet = terrain.height(atX: place.x, z: place.y)
        // The spade is only so long, and they stand where they stand.
        let lowest = max(max(now, min(feet, was)) - soil.deep, min(feet, was) - soil.deep, was - limit, terrain.definition.seaLevel + dry)
        var points: [(spot: Int, over: Double)] = []
        patch.each(within: 3, of: middle) { spot, away in
            guard !patch.isKept[spot] else { return }
            let off = patch.at(spot) - middle, way = atan2(off.x, off.y)
            let edge = 0.24 + 0.07 * sin(2 * way + middle.x) + 0.04 * sin(3 * way + middle.y)
            points.append((spot, soil.hole * max(away - edge, 0) + soil.lumps * patch.lump(spot)))
        }
        /// How much comes out if its floor is there.
        func load(_ floor: Double) -> Double { points.reduce(0) { $0 + (depth($1, floor, in: patch) ?? 0) } * area }
        func floor(for much: Double) -> Double {
            var (low, high) = (lowest, now + 0.1)
            for _ in 0..<18 { if load((low + high) / 2) > much { low = (low + high) / 2 } else { high = (low + high) / 2 } }
            return (low + high) / 2
        }
        let all = min(load(lowest), most)
        guard all > 0.1 else { return nil }
        let many = max(Int((all / DiggingRules.load).rounded()), 2), floors = (1...many).map { floor(for: all * Double($0) / Double(many)) }
        // It ends where it is no lower than the ground, and on a hillside that can be far up.
        points = points.filter { depth($0, floors[many - 1], in: patch) != nil }
        guard points.allSatisfy({ simd_distance(patch.at($0.spot), middle) < 2.8 }) else { return nil }
        return Hole(middle: middle, points: points, floors: floors, loads: floors.map(load))
    }
    /// What one point of the ground stands for, in square metres.
    private static let area = 1 / Double(Earthwork.fine * Earthwork.fine)
    /// Less than that is no change, in metres.
    private static let least = 0.012

    private static func depth(_ point: (spot: Int, over: Double), _ floor: Double, in patch: Patch) -> Double? {
        let depth = patch.now[point.spot] - max(floor + point.over, patch.low[point.spot])
        return depth > least ? depth : nil
    }

    private static func dig(_ hole: Hole, heap middle: SIMD2<Double>, from place: SIMD2<Double>, in patch: Patch, _ soil: Soil) -> Dig? {
        guard simd_distance(middle, place) > ahead else { return nil }
        var rest = patch, isHole = [Bool](repeating: false, count: patch.now.count)
        for point in hole.points { isHole[point.spot] = true }
        // It does not roll back into it.
        rest.keep(isHole, steep: Soil.earth.hole)
        var points: [(spot: Int, under: Double)] = [], ground = Double.infinity, lowest = Double.infinity
        patch.each(within: 3.2, of: middle) { spot, away in
            guard !isHole[spot], !patch.isKept[spot] else { return }
            if away < 0.3 { ground = min(ground, patch.now[spot]) }
            let off = patch.at(spot) - middle, way = atan2(off.x, off.y)
            let wide = away - 0.10 * sin(2 * way + middle.y) - 0.06 * sin(3 * way + middle.x)
            // Round on top, and as steep as it holds farther down.
            let under = soil.heap * ((max(wide, 0) * max(wide, 0) + 0.09).squareRoot() - 0.3) - soil.lumps * patch.lump(spot)
            points.append((spot, under))
            lowest = min(lowest, patch.now[spot] + under)
        }
        guard ground.isFinite else { return nil }
        func rise(_ point: (spot: Int, under: Double), _ top: Double) -> Double? {
            let rise = min(top - point.under, rest.high[point.spot]) - rest.now[point.spot]
            return rise > least ? rise : nil
        }
        func load(_ top: Double) -> Double { points.reduce(0) { $0 + (rise($1, top) ?? 0) } * area }
        func top(for much: Double) -> Double {
            var (low, high) = (lowest, ground + 0.8)
            for _ in 0..<18 { if load((low + high) / 2) < much { low = (low + high) / 2 } else { high = (low + high) / 2 } }
            return (low + high) / 2
        }
        let many = hole.floors.count
        guard load(ground + 0.8) > hole.loads[many - 1] else { return nil }
        let tops = hole.loads.map(top)
        points = points.filter { rise($0, tops[many - 1]) != nil }
        guard points.allSatisfy({ simd_distance(patch.at($0.spot), middle) < 3 && !patch.isAtTheEnd($0.spot) }) else { return nil }
        var all: [Dig.Point] = []
        func add(_ spot: Int, isCut: Bool, _ height: (Int) -> Double?) {
            let heights = [patch.change(spot, nil)] + (0..<many).map { patch.change(spot, height($0)) }
            all.append(Dig.Point(i: patch.first.x + spot % patch.side, j: patch.first.y + spot / patch.side, isCut: isCut, heights: heights))
        }
        for point in hole.points { add(point.spot, isCut: true) { n in depth(point, hole.floors[n], in: patch).map { patch.now[point.spot] - $0 } } }
        for point in points { add(point.spot, isCut: false) { n in rise(point, tops[n]).map { patch.now[point.spot] + $0 } } }
        return Dig(strokes: Array(repeating: Dig.Stroke(stand: place, into: hole.middle, onto: middle), count: many), points: all)
    }

    // MARK: - A level place

    /// Why the ground round somebody is not made level.
    enum NotLevelled: String, CaseIterable, Error {
        /// It is that already.
        case already
        /// They stand on rock or in the sea, the hillside is so steep that there would be no end to the bank, or there is no way round it.
        case impossible
    }

    /// What there is to do until the ground round somebody is as high as it is under their feet.
    static func level(round place: SIMD2<Double>, facing: Double, on terrain: Terrain, among obstacles: Obstacles, besides others: [Obstacle] = [],
                      kind: (Double, Double) -> GroundCover.Kind) -> Result<Dig, NotLevelled> {
        let level = terrain.height(atX: place.x, z: place.y)
        guard level > terrain.definition.seaLevel, let soil = soil(kind(place.x, place.y)) else { return .failure(.impossible) }
        let patch = Patch(round: place, on: terrain, keeping: kept(near: place, among: obstacles, besides: others), kind: kind)
        var goals: [(spot: Int, to: Double)] = [], worst = 0.0, isEndless = false
        /// How much is too high and how much too low, and where the middle of each is.
        var cut = SIMD3<Double>.zero, fill = SIMD3<Double>.zero
        patch.each(within: Patch.reach * 1.5, of: place) { spot, away in
            guard !patch.isKept[spot] else { return }
            let at = patch.at(spot), way = atan2(at.x - place.x, at.y - place.y), now = patch.now[spot]
            let edge = round + 0.07 * (1 + sin(3 * way + place.x)) + 0.05 * (1 + sin(5 * way + place.y)), out = max(away - edge, 0) * soil.bank
            let to = min(max(min(max(now, level - out), level + out) + 0.012 * patch.lump(spot), patch.low[spot]), patch.high[spot])
            guard out == 0 || abs(to - now) > 0.02 else { return }
            if patch.isAtTheEnd(spot) { isEndless = true }
            if away < round { worst = max(worst, abs(to - now)) }
            goals.append((spot, to))
            let much = abs(to - now) * area
            if to < now { cut += SIMD3(at.x, at.y, 1) * much } else { fill += SIMD3(at.x, at.y, 1) * much }
        }
        // Nobody sees less than that.
        guard worst > 0.08 else { return .failure(.already) }
        guard !isEndless, let strokes = strokes(round: place, facing: facing, cut: cut, fill: fill, on: terrain, among: obstacles) else { return .failure(.impossible) }
        let points = goals.map { goal -> Dig.Point in
            let at = patch.at(goal.spot), now = patch.now[goal.spot], isCut = goal.to < now
            // What is nearest to where the blade goes in goes first, and what is nearest to where the earth lands.
            let near = strokes.map { stroke -> Double in
                let off = at - (isCut ? stroke.into : stroke.onto)
                return exp(-simd_length_squared(off) / (2 * 0.9 * 0.9))
            }
            let sum = near.reduce(0, +)
            var done = 0.0, heights = [patch.change(goal.spot, nil)]
            for (n, much) in near.enumerated() {
                done += much / sum
                let share = n == strokes.count - 1 ? 1 : done
                heights.append(patch.change(goal.spot, share < 0.1 ? nil : now + (goal.to - now) * share))
            }
            return Dig.Point(i: patch.first.x + goal.spot % patch.side, j: patch.first.y + goal.spot / patch.side, isCut: isCut, heights: heights)
        }
        return .success(Dig(strokes: strokes, points: points))
    }

    /// Where they stand for that. They are behind what is too high and throw it to where it is too low, and on a hillside that is from
    /// above. They go from one place to the next, and are in the middle of it with the last strokes, with all of it in front of them.
    ///
    /// - Parameters:
    ///   - cut: how many cubic metres are too much, and where, times that.
    ///   - fill: the same for what is missing.
    private static func strokes(round place: SIMD2<Double>, facing: Double, cut: SIMD3<Double>, fill: SIMD3<Double>, on terrain: Terrain, among obstacles: Obstacles) -> [Dig.Stroke]? {
        let much = max(cut.z, fill.z), few = 0.15 * much
        func middle(_ some: SIMD3<Double>) -> SIMD2<Double> { some.z > few ? SIMD2(some.x, some.y) / some.z : place }
        let down = middle(fill) - middle(cut), along = simd_length(down) > 0.2 ? atan2(down.x, down.y) : facing
        let asides: [Double] = much < 0.45 ? [0] : much < 1 ? [-0.55, 0.55] : [-0.95, 0.95, 0]
        func stand(_ way: Double, _ aside: Double, _ back: Double) -> SIMD2<Double> { place - SIMD2(sin(way), cos(way)) * back + SIMD2(cos(way), -sin(way)) * aside }
        func isFree(_ at: SIMD2<Double>) -> Bool { ShelterRules.canBe(at, on: terrain, among: obstacles) }
        func three(from stand: SIMD2<Double>, _ way: Double) -> [Dig.Stroke] {
            [-0.24, 0.24, 0].map { turn in
                let way = SIMD2(sin(way + turn), cos(way + turn))
                return Dig.Stroke(stand: stand, into: stand + way * ahead, onto: stand + way * (ahead + beyond))
            }
        }
        for turn in [0, 0.5, -0.5, 1, -1] {
            var all: [Dig.Stroke] = [], from = place
            for aside in asides {
                let spots = [0, 0.3, -0.3, 0.6, -0.6].map { stand(along + turn, aside + $0, ahead + 0.65) }
                guard let at = spots.first(where: { Shelter.shut(from: from, to: $0, where: isFree) == 0 }) else { break }
                all += three(from: at, along + turn)
                from = at
            }
            if all.count == asides.count * 3 { return all }
        }
        return nil
    }
}
