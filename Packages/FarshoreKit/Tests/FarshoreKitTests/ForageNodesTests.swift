import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What there is to be had, as it is drawn.
@MainActor
struct ForageNodesTests {
    private static let stick = Loose(point: ForagePoint(id: 0, x: 20, z: 30, kind: .loose(.wood)),
                                     thing: IslandThing(kind: .driftwood, x: 20, z: 30, turn: 0.7, scale: 1, variant: 4))
    private static let stone = Loose(point: ForagePoint(id: 1, x: 26, z: 30, kind: .loose(.stone)),
                                     thing: IslandThing(kind: .stone, x: 26, z: 30, turn: 0.7, scale: 0.09, variant: 200))

    private func nodes(on terrain: Terrain = Ground.flat()) throws -> ForageNodes {
        ForageNodes(points: [], loose: [Self.stick, Self.stone], on: terrain, props: try #require(Props(terrain: terrain, in: .module)))
    }

    /// The box round what is drawn there, in metres from the ground under it.
    private func box(_ id: Int, _ nodes: ForageNodes, on terrain: Terrain) throws -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        let loose = [Self.stick, Self.stone][id], foot = SIMD3(Float(loose.point.x), Float(terrain.height(atX: loose.point.x, z: loose.point.z)), Float(loose.point.z))
        let node = try #require(nodes.childNodes.first { simd_distance($0.simdPosition, foot) < 0.01 }, "nothing is there")
        let geometry = try #require(node.geometry), points = try #require(geometry.sources(for: .vertex).first).places
        let at = points.map { simd_make_float3(node.simdTransform * SIMD4($0, 1)) - foot }
        return (at.reduce(at[0], simd_min), at.reduce(at[0], simd_max))
    }

    /// **As long as an arm, and as big as a hand can hold**, on the ground and not over it nor
    /// sunk in, on a slope as on the flat.
    @Test(arguments: [0.0, 0.4]) func whatLiesThereIsDrawnWhereItLies(rising: Double) throws {
        let terrain = Ground.drawn { x, _ in 50 + x * rising }, nodes = try nodes(on: terrain)
        for (id, sizes) in [(0, Float(0.6)...1.6), (1, 0.12...0.42)] {
            let (low, high) = try box(id, nodes, on: terrain), wide = simd_length(SIMD2(high.x - low.x, high.z - low.z))
            #expect(sizes.contains(wide), "\(id) is \(wide) m across")
            #expect(low.x < 0 && high.x > 0 && low.z < 0 && high.z > 0, "\(id) lies beside where it is taken from: \(low), \(high)")
            let slope = Float(rising) * (high.x - low.x)
            #expect(low.y < 0.02 && low.y > -0.12 - slope && high.y > 0.03, "\(id) from \(low.y) to \(high.y)")
        }
    }

    /// **It goes down with the ground**, and lies as that lies, in a hole and on the edge of one. What lies over there stays as it is.
    @Test(arguments: [0.0, 0.9]) func whatLiesThereGoesDownWithTheGround(aside: Double) throws {
        var terrain = Ground.flat()
        let nodes = try nodes(on: terrain), before = nodes.childNodes.map(\.simdTransform)
        terrain.dig(SIMD2(Self.stone.point.x - aside, Self.stone.point.z), deep: 0.3)
        nodes.terrain = terrain
        nodes.hasChanged(at: Set(terrain.earth.plots.keys))
        #expect(nodes.childNodes.map(\.simdTransform) == [before[0], Self.stone.thing.stance(on: terrain)] && nodes.childNodes[1].simdTransform != before[1])
    }

    /// Two hundred of them are lying about, and nobody can tell one from the sand from across
    /// the island. Those are not drawn at all.
    @Test func nothingThatSmallIsDrawnFromFarOff() throws {
        let drawn = try nodes().childNodes
        #expect(drawn.count == 2)
        for node in drawn {
            let farthest = try #require(node.geometry?.levelsOfDetail?.max { $0.worldSpaceDistance < $1.worldSpaceDistance })
            #expect(farthest.geometry == nil && farthest.worldSpaceDistance <= CGFloat(Greenery.far))
        }
    }

    /// Every one of them, as it lies on the island: a stick to carry on a shoulder, a stone to
    /// carry in two hands. And wherever a fire may be laid that leaves one lying there, it is
    /// not lying in the fire.
    @Test func everyOneOnTheIslandIsWorthPickingUpAndClearOfAFire() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let things = IslandThings.load(.farshore02, from: .module), pack = try #require(MeshPack(in: .module))
        let loose = ForageField.loose(among: things, besides: ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle))))
        var long: [Supply: [Double]] = [:]
        for (point, thing) in loose.map({ ($0.point, $0.thing) }) {
            let supply = try #require(thing.supply), entry = try #require(pack.entries[ForageNodes.shape(of: thing)])
            let reach = zip(entry.low, entry.high).map { max(abs($0), abs($1)) * Float(thing.scale) }
            long[supply, default: []].append(Double(max(reach[0], reach[2])) * 2)
            #expect(point.isUnder(fireAtX: point.x + FireKit.radius + Double(max(reach[0], reach[2])) - 0.12, z: point.z), "\(supply) \(point.id)")
        }
        let sticks = try #require(long[.wood]), stones = try #require(long[.stone])
        #expect(sticks.allSatisfy { (0.6...2.3).contains($0) } && sticks.reduce(0, +) / Double(sticks.count) > 1.1)
        #expect(stones.allSatisfy { (0.22...0.6).contains($0) })
    }

    /// Something that lies on the ground and throws no shadow hangs over it. Across the
    /// clearing nobody can tell, and there are two hundred of them. A shadow is only thrown for
    /// certain by what has a shape of its own: see `toItself`.
    @Test func whatLiesNearThemThrowsAShadow() throws {
        let nodes = try nodes(), drawn = nodes.childNodes
        func shaded(from place: SIMD2<Double>) -> [Bool] {
            nodes.shade(around: place)
            return drawn.map(\.castsShadow)
        }
        #expect(shaded(from: SIMD2(20, 31)) == [true, true])
        #expect(shaded(from: SIMD2(8.5, 30)) == [true, false])
        #expect(shaded(from: SIMD2(60, 30)) == [false, false])
        #expect(shaded(from: SIMD2(26, 28)) == [true, true])
        let shapes = drawn.compactMap(\.geometry).map(ObjectIdentifier.init)
        #expect(Set(shapes).count == drawn.count)
        let twins = ForageNodes(points: [], loose: [Self.stick, Loose(point: ForagePoint(id: 2, x: 40, z: 30, kind: .loose(.wood)), thing: Self.stick.thing)],
                                on: Ground.flat(), props: try #require(Props(terrain: Ground.flat(), in: .module))).childNodes
        #expect(try #require(twins.first?.geometry) !== (try #require(twins.last?.geometry)))
    }

    /// Gone when it has been taken, and back when there is another. A fire that is laid on it
    /// is on top of it, and when that is put out it was there all along.
    @Test func whatIsTakenOrUnderAFireIsNotThere() throws {
        let nodes = try nodes(), now = Date(), fire = FirePosition(id: UUID(), x: 26.3, z: 30)
        func seen(_ pickedAt: [Int: Date], _ fires: [FirePosition], after seconds: Double = 0) -> [Bool?] {
            nodes.reconcile(pickedAt: pickedAt, under: fires, now: now.addingTimeInterval(seconds))
            return [0, 1].map { nodes.isHidden(id: $0).map { !$0 } }
        }
        #expect(seen([:], []) == [true, true])
        #expect(seen([0: now], []) == [false, true])
        #expect(seen([0: now], [], after: ForageField.regrowthSeconds + 1) == [true, true])
        #expect(seen([:], [fire]) == [true, false])
        #expect(seen([:], []) == [true, true])
    }
}

extension SCNGeometrySource {
    /// Where every point of it is.
    var places: [SIMD3<Float>] {
        data.withUnsafeBytes { raw in
            (0..<vectorCount).map { i in
                let at = dataOffset + i * dataStride
                return SIMD3(raw.loadUnaligned(fromByteOffset: at, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                             raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
            }
        }
    }
}
