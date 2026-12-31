import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Vines that somebody pulls up: they come along, hang down, and fall when they are let go.
struct TrailingTests {
    private static let seeds: [UInt64] = [1, 7, 242]
    private static func rolling(_ at: SIMD2<Float>) -> Float { at.x * 0.2 - at.y * 0.1 + 0.02 * sin(at.x * 7) }

    /// A plant that is as large as they get, and somebody who has it by the stalks.
    private struct Hand {
        var vines: Trailing, height: (SIMD2<Float>) -> Float
        let long: [Float]
        /// The most that any point has moved from one picture to the next, a second.
        var fastest: Float = 0

        init(_ seed: UInt64, over height: @escaping (SIMD2<Float>) -> Float = { _ in 0 }) {
            vines = Trailing(Vines(seed: seed).loose(1, over: height).strings, over: height)
            self.height = height
            long = vines.strings.map(Self.length)
        }

        static func length(_ string: [SIMD3<Float>]) -> Float { zip(string, string.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }

        /// So long, with the stalks wherever that says, by how much of it is over.
        mutating func go(_ seconds: Double, every: Double = 1.0 / 30, _ way: (Float) -> SIMD3<Float>?) {
            let pictures = Int((seconds / every).rounded())
            for picture in 1...pictures {
                let before = vines.strings
                vines.go(with: way(Float(picture) / Float(pictures)), over: height, on: every)
                fastest = max(fastest, zip(before, vines.strings).flatMap { zip($0, $1).map { simd_distance($0, $1) } }.max()! / Float(every))
            }
        }
        /// How high every point is over the ground.
        var over: [Float] { vines.strings.flatMap { $0 }.map { $0.y - height(SIMD2($0.x, $0.z)) } }
        /// How much longer than it was, as a share, the one is that has been stretched most.
        var stretched: Float { zip(vines.strings, long).map { abs(Self.length($0) / $1 - 1) }.max()! }
    }
    private static func up(_ part: Float) -> SIMD3<Float> { SIMD3(0, 0.75 * simd_smoothstep(0, 1, part), -0.1 * part) }

    /// As long as nobody pulls, nothing of it moves.
    @Test(arguments: seeds) func untilSomebodyPullsItLiesThere(_ seed: UInt64) {
        var hand = Hand(seed, over: Self.rolling)
        let before = hand.vines.strings
        hand.go(1) { _ in .zero }
        let moved = zip(before, hand.vines.strings).flatMap { zip($0, $1).map { simd_distance($0, $1) } }.max()!
        #expect(moved == 0, "\(moved)")
    }

    /// **They come along, and none of them gets longer**: close to the hand they hang, and the end of a long one still lies on the ground. Nothing is under it.
    @Test(arguments: seeds) func theyHangFromTheHandThatPullsThem(_ seed: UInt64) {
        var hand = Hand(seed, over: Self.rolling)
        hand.go(0.5, Self.up)
        #expect(hand.stretched < 0.06 && hand.over.min()! > -0.001, "\(hand.stretched) \(hand.over.min()!)")
        hand.go(1) { _ in Self.up(1) }
        #expect(hand.stretched < 0.03 && hand.over.min()! > -0.001, "\(hand.stretched) \(hand.over.min()!)")
        for string in hand.vines.strings {
            #expect(simd_distance(string[0], Self.up(1)) < 0.001)
            // Halfway down to the ground none of them stands out from there any more.
            let half = string.first { $0.y < 0.4 } ?? string.last!
            #expect(hypot(half.x, half.z + 0.1) < 0.32, "\(half)")
        }
        let ends = zip(hand.vines.strings, hand.long).filter { $1 > 0.85 }.map { $0.0.last! }
        #expect(ends.allSatisfy { $0.y - Self.rolling(SIMD2($0.x, $0.z)) < 0.06 }, "\(ends)")
    }

    /// Nothing of it flies about, whatever the hand does.
    @Test(arguments: seeds) func nothingFliesAbout(_ seed: UInt64) {
        var hand = Hand(seed)
        // It gives all at once, and is flung to the side.
        hand.go(0.25, Self.up)
        hand.go(0.35) { Self.up(1) + SIMD3(-0.5 * simd_smoothstep(0, 1, $0), 0, 0) }
        #expect(hand.fastest < 7, "\(hand.fastest)")
        hand.go(1.2) { _ in nil }
        #expect(hand.fastest < 7 && hand.over.max()! < 0.8, "\(hand.fastest) \(hand.over.max()!)")
    }

    /// Once they are let go they fall, lie on the ground there, and that is it.
    @Test(arguments: seeds) func whenTheyAreLetGoTheyFall(_ seed: UInt64) {
        var hand = Hand(seed, over: Self.rolling)
        hand.go(0.4, Self.up)
        hand.go(0.3) { Self.up(1) + SIMD3(-0.4 * $0, 0, 0) }
        #expect(!hand.vines.isAtRest)
        var landed: SIMD3<Float>?
        for _ in 0..<75 {
            hand.go(1.0 / 30) { _ in nil }
            let stalks = hand.vines.stalks
            if landed == nil, stalks.y - Self.rolling(SIMD2(stalks.x, stalks.z)) < 0.02 { landed = stalks }
        }
        // It does not slide on from where it came down.
        #expect(landed.map { simd_distance($0, hand.vines.stalks) < 0.01 } == true, "\(String(describing: landed)) \(hand.vines.stalks)")
        #expect(hand.vines.isAtRest && hand.over.max()! < 0.06 && hand.over.min()! > -0.001, "\(hand.over.max()!)")
        #expect(hand.stretched < 0.03)
        let before = hand.vines.strings
        hand.go(1) { _ in nil }
        #expect(hand.vines.strings == before)
    }

    /// All those leaves do not go through the air like a stone. **In their hand they do not swing for long, and where they fall they lie spread out.** And then it is
    /// over: what has come down stays where it is, or what is still falling drags it about for seconds.
    @Test(arguments: seeds) func theAirHoldsThem(_ seed: UInt64) {
        var hand = Hand(seed)
        hand.go(0.4, Self.up)
        hand.go(0.9) { _ in Self.up(1) }
        hand.fastest = 0
        hand.go(0.1) { _ in Self.up(1) }
        #expect(hand.fastest < 1.2, "\(hand.fastest) m/s")
        hand.go(0.3) { Self.up(1) + SIMD3(-0.4 * $0, 0, 0) }
        hand.go(1.3) { _ in nil }
        #expect(hand.vines.isAtRest)
        let spread = zip(hand.vines.strings, hand.long).map { simd_distance($0.last!, $0[0]) / $1 }.reduce(0, +) / Float(hand.long.count)
        #expect(spread > 0.5, "\(spread)")
    }

    /// However many pictures a second there are.
    @Test func onAnyPhoneItIsTheSame() {
        func pulled(_ every: Double) -> [SIMD3<Float>] {
            var hand = Hand(7)
            hand.go(0.5, every: every, Self.up)
            return hand.vines.strings.map { $0.last! }
        }
        let apart = zip(pulled(1.0 / 60), pulled(1.0 / 20)).map { simd_distance($0, $1) }
        #expect(apart.max()! < 0.05, "\(apart)")
    }
}
