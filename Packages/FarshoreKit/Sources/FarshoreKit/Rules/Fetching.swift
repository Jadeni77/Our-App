import Foundation
import simd

/// Where somebody stands to get their spear back, and where on it they take hold.
///
/// A hand has a spear with its thumb toward the blunt end, and takes it like that: from there it goes over their shoulder, and later from there at what
/// they aim at. So that end is at their left, unless the spear stands there upright.
struct Fetching: Equatable {
    /// How far from its blunt end they take it, in metres, and where that is.
    let grip: Double, at: SIMD3<Double>
    /// Where they stand for that, and a spot straight ahead of them then. They have the spear a little to their right.
    let stand: SIMD2<Double>, ahead: SIMD2<Double>
    /// Whether it is so low there that they get down on one knee for it.
    let isLow: Bool

    /// How high above the ground a hand takes it at least, for somebody on their feet, and how high they like it best.
    private static let least = 0.55, best = 0.95
    /// How near its blunt end they take it at most, and how far from it at most. Where it lies flat: so far that it comes up with that end first.
    private static let grips = (from: 0.16, to: 1.1, flat: 0.2)
    /// How far ahead of them it is then, and how far to their right, on their feet and to get down for it.
    private static let near = (ahead: 0.34, right: 0.17), low = (ahead: 0.48, right: 0.12)

    /// - Parameters:
    ///   - blunt: where its blunt end is, and `point` where the other one is.
    ///   - place: where they are.
    init(blunt: SIMD3<Double>, point: SIMD3<Double>, from place: SIMD2<Double>, on terrain: Terrain, among obstacles: Obstacles) {
        let way = simd_normalize(point - blunt)
        func high(_ grip: Double) -> Double {
            let spot = blunt + way * grip
            return spot.y - terrain.height(atX: spot.x, z: spot.z)
        }
        let grips = stride(from: Self.grips.from, through: Self.grips.to, by: 0.02).map { (at: $0, high: high($0)) }
        isLow = grips.allSatisfy { $0.high < Self.least }
        /// How awkward it is there. The middle of what sticks out of a trunk is far enough from that, and not too far from what holds it.
        func strain(_ grip: (at: Double, high: Double)) -> Double { abs(grip.high - Self.best) + 0.3 * abs(grip.at - 0.45) }
        grip = isLow ? Self.grips.flat : grips.min { strain($0) < strain($1) }!.at
        at = blunt + way * grip

        let spot = SIMD2(at.x, at.z), level = SIMD2(way.x, way.z), far = simd_length(level), isSteep = far < 0.26, off = isLow ? Self.low : Self.near
        var best = (stand: place, sight: simd_normalize(spot - place), cost: Double.infinity)
        for n in 0..<36 {
            let turned = Double(n) * .pi / 18, sight = SIMD2(sin(turned), cos(turned)), right = SIMD2(-sight.y, sight.x)
            // How much of the way they look it points, and how much of the way to their right. Pointing ahead its other end would be in their side.
            let ahead = simd_dot(sight, level) / far, aside = simd_dot(right, level) / far, isWell = isSteep || aside > 0.9 && ahead < 0.42
            for more in stride(from: 0.0, through: 0.3, by: 0.1) {
                let stand = spot - sight * (off.ahead + more) - right * off.right
                guard LocomotionRules.canStand(atX: stand.x, z: stand.y, on: terrain), obstacles.isClear(x: stand.x, z: stand.y, radius: Obstacles.body) else { continue }
                // They would rather go right round it than turn their hand over for it.
                let cost = simd_distance(stand, place) + (isWell ? 0 : 5) + 2 * more
                if cost < best.cost { best = (stand, sight, cost) }
                break
            }
        }
        (stand, ahead) = (best.stand, best.stand + best.sight * off.ahead)
    }
}
