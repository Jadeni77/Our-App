import Foundation
import simd

/// The island as a gull knows it: where there is sand to stand on, and where somebody lives.
struct Shore {
    let terrain: Terrain
    var obstacles: Obstacles
    var camps: [SIMD2<Double>] = []

    var sea: Double { terrain.definition.seaLevel }
    func ground(_ at: SIMD2<Double>) -> Double { terrain.height(atX: at.x, z: at.y) }

    /// Sand that the sea does not get to, and room for a gull on it.
    func isSand(_ at: SIMD2<Double>) -> Bool {
        (sea + 0.2...sea + 1.4).contains(ground(at)) && terrain.steepness(atX: at.x, z: at.y, within: 0.5) < 0.3 && obstacles.isClear(x: at.x, z: at.y, radius: 0.35)
    }

    /// Whether nobody lives there.
    func isWild(_ at: SIMD2<Double>) -> Bool { camps.allSatisfy { simd_distance($0, at) > GullRules.shy } }
}
