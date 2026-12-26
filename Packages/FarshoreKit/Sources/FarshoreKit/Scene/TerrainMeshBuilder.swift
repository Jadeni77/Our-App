import Foundation
import SceneKit

/// One chunk of terrain as `SCNGeometry`.
public enum TerrainMeshBuilder {
    /// Where a chunk's node has to stand, in the world: in the middle of its own
    /// ground. Every point of it is measured from there.
    ///
    /// **Not in the corner of the island with all the others**, although every one
    /// of them would look right there. SceneKit picks how finely to draw a chunk by
    /// how far ahead of the camera its *node* is, and never asks where the shape
    /// that hangs on it is. From the corner that came out as the far side of the
    /// island for the ground under your feet, or right beside you for the mountain,
    /// depending on which way you looked.
    static func middle(of chunk: ChunkIndex, in terrain: Terrain) -> SIMD3<Float> {
        let size = Double(ChunkGrid.cellsPerChunk) * terrain.definition.cellSize
        let x = (Double(chunk.x) + 0.5) * size, z = (Double(chunk.z) + 0.5) * size
        return SIMD3(Float(x), Float(terrain.height(atX: x, z: z)), Float(z))
    }

    /// Builds the chunk **inclusive of its far edge**: a 32-cell chunk is 33
    /// vertices across, and its last column is its neighbour's first. Its points
    /// are measured from the `middle` of it, which is where its node has to stand.
    ///
    /// Sharing the seam closes the island all but for the last digit. Two
    /// neighbours measured from two middles do not always round to the same dot,
    /// and a pinhole of sky shows between them. That is why even the finest
    /// version of the ground is drawn with a skirt (`TerrainNode`).
    ///
    /// The ground is painted by where it is in the world (`Shaders.ground`),
    /// which is why it never shows a seam. The texture coordinates are here
    /// only because SceneKit will not run a material with textures of its own
    /// on a mesh without them.
    public static func geometry(for chunk: ChunkIndex, in terrain: Terrain) -> SCNGeometry {
        mesh(for: chunk, in: terrain, everyNth: 1, skirt: 0).geometry()
    }

    /// What a chunk is drawn from. Only numbers, so that many threads can work them out at once:
    /// what SceneKit is told has to be finished on the thread that told it (`SCNTransaction.workedOff`).
    struct Mesh: Sendable {
        let name: String
        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt16] = []

        func geometry() -> SCNGeometry {
            let geometry = SCNGeometry(sources: [.points(points), .normals(normals), .uvs(points.map { SIMD2($0.x, $0.z) })],
                                       elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
            geometry.name = name
            return geometry
        }
    }

    /// The same chunk from every `everyNth` vertex, with a skirt of `skirt`
    /// metres hanging from its rim. Two neighbours do not quite meet, and at
    /// different detail not nearly; the skirt is what you see through the gap in
    /// place of the sky.
    static func mesh(for chunk: ChunkIndex, in terrain: Terrain, everyNth step: Int, skirt: Float) -> Mesh {
        let cells = ChunkGrid.cellsPerChunk / step
        let side = cells + 1
        let field = terrain.field
        let cellSize = Float(terrain.definition.cellSize)
        let tall = Float(terrain.definition.heightScale) / Float(UInt16.max)
        let originX = chunk.x * ChunkGrid.cellsPerChunk
        let originZ = chunk.z * ChunkGrid.cellsPerChunk
        let middle = middle(of: chunk, in: terrain)

        func height(_ x: Int, _ z: Int) -> Float { Float(field.sample(x: x, z: z)) * tall }

        var points: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        points.reserveCapacity(side * side + (skirt > 0 ? side * 4 : 0))
        normals.reserveCapacity(points.capacity)
        for i in 0..<side {
            for j in 0..<side {
                let x = originX + j * step, z = originZ + i * step
                points.append(SIMD3(Float(x) * cellSize, height(x, z), Float(z) * cellSize) - middle)
                // Central differences over one cell. Cheaper and steadier than
                // averaging face normals, and it reads the same surface the
                // player actually walks on.
                normals.append(simd_normalize(SIMD3(height(x - 1, z) - height(x + 1, z), 2 * cellSize,
                                                    height(x, z - 1) - height(x, z + 1))))
            }
        }

        var indices: [UInt16] = []
        indices.reserveCapacity(cells * cells * 6 + (skirt > 0 ? cells * 24 : 0))
        for i in 0..<cells {
            for j in 0..<cells {
                let topLeft = UInt16(i * side + j), topRight = topLeft + 1
                let bottomLeft = UInt16((i + 1) * side + j), bottomRight = bottomLeft + 1
                // Split along the flatter diagonal, so a ridge is a ridge and
                // not a row of teeth.
                let a = points[Int(topLeft)].y, b = points[Int(topRight)].y
                let c = points[Int(bottomLeft)].y, d = points[Int(bottomRight)].y
                indices += abs(a - d) < abs(b - c)
                    ? [topLeft, bottomLeft, bottomRight, topLeft, bottomRight, topRight]
                    : [topLeft, bottomLeft, topRight, topRight, bottomLeft, bottomRight]
            }
        }

        if skirt > 0 {
            // Round the rim the same way each time, so every face looks out.
            let last = side - 1
            let rims: [[Int]] = [(0...last).map { last - $0 }, (0...last).map { $0 * side },
                                 (0...last).map { last * side + $0 }, (0...last).map { (last - $0) * side + last }]
            for rim in rims {
                let base = UInt16(points.count)
                for i in rim {
                    points.append(points[i] - SIMD3(0, skirt, 0))
                    normals.append(normals[i])
                }
                for k in 0..<last {
                    let a = UInt16(rim[k]), b = UInt16(rim[k + 1]), c = base + UInt16(k), d = c + 1
                    indices += [a, c, b, b, c, d]
                }
            }
        }

        return Mesh(name: "chunk-\(chunk.x)-\(chunk.z)", points: points, normals: normals, indices: indices)
    }

    /// The most the ground moves, in metres, when a chunk is drawn from every
    /// `everyNth` vertex instead of from all of them.
    static func lost(from chunk: ChunkIndex, in terrain: Terrain, everyNth step: Int) -> Double {
        let field = terrain.field, tall = terrain.definition.heightScale / Double(UInt16.max)
        let originX = chunk.x * ChunkGrid.cellsPerChunk, originZ = chunk.z * ChunkGrid.cellsPerChunk
        var worst = 0.0
        for z in 0...ChunkGrid.cellsPerChunk {
            for x in 0...ChunkGrid.cellsPerChunk {
                // The corners of the coarse square this vertex is inside.
                let x0 = min(x / step * step, ChunkGrid.cellsPerChunk - step), z0 = min(z / step * step, ChunkGrid.cellsPerChunk - step)
                let fx = Double(x - x0) / Double(step), fz = Double(z - z0) / Double(step)
                func height(_ dx: Int, _ dz: Int) -> Double { Double(field.sample(x: originX + x0 + dx, z: originZ + z0 + dz)) }
                let near = height(0, 0) + (height(step, 0) - height(0, 0)) * fx
                let far = height(0, step) + (height(step, step) - height(0, step)) * fx
                worst = max(worst, abs(near + (far - near) * fz - Double(field.sample(x: originX + x, z: originZ + z))))
            }
        }
        return worst * tall
    }
}
