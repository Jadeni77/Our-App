import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How a spear flies, and what it comes down in.
struct SpearRulesTests {
    /// Level grass, twenty metres up, or a hillside that rises toward +z, by so much for every metre.
    private static func ground(rising: Double = 0, trunks: [Obstacle] = []) -> SpearRules.Ground {
        SpearRules.Ground(terrain: Ground.drawn(seaLevel: 2) { _, z in 20 + (z - feet.y) * rising }, obstacles: Obstacles(trunks))
    }
    /// Where they stand, and the hand that throws.
    private static let feet = SIMD2(32.0, 14.0)
    private static func hand(on ground: SpearRules.Ground) -> SIMD3<Double> { SIMD3(feet.x, ground.terrain.height(atX: feet.x, z: feet.y) + 1.8, feet.y) }
    private static func deer(at away: Double, facing heading: Double, _ doing: Deer.Doing = .grazes(9)) -> Deer {
        Deer(id: 4, kind: .doe, herd: 0, place: feet + SIMD2(0, away), heading: heading, doing: doing)
    }
    private static func hare(at away: Double, facing heading: Double = 0.7, _ doing: Hare.Doing = .lies) -> Hare {
        Hare(id: 7, place: feet + SIMD2(0, away), heading: heading, doing: doing)
    }

    /// Thrown at that spot: where it ends, in what, how long that took, and how near it came to the spot.
    private static func thrown(at spot: SIMD3<Double>, on ground: SpearRules.Ground, among quarry: [any Quarry] = []) -> (hit: SpearRules.Hit?, end: SIMD3<Double>, seconds: Double, off: Double) {
        var spear = SpearRules.Flight(from: hand(on: ground), toward: spot), off = Double.infinity, seconds = 0.0
        while seconds < 6 {
            let was = spear.at
            let hit = spear.step(1.0 / 30, on: ground, among: quarry)
            let way = spear.at - was, far = max(simd_length(way), 1e-9), along = min(max(simd_dot(spot - was, way) / far, 0), far)
            off = min(off, simd_distance(spot, was + way / far * along))
            seconds += 1.0 / 30
            if let hit { return (hit.what, spear.at, seconds, off) }
        }
        return (nil, spear.at, seconds, off)
    }

    /// **It goes where it is aimed at.** However far that is, the throw makes up for what it drops on the way.
    @Test(arguments: [4.0, 8, 12, 18, 25, SpearRules.reach], [-0.12, 0, 0.12]) func itGetsToWhatItIsThrownAt(away: Double, rising: Double) {
        let ground = Self.ground(rising: rising), at = Self.feet + SIMD2(0, away)
        for up in [0.3, 0.8, 1.6] {
            let spot = SIMD3(at.x, ground.terrain.height(atX: at.x, z: at.y) + up, at.y)
            let (_, _, _, off) = Self.thrown(at: spot, on: ground)
            #expect(off < 0.05, "\(off) m beside it, \(up) m up")
        }
    }

    /// From where somebody gets who creeps: whichever way it stands, uphill and down.
    @Test(arguments: [5.0, 9, 14], [-0.15, 0, 0.15]) func aDeerThatStandsThereIsHit(away: Double, rising: Double) {
        let ground = Self.ground(rising: rising)
        for heading in stride(from: 0.0, to: 6.2, by: 0.7) {
            for doing in [Deer.Doing.grazes(9), .looks(1)] {
                let deer = Self.deer(at: away, facing: heading, doing)
                let spot = SpearRules.middle(of: deer, on: ground.terrain)
                #expect(Self.thrown(at: spot, on: ground, among: [deer]).hit == .deer(4), "\(heading) rad, \(doing)")
            }
        }
    }

    /// The way out of it is the way that the spear has come. One that lies there already is not hit again.
    @Test func itIsHitOnceAndFromWhereTheSpearComes() throws {
        let ground = Self.ground(), deer = Self.deer(at: 9, facing: 0.4), spot = SpearRules.middle(of: deer, on: ground.terrain)
        var spear = SpearRules.Flight(from: Self.hand(on: ground), toward: spot), into: SpearRules.Landing?, down = deer
        for _ in 0..<60 where into == nil { into = spear.step(1.0 / 30, on: ground, among: [deer]) }
        let landing = try #require(into), along = simd_dot(landing.out, simd_normalize(spear.velocity))
        #expect(landing.what == .deer(4) && along < -0.99, "\(landing), \(along)")
        down.doing = .falls(2)
        #expect(Self.thrown(at: spot, on: ground, among: [down]).hit == .ground)
    }

    /// Over its back and between its legs is beside it.
    @Test func besideItIsBesideIt() {
        let ground = Self.ground(), deer = Self.deer(at: 10, facing: .pi / 2)
        let middle = SpearRules.middle(of: deer, on: ground.terrain)
        #expect(Self.thrown(at: middle + SIMD3(0, 0.6, 0), on: ground, among: [deer]).hit != .deer(4))
        #expect(Self.thrown(at: middle - SIMD3(0, 0.55, 0), on: ground, among: [deer]).hit != .deer(4))
        #expect(Self.thrown(at: middle + SIMD3(1.1, 0, 0), on: ground, among: [deer]).hit != .deer(4))
        #expect(Self.thrown(at: middle - SIMD3(1.1, 0, 0), on: ground, among: [deer]).hit != .deer(4))
    }

    /// A hare is small, and most of the time it lies low. It is hit all the same by whoever aims at it, whatever it is at and wherever it looks.
    @Test(arguments: [3.0, 6, 9], [-0.2, 0, 0.2]) func aHareIsHitWhateverItDoes(away: Double, rising: Double) {
        let ground = Self.ground(rising: rising)
        for heading in stride(from: 0.0, to: 6.2, by: 0.7) {
            for doing in [Hare.Doing.sits(9), .nibbles(1), .listens(1), .hops(SIMD2(40, 40)), .lies] {
                let hare = Self.hare(at: away, facing: heading, doing)
                #expect(Self.thrown(at: SpearRules.middle(of: hare, on: ground.terrain), on: ground, among: [hare]).hit == .hare(7), "\(heading) rad, \(doing)")
            }
        }
    }

    /// A step beside it and over its ears it is the ground that is hit. And so it is where one lies that has been hit before, or was before it was taken.
    @Test func besideAHareIsBesideIt() {
        let ground = Self.ground()
        for doing in [Hare.Doing.lies, .sits(9), .listens(1)] {
            let hare = Self.hare(at: 7, facing: .pi / 2, doing), middle = SpearRules.middle(of: hare, on: ground.terrain)
            for off in [SIMD3(0.7, 0, 0), SIMD3(-0.7, 0, 0), SIMD3(0, 0.7, 0)] {
                #expect(Self.thrown(at: middle + off, on: ground, among: [hare]).hit == .ground, "\(doing), \(off)")
            }
        }
        for doing in [Hare.Doing.falls(0), .falls(9), .isGone(9)] {
            #expect(Self.thrown(at: SIMD3(32, 20.1, 21), on: ground, among: [Self.hare(at: 7, doing)]).hit == .ground, "\(doing)")
        }
    }

    /// It takes a moment to get there.
    @Test func itTakesAMomentToGetThere() {
        let ground = Self.ground()
        for (away, least, most) in [(6.0, 0.2, 0.5), (12, 0.5, 0.85), (20, 0.9, 1.4)] {
            let spot = SIMD3(Self.feet.x, 21, Self.feet.y + away)
            var spear = SpearRules.Flight(from: Self.hand(on: ground), toward: spot), seconds = 0.0
            while spear.at.z < spot.z, seconds < 3 {
                _ = spear.step(1.0 / 60, on: ground, among: [])
                seconds += 1.0 / 60
            }
            #expect(seconds > least && seconds < most, "\(seconds) s for \(away) m")
        }
    }

    /// So one that walks on is only hit from near: from farther off it comes down where they were. And one that runs is missed from anywhere.
    @Test(arguments: [(5.0, DeerRules.walk, true), (15, DeerRules.walk, false), (5, DeerRules.flight, false)]) func whoWalksOnIsMissed(away: Double, pace: Double, isHit: Bool) {
        let ground = Self.ground()
        var deer = Self.deer(at: away, facing: .pi / 2, .walks(SIMD2(60, 14))), into: SpearRules.Landing?
        var spear = SpearRules.Flight(from: Self.hand(on: ground), toward: SpearRules.middle(of: deer, on: ground.terrain))
        for _ in 0..<90 where into == nil {
            deer.place.x += pace / 30
            into = spear.step(1.0 / 30, on: ground, among: [deer])
        }
        #expect(into?.what == (isHit ? .deer(4) : .ground))
    }

    /// A trunk that stands in the way has it, and so has what is left of one, if it is high enough. A fire has stones round it, and what else they build is of wood.
    @Test func whatIsInTheWayHasIt() {
        let trunk = Obstacle(x: 32, z: 20, radius: 0.25), low = Obstacle(x: 32, z: 20, radius: 0.5, top: 0.4), high = Obstacle(x: 32, z: 20, radius: 0.5, top: 2.4)
        let deer = Self.deer(at: 10, facing: .pi / 2)
        func hit(_ obstacle: Obstacle) -> SpearRules.Hit? {
            let ground = Self.ground(trunks: [obstacle])
            return Self.thrown(at: SpearRules.middle(of: deer, on: ground.terrain), on: ground, among: [deer]).hit
        }
        #expect(hit(trunk) == .wood)
        #expect(hit(high) == .wood)
        #expect(hit(low) == .deer(4))
        var ground = Self.ground()
        for isStone in [true, false] {
            ground.obstacles.built = [Obstacle(x: 32, z: 20, radius: 0.6, top: 0.3, isStone: isStone)]
            #expect(Self.thrown(at: SIMD3(32, 20.05, 19.9), on: ground).hit == (isStone ? .stone : .wood))
        }
    }

    /// From above it comes down on top of a stump, and level it gets into the side of it.
    @Test func ontoAStumpOrAgainstIt() throws {
        let ground = Self.ground(trunks: [Obstacle(x: 32, z: 20, radius: 0.5, top: 0.4)])
        let onto = try #require(ground.hit(SIMD3(32.1, 20.5, 20), SIMD3(32.1, 20.3, 20.05)))
        #expect(onto.what == .wood && onto.out == SIMD3(0, 1, 0) && abs(onto.at.y - 20.4) < 1e-3, "\(onto)")
        let against = try #require(ground.hit(SIMD3(32, 20.2, 19.45), SIMD3(32, 20.2, 19.55)))
        #expect(against.what == .wood && against.out == SIMD3(0, 0, -1) && abs(against.at.z - 19.5) < 1e-3, "\(against)")
    }

    /// The sea has it where that is deep. Through water that nobody gets wet knees in it is in the ground.
    @Test(arguments: [(1.0, SpearRules.Hit.sea, 20.0), (0.2, .ground, 19.8)]) func theSeaHasItWhereItIsDeep(deep: Double, what: SpearRules.Hit, high: Double) throws {
        let ground = SpearRules.Ground(terrain: Ground.drawn(seaLevel: 20) { _, _ in 20 - deep }, obstacles: .none)
        let into = try #require(ground.hit(SIMD3(32, 20.3, 20), SIMD3(32, 18, 21)))
        #expect(into.what == what && abs(into.at.y - high) < 0.01, "\(into)")
    }

    /// Of a rock there is what is to be seen of it. What is under the ground stops nothing.
    @Test(arguments: [(-0.3, SpearRules.Hit.ground), (0.1, .stone)]) func aRockIsThereAsFarAsItIsToBeSeen(high: Double, what: SpearRules.Hit) throws {
        let rock = IslandThing(kind: .rock, x: 32, z: 20, turn: 0, scale: 1, variant: 0), flat = Skins.Shape([SIMD3(-1, 0, -1), SIMD3(1, 0, -1), SIMD3(0, 0, 1)], [0, 1, 2])
        var ground = Self.ground(trunks: [rock.obstacle])
        ground.skins = Skins([(thing: rock, stance: simd_float4x4(translation: SIMD3(32, Float(20 + high), 20)), what: .stone, shape: 0)], shapes: [flat])
        let into = try #require(ground.hit(SIMD3(32, 20.2, 20), SIMD3(32, 19.5, 20)))
        #expect(into.what == what && abs(into.at.y - 20 - max(high, 0)) < 0.01, "\(into)")
    }

    /// Where the ground is rock it does not get into that either.
    @Test(arguments: [(0.3, SpearRules.Hit.ground), (1.5, .stone)]) func whereItIsSteepItIsRock(rising: Double, what: SpearRules.Hit) throws {
        var ground = Self.ground(rising: rising)
        ground.cover = GroundCover(width: 1, reach: 64, wood: [0], rock: [255])
        let high = ground.terrain.height(atX: 32, z: 24)
        #expect(try #require(ground.hit(SIMD3(32, high + 0.1, 24), SIMD3(32, high - 0.1, 24))).what == what)
    }

    /// Wherever it is thrown it comes down, and not far beyond where anything can be aimed at.
    @Test(arguments: [-0.4, 0, 0.3, 0.8, 1.3]) func itComesDown(up: Double) {
        let ground = Self.ground(), way = SIMD3(sin(0.4) * cos(up), sin(up), cos(0.4) * cos(up))
        let (hit, end, _, _) = Self.thrown(at: Self.hand(on: ground) + way * 30, on: ground)
        #expect(hit == .ground)
        #expect(abs(end.y - 20) < 0.15, "\(end.y - 20) m over the ground")
        #expect(simd_distance(SIMD2(end.x, end.z), Self.feet) < 45)
    }

    // MARK: - What the dot is on

    /// The view is from behind their shoulder. What is between the two of them is not what they aim at.
    @Test func theDotIsOnTheFirstThingInFrontOfThem() {
        let post = Obstacle(x: 32.6, z: 13, radius: 0.2), trunk = Obstacle(x: 32.6, z: 26, radius: 0.3)
        let ground = Self.ground(trunks: [post, trunk]), eye = SIMD3(32.6, 21.7, 11.5), deer = Self.deer(at: 8, facing: .pi / 2)
        let level = SpearRules.sight(from: eye, along: SIMD3(0, 0, 1), past: Self.feet, on: ground, among: [])
        #expect(level.on == .wood && abs(level.at.z - 25.7) < 0.11, "\(level)")
        let down = SpearRules.sight(from: eye, along: simd_normalize(SIMD3(0, -0.17, 1)), past: Self.feet, on: ground, among: [])
        #expect(down.on == .ground && abs(down.at.y - 20) < 0.05 && abs(down.at.z - 21.5) < 0.4, "\(down)")
        let middle = SpearRules.middle(of: deer, on: ground.terrain)
        let animal = SpearRules.sight(from: eye, along: simd_normalize(middle - eye), past: Self.feet, on: ground, among: [deer])
        #expect(animal.on == .deer(4) && simd_distance(animal.at, middle) < 0.4, "\(animal)")
        let hare = Self.hare(at: 6), low = SpearRules.middle(of: hare, on: ground.terrain)
        let small = SpearRules.sight(from: eye, along: simd_normalize(low - eye), past: Self.feet, on: ground, among: [deer, hare])
        #expect(small.on == .hare(7) && simd_distance(small.at, low) < 0.3, "\(small)")
        let sky = SpearRules.sight(from: eye, along: simd_normalize(SIMD3(0.4, 0.5, 1)), past: Self.feet, on: ground, among: [])
        #expect(sky.on == nil && abs(simd_distance(sky.at, eye) - SpearRules.reach) < 1, "\(sky)")
    }

    /// What the dot is on is what the spear gets to, although it does not start from where the view does. That goes for all of an animal, but for a hair's breadth
    /// at its very edge.
    @Test(arguments: [4.0, 9, 14]) func theSpearGoesWhereTheDotIs(away: Double) {
        let ground = Self.ground(), eye = SIMD3(32.62, 21.6, 11.9)
        for quarry in [Self.deer(at: away, facing: 1.2), Self.hare(at: away), Self.hare(at: away, .listens(1))] as [any Quarry] {
            let middle = SpearRules.middle(of: quarry, on: ground.terrain), way = simd_normalize(middle - eye)
            let side = simd_normalize(simd_cross(way, SIMD3(0, 1, 0))), up = simd_cross(side, way)
            var seen = 0, missed = 0
            for a in stride(from: -0.1, through: 0.1, by: 0.005) {
                for b in stride(from: -0.1, through: 0.1, by: 0.005) {
                    let dot = SpearRules.sight(from: eye, along: simd_normalize(way + side * a + up * b), past: Self.feet, on: ground, among: [quarry])
                    guard dot.on == quarry.hit else { continue }
                    seen += 1
                    if Self.thrown(at: dot.at, on: ground, among: [quarry]).hit != quarry.hit { missed += 1 }
                }
            }
            #expect(seen > 20 && missed * 25 < seen, "\(quarry.hit): \(missed) of \(seen) missed")
        }
    }

    // MARK: - Where it lies

    /// In the sea it comes ashore, on the side that it was thrown from.
    @Test func inTheSeaItComesAshore() {
        // The ground goes down toward −z, and into the sea.
        let ground = SpearRules.Ground(terrain: Ground.drawn(seaLevel: 2) { _, z in (z - 14) * 0.5 }, obstacles: .none), far = SIMD2(32.0, 6.0)
        #expect(ground.terrain.height(atX: far.x, z: far.y) < 1)
        let rest = SpearRules.rest(far, from: SIMD2(32, 30), on: ground), high = ground.terrain.height(atX: rest.x, z: rest.y)
        #expect(high > 1.7 && high < 3, "\(high) m, and the sea is at 2")
        #expect(SpearRules.rest(SIMD2(30, 40), from: SIMD2(32, 30), on: ground) == SIMD2(30, 40))
    }

    /// A hole with one gap in it, twenty centimetres wider than a body: from some spots in there a way out through that is found, and from others none. What lies there is
    /// not left there, because nobody finds it either.
    @Test func throughAGapThatNobodyFindsNobodyGetsToIt() {
        let middle = SIMD2(30.0, 30.0), first: Double = atan2(1.1, 2.6), last: Double = 2 * .pi - atan2(0.7, 2.6)
        var round = [SIMD2(2.6, 1.1), SIMD2(2.6, -0.7)]
        for n in 1..<17 {
            let way: Double = first + (last - first) * Double(n) / 17
            round.append(SIMD2(cos(way), sin(way)) * 2.7)
        }
        let ground = Self.ground(trunks: round.map { off in Obstacle(x: middle.x + off.x, z: middle.y + off.y, radius: 0.5, top: 9) })
        func leadsOut(_ z: Double) -> Bool { LocomotionRules.leadsAnywhere(fromX: middle.x, z: z, on: ground.terrain, among: ground.obstacles, trying: 0.5) }
        #expect(!leadsOut(middle.y))
        #expect(leadsOut(middle.y + 0.2))
        let rest = SpearRules.rest(middle, from: SIMD2(30, 40), on: ground)
        #expect(simd_distance(rest, middle) > 3, "it is \(simd_distance(rest, middle)) m from the middle of it")
        #expect(rest.y < 35, "and as near to that as they get: \(rest)")
    }
}
