import Foundation
import simd

/// The birds that are heard one at a time: a gull over the water by day, an owl
/// in the wood by night. Now and then, from somewhere else each time.
struct Calls {
    struct Call: Equatable, Sendable {
        var noise: Noise
        /// Times as loud as `SoundMix` would have it, for how far away it is.
        var loud: Double
        /// −1 left, 1 right.
        var side: Double
    }

    private enum Bird: CaseIterable {
        case gull, owl

        var noise: Noise { self == .gull ? .gull : .owl }
        /// Seconds from one call to the next, where it is at home.
        var wait: ClosedRange<Double> { self == .gull ? 18...65 : 35...110 }

        /// 1 where it is at home and 0 where there is none.
        func isAbout(_ ear: SoundMix.Ear) -> Double {
            switch self {
            case .gull: return SoundMix.day(ear.hour) * (1 - simd_smoothstep(60, 200, min(ear.sea.away, 1000)))
            case .owl: return SoundMix.night(ear.hour) * ear.wood
            }
        }
    }

    private var random: SeededRandom
    private var waiting: [Bird: Double] = [:]

    init(seed: UInt64) {
        random = SeededRandom(seed: seed)
        for bird in Bird.allCases { waiting[bird] = random.next(in: bird.wait) }
    }

    /// Whoever calls next, once it is time. Where a bird is seldom heard its time
    /// goes by more slowly, and where it never is it does not go by at all.
    mutating func next(after seconds: Double, for ear: SoundMix.Ear) -> Call? {
        for bird in Bird.allCases {
            let left = (waiting[bird] ?? 0) - seconds * bird.isAbout(ear)
            waiting[bird] = left
            guard left <= 0 else { continue }
            waiting[bird] = random.next(in: bird.wait)
            return Call(noise: bird.noise, loud: SoundMix.times(random.next(in: SoundMix.calling)), side: random.next(in: -0.85...0.85))
        }
        return nil
    }
}

private extension SeededRandom {
    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextDouble()
    }
}
