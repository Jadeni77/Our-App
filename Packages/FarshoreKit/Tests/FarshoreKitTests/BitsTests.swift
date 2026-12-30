import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Chips and leaves: where they come from, how they come down, and where they lie then.
@MainActor
struct BitsTests {
    /// A hillside, and somewhere on a tree that stands there.
    @MainActor private struct Hillside {
        static let frame = 1.0 / 60
        private(set) var terrain = Ground.drawn { x, _ in 50 + (x - 32) * 0.3 }
        let bits: Bits
        let notch = SIMD3<Float>(32, 50.8, 32), out = SIMD3<Float>(0, 0, -1)
        private let eye = SIMD3<Float>(32, 52, 27)

        init() throws { bits = Bits(try #require(Handy.island), on: terrain) }

        func ground(_ at: SIMD3<Float>) -> Float { Float(terrain.height(atX: Double(at.x), z: Double(at.z))) }
        var there: [SCNNode] { bits.childNodes.filter { !$0.isHidden } }

        /// Goes on for so long, and says how low any of them ever got over the ground.
        @discardableResult func go(_ seconds: Double, from eye: SIMD3<Float>? = nil) -> Float {
            var low = Float.infinity
            for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
                bits.step(Self.frame, eye: eye ?? self.eye)
                low = min(low, there.map { $0.simdPosition.y - ground($0.simdPosition) }.min() ?? .infinity)
            }
            return low
        }

        mutating func dig(_ spot: SIMD2<Double>, deep: Double) {
            terrain.dig(spot, deep: deep)
            bits.terrain = terrain
            bits.hasChanged(at: Set(terrain.earth.plots.keys))
        }
        func strike(isFirst: Bool = false) { bits.chips(from: notch, out, isFirst: isFirst) }
        func shed(_ n: Int, from height: Float = 5) { bits.leaves(from: (0..<n).map { notch + SIMD3(Float($0 % 5) * 0.3, height - 0.8, Float($0 / 5) * 0.3) }, size: 2) }
        func burst(_ n: Int, high: Float = 0.7) { bits.burst(from: (0..<n).map { notch + SIMD3(Float($0 % 5) * 0.3, high, Float($0 / 5) * 0.1) }, size: 2) }
    }

    /// How far it is from one end of a thing to the other, as it lies there.
    private func long(_ node: SCNNode) -> Float {
        let points = (node.geometry?.sources(for: .vertex).first?.places ?? []).map { node.simdConvertPosition($0, to: nil) }
        return points.flatMap { a in points.map { simd_distance(a, $0) } }.max() ?? 0
    }

    /// **They fly out of the notch, to whoever struck it, and lie flat on the ground from then on.** None
    /// is ever in the ground, and they do not lie in a heap.
    @Test func chipsComeOutOfTheNotch() throws {
        let hill = try Hillside()
        #expect(hill.there.isEmpty)
        hill.strike()
        var low = hill.go(0.05)
        let flying = hill.there.map(\.simdPosition)
        #expect(flying.count >= 10, "\(flying.count) of them")
        #expect(flying.allSatisfy { simd_distance($0, hill.notch) < 0.35 }, "\(flying)")
        #expect(flying.filter { simd_dot($0 - hill.notch, hill.out) > 0.02 }.count == flying.count, "\(flying)")
        low = min(low, hill.go(2))
        #expect(low > -0.001, "\(low) m over the ground")
        let lying = hill.there.map(\.simdPosition), off = lying.map { simd_length(SIMD2($0.x, $0.z) - SIMD2(hill.notch.x, hill.notch.z)) }
        #expect(lying.count == flying.count)
        #expect(lying.allSatisfy { $0.y - hill.ground($0) < 0.02 }, "\(lying.map { $0.y - hill.ground($0) })")
        let up = hill.terrain.up(atX: 32, z: 31)
        #expect(hill.there.allSatisfy { abs(simd_dot(simd_normalize($0.simdWorldTransform.columns.1.xyz), up)) > 0.97 }, "they lie flat")
        #expect(off.max()! < 2.6 && off.max()! > 0.7, "\(off)")
        #expect(off.sorted()[off.count / 2] > 0.3, "\(off)")
        // As they lie they stay.
        hill.go(20)
        #expect(hill.there.map(\.simdPosition) == lying)
    }

    /// As big as a stone axe takes out of a tree: between a fingernail and a finger.
    @Test func chipsAreSmall() throws {
        let hill = try Hillside()
        hill.strike()
        hill.go(0.1)
        let sizes = hill.there.map(long)
        #expect(sizes.min()! > 0.015 && sizes.max()! < 0.1, "\(sizes)")
        #expect(sizes.max()! > sizes.min()! * 1.5, "and not all the same: \(sizes)")
    }

    /// The first ones have bark on them. Further in there is none.
    @Test func theFirstChipsHaveBark() throws {
        func sheets(_ isFirst: Bool) throws -> Set<Int> {
            let hill = try Hillside()
            hill.strike(isFirst: isFirst)
            hill.go(0.1)
            return Set(hill.there.flatMap { $0.geometry?.sources(for: .texcoord).last?.pairs.map { Int($0.x / 2) } ?? [] })
        }
        #expect(try sheets(true) == [2, Timber.pale])
        #expect(try sheets(false) == [Timber.pale])
    }

    /// Leaves take their time, swinging, and lie on the ground in the end.
    @Test func leavesFlutterDown() throws {
        let hill = try Hillside()
        hill.shed(20)
        var low = hill.go(1.5)
        let half = hill.there.map(\.simdPosition)
        #expect(half.count == 20)
        // Something heavy would have been down after one second.
        #expect(half.allSatisfy { $0.y - hill.ground($0) > 1 }, "\(half.map { $0.y - hill.ground($0) })")
        var ways: [SIMD3<Float>] = [], before = half[0]
        for _ in 0..<60 {
            low = min(low, hill.go(Hillside.frame))
            ways.append(hill.there[0].simdPosition - before)
            before = hill.there[0].simdPosition
        }
        // To one side, and back.
        let level = ways.map { SIMD2($0.x, $0.z) }, far = level.max { simd_length($0) < simd_length($1) }!
        #expect(level.contains { simd_dot($0, far) < 0 }, "it goes straight down")
        low = min(low, hill.go(8))
        #expect(low > -0.001, "\(low) m over the ground")
        let lying = hill.there.map(\.simdPosition)
        #expect(lying.count == 20 && lying.allSatisfy { $0.y - hill.ground($0) < 0.03 }, "\(lying.map { $0.y - hill.ground($0) })")
        #expect(Set(lying.map { ($0.x * 100).rounded() }).count > 12, "each has a way of its own")
    }

    /// As big as they are on the tree.
    @Test func leavesAreAsBigAsOnTheTree() throws {
        let hill = try Hillside()
        hill.shed(30)
        hill.go(0.2)
        let sizes = hill.there.map(long).sorted()
        #expect(sizes[0] > 0.05 && sizes[24] < 0.14, "\(sizes)")
        // A few are twigs, with more than one leaf on them.
        #expect(sizes[27] > 0.14 && sizes[29] < 0.26, "\(sizes)")
    }

    /// **Where a whole crown hits the ground it is more than a few leaves.** Whoever has felled the tree
    /// stands ten steps away: they are thrown higher than that one is tall, and many of them are twigs, as big
    /// as they break off a tree.
    @Test func aCrownBurstsOnTheGround() throws {
        let hill = try Hillside(), calm = try Hillside()
        hill.burst(60)
        calm.shed(60, from: 1.5)
        var top: [Float] = Array(repeating: 0, count: 60)
        for _ in 0..<90 {
            hill.go(Hillside.frame)
            calm.go(Hillside.frame)
            for (n, node) in hill.there.enumerated() { top[n] = max(top[n], node.simdPosition.y - hill.ground(node.simdPosition)) }
        }
        #expect(top.filter { $0 > 2.2 }.count > 10, "\(top.sorted())")
        let sizes = hill.there.map(long).sorted(), still = calm.there.map(long).sorted()
        #expect(sizes[40] > 0.2 && sizes[59] < 0.5 && sizes[30] < 0.14, "\(sizes)")
        #expect(still[40] < 0.14, "\(still)")
        #expect(hill.go(8) > -0.001 && hill.there.count == 60)
        // A crown goes into the ground where that is higher. What comes off it there comes off above it.
        let deep = try Hillside()
        deep.burst(20, high: -2)
        #expect(deep.go(0.5) > -0.001 && deep.there.count == 20)
    }

    /// Whoever looks at a chip sees the outside of it, from wherever, and it has one all round.
    @Test func chipsAreWhole() throws {
        let hill = try Hillside()
        hill.strike(isFirst: true)
        hill.go(0.05)
        try #require(hill.there.count >= 10)
        for chip in hill.there {
            let shape = try #require(chip.geometry), points = try #require(shape.sources(for: .vertex).first).places, normals = try #require(shape.sources(for: .normal).first).places
            let element = try #require(shape.elements.first), corners = element.data.withUnsafeBytes { raw in (0..<element.primitiveCount * 3).map { Int(raw.loadUnaligned(fromByteOffset: $0 * element.bytesPerIndex, as: UInt32.self)) } }
            var open: Set<[SIMD3<Float>]> = []
            for i in stride(from: 0, to: corners.count, by: 3) {
                let (a, b, c) = (points[corners[i]], points[corners[i + 1]], points[corners[i + 2]]), way = simd_normalize(simd_cross(b - a, c - a))
                #expect(simd_dot(way, a + b + c) > 0, "the middle of it is at zero")
                #expect(simd_dot(way, normals[corners[i]]) > 0.9)
                for (from, to) in [(a, b), (b, c), (c, a)] where open.remove([to, from]) == nil { open.insert([from, to]) }
            }
            #expect(open.isEmpty, "\(open.count) of its edges have a face on one side only")
        }
    }

    /// None of them jumps when it comes to lie there, or turns over.
    @Test func nothingJumps() throws {
        let hill = try Hillside()
        hill.strike()
        hill.shed(20, from: 2)
        hill.go(Hillside.frame)
        var before = hill.there.map(\.simdWorldTransform), leap: Float = 0, turn: Float = 0
        for _ in 0..<360 {
            hill.go(Hillside.frame)
            let now = hill.there.map(\.simdWorldTransform)
            for (a, b) in zip(before, now) {
                leap = max(leap, simd_distance(a.columns.3, b.columns.3))
                turn = max(turn, acos(min(simd_dot(simd_normalize(a.columns.1.xyz), simd_normalize(b.columns.1.xyz)), 1)))
            }
            before = now
        }
        // Chips are quick, and spin.
        #expect(leap < 0.12, "\(leap) m in one picture")
        #expect(turn < 0.6, "\(turn) rad in one picture")
    }

    /// No two strokes are alike.
    @Test func noTwoStrokesAreAlike() throws {
        let hill = try Hillside()
        hill.strike()
        hill.go(2)
        let first = Set(hill.there.map { SIMD2($0.simdPosition.x, $0.simdPosition.z) })
        hill.strike()
        hill.go(2)
        let both = Set(hill.there.map { SIMD2($0.simdPosition.x, $0.simdPosition.z) })
        #expect(both.isSuperset(of: first) && both.count == first.count * 2)
    }

    /// **What lies round one tree is still there when it is down**, and nothing is made while they play:
    /// what lay there longest flies again.
    @Test func thereAreEnoughForATree() throws {
        let hill = try Hillside(), all = hill.bits.childNodes.count
        for _ in 0..<10 {
            hill.strike()
            hill.shed(4)
            hill.go(1.3)
        }
        hill.burst(150)
        hill.go(8)
        #expect(hill.there.count == 10 * 12 + 40 + 150, "\(hill.there.count)")
        for _ in 0..<30 {
            hill.strike()
            hill.go(0.2)
        }
        #expect(hill.bits.childNodes.count == all && hill.there.count <= all)
    }

    /// Nobody sees them from further off, and they are there when somebody comes back.
    @Test func theyAreForWhoeverIsNear() throws {
        let hill = try Hillside()
        hill.strike()
        hill.go(2)
        let lying = hill.there.map(\.simdPosition)
        hill.go(0.1, from: SIMD3(32, 52, -10))
        #expect(hill.there.isEmpty)
        hill.go(0.1)
        #expect(hill.there.map(\.simdPosition) == lying)
        #expect(hill.bits.childNodes.allSatisfy { !$0.castsShadow }, "they share their shapes")
        let paints = Set(hill.bits.childNodes.flatMap { $0.geometry?.materials ?? [] }.map(ObjectIdentifier.init))
        #expect(Set(hill.bits.outdoors.map(ObjectIdentifier.init)) == paints)
    }

    /// **What lies where somebody digs goes with the earth**, or is under it. What lies beside that stays where it is.
    @Test(arguments: [0.4, -0.4]) func whatLiesWhereSomebodyDigsIsGone(deep: Double) throws {
        var hill = try Hillside()
        for _ in 0..<5 { hill.strike() }
        hill.burst(80)
        hill.go(8)
        let lying = hill.there.map(\.simdPosition), spot = SIMD2(32.4, 31.2)
        hill.dig(spot, deep: deep)
        hill.go(0.1)
        let now = hill.there.map(\.simdPosition), off = now.map { abs($0.y - hill.ground($0)) }.max() ?? 0
        #expect(off < 0.03, "one is \(off) m off the ground")
        #expect(now.count < lying.count - 20 && now.count > 20, "\(now.count) of \(lying.count)")
        let apart = lying.filter { hypot(Double($0.x) - spot.x, Double($0.z) - spot.y) > 1.2 }
        #expect(apart.count > 10 && apart.allSatisfy(now.contains), "nobody has been at those")
        // Coming back does not bring them back, and the next stroke has them again.
        hill.go(0.1, from: SIMD3(32, 52, -10))
        hill.go(0.1)
        #expect(hill.there.count == now.count)
        hill.strike()
        hill.go(0.1)
        #expect(hill.there.count > now.count)
    }

    /// Another day: it has all been blown away.
    @Test func nothingIsLeftOfItOnAnotherDay() throws {
        let hill = try Hillside()
        hill.strike()
        hill.shed(5)
        hill.go(0.5)
        hill.bits.settle()
        hill.go(0.1)
        #expect(hill.there.isEmpty)
        hill.strike()
        hill.go(0.1)
        #expect(hill.there.count == 12)
    }
}

extension SCNGeometrySource {
    /// What every point of it has two numbers for.
    var pairs: [SIMD2<Float>] {
        data.withUnsafeBytes { raw in
            (0..<vectorCount).map { i in
                let at = dataOffset + i * dataStride
                return SIMD2(raw.loadUnaligned(fromByteOffset: at, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self))
            }
        }
    }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
