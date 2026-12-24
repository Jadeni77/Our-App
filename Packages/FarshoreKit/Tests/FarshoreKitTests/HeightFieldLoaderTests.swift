import Foundation
import Testing
@testable import FarshoreKit

/// The asset IS the terrain (F2), so "did it load, and is it the shape we
/// think" is a real test rather than a formality.
struct HeightFieldLoaderTests {
    @Test func itLoadsTheShippedIsland() throws {
        let field = try HeightFieldLoader.load(.farshore02, from: .module)
        #expect(field.width == 512)
        #expect(field.depth == 512)
        #expect(field.samples.count == 512 * 512)
    }

    /// It has to actually be an island: well up in the middle, and under deep
    /// water all the way round. A loader that silently returned zeroes would
    /// pass every other test in this file.
    @Test func theIslandIsHighInTheMiddleAndUnderWaterAllRoundTheEdge() throws {
        let island = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let sea = island.definition.seaLevel
        #expect(island.height(atX: 256, z: 256) > sea + 1)
        #expect((0..<512).contains { island.field.sample(x: $0, z: 200) > 40_000 })
        for i in stride(from: 0.0, through: island.extent, by: 3) {
            for edge in [(i, 0), (i, island.extent), (0, i), (island.extent, i)] {
                #expect(island.height(atX: edge.0, z: edge.1) < sea - LocomotionRules.wadingDepth, "at \(edge)")
            }
        }
    }

    @Test func aMissingAssetFailsSoftlyAndSaysWhich() {
        let missing = IslandDefinition(assetName: "no-such-island",
                                       cellSize: 1, heightScale: 1, seaLevel: 0)
        #expect(throws: HeightFieldLoader.LoadError.self) {
            try HeightFieldLoader.load(missing, from: .module)
        }
    }
}
