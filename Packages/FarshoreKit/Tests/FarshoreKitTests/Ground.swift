import Foundation
import simd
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

extension Terrain {
    /// The same island after somebody has done that to it.
    func with(_ earth: Earthwork) -> Terrain {
        var it = self
        it.earth = earth
        return it
    }

    /// Somebody has dug a hole there, that deep, or thrown up a heap if it is less than nothing. It has steep sides, and is as wide as it takes for that.
    mutating func dig(_ spot: SIMD2<Double>, deep: Double, flat: Double = 0.2) {
        let reach = abs(deep) + flat, low = ((spot - reach) * 4).rounded(.up), high = ((spot + reach) * 4).rounded(.down)
        for j in Int(low.y)...Int(high.y) {
            for i in Int(low.x)...Int(high.x) {
                let much = abs(deep) - max(simd_distance(SIMD2(Double(i), Double(j)) / 4, spot) - flat, 0)
                if much > 0 { earth[i, j] = deep < 0 ? much : -much }
            }
        }
    }

    /// And has made all of it as high again as it was.
    mutating func fill() {
        for (cell, plot) in earth.plots {
            for n in 0..<16 where plot[n] != Earthwork.untouched { earth[cell.x * 4 + n % 4, cell.z * 4 + n / 4] = 0 }
        }
    }
}
