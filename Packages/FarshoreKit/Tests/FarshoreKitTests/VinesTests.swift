import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What there is of a sweet potato above the ground, from the day it is planted to the day it is ripe.
struct VinesTests {
    private static let seeds: [UInt64] = [1, 2, 3, 77, 4_000_000_019]
    private func mesh(_ seed: UInt64, _ grown: Double, isNear: Bool = true, over height: (SIMD2<Float>) -> Float = { _ in 0 }) -> MeshPack.Mesh {
        Vines(seed: seed).mesh(grown: grown, isNear: isNear, over: height)
    }
    /// How far it goes over the ground, how high it is, and of how many triangles it is made.
    private func size(_ mesh: MeshPack.Mesh) -> (reach: Float, high: Float, triangles: Int) {
        (mesh.points.map { hypot($0.x, $0.z) }.max() ?? 0, mesh.points.map(\.y).max() ?? 0, mesh.indices.count / 3)
    }

    /// Two phones that look at the same field see the same one. And in one field no two plants are the same.
    @Test func whichOneItIsSaysWhatItLooksLike() {
        #expect(mesh(5, 0.7).points == mesh(5, 0.7).points && !mesh(5, 0.7).points.isEmpty)
        #expect(mesh(5, 0.7).points != mesh(6, 0.7).points)
        #expect(abs(size(mesh(5, 1)).reach - size(mesh(6, 1)).reach) > 0.01)
    }

    /// **Whoever comes back sees that it has grown.** A few small leaves at first, and in the end it is as wide as a plant has room for, and a little wider: the
    /// vines of two that stand side by side run into each other.
    @Test(arguments: seeds) func itGrows(_ seed: UInt64) {
        let vines = Vines(seed: seed), first = size(mesh(seed, 0)), half = size(mesh(seed, 0.5)), last = size(mesh(seed, 1))
        #expect((3...4).contains(vines.leaves(0) { _ in 0 }.count) && first.reach < 0.13 && (0.03...0.11).contains(first.high), "\(first)")
        #expect((0.25...0.65).contains(half.reach) && half.reach > first.reach * 2, "\(half)")
        #expect((0.6...1.15).contains(last.reach) && (0.24...0.40).contains(last.high) && last.reach > half.reach * 1.4, "\(last)")
        #expect((110...190).contains(vines.leaves(1) { _ in 0 }.count))
    }

    /// Nobody sees it happen: from one look at it to the next nothing jumps, and what is new is small.
    @Test(arguments: seeds) func itGrowsALittleAtATime(_ seed: UInt64) {
        let vines = Vines(seed: seed)
        var before = vines.leaves(0) { _ in 0 }, moved: Float = 0, swelled: Float = 0, new: Float = 0, lost = 0
        for step in 1...100 {
            let now = vines.leaves(Double(step) / 100) { _ in 0 }, was = Dictionary(uniqueKeysWithValues: before.map { ($0.name, $0) })
            for leaf in now {
                guard let old = was[leaf.name] else { new = max(new, leaf.long); continue }
                (moved, swelled) = (max(moved, simd_distance(old.at, leaf.at)), max(swelled, abs(leaf.long - old.long)))
            }
            lost += Set(was.keys).subtracting(now.map(\.name)).count
            before = now
        }
        #expect(moved < 0.02 && swelled < 0.016 && new < 0.02 && lost == 0, "\(moved) \(swelled) \(new) \(lost)")
    }

    /// It lies on the ground that there is, uphill and downhill on the steepest that it grows on, and nothing of it is under that.
    @Test(arguments: seeds) func itLiesOnTheGround(_ seed: UInt64) {
        func height(_ at: SIMD2<Float>) -> Float { at.x * 0.25 - at.y * 0.2 + 0.02 * sin(at.x * 9) }
        for isNear in [true, false] {
            let mesh = mesh(seed, 1, isNear: isNear, over: height), over = mesh.points.map { $0.y - height(SIMD2($0.x, $0.z)) }
            #expect(over.min()! > -0.012 && over.max()! < 0.44, "\(over.min()!) \(over.max()!)")
            #expect(over.filter { $0 < 0.03 }.count > 30, "it hovers")
        }
    }

    /// **Next to a bed that somebody has dug into a slope the ground goes up like a wall.** Its leaves lie over that. Hardly a corner of one is in it.
    @Test(arguments: seeds) func itsLeavesAreNotInAWall(_ seed: UInt64) {
        func height(_ at: SIMD2<Float>) -> Float { 0.35 * simd_smoothstep(0.30, 0.55, at.x) }
        let under = mesh(seed, 1, over: height).points.map { height(SIMD2($0.x, $0.z)) - $0.y }.filter { $0 > 0.012 }
        #expect(under.count <= 6 && under.allSatisfy { $0 < 0.06 }, "\(under)")
    }

    /// **It is a heap of leaves and not a star.** Somebody who looks down on it sees leaves, and hardly any of the ground between them. That goes for every side of it.
    @Test(arguments: seeds) func itCoversTheGround(_ seed: UInt64) {
        for isNear in [true, false] {
            let mesh = mesh(seed, 1, isNear: isNear), step: Float = 0.02, wide = 40
            var covered = Set<SIMD2<Int>>()
            for corner in stride(from: 0, to: mesh.indices.count, by: 3) {
                let (a, b, c) = (mesh.points[Int(mesh.indices[corner])], mesh.points[Int(mesh.indices[corner + 1])], mesh.points[Int(mesh.indices[corner + 2])])
                // Which side of a line from one corner to the next it is on.
                func side(_ p: SIMD2<Float>, _ from: SIMD3<Float>, _ to: SIMD3<Float>) -> Float { (to.x - from.x) * (p.y - from.z) - (to.z - from.z) * (p.x - from.x) }
                let low = simd_min(a, simd_min(b, c)) / step, high = simd_max(a, simd_max(b, c)) / step
                for x in Int(low.x.rounded(.up))..<max(Int(high.x.rounded(.up)), Int(low.x.rounded(.up))) {
                    for z in Int(low.z.rounded(.up))..<max(Int(high.z.rounded(.up)), Int(low.z.rounded(.up))) {
                        let p = SIMD2(Float(x), Float(z)) * step, sides = [side(p, a, b), side(p, b, c), side(p, c, a)]
                        if sides.allSatisfy({ $0 >= 0 }) || sides.allSatisfy({ $0 <= 0 }) { covered.insert(SIMD2(x, z)) }
                    }
                }
            }
            func share(from: Float, to: Float, side: Int? = nil) -> Double {
                var all = 0, some = 0
                for x in -wide...wide {
                    for z in -wide...wide {
                        let p = SIMD2(Float(x), Float(z)) * step, off = simd_length(p)
                        guard off >= from, off < to, side.map({ Int((atan2(p.y, p.x) / .pi + 1) * 2.999) == $0 }) ?? true else { continue }
                        all += 1
                        some += covered.contains(SIMD2(x, z)) ? 1 : 0
                    }
                }
                return Double(some) / Double(all)
            }
            let middle = share(from: 0, to: 0.12), whole = share(from: 0, to: 0.4), least = (0..<6).map { share(from: 0.1, to: 0.45, side: $0) }.min()!
            #expect(middle > 0.85 && whole > 0.75 && least > 0.45, "\(isNear) \(middle) \(whole) \(least)")
        }
    }

    /// Down between the others there is less light, for leaves and for stalks.
    @Test(arguments: seeds) func itIsDarkerUnderneath(_ seed: UInt64) {
        let mesh = mesh(seed, 1), inside = mesh.points.indices.filter { hypot(mesh.points[$0].x, mesh.points[$0].z) < 0.3 }
        func light(_ those: [Int]) -> Float { those.map { mesh.extras[$0].x.truncatingRemainder(dividingBy: 2) }.reduce(0, +) / Float(those.count) }
        let low = light(inside.filter { mesh.points[$0].y < 0.12 }), high = light(inside.filter { mesh.points[$0].y > 0.22 })
        #expect(low < high * 0.75 && low > 0.2, "\(low) \(high)")
    }

    /// From farther off it is as large, and made of a good deal less.
    @Test(arguments: seeds) func fromFartherOffItIsLess(_ seed: UInt64) {
        let near = size(mesh(seed, 1)), far = size(mesh(seed, 1, isNear: false))
        #expect(near.triangles < 4200 && far.triangles < 660 && far.triangles * 4 < near.triangles, "\(near.triangles) \(far.triangles)")
        #expect(abs(near.reach - far.reach) < 0.05 && abs(near.high - far.high) < 0.05)
    }

    /// Every leaf is painted from one leaf of the sheet, and never from the edge of the next one. Everything has its place in the sheets, and a normal that is one long.
    @Test func everyLeafIsOneOfTheSix() {
        let mesh = mesh(2, 1)
        #expect(mesh.points.count == mesh.uvs.count && mesh.points.count == mesh.extras.count && mesh.points.count == mesh.normals.count)
        var fields = Set<Int>(), torn = 0
        for corner in stride(from: 0, to: mesh.indices.count, by: 3) {
            let uvs = (0..<3).map { mesh.uvs[Int(mesh.indices[corner + $0])] }
            // The strip that the vines and the stalks are made of runs along the bottom of it all.
            if uvs.allSatisfy({ $0.y >= Vines.strip }) { continue }
            let at = Set(uvs.map { Int($0.x * 3) + 3 * Int($0.y / (Vines.strip / 2)) })
            if at.count != 1 || uvs.contains(where: { $0.y >= Vines.strip }) { torn += 1 }
            fields.formUnion(at)
        }
        #expect(torn == 0 && fields == Set(0...5), "\(torn) \(fields)")
        #expect(mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 0.001 })
        #expect(mesh.extras.allSatisfy { (0..<4).contains($0.x) && (0...0.6).contains($0.y) })
    }

    /// **As long as nobody pulls it looks the way it did**: whoever takes hold of it does not see another one from one picture to the next.
    @Test(arguments: seeds, [0.3, 1.0]) func thatItIsLooseIsNotSeen(_ seed: UInt64, _ grown: Double) {
        func height(_ at: SIMD2<Float>) -> Float { at.x * 0.2 - at.y * 0.1 + 0.02 * sin(at.x * 9) }
        let vines = Vines(seed: seed), still = vines.mesh(grown: grown, isNear: true, over: height), loose = vines.loose(grown, over: height)
        let now = loose.bent(as: loose.strings, stalks: .zero, turned: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        #expect(still.points.count == now.points.count && still.indices == loose.mesh.indices && still.uvs == loose.mesh.uvs)
        #expect(zip(still.points, now.points).allSatisfy { simd_distance($0, $1) < 0.0005 } && zip(still.normals, now.normals).allSatisfy { simd_distance($0, $1) < 0.002 })
    }

    /// Pulled up, every leaf hangs on its vine, as far from it as ever, and none is torn.
    @Test(arguments: seeds) func itsLeavesHangOnIt(_ seed: UInt64) {
        let vines = Vines(seed: seed), loose = vines.loose(1) { _ in 0 }, up = SIMD3<Float>(0.1, 0.8, -0.1)
        var trail = Trailing(loose.strings) { _ in 0 }
        for n in 1...20 { trail.go(with: up * Float(n) / 20, over: { _ in 0 }, on: 1.0 / 30) }
        let now = loose.bent(as: trail.strings, stalks: up, turned: simd_quatf(angle: 0.4, axis: SIMD3(1, 0, 0)))
        var worst: Float = 0
        for corner in stride(from: 0, to: loose.mesh.indices.count, by: 3) {
            for (a, b) in [(0, 1), (1, 2), (2, 0)] {
                let (i, j) = (Int(loose.mesh.indices[corner + a]), Int(loose.mesh.indices[corner + b]))
                worst = max(worst, abs(simd_distance(now.points[i], now.points[j]) - simd_distance(loose.mesh.points[i], loose.mesh.points[j])))
            }
        }
        // A vine bends from one ring of it to the next. A leaf does not.
        #expect(worst < 0.02, "\(worst)")
        let all = [up] + trail.strings.flatMap { $0 }, off = now.points.map { point in all.map { simd_distance($0, point) }.min()! }.max()!
        #expect(off < 0.36, "\(off)")
        #expect(now.normals.allSatisfy { abs(simd_length($0) - 1) < 0.001 })
        #expect(now.points.filter { $0.y > 0.5 }.count > now.points.count / 4)
        // Those that came out of the ground themselves are where its stalks are.
        let crown = zip(loose.mesh.points, now.points).filter { simd_length($0.0) < 0.06 }
        #expect(crown.count > 100 && crown.allSatisfy { simd_distance($1, up) < 0.1 })
        // And where a vine hangs down its leaves do not face the sky any more.
        let hanging = now.points.indices.filter { (0.2...0.65).contains(now.points[$0].y) }, level = hanging.reduce(Float(0)) { $0 + abs(now.normals[$1].y) } / Float(hanging.count)
        #expect(level < 0.5, "\(level)")
    }

    /// The first ones turn yellow when it is about to be ripe: that is how somebody can tell.
    @Test(arguments: seeds) func itsFirstLeavesTurnYellowWhenItIsRipe(_ seed: UInt64) {
        func yellow(_ grown: Double) -> Int { Vines(seed: seed).leaves(grown) { _ in 0 }.filter(\.isOld).count }
        #expect(yellow(0.7) == 0 && (4...14).contains(yellow(1)), "\(yellow(0.7)) \(yellow(1))")
    }
}
