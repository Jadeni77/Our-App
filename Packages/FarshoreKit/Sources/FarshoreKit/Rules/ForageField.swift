import Foundation

/// Something on the island worth walking to.
public struct ForagePoint: Hashable, Sendable {
    public enum Kind: Sendable, Hashable {
        case berries, spring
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

    public var need: Need {
        switch kind {
        case .berries: return .food
        case .spring: return .water
        }
    }

    /// A handful of berries is a snack, a spring is a proper drink. The
    /// asymmetry is the point: water is easy once you have found it, food is
    /// a running errand until farming (slice 5) makes it stop being one.
    public var nourishment: Double {
        switch kind {
        case .berries: return 0.18
        case .spring: return 0.6
        }
    }

    /// The verb `ActionButton` labels itself with. Switched on
    /// `kind` rather than on `need`: `Kind` has exactly two cases and this
    /// switch is exhaustive over them, so a third forage kind added later is
    /// a compiler error here until it is given a verb, rather than silently
    /// falling through to whichever `Need` case it happens to map to.
    public var action: ForageAction {
        switch kind {
        case .berries: return .eat
        case .spring: return .drink
        }
    }

    /// Whether a fire that was there would be on top of it: in the bush the berries
    /// grow on, or with its stones in the wet. Whatever else grows makes way for a
    /// fire. What they live on does not.
    func isUnder(fireAtX x: Double, z: Double) -> Bool {
        switch kind {
        case .berries: return FireKit.covers(ForageField.bush(for: self), x: x, z: z)
        case .spring: return hypot(x - self.x, z - self.z) < FireKit.radius + ForageField.bank
        }
    }
}

/// What tapping `ActionButton` does, in words a player reads rather than a
/// need they'd have to translate. Its own type, not a raw string, so the
/// mapping from `ForagePoint.kind` to a verb is one switch statement a test
/// can pin, instead of a string literal copied wherever a label is drawn.
public enum ForageAction: Sendable, Equatable {
    case drink, eat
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

    /// How each kind likes its ground: how steep it may be, how far above the
    /// tide it must stand, and how much room it wants to itself.
    private static func wants(_ kind: ForagePoint.Kind) -> (slope: Double, above: Double, room: Double) {
        switch kind {
        case .berries: return (slope: 0.45, above: 1.0, room: 0.9)
        case .spring: return (slope: 0.13, above: 2.2, room: 2.1)
        }
    }

    /// The first few of each are somewhere you will find them on the first
    /// day, whatever the dice say: a handful of bushes inside a minute's walk
    /// of where you wash up, and one spring a little farther. Metres from the
    /// landing. A game nobody can start is not a hard game.
    private static func welcome(_ kind: ForagePoint.Kind) -> (count: Int, within: ClosedRange<Double>) {
        switch kind {
        case .berries: return (count: 7, within: 12...46)
        case .spring: return (count: 1, within: 26...60)
        }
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
    /// stop being one (see `ForagePoint.nourishment`).
    public static let berriesPerIsland = 40
    public static let springsPerIsland = 6

    /// Metres from the middle of a spring to the edge of its water, and to where the
    /// ground round it is dry again.
    static let pool = 1.12, bank = pool * 1.36

    /// Fixed forever, by construction rather than by discipline. This value
    /// has no meaning of its own — any 64-bit constant would do exactly as
    /// well — but changing it, for any reason, moves every bush and spring on
    /// every island that has ever been played on, which is the one thing this
    /// whole file exists to prevent (see the type's doc comment).
    private static let seed: UInt64 = 0xFA25_0FEE_D5EE_D000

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
        append(.spring, springs, in: terrain, clearOf: obstacles, using: &random, into: &result)
        // Nobody gets up to a ledge in the cliffs. What has come to lie on one is thrown for
        // again, and last of all, so that everything else stays where it is.
        for i in result.indices where !leadsAnywhere(from: result[i], in: terrain) {
            for _ in 0..<600 {
                guard let spot = spot(for: result[i].kind, near: false, in: terrain, clearOf: obstacles, besides: result, using: &random) else { continue }
                let other = ForagePoint(id: result[i].id, x: spot.x, z: spot.y, kind: result[i].kind)
                guard leadsAnywhere(from: other, in: terrain) else { continue }
                result[i] = other
                break
            }
        }
        return result
    }

    private static func append(_ kind: ForagePoint.Kind, _ count: Int, in terrain: Terrain, clearOf obstacles: Obstacles,
                               using random: inout SeededRandom, into result: inout [ForagePoint]) {
        let welcome = welcome(kind)
        var placed = 0, attempts = 0, close = 0
        // Bounded so a pathological island cannot hang the loop. Falling short
        // is survivable; spinning forever is not.
        while placed < count && attempts < count * 600 {
            attempts += 1
            // Near the landing if there is anywhere near it to be.
            let isNear = placed < welcome.count && close < welcome.count * 300
            if isNear { close += 1 }
            guard let spot = spot(for: kind, near: isNear, in: terrain, clearOf: obstacles, besides: result, using: &random) else { continue }
            result.append(ForagePoint(id: result.count, x: spot.x, z: spot.y, kind: kind))
            placed += 1
        }
    }

    /// One throw of the dice: somewhere on the island, if that is ground this kind likes.
    private static func spot(for kind: ForagePoint.Kind, near isNear: Bool, in terrain: Terrain, clearOf obstacles: Obstacles,
                             besides others: [ForagePoint], using random: inout SeededRandom) -> SIMD2<Double>? {
        let extent = terrain.extent, landing = terrain.landing, wants = wants(kind)
        let x: Double, z: Double
        if isNear {
            let within = welcome(kind).within
            let away = within.lowerBound + random.nextDouble() * (within.upperBound - within.lowerBound)
            let around = random.nextDouble() * 2 * .pi
            x = landing.x + cos(around) * away
            z = landing.z + sin(around) * away
        } else {
            x = random.nextDouble() * extent
            z = random.nextDouble() * extent
        }
        guard (0...extent).contains(x), (0...extent).contains(z),
              terrain.height(atX: x, z: z) > terrain.definition.seaLevel + wants.above,
              terrain.steepness(atX: x, z: z, within: terrain.definition.cellSize) < wants.slope,
              hypot(x - landing.x, z - landing.z) > clearing,
              obstacles.isClear(x: x, z: z, radius: wants.room),
              others.allSatisfy({ hypot($0.x - x, $0.z - z) > spacing }) else { return nil }
        return SIMD2(x, z)
    }

    private static func leadsAnywhere(from point: ForagePoint, in terrain: Terrain) -> Bool {
        LocomotionRules.leadsAnywhere(fromX: point.x, z: point.z, on: terrain, trying: 1)
    }

    /// Whatever was growing where a spring comes up, taken out.
    public static func cleared(_ things: [IslandThing], for points: [ForagePoint]) -> [IslandThing] {
        let springs = points.filter { $0.kind == .spring }
        return things.filter { thing in !springs.contains { hypot($0.x - thing.x, $0.z - thing.z) < 2.6 } }
    }

    /// The island with its food and water put into it.
    public static func dressed(_ things: [IslandThing], for points: [ForagePoint]) -> [IslandThing] {
        cleared(things, for: points) + dressing(for: points)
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
