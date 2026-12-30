import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What has been done to the ground, on a grid of a quarter of a metre.
struct EarthworkTests {
    @Test func toBeginWithNobodyHasDoneAnything() {
        let earth = Earthwork()
        #expect(earth.plots.isEmpty)
        #expect(earth.change(atX: 12.3, z: 4.5) == 0)
        #expect(earth.bare(atX: 12.3, z: 4.5) == 0)
        #expect(earth[7, 9] == nil)
    }

    @Test func aPointIsAsMuchLowerAsItWasDug() {
        var earth = Earthwork()
        earth[41, 22] = -0.3
        #expect(earth[41, 22] == -0.3)
        #expect(abs(earth.change(atX: 10.25, z: 5.5) - -0.3) < 1e-9)
        #expect(earth.change(atX: 10.5, z: 5.5) == 0, "the next point is where it was")
        #expect(abs(earth.change(atX: 10.375, z: 5.5) - -0.15) < 1e-9, "half way to it, half as much")
        #expect(abs(earth.change(atX: 10.375, z: 5.625) - -0.075) < 1e-9)
    }

    /// Every one of the four has its say, and each as much as it is near.
    @Test func betweenFourPointsItIsWhatTheyHaveInCommon() {
        var earth = Earthwork()
        (earth[4, 4], earth[5, 4], earth[4, 5], earth[5, 5]) = (0.1, 0.2, 0.3, 0.8)
        #expect(abs(earth.change(atX: 1.125, z: 1.125) - 0.35) < 1e-9)
        #expect(abs(earth.change(atX: 1.0 + 0.25 * 0.8, z: 1.0 + 0.25 * 0.1) - (0.1 * 0.18 + 0.2 * 0.72 + 0.3 * 0.02 + 0.8 * 0.08)) < 1e-9)
    }

    /// One across a seam between two square metres, and one before the first of them.
    @Test(arguments: [SIMD2(3, 3), SIMD2(7, 0), SIMD2(0, 11), SIMD2(-1, -1), SIMD2(-4, 2)]) func itIsTheSameOnEverySideOfASeam(_ at: SIMD2<Int>) {
        var earth = Earthwork()
        earth[at.x, at.y] = -0.4
        let x = Double(at.x) / 4, z = Double(at.y) / 4
        for (dx, dz) in [(0.05, 0.0), (-0.05, 0.0), (0.0, 0.05), (0.0, -0.05)] {
            #expect(abs(earth.change(atX: x + dx, z: z + dz) - -0.32) < 1e-9)
            #expect(abs(earth.bare(atX: x + dx, z: z + dz) - 0.8) < 1e-9)
        }
        #expect(earth.plots.count == 1)
    }

    /// A hole that has been filled is no hole any more, but nothing grows there.
    @Test func whatIsFilledStaysBare() {
        var earth = Earthwork()
        earth[8, 8] = -0.5
        earth[8, 8] = 0
        #expect(earth.change(atX: 2, z: 2) == 0)
        #expect(earth.bare(atX: 2, z: 2) == 1)
        #expect(abs(earth.bare(atX: 2.125, z: 2) - 0.5) < 1e-9)
        #expect(earth.bare(atX: 2.25, z: 2) == 0)
    }

    /// The points on its far edges are its neighbours'. If two had the same one, they could disagree.
    @Test func everyPointIsInOneSquareMetreOnly() {
        for (point, plot, at) in [(SIMD2(4, 8), CellIndex(x: 1, z: 2), 0), (SIMD2(7, 8), CellIndex(x: 1, z: 2), 3), (SIMD2(4, 11), CellIndex(x: 1, z: 2), 12), (SIMD2(8, 8), CellIndex(x: 2, z: 2), 0), (SIMD2(-1, 0), CellIndex(x: -1, z: 0), 3)] {
            var earth = Earthwork(), expected = Earthwork.Plot(repeating: Earthwork.untouched)
            earth[point.x, point.y] = 0.25
            expected[at] = 250
            #expect(earth.plots == [plot: expected])
        }
    }

    /// What is kept is what there is to see: nothing is lost on the way to a file and back.
    @Test func itGoesByWholeMillimetres() {
        var earth = Earthwork()
        earth[0, 0] = -0.123_456
        #expect(earth[0, 0] == -0.123)
        earth[0, 0] = 900
        #expect(earth[0, 0] == 32.767)
        earth[0, 0] = -900
        #expect(earth[0, 0] == -32.767, "the one below that says that nobody has been there")
    }

    @Test func aPointCanBeAsItWas() {
        var earth = Earthwork()
        earth[5, 5] = 0.2
        earth[6, 5] = 0.2
        earth[5, 5] = nil
        #expect(earth[5, 5] == nil)
        #expect(earth[6, 5] == 0.2)
        earth[6, 5] = nil
        #expect(earth == Earthwork(), "and a square metre that nobody has touched is none")
        #expect(Earthwork([CellIndex(x: 1, z: 1): Earthwork.Plot(repeating: Earthwork.untouched)]) == Earthwork(), "not even one that has been written down")
    }

    @Test func itKnowsWhereItHasChanged() {
        var before = Earthwork()
        before[0, 0] = 0.1
        before[9, 9] = 0.1
        var after = before
        #expect(after.changed(from: before).isEmpty)
        after[9, 9] = 0.2
        after[20, 0] = -0.1
        after[0, 0] = nil
        #expect(after.changed(from: before) == [CellIndex(x: 2, z: 2), CellIndex(x: 5, z: 0), CellIndex(x: 0, z: 0)])
        #expect(before.changed(from: after) == after.changed(from: before))
    }
}
