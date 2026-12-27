import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Once for all of them: it is a hundred megabytes of pictures.
@MainActor private let island = Props(terrain: Ground.flat(), in: .module)

/// A stick with a stone tied into the end of it.
@MainActor
struct AxeTests {
    private let handle = Axe.parts[0], stone = Axe.parts[1], cord = Axe.parts[2]

    private func box(_ mesh: MeshPack.Mesh) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        (mesh.points.reduce(mesh.points[0], simd_min), mesh.points.reduce(mesh.points[0], simd_max))
    }

    /// **Hands hold it and trees are struck with it by these numbers**, so that is how big it is.
    @Test func itIsAsBigAsItSays() {
        let wood = box(handle), head = box(stone)
        #expect(abs(wood.low.y) < 0.002 && abs(wood.high.y - Axe.long) < 0.002, "\(wood)")
        #expect(abs(head.high.x - Axe.edge) < 0.002 && head.low.x < -0.03 && head.low.x > -0.06, "\(head)")
        #expect(abs((head.low.y + head.high.y) / 2 - Axe.head) < 0.006 && abs(head.high.y - head.low.y - Axe.wide) < 0.012, "\(head)")
        // Where hands are it is as thick as it says, all the way.
        for y in stride(from: Float(0.06), through: 0.48, by: 0.06) {
            let ring: [SIMD3<Float>] = handle.points.filter { abs($0.y - y) < 0.02 }, sum: SIMD3<Float> = ring.reduce(.zero, +)
            let middle: SIMD3<Float> = sum / Float(max(ring.count, 1)), flat = SIMD3<Float>(1, 0, 1)
            #expect(!ring.isEmpty)
            for point in ring {
                let out = simd_length((point - middle) * flat)
                #expect(abs(out - Axe.thick / 2) < 0.003, "\(point)")
            }
            #expect(simd_length(middle * flat) < 0.005, "it is bent out of their hands: \(middle)")
        }
    }

    /// A stone that is as thick as a finger is long, and thin where it cuts.
    @Test func itHasAnEdge() {
        func thick(_ range: ClosedRange<Float>) -> Float {
            let z = stone.points.filter { range.contains($0.x) }.map(\.z)
            return (z.max() ?? 0) - (z.min() ?? 0)
        }
        #expect(thick(-0.03...0.03) > 0.028)
        #expect(thick((Axe.edge - 0.002)...Axe.edge) < 0.006)
    }

    /// Nothing can be looked into, and nothing is inside out.
    @Test(arguments: 0..<3) func itIsWholeAllRound(_ part: Int) {
        let mesh = Axe.parts[part]
        func corner(_ i: UInt32) -> SIMD3<Int32> { SIMD3<Int32>(mesh.points[Int(i)] * 20_000, rounding: .toNearestOrEven) }
        var open: [String: Int] = [:], room: Float = 0
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            let t = Array(mesh.indices[i..<(i + 3)]), places = t.map { mesh.points[Int($0)] }
            let flat = simd_cross(places[1] - places[0], places[2] - places[0])
            guard simd_length(flat) > 1e-10 else { continue }
            #expect(simd_dot(flat, t.reduce(.zero) { $0 + mesh.normals[Int($1)] }) > 0)
            room += simd_dot(places[0], simd_cross(places[1], places[2])) / 6
            for k in 0..<3 {
                let a = corner(t[k]), b = corner(t[(k + 1) % 3])
                if a == b { continue }
                open["\(a)\(b)", default: 0] += 1
                open["\(b)\(a)", default: 0] -= 1
            }
        }
        // A strip of cloth has two sides and no inside: it lies on something.
        if part < 2 {
            #expect(room > 0)
            #expect(open.values.allSatisfy { $0 == 0 }, "\(open.values.filter { $0 != 0 }.count) edges are open")
        }
    }

    /// The cord is round the stone and the stick, and not across the edge.
    @Test func theCordHoldsTheStone() {
        let tied = box(cord)
        #expect(tied.low.y < Axe.head - Axe.wide / 2 - 0.01 && tied.high.y > Axe.head + Axe.wide / 2, "\(tied)")
        #expect(tied.high.x < Axe.edge - 0.03, "\(tied)")
        // On the outside of everything else.
        #expect(tied.high.z > max(box(stone).high.z, box(handle).high.z) && tied.low.z < min(box(stone).low.z, box(handle).low.z))
        // On either side of the stone it goes crosswise over it: only round the handle it would let it fall out.
        for side in [Float(1), -1] {
            let over = cord.points.filter { $0.z * side > 0.012 && abs($0.y - Axe.head) < 0.03 }
            for (across, up) in [(1, 1), (1, -1), (-1, 1), (-1, -1)] as [(Float, Float)] {
                #expect(over.contains { $0.x * across > 0.008 && ($0.y - Axe.head) * up > 0.01 }, "none on the side \(side) of it, toward \(across), \(up)")
            }
        }
    }

    /// **Nothing is made while somebody is looking.** And each has a paint of its own, because one
    /// may be in the light of a fire and the other not.
    @Test func aSecondOneCostsNothing() throws {
        let props = try #require(island), one = try #require(PackKit(props, in: .module).axes.last), other = try #require(PackKit(props, in: .module).axes.last)
        #expect(one !== other && one.sources(for: .vertex)[0] === other.sources(for: .vertex)[0])
        #expect(one.elements.count == 3 && one.materials.count == 3)
        #expect(zip(one.materials, other.materials).allSatisfy { $0 !== $1 })
    }

    /// Every sheet that something is painted from is in the picture.
    @Test func thereIsAPictureOfAllOfIt() throws {
        for (mesh, name) in [(handle, "wood"), (stone, "stone")] {
            let kit = PackKit(try #require(island), in: .module), paint = name == "wood" ? kit.handle : kit.stone
            let sheets = try #require((paint.value(forKey: "solidColors") as? SCNMaterialProperty)?.contents as? any MTLTexture)
            #expect(mesh.extras.allSatisfy { Int($0.x / 2) < sheets.arrayLength }, "\(name) has \(sheets.arrayLength)")
            #expect(sheets.width == sheets.height, "\(name) is cut in the wrong places")
        }
    }
}
