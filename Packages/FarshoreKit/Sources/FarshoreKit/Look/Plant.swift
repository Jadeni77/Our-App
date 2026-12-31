import Foundation
import simd

/// A sweet potato that grows somewhere: which one it is, and how far it has got.
///
/// **Whoever draws it where it grows and whoever draws it in somebody's hands go by the same one of these**, or it would be another plant from one picture to
/// the next.
struct Plant: Equatable {
    /// What it is called, as a `ForagePoint`.
    let id: Int
    let spot: SIMD2<Double>
    /// What all of its leaves come from: see `Vines`.
    let seed: UInt64
    /// How much of it there is, 0 to 1, and how many there are under it.
    var grown = 1.0, roots = 1

    /// One that grows wild. It is as large as they get.
    init(_ point: ForagePoint) { (id, spot, seed) = (point.id, SIMD2(point.x, point.z), UInt64(bitPattern: Int64(point.id))) }

    /// One that somebody has planted, as it is by then.
    init(_ crop: Crop, at now: Date) {
        (id, spot) = (CropRules.name(of: crop.cell), crop.spot)
        // The next one in the same place is another one.
        seed = UInt64(bitPattern: Int64(id)) ^ UInt64(bitPattern: Int64(exactly: crop.plantedAt.timeIntervalSinceReferenceDate.rounded(.down)) ?? 0)
        // It goes into the ground with a few leaves on it. With only what comes out of the ground in the first hours there was nothing to be seen of what they had done.
        (grown, roots) = (0.22 + 0.78 * crop.grown(at: now), crop.isRipe(at: now) ? CropRules.yield : 1)
    }
}
