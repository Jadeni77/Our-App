import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// On the main thread, because it makes shapes and what they are made of: see `SCNTransaction.workedOff`.
@MainActor
struct TerrainMeshBuilderTests {
    private func flatTerrain() -> Terrain {
        let n = 65   // exactly two chunks across, plus the shared seam column
        return Terrain(field: HeightField(width: n, depth: n,
                                          samples: [UInt8](repeating: 128, count: n * n)),
                       definition: IslandDefinition(assetName: "t", cellSize: 1,
                                                    heightScale: 100, seaLevel: 0))
    }

    @Test func aChunkHasAVertexPerCellCorner() {
        let geometry = TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain())
        let vertices = geometry.sources(for: .vertex).first
        // 32 cells → 33 vertices per side.
        #expect(vertices?.vectorCount == 33 * 33)
    }

    @Test func aChunkHasTwoTrianglesPerCell() {
        let geometry = TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain())
        #expect(geometry.elements.first?.primitiveCount == 32 * 32 * 2)
    }

    @Test func itCarriesNormalsAndTextureCoordinates() {
        let geometry = TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain())
        #expect(geometry.sources(for: .normal).isEmpty == false)
        #expect(geometry.sources(for: .texcoord).isEmpty == false)
    }

    /// **The seam test.** Chunk 0's last vertex column and chunk 1's first must
    /// be the same point in space. If the builder starts chunk 1 one cell late,
    /// the island has a crack down it that only appears at chunk boundaries —
    /// exactly the kind of wrong that looks almost right.
    @Test func neighbouringChunksShareTheirSeam() {
        let terrain = flatTerrain()
        let left = Self.placed(TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: terrain), ChunkIndex(x: 0, z: 0), terrain)
        let right = Self.placed(TerrainMeshBuilder.geometry(for: ChunkIndex(x: 1, z: 0), in: terrain), ChunkIndex(x: 1, z: 0), terrain)
        #expect(left.map(\.x).max() == 32 && right.map(\.x).min() == 32)
    }

    @Test func aFlatFieldMeshesAtItsScaledHeight() {
        let points = Self.placed(TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain()), ChunkIndex(x: 0, z: 0), flatTerrain())
        // 128/255 × 100 m ≈ 50.2 m
        #expect(points.allSatisfy { abs($0.y - 50.196) < 0.01 })
    }

    /// **Which way the ground faces was, until the final branch review,
    /// untested — and inverting every normal left all 41 tests green.**
    ///
    /// That is not a cosmetic gap. An inward-facing surface under
    /// physically-based lighting is lit from behind: it renders black, or near
    /// enough. This branch has already been bitten twice by exactly that
    /// symptom (the raw `.hdr` as lighting environment, and the daylight sky
    /// left up through the night), and both times it cost device time to find
    /// something a value assertion would have caught in milliseconds.
    ///
    /// Flat ground makes the expected answer exact rather than approximate:
    /// with every height equal, the central differences are zero and the
    /// normal is `(0, 2·cellSize, 0)` normalised — straight up, no tolerance
    /// argument to have.
    @Test func aFlatChunkFacesStraightUp() {
        let geometry = TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain())
        let normals = Self.vectors(from: geometry.sources(for: .normal).first)
        #expect(normals.count == 33 * 33)
        #expect(normals.allSatisfy { abs($0.x) < 0.0001 && abs($0.z) < 0.0001 })
        // `> 0.9999`, not `abs(y) > 0.9999`: an inverted normal is exactly
        // what this exists to catch, and a magnitude test would pass for it.
        #expect(normals.allSatisfy { $0.y > 0.9999 })
    }

    /// The other half of "renders black": **winding**.
    ///
    /// Normals feed the shading, but the rasteriser decides visibility from
    /// vertex order — front faces are counter-clockwise seen from the front.
    /// Swap two indices per triangle and the normals still say "up" while the
    /// island turns inside out: it disappears when you stand on it and is
    /// visible only from below. Nothing pinned this either, so both failure
    /// modes in the same family were open at once.
    ///
    /// Checked geometrically rather than by comparing index order, so it stays
    /// true if the builder is ever rewritten to emit triangles differently.
    @Test func everyTriangleWindsFrontFaceUp() {
        let geometry = TerrainMeshBuilder.geometry(for: ChunkIndex(x: 0, z: 0), in: flatTerrain())
        let vertices = Self.vectors(from: geometry.sources(for: .vertex).first)
        let indices = Self.indices(from: geometry.elements.first)
        #expect(indices.count == 32 * 32 * 6)

        var upwardFaces = 0
        for triangle in stride(from: 0, to: indices.count, by: 3) {
            let a = vertices[indices[triangle]]
            let b = vertices[indices[triangle + 1]]
            let c = vertices[indices[triangle + 2]]
            let ab = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
            let ac = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
            // Only the y component of ab × ac matters on flat ground: positive
            // means counter-clockwise seen from above, i.e. facing the sky.
            let crossY = ab.z * ac.x - ab.x * ac.z
            if crossY > 0 { upwardFaces += 1 }
        }
        #expect(upwardFaces == indices.count / 3)
    }

    // MARK: - From further off

    private func hills() -> Terrain { Ground.drawn { x, z in 30 + sin(x * 0.21) * 6 + cos(z * 0.17) * 5 } }

    /// Fewer triangles is the whole reason for it.
    @Test(arguments: [2, 4])
    func aCoarserChunkIsCheaper(step: Int) {
        let coarse = TerrainMeshBuilder.mesh(for: ChunkIndex(x: 0, z: 0), in: hills(), everyNth: step, skirt: 0).geometry()
        #expect(coarse.elements.first?.primitiveCount == (32 / step) * (32 / step) * 2)
    }

    /// It covers the same ground, and where it has a vertex it agrees with the
    /// fine one to the millimetre — or walking toward a hill moves the hill.
    @Test(arguments: [2, 4])
    func aCoarserChunkIsTheSameGround(step: Int) {
        let terrain = hills(), chunk = ChunkIndex(x: 1, z: 0)
        let coarse = Self.placed(TerrainMeshBuilder.mesh(for: chunk, in: terrain, everyNth: step, skirt: 0).geometry(), chunk, terrain)
        #expect(coarse.map(\.x).min() == 32 && coarse.map(\.x).max() == 64)
        #expect(coarse.map(\.z).min() == 0 && coarse.map(\.z).max() == 32)
        #expect(coarse.allSatisfy { abs(Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z))) < 0.001 })
    }

    /// Two neighbours at different detail leave gaps along their seam. What
    /// covers them hangs from the rim, straight down, and faces outward: the
    /// only side it is ever seen from.
    @Test func theSkirtHangsFromTheRimAndFacesOut() {
        let plain = TerrainMeshBuilder.mesh(for: ChunkIndex(x: 0, z: 0), in: hills(), everyNth: 4, skirt: 0).geometry()
        let skirted = TerrainMeshBuilder.mesh(for: ChunkIndex(x: 0, z: 0), in: hills(), everyNth: 4, skirt: 2).geometry()
        let points = Self.vectors(from: skirted.sources(for: .vertex).first), indices = Self.indices(from: skirted.elements.first)
        let inner = Self.vectors(from: plain.sources(for: .vertex).first).count, faces = Self.indices(from: plain.elements.first).count
        #expect(points.count == inner + 9 * 4)
        #expect(indices.count == faces + 8 * 4 * 6)
        for face in stride(from: faces, to: indices.count, by: 3) {
            let corners = (0..<3).map { SIMD3<Float>(points[indices[face + $0]]) }
            let normal = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            let out = SIMD2(corners[0].x + corners[1].x + corners[2].x, corners[0].z + corners[1].z + corners[2].z) / 3
            #expect(abs(normal.y) < 0.001)
            #expect(simd_dot(SIMD2(normal.x, normal.z), out) > 0)
        }
        for point in points[inner...] {
            #expect(points[..<inner].contains { $0.x == point.x && $0.z == point.z && abs($0.y - 2 - point.y) < 0.001 })
        }
    }

    /// What drawing it coarsely would cost, which decides how far away a chunk
    /// has to be first: nothing on a plain slope, and most of its height for a
    /// rock that stands between two vertices.
    @Test func whatACoarseChunkLosesIsMeasured() {
        let slope = Ground.drawn { x, z in 20 + x * 0.3 + z * 0.1 }
        #expect(TerrainMeshBuilder.lost(from: ChunkIndex(x: 0, z: 0), in: slope, everyNth: 4) < 0.01)
        let rock = Ground.drawn { x, z in x == 18 && z == 13 ? 29 : 20 }
        #expect(abs(TerrainMeshBuilder.lost(from: ChunkIndex(x: 0, z: 0), in: rock, everyNth: 4) - 9) < 0.01)
        #expect(TerrainMeshBuilder.lost(from: ChunkIndex(x: 1, z: 1), in: rock, everyNth: 4) < 0.01)
    }

    /// A chunk is drawn as finely as its node is near, so that has to stand in it.
    /// All four of its corners are equally far from there.
    @Test func aChunkIsMeasuredFromItsOwnMiddle() {
        let terrain = hills(), chunk = ChunkIndex(x: 1, z: 0), middle = TerrainMeshBuilder.middle(of: chunk, in: terrain)
        #expect(middle.x == 48 && middle.z == 16)
        #expect(abs(Double(middle.y) - terrain.height(atX: 48, z: 16)) < 0.001)
        let box = TerrainMeshBuilder.geometry(for: chunk, in: terrain).boundingBox
        #expect(box.min.x == -16 && box.max.x == 16 && box.min.z == -16 && box.max.z == 16)
        #expect(box.min.y < 0 && box.max.y > 0)
    }

    // MARK: - Reading geometry back

    /// The points of a chunk where they are in the world.
    private static func placed(_ geometry: SCNGeometry, _ chunk: ChunkIndex, _ terrain: Terrain) -> [SIMD3<Float>] {
        let middle = TerrainMeshBuilder.middle(of: chunk, in: terrain)
        return vectors(from: geometry.sources(for: .vertex).first).map { SIMD3($0) + middle }
    }

    /// `SCNGeometrySource` has no accessor for its values, so unpack the raw
    /// buffer. Asserting the layout first rather than assuming it: if SceneKit
    /// ever hands back `Double` components or an interleaved stride, a wrong
    /// reader would produce garbage that reads as a *terrain* bug.
    private static func vectors(from source: SCNGeometrySource?) -> [SCNVector3] {
        guard let source else { return [] }
        #expect(source.bytesPerComponent == MemoryLayout<Float>.size)
        #expect(source.componentsPerVector == 3)
        return source.data.withUnsafeBytes { raw in
            (0..<source.vectorCount).map { index in
                let base = source.dataOffset + index * source.dataStride
                return SCNVector3(
                    raw.loadUnaligned(fromByteOffset: base, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: base + 8, as: Float.self)
                )
            }
        }
    }

    private static func indices(from element: SCNGeometryElement?) -> [Int] {
        guard let element else { return [] }
        #expect(element.primitiveType == .triangles)
        // Two bytes each: a chunk has a thousand corners, and a quarter of a
        // million of these are in memory at once.
        #expect(element.bytesPerIndex == MemoryLayout<UInt16>.size)
        let count = element.primitiveCount * 3
        return element.data.withUnsafeBytes { raw in
            (0..<count).map { Int(raw.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) }
        }
    }
}
