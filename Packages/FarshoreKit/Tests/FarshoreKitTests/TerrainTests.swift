import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The heightmap is the one thing every device must agree on exactly — it is
/// what replaces "generate from a seed" (F2). Sampling has to be a pure
/// function of the asset, with no floating-point drift anybody could argue with.
struct TerrainTests {
    /// A 3×3 field: flat 0 except the middle sample at 255.
    private func spike() -> Terrain {
        var samples = [UInt8](repeating: 0, count: 9)
        samples[4] = 255
        let field = HeightField(width: 3, depth: 3, samples: samples)
        let definition = IslandDefinition(assetName: "test",
                                          cellSize: 1.0,
                                          heightScale: 100.0,
                                          seaLevel: 0)
        return Terrain(field: field, definition: definition)
    }

    @Test func aSampleReadsItsFullHeight() {
        #expect(spike().height(atX: 1.0, z: 1.0) == 100.0)
    }

    @Test func betweenSamplesItInterpolates() {
        // Halfway from the 0 at (0,1) to the 255 at (1,1).
        #expect(abs(spike().height(atX: 0.5, z: 1.0) - 50.0) < 0.0001)
    }

    /// Off the edge must clamp rather than trap. A player walking off the map
    /// is a bug, but crashing is a worse one, and the fail-soft principle says
    /// which way to lean (principle 7).
    @Test func outsideTheFieldItClampsToTheEdge() {
        #expect(spike().height(atX: -50.0, z: -50.0) == 0.0)
        #expect(spike().height(atX: 500.0, z: 500.0) == 0.0)
    }

    @Test func worldPositionAndCellRoundTrip() {
        let terrain = spike()
        let cell = terrain.cell(atX: 2.0, z: 1.0)
        #expect(cell == CellIndex(x: 2, z: 1))
        let back = terrain.worldPosition(of: cell)
        #expect(back.x == 2.0)
        #expect(back.z == 1.0)
    }

    @Test func cellSizeScalesWorldDistance() {
        var samples = [UInt8](repeating: 0, count: 9)
        samples[4] = 255
        let field = HeightField(width: 3, depth: 3, samples: samples)
        let definition = IslandDefinition(assetName: "test",
                                          cellSize: 4.0,
                                          heightScale: 100.0,
                                          seaLevel: 0)
        let terrain = Terrain(field: field, definition: definition)
        // The peak sample now sits 4 metres out, not 1.
        #expect(terrain.height(atX: 4.0, z: 4.0) == 100.0)
    }

    // MARK: - What somebody has done to it

    @Test func theGroundIsAsHighAsItWasAndWhatHasBeenDoneToIt() {
        var terrain = Ground.drawn { x, _ in 20 + x * 0.1 }
        let was = terrain.height(atX: 10.25, z: 8)
        terrain.earth[41, 32] = -0.5
        #expect(abs(terrain.height(atX: 10.25, z: 8) - (was - 0.5)) < 1e-9)
        #expect(terrain.original(atX: 10.25, z: 8) == was)
        #expect(abs(terrain.surface(atX: 10.25, z: 8) - (was - 0.5)) < 1e-9)
        #expect(terrain.height(atX: 12, z: 8) == terrain.original(atX: 12, z: 8))
    }

    @Test func aHoleHasSides() {
        var terrain = Ground.flat()
        for j in 38...42 { for i in 38...42 { terrain.earth[i, j] = -0.5 } }
        #expect(terrain.steepness(atX: 10, z: 10, within: 0.25) < 1e-9, "its floor is level")
        #expect(abs(terrain.steepness(atX: 10.625, z: 10, within: 0.125) - 2) < 1e-6)
    }

    /// Whatever is worked out from the island is worked out from how it was made.
    @Test func whatHasBeenDoneToItCanBeLeftOut() {
        var terrain = Ground.flat()
        terrain.earth[40, 40] = -0.5
        let was = terrain.untouched
        #expect(was.height(atX: 10, z: 10) == terrain.original(atX: 10, z: 10))
        #expect(was.earth == Earthwork())
        #expect(terrain.levelled(at: [SIMD2(30, 30)]).earth == terrain.earth, "a spring does not fill a hole")
        // Nor does one pull it down that has been dug right there. It would be somewhere else on the next day.
        #expect(terrain.levelled(at: [SIMD2(10, 10)]).field.samples == was.levelled(at: [SIMD2(10, 10)]).field.samples)
    }
}
