import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Wood that is cut: a slim tree with a notch in it, what is left standing and what comes down.
struct TimberTests {
    private let timber: Timber
    /// From where somebody may have struck it: which way that goes, seen from above.
    private static let ways: [SIMD3<Float>] = [SIMD3(0, 0, 1), SIMD3(1, 0, 0), SIMD3(-0.6, 0, -0.8), SIMD3(0.8, 0, -0.6)]

    init() throws {
        let pack = try #require(MeshPack(in: .module))
        timber = try #require(Timber(pack))
    }

    // MARK: - What wood is

    /// How much of it there is.
    private func room(_ parts: [MeshPack.Mesh]) -> Float {
        parts.reduce(0) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count, by: 3).reduce(Float(0)) { all, i in
                let t = mesh.indices[i..<(i + 3)].map { mesh.points[Int($0)] }
                return all + simd_dot(t[0], simd_cross(t[1], t[2])) / 6
            }
        }
    }

    /// How many edges have a face on one side only. A thing without a hole in it has none.
    private func holes(_ mesh: MeshPack.Mesh) -> Int {
        var open: [[SIMD3<Float>]: Int] = [:]
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            let t = mesh.indices[i..<(i + 3)].map { mesh.points[Int($0)] }
            for k in 0..<3 where t[k] != t[(k + 1) % 3] {
                open[[t[k], t[(k + 1) % 3]], default: 0] += 1
                open[[t[(k + 1) % 3], t[k]], default: 0] -= 1
            }
        }
        return open.values.filter { $0 > 0 }.count
    }

    /// Whether there is wood at that place: looking straight up from there, one comes out of it once more
    /// than into it.
    private func isWood(_ spot: SIMD3<Float>, _ parts: [MeshPack.Mesh]) -> Bool {
        parts.contains { mesh in
            var out = 0
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let t = mesh.indices[i..<(i + 3)].map { mesh.points[Int($0)] - spot }
                func side(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.z - a.z * b.x }
                let s = [side(t[0], t[1]), side(t[1], t[2]), side(t[2], t[0])]
                guard s.allSatisfy({ $0 > 0 }) || s.allSatisfy({ $0 < 0 }) else { continue }
                let y = (t[0].y * s[1] + t[1].y * s[2] + t[2].y * s[0]) / (s[0] + s[1] + s[2])
                if y > 0 { out += s[0] < 0 ? 1 : -1 }
            }
            return out > 0
        }
    }

    // MARK: - One cut

    /// **Whatever is cut is two whole things afterwards**, and together they are what it was.
    @Test(arguments: [0.3, 0.55, 0.9, 1.3, 1.45, 2.0, 2.4] as [Float]) func aCutMakesTwoWholeThings(at y: Float) {
        #expect(holes(timber.wood) == 0, "it was open before")
        for up in [SIMD3<Float>(0, 1, 0), SIMD3(0.5, 0.8, 0.1), SIMD3(-0.2, 0.7, -0.7)] {
            let plane = Timber.Plane(at: timber.middle(at: y), up: up), parts = timber.wood.cut(by: plane, .rings)
            #expect(holes(parts.above) == 0 && holes(parts.below) == 0, "\(holes(parts.above)) and \(holes(parts.below)) open edges, cut at \(y) toward \(up)")
            let whole = room([timber.wood]), sum = room([parts.above]) + room([parts.below])
            #expect(room([parts.above]) > 0 && room([parts.below]) > 0 && abs(sum / whole - 1) < 0.001, "\(sum) of \(whole)")
            #expect(parts.above.points.allSatisfy { plane.height(of: $0) > -1e-4 } && parts.below.points.allSatisfy { plane.height(of: $0) < 1e-4 })
        }
    }

    /// What was cut open is the colour of wood without bark, lies in the cut and looks out of it. The
    /// bark is as it was.
    @Test(arguments: [Timber.Face.rings, .grain(SIMD3(0, 1, 0))]) func whereItIsCutItIsPale(_ face: Timber.Face) {
        let plane = Timber.Plane(at: timber.middle(at: 0.6), up: SIMD3(0.3, 0.9, 0)), parts = timber.wood.cut(by: plane, face)
        for (mesh, way) in [(parts.above, -plane.up), (parts.below, plane.up)] {
            let pale = mesh.points.indices.filter { Int(mesh.extras[$0].x / 2) == Timber.pale }
            #expect(pale.count > 12 && pale.allSatisfy { abs(plane.height(of: mesh.points[$0])) < 1e-4 && simd_distance(mesh.normals[$0], way) < 1e-4 })
            #expect(mesh.extras.filter { Int($0.x / 2) != Timber.pale }.allSatisfy { Int($0.x / 2) == 2 })
            // Every one of them is seen from outside.
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let t = mesh.indices[i..<(i + 3)].map(Int.init), p = t.map { mesh.points[$0] }, flat = simd_cross(p[1] - p[0], p[2] - p[0])
                guard Int(mesh.extras[t[0]].x / 2) == Timber.pale, simd_length(flat) > 1e-9 else { continue }
                #expect(simd_dot(simd_normalize(flat), way) > 0.99)
            }
        }
    }

    /// Where there is nothing, nothing is cut.
    @Test func aCutBesideItIsNone() {
        let high = timber.wood.cut(by: Timber.Plane(at: SIMD3(0, 9, 0), up: SIMD3(0, 1, 0)), .rings)
        #expect(high.above.indices.isEmpty && high.below.indices.count == timber.wood.indices.count && high.below.points.count == timber.wood.points.count)
        let low = timber.wood.cut(by: Timber.Plane(at: SIMD3(0, -9, 0), up: SIMD3(0, 1, 0)), .rings)
        #expect(low.below.indices.isEmpty && low.above.indices.count == timber.wood.indices.count)
    }

    /// The trunk is one thing and every twig is another: only the trunk is ever cut.
    @Test func theTrunkIsOneThing() throws {
        #expect(timber.wood.pieces().count == 1 && timber.twigs.pieces().count > 40)
        let whole = try #require(MeshPack(in: .module)?.mesh("tall-wood"))
        #expect(timber.wood.points.map(\.y).min()! < 0.03 && timber.wood.points.map(\.y).max()! > whole.points.map(\.y).max()! - 0.7)
        // It is as thick as it is drawn.
        for y in [0.2, 0.5, 0.8, 1.2] as [Float] {
            let near = timber.wood.points.filter { abs($0.y - y) < 0.03 }.map { simd_length(($0 - timber.middle(at: y)) * SIMD3(1, 0, 1)) }
            #expect(timber.radius(at: y) > near.min()! - 0.01 && timber.radius(at: y) < near.max()! + 0.01, "\(timber.radius(at: y)) at \(y): \(near.min()!) to \(near.max()!)")
        }
    }

    // MARK: - The notch

    /// **The notch is where they strike it**: open there, wood above it, below it and behind it.
    @Test(arguments: ways) func theNotchIsWhereTheyStrike(from way: SIMD3<Float>) {
        for (y, share) in [(0.32, 0.12), (0.32, 0.5), (0.5, 0.75), (0.4, 1)] as [(Float, Float)] {
            let notch = timber.notch(from: way, at: y, done: share), wood = timber.notched([timber.wood], notch)
            #expect(wood.allSatisfy { holes($0) == 0 })
            // Where the edge of the axe is. A little above that there is wood, and out of the tree from there none.
            let hit = notch.hit(deep: 0.014), up = SIMD3<Float>(0, 1, 0)
            #expect(abs(simd_dot(hit - notch.rim, way) - min(0.014, notch.depth * 0.8)) < 1e-4)
            #expect(isWood(hit + up * 0.006, wood) && !isWood(hit - up * 0.0015, wood) && !isWood(hit - way * 0.02, wood), "\(way), \(share) of it, struck at \(hit)")
            // As far in as it says, and no farther.
            let middle = simd_mix(notch.tip, notch.tip - way * notch.depth, SIMD3(repeating: 0.12))
            #expect(!isWood(middle + up * notch.depth * 0.06, wood) && isWood(notch.tip + way * 0.006, wood), "\(way), \(share) of it: its end is not at \(notch.tip)")
            #expect(isWood(middle - up * 0.012, wood) && isWood(middle + up * 0.05, wood))
        }
    }

    /// Every stroke takes as much out of it as any other, and after the last one it is still held by a
    /// third of its thickness or so. That breaks.
    @Test(arguments: ways) func itGetsDeeper(from way: SIMD3<Float>) {
        let whole = room([timber.wood])
        var left = [whole], depth: [Float] = [0]
        for n in 1...8 {
            let notch = timber.notch(from: way, at: 0.35, done: Float(n) / 8)
            left.append(room(timber.notched([timber.wood], notch)))
            depth.append(notch.depth)
        }
        #expect(zip(left, left.dropFirst()).allSatisfy { $0 > $1 }, "\(left)")
        #expect(zip(depth, depth.dropFirst()).allSatisfy { abs($1 - $0 - depth[8] / 8) < 0.002 }, "\(depth)")
        let thick = timber.bark(at: 0.35, toward: way) + timber.bark(at: 0.35, toward: -way)
        #expect(depth[8] / thick > 0.55 && depth[8] / thick < 0.72, "\(depth[8]) of \(thick)")
    }

    // MARK: - Down

    /// **A stump stays and the rest of it comes down**, and there is not more of it than there was.
    @Test(arguments: ways) func whatStaysAndWhatComesDown(from way: SIMD3<Float>) {
        let notch = timber.notch(from: way, at: 0.35, done: 1), before = room(timber.notched([timber.wood], notch))
        let felled = timber.felled([timber.wood], notch), stump = room([felled.stump]), stem = room([felled.stem])
        #expect(holes(felled.stump) == 0 && holes(felled.stem) == 0, "\(holes(felled.stump)) and \(holes(felled.stem)) open edges")
        // Splinters are more than there was, but not by much.
        #expect(stump > 0 && stem > stump && (stump + stem) / before > 1.0001 && (stump + stem) / before < 1.01, "\(stump) and \(stem) of \(before)")
        // Torn, and not sawn: behind the notch it is higher than in it.
        let top = felled.stump.points.map(\.y).max()!
        #expect(top > notch.tip.y + 0.03 && top < notch.tip.y + 0.14, "\(top), and the notch ends at \(notch.tip.y)")
        #expect(felled.stem.points.map(\.y).min()! > notch.tip.y - 0.05, "\(felled.stem.points.map(\.y).min()!)")
        // The highest of it is not on the side where it was struck.
        let ridge = felled.stump.points.max { $0.y < $1.y }!
        #expect(simd_dot(ridge - notch.tip, way) > 0, "\(ridge)")
    }

    /// **What comes of it are logs**: so long that somebody can carry one, whole, without a branch on
    /// them, and cut at both ends.
    @Test(arguments: [1.55, 1.8, 2.0, 2.19, 2.45] as [Float]) func logsAreLogs(of size: Float) throws {
        let way = SIMD3<Float>(0, 0, 1), notch = timber.notch(from: way, at: 0.73 / size + 0.06, done: 1)
        let felled = timber.felled([timber.wood], notch), count = timber.logs(above: notch, size: size)
        // With another number of them the rest of this takes for ever.
        try #require(count == (size < 1.95 ? 2 : 3), "\(count) logs of a tree of \(size)")
        let (logs, rest) = timber.logs(of: felled.stem, above: notch, count: count)
        #expect(logs.count == count)
        // Whatever is not in one of them is a branch, and there is nothing more and nothing less than there was.
        let sum = room(logs.map(\.wood)) + room([rest]), whole = room([felled.stem])
        #expect(abs(sum / whole - 1) < 0.004 && holes(rest) == 0, "\(sum) of \(whole)")
        for (n, log) in logs.enumerated() {
            #expect(holes(log.wood) == 0, "log \(n) is open")
            #expect(log.long * size > 1.3 && log.long * size < 2.02, "log \(n) is \(log.long * size) m long")
            #expect(log.thick * size > 0.08 && log.thick * size < 0.2, "log \(n) is \(log.thick * size) m from the middle to the bark")
            #expect(n == 0 || log.thick < logs[n - 1].thick, "they get thinner")
            // It lies along x, and its middle is where it is counted from.
            let x = log.wood.points.map(\.x), off = log.wood.points.map { simd_length(SIMD2($0.y, $0.z)) }.max()!
            #expect(abs(x.min()! + log.long / 2) < (n == 0 ? 0.12 : 0.03) && abs(x.max()! - log.long / 2) < 0.03, "log \(n) goes from \(x.min()!) to \(x.max()!), and is \(log.long) long")
            #expect(off < log.thick * 2.1, "log \(n) has a branch that reaches \(off) from the middle, and is \(log.thick) thick")
            // The first one is pointed where it broke, and a trunk is thicker where a branch was.
            #expect(room([log.wood]) > log.long * .pi * log.thick * log.thick * (n == 0 ? 0.65 : 0.7))
            // Both of its ends are cut, and it is there in the tree where it came from.
            for end in [Float(-1), 1] {
                let pale = log.wood.points.indices.filter { Int(log.wood.extras[$0].x / 2) == Timber.pale && log.wood.points[$0].x * end > log.long * 0.36 }
                #expect(pale.count > 10, "log \(n) is not cut at the end")
            }
            let back = log.wood.points.map { simd_make_float3(log.lie * SIMD4($0, 1)) }, low = timber.wood.points.map(\.y).min()!, high = notch.tip.y - 0.06
            #expect(low < high && back.allSatisfy { $0.y > high && $0.y < 2.6 })
        }
    }
}
