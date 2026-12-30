import Foundation
import simd

/// Lumps and crumbs of earth on ground that somebody has been at.
///
/// **They are part of the ground's own mesh.** The picture on that goes by where it is in the world, so each of them is of the earth that it
/// lies on, and there is nothing more to be drawn for them than a few triangles.
///
/// Which there are, how big they are and how they lie is up to where they are: it is the same whenever somebody looks, and nobody has to
/// keep them.
enum Crumbs {
    /// Up to so many on a sixteenth of a square metre, how often there is one where the earth is loose, and where it still lies as it lay.
    private static let most = 3, often: (loose: Float, firm: Float) = (0.62, 0.26)
    /// How big they are, in metres from the middle. There are far more small ones.
    private static let small: Float = 0.013, big: Float = 0.055
    /// How much of the ground has to be bare where one lies: there is none in the grass at the edge.
    private static let bare = 0.6

    static func strew(over chunk: ChunkIndex, on terrain: Terrain, onto mesh: inout TerrainMeshBuilder.Mesh) {
        guard !terrain.earth.plots.isEmpty else { return }
        let cells = ChunkGrid.cellsPerChunk, fine = Earthwork.fine, middle = TerrainMeshBuilder.middle(of: chunk, in: terrain)
        // Sand runs, and does not hold together.
        let beach = terrain.definition.seaLevel + (GroundCover.sand.none + GroundCover.sand.all) / 2
        for z in chunk.z * cells..<(chunk.z + 1) * cells {
            for x in chunk.x * cells..<(chunk.x + 1) * cells {
                guard let plot = terrain.earth.plots[CellIndex(x: x, z: z)], terrain.original(atX: Double(x), z: Double(z)) > beach else { continue }
                for n in 0..<16 where plot[n] != Earthwork.untouched {
                    let point = SIMD2(x * fine + n % fine, z * fine + n / fine), isLoose = plot[n] > 20
                    for k in 0..<most { lay(k, at: point, isLoose, on: terrain, from: middle, onto: &mesh) }
                }
            }
        }
    }

    /// The one that lies there, if there is one.
    private static func lay(_ k: Int, at point: SIMD2<Int>, _ isLoose: Bool, on terrain: Terrain, from middle: SIMD3<Float>, onto mesh: inout TerrainMeshBuilder.Mesh) {
        func roll(_ n: Int) -> Float { Shaders.roll(SIMD2(Float(point.x + 2500 * k), Float(point.y + 2500 * n))) }
        // They lie in groups.
        let here = SIMD2<Float>(Float(point.x), Float(point.y)) / Float(Earthwork.fine), crowd = 0.5 + 0.5 * sin(here.x * 3.1 + sin(here.y * 2.3) * 2) * cos(here.y * 2.7 + 1)
        guard roll(0) < (isLoose ? often.loose : often.firm) * (0.25 + crowd) else { return }
        let at = here + (SIMD2(roll(1), roll(2)) - 0.5) / Float(Earthwork.fine), x = Double(at.x), z = Double(at.y)
        guard terrain.earth.bare(atX: x, z: z) > bare else { return }
        let size = small + (big - small) * pow(roll(3), 5), turn = roll(4) * 2 * .pi, long = 0.75 + 0.5 * roll(5), flat = 0.6 + 0.35 * roll(6)
        let change = Float(terrain.earth.change(atX: x, z: z)), foot = SIMD3(at.x, Float(terrain.height(atX: x, z: z)) + size * 0.15, at.y) - middle
        // From farther off than a step nobody sees how many sides a small one has.
        let shape = size > 0.026 ? lump : crumb
        let points = shape.points.enumerated().map { m, p -> SIMD3<Float> in
            let much = size * (0.75 + 0.5 * roll(7 + m))
            return SIMD3((p.x * cos(turn) - p.z * sin(turn)) * long, p.y * flat, p.x * sin(turn) + p.z * cos(turn)) * much
        }
        for side in shape.sides {
            let p = side.map { points[$0] }
            // What is in the ground nobody sees.
            guard max(p[0].y, p[1].y, p[2].y) > -size * 0.1 else { continue }
            let out = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
            for corner in p {
                // Broken, but not cut, and nearly as light as what it lies on. And what is low on it has the ground right beside it.
                let round = simd_normalize(out + simd_normalize(corner) * 0.6 + SIMD3(0, 0.6, 0)), sky: Float = corner.y > 0 ? 1 : 0.72
                mesh.indices.append(mesh.add(foot + corner, round, bare: SIMD2(1, sky), was: SIMD2(1, change)))
            }
        }
    }

    typealias Shape = (points: [SIMD3<Float>], sides: [[Int]])
    /// Eight sides, and twenty.
    static let crumb: Shape = ([SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0), SIMD3(0, 0, 1), SIMD3(0, 0, -1)],
                                       [[2, 4, 0], [2, 1, 4], [2, 5, 1], [2, 0, 5], [3, 0, 4], [3, 4, 1], [3, 1, 5], [3, 5, 0]])
    static let lump: Shape = {
        let t = (1 + Float(5).squareRoot()) / 2
        let corners: [SIMD3<Float>] = [SIMD3(-1, t, 0), SIMD3(1, t, 0), SIMD3(-1, -t, 0), SIMD3(1, -t, 0), SIMD3(0, -1, t), SIMD3(0, 1, t),
                                       SIMD3(0, -1, -t), SIMD3(0, 1, -t), SIMD3(t, 0, -1), SIMD3(t, 0, 1), SIMD3(-t, 0, -1), SIMD3(-t, 0, 1)]
        return (corners.map { simd_normalize($0) },
                [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
                 [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]])
    }()
}
