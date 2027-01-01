import Foundation
import simd
import Testing
@testable import FarshoreKit

/// A trap for hares: what it costs, when something goes into it, and where it can stand.
struct TrapRulesTests {
    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", n))! }
    private func trap(x: Double = 0, z: Double = 0, yaw: Double = 0, since: Double = 0, isShut: Bool = false, n: Int = 1) -> Trap {
        Trap(id: Self.id(n), place: Trap.Place(x: x, z: z, yaw: yaw), since: Date(timeIntervalSinceReferenceDate: since), isShut: isShut)
    }

    // MARK: - What it costs

    /// Half of what they can carry. Nothing of it is used up, so they get back as much of it as there is room for.
    @Test func whatItWasMadeOfComesBack() {
        #expect(TrapRules.price.wood == 6 && TrapRules.price == Stock(wood: TrapRules.price.wood))
        #expect(TrapRules.comesBack(beside: .none) == TrapRules.price)
        #expect(TrapRules.comesBack(beside: Stock(wood: 5, stone: 8)) == Stock(wood: 3))
        #expect(TrapRules.comesBack(beside: Stock(wood: 11)) == .none)
    }

    // MARK: - When

    private func minutes(_ trap: Trap) -> Double { TrapRules.due(trap).timeIntervalSince(trap.since) / 60 }

    /// **Between seven and thirteen minutes after it was set,** and not always the same.
    @Test func itTakesItsTime() {
        let waits = (0..<400).map { minutes(trap(since: 8e8 + Double($0) * 977.3, n: $0)) }
        #expect(waits.allSatisfy { $0 >= 7 && $0 <= 13 }, "\(waits.min()!) to \(waits.max()!) minutes")
        #expect(waits.min()! < 7.3 && waits.max()! > 12.7 && abs(waits.reduce(0, +) / 400 - 10) < 0.4, "\(waits.min()!) to \(waits.max()!), \(waits.reduce(0, +) / 400) on the average")
    }

    /// **Two phones come to the same without a word between them.** All that they both know is which trap it is and when it was set. And the next version of the game has to come to
    /// the same as this one.
    @Test func bothPhonesComeToTheSame() {
        let one = trap(x: 3, z: 4, yaw: 1, since: 8.2e8 + 0.625), other = trap(since: 8.2e8 + 0.625)
        #expect(TrapRules.due(one) == TrapRules.due(other))
        #expect(abs(minutes(one) - 9.682867) < 1e-5, "\(minutes(one)) minutes")
        // The next time it takes another time, and so does another trap.
        #expect(abs(minutes(trap(since: 8.2e8 + 800)) - minutes(one)) > 0.01 && abs(minutes(trap(since: 8.2e8 + 0.625, n: 2)) - minutes(one)) > 0.01)
    }

    /// What is in there already does not have to be waited for.
    @Test func whatIsShutIsShutSinceThen() {
        let shut = trap(since: 8e8, isShut: true)
        #expect(TrapRules.due(shut) == shut.since)
    }

    // MARK: - Where

    private static let here = SIMD2(30.0, 30.0)

    /// They stand where a hare lives, unless it is said where those do.
    private func place(facing: Double = 0.7, on terrain: Terrain = Ground.flat(), among obstacles: [Obstacle] = [], camps: [SIMD2<Double>] = [], homes: [SIMD2<Double>] = [here], traps: [Trap] = [],
                       food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Trap? {
        let ground = DeerGround(terrain: terrain, cover: nil, obstacles: Obstacles(obstacles), camps: camps).forAHare
        return TrapRules.place(from: Self.here, facing: facing, on: ground, homes: homes, traps: traps, clearOf: food, where: isOpen).map { Trap(id: UUID(), place: $0, since: .distantPast, isShut: false) }
    }
    private func middle(_ trap: Trap) -> SIMD2<Double> { SIMD2(trap.place.x, trap.place.z) }
    private static let corners = [SIMD2(Trap.half, Trap.half), SIMD2(-Trap.half, Trap.half), SIMD2(Trap.half, -Trap.half), SIMD2(-Trap.half, -Trap.half)]

    /// It is open towards them: they have to get its mouth up, and a hare comes from where there is room.
    @Test func itStandsAheadOfThemAndOpensTowardThem() throws {
        for facing in stride(from: 0.0, to: 6.2, by: 0.7) {
            let trap = try #require(place(facing: facing)), own = trap.own(Self.here)
            #expect(abs(own.x) < 1e-9 && own.y > 1.2 && own.y < 1.5, "they are at \(own)")
            #expect(simd_distance(simd_normalize(middle(trap) - Self.here), SIMD2(sin(facing), cos(facing))) < 1e-9)
        }
    }

    /// **All of it is on the short grass,** and there is none where no hare lives.
    @Test func itStandsWhereAHareLives() {
        #expect(place(homes: []) == nil)
        var found = 0, farthest = 0.0
        for x in stride(from: -8.0, through: 8, by: 0.5) {
            for z in stride(from: -8.0, through: 8, by: 0.5) {
                let home = Self.here + SIMD2(x, z)
                guard let trap = place(homes: [home]) else { continue }
                found += 1
                farthest = max(farthest, Self.corners.map { simd_distance(trap.spot($0.x, $0.y), home) }.max()!)
            }
        }
        #expect(found > 200 && farthest < HareRules.wide && farthest > HareRules.wide - 0.6, "\(found) of 1089, and a corner \(farthest) m from a home")
    }

    /// **One for each place.** A second one would stand there for the same hares. Two of those can live side by side.
    @Test func thereIsOneAtEachPlace() {
        let homes = [Self.here, Self.here + SIMD2(3.2, 0)]
        #expect(place(homes: homes) != nil)
        for (x, z) in [(1.5, -3.0), (7.3, 0), (-4, 0), (3, 4)] { #expect(place(homes: homes, traps: [trap(x: 30 + x, z: 30 + z)]) == nil, "one at \(x), \(z)") }
        #expect(place(homes: homes, traps: [trap(x: 30, z: 52)]) != nil)
    }

    @Test func thereAreNoMoreThanThree() {
        let far = (0..<TrapRules.most).map { trap(x: 300 + 60 * Double($0), z: 5) }
        #expect(TrapRules.most == 3 && place(traps: Array(far.dropLast())) != nil && place(traps: far) == nil)
    }

    /// Where somebody lives no hare does, and nothing would ever come of it there.
    @Test func itStandsWhereNobodyLives() throws {
        let here = middle(try #require(place()))
        for far in [5.0, 10, 11.5, 13.9, 14.1, 20] {
            let camp = here + SIMD2(0, far), trap = place(camps: [camp])
            if let trap { #expect(simd_distance(middle(trap), camp) > HareRules.shy, "somebody lives \(far) m from there") }
            // A step to the side can be enough.
            #expect((trap != nil) == (far > 12) && (trap.map { middle($0) == here } ?? false) == (far > HareRules.shy), "somebody lives \(far) m from there")
        }
    }

    /// Whatever is in the way, from a trunk to a stone: it goes a little to the side, or it is not to be had.
    @Test func itKeepsOffWhateverIsThere() {
        var random = SeededRandom(seed: 3), found = 0, least = Double.infinity
        for _ in 0..<300 {
            let trunks = (0..<7).map { _ in Obstacle(x: 27 + 6 * random.nextDouble(), z: 27 + 6 * random.nextDouble(), radius: 0.15 + 0.3 * random.nextDouble()) }
            guard let trap = place(among: trunks) else { continue }
            found += 1
            least = min(least, trunks.map { trap.away(from: SIMD2($0.x, $0.z)) - $0.radius }.min()!)
        }
        #expect(found > 80 && found < 290 && least > 0.15, "\(found) of 300, and \(least) m from a trunk")
    }

    /// Sticks and stones it may stand on, for as long as it is there. Not on a bush, not in a spring, and not on what somebody has planted.
    @Test func itDoesNotStandOnWhatGrows() throws {
        let here = try #require(place()), under = here.spot(0.2, 0.1)
        #expect(place(food: [ForagePoint(id: 1, x: under.x, z: under.y, kind: .loose(.wood))])?.place == here.place)
        for kind in [ForagePoint.Kind.berries, .spring, .vine, .crop(isRipe: false)] {
            var moved = 0
            for x in stride(from: -1.5, through: 1.5, by: 0.25) {
                let grows = here.spot(x, 0.1), point = ForagePoint(id: 1, x: grows.x, z: grows.y, kind: kind)
                guard let other = place(food: [point]) else { continue }
                #expect(other.away(from: grows) > point.edge, "\(kind)")
                if other.place != here.place { moved += 1 }
            }
            #expect(moved > 2, "\(kind): \(moved) of 13 stand somewhere else")
        }
        let falls = here.spot(0.3, 0.2), other = try #require(place { simd_distance($0, falls) > 0.5 })
        #expect(other.place != here.place && other.away(from: falls) > 0.2, "where a tree is about to come down")
    }

    /// Its four sides are on the ground. It may stand askew, but nothing gets out below it.
    @Test func itStandsNeitherInTheSeaNorWhereItWouldRock() {
        #expect(place(on: Ground.drawn(seaLevel: 50.2) { _, _ in 50 }) == nil && place(on: Ground.drawn(seaLevel: 49) { _, _ in 50 }) != nil)
        #expect(place(on: Ground.drawn { x, _ in 20 + 0.3 * x }) != nil && place(on: Ground.drawn { x, _ in 20 + 0.6 * x }) == nil)
        // Bare earth is no grass.
        var dug = Ground.flat()
        for x in 26...34 { for z in 26...34 { dug.dig(SIMD2(Double(x), Double(z)), deep: 0.02, flat: 0.6) } }
        #expect(place(on: dug) == nil)
    }

    /// **It has all of its corners on the ground,** also where there is a ridge right ahead of them: it stands on one side of that, or not at all. Across it, it would rock.
    @Test func itDoesNotStandAcrossARidge() throws {
        let ahead = try #require(place()).middle
        var beside = 0
        for turn in stride(from: 0.0, to: .pi, by: .pi / 6) {
            let across = SIMD2(cos(turn), sin(turn)), ground = Ground.drawn { x, z in 20 - 0.28 * abs(simd_dot(SIMD2(x, z) - ahead, across)) }
            guard let trap = place(on: ground) else { continue }
            func height(_ x: Double, _ z: Double) -> Double { let at = trap.spot(x * Trap.half, z * Trap.half); return ground.height(atX: at.x, z: at.y) }
            let off = [SIMD2(1.0, 1), SIMD2(1, -1), SIMD2(1, 0), SIMD2(0, 1)].map { abs((height($0.x, $0.y) + height(-$0.x, -$0.y)) / 2 - height(0, 0)) }.max() ?? 1
            #expect(off < 0.07, "one corner of it is \(off) m off the ground, with the ridge turned by \(turn)")
            beside += 1
        }
        #expect(beside > 0, "or there is nothing to be seen here")
    }

    /// They get to where they kneel before it.
    @Test func nothingLiesBetweenThemAndIt() {
        let way = SIMD2(sin(0.7), cos(0.7)), side = SIMD2(way.y, -way.x)
        let log = stride(from: -1.5, through: 1.5, by: 0.25).map { let at = Self.here + way * 0.55 + side * $0; return Obstacle(x: at.x, z: at.y, radius: 0.13, top: 0.3) }
        #expect(place(among: log) == nil)
    }

    /// **Nor is there anything in the way of a hare,** on either side of it: it goes past the one that is nearer, and then to the front. Where something stands there it goes a little
    /// farther over. What is farther off does not matter.
    @Test(arguments: [-1.0, 1]) func aHareGetsPastEitherSideOfIt(side: Double) throws {
        let first = try #require(place())
        func among(_ out: Double) -> [Obstacle] { let at = first.spot(side * out, 0.75); return [Obstacle(x: at.x, z: at.y, radius: 0.15)] }
        #expect(place(among: among(0.85)).map { $0.place != first.place } == true)
        #expect(place(among: among(1.9))?.place == first.place)
    }

    /// Small plants grow through between the sticks. Whatever is higher makes way, and so does what lies there.
    @Test func whatGrowsThereMakesWay() {
        let trap = trap(x: 9, z: 9, yaw: 0.6)
        func fern(_ x: Double, _ z: Double) -> IslandThing { let at = trap.spot(x, z); return IslandThing(kind: .fern, x: at.x, z: at.y, turn: 0, scale: 1, variant: 0) }
        #expect(trap.covers(fern(0.3, 0.3)) && !trap.covers(fern(0, Trap.half + 2)))
        #expect(simd_distance(trap.nearest(to: trap.spot(0.1, 3)), trap.spot(0.1, Trap.half)) < 1e-9 && trap.away(from: trap.spot(0.1, -0.2)) < 1e-9)
    }

    /// **It can be had at every place where hares live on this island,** from nearly wherever somebody stands on that grass.
    @Test func thereIsRoomForOneWhereTheyLive() {
        let ground = HaresTests.island, homes = IslandDefinition.farshore02.hares
        var seldom: [String] = []
        for home in homes {
            var found = 0, tried = 0
            for (x, z) in [(0.0, 0.0), (2, 0), (-2, 0), (0, 2), (0, -2)] {
                let spot = home + SIMD2(x, z)
                guard ShelterRules.canBe(spot, on: ground.terrain, among: ground.obstacles) else { continue }
                for n in 0..<8 {
                    tried += 1
                    if TrapRules.place(from: spot, facing: Double(n) * .pi / 4, on: ground, homes: homes, traps: []) != nil { found += 1 }
                }
            }
            if Double(found) < 0.8 * Double(tried) || tried < 24 { seldom.append("\(home): \(found) of \(tried)") }
        }
        #expect(seldom.isEmpty, "\(seldom)")
    }
}
