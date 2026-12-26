import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A fire is laid one thing after the other, and taken apart the same way: there is no picture in
/// which all of it is suddenly there, or gone.
///
/// Whose hands do it, and when, is in `HandsTests` and `IslandErrandTests`.
@MainActor
struct LayingTests {
    private static let props = Props(terrain: Ground.flat(), in: .module)
    private let kit: FireKit

    init() throws { kit = FireKit(props: try #require(Self.props)) }

    // MARK: - What it is made of

    /// The middle of it, seen from above, and how far round the ring it goes, in degrees.
    private func place(_ stone: MeshPack.Mesh) -> (at: SIMD2<Float>, wide: Float) {
        let flat = Set(stone.indices).map { stone.points[Int($0)] }.map { SIMD2($0.x, $0.z) }, at = flat.reduce(.zero, +) / Float(flat.count), way = simd_normalize(at)
        let turns = flat.map { atan2(way.x * $0.y - way.y * $0.x, simd_dot(way, $0)) * 180 / .pi }
        return (at, turns.max()! - turns.min()!)
    }

    /// **The ring is a dozen stones, and each of them is one.** The model of it is all in one piece.
    @Test func theRingIsADozenStones() throws {
        let stones = FireKit.stones(in: try #require(Self.props?.pack)), places = stones.map(place)
        #expect(stones.count == 12)
        for (i, stone) in places.enumerated() {
            #expect((0.5...0.72).contains(simd_length(stone.at)) && (18...64).contains(stone.wide), "stone \(i): \(stone)")
            let next = places[(i + 1) % places.count].at, apart = acos(simd_dot(simd_normalize(stone.at), simd_normalize(next))) * 180 / .pi
            #expect((15...45).contains(apart), "stone \(i) and the next are \(apart) degrees apart")
        }
    }

    /// Whoever looked away for a moment sees no difference: what has been laid piece by piece is
    /// what every other fire is, down to the last side of a stone. All that may be missing is what
    /// lies under the ground.
    @Test func thePiecesOfItAreAllOfIt() throws {
        /// Where each of the sides of it is, and how many there are in the one place.
        func sides(_ meshes: [MeshPack.Mesh]) -> [SIMD3<Int32>: Int] {
            var sides: [SIMD3<Int32>: Int] = [:]
            for mesh in meshes {
                for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let corners = (0..<3).map { mesh.points[Int(mesh.indices[i + $0])] }
                    if corners.contains(where: { $0.y > 0 }) { sides[SIMD3<Int32>(corners.reduce(.zero, +) * 10_000 / 3, rounding: .toNearestOrEven), default: 0] += 1 }
                }
            }
            return sides
        }
        let pack = try #require(Self.props?.pack), ring = sides([try #require(FireKit.ring(in: pack))])
        #expect(ring.count > 1000 && sides(FireKit.stones(in: pack)) == ring)
        /// How many sides there are to something that is drawn.
        func count(_ shape: SCNGeometry) -> Int { shape.elements.map(\.primitiveCount).reduce(0, +) }
        let logs = try #require(kit.logs), wood = kit.wood.map { count($0.shape) }
        #expect(kit.stones.count == 12 && wood.count >= 9 && wood.reduce(0, +) == count(logs), "\(wood)")
    }

    // MARK: - One thing after the other

    /// A fire that somebody is at, picture by picture.
    @MainActor private final class Site {
        static let frame = 1.0 / 30
        nonisolated static let place = SIMD2(20.0, 20.0)
        /// How many pictures they take over it.
        static let pictures = Int((Laying.seconds / frame).rounded())
        let fires: PlacementNodes
        private let kit: FireKit, fire: FirePosition, sky = SkyState(timeOfDay: 0.9)
        private var time = 10.0

        init(_ kit: FireKit, isNew: Bool, at place: SIMD2<Double> = place) {
            self.kit = kit
            fires = PlacementNodes(on: Ground.flat(), kit: kit)
            fire = FirePosition(id: UUID(), x: place.x, z: place.y)
            if isNew { fires.reconcile([]) }
            stand()
        }

        func stand() { fires.reconcile([(id: fire.id, kind: .campfire, x: fire.x, z: fire.z)]) }
        /// It is not there any more as far as the rules go.
        func strike() { fires.reconcile([]) }

        /// One picture.
        /// - Parameters:
        ///   - share: how much of it is meant to be there, if anybody is at it.
        ///   - from: where they are then.
        func step(_ share: Double?, left: Double = 0, from: SIMD2<Double> = place + SIMD2(0, -1.3)) {
            time += Self.frame
            fires.burn([Hearth(fire, left: left)], work: share.map { PlacementNodes.Work(fire: fire.id, share: $0, from: from) }, seconds: time, dt: Self.frame, eye: .zero, sky: sky)
        }

        private func drawn(_ material: SCNMaterial?) -> [SCNNode] { fires.childNodes { node, _ in !node.isHidden && node.geometry?.firstMaterial === material } }
        var ground: Float { fires.childNodes.first?.simdWorldPosition.y ?? 0 }
        var stones: [SCNNode] { drawn(kit.ring?.firstMaterial) }
        var wood: [SCNNode] { drawn(kit.logs?.firstMaterial) }
        /// How many things there are to be seen of it: of stone, and of wood.
        var count: SIMD2<Int> { SIMD2(stones.count, wood.count) }
        /// Flames, sparks, a glow in the air and smoke.
        var burning: Int { [kit.flames, kit.sparks, kit.glow, kit.smoke].map { drawn($0.firstMaterial).count }.reduce(0, +) }
        /// All of it, in one piece.
        static let whole = SIMD2(1, 1)
    }

    /// Every picture from one share of it to the other.
    private func shares(from: Double = 0, to: Double = 1) -> [Double] {
        (0...Site.pictures).map { from + (to - from) * Double($0) / Double(Site.pictures) }
    }

    /// **There is no picture in which it is suddenly there.** The stones come first and then the
    /// wood, no more than three things in one picture, and what is there stays there. In the end it
    /// is like any other fire, all in one piece.
    @Test func itIsLaidOneThingAfterTheOther() throws {
        let site = Site(kit, isNew: true), all = SIMD2(kit.stones.count, kit.wood.count)
        var seen: [SIMD2<Int>] = [.zero]
        for share in shares().dropLast() {
            site.step(share)
            seen.append(site.count)
        }
        for (before, after) in zip(seen, seen.dropFirst()) {
            #expect((0...3).contains(after.x - before.x) && (0...3).contains(after.y - before.y), "\(before), and then \(after)")
            #expect(after.y == 0 || after.x == all.x, "there is wood before all of the stones are there: \(after)")
        }
        #expect(seen[1].x > 0 && seen.last == all, "\(seen)")
        site.step(1)
        #expect(site.count == Site.whole)
    }

    /// Where the middle of it is, in the world.
    private func middle(_ node: SCNNode) -> SIMD3<Float> { node.simdConvertPosition(SIMD3(node.boundingSphere.center), to: nil) }

    /// **Everything that is laid comes out of their hands**, goes from there to where it belongs, and
    /// lies there. It is in no picture anywhere else.
    @Test func eachOfThemComesOutOfTheirHands() throws {
        let site = Site(kit, isNew: true), brim = SIMD3(Float(Site.place.x), site.ground, Float(Site.place.y - FireKit.radius + FireKit.brim.into))
        var ways: [ObjectIdentifier: [SIMD3<Float>]] = [:], nodes: [ObjectIdentifier: SCNNode] = [:]
        for share in shares().dropLast() {
            site.step(share)
            for node in site.stones + site.wood {
                ways[ObjectIdentifier(node), default: []].append(middle(node))
                nodes[ObjectIdentifier(node)] = node
            }
        }
        #expect(ways.count == kit.stones.count + kit.wood.count)
        for (id, way) in ways {
            let from = way[0] - brim, lies = try #require(way.last), node = try #require(nodes[id])
            #expect(abs(from.x) < 0.5 && (-0.2...0.6).contains(from.z) && (0.05...0.5).contains(from.y), "\(from) from the stones in front of them")
            let steps = zip(way, way.dropFirst()).map { simd_distance($0, $1) }
            #expect(steps.max() ?? 0 < 0.2, "\(steps.max() ?? 0) m in one picture")
            #expect(simd_almost_equal_elements(node.simdTransform, matrix_identity_float4x4, 1e-5), "it is not quite in its place")
            #expect(way.count < 12 || way[11...].allSatisfy { $0 == lies }, "and there it lies: \(way)")
        }
    }

    /// **From where they are, and round to the other side**: the stones in front of them first, two by
    /// two, and each hand lays those on its own side. That is so whichever side of it they are on, and
    /// whichever way round the ring is turned there.
    @Test(arguments: [SIMD2(0, -1), SIMD2(1, 0.3), SIMD2(-0.4, 1)], [Site.place, SIMD2(31, 24)])
    func theStonesInFrontOfThemComeFirst(way: SIMD2<Double>, place: SIMD2<Double>) throws {
        let site = Site(kit, isNew: true, at: place), way = simd_normalize(way), left = SIMD2(-way.y, way.x)
        var order: [SCNNode] = []
        for share in shares().dropLast() {
            site.step(share, from: place + way * 1.3)
            order += site.stones.filter { !order.contains($0) }
        }
        #expect(order.count == kit.stones.count)
        // By now they are all where they belong.
        let off = order.map { stone in
            let at = middle(stone), off = simd_normalize(SIMD2(Double(at.x), Double(at.z)) - place)
            return (round: acos(simd_dot(off, way)) * 180 / .pi, aside: simd_dot(off, left))
        }
        for (i, stone) in off.enumerated() {
            // One right in front of them, or on the far side, may be a little over the middle.
            #expect(stone.aside * (i / 2 % 2 == 0 ? -1 : 1) > -0.25, "\(i) is on the other side: \(off)")
        }
        let round = off.map(\.round)
        #expect(round[..<4].max()! < 75 && round[..<4].max()! < round[4...].min()! && round[4..<8].max()! < round[8...].min()!, "\(round)")
        #expect((0..<12).filter { $0 % 2 == 0 }.allSatisfy { round[$0] < round[$0 + 1] }, "\(round)")
    }

    /// **Nothing burns before all of it is there.** Then it catches like any new fire.
    @Test func itIsColdUntilItIsAllThere() throws {
        let site = Site(kit, isNew: true)
        for share in shares().dropLast() {
            site.step(share)
            #expect(site.burning == 0 && site.fires.lights.isEmpty, "at \(share)")
        }
        for _ in 0..<6 { site.step(nil, left: FireRules.laid) }
        #expect(site.burning > 2 && site.fires.lights.count == 1)
    }

    /// **And taken apart the other way round**: the wood first, and the stones in front of them
    /// last. Never more than three things in one picture, and in the end there is nothing there.
    @Test func itIsTakenApartTheOtherWayRound() throws {
        let site = Site(kit, isNew: false), all = SIMD2(kit.stones.count, kit.wood.count)
        for _ in 0..<30 { site.step(nil, left: 400) }
        #expect(site.count == Site.whole)
        var seen: [SIMD2<Int>] = [all], last: [SCNNode] = []
        for share in shares(from: 1, to: 0).dropFirst().dropLast() {
            site.step(share)
            seen.append(site.count)
            if !site.stones.isEmpty { last = site.stones }
        }
        for (before, after) in zip(seen, seen.dropFirst()) {
            #expect((0...3).contains(before.x - after.x) && (0...3).contains(before.y - after.y), "\(before), and then \(after)")
            #expect(after.x == all.x || after.y == 0, "a stone is gone while there is wood on it: \(after)")
        }
        #expect(seen.last!.y == 0 && seen.last!.x <= 2, "\(seen)")
        #expect(last.allSatisfy { middle($0).z < Float(Site.place.y) }, "they were not in front of them")
        site.strike()
        for _ in 0..<3 { site.step(nil) }
        #expect(site.count == .zero)
    }

    /// **Whoever walks off in the middle of it** leaves it as it was meant to be, a quarter of a
    /// second later. But not in one picture.
    @Test(arguments: [true, false]) func theRestOfItIsQuick(isLaid: Bool) throws {
        let site = Site(kit, isNew: isLaid), all = kit.stones.count + kit.wood.count
        for _ in 0..<30 where !isLaid { site.step(nil, left: 400) }
        for share in isLaid ? shares().prefix(33) : shares(from: 1, to: 0).prefix(33) { site.step(share) }
        if !isLaid { site.strike() }
        var seen = [site.count]
        for _ in 0..<9 {
            site.step(nil, left: isLaid ? FireRules.laid : 0)
            seen.append(site.count)
        }
        let end = isLaid ? Site.whole : .zero, there = try #require(seen.firstIndex(of: end)), steps = zip(seen, seen.dropFirst()).prefix(max(there - 1, 0)).map { abs(($1 &- $0).wrappedSum()) }
        #expect((3...9).contains(there) && steps.allSatisfy { $0 <= all / 2 }, "\(seen)")
        #expect(seen[there...].allSatisfy { $0 == end }, "\(seen)")
    }

    /// Put there by nobody, it is there all the same. And what was there before anybody was has
    /// never been in pieces.
    @Test func withNobodyAtItItIsThere() throws {
        let new = Site(kit, isNew: true), old = Site(kit, isNew: false)
        old.step(nil, left: 400)
        #expect(old.count == Site.whole)
        for _ in 0..<12 { new.step(nil, left: FireRules.laid) }
        #expect(new.count == Site.whole && new.fires.lights.count == 1)
    }

    /// Shadows that come and go: see `SCNGeometry.toItself`.
    @Test func noTwoOfThePiecesAreTheSameThing() throws {
        let site = Site(kit, isNew: true), fires = site.fires
        for share in shares().prefix(60) { site.step(share) }
        let other = PlacementNodes(on: Ground.flat(), kit: kit)
        other.reconcile([])
        let id = UUID()
        other.reconcile([(id: id, kind: .campfire, x: 30, z: 30)])
        for share in shares().prefix(60) { other.burn([], work: PlacementNodes.Work(fire: id, share: share, from: .zero), seconds: share, dt: Site.frame, eye: .zero, sky: SkyState(timeOfDay: 0.4)) }
        let casting = [fires, other].flatMap { $0.childNodes { node, _ in node.castsShadow && node.geometry != nil } }.compactMap(\.geometry)
        #expect(casting.count > 30 && Set(casting.map(ObjectIdentifier.init)).count == casting.count)
    }
}
