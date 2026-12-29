import Foundation
import simd

/// The island as a gull knows it, and a crab: where there is sand to stand on, where the sea is, and where somebody lives.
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

    /// Sand that the waves get to, and room for a crab on it.
    func isWet(_ at: SIMD2<Double>) -> Bool {
        (sea + 0.04...sea + 0.4).contains(ground(at)) && terrain.steepness(atX: at.x, z: at.y, within: 0.5) < 0.45 && obstacles.isClear(x: at.x, z: at.y, radius: CrabRules.room)
    }

    /// The nearest place in the sea that is deep enough for a crab, straight ahead from there and with nothing in the way.
    /// - Parameter somebody: it does not go right past them if there is another way.
    func wayOut(from place: SIMD2<Double>, past somebody: SIMD2<Double>?) -> SIMD2<Double>? {
        var best: (spot: SIMD2<Double>, far: Double)?
        for k in 0..<32 {
            let angle = Double(k) * .pi / 16, way = SIMD2(sin(angle), cos(angle))
            for step in 0...40 {
                let far = 0.25 * Double(step), spot = place + way * far, high = ground(spot) - sea
                guard high < 0.7, obstacles.isClear(x: spot.x, z: spot.y, radius: CrabRules.body) else { break }
                guard high < -CrabRules.deep else { continue }
                var long = far
                if let somebody {
                    let along = min(max(simd_dot(somebody - place, way), 0), far)
                    // It would rather go some metres farther than right past them.
                    long += 6 * max(CrabRules.aside - simd_distance(place + way * along, somebody), 0)
                }
                if long < best?.far ?? .infinity { best = (spot, long) }
                break
            }
        }
        return best?.spot
    }

    /// Whether nobody lives there.
    func isWild(_ at: SIMD2<Double>) -> Bool { camps.allSatisfy { simd_distance($0, at) > GullRules.shy } }
}
