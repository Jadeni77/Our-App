import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Where something that flies gets into a trunk, a rock or a log: where there is one to be seen.
@MainActor
struct SkinsTests {
    private static let ground = Ground.drawn { x, _ in 20 + x * 0.1 }
    private static func thing(_ kind: IslandThing.Kind, scale: Double, variant: Int = 0) -> IslandThing { IslandThing(kind: kind, x: 32, z: 32, turn: 0.7, scale: scale, variant: variant) }
    /// Nothing but that, in the middle of a hillside, and what it looks like there. If it is `gone` there is only the look.
    private static func ground(with thing: IslandThing, gone: Bool = false) throws -> SpearRules.Ground {
        let pack = try #require(Handy.island).pack
        return SpearRules.Ground(terrain: ground, obstacles: gone ? .none : Obstacles([thing.obstacle]), skins: Skins([thing], on: ground, pack))
    }
    /// Its corners, in the world.
    private static func corners(of thing: IslandThing, _ name: String) throws -> [SIMD3<Double>] {
        let mesh = try #require(Handy.island?.pack.mesh(name)), stance = thing.stance(on: ground)
        return mesh.points.map { SIMD3<Double>(simd_make_float3(stance * SIMD4($0, 1))) }
    }
    /// Level at `middle`, so far above the ground there, from all sides and from so far off to as far behind it: what it got into, and where.
    private static func hits(on ground: SpearRules.Ground, at middle: SIMD2<Double>, up: Double, from far: Double = 3) -> [(way: SIMD3<Double>, into: SpearRules.Landing?)] {
        (0..<16).map { n in
            let turn = Double(n) * .pi / 8, way = SIMD3(sin(turn), 0, cos(turn)), from = SIMD3(middle.x, Self.ground.height(atX: middle.x, z: middle.y) + up, middle.y) - way * far
            // In steps that are as short as those of a spear.
            for i in 0..<Int((2 * far / 0.1).rounded()) {
                if let into = ground.hit(from + way * (Double(i) * 0.1), from + way * (Double(i + 1) * 0.1)) { return (way, into) }
            }
            return (way, nil)
        }
    }

    /// **It gets into the bark that is to be seen**, and not into the air around it: what somebody walks into is twice as wide.
    @Test(arguments: [0.5, 1.2, 1.9, 2.6]) func aTreeIsAsThickAsItLooks(up: Double) throws {
        let tree = Self.thing(.tall, scale: 1.9), ground = try Self.ground(with: tree), foot = SIMD2(tree.x, tree.z), high = Self.ground.height(atX: 32, z: 32) + up
        // Its trunk there: that is where most of the corners are that are not a twig's.
        let near = try Self.corners(of: tree, "tall-wood").filter { abs($0.y - high) < 0.12 && simd_distance(SIMD2($0.x, $0.z), foot) < 0.75 }
        let middle = near.reduce(SIMD2<Double>.zero) { $0 + SIMD2($1.x, $1.z) } / Double(max(near.count, 1))
        for (way, into) in Self.hits(on: ground, at: middle, up: up) {
            let into = try #require(into, "\(up) m up, along \(way)"), off = near.map { simd_distance($0, into.at) }.min() ?? 9
            #expect(into.what == .wood && off < 0.16, "\(off) m from the nearest corner of its bark")
            #expect(simd_distance(SIMD2(into.at.x, into.at.z), middle) < 0.32)
            #expect(simd_dot(into.out, way) < 0 && abs(simd_length(into.out) - 1) < 1e-4, "that is not out of it: \(into.out)")
        }
    }

    /// Up there it has bent away from the round that its foot is in, and that is air.
    @Test func whereATreeBendsAwayThereIsNone() throws {
        let tree = Self.thing(.tall, scale: 1.9), ground = try Self.ground(with: tree), high = Self.ground.height(atX: 32, z: 32) + 2.6
        let near = try Self.corners(of: tree, "tall-wood").filter { abs($0.y - high) < 0.12 && simd_distance(SIMD2($0.x, $0.z), SIMD2(32, 32)) < 0.75 }
        let middle = near.reduce(SIMD2<Double>.zero) { $0 + SIMD2($1.x, $1.z) } / Double(max(near.count, 1)), beside = SIMD2(32.0, 32.0) - simd_normalize(middle - SIMD2(32, 32)) * 0.2
        #expect(simd_distance(beside, SIMD2(32, 32)) < tree.girth)
        let through = Self.hits(on: ground, at: beside, up: 2.6, from: 0.1)
        #expect(through.allSatisfy { $0.into == nil }, "\(through.filter { $0.into != nil }.count) of 16")
    }

    /// However long the step is, it is the near side of it that it gets into.
    @Test func itIsTheFirstThingOnTheWay() throws {
        let tree = Self.thing(.tall, scale: 1.9), ground = try Self.ground(with: tree), middle = SIMD3(32, Self.ground.height(atX: 32, z: 32) + 0.5, 32)
        for (way, into) in Self.hits(on: ground, at: SIMD2(32, 32), up: 0.5, from: 1) {
            let into = try #require(into, "along \(way)"), whole = try #require(ground.skins.hit(middle - way, middle + way, among: ground.obstacles, in: Earthwork())?.into, "along \(way)")
            #expect(simd_distance(whole.at, into.at) < 0.01, "\(simd_distance(whole.at, into.at)) m apart along \(way)")
        }
    }

    /// Things are looked up by the square that they are in. One that begins right behind the edge of the next square is there for whoever comes over it.
    @Test func whatIsInTheNextSquareIsThere() throws {
        // A post with four sides, one of its edges ahead, and four centimetres behind the edge of a square.
        let foot: [SIMD2<Float>] = [SIMD2(-0.5, 0), SIMD2(0, 0.5), SIMD2(0.5, 0), SIMD2(0, -0.5)], points = foot.map { SIMD3($0.x, 0, $0.y) } + foot.map { SIMD3($0.x, 2, $0.y) }
        let sides = (0..<4).flatMap { (n: Int) -> [UInt32] in let next = (n + 1) % 4; return [n, next, n + 4, next, next + 4, n + 4].map { UInt32($0) } }
        let post = IslandThing(kind: .rock, x: 32.54, z: 34, turn: 0, scale: 1, variant: 0), stance = simd_float4x4(translation: SIMD3(32.54, 0, 34))
        let skins = Skins([(thing: post, stance: stance, what: SpearRules.Hit.stone, shape: 0)], shapes: [Skins.Shape(points, sides)])
        let hit = try #require(skins.hit(SIMD3(31.95, 1, 34.01), SIMD3(32.10, 1, 34.01), among: Obstacles([post.obstacle]), in: Earthwork()))
        #expect(abs(hit.into.at.x - 32.05) < 0.001, "\(hit.into.at)")
    }

    /// A rock is longer than it is wide, and lies with the slope.
    @Test(arguments: 0..<6) func aRockIsAsLongAsItLooks(variant: Int) throws {
        let rock = Self.thing(.rock, scale: 1, variant: variant), ground = try Self.ground(with: rock), corners = try Self.corners(of: rock, "rock\(variant)")
        var far = 0.0
        for (way, into) in Self.hits(on: ground, at: SIMD2(32, 32), up: 0.3) {
            let into = try #require(into, "along \(way)")
            #expect(into.what == .stone || into.what == .ground)
            guard into.what == .stone else { continue }
            #expect((corners.map { simd_distance($0, into.at) }.min() ?? 9) < 0.25)
            far = max(far, simd_distance(SIMD2(into.at.x, into.at.z), SIMD2(32, 32)))
        }
        #expect(far > (variant == 2 || variant == 3 ? 0.9 : 1.15), "nowhere more than \(far) m from the middle of it")
    }

    /// One that nobody has to go round is there all the same.
    @Test func aSmallRockIsOneToo() throws {
        let rock = Self.thing(.rock, scale: 0.3), ground = try Self.ground(with: rock, gone: true)
        #expect(rock.girth == 0)
        let into = Self.hits(on: ground, at: SIMD2(32, 32), up: 0.12, from: 1)
        #expect(into.contains { $0.into?.what == .stone })
    }

    /// Nobody goes round it, so somebody may dig there. It goes with the earth, and does not come back when that does.
    @Test func aSmallRockThatIsDugUpIsGone() throws {
        var ground = try Self.ground(with: Self.thing(.rock, scale: 0.3), gone: true)
        ground.terrain.dig(SIMD2(32, 32), deep: 0.3)
        for isFilled in [false, true] {
            if isFilled { ground.terrain.fill() }
            let into = Self.hits(on: ground, at: SIMD2(32, 32), up: 0.12, from: 1).compactMap(\.into)
            #expect(into.allSatisfy { $0.what != .stone }, "\(into.filter { $0.what == .stone }.count) of 16")
        }
    }

    /// A trunk that has lain there for years is wood, and nobody sees a spear stop in a bush.
    @Test func aLogIsWoodAndABushIsNothing() throws {
        let log = try Self.ground(with: Self.thing(.log, scale: 1)), bush = Self.thing(.bush, scale: 1.2), among = try Self.ground(with: bush)
        #expect(Self.hits(on: log, at: SIMD2(32, 32), up: 0.35).allSatisfy { $0.into?.what == .wood || $0.into?.what == .ground })
        #expect(Self.hits(on: log, at: SIMD2(32, 32), up: 0.35).contains { $0.into?.what == .wood })
        #expect(bush.girth > 0 && Self.hits(on: among, at: SIMD2(32, 32), up: 0.8, from: 1).allSatisfy { $0.into == nil })
    }

    /// Once it is cut down there is none, and what is left of it is as round as it is to walk into.
    @Test func whatIsCutDownIsGone() throws {
        let tree = Self.thing(.tall, scale: 1.9)
        var ground = try Self.ground(with: tree, gone: true)
        #expect(Self.hits(on: ground, at: SIMD2(32, 32), up: 1.2, from: 1).allSatisfy { $0.into == nil })
        ground.obstacles.add(Obstacle(x: tree.x, z: tree.z, radius: tree.girth, top: 0.7))
        #expect(Self.hits(on: ground, at: SIMD2(32, 32), up: 1.2, from: 1).allSatisfy { $0.into == nil })
        for (way, into) in Self.hits(on: ground, at: SIMD2(32, 32), up: 0.5, from: 1) {
            let into = try #require(into, "along \(way)")
            #expect(into.what == .wood && abs(simd_distance(SIMD2(into.at.x, into.at.z), SIMD2(32, 32)) - tree.girth) < 0.02)
            #expect(simd_dot(into.out, way) < -0.99)
        }
    }

    /// On all of the island, wherever anybody looks: that is asked for with every picture as long as somebody aims.
    @Test func itTakesNoTime() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), things = IslandThings.load(terrain.definition, from: .module), pack = try #require(Handy.island).pack
        let ground = SpearRules.Ground(terrain: terrain, obstacles: Obstacles(things.map(\.obstacle)), skins: Skins(things, on: terrain, pack))
        var seconds = 0.0, most = 0.0
        for n in 0..<200 {
            let at = SIMD2(200 + Double(n % 20) * 9, 220 + Double(n / 20) * 9), turn = Double(n) * 0.7, eye = SIMD3(at.x, terrain.height(atX: at.x, z: at.y) + 1.9, at.y), begun = Date()
            _ = SpearRules.sight(from: eye, along: SIMD3(sin(turn), -0.03, cos(turn)), past: at, on: ground, among: [])
            let took = Date().timeIntervalSince(begun)
            (seconds, most) = (seconds + took, max(most, took))
        }
        #expect(seconds / 200 < 0.002, "\(seconds / 200 * 1000) ms, and \(most * 1000) at the most")
    }
}
