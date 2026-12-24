import Foundation
import simd

/// What reaches the player from where they stand: how far away everything is that
/// makes a sound, and in which ear.
///
/// **Heard from the body and turned with the camera.** The camera hangs back, and
/// is three metres nearer the sea than the player is or three metres further from
/// it, depending on which way they look; their own fire must not get quieter for
/// that. But what is on the right of the picture has to be in the right ear.
struct Listener {
    private let terrain: Terrain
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

    func ear(at place: SIMD2<Double>, looking heading: Double, hour: Double, fires: [FirePosition], swimming: Double = 0) -> SoundMix.Ear {
        let right = SIMD2(-cos(heading), sin(heading)), above = terrain.height(atX: place.x, z: place.y) - terrain.definition.seaLevel
        let sea = shore.heard(fromX: place.x, z: place.y, height: max(above, 0) + Self.ears)
        func nearest(_ spots: [SIMD2<Double>]) -> SoundMix.Source? {
            spots.map { spot -> SoundMix.Source in
                let off = spot - place, away = (off * off).sum().squareRoot()
                return SoundMix.Source(away: away, side: away > 0 ? (off * right).sum() / away : 0)
            }.min { $0.away < $1.away }
        }
        return SoundMix.Ear(hour: hour, sea: .init(away: sea.away, side: (sea.toward * right).sum()),
                            spring: nearest(springs), fire: nearest(fires.map { SIMD2($0.x, $0.z) }),
                            wood: cover.wood(atX: place.x, z: place.y), height: above, swimming: swimming)
    }

    /// What a foot comes down on there. The picture of the ground was drawn before
    /// there was a spring in it.
    func underfoot(at place: SIMD2<Double>) -> GroundCover.Kind {
        let isInASpring = springs.contains { simd_distance($0, place) < ForageField.pool }
        return isInASpring ? .water : cover.kind(atX: place.x, z: place.y, on: terrain)
    }

    /// Metres above the ground.
    private static let ears = 1.6
}
