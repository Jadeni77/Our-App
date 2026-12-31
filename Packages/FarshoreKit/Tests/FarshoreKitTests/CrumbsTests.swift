import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Lumps of earth on ground that somebody has been at.
struct CrumbsTests {
    typealias Mesh = TerrainMeshBuilder.Mesh

    /// A slope thirty metres above the sea, or a beach a metre above it, with a hole and a heap across the seam between two pieces of it.
    private static func dug(above sea: Double = 30) -> Terrain {
        var terrain = Ground.drawn(seaLevel: 20) { x, _ in 20 + sea + x * 0.01 }
        terrain.dig(SIMD2(32.3, 12), deep: 0.5)
        terrain.dig(SIMD2(31.2, 14), deep: -0.5)
        return terrain
    }
    private static func crumbs(_ x: Int, _ terrain: Terrain) -> (mesh: Mesh, points: [SIMD3<Double>]) {
        var mesh = Mesh(name: "")
        Crumbs.strew(over: ChunkIndex(x: x, z: 0), on: terrain, onto: &mesh)
        let middle = TerrainMeshBuilder.middle(of: ChunkIndex(x: x, z: 0), in: terrain)
        return (mesh, mesh.points.map { SIMD3<Double>($0 + middle) })
    }

    @Test func thereAreSomeWhereSomebodyHasDugAndNowhereElse() {
        let terrain = Self.dug(), all = [0, 1].map { Self.crumbs($0, terrain) }
        for (mesh, points) in all {
            #expect(mesh.indices.count > 200)
            #expect(mesh.indices.allSatisfy { Int($0) < points.count })
            #expect([mesh.normals.count, mesh.bare.count, mesh.was.count].allSatisfy { $0 == points.count })
            // Hardly over the edge of it, on the ground, and none of them as big as a stone.
            let bare = points.map { terrain.earth.bare(atX: $0.x, z: $0.z) }.min() ?? 0, above = points.map { $0.y - terrain.height(atX: $0.x, z: $0.z) }
            #expect(bare > 0.1, "\(bare)")
            #expect((above.max() ?? 1) < 0.075 && (above.min() ?? -1) > -0.06, "\(above.min() ?? 0) to \(above.max() ?? 0) m")
            #expect((above.max() ?? 0) > 0.02)
        }
        let whole = Double(terrain.earth.plots.values.reduce(0) { sum, plot in sum + (0..<16).filter { plot[$0] != Earthwork.untouched }.count }) / 16
        let corners = Double(all.reduce(0) { $0 + $1.points.count }) / whole
        #expect((80...500).contains(corners), "\(corners) corners for a square metre")
    }

    /// None lies in the grass at the edge. Where only single points are bare there is nearly nothing but edge, and of the crumbs that there would
    /// be in the middle of a field more than half are not there.
    @Test func thereAreNoneInTheGrassAtTheEdge() {
        var field = Ground.flat(), spots = Ground.flat()
        for j in 4..<124 { for i in 4..<124 { field.earth[i, j] = 0.1; if i % 4 == 2, j % 4 == 2 { spots.earth[i, j] = 0.1 } } }
        let all = Double(Self.crumbs(0, field).points.count) / (120 * 120), some = Double(Self.crumbs(0, spots).points.count) / (30 * 30)
        #expect(some > 0 && some < all * 0.55, "\(some) of \(all) at a point")
    }

    /// Every crumb is one piece of ground's, or it would be there twice.
    @Test func noneOfThemIsThereTwice() {
        let terrain = Self.dug(), left = Self.crumbs(0, terrain).points, right = Self.crumbs(1, terrain).points
        #expect(left.map(\.x).max()! > 31.7 && right.map(\.x).min()! < 32.3)
        let common = Set(left.map { SIMD3<Int>(($0 * 10_000).rounded(.toNearestOrEven)) }).intersection(right.map { SIMD3<Int>(($0 * 10_000).rounded(.toNearestOrEven)) })
        #expect(common.isEmpty)
    }

    @Test func theyLieWhereTheyLayWheneverSomebodyLooks() {
        let terrain = Self.dug(), once = Self.crumbs(0, terrain).mesh, again = Self.crumbs(0, terrain).mesh
        #expect(once.points == again.points && once.indices == again.indices)
        // Somebody digs somewhere else, and none of these moves.
        var more = terrain
        more.dig(SIMD2(8, 20), deep: 0.4)
        let later = Set(Self.crumbs(0, more).points.map { SIMD3<Int>(($0 * 10_000).rounded(.toNearestOrEven)) })
        #expect(Self.crumbs(0, terrain).points.allSatisfy { later.contains(SIMD3<Int>(($0 * 10_000).rounded(.toNearestOrEven))) })
    }

    /// Loose earth has more of them than earth that is still where it was.
    @Test func aHeapHasMoreOfThemThanAHole() {
        var hole = Ground.flat(), heap = Ground.flat()
        hole.dig(SIMD2(12, 12), deep: 0.9)
        heap.dig(SIMD2(12, 12), deep: -0.9)
        #expect(Double(Self.crumbs(0, heap).points.count) > 1.5 * Double(Self.crumbs(0, hole).points.count))
    }

    @Test func sandDoesNotCrumble() {
        #expect(Self.crumbs(0, Self.dug(above: 1)).points.isEmpty)
    }

    /// They are lit from the side that they show.
    @Test func theyFaceOut() {
        let mesh = Self.crumbs(0, Self.dug()).mesh
        var least: Float = 1
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { Int(mesh.indices[t + $0]) }, p = corners.map { mesh.points[$0] }
            let out = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
            for corner in corners { least = min(least, simd_dot(out, mesh.normals[corner])) }
        }
        #expect(least > 0.3, "\(least)")
    }

    /// And they are about as light as what they lie on: all in all they face up, as that does.
    @Test func theyAreAsLightAsTheGround() {
        let normals = Self.crumbs(0, Self.dug()).mesh.normals, up = normals.reduce(0) { $0 + $1.y } / Float(normals.count)
        #expect(up > 0.15, "\(up)")
    }
}
