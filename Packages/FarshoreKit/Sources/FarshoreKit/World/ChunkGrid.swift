import Foundation

/// One rebuildable piece of terrain geometry.
public struct ChunkIndex: Hashable, Sendable {
    public let x: Int
    public let z: Int
    public init(x: Int, z: Int) { self.x = x; self.z = z }
}

/// How cells map onto rebuildable pieces.
public enum ChunkGrid {
    /// 32×32 cells ≈ 2,048 triangles per chunk. Small enough that rebuilding
    /// one is imperceptible, large enough that a 512 m island is 256 chunks
    /// rather than thousands of draw calls. The spike measured this.
    public static let cellsPerChunk = 32

    public static func chunk(containing cell: CellIndex) -> ChunkIndex {
        ChunkIndex(x: Int(floor(Double(cell.x) / Double(cellsPerChunk))),
                   z: Int(floor(Double(cell.z) / Double(cellsPerChunk))))
    }

    /// How many cells away a chunk still looks different when somebody digs: it goes by how much of the sky there is to see over the ground
    /// around it (`DugGround`).
    static let reach = 2

    /// Every chunk that looks different once somebody has been at this cell.
    ///
    /// **It is not always one.** Adjacent chunks share the vertices along their
    /// seam, so a cell sitting on a boundary is a vertex in up to four meshes, and the light on
    /// either side of it goes by what is on the other.
    /// Rebuilding only "its" chunk leaves a visible tear along the seam — and
    /// no test of an interior edit would ever catch it, because interior edits
    /// really do touch exactly one.
    public static func chunksTouched(byEditing cell: CellIndex, in terrain: Terrain) -> Set<ChunkIndex> {
        var touched: Set<ChunkIndex> = []
        for z in [cell.z - reach, cell.z + reach] {
            for x in [cell.x - reach, cell.x + reach] {
                let candidate = chunk(containing: CellIndex(x: x, z: z))
                guard candidate.x >= 0, candidate.z >= 0,
                      candidate.x < terrain.chunkCountX,
                      candidate.z < terrain.chunkCountZ else { continue }
                touched.insert(candidate)
            }
        }
        return touched
    }
}
