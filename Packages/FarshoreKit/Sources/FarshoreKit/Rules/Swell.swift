import Foundation
import simd

/// How high the sea stands at some place at some moment, over the level that it has on the whole.
///
/// **The sea is drawn by these numbers as well**: see `Shaders.swell`. So what floats in it is always in the water that is there to be seen.
enum Swell {
    /// The waves that it is made of: which way each of them comes from, how far it is from one to the next, and how high they are out at sea.
    static let waves: [(way: SIMD2<Double>, long: Double, high: Double)] = [
        (SIMD2(0.94, 0.34), 31, 0.20), (SIMD2(0.80, -0.60), 19, 0.12), (SIMD2(0.99, 0.12), 11, 0.065), (SIMD2(0.55, 0.83), 7, 0.035)]
    /// How fast they go, as a part of how fast waves like that are, and how deep it is where they are as high as out at sea.
    static let pace = 0.72, full = 5.0
    /// The whole sea rises and falls by so many metres, and how fast it does that. Up the sand and back: the foam and the wet sand keep the same time.
    static let tide = 0.05, breath = 0.55

    /// - Parameters:
    ///   - deep: how much water there is.
    ///   - clock: see `Atmosphere`.
    static func height(at place: SIMD2<Double>, over deep: Double, clock: Double) -> Double {
        var high = 0.0
        for wave in waves {
            let k = 2 * .pi / wave.long, phase = simd_dot(simd_normalize(wave.way), place) * k + clock * (9.8 * k).squareRoot() * pace
            high += wave.high * sin(phase)
        }
        return high * min(max(deep / full, 0), 1) + tide * sin(clock * breath)
    }
}
