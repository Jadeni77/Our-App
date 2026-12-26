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

    /// **The air lies on all of it, and the light of every fire falls on it.** Something that nobody
    /// tells of either is black by night and by day.
    @Test(arguments: [0.4, 1]) func allOfItIsOutdoors(share: Double) {
        let site = Site(kit, isNew: true)
        for _ in 0..<60 { site.step(share, left: FireRules.laid) }
        let solid = site.fires.childNodes { node, _ in node.geometry?.firstMaterial.map { $0.lightingModel != .constant } == true }.compactMap(\.geometry?.firstMaterial)
        #expect(solid.count >= 3)
        for material in solid {
            #expect(kit.outdoors.contains { $0 === material }, "it is not among those that the sky is told of")
            #expect(material.value(forKey: "fireClock") != nil, "nobody has told it that it burns")
        }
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
            palms = share.map { reach($0, from) } ?? palms
            fires.burn([Hearth(fire, left: left)], work: share.map { PlacementNodes.Work(fire: fire.id, share: $0, from: from, palms: palms) }, seconds: time, dt: Self.frame, eye: .zero, sky: sky)
        }

        /// Where their palms are, or were when there was last anybody at it.
        private(set) var palms: [SIMD3<Float>] = []
        /// Over the stones in front of them, each at the place where it lays the next thing.
        private func reach(_ share: Double, _ from: SIMD2<Double>) -> [SIMD3<Float>] {
            let way = simd_normalize(from - SIMD2(fire.x, fire.z)), times = Laying.stones + Laying.wood
            return [0, 1].map { hand in
                let time = times.indices.last { $0 % 2 == hand && times[$0] <= share * Laying.seconds + 0.1 } ?? hand, farther = Laying.reach(time)
                let ahead = FireKit.radius - FireKit.brim.into - Double(farther.z), aside = (FireKit.brim.aside + Double(farther.x)) * (hand == 0 ? 1 : -1)
                let at = SIMD2(fire.x, fire.z) + way * ahead + SIMD2(way.y, -way.x) * aside
                return SIMD3(Float(at.x), ground + Float(FireKit.brim.above) + farther.y, Float(at.y))
            }
        }

        private func drawn(_ material: SCNMaterial?) -> [SCNNode] { fires.childNodes { node, _ in !node.isHidden && node.geometry?.firstMaterial === material } }
        var ground: Float { fires.childNodes.first?.simdWorldPosition.y ?? 0 }
        var stones: [SCNNode] { drawn(kit.ring?.firstMaterial) }
        var wood: [SCNNode] { drawn(kit.logs?.firstMaterial) }
        /// The bed of coals under it.
        var coals: SCNNode? { drawn(kit.coals.firstMaterial).first }
        /// How many things there are to be seen of it: of stone, and of wood.
        var count: SIMD2<Int> { SIMD2(stones.count, wood.count) }
        /// Flames, sparks, a glow in the air and smoke.
        var burning: Int { [kit.flames, kit.sparks, kit.glow, kit.smoke].map { drawn($0.firstMaterial).count }.reduce(0, +) }
        /// All of it, in one piece.
        static let whole = SIMD2(1, 1)
        /// All of the pictures that they take over it, up to the last but one.
        ///
        /// - Parameter somebody: where they are, from the middle of it.
        func work(from start: Double = 0, to end: Double = 1, by somebody: SIMD2<Double> = SIMD2(0, -1.3), _ look: (Double) throws -> Void) rethrows {
            for i in 0..<Self.pictures {
                let share = start + (end - start) * Double(i) / Double(Self.pictures)
                step(share, from: SIMD2(fire.x, fire.z) + somebody)
                try look(share)
            }
        }
    }

    /// Every picture from one share of it to the other.
    ///
    /// - Parameter fine: into how many each of them is cut.
    private func shares(from: Double = 0, to: Double = 1, fine: Int = 1) -> [Double] {
        let count = Site.pictures * fine, whole = to - from
        return (0...count).map { from + whole * (Double($0) / Double(count)) }
    }

    /// **There is no picture in which it is suddenly there.** The stones come first and then the
    /// wood, no more than one thing in a picture, and what is there stays there. In the end it
    /// is like any other fire, all in one piece.
    @Test func itIsLaidOneThingAfterTheOther() throws {
        let site = Site(kit, isNew: true), whole = SIMD2(kit.stones.count, kit.wood.count)
        var seen: [SIMD2<Int>] = [.zero]
        for share in shares().dropLast() {
            site.step(share)
            seen.append(site.count)
        }
        for (before, after) in zip(seen, seen.dropFirst()) {
            #expect((after &- before).wrappedSum() <= 1 && all(after .>= before), "\(before), and then \(after)")
            #expect(after.y == 0 || after.x == whole.x, "there is wood before all of the stones are there: \(after)")
        }
        #expect(seen[1].x > 0 && seen.last == whole, "\(seen)")
        site.step(1)
        #expect(site.count == Site.whole)
    }

    /// Where the middle of it is, in the world.
    private func middle(_ node: SCNNode) -> SIMD3<Float> { node.simdConvertPosition(SIMD3(node.boundingSphere.center), to: nil) }

    /// **Everything that is laid comes out of the hand whose turn it is**, goes from there to where it
    /// belongs, and lies there. Where that hand goes in the meantime is no matter.
    @Test func eachOfThemComesOutOfTheirHands() throws {
        let site = Site(kit, isNew: true), fine = 4, times = Laying.stones + Laying.wood
        var ways: [ObjectIdentifier: [SIMD3<Float>]] = [:], nodes: [ObjectIdentifier: SCNNode] = [:]
        for share in shares(fine: fine).dropLast() {
            site.step(share)
            let hand = try #require(times.lastIndex { $0 <= share * Laying.seconds + 1e-6 }) % 2
            for node in site.stones + site.wood {
                let id = ObjectIdentifier(node), at = middle(node)
                if ways[id] == nil { #expect(simd_distance(at, site.palms[hand]) < 0.06, "at \(share) it is \(at - site.palms[hand]) off that hand") }
                ways[id, default: []].append(at)
                nodes[id] = node
            }
        }
        #expect(ways.count == kit.stones.count + kit.wood.count)
        for (id, way) in ways {
            let lies = try #require(way.last), node = try #require(nodes[id]), all = lies - way[0], long = simd_length(all)
            let steps = zip(way, way.dropFirst()).map { simd_distance($0, $1) }
            #expect(steps.max() ?? 0 < 0.2 / Float(fine), "\(steps.max() ?? 0) m in one picture")
            #expect(simd_almost_equal_elements(node.simdTransform, matrix_identity_float4x4, 1e-5), "it is not quite in its place")
            #expect(way.count < 11 * fine || way[(11 * fine)...].allSatisfy { $0 == lies }, "and there it lies: \(way)")
            guard long > 0.2 else { continue }
            // Seen from above it is a straight line.
            let flat = way.map { at -> Float in simd_cross(SIMD3(all.x, 0, all.z), SIMD3(at.x - way[0].x, 0, at.z - way[0].z)).y / simd_length(SIMD2(all.x, all.z)) }
            #expect(flat.allSatisfy { abs($0) < 0.01 }, "it goes \(flat.map { abs($0) }.max()!) m aside")
            // It is let go of, and not pushed along a rod.
            let half = way[(way.firstIndex(of: lies) ?? 0) / 2], line = way[0] + all * (simd_dot(half - way[0], all) / (long * long))
            #expect(half.y > line.y + 0.01, "\(half) half way, from \(way[0]) to \(lies)")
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

    /// Stones are set down and not turned over. Underneath there is nothing to them, and nobody is
    /// to see that.
    @Test(arguments: [true, false]) func noStoneIsTurnedOver(isLaid: Bool) {
        let site = Site(kit, isNew: isLaid)
        if !isLaid { site.step(nil, left: 400) }
        var most: Float = 0
        site.work(from: isLaid ? 0 : 1, to: isLaid ? 1 : 0) { _ in
            for stone in site.stones { most = max(most, acos(simd_clamp(simd_normalize(stone.simdTransform.columns.1).y, -1, 1))) }
        }
        #expect(most < 0.3 && most > 0.05, "\(most) of a radian")
    }

    /// What the shader takes something to be by how it is drawn: how big it is, and how burnt.
    private func read(_ node: SCNNode) -> SIMD2<Float> {
        let m = node.simdWorldTransform, wide = simd_length(m.columns.0), deep = simd_length(m.columns.2)
        return SIMD2(simd_length(m.columns.1), simd_clamp((deep / wide - 1) * 50, 0, 1))
    }

    /// **What has not burnt yet is not black, and does not glow**, from whichever side it comes and in
    /// whatever way it is held. What is taken out of a fire is as black as it was in there.
    @Test(arguments: [SIMD2(0, -1.3), SIMD2(-1.3, 0), SIMD2(0.9, 0.9)]) func inTheirHandsItIsAsBurntAsItIs(somebody: SIMD2<Double>) throws {
        let new = Site(kit, isNew: true), old = Site(kit, isNew: false)
        new.work(by: somebody) { share in
            for piece in new.wood + new.stones { #expect(read(piece).y < 0.02, "at \(share) it is \(read(piece)) already") }
        }
        old.step(nil, left: 400)
        try old.work(from: 1, to: 0, by: somebody) { share in
            for piece in old.wood + old.stones where old.count != Site.whole {
                let parent = try #require(piece.parent), whole = read(parent), it = read(piece)
                #expect(it.y > 0.9 && abs(it.x - whole.x) < 0.01, "at \(share) it is \(it), and the rest of it is \(whole)")
            }
        }
    }

    /// **Wood that has not burnt is as big when they take it back as it was when they laid it.** Only
    /// what has burnt falls to ashes.
    @Test func freshWoodStaysAsBigAsItIs() throws {
        let site = Site(kit, isNew: true)
        site.work { _ in }
        site.step(1, left: FireRules.laid)
        let laid = read(try #require(site.wood.first)).x
        // They are down there already, and it burns for no longer than their hands need to get to it.
        for _ in 0..<15 { site.step(nil, left: FireRules.laid) }
        #expect(site.burning > 0)
        site.work(from: 1, to: 0) { share in
            for piece in site.wood { #expect(abs(read(piece).x - laid) < 0.02, "at \(share) it is \(read(piece).x) as big, and it was \(laid)") }
        }
    }

    /// **Coals are what is left of wood that has burnt.** Nobody lays any, and there are none under
    /// a new fire. There are more and more of them while it burns, until it has as many as any other.
    @Test func thereAreCoalsOnceItHasBurnt() throws {
        let new = Site(kit, isNew: true), old = Site(kit, isNew: false)
        new.work { share in #expect(new.coals == nil, "at \(share)") }
        old.step(nil, left: FireRules.laid)
        let usual = try #require(old.coals)
        var wide: Float = 0
        for picture in 0..<360 {
            new.step(nil, left: FireRules.laid)
            old.step(nil, left: FireRules.laid)
            guard let coals = new.coals else { continue }
            #expect(coals.simdScale.x >= wide && coals.simdScale.x < wide + 0.02, "picture \(picture): \(wide), and then \(coals.simdScale.x)")
            wide = coals.simdScale.x
            if picture == 60 { #expect((0.05...0.5).contains(wide), "after two seconds there is \(wide) of it") }
        }
        let there = try #require(new.coals)
        #expect(there.simdScale == usual.simdScale && there.simdPosition == usual.simdPosition, "\(there.simdScale), and \(usual.simdScale) is usual")
    }

    /// And they go with the wood that lay on them, little by little: under the stones that are taken
    /// away last there are none.
    @Test func theCoalsGoWithTheWood() throws {
        let site = Site(kit, isNew: false)
        site.step(nil, left: 400)
        var wide = try #require(site.coals).simdScale.x
        #expect(wide == 1)
        site.work(from: 1, to: 0) { share in
            let now = site.coals?.simdScale.x ?? 0
            #expect(now <= wide && now > wide - 0.12, "at \(share): \(wide), and then \(now)")
            wide = now
            if site.wood.isEmpty { #expect(now == 0, "at \(share) there is no wood any more, and \(now) of the coals") }
        }
    }

    /// **The stones are black where the fire is**, on the inside, and clean all round the outside.
    @Test func theStonesAreBlackInside() throws {
        let pack = try #require(Self.props?.pack), ring = try #require(FireKit.ring(in: pack))
        let stones = zip(ring.points, ring.extras).filter { $0.0.y > 0 }.map { (out: simd_length(SIMD2($0.x, $0.z)), heat: $1.y) }
        #expect(stones.contains { $0.out < 0.55 } && stones.filter { $0.out < 0.55 }.allSatisfy { $0.heat > 0.25 })
        #expect(stones.contains { $0.out > 0.72 } && stones.filter { $0.out > 0.72 }.allSatisfy { $0.heat == 0 })
    }

    /// **All of the ground inside the ring is burnt**, also when there is not much wood left on it:
    /// up to the stones there is no clean sand to be seen.
    @Test func theCoalsReachTheStones() throws {
        let bed = FireKit.bed(), edge = bed.points.filter { $0.y > 0 }.map { simd_length(SIMD2($0.x, $0.z)) }.max() ?? 0
        let pack = try #require(Self.props?.pack), ring = try #require(FireKit.ring(in: pack))
        let inside = ring.points.filter { $0.y > 0 }.map { simd_length(SIMD2($0.x, $0.z)) }.min() ?? 0
        #expect(edge > inside + 0.03 && edge < 0.7, "\(edge), and the stones begin at \(inside)")
        #expect(zip(bed.points, bed.extras).allSatisfy { $0.y < 0 || $1.y > 0.3 }, "there is something in it that is not black")
        for side in stride(from: 0, to: bed.indices.count, by: 3) {
            let corners = (0..<3).map { bed.points[Int(bed.indices[side + $0])] }
            #expect(simd_cross(corners[1] - corners[0], corners[2] - corners[0]).y >= 0, "side \(side / 3) is seen from below")
        }
        // Whatever has burnt down, they lie as wide as ever.
        let full = Site(kit, isNew: false), low = Site(kit, isNew: false)
        for _ in 0..<90 {
            full.step(nil, left: FireRules.full)
            low.step(nil, left: 5)
        }
        let much = try #require(full.coals), little = try #require(low.coals), wood = try #require(low.wood.first)
        #expect(much.simdScale.x == 1 && little.simdScale.x == 1 && wood.simdScale.x < 0.9)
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
    /// last. Never more than one thing in a picture, and in the end there is nothing there.
    @Test func itIsTakenApartTheOtherWayRound() throws {
        let site = Site(kit, isNew: false), whole = SIMD2(kit.stones.count, kit.wood.count)
        for _ in 0..<30 { site.step(nil, left: 400) }
        #expect(site.count == Site.whole)
        var seen: [SIMD2<Int>] = [whole], last: [SCNNode] = []
        for share in shares(from: 1, to: 0).dropFirst().dropLast() {
            site.step(share)
            seen.append(site.count)
            if !site.stones.isEmpty { last = site.stones }
        }
        for (before, after) in zip(seen, seen.dropFirst()) {
            #expect((before &- after).wrappedSum() <= 1 && all(after .<= before), "\(before), and then \(after)")
            #expect(after.x == whole.x || after.y == 0, "a stone is gone while there is wood on it: \(after)")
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
