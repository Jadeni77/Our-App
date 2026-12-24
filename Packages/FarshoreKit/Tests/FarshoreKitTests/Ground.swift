import Foundation
@testable import FarshoreKit

/// Small pieces of ground, drawn for one test.
enum Ground {
    /// Sixty-four metres square, as high as you say at each corner of the grid. `like` is
    /// the island whose map of woods and gullies it is painted by.
    static func drawn(seaLevel: Double = 0, like island: String = "t", _ height: (_ x: Double, _ z: Double) -> Double) -> Terrain {
        let n = 65, tallest = 100.0
        var samples: [UInt16] = []
        for z in 0..<n {
            for x in 0..<n { samples.append(UInt16((min(max(height(Double(x), Double(z)) / tallest, 0), 1) * 65_535).rounded())) }
        }
        return Terrain(field: HeightField(width: n, depth: n, samples: samples),
                       definition: IslandDefinition(assetName: island, cellSize: 1, heightScale: tallest, seaLevel: seaLevel))
    }

    static func flat(at height: Double = 50) -> Terrain { drawn { _, _ in height } }
}
