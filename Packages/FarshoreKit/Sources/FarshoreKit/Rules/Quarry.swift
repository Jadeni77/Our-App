import Foundation
import simd

/// An animal that a spear can be aimed at, and hit.
protocol Quarry: Sendable {
    var place: SIMD2<Double> { get }
    var heading: Double { get }
    /// What a spear has come down in then.
    var hit: SpearRules.Hit { get }
    /// What there is of it for a spear to hit, and that is nothing of one that is down already. It is a little more than there really is
    /// of it, for a thumb on a small screen.
    func parts(on terrain: Terrain) -> [SpearRules.Part]
}

extension Quarry {
    /// So far ahead of its middle, and so high above the ground there.
    fileprivate func spot(_ far: Double, _ up: Double, on terrain: Terrain) -> SIMD3<Double> {
        let at = place + SIMD2(sin(heading), cos(heading)) * far
        return SIMD3(at.x, terrain.height(atX: at.x, z: at.y) + up, at.y)
    }
}

extension Deer: Quarry {
    var hit: SpearRules.Hit { .deer(id) }

    /// Its body from the rump to the chest, and its neck and head, as `DeerBody` holds them. Its legs are too thin to be hit.
    func parts(on terrain: Terrain) -> [SpearRules.Part] {
        func whole(_ middle: Double, neck: Double, head: (far: Double, up: Double)) -> [SpearRules.Part] {
            [(spot(-0.24, middle, on: terrain), spot(0.26, middle, on: terrain), 0.24), (spot(0.42, neck, on: terrain), spot(head.far, head.up, on: terrain), 0.16)]
        }
        switch doing {
        case .grazes: return whole(0.64, neck: 0.55, head: (0.70, 0.14))
        case .walks, .flees: return whole(0.65, neck: 0.72, head: (0.79, 0.95))
        case .minds, .looks: return whole(0.72, neck: 0.80, head: (0.56, 1.17))
        case .falls: return []
        }
    }
}

extension Hare: Quarry {
    var hit: SpearRules.Hit { .hare(id) }

    /// From its rump to its chest, as `HareBody` holds it. One that sits up is as high as others are long.
    func parts(on terrain: Terrain) -> [SpearRules.Part] {
        func whole(_ from: (far: Double, up: Double), _ to: (far: Double, up: Double)) -> [SpearRules.Part] {
            [(spot(from.far, from.up, on: terrain), spot(to.far, to.up, on: terrain), 0.17)]
        }
        switch doing {
        case .sits: return whole((-0.07, 0.15), (0.10, 0.20))
        case .nibbles: return whole((-0.12, 0.17), (0.16, 0.14))
        case .hops: return whole((-0.14, 0.20), (0.18, 0.25))
        case .listens: return whole((-0.12, 0.16), (-0.06, 0.46))
        case .lies: return whole((-0.17, 0.10), (0.19, 0.10))
        case .flees: return whole((-0.15, 0.22), (0.19, 0.28))
        case .falls, .isGone, .isCaught: return []
        }
    }
}
