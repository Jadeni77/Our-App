import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The ground under the roof of a shelter. What it looks like is in `StoneTests`, and what grows there in `GreeneryTests`.
@MainActor
struct FloorsTests {
    /// How far a spot in the shelter's own space is off the edge of that. Less than nothing is on it.
    private func off(_ x: Double, _ z: Double, _ floor: Floor, _ plot: Plot) -> Double {
        let spot = plot.bare.spot(x, z), way = spot - SIMD2(Double(floor.middle.x), Double(floor.middle.y)), side = SIMD2(Double(floor.side.x), Double(floor.side.y)), wide = simd_length(side)
        let along = abs(simd_dot(way, side) / wide) - wide, out = abs((way.x * side.y - way.y * side.x) / wide) - Double(floor.deep)
        return max(along, out)
    }
    private func wide(_ plot: Plot) -> Double { plot.shelters.floors.first.map { Double(simd_length($0.side)) * 2 } ?? 0 }
    private func roof(_ plot: Plot) throws -> ClosedRange<Double> { try #require(plot.shelters.all.first?.roofed) }

    /// **It goes from the beam to where the roof comes down, and no farther along than there is roof.** On another day it is there from the start.
    @Test(arguments: [4, 6, 9]) func itIsUnderTheRoof(built: Int) throws {
        let plot = try Plot(built: built), floor = try #require(plot.shelters.floors.first), roof = try roof(plot)
        #expect(plot.shelters.floors.count == 1)
        for x in [roof.lowerBound + 0.02, (roof.lowerBound + roof.upperBound) / 2, roof.upperBound - 0.02] {
            #expect(off(x, 0, floor, plot) < 0 && off(x, -0.7, floor, plot) < 0 && off(x, 0.2, floor, plot) > 0 && off(x, -1.6, floor, plot) > 0, "at \(x)")
        }
        #expect(off(roof.lowerBound - 0.05, -0.5, floor, plot) > 0 && off(roof.upperBound + 0.05, -0.5, floor, plot) > 0)
        // Short logs come down nearer to the beam than long ones.
        let feet = plot.shelters.logs.dropFirst(3).map { log -> Double in
            let foot = [-log.load.half, log.load.half].map { log.lie * SIMD4(log.load.at($0).at, 1) }.min { $0.y < $1.y }!
            return plot.bare.own(SIMD2(Double(foot.x), Double(foot.z))).y
        }
        let usual = feet.reduce(0, +) / Double(feet.count)
        #expect(usual < -0.7 && abs(off((roof.lowerBound + roof.upperBound) / 2, usual, floor, plot)) < 0.1, "its logs are on the ground at \(feet)")
    }

    /// Two posts and a beam are no roof.
    @Test(arguments: [0, 2, 3]) func thereIsNoneWithoutARoof(built: Int) throws { #expect(try Plot(built: built).shelters.floors.isEmpty) }

    /// The next log is there, and what grows under it goes little by little. So it comes back when that is taken out again.
    @Test func itFollowsTheRoof() throws {
        let plot = try Plot(built: 5), before = wide(plot)
        try plot.lift()
        try plot.begin()
        plot.go(6) { plot.player.carried == nil }
        #expect(plot.shelters.logs.count == 6 && wide(plot) < before + 0.02, "\(wide(plot) - before) m at once")
        var steps: [Double] = []
        func watch() {
            for _ in 0..<90 {
                let was = wide(plot)
                plot.go(Plot.frame)
                steps.append(wide(plot) - was)
            }
        }
        watch()
        let roof = try roof(plot), all = roof.upperBound - roof.lowerBound
        #expect(all > before + 0.15 && abs(wide(plot) - all) < 1e-4, "\(wide(plot)) m of \(all)")
        #expect(steps.allSatisfy { $0 >= -1e-6 && $0 < 0.02 }, "\(steps.max()!) m at once")
        steps = []
        try plot.take()
        #expect(plot.shelters.logs.count == 5 && wide(plot) > all - 0.02, "\(all - wide(plot)) m at once")
        watch()
        #expect(abs(wide(plot) - before) < 1e-4 && steps.allSatisfy { $0 <= 1e-6 && $0 > -0.02 }, "\(wide(plot)) m of \(before)")
    }
}
