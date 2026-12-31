import Foundation
import simd
import Testing
@testable import FarshoreKit

/// A long stick with a broad flat stone tied to the end of it.
struct SpadeTests {
    private let handle = Spade.parts[0], stone = Spade.parts[1], cord = Spade.parts[2]

    private func box(_ mesh: MeshPack.Mesh) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        (mesh.points.reduce(mesh.points[0], simd_min), mesh.points.reduce(mesh.points[0], simd_max))
    }

    /// **Hands hold it and the ground is dug with it by these numbers**, so that is how big it is.
    @Test func itIsAsBigAsItSays() {
        let wood = box(handle), blade = box(stone)
        #expect(abs(wood.low.y) < 0.002 && wood.high.y < Spade.long - 0.1, "\(wood)")
        #expect(abs(blade.high.y - Spade.long) < 0.003, "\(blade)")
        #expect(abs(blade.high.z - blade.low.z - Spade.wide) < 0.012, "\(blade)")
        #expect(abs(blade.high.z + blade.low.z) < 0.01, "\(blade)")
        // Where hands are it is as thick as it says, and nearly straight.
        let heights = Set(handle.points.map(\.y).filter { $0 > 0.05 && $0 < 1.1 }).sorted()
        #expect(heights.count > 10)
        for y in heights {
            let ring: [SIMD3<Float>] = handle.points.filter { $0.y == y }, sum: SIMD3<Float> = ring.reduce(.zero, +)
            let middle: SIMD3<Float> = sum / Float(max(ring.count, 1)), flat = SIMD3<Float>(1, 0, 1)
            let outs = ring.map { simd_length(($0 - middle) * flat) }, worst = outs.map { abs($0 - Spade.thick / 2) }.max() ?? 1
            #expect(worst < 0.0035, "\(worst) at \(y)")
            #expect(simd_length(middle * flat) < 0.010, "it is bent out of their hands: \(middle)")
        }
    }

    /// Thick where it is held, thin all along the edge that goes into the ground.
    @Test func itHasAnEdge() {
        /// How thick it is there, square to its face.
        func thick(_ range: ClosedRange<Float>) -> Float {
            let off = stone.points.filter { range.contains($0.y) }.map { simd_dot($0, Spade.face) }
            return (off.max() ?? 0) - (off.min() ?? 0)
        }
        #expect(thick(1.25...1.42) > 0.014)
        #expect(thick((Spade.long - 0.004)...(Spade.long + 0.004)) < 0.007)
        // Round, and not a point: it takes up earth all across.
        let front = stone.points.filter { $0.y > Spade.long - 0.03 }.map(\.z)
        #expect((front.max() ?? 0) - (front.min() ?? 0) > Spade.wide * 0.5)
    }

    /// The blade is bent up from the handle, to the side that its face is on: what lies on it lies level while they lift it.
    @Test func whatIsOnItStaysOnIt() {
        #expect(Spade.face.x > 0.9 && Spade.face.y < -0.15 && Spade.face.y > -0.45 && abs(Spade.face.z) < 1e-4, "\(Spade.face)")
        #expect(abs(simd_length(Spade.face) - 1) < 1e-4)
        // Most of what is on that side is square to it.
        var flat: Float = 0, all: Float = 0
        for i in stride(from: 0, to: stone.indices.count, by: 3) {
            let (a, b, c) = (stone.points[Int(stone.indices[i])], stone.points[Int(stone.indices[i + 1])], stone.points[Int(stone.indices[i + 2])])
            let out = simd_cross(b - a, c - a), size = simd_length(out)
            guard size > 1e-9, simd_dot(out, Spade.face) > 0 else { continue }
            all += size
            if simd_dot(out / size, Spade.face) > 0.94 { flat += size }
        }
        #expect(flat > all * 0.7, "\(flat / all)")
        // And that is where a load of earth lies: on the middle of it, past the end of the handle.
        let nearest = stone.points.map { simd_distance($0, Spade.load) }.min() ?? 1
        #expect(nearest < 0.09 && Spade.load.y > box(handle).high.y - 0.01 && Spade.load.y < Spade.long - 0.05, "\(Spade.load), \(nearest)")
        let under = stone.points.map { simd_dot($0 - Spade.load, Spade.face) }.max() ?? 1
        #expect(under < 0.004 && under > -0.012, "the load is \(under) m inside of it")
    }

    /// Nothing can be looked into, and nothing is inside out.
    @Test(arguments: 0..<3) func itIsWholeAllRound(_ part: Int) {
        let mesh = Spade.parts[part]
        func corner(_ i: UInt32) -> SIMD3<Int32> { SIMD3<Int32>(mesh.points[Int(i)] * 20_000, rounding: .toNearestOrEven) }
        var open: [String: Int] = [:], room: Float = 0, wrong = 0
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            let t = Array(mesh.indices[i..<(i + 3)]), places = t.map { mesh.points[Int($0)] }
            let flat = simd_cross(places[1] - places[0], places[2] - places[0])
            guard simd_length(flat) > 1e-10 else { continue }
            if simd_dot(flat, t.reduce(.zero) { $0 + mesh.normals[Int($1)] }) <= 0 { wrong += 1 }
            room += simd_dot(places[0], simd_cross(places[1], places[2])) / 6
            for k in 0..<3 {
                let a = corner(t[k]), b = corner(t[(k + 1) % 3])
                if a == b { continue }
                open["\(a)\(b)", default: 0] += 1
                open["\(b)\(a)", default: 0] -= 1
            }
        }
        #expect(wrong == 0)
        // A strip of cloth has two sides and no inside: it lies on something.
        if part < 2 {
            #expect(room > 0)
            let gaps = open.values.filter { $0 != 0 }.count
            #expect(gaps == 0)
        }
    }

    /// The cord is round the stone and the stick, and leaves the blade free.
    @Test func theCordHoldsTheStone() {
        let tied = box(cord), wood = box(handle), blade = box(stone)
        #expect(tied.low.y < blade.low.y + 0.01 && tied.high.y > blade.low.y + 0.06, "\(tied), and the stone \(blade)")
        #expect(tied.high.y < wood.high.y + 0.01, "\(tied)")
        #expect(Spade.turns.count > 5 && Spade.turns.last == cord.indices.count && zip(Spade.turns, Spade.turns.dropFirst()).allSatisfy { $0 < $1 })
        // It is round both of them: outside of the stone on either side, and outside of the wood in front and behind.
        let across = stone.points.filter { $0.y < tied.high.y }.map(\.z), deep = handle.points.filter { $0.y > tied.low.y && $0.y < tied.high.y }.map(\.x)
        #expect(tied.high.z > (across.max() ?? 1) - 0.002 && tied.low.z < (across.min() ?? -1) + 0.002, "\(tied)")
        #expect(tied.high.x > (deep.max() ?? 1) && tied.low.x < (deep.min() ?? -1), "\(tied)")
    }
}
