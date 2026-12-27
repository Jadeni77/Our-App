import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How a log gets from somebody's hands to where it comes to lie, and from a trunk that goes to pieces to the
/// ground.
struct DropTests {
    /// Something as big as a tree is, there, and turned so.
    private func lie(_ at: SIMD3<Float>, _ turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) -> simd_float4x4 {
        simd_float4x4(translation: at) * simd_float4x4(turn) * simd_float4x4(diagonal: SIMD4(2, 2, 2, 1))
    }
    private func off(_ a: simd_float4x4, _ b: simd_float4x4) -> Float {
        let columns = [(a.columns.0, b.columns.0), (a.columns.1, b.columns.1), (a.columns.2, b.columns.2), (a.columns.3, b.columns.3)]
        return columns.map { simd_distance($0.0, $0.1) }.max()!
    }
    private let high = SIMD3<Float>(4, 51, 7), low = SIMD3<Float>(4.4, 50.1, 8.2)
    private var turn: simd_quatf { simd_quatf(angle: 0.9, axis: simd_normalize(SIMD3(0.2, 1, 0.3))) }

    /// **It leaves from where it was, and it lies where it was to lie**: as it is, and as big.
    @Test func itGetsFromTheOneToTheOther() {
        for drop in [Drop(from: lie(high), to: lie(low, turn)), Drop(from: lie(high), to: lie(low, turn), at: SIMD3(0.5, -1.3, 1.4))] {
            #expect(off(drop.at(0), lie(high)) < 1e-4 && off(drop.at(drop.long), lie(low, turn)) < 1e-4)
            #expect(off(drop.at(drop.over), lie(low, turn)) < 1e-4 && off(drop.at(drop.over + 5), lie(low, turn)) < 1e-4)
        }
    }

    /// As anything falls: 0.9 m from rest is 0.43 s, and it is not over before it hits what is under it.
    @Test func itFallsAsAnythingFalls() {
        let rest = Drop(from: lie(high), to: lie(low))
        #expect(abs(rest.long - 0.4286) < 0.002, "\(rest.long) s")
        for t in stride(from: 0.0, through: rest.long, by: 0.03) {
            let fallen = Double(high.y - rest.at(t).columns.3.y)
            #expect(abs(fallen - 4.9 * t * t) < 0.004, "\(fallen) m after \(t) s")
        }
    }

    /// **It goes on as fast as their hands were**, down and away from them, and gets there by falling.
    @Test func itIsAsFastAsTheirHandsWere() {
        let speed = SIMD3<Float>(0.7, -1.3, 2.1), drop = Drop(from: lie(high), to: lie(low), at: speed), dt = 1e-3
        let first = simd_make_float3(drop.at(dt).columns.3 - drop.at(0).columns.3) / Float(dt)
        #expect(simd_distance(first, speed) < 0.35, "it sets off with \(first)")
        // 0.9 m with 1.3 m/s to begin with.
        #expect(abs(drop.long - 0.3160) < 0.003, "\(drop.long) s")
        for t in stride(from: 0.0, through: drop.long, by: 0.02) {
            let fallen = Double(high.y - drop.at(t).columns.3.y), wanted = 1.3 * t + 4.9 * t * t
            #expect(abs(fallen - wanted) < 0.01, "\(fallen) m after \(t) s, and \(wanted) is what falls")
        }
    }

    /// **It turns all the way down**, and not at once when it is there.
    @Test(arguments: [SIMD3<Float>?.none, SIMD3(0.5, -1.3, 1.4)]) func itTurnsAsItFalls(_ speed: SIMD3<Float>?) {
        let drop = speed.map { Drop(from: lie(high), to: lie(low, turn), at: $0) } ?? Drop(from: lie(high), to: lie(low, turn))
        /// How far round it is, from how it was at first.
        func round(_ t: Double) -> Float { acos(min(simd_dot(simd_normalize(simd_make_float3(drop.at(t).columns.0)), SIMD3(1, 0, 0)), 1)) }
        let all = round(drop.long), half = round(drop.long / 2) / all, ways = stride(from: 0.0, through: drop.over, by: 1.0 / 60).map(round)
        #expect(all > 0.5 && half > 0.25 && half < 0.9, "\(half) of it half way down")
        let most = zip(ways, ways.dropFirst()).map { abs($1 - $0) }.max()!
        #expect(most < all * 0.25, "\(most) of \(all) in one picture")
    }

    /// Something that is thrown up comes down later. Something that lies there already does not jump.
    @Test func whateverTheyDoItComesDown() {
        #expect(Drop(from: lie(high), to: lie(low), at: SIMD3(0, 1, 0)).long > Drop(from: lie(high), to: lie(low), at: .zero).long + 0.08)
        let there = Drop(from: lie(low), to: lie(low), at: SIMD3(0, -2, 0))
        #expect(there.long > 0.05 && stride(from: 0.0, to: there.over, by: 0.01).allSatisfy { off(there.at($0), lie(low)) < 1e-3 })
    }

    /// It never is under where it comes to lie, it never goes back, and it hops once, a little.
    @Test func itHopsOnceAndLiesStill() {
        for speed in [.zero, SIMD3(0.7, -1.3, 2.1), SIMD3(0, 0, 9), SIMD3(-0.4, -0.2, -1)] as [SIMD3<Float>] {
            let drop = Drop(from: lie(high), to: lie(low), at: speed), way = simd_normalize(SIMD2(low.x - high.x, low.z - high.z))
            var before: Float = -1, top: Float = 0
            for t in stride(from: 0.0, through: drop.over + 0.05, by: 0.01) {
                let at = simd_make_float3(drop.at(t).columns.3), far = simd_dot(SIMD2(at.x - high.x, at.z - high.z), way)
                #expect(at.y > low.y - 1e-4 && far > before - 1e-4, "\(at) after \(t) s with \(speed)")
                before = far
                if t > drop.long { top = max(top, at.y - low.y) }
            }
            #expect(top > 0.01 && top < 0.04, "it hops \(top) m")
        }
    }
}
