import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How ground looks that somebody has been at.
struct DugGroundTests {
    typealias Mesh = TerrainMeshBuilder.Mesh

    /// A slope with hollows in it, and somebody has dug there.
    private static func slope(_ holes: [SIMD2<Double>], deep: Double = 0.5) -> Terrain {
        var terrain = Ground.drawn(seaLevel: 2) { x, z in 30 + x * 0.12 + sin(x * 0.7) * 0.4 + cos(z * 0.5) * 0.5 }
        for spot in holes { terrain.dig(spot, deep: deep) }
        return terrain
    }
    private static func mesh(_ x: Int, _ z: Int, _ terrain: Terrain, everyNth: Int = 1, skirt: Float = 0) -> Mesh {
        TerrainMeshBuilder.mesh(for: ChunkIndex(x: x, z: z), in: terrain, everyNth: everyNth, skirt: skirt)
    }
    /// Its points, where they are in the world.
    private static func placed(_ mesh: Mesh, _ x: Int, _ z: Int, _ terrain: Terrain) -> [SIMD3<Double>] {
        let middle = TerrainMeshBuilder.middle(of: ChunkIndex(x: x, z: z), in: terrain)
        return mesh.points.map { SIMD3<Double>($0 + middle) }
    }
    private struct Edge: Hashable {
        let a: UInt32, b: UInt32
        init(_ a: UInt32, _ b: UInt32) { (self.a, self.b) = (min(a, b), max(a, b)) }
    }
    /// How many triangles each edge belongs to.
    private static func edges(_ mesh: Mesh) -> [Edge: Int] {
        var edges: [Edge: Int] = [:]
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let (a, b, c) = (mesh.indices[t], mesh.indices[t + 1], mesh.indices[t + 2])
            for edge in [Edge(a, b), Edge(b, c), Edge(c, a)] { edges[edge, default: 0] += 1 }
        }
        return edges
    }

    /// In the middle of a piece of ground, across the seam between two, and where four of them meet.
    nonisolated static let spots = [SIMD2(9.1, 12.4), SIMD2(32.05, 20.3), SIMD2(31.9, 32.1), SIMD2(1.0, 1.0)]

    @Test(arguments: spots) func aHoleIsDrawnWhereItIs(_ spot: SIMD2<Double>) {
        let terrain = Self.slope([spot]), chunk = (x: Int(spot.x) / 32, z: Int(spot.y) / 32)
        let points = Self.placed(Self.mesh(chunk.x, chunk.z, terrain), chunk.x, chunk.z, terrain)
        let worst = points.map { abs($0.y - terrain.height(atX: $0.x, z: $0.z)) }.max() ?? 1
        #expect(worst < 0.001, "\(worst) m")
        // Every point that somebody has been at is there to be seen.
        let there = Set(points.map { SIMD2(Int(($0.x * 4).rounded()), Int(($0.z * 4).rounded())) })
        var missing = 0
        for j in chunk.z * 128...chunk.z * 128 + 128 { for i in chunk.x * 128...chunk.x * 128 + 128 where terrain.earth[i, j] != nil && !there.contains(SIMD2(i, j)) { missing += 1 } }
        #expect(missing == 0)
    }

    /// Between its points as well. That is where their feet are.
    @Test(arguments: spots) func betweenItsPointsItIsWhereItIs(_ spot: SIMD2<Double>) {
        let terrain = Self.slope([spot]), chunk = (x: Int(spot.x) / 32, z: Int(spot.y) / 32)
        let mesh = Self.mesh(chunk.x, chunk.z, terrain), points = Self.placed(mesh, chunk.x, chunk.z, terrain)
        var worst = 0.0
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let middle = (points[Int(mesh.indices[t])] + points[Int(mesh.indices[t + 1])] + points[Int(mesh.indices[t + 2])]) / 3
            worst = max(worst, abs(middle.y - terrain.height(atX: middle.x, z: middle.z)))
        }
        #expect(worst < 0.03, "\(worst) m")
    }

    /// Where the fine ground ends, the coarse ground goes on from the very same points. Between two that only lie side by side there is a line of sky.
    @Test(arguments: spots) func itIsOneSheetWithoutAGap(_ spot: SIMD2<Double>) {
        let terrain = Self.slope([spot])
        for (x, z) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            let mesh = Self.mesh(x, z, terrain), edges = Self.edges(mesh)
            #expect(edges.values.allSatisfy { $0 <= 2 })
            let open = edges.filter { $0.value == 1 }.keys.filter { edge in
                let a = mesh.points[Int(edge.a)], b = mesh.points[Int(edge.b)]
                return !(abs(a.x) == 16 && a.x == b.x) && !(abs(a.z) == 16 && a.z == b.z)
            }
            #expect(open.isEmpty, "\(open.count) in the piece \(x) \(z)")
        }
    }

    @Test(arguments: spots, [0.5, -0.4]) func noneOfItIsUpsideDown(_ spot: SIMD2<Double>, _ deep: Double) {
        let terrain = Self.slope([spot], deep: deep)
        for (x, z) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            let mesh = Self.mesh(x, z, terrain)
            var least = Float.infinity
            for t in stride(from: 0, to: mesh.indices.count, by: 3) {
                let p = (0..<3).map { mesh.points[Int(mesh.indices[t + $0])] }
                least = min(least, simd_cross(p[1] - p[0], p[2] - p[0]).y)
            }
            #expect(least > 0.01)
        }
    }

    /// Two pieces of ground side by side end in the same points and in the same light.
    @Test(arguments: [SIMD2(32.05, 20.3), SIMD2(31.9, 32.1), SIMD2(33.1, 20.3), SIMD2(30.9, 8.2)]) func bothSidesOfASeamAreTheSame(_ spot: SIMD2<Double>) {
        let terrain = Self.slope([spot]), left = Self.mesh(0, 0, terrain), right = Self.mesh(1, 0, terrain)
        struct Rim { let at: SIMD3<Double>, normal: SIMD3<Float>, bare: SIMD2<Float>, was: SIMD2<Float> }
        func rim(_ mesh: Mesh, _ x: Int) -> [Rim] {
            let points = Self.placed(mesh, x, 0, terrain)
            return points.indices.filter { points[$0].x == 32 }.map { Rim(at: points[$0], normal: mesh.normals[$0], bare: mesh.bare[$0], was: mesh.was[$0]) }.sorted { $0.at.z < $1.at.z }
        }
        let a = rim(left, 0), b = rim(right, 1)
        // One of them can go by finer steps than the other where nobody has been at the ground: it is the same line.
        let common = Set(a.map(\.at.z)).intersection(b.map(\.at.z)), pairs = zip(a.filter { common.contains($0.at.z) }, b.filter { common.contains($0.at.z) })
        #expect(common.count >= 33)
        var worst = (0.0, Float(0), Float(0), Float(0))
        for (one, other) in pairs {
            worst.0 = max(worst.0, abs(one.at.y - other.at.y))
            worst.1 = max(worst.1, simd_distance(one.normal, other.normal))
            worst.2 = max(worst.2, simd_reduce_max(abs(one.bare - other.bare)))
            worst.3 = max(worst.3, simd_reduce_max(abs(one.was - other.was)))
        }
        #expect(worst.0 < 0.001)
        #expect(worst.1 < 0.001)
        #expect(worst.2 < 0.01, "a hill that is not quite straight takes a little of the sky")
        #expect(worst.3 < 0.001)
        let bareThere = (a + b).filter { terrain.earth.bare(atX: 32, z: $0.at.z) > 0 }.map(\.at.z)
        #expect(Set(bareThere).isSubset(of: common), "where somebody has been at the seam, both have every point")
    }

    /// What hangs from the rim hangs from every bit of it. With a hole there it would be a wall across it otherwise.
    @Test(arguments: spots) func theSkirtHangsFromTheEdgeOfAHoleAsWell(_ spot: SIMD2<Double>) {
        let terrain = Self.slope([spot])
        for (x, z) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            let plain = Self.mesh(x, z, terrain), skirted = Self.mesh(x, z, terrain, skirt: 0.6)
            let before = Self.edges(plain), after = Self.edges(skirted), sheet = plain.points.count
            #expect(before.filter { $0.value == 1 }.keys.allSatisfy { after[$0] == 2 })
            let highest = skirted.points[sheet...].map { point -> Float in
                let over = plain.points.first { $0.x == point.x && $0.z == point.z }
                return point.y - (over?.y ?? -.infinity)
            }.max() ?? 0
            #expect(abs(highest + 0.6) < 0.001, "straight down from a point that is there")
            #expect([skirted.normals.count, skirted.bare.count, skirted.was.count].allSatisfy { $0 == skirted.points.count })
        }
    }

    /// The light on it goes by how it lies now.
    @Test func itsSidesFaceTheWayTheyLie() {
        let terrain = Self.slope([SIMD2(9, 12)]), mesh = Self.mesh(0, 0, terrain), points = Self.placed(mesh, 0, 0, terrain)
        var worst: Float = 0, most = 0.0
        for (point, normal) in zip(points, mesh.normals) where terrain.earth[Int((point.x * 4).rounded()), Int((point.z * 4).rounded())] != nil {
            // What was there before changes slowly, and what has been done to it within a quarter of a metre.
            let x = terrain.original(atX: point.x + 1, z: point.z) - terrain.original(atX: point.x - 1, z: point.z), z = terrain.original(atX: point.x, z: point.z + 1) - terrain.original(atX: point.x, z: point.z - 1)
            let dx = terrain.earth.change(atX: point.x + 0.25, z: point.z) - terrain.earth.change(atX: point.x - 0.25, z: point.z), dz = terrain.earth.change(atX: point.x, z: point.z + 0.25) - terrain.earth.change(atX: point.x, z: point.z - 0.25)
            let faces = simd_normalize(SIMD3<Float>(Float(-x / 2 - dx * 2), 1, Float(-z / 2 - dz * 2)))
            worst = max(worst, simd_distance(faces, normal))
            most = max(most, hypot(dx, dz) * 2)
        }
        #expect(worst < 0.03)
        #expect(most > 0.8, "it has steep sides")
    }

    /// Nobody pays for a hole that is somewhere else.
    @Test func onlyWhereSomebodyHasDugItIsDrawnFinely() {
        let terrain = Self.slope([SIMD2(9, 12)]), plain = Self.mesh(1, 1, terrain), dug = Self.mesh(0, 0, terrain)
        #expect(plain.points.count == 33 * 33)
        #expect(plain.indices.count == 32 * 32 * 6)
        #expect(plain.bare.allSatisfy { $0 == SIMD2(0, 1) })
        let extra = (dug.indices.count - 32 * 32 * 6) / 3
        #expect((100...300).contains(extra), "\(extra) triangles more")
    }

    /// What the picture of the ground goes by: how much of it is bare, how much of the sky there is to see, how level it was, and how far down it is.
    @Test func itKnowsWhatThereIsToSeeOfIt() throws {
        let terrain = Self.slope([SIMD2(9, 12)]), mesh = Self.mesh(0, 0, terrain), points = Self.placed(mesh, 0, 0, terrain)
        func at(_ x: Double, _ z: Double) throws -> Int { try #require(points.firstIndex { abs($0.x - x) < 1e-4 && abs($0.z - z) < 1e-4 }) }
        let floor = try at(9, 12), rim = try at(9.5, 12), away = try at(14, 12)
        #expect(mesh.bare[floor].x == 1 && mesh.bare[rim].x == 1 && mesh.bare[away].x == 0)
        #expect(mesh.bare[floor].y < 0.75, "\(mesh.bare[floor].y)")
        #expect(mesh.bare[floor].y < mesh.bare[rim].y - 0.05)
        #expect(mesh.bare[away].y == 1)
        #expect(mesh.bare.allSatisfy { (0...1).contains($0.x) && (0.2...1).contains($0.y) })
        #expect(abs(mesh.was[floor].y - -0.5) < 0.001 && mesh.was[away].y == 0)
        let before = Self.mesh(0, 0, terrain.untouched), same = try #require(before.points.firstIndex { $0.x == mesh.points[floor].x && $0.z == mesh.points[floor].z })
        #expect(abs(mesh.was[floor].x - before.normals[same].y) < 0.001)
        #expect(mesh.was[floor].x > 0.9 && mesh.normals[rim].y < 0.85)
        #expect(mesh.was[rim].x > 0.9, "what is steep there now was not before")
    }

    /// A heap takes away some of the sky beside it, and has all of it itself.
    @Test func onTopOfAHeapThereIsAllOfTheSky() throws {
        let terrain: Terrain = { var flat = Ground.flat(); flat.dig(SIMD2(9, 12), deep: -0.5); return flat }()
        let mesh = Self.mesh(0, 0, terrain), points = Self.placed(mesh, 0, 0, terrain)
        let top = try #require(points.firstIndex { $0.x == 9 && $0.z == 12 }), foot = try #require(points.firstIndex { $0.x == 9.75 && $0.z == 12 })
        #expect(mesh.bare[top].y == 1)
        #expect(mesh.bare[foot].y < 0.95)
    }

    // MARK: - From farther off

    @Test(arguments: [2, 4]) func fromFarOffItIsStillThere(_ step: Int) {
        let terrain = Self.slope([SIMD2(8, 12)], deep: 1), mesh = Self.mesh(0, 0, terrain, everyNth: step), points = Self.placed(mesh, 0, 0, terrain)
        #expect(mesh.indices.count == (32 / step) * (32 / step) * 6)
        let worst = points.map { abs($0.y - terrain.height(atX: $0.x, z: $0.z)) }.max() ?? 1
        #expect(worst < 0.001)
        let hole = points.firstIndex { $0.x == 8 && $0.z == 12 }!
        #expect(mesh.bare[hole].x == 1 && mesh.was[hole].y == -1)
        #expect(mesh.bare.filter { $0.x > 0 }.count < 6)
        // The light goes by the ground as it is now, a metre to either side.
        let turned = zip(points, mesh.normals).map { point, normal -> Float in
            let east = terrain.height(atX: point.x + 1, z: point.z) - terrain.height(atX: point.x - 1, z: point.z), south = terrain.height(atX: point.x, z: point.z + 1) - terrain.height(atX: point.x, z: point.z - 1)
            return point.x == 0 || point.z == 0 ? 0 : simd_distance(normal, simd_normalize(SIMD3<Float>(Float(-east / 2), 1, Float(-south / 2))))
        }.max() ?? 1
        #expect(turned < 0.001)
        #expect(mesh.normals.count == mesh.points.count && mesh.bare.count == mesh.points.count && mesh.was.count == mesh.points.count)
    }

    /// From far away a hole between two points is not there. So that has to be far away: see `TerrainNode`.
    @Test func aHoleBetweenItsPointsIsWhatACoarseChunkLoses() {
        let flat = Ground.flat()
        var dug = flat
        dug.dig(SIMD2(9.125, 13.125), deep: 0.5)
        #expect(TerrainMeshBuilder.lost(from: ChunkIndex(x: 0, z: 0), in: flat, everyNth: 2) < 0.001)
        #expect(abs(TerrainMeshBuilder.lost(from: ChunkIndex(x: 0, z: 0), in: dug, everyNth: 2) - 0.5) < 0.03)
        #expect(TerrainMeshBuilder.lost(from: ChunkIndex(x: 1, z: 0), in: dug, everyNth: 2) < 0.001)
        // It counts for every piece of ground that has some of it.
        var seam = flat
        seam.dig(SIMD2(32, 13.125), deep: 0.5)
        #expect(TerrainMeshBuilder.lost(from: ChunkIndex(x: 1, z: 0), in: seam, everyNth: 4) > 0.3)
    }

    /// Its node stands where it stood. Otherwise all of it is somewhere else for a picture whenever somebody digs in the middle.
    @Test func theMiddleOfItStaysWhereItIs() {
        let before = Self.slope([]), after = Self.slope([SIMD2(16, 16)]), chunk = ChunkIndex(x: 0, z: 0)
        #expect(TerrainMeshBuilder.middle(of: chunk, in: before) == TerrainMeshBuilder.middle(of: chunk, in: after))
    }

    /// Somebody has turned over all of it, and there are more points than two bytes can count.
    @Test @MainActor func allOfItCanBeDug() {
        var terrain = Ground.flat()
        for j in 0...256 { for i in 0...256 { terrain.earth[i, j] = -0.2 } }
        let mesh = Self.mesh(0, 0, terrain, skirt: 0.6), shape = mesh.geometry()
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.points.count })
        #expect(shape.elements.first?.primitiveCount == mesh.indices.count / 3)
        #expect(shape.elements.first?.bytesPerIndex == (mesh.points.count > 65_535 ? 4 : 2))
        #expect(shape.sources(for: .texcoord).count == 2)
        var big = mesh
        let more = 65_540 - mesh.points.count
        big.points += Array(repeating: .zero, count: more); big.normals += Array(repeating: SIMD3(0, 1, 0), count: more)
        big.bare += Array(repeating: .zero, count: more); big.was += Array(repeating: .zero, count: more)
        #expect(big.geometry().elements.first?.bytesPerIndex == 4)
    }
}
