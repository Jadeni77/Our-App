import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// How a spear is to be seen from when it has left a hand: in the air, in what it came down in, and where it lies.
@MainActor
struct ThrownSpearTests {
    /// Somebody who has just thrown one, and what becomes of it.
    @MainActor private final class Throw {
        static let frame = 1.0 / 30, feet = SIMD2(32.0, 14.0)
        let spear = ThrownSpear(nil), mark: SIMD3<Double>
        var ground: SpearRules.Ground
        private(set) var events: [(what: ThrownSpear.Event, at: Double)] = []
        /// How it was in every picture, and after how many seconds.
        private(set) var looks: [simd_float4x4] = []
        private(set) var time = 0.0
        var landing: SpearRules.Landing? { events.lazy.compactMap { if case .hits(let into) = $0.what { into } else { nil } }.first }
        var lies: [(spot: SIMD2<Double>, at: Double)] { events.compactMap { event in if case .lies(let spot) = event.what { (spot, event.at) } else { nil } } }
        var point: SIMD3<Double> { Throw.at(spear.lie, 2 * half) }
        var end: SIMD3<Double> { Throw.at(spear.lie, 0) }
        /// From the blunt end to the point.
        var way: SIMD3<Double> { simd_normalize(point - end) }
        let half = Double(Spear.long) / 2

        init(at mark: SIMD3<Double>, on ground: SpearRules.Ground) {
            (self.mark, self.ground) = (mark, ground)
            let hand = SIMD3(Self.feet.x + 0.3, ground.terrain.height(atX: Self.feet.x, z: Self.feet.y) + 1.8, Self.feet.y + 0.3), way = simd_normalize(mark - hand)
            let lie = simd_float4x4(translation: SIMD3<Float>(hand - way * Double(Spear.grip))) * simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(way)))
            spear.fly(from: lie, toward: mark, by: Self.feet)
            looks = [spear.lie]
        }
        static func at(_ lie: simd_float4x4, _ up: Double) -> SIMD3<Double> { SIMD3<Double>(simd_make_float3(lie * SIMD4(0, Float(up), 0, 1))) }

        @discardableResult func go(_ seconds: Double, among quarry: [any Quarry] = [], until isEnough: (Throw) -> Bool = { _ in false }) -> Throw {
            for _ in 0..<Int((seconds / Self.frame).rounded()) where !isEnough(self) {
                time += Self.frame
                events += spear.step(Self.frame, on: ground, among: quarry).map { ($0, time) }
                looks.append(spear.lie)
            }
            return self
        }
        /// How fast either end of it ever was between two pictures from the `n`th on, in metres a second.
        func fastest(from n: Int = 1) -> Double {
            (max(n, 1)..<looks.count).flatMap { i in [0, 2 * half].map { simd_distance(Self.at(looks[i], $0), Self.at(looks[i - 1], $0)) / Self.frame } }.max() ?? 0
        }
        /// How far all of it is over the ground there, from one end to the other, and the least of it.
        var overs: [Double] { stride(from: 0.0, through: 2 * half, by: 0.05).map { let at = Self.at(spear.lie, $0); return at.y - ground.terrain.height(atX: at.x, z: at.z) } }
        var over: Double { overs.min()! }
    }
    private static func ground(rising: Double = 0, sea: Double = 2, with things: [IslandThing] = [], _ more: [Obstacle] = []) throws -> SpearRules.Ground {
        let terrain = Ground.drawn(seaLevel: sea) { _, z in 20 + (z - 14) * rising }
        return SpearRules.Ground(terrain: terrain, obstacles: Obstacles(things.map(\.obstacle) + more), skins: Skins(things, on: terrain, try #require(Handy.island).pack))
    }
    /// Where the middle of a trunk is at a height, as it stands there.
    private static func middle(of tree: IslandThing, at height: Double, on terrain: Terrain) throws -> SIMD2<Double> {
        let pack = try #require(Handy.island).pack, stance = tree.stance(on: terrain)
        var sum = SIMD2<Double>.zero, count = 0.0
        for point in try #require(pack.mesh("tall-wood")).points {
            let at = SIMD3<Double>(simd_make_float3(stance * SIMD4<Float>(point, 1)))
            guard abs(at.y - height) < 0.12, hypot(at.x - tree.x, at.z - tree.z) < 0.9 else { continue }
            sum += SIMD2(at.x, at.z)
            count += 1
        }
        try #require(count > 3)
        return sum / count
    }
    private static func thing(_ kind: IslandThing.Kind, away: Double = 8, scale: Double = 1.9, variant: Int = 0) -> IslandThing { IslandThing(kind: kind, x: 32, z: 14 + away, turn: 0.7, scale: scale, variant: variant) }

    // MARK: - In the air

    /// It flies point first, from where their hand was, and nowhere does it jump.
    @Test(arguments: [(6.0, 0.4), (16, 1.0), (24, 6)]) func itFliesPointFirst(to: (away: Double, up: Double)) throws {
        let thrown = Throw(at: SIMD3(32, 20 + to.up, 14 + to.away), on: try Self.ground()).go(4) { $0.landing != nil }
        #expect(thrown.landing != nil && thrown.looks.count > 5)
        for i in 3..<max(thrown.looks.count - 1, 4) {
            let (now, was) = (Throw.at(thrown.looks[i], 1.66), Throw.at(thrown.looks[i - 1], 1.66)), way = simd_normalize(now - Throw.at(thrown.looks[i], 0))
            #expect(simd_dot(way, simd_normalize(now - was)) > 0.99, "in picture \(i)")
        }
        #expect(thrown.fastest() < 27, "\(thrown.fastest()) m/s")
        #expect(!thrown.spear.isHidden)
    }

    // MARK: - In the ground

    /// **It stands in the ground, on level ground and on a hillside**: its point is in there and nothing else of it, and its shaft is up.
    @Test(arguments: [-0.35, 0, 0.35], [5.0, 11, 20]) func itStandsInTheGround(rising: Double, away: Double) throws {
        let ground = try Self.ground(rising: rising), at = SIMD2(32, 14 + away), high = ground.terrain.height(atX: at.x, z: at.y)
        let thrown = Throw(at: SIMD3(at.x, high, at.y), on: ground).go(6)
        #expect(thrown.landing?.what == .ground)
        let under = ground.terrain.height(atX: thrown.point.x, z: thrown.point.z) - thrown.point.y, up = SIMD3<Double>(ground.terrain.up(atX: at.x, z: at.y))
        #expect((0.05...0.12).contains(under), "its point is \(under) m under")
        #expect(asin(-simd_dot(thrown.way, up)) > 0.68, "it stands \(asin(-simd_dot(thrown.way, up))) rad off the ground")
        #expect(thrown.end.y > ground.terrain.height(atX: thrown.end.x, z: thrown.end.z) + 0.8)
        #expect(simd_dot(thrown.way, SIMD3(0, 0, 1)) > 0.2, "and it still points where it flew")
        try #require(thrown.lies.count == 1)
        #expect(simd_distance(thrown.lies[0].spot, at) < 0.3)
    }

    /// It quivers for a moment, and then nothing of it moves any more.
    @Test func itComesToRest() throws {
        let ground = try Self.ground(), thrown = Throw(at: SIMD3(32, 20, 24), on: ground).go(4) { $0.landing != nil }, first = thrown.looks.count
        thrown.go(0.5)
        let ends = thrown.looks[(first + 3)...].map { Throw.at($0, 0).y }
        #expect((ends.max()! - ends.min()!) > 0.03, "and it did not move at all")
        #expect(thrown.fastest(from: first) < 14, "\(thrown.fastest(from: first)) m/s")
        thrown.go(1.5)
        let last = thrown.spear.lie
        thrown.go(0.5)
        #expect(simd_distance(Throw.at(last, 0), thrown.end) < 0.001)
    }

    /// **It goes down with the ground**, and up with it, wherever somebody digs: where it stands, and where it lies.
    @Test(arguments: [true, false], [0.5, -0.5]) func itGoesDownWithTheGround(stands: Bool, deep: Double) throws {
        let thrown = Throw(at: SIMD3(32, 20, 24), on: try Self.ground()).go(3)
        if !stands { _ = thrown.spear.lie(on: thrown.ground) }
        thrown.go(0.1)
        let (was, over) = (thrown.spear.lie, stands ? thrown.over : thrown.overs.max()!), spot = SIMD2(thrown.spear.top.x, thrown.spear.top.z)
        /// How far any end of it is from where it was.
        func off() -> Float { [0, Spear.long].map { up in simd_distance(simd_make_float3(thrown.spear.lie * SIMD4(0, up, 0, 1)), simd_make_float3(was * SIMD4(0, up, 0, 1))) }.max()! }
        thrown.ground.terrain.dig(spot + SIMD2(-12, 9), deep: deep)
        thrown.spear.settle(on: thrown.ground.terrain)
        #expect(off() < 0.001, "somebody digs somewhere else, and it goes \(off()) m")
        thrown.ground.terrain.dig(stands ? SIMD2(thrown.point.x, thrown.point.z) : spot, deep: deep, flat: 1.4)
        thrown.spear.settle(on: thrown.ground.terrain)
        thrown.go(0.1)
        let now = stands ? thrown.over : thrown.overs.max()!
        #expect(abs(now - over) < 0.02, "it was \(over) m over the ground, and is \(now) m now")
        #expect(abs(Double(thrown.spear.lie.columns.3.y - was.columns.3.y) + deep) < 0.02)
        #expect(simd_distance(SIMD2(thrown.spear.top.x, thrown.spear.top.z), spot) < 0.02, "it is not anywhere else")
        #expect(thrown.lies.count == 1)
    }

    // MARK: - In wood

    /// **In a trunk it sticks where there is one**, and stays there within reach of a hand.
    @Test(arguments: [0.7, 1.2, 1.7]) func itSticksInATrunk(up: Double) throws {
        let tree = Self.thing(.tall), ground = try Self.ground(with: [tree]), middle = try Self.middle(of: tree, at: 20 + up, on: ground.terrain)
        let thrown = Throw(at: SIMD3(middle.x, 20 + up, middle.y), on: ground).go(4)
        #expect(thrown.landing?.what == .wood)
        let point = SIMD2(thrown.point.x, thrown.point.z), outside = Throw.at(thrown.spear.lie, 1.66 - 0.2)
        #expect(simd_distance(point, middle) < 0.17, "its point is in the trunk")
        #expect(simd_distance(SIMD2(outside.x, outside.z), middle) > 0.15, "and the rest of it is not")
        #expect(abs(thrown.point.y - 20 - up) < 0.1 && thrown.way.z > 0.9 && thrown.way.y > -0.2)
        #expect(thrown.lies.count == 1 && thrown.over > 0.2)
        // Whatever somebody does to the ground: it is in the tree.
        let was = thrown.spear.lie
        thrown.ground.terrain.dig(SIMD2(40, 40), deep: 0.5)
        thrown.spear.settle(on: thrown.ground.terrain)
        #expect(thrown.spear.lie == was)
    }

    /// One that only brushes the bark falls down beside the tree.
    @Test func whatOnlyBrushesATrunkDoesNotStayInIt() throws {
        var stays = 0, falls = 0
        for turn in stride(from: 0.0, to: 1.5, by: 0.3) {
            let tree = IslandThing(kind: .tall, x: 32, z: 22, turn: turn, scale: 1.9, variant: 0), ground = try Self.ground(with: [tree]), middle = try Self.middle(of: tree, at: 21.2, on: ground.terrain)
            for n in -16...16 {
                let thrown = Throw(at: SIMD3(middle.x + Double(n) * 0.0125, 21.2, middle.y), on: ground).go(4) { $0.landing != nil }
                guard let into = thrown.landing, into.what == .wood else { continue }
                let against = -simd_dot(thrown.way, into.out)
                guard abs(against - 0.3) > 0.03 else { continue }
                let isUp = thrown.go(3).point.y > 21
                #expect(isUp == (against > 0.3), "\(n) with \(turn): \(against) against it")
                (stays, falls) = (stays + (isUp ? 1 : 0), falls + (isUp ? 0 : 1))
            }
        }
        #expect(stays > 50 && falls > 2, "\(stays) stay and \(falls) fall")
    }

    /// Higher up nobody would get it again: it comes out and falls to the foot of the tree, and does not lie in that.
    @Test func fromHighUpItComesDown() throws {
        let tree = Self.thing(.tall), ground = try Self.ground(with: [tree]), middle = try Self.middle(of: tree, at: 23, on: ground.terrain)
        let thrown = Throw(at: SIMD3(middle.x, 23, middle.y), on: ground).go(1) { $0.landing != nil }
        #expect(thrown.landing?.what == .wood && thrown.lies.isEmpty)
        thrown.go(0.5)
        #expect(thrown.point.y > 22.5 && thrown.lies.isEmpty, "it is still up there")
        let falls = thrown.looks.count
        thrown.go(3)
        let over = thrown.over - Double(Spear.thick) / 2
        #expect(thrown.lies.count == 1 && abs(over) < 0.01, "\(over) m over the ground")
        #expect(abs(thrown.way.y) < 0.05 && thrown.fastest(from: falls) < 12)
        for part in stride(from: 0.0, through: 1.6, by: 0.2) {
            let at = Throw.at(thrown.spear.lie, part)
            #expect(ground.obstacles.isClear(x: at.x, z: at.z, radius: 0), "it lies in the tree")
        }
        #expect(simd_distance(thrown.lies[0].spot, SIMD2(32, 22)) < 2.2)
    }

    /// Nor across anything else that stands there.
    @Test func itLiesWhereThereIsRoomForIt() throws {
        let tree = Self.thing(.tall), middle = try Self.middle(of: tree, at: 23, on: Self.ground().terrain)
        /// All of it, seen from above.
        func lies(_ more: [Obstacle] = []) throws -> [SIMD2<Double>] {
            let thrown = Throw(at: SIMD3(middle.x, 23, middle.y), on: try Self.ground(with: [tree], more)).go(5)
            try #require(thrown.landing?.what == .wood && thrown.lies.count == 1)
            return stride(from: 0.0, through: 1.65, by: 0.05).map { let at = Throw.at(thrown.spear.lie, $0); return SIMD2(at.x, at.z) }
        }
        for part in [4, 16, 28] {
            let stump = try lies()[part], near = try lies([Obstacle(x: stump.x, z: stump.y, radius: 0.15, top: 0.6)]).map { simd_distance($0, stump) }.min()!
            #expect(near > 0.15, "it is \(near) m from the middle of a stump")
        }
    }

    /// **It does not stay in the air**: when the tree that it is in is cut down, or the log carried off, it comes down there. Nothing else that goes makes a difference to it.
    @Test(arguments: [true, false]) func withoutThatWoodItComesDown(isATree: Bool) throws {
        let tree = Self.thing(.tall), log = Obstacle(x: 32, z: 22, radius: 0.25, top: 0.6), other = Obstacle(x: 35, z: 22, radius: 0.25, top: 0.6), up = isATree ? 1.2 : 0.4
        let ground = try Self.ground(with: isATree ? [tree] : [], isATree ? [other] : [log, other]), middle = isATree ? try Self.middle(of: tree, at: 20 + up, on: ground.terrain) : SIMD2(32, 22)
        let thrown = Throw(at: SIMD3(middle.x, 20 + up, middle.y), on: ground).go(3)
        try #require(thrown.landing?.what == .wood && thrown.lies.count == 1)
        let before = thrown.spear.lie
        thrown.ground.obstacles = Obstacles([isATree ? tree.obstacle : log])
        thrown.go(1)
        #expect(simd_distance(thrown.spear.lie.columns.3, before.columns.3) < 0.001 && thrown.lies.count == 1, "it is in that one still")
        thrown.ground.obstacles = .none
        let falls = thrown.looks.count
        thrown.go(3)
        let off = thrown.events.compactMap { event -> Double? in if case .comesOff = event.what { event.at } else { nil } }
        #expect(off.count == 1 && thrown.lies.count == 2 && off[0] < thrown.lies[1].at, "it is on its way first, and then it lies there")
        let over = thrown.over - Double(Spear.thick) / 2, fastest = thrown.fastest(from: falls), end = (thrown.point + thrown.end) / 2
        #expect(abs(over) < 0.01 && abs(thrown.way.y) < 0.05, "\(over) m over the ground")
        #expect(fastest < 6 && simd_dot(thrown.way, simd_normalize(SIMD3<Double>(simd_make_float3(before.columns.1)))) > 0.9, "\(fastest) m a second: it drops, and does not turn round")
        #expect(simd_distance(SIMD2(end.x, end.z), SIMD2(32, 22)) < 2.2 && simd_distance(thrown.lies.last!.spot, SIMD2(end.x, end.z)) < 0.01)
    }

    // MARK: - Off a rock, and into the sea

    /// Stone does not hold it. It lies in front of it then, with all of its length on the ground.
    @Test(arguments: [-0.2, 0, 0.2]) func offARockItFalls(rising: Double) throws {
        let rock = Self.thing(.rock, scale: 1.1, variant: 3), ground = try Self.ground(rising: rising, with: [rock]), high = ground.terrain.height(atX: 32, z: 22)
        let thrown = Throw(at: SIMD3(32, high + 0.5, 22), on: ground).go(4)
        #expect(thrown.landing?.what == .stone)
        let over = thrown.over - Double(Spear.thick) / 2, most = thrown.overs.max()!
        #expect(thrown.lies.count == 1 && abs(over) < 0.02, "\(over) m over the ground")
        #expect(most < 0.05, "one end of it is \(most) m up in the air")
        #expect(thrown.events.contains { if case .drops = $0.what { true } else { false } })
        for part in stride(from: 0.0, through: 1.6, by: 0.2) {
            let at = Throw.at(thrown.spear.lie, part)
            #expect(ground.obstacles.isClear(x: at.x, z: at.z, radius: 0), "it lies in the rock")
        }
        #expect(simd_distance(thrown.lies[0].spot, SIMD2(32, 22)) < 3.2)
        let last = thrown.spear.lie
        thrown.go(0.3)
        #expect(last == thrown.spear.lie)
    }

    private static let bare = GroundCover(width: 1, reach: 64, wood: [0], rock: [255])

    /// Where the ground is rock as well.
    @Test func bareRockIsARock() throws {
        var ground = try Self.ground(rising: 0.9)
        let soft = Throw(at: SIMD3(32, 29, 24), on: ground).go(4)
        #expect(soft.landing?.what == .ground)
        ground.cover = Self.bare
        let thrown = Throw(at: SIMD3(32, 29, 24), on: ground).go(4)
        #expect(thrown.landing?.what == .stone && thrown.lies.count == 1)
        let over = thrown.over - Double(Spear.thick) / 2
        #expect(abs(over) < 0.02, "\(over) m over the ground")
    }

    /// Off a cliff it comes down to where somebody can walk.
    @Test func offACliffItFallsToItsFoot() throws {
        let terrain = Ground.drawn { _, z in 20 + min(max(z - 22, 0), 5) * 2 }, ground = SpearRules.Ground(terrain: terrain, obstacles: .none, cover: Self.bare)
        let thrown = Throw(at: SIMD3(32, 25, 24.5), on: ground).go(5)
        #expect(thrown.landing?.what == .stone)
        try #require(thrown.lies.count == 1)
        let spot = thrown.lies[0].spot
        #expect(LocomotionRules.canStand(atX: spot.x, z: spot.y, on: terrain) && spot.y > 19, "it lies at \(spot)")
        #expect(thrown.fastest() < 27, "\(thrown.fastest()) m/s")
    }

    /// And off a rock with the sea all round it into that, which brings it back.
    @Test func offARockInTheSeaItFloatsBack() throws {
        let terrain = Ground.drawn(seaLevel: 19) { _, z in max(20.5 - max(z - 18, 0) * 0.6, 18) }
        let rock = Self.thing(.rock, away: 14, scale: 3, variant: 3), things = Obstacles([rock.obstacle])
        let ground = SpearRules.Ground(terrain: terrain, obstacles: things, skins: Skins([rock], on: terrain, try #require(Handy.island).pack))
        let thrown = Throw(at: SIMD3(32, 19.4, 28), on: ground).go(3)
        #expect(thrown.landing?.what == .stone)
        let into = thrown.events.compactMap { if case .hits(let into) = $0.what { into.what } else { nil } }
        #expect(into == [.stone, .sea], "\(into)")
        thrown.go(20)
        try #require(thrown.lies.count == 1)
        let spot = thrown.lies[0].spot, depth = 19 - terrain.height(atX: spot.x, z: spot.y)
        #expect((0...0.25).contains(depth), "\(depth) m deep")
    }

    /// **The sea takes nobody's spear for good**: it comes up again, and back to where they can get it.
    @Test func theSeaBringsItBack() throws {
        let terrain = Ground.drawn(seaLevel: 19) { _, z in 20.5 - max(z - 18, 0) * 0.35 }, ground = SpearRules.Ground(terrain: terrain, obstacles: .none)
        let thrown = Throw(at: SIMD3(32, 19, 34), on: ground).go(4) { $0.landing != nil }
        let into = try #require(thrown.landing)
        #expect(into.what == .sea && abs(into.at.y - 19) < 1e-6 && abs(into.at.z - 34) < 0.2 && thrown.spear.isHidden)
        thrown.go(0.5)
        #expect(thrown.spear.isHidden && thrown.lies.isEmpty, "it does not come up at once")
        thrown.go(0.7)
        #expect(!thrown.spear.isHidden && abs(Throw.at(thrown.spear.lie, 0.83).y - 19) < 0.1 && abs(thrown.way.y) < 0.1, "it floats")
        #expect(thrown.lies.isEmpty)
        thrown.go(25)
        try #require(thrown.lies.count == 1)
        let spot = thrown.lies[0].spot, depth = 19 - terrain.height(atX: spot.x, z: spot.y)
        #expect((0...0.25).contains(depth) && simd_distance(spot, SIMD2(Throw.at(thrown.spear.lie, 0.83).x, Throw.at(thrown.spear.lie, 0.83).z)) < 0.05, "\(depth) m deep")
        // One that comes down where the water hardly covers their boots is in the ground there.
        #expect(Throw(at: SIMD3(32, 19, 22.6), on: ground).go(4).landing?.what == .ground)
    }

    // MARK: - In an animal

    /// It is in it as deep as the deer is thick, and goes along with it wherever that goes.
    @Test func itStaysInADeer() throws {
        let ground = try Self.ground(), deer = Deer(id: 3, kind: .doe, herd: 0, place: SIMD2(32, 23), heading: .pi / 2, doing: .grazes(9))
        let thrown = Throw(at: SpearRules.middle(of: deer, on: ground.terrain), on: ground).go(4, among: [deer]) { $0.landing != nil }
        #expect(thrown.landing?.what == .deer(3))
        #expect((22.85...23.1).contains(thrown.point.z), "its point is at \(thrown.point.z)")
        let body = SCNNode()
        body.simdPosition = SIMD3(32, 20.6, 23)
        let within = simd_make_float3(body.simdWorldTransform.inverse * SIMD4(SIMD3<Float>(thrown.point), 1))
        thrown.spear.stay(in: body)
        body.simdTransform = simd_float4x4(translation: SIMD3(31, 20.2, 24)) * simd_float4x4(simd_quatf(angle: 1.2, axis: SIMD3(0, 0, 1)))
        thrown.spear.follow()
        #expect(simd_distance(simd_make_float3(body.simdWorldTransform.inverse * SIMD4(SIMD3<Float>(thrown.point), 1)), within) < 1e-4)
        #expect(thrown.go(1).lies.count == 1 && thrown.landing != nil)
    }

    /// Of a hare there is not much. It goes on through one, and into the ground right behind it.
    @Test(arguments: [4.0, 8]) func itGoesThroughAHare(away: Double) throws {
        let ground = try Self.ground()
        var hare = Hare(id: 3, place: SIMD2(32, 14 + away), heading: .pi / 2, doing: .lies)
        let thrown = Throw(at: SpearRules.middle(of: hare, on: ground.terrain), on: ground).go(4, among: [hare]) { $0.landing != nil }
        #expect(thrown.landing?.what == .hare(3) && thrown.lies.isEmpty)
        hare.doing = .falls(0)
        thrown.go(2, among: [hare])
        let hits = thrown.events.compactMap { event in if case .hits(let into) = event.what { into.what } else { nil } }
        #expect(hits == [.hare(3), .ground])
        let spot = try #require(thrown.lies.first).spot
        #expect(thrown.lies.count == 1 && simd_distance(spot, hare.place) < 0.8 && spot.y > hare.place.y, "\(spot)")
        #expect(thrown.point.y < 20 && thrown.end.y > 20.5, "\(thrown.point) and \(thrown.end)")
    }

    /// Whatever it comes down in is heard as what that is, and so is all of it on the ground, where that is. That it is to be found there is not.
    @Test func whateverItHitsIsHeardAsThat() throws {
        let at = SIMD3(31.0, 20, 24)
        for (hit, noise) in [(SpearRules.Hit.ground, Noise.stab), (.wood, .thunk), (.stone, .clatter), (.sea, .splash), (.deer(3), .struck), (.hare(3), .struck)] {
            let heard = try #require(Spearing.noise(of: .hits(SpearRules.Landing(what: hit, at: at, out: SIMD3(0, 1, 0)))))
            #expect(heard.what == noise && heard.at == SIMD2(31, 24), "\(hit): \(heard)")
        }
        let down = try #require(Spearing.noise(of: .drops(at)))
        #expect(down.what == .pole && down.at == SIMD2(31, 24) && Spearing.noise(of: .lies(SIMD2(31, 24))) == nil)
    }

    /// Whoever has it again has it, and it is not to be seen anywhere else.
    @Test func whoeverTakesItHasIt() throws {
        let thrown = Throw(at: SIMD3(32, 20, 22), on: try Self.ground()).go(3)
        #expect(!thrown.spear.isHidden)
        thrown.spear.take()
        #expect(thrown.spear.isHidden && thrown.go(1).lies.count == 1)
    }
}
