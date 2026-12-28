import Foundation
import simd

/// The island as a deer knows it: where it can go, and where there is something to eat.
struct DeerGround {
    let terrain: Terrain
    /// `nil` where nobody has painted any, and then all of it is grass.
    let cover: GroundCover?
    var obstacles: Obstacles
    /// Where somebody lives: a fire that burns, or a shelter. They run past those, but they do not go there of themselves.
    var camps: [SIMD2<Double>] = []

    /// How much room a deer takes up, from the middle. It is longer than that, and goes round things all of its length.
    static let body = 0.32
    /// In flight it goes over whatever is not higher than that.
    static let leap = 0.7
    /// Metres of water that it goes through, and the steepest ground, in metres up for every one along.
    private static let wading = 0.15, steepest = 0.8

    func isDry(_ at: SIMD2<Double>) -> Bool { terrain.height(atX: at.x, z: at.y) > terrain.definition.seaLevel + 0.4 }

    func canStand(_ at: SIMD2<Double>) -> Bool {
        terrain.height(atX: at.x, z: at.y) > terrain.definition.seaLevel - Self.wading && terrain.steepness(atX: at.x, z: at.y, within: 0.6) < Self.steepest
    }

    func isClear(_ at: SIMD2<Double>, _ radius: Double, above: Double = 0) -> Bool { obstacles.isClear(x: at.x, z: at.y, radius: radius, above: above) }

    /// Metres that they keep away from where somebody lives.
    static let shy = 12.0
    /// - Parameter round: how much more room there has to be about it.
    func isWild(_ at: SIMD2<Double>, round: Double = 0) -> Bool { camps.allSatisfy { simd_distance($0, at) > Self.shy + round } }

    func isGrass(_ at: SIMD2<Double>) -> Bool { cover.map { $0.kind(atX: at.x, z: at.y, on: terrain) == .grass } ?? true }

    /// How far it can go that way before something is in its way, up to so far.
    func room(from at: SIMD2<Double>, along heading: Double, upTo far: Double, above: Double = 0) -> Double {
        let way = SIMD2(sin(heading), cos(heading)), step = 0.7
        var gone = step
        while gone <= far {
            let there = at + way * gone
            guard canStand(there), isClear(there, Self.body + 0.12, above: above) else { return gone - step }
            gone += step
        }
        return far
    }
}
