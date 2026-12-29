import Foundation

/// A few gulls that keep together, and where on the beach they stand.
///
/// Those places are drawn, like the ones of a `Herd`.
public struct Flock: Equatable, Sendable {
    /// A stretch of sand, and the middle of the circles that they fly over the sea in front of it.
    struct Place: Equatable, Sendable {
        let sand: SIMD2<Double>, sea: SIMD2<Double>
    }

    let many: Int
    let places: [Place]

    init(_ many: Int, places: [Place]) { (self.many, self.places) = (many, places) }
}
