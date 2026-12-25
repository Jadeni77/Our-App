import simd
import Testing
@testable import FarshoreKit

/// A strip pulled tight round something: what it may touch, where it goes straight across, and
/// what it is held by.
struct BandTests {
    private typealias Mesh = MeshPack.Mesh

    /// A box with that much of it on either side of its middle.
    private func box(at middle: SIMD3<Float> = .zero, _ half: SIMD3<Float>) -> Mesh {
        var mesh = Mesh()
        for i in 0..<8 { mesh.points.append(middle + half * SIMD3(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? -1 : 1, i & 4 == 0 ? -1 : 1)) }
        for (a, b, c, d) in [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)] { mesh.indices += [a, b, c, a, c, d].map(UInt32.init) }
        return mesh
    }

    private func band(round mesh: Mesh, middle: SIMD3<Float> = .zero, axis: SIMD3<Float> = SIMD3(0, 1, 0)) throws -> Band {
        try #require(Band(round: mesh.points, mesh.indices, middle: middle, axis: axis, wide: 0.04, thick: 0.005))
    }

    /// How far outside of a box a point is, or less than nothing inside of it.
    private func outside(_ point: SIMD3<Float>, _ half: SIMD3<Float>) -> Float {
        let over = simd_abs(point) - half
        return over.max() > 0 ? simd_length(simd_max(over, .zero)) : over.max()
    }

    /// Level round it, and at a slant.
    static let ways: [SIMD3<Float>] = [SIMD3(0, 1, 0), simd_normalize(SIMD3<Float>(0.6, 1, 0.3))]

    /// **All of it is outside, and none of it far.**
    @Test(arguments: ways) func itLiesOnWhatItGoesRound(_ axis: SIMD3<Float>) throws {
        let half = SIMD3<Float>(0.15, 0.4, 0.08), band = try band(round: box(half), axis: axis)
        let gaps = band.mesh.points.map { outside($0, half) }
        #expect(try #require(gaps.min()) > 0.002)
        #expect(try #require(gaps.max()) < 0.02)
        // And as wide as it was asked to be, along the way it was asked to be wide.
        let across = band.mesh.points.map { simd_dot($0, axis) }
        #expect(abs(across.max()! - 0.02) < 0.0001 && abs(across.min()! + 0.02) < 0.0001)
    }

    /// Where a corner turns by a quarter, cloth takes several steps over it.
    @Test func itGoesGentlyRoundACorner() throws {
        let band = try band(round: box(SIMD3(0.15, 0.4, 0.08))), columns = band.mesh.points.count / 9, middle = 4 * columns
        let ways = (0..<columns).map { band.mesh.normals[middle + $0] }
        let turns = zip(ways, ways.dropFirst()).map { asin(simd_cross($0, $1).y) * 180 / .pi }, once = turns.reduce(0, +)
        #expect(abs(abs(once) - 360) < 5, "\(once) degrees in all")
        #expect(turns.allSatisfy { $0 * (once < 0 ? -1 : 1) < 25 }, "\(turns.map { Int($0) })")
        #expect(turns.allSatisfy { $0 * (once < 0 ? -1 : 1) > -5 }, "and never back again: \(turns.map { Int($0) })")
    }

    /// Between two posts there is nothing to lie on, and it does not hang into the gap.
    @Test func itGoesStraightOverWhatIsHollow() throws {
        var posts = box(at: SIMD3(-0.2, 0, 0), SIMD3(0.03, 0.4, 0.05))
        posts.add(box(at: SIMD3(0.2, 0, 0), SIMD3(0.03, 0.4, 0.05)), matrix_identity_float4x4)
        let between = try band(round: posts).mesh.points.filter { abs($0.x) < 0.15 }
        #expect(between.count > 100)
        #expect(between.allSatisfy { abs($0.z) > 0.0525 && abs($0.z) < 0.065 })
    }

    @Test func itFacesOut() throws {
        let mesh = try band(round: box(SIMD3(0.15, 0.4, 0.08))).mesh
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            let (a, b, c) = (mesh.points[Int(mesh.indices[i])], mesh.points[Int(mesh.indices[i + 1])], mesh.points[Int(mesh.indices[i + 2])])
            let out = (a + b + c) / 3 * SIMD3(1, 0, 1)
            #expect(simd_dot(simd_cross(b - a, c - a), out) >= 0)
        }
        // It is closed: the last place of every row is the first of it.
        let columns = mesh.points.count / 9
        for row in 0..<9 { #expect(simd_distance(mesh.points[row * columns], mesh.points[row * columns + columns - 1]) < 1e-6) }
    }

    /// That is how it goes along with somebody who moves.
    @Test func everyPlaceIsHeldByWhatIsUnderIt() throws {
        let box = box(SIMD3(0.15, 0.4, 0.08)), band = try band(round: box)
        #expect(band.holds.count == band.mesh.points.count)
        for (hold, at) in zip(band.holds, band.mesh.points) {
            #expect(abs(hold.reduce(0) { $0 + $1.part } - 1) < 0.001 && hold.allSatisfy { $0.part >= 0 })
            #expect(simd_distance(hold.reduce(SIMD3.zero) { $0 + box.points[$1.point] * $1.part }, at) < 0.03)
        }
    }

    /// With nothing in the middle there is nothing to pull it against.
    @Test func roundNothingThereIsNone() {
        let box = box(SIMD3(0.15, 0.4, 0.08))
        #expect(Band(round: box.points, box.indices, middle: SIMD3(0.4, 0, 0), axis: SIMD3(0, 1, 0), wide: 0.04, thick: 0.005) == nil)
        #expect(Band(round: box.points, box.indices, middle: SIMD3(-0.4, 0, 0), axis: SIMD3(0, 1, 0), wide: 0.04, thick: 0.005) == nil)
        // It is only as high as that, and half of the strip would hang in the air.
        #expect(Band(round: box.points, box.indices, middle: SIMD3(0, 0.39, 0), axis: SIMD3(0, 1, 0), wide: 0.04, thick: 0.005) == nil)
        #expect(Band(round: [], [], middle: .zero, axis: SIMD3(0, 1, 0), wide: 0.04, thick: 0.005) == nil)
    }
}
