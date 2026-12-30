import Foundation
import simd

/// What reaches the player from where they stand: how far away everything is that
/// makes a sound, and in which ear.
///
/// **Heard from the body and turned with the camera.** The camera hangs back, and
/// is three metres nearer the sea than the player is or three metres further from
/// it, depending on which way they look; their own fire must not get quieter for
/// that. But what is on the right of the picture has to be in the right ear.
final class Listener: Grounded {
    var terrain: Terrain
    private let shore: Shoreline
    private let springs: [SIMD2<Double>]
    private let cover: GroundCover

    /// - Parameter cover: `nil` if there is no picture of what the ground is, and
    ///   then none of it is wooded.
    init(on terrain: Terrain, springs: [SIMD2<Double>], cover: GroundCover?) {
        self.terrain = terrain
        self.springs = springs
        self.cover = cover ?? GroundCover(width: 1, reach: terrain.extent, wood: [0], rock: [128])
        shore = Shoreline(of: terrain)
    }

    func ear(at place: SIMD2<Double>, looking heading: Double, hour: Double, hearths: [Hearth], swimming: Double = 0) -> SoundMix.Ear {
        let above = terrain.height(atX: place.x, z: place.y) - terrain.definition.seaLevel
        let sea = shore.heard(fromX: place.x, z: place.y, height: max(above, 0) + Self.ears)
        func source(_ spot: SIMD2<Double>) -> SoundMix.Source { self.source(spot, at: place, looking: heading) }
        let burning = hearths.filter { !$0.isOut }.map { (from: source(SIMD2($0.fire.x, $0.fire.z)), left: $0.left) }.min { $0.from.away < $1.from.away }
        return SoundMix.Ear(hour: hour, sea: .init(away: sea.away, side: (sea.toward * Self.right(of: heading)).sum()),
                            spring: springs.map(source).min { $0.away < $1.away }, fire: burning?.from, blaze: FireRules.strength(burning?.left ?? 0),
                            wood: cover.wood(atX: place.x, z: place.y), height: above, swimming: swimming)
    }

    /// Something over there.
    func source(_ spot: SIMD2<Double>, at place: SIMD2<Double>, looking heading: Double) -> SoundMix.Source {
        let off = spot - place, away = (off * off).sum().squareRoot()
        return SoundMix.Source(away: away, side: away > 0 ? (off * Self.right(of: heading)).sum() / away : 0)
    }
    private static func right(of heading: Double) -> SIMD2<Double> { SIMD2(-cos(heading), sin(heading)) }

    /// What a foot comes down on there. The picture of the ground was drawn before
    /// there was a spring in it. And earth that somebody has turned over gives way under a foot as sand does.
    func underfoot(at place: SIMD2<Double>) -> GroundCover.Kind {
        let isInASpring = springs.contains { simd_distance($0, place) < ForageField.pool }
        return isInASpring ? .water : terrain.earth.isTorn(atX: place.x, z: place.y) ? .sand : cover.kind(atX: place.x, z: place.y, on: terrain)
    }

    /// Metres above the ground.
    private static let ears = 1.6
}
