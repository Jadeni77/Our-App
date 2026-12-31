import Foundation

/// Something on the island worth walking to.
public struct ForagePoint: Hashable, Sendable {
    public enum Kind: Sendable, Hashable {
        case berries, spring
        /// A sweet potato that has come up by itself, with one root on it.
        case vine
        /// One that somebody has planted: see `Crop`.
        case crop(isRipe: Bool)
        /// Lying about, to be picked up and carried off.
        case loose(Supply)
    }

    public let id: Int
    public let x: Double
    public let z: Double
    public let kind: Kind

    public init(id: Int, x: Double, z: Double, kind: Kind) {
        self.id = id
        self.x = x
        self.z = z
        self.kind = kind
    }

    /// What somebody has from it once they have been to it.
    public enum Gain: Hashable, Sendable {
        /// That much of a need, there and then.
        case relief(Need, Double)
        /// One of these, to carry.
        case supply(Supply)
    }

    /// A handful of berries is a snack, a spring is a proper drink. The
    /// asymmetry is the point: water is easy once you have found it, food is
    /// a running errand until farming (slice 5) makes it stop being one.
    public var gain: Gain {
        switch kind {
        case .berries: return .relief(.food, 0.18)
        case .spring: return .relief(.water, 0.6)
        case .vine, .crop: return .supply(.root)
        case .loose(let supply): return .supply(supply)
        }
    }

    /// All that they carry away from there.
    public var stock: Stock {
        if case .crop(isRipe: true) = kind { return Stock(root: CropRules.yield) }
        return supply.map(Stock.one) ?? .none
    }

    /// What it is one of, if it is something to carry.
    public var supply: Supply? {
        if case .supply(let supply) = gain { return supply }
        return nil
    }

    /// The verb `ActionButton` labels itself with. A switch over every kind, so that one
    /// added later is a compiler error here until it is given a verb.
    public var action: ForageAction {
        switch kind {
        case .berries: return .eat
        case .spring: return .drink
        case .vine, .crop: return .pullUp
        case .loose(let supply): return .pickUp(supply)
        }
    }

    /// Whether a fire that was there would be on top of it: in the bush the berries
    /// grow on, with its stones in the wet or on the vines, or over what lies there.
    func isUnder(fireAtX x: Double, z: Double) -> Bool {
        switch kind {
        case .berries: return FireKit.covers(ForageField.bush(for: self), x: x, z: z)
        case .spring: return hypot(x - self.x, z - self.z) < FireKit.radius + ForageField.bank
        case .vine, .crop: return hypot(x - self.x, z - self.z) < FireKit.radius + 0.5
        case .loose(let supply): return hypot(x - self.x, z - self.z) < FireKit.radius + (supply == .wood ? 1.0 : 0.25)
        }
    }

    /// How far from the middle of it their hands go to it: to the leaves of a bush, to the
    /// water of a spring, and to where the vines come out of the ground.
    var edge: Double {
        switch kind {
        case .berries: return ForageField.bush(for: self).spread
        case .spring: return ForageField.pool
        case .vine, .crop: return 0.05
        case .loose: return 0.15
        }
    }

    /// How far round the middle of it nobody digs, and nobody puts anything on it.
    var ground: Double {
        switch kind {
        case .berries, .spring, .loose: return edge
        case .vine: return 0.35
        // And the earth that is heaped up round it.
        case .crop: return 0.45
        }
    }

    /// And how far in from there, and above the ground.
    var reach: Errand.Reach? {
        switch kind {
        case .berries: return Errand.Reach(into: 0.12, above: 0.6)
        case .spring: return Errand.Reach(into: 0.22, above: 0.05)
        // Where its stalks come out of the ground. How high up those their hands are is up to `Pulling`.
        case .vine, .crop: return Errand.Reach(into: edge, above: 0)
        case .loose: return nil
        }
    }

    /// Whether a fire can be laid on it. Whatever only lies about makes way, like all that
    /// grows, and is there again when the fire is gone. What somebody lives on does not.
    var makesWay: Bool {
        switch kind {
        case .berries, .spring, .vine, .crop: return false
        case .loose: return true
        }
    }
}

/// What tapping `ActionButton` does, in words a player reads rather than a
/// need they'd have to translate. Its own type, not a raw string, so the
/// mapping from `ForagePoint.kind` to a verb is one switch statement a test
/// can pin, instead of a string literal copied wherever a label is drawn.
public enum ForageAction: Sendable, Equatable {
    case drink, eat, pullUp, pickUp(Supply)
}

/// Something lying about, and how it lies there.
public struct Loose: Equatable, Sendable {
    public let point: ForagePoint
    public let thing: IslandThing
}

/// Where the food and water are.
///
/// **Derived from the terrain, never stored** — the same idea that makes the
/// island itself affordable (F2). Two phones running the same heightmap
/// compute the same bushes, so nothing about them ever has to travel, and
/// slice 6 gains a shared world without gaining a single byte of forage data.
public enum ForageField {
    /// Long enough that stripping one patch matters, short enough that the
    /// island is not permanently poorer for it. Derived from
    /// `SessionClock.dayLength` rather than restated in seconds — a second
    /// literal for "how long is a day" is exactly the split that let the sky
    /// and the clock disagree in slice 1, and it would happen again here if
    /// this were its own number.
    public static let regrowthSeconds: Double = SessionClock.dayLength * 0.75

    /// How a kind likes its ground.
    private struct Liking {
        let kind: ForagePoint.Kind
        /// How steep it may be, how far above the tide it must stand, and how much room it
        /// wants to itself.
        let slope: Double, above: Double, room: Double
        /// The first few of each are somewhere you will find them on the first
        /// day, whatever the dice say: a handful of bushes inside a minute's walk
        /// of where you wash up, and one spring a little farther. Metres from the
        /// landing. A game nobody can start is not a hard game.
        let first: Int, within: ClosedRange<Double>

        static let berries = Liking(kind: .berries, slope: 0.45, above: 1.0, room: 0.9, first: 7, within: 12...46)
        static let springs = Liking(kind: .spring, slope: 0.13, above: 2.2, room: 2.1, first: 1, within: 26...60)
        static let vines = Liking(kind: .vine, slope: 0.32, above: 1.6, room: 1.6, first: 2, within: 20...62)
    }

    /// No two closer than this, or one press of the button is about to be
    /// about the wrong bush.
    private static let spacing = 3.5

    /// Metres round the landing with nothing in them. Finding food is the first
    /// thing you do, and a fire needs somewhere to go.
    static let clearing = 11.0

    /// How much of each the island carries. Named here rather than passed
    /// as literals at the one call site, because **anything that derives
    /// the island's forage has to derive the same forage** — a test, a
    /// future minimap, slice 6's shared world — and each of those asking
    /// for its own count would produce its own island. That is the "one
    /// decision, two literals" defect this branch has already hit five
    /// times, and it is cheaper to prevent here than to find later.
    ///
    /// Berries greatly outnumber springs on purpose: water is easy once
    /// you have found it, food is a running errand until farming makes it
    /// stop being one (see `ForagePoint.gain`).
    public static let berriesPerIsland = 40
    public static let springsPerIsland = 6
    /// A root is a meal, or the beginning of a field. For meals alone there are too few of them.
    public static let vinesPerIsland = 9

    /// Metres from the middle of a spring to the edge of its water, and to where the
    /// ground round it is dry again.
    static let pool = 1.12, bank = pool * 1.36

    /// Metres round a sweet potato in which the grass is short. That is higher than its leaves.
    static let lawn = 2.0

    /// Fixed forever, by construction rather than by discipline. This value
    /// has no meaning of its own — any 64-bit constant would do exactly as
    /// well — but changing it, for any reason, moves every bush and spring on
    /// every island that has ever been played on, which is the one thing this
    /// whole file exists to prevent (see the type's doc comment).
    private static let seed: UInt64 = 0xFA25_0FEE_D5EE_D000
    /// The same goes for this one.
    private static let wildSeed: UInt64 = 0x0B0A_7A7A_5000_073B

    /// All that there is to be had on an island, in the order in which it is numbered: what feeds somebody, what lies about, and what grows wild.
    static func everything(in terrain: Terrain, among things: [IslandThing]) -> (food: [ForagePoint], loose: [Loose], wild: [ForagePoint]) {
        let solid = Obstacles(things.map(\.obstacle)), food = points(in: terrain, clearOf: solid), loose = loose(among: things, besides: food)
        return (food, loose, wild(in: terrain, clearOf: solid, among: things, besides: food + loose.map(\.point)))
    }

    /// Where sweet potatoes grow by themselves: with room for their vines, and a long way from one another.
    ///
    /// **They came to the island after everything else**, and have dice of their own. All of that stays where it was.
    private static func wild(in terrain: Terrain, clearOf obstacles: Obstacles, among things: [IslandThing], besides others: [ForagePoint]) -> [ForagePoint] {
        var random = SeededRandom(seed: wildSeed &+ UInt64(terrain.field.width)), result = others
        append(.vines, vinesPerIsland, in: terrain, clearOf: obstacles, using: &random, into: &result) { spot, all in
            all[others.count...].allSatisfy { hypot($0.x - spot.x, $0.z - spot.y) > apart }
                && things.allSatisfy { hypot($0.x - spot.x, $0.z - spot.y) > 1.2 }
                && LocomotionRules.leadsAnywhere(fromX: spot.x, z: spot.y, on: terrain, trying: 1)
        }
        return Array(result[others.count...])
    }
    private static let apart = 36.0

    /// Everything there is to eat and drink on an island, given what else is
    /// standing on it.
    public static func points(in terrain: Terrain, clearOf obstacles: Obstacles = .none,
                              berries: Int = berriesPerIsland, springs: Int = springsPerIsland) -> [ForagePoint] {
        var result: [ForagePoint] = []
        result.reserveCapacity(berries + springs)
        // Seeded and fixed. The determinism is load-bearing, not incidental:
        // it is what lets two devices agree without exchanging anything.
        var random = SeededRandom(seed: seed &+ UInt64(terrain.field.width))
        append(.berries, berries, in: terrain, clearOf: obstacles, using: &random, into: &result)
        append(.springs, springs, in: terrain, clearOf: obstacles, using: &random, into: &result)
        // Nobody gets up to a ledge in the cliffs. What has come to lie on one is thrown for
        // again, and last of all, so that everything else stays where it is.
        for i in result.indices where !leadsAnywhere(from: result[i], in: terrain) {
            for _ in 0..<600 {
                guard let spot = spot(for: result[i].kind == .spring ? .springs : .berries, near: false, in: terrain, clearOf: obstacles, besides: result, using: &random) else { continue }
                let other = ForagePoint(id: result[i].id, x: spot.x, z: spot.y, kind: result[i].kind)
                guard leadsAnywhere(from: other, in: terrain) else { continue }
                result[i] = other
                break
            }
        }
        return result
    }

    private static func append(_ liking: Liking, _ count: Int, in terrain: Terrain, clearOf obstacles: Obstacles,
                               using random: inout SeededRandom, into result: inout [ForagePoint],
                               where isGood: (SIMD2<Double>, [ForagePoint]) -> Bool = { _, _ in true }) {
        var placed = 0, attempts = 0, close = 0
        // Bounded so a pathological island cannot hang the loop. Falling short
        // is survivable; spinning forever is not.
        while placed < count && attempts < count * 600 {
            attempts += 1
            // Near the landing if there is anywhere near it to be.
            let isNear = placed < liking.first && close < liking.first * 300
            if isNear { close += 1 }
            guard let spot = spot(for: liking, near: isNear, in: terrain, clearOf: obstacles, besides: result, using: &random), isGood(spot, result) else { continue }
            result.append(ForagePoint(id: result.count, x: spot.x, z: spot.y, kind: liking.kind))
            placed += 1
        }
    }

    /// One throw of the dice: somewhere on the island, if that is ground this kind likes.
    private static func spot(for liking: Liking, near isNear: Bool, in terrain: Terrain, clearOf obstacles: Obstacles,
                             besides others: [ForagePoint], using random: inout SeededRandom) -> SIMD2<Double>? {
        let extent = terrain.extent, landing = terrain.landing
        let x: Double, z: Double
        if isNear {
            let away = liking.within.lowerBound + random.nextDouble() * (liking.within.upperBound - liking.within.lowerBound)
            let around = random.nextDouble() * 2 * .pi
            x = landing.x + cos(around) * away
            z = landing.z + sin(around) * away
        } else {
            x = random.nextDouble() * extent
            z = random.nextDouble() * extent
        }
        guard (0...extent).contains(x), (0...extent).contains(z),
              terrain.height(atX: x, z: z) > terrain.definition.seaLevel + liking.above,
              terrain.steepness(atX: x, z: z, within: terrain.definition.cellSize) < liking.slope,
              hypot(x - landing.x, z - landing.z) > clearing,
              obstacles.isClear(x: x, z: z, radius: liking.room),
              others.allSatisfy({ hypot($0.x - x, $0.z - z) > spacing }) else { return nil }
        return SIMD2(x, z)
    }

    private static func leadsAnywhere(from point: ForagePoint, in terrain: Terrain) -> Bool {
        LocomotionRules.leadsAnywhere(fromX: point.x, z: point.z, on: terrain, trying: 1)
    }

    /// What there is to pick up among the things the island was drawn with.
    ///
    /// Where it lies was settled when the island was drawn (`Tools/farshore-assets/island.py`),
    /// and there are no dice in it: it is where somebody can walk to and will see it. What would
    /// lie in reach along with food or water is left out, and then it is not drawn either.
    public static func loose(among things: [IslandThing], besides food: [ForagePoint]) -> [Loose] {
        var loose: [Loose] = []
        for thing in things {
            guard let supply = thing.supply, food.allSatisfy({ hypot($0.x - thing.x, $0.z - thing.z) > spacing }) else { continue }
            loose.append(Loose(point: ForagePoint(id: food.count + loose.count, x: thing.x, z: thing.z, kind: .loose(supply)), thing: thing))
        }
        return loose
    }

    /// Whatever was growing where a spring comes up, taken out.
    public static func cleared(_ things: [IslandThing], for points: [ForagePoint]) -> [IslandThing] {
        let springs = points.filter { $0.kind == .spring }
        return things.filter { !isWhereWaterIs($0, springs) }
    }

    static func isWhereWaterIs(_ thing: IslandThing, _ springs: [ForagePoint]) -> Bool {
        springs.contains { hypot($0.x - thing.x, $0.z - thing.z) < 2.6 }
    }

    /// The island with its food and water put into it, and without what can be picked up: that
    /// is not always there, and `ForageNodes` draws it.
    public static func dressed(_ things: [IslandThing], for points: [ForagePoint]) -> [IslandThing] {
        cleared(things, for: points).filter { $0.supply == nil } + dressing(for: points)
    }

    /// What stands round each point to show it is there: the bush the berries
    /// grow on, and the stones and ferns about a spring.
    public static func dressing(for points: [ForagePoint]) -> [IslandThing] {
        points.flatMap { point -> [IslandThing] in
            var random = SeededRandom(seed: 0xD3E5_5EED &+ UInt64(point.id) &* 7919)
            func roll(_ low: Double, _ high: Double) -> Double { low + random.nextDouble() * (high - low) }
            guard point.kind == .spring else { return [bush(for: point)] }
            var things: [IslandThing] = []
            for i in 0..<9 {
                // Gaps on one side, where you would kneel to drink.
                guard i != 2, i != 3 else { continue }
                let around = (Double(i) + roll(-0.3, 0.3)) / 9 * 2 * .pi, away = roll(1.22, 1.5)
                things.append(IslandThing(kind: .rock, x: point.x + cos(around) * away, z: point.z + sin(around) * away,
                                          turn: roll(0, 2 * .pi), scale: roll(0.17, 0.33), variant: Int(roll(0, 5.99))))
            }
            for _ in 0..<7 {
                let around = roll(2.3, 6.9), away = roll(1.6, 2.4)
                things.append(IslandThing(kind: .fern, x: point.x + cos(around) * away, z: point.z + sin(around) * away,
                                          turn: roll(0, 2 * .pi), scale: roll(0.9, 1.6), variant: Int(roll(0, 3.99))))
            }
            return things
        }
    }

    /// The bush these berries grow on. Asked by whoever draws the bush and by
    /// whoever hangs the fruit in it, so the two cannot end up apart.
    static func bush(for point: ForagePoint) -> IslandThing {
        var random = SeededRandom(seed: 0xB0_5A &+ UInt64(point.id) &* 104_729)
        return IslandThing(kind: .shrub, x: point.x, z: point.z, turn: random.nextDouble() * 2 * .pi,
                           scale: 0.95 + random.nextDouble() * 0.3, variant: 0)
    }

    /// Whether it is there to be had: nobody has been to it lately, and there is no fire on it.
    /// Asked by the button and by whoever draws it, so the two cannot disagree.
    static func isThere(_ point: ForagePoint, pickedAt: Date?, under fires: [FirePosition], now: Date) -> Bool {
        isAvailable(point.kind, pickedAt: pickedAt, now: now)
            && !(point.makesWay && fires.contains { point.isUnder(fireAtX: $0.x, z: $0.z) })
    }

    /// **Availability derives from a timestamp; nothing counts anything.**
    /// Same principle as the crops in slice 5: a state you compute cannot
    /// drift, and a state you increment can.
    public static func isAvailable(_ kind: ForagePoint.Kind, pickedAt: Date?, now: Date) -> Bool {
        // A spring is not consumed. Water keeps coming out of it.
        guard kind != .spring else { return true }
        guard let pickedAt else { return true }
        return now.timeIntervalSince(pickedAt) >= regrowthSeconds
    }
}

/// A tiny deterministic generator, so placement is reproducible on every
/// device and in every future build. `SystemRandomNumberGenerator` is not,
/// which is exactly the bug this avoids.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }

    mutating func nextDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }
}
