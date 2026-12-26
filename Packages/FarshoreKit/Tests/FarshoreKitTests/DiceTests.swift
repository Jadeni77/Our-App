import Metal
import simd
import Testing
@testable import FarshoreKit

/// What the shaders throw for a place, to settle what grows there, how tall it is and
/// which way it leans.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to ask"))
struct DiceTests {
    private func rolls(_ places: [SIMD2<Float>]) throws -> [Float] {
        try answers(to: "fsRoll(spot)", at: places, from: Shaders.dice)
    }

    /// The same on every graphics chip, or nobody plays on the island that was looked at
    /// here. They used to be the last digits of a sine, and no two kinds of chip agree on
    /// those: every phone had a meadow of its own, and one machine that ran these tests
    /// had no flowers in it where they are looked for.
    @Test func theyFallTheSameWayOnEveryDevice() throws {
        // Whole numbers multiplied, so there is a right answer. Worked out elsewhere.
        let known: [(place: SIMD2<Float>, of16777216: Float)] = [
            (SIMD2(0, 1), 11_453_903), (SIMD2(1, 0), 9_128_142), (SIMD2(1, 1), 3_786_266), (SIMD2(-3, 7), 15_491_394),
            (SIMD2(940, 1021), 3_537_262), (SIMD2(957.3, 1038.3), 13_257_724), (SIMD2(943.7, 1030.1), 5_349_073), (SIMD2(2599, 12), 13_365_668),
        ]
        let fallen = try rolls(known.map(\.place))
        for (fell, known) in zip(fallen, known) { #expect(fell * 16_777_216 == known.of16777216, "at \(known.place)") }
    }

    /// **Worked out here it is the same number**, or a stump has another shade than the tree that it was.
    @Test func theyFallTheSameWayHere() throws {
        let places = (0..<500).map { n -> SIMD2<Float> in
            let x = Float(n) * 7.3 - 900, z = Float((n * 37) % 501) * 11.1 - 300
            return SIMD2(x, z)
        }
        let fallen = try rolls(places)
        for (place, fell) in zip(places, fallen) { #expect(Shaders.roll(place) == fell, "at \(place)") }
        let shade = try answers(to: "fsRoll(floor(spot * 7.0))", at: places, from: Shaders.dice)
        for (place, shade) in zip(places, shade) { #expect(Shaders.tint(ofRoot: SIMD3(place.x, 3, place.y)) == shade, "at \(place)") }
    }

    /// Every number as often as any other, wherever that is: a meadow has no bald half.
    @Test(arguments: [Float(0), 900, 2400]) func noNumberComesUpMoreOftenThanAnother(_ from: Float) throws {
        let along = stride(from: from, to: from + 200, by: 1)
        let fallen = try rolls(along.flatMap { x in along.map { SIMD2(x, $0) } })
        var often = [Int](repeating: 0, count: 10)
        for roll in fallen { often[min(Int(roll * 10), 9)] += 1 }
        #expect(fallen.allSatisfy { $0 >= 0 && $0 < 1 })
        #expect(often.min()! > fallen.count * 9 / 100 && often.max()! < fallen.count * 11 / 100, "\(often)")
    }

    /// And what fell for one says nothing about the one beside it, nor about what is thrown
    /// for the same tuft next: or flowers stand in rows, and the tall ones all lean one way.
    @Test(arguments: [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(1, 1), SIMD2(3.7, 9.1), SIMD2(17.3, 17.3), SIMD2(41.9, 41.9), SIMD2(73.1, 73.1)])
    func oneSaysNothingAboutTheNext(_ step: SIMD2<Float>) throws {
        let along = stride(from: Float(900), to: 1100, by: 1), places = along.flatMap { x in along.map { SIMD2(x, $0) } }
        let one = try rolls(places), next = try rolls(places.map { $0 + step })
        var together: Float = 0
        for (a, b) in zip(one, next) { together += (a - 0.5) * (b - 0.5) }
        // One twelfth is how far apart they lie, so that this is 1 for two that are the same.
        let alike = together / Float(places.count) * 12
        #expect(abs(alike) < 0.03, "\(alike)")
    }
}
