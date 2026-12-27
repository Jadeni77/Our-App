import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// Dust, where something heavy has come down.
@MainActor
struct DustTests {
    private static let frame = 1.0 / 60, noon = SkyState(timeOfDay: 0.3), night = SkyState(timeOfDay: 0.8)
    private let dust = Dust()
    private func there() -> [SCNNode] { dust.childNodes.filter { $0.opacity > 0.01 } }
    private func go(_ seconds: Double, sky: SkyState = noon) { for _ in 0..<Int((seconds / Self.frame).rounded()) { dust.step(Self.frame, sky: sky) } }

    /// It comes up at once, spreads, gets thinner and is gone.
    @Test func itRisesAndIsGone() {
        go(0.1)
        #expect(there().isEmpty)
        dust.rise(from: [SIMD3(1, 50, 1), SIMD3(3, 50, 1)], hard: 1)
        go(0.15)
        let first = there().map { ($0.simdPosition, $0.simdScale.x, $0.opacity) }
        #expect(first.count == 2 && first.allSatisfy { $0.2 > 0.15 && $0.0.y > 50 }, "\(first)")
        go(0.6)
        let then = there().map { ($0.simdPosition, $0.simdScale.x, $0.opacity) }
        #expect(then.count == 2)
        for (a, b) in zip(first, then) { #expect(b.0.y > a.0.y && b.1 > a.1 * 1.2 && b.2 < a.2 && simd_distance(a.0, b.0) < 0.8, "\(a), and then \(b)") }
        go(2.5)
        #expect(there().isEmpty)
    }

    /// It has no light of its own.
    @Test func itIsAsLightAsTheDay() throws {
        dust.rise(from: [SIMD3(1, 50, 1)], hard: 1)
        func color(_ sky: SkyState) throws -> [CGFloat] {
            dust.step(Self.frame, sky: sky)
            let paint = try #require(dust.childNodes[0].childNodes[0].geometry?.firstMaterial), color = try #require(paint.multiply.contents as? UIColor)
            return try #require(color.cgColor.components)
        }
        let day = try color(Self.noon), dark = try color(Self.night)
        #expect(day[0] > day[2] * 1.3, "earth is brown: \(day)")
        #expect(day[1] > 0.3 && day[1] < 1.6 && dark[1] < day[1] / 8, "\(day) by day, and \(dark) by night")
    }

    /// Less of it comes up from under something light, and none is made while they play.
    @Test func itGoesByWhatComesDown() {
        let all = dust.childNodes.count
        dust.rise(from: [SIMD3(1, 50, 1)], hard: 0.4)
        go(0.15)
        let light = there()[0]
        let (size, thick) = (light.simdScale.x, light.opacity)
        go(4)
        dust.rise(from: [SIMD3(1, 50, 1)], hard: 1)
        go(0.15)
        #expect(there().count == 1 && there()[0].simdScale.x > size * 1.3 && there()[0].opacity > thick * 1.3)
        dust.rise(from: (0..<60).map { SIMD3(Float($0), 50, 1) }, hard: 1)
        go(0.1)
        #expect(dust.childNodes.count == all && there().count == all)
        dust.settle()
        #expect(there().isEmpty)
    }
}
