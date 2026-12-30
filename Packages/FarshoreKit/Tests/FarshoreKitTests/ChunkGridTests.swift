import Foundation
import Testing
@testable import FarshoreKit

/// "Rebuild only the changed chunk" is the performance claim the whole design
/// rests on, so what a single edit touches is a tested fact, not an assumption.
struct ChunkGridTests {
    private func terrain(width: Int = 96, depth: Int = 96) -> Terrain {
        Terrain(field: HeightField(width: width, depth: depth,
                                   samples: [UInt8](repeating: 0, count: width * depth)),
                definition: IslandDefinition(assetName: "test", cellSize: 1,
                                             heightScale: 10, seaLevel: 0))
    }

    @Test func aCellMapsIntoItsChunk() {
        #expect(ChunkGrid.chunk(containing: CellIndex(x: 0, z: 0)) == ChunkIndex(x: 0, z: 0))
        #expect(ChunkGrid.chunk(containing: CellIndex(x: 31, z: 31)) == ChunkIndex(x: 0, z: 0))
        #expect(ChunkGrid.chunk(containing: CellIndex(x: 32, z: 31)) == ChunkIndex(x: 1, z: 0))
    }

    /// An edit in the middle of a chunk is the cheap, common case.
    @Test func anInteriorEditTouchesOneChunk() {
        let touched = ChunkGrid.chunksTouched(byEditing: CellIndex(x: 10, z: 10), in: terrain())
        #expect(touched == [ChunkIndex(x: 0, z: 0)])
    }

    /// **The case that would silently crack the world open.** Chunks share the
    /// vertices along their seam, so editing a cell on the boundary changes
    /// geometry in the neighbour too. Rebuilding only "its" chunk leaves a
    /// visible tear that no test of the interior case would ever catch.
    @Test func anEditOnASeamTouchesBothSides() {
        let touched = ChunkGrid.chunksTouched(byEditing: CellIndex(x: 32, z: 10), in: terrain())
        #expect(touched == [ChunkIndex(x: 0, z: 0), ChunkIndex(x: 1, z: 0)])
    }

    @Test func anEditOnACornerTouchesFour() {
        let touched = ChunkGrid.chunksTouched(byEditing: CellIndex(x: 32, z: 32), in: terrain())
        #expect(touched == [ChunkIndex(x: 0, z: 0), ChunkIndex(x: 1, z: 0),
                            ChunkIndex(x: 0, z: 1), ChunkIndex(x: 1, z: 1)])
    }

    /// How somebody has dug shows as far as how much sky there is to see over it, which is a metre and a quarter.
    @Test(arguments: [(29, false), (30, true), (31, true), (33, true), (34, false)]) func soDoesOneBesideIt(_ x: Int, _ isBoth: Bool) {
        let here = ChunkIndex(x: x / 32, z: 0), both: Set = [ChunkIndex(x: 0, z: 0), ChunkIndex(x: 1, z: 0)]
        #expect(ChunkGrid.chunksTouched(byEditing: CellIndex(x: x, z: 10), in: terrain()) == (isBoth ? both : [here]))
        let along: Set = [ChunkIndex(x: 0, z: 0), ChunkIndex(x: 0, z: 1)]
        #expect(ChunkGrid.chunksTouched(byEditing: CellIndex(x: 10, z: x), in: terrain()) == (isBoth ? along : [ChunkIndex(x: 0, z: x / 32)]))
    }

    /// The spike's gate says at most four. Nothing may quietly exceed it.
    @Test func nothingEverTouchesMoreThanFour() {
        let world = terrain()
        for x in 0..<96 {
            for z in 0..<96 {
                let touched = ChunkGrid.chunksTouched(byEditing: CellIndex(x: x, z: z), in: world)
                #expect(touched.count <= 4)
            }
        }
    }

    /// **The guard this pins is invisible unless the edit is on a seam.**
    ///
    /// Cell (0, 0) is on both seams, and so is (95, 95): the neighbours on the
    /// far side of those are proposed, and only the guard rejects them.
    ///
    /// It has to be an equality, not `allSatisfy`: the point is that they
    /// are *absent*, and a predicate over the surviving set cannot see
    /// something that is missing.
    @Test func edgeChunksDoNotClaimNeighboursThatDoNotExist() {
        let world = terrain()
        let farCorner = ChunkGrid.chunksTouched(byEditing: CellIndex(x: 95, z: 95), in: world)
        #expect(farCorner == [ChunkIndex(x: 2, z: 2)])

        let origin = ChunkGrid.chunksTouched(byEditing: CellIndex(x: 0, z: 0), in: world)
        #expect(origin == [ChunkIndex(x: 0, z: 0)])
    }
}
