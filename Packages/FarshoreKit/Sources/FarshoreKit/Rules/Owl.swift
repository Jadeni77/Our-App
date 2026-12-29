import Foundation
import simd

/// The one bird that is heard and never seen: an owl, in the wood by night. Now and then, from somewhere else each time.
struct Owl {
    struct Call: Equatable, Sendable {
        /// Times as loud as `SoundMix` would have it, for how far away it is.
        var loud: Double
        /// −1 left, 1 right.
        var side: Double
    }

    /// Seconds from one call to the next, where it is at home.
    private static let wait = 35.0...110.0

    private var random: SeededRandom
    private var waiting: Double

    init(seed: UInt64) {
        random = SeededRandom(seed: seed)
        waiting = random.next(in: Self.wait)
    }

    /// Its call, once it is time. Where it is seldom heard its time goes by more slowly, and where it never is it does
    /// not go by at all.
    mutating func next(after seconds: Double, for ear: SoundMix.Ear) -> Call? {
        waiting -= seconds * SoundMix.night(ear.hour) * ear.wood
        guard waiting <= 0 else { return nil }
        waiting = random.next(in: Self.wait)
        return Call(loud: SoundMix.times(random.next(in: SoundMix.calling)), side: random.next(in: -0.85...0.85))
    }
}

private extension SeededRandom {
    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextDouble()
    }
}
