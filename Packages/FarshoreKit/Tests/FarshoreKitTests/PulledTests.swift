import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A plant in somebody's hands, and what is left of it when they have what they wanted.
@MainActor
struct PulledTests {
    /// One that is pulled up, picture by picture, on ground that is not quite flat.
    @MainActor private final class Held {
        static let frame = 1.0 / 30
        let point = ForagePoint(id: 7, x: 32, z: 30, kind: .vine), grown: Plant, terrain = Ground.drawn { x, z in 50 + (x - 32) * 0.15 + 0.03 * sin(z * 5) }, pulled: Pulled, foot: SIMD3<Float>
        /// - Parameter roots: how many of them there are under it.
        init(roots: Int = 1) throws {
            var plant = Plant(point)
            plant.roots = roots
            grown = plant
            let props = try #require(Props(terrain: terrain, in: .module))
            pulled = try #require(Pulled(props, in: .module))
            foot = SIMD3(Float(point.x), Float(terrain.height(atX: point.x, z: point.z)), Float(point.z))
        }
        func go(_ up: SIMD3<Float>?, turned: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) { pulled.go(up.map { (foot + $0, turned) }, on: terrain, seconds: Self.frame) }
        /// So many seconds from there to there with it, or without anybody who has it.
        func go(_ seconds: Double, from: SIMD3<Float>, to: SIMD3<Float>) {
            let count = Int((seconds / Self.frame).rounded())
            for n in 1...count { go(simd_mix(from, to, SIMD3(repeating: Float(n) / Float(count)))) }
        }
        func wait(_ seconds: Double) { for _ in 0..<Int((seconds / Self.frame).rounded()) { go(nil) } }
        /// Up in front of them, as far as they get with it.
        func pullUp() {
            pulled.take(grown, on: terrain)
            go(.zero)
            go(0.35, from: .zero, to: SIMD3(0, 0.75, -0.1))
        }
        var plant: SCNNode { get throws { try #require(pulled.nodes.childNodes.last { $0.geometry?.firstMaterial === pulled.materials[0] }) } }
        var tuber: SCNNode { get throws { try #require(pulled.nodes.childNodes.last { $0.geometry?.firstMaterial === pulled.materials[1] }) } }
        /// Every corner of what is drawn, in the world, and how high over the ground that is.
        var points: [SIMD3<Float>] { get throws { let node = try plant; return try #require(node.geometry?.sources(for: .vertex).first).places.map { simd_make_float3(node.simdTransform * SIMD4($0, 1)) } } }
        func over(_ at: SIMD3<Float>) -> Float { at.y - Float(terrain.height(atX: Double(at.x), z: Double(at.z))) }
    }

    /// **It is the one that grew there**: in the picture in which their hands are at it nobody sees that it is another one from now on.
    @Test func itLooksAsItDid() throws {
        let plant = try Held(), props = try #require(Props(terrain: plant.terrain, in: .module)), grown = ForageNodes(points: [], wild: [plant.point], on: plant.terrain, props: props)
        let node = try #require(grown.childNodes.first), before = try #require(node.geometry?.sources(for: .vertex).first).places.map { $0 + node.simdPosition }
        plant.pulled.take(plant.grown, on: plant.terrain)
        // Their hand is never quite where the stalks are.
        plant.go(SIMD3(0.02, 0.015, -0.03))
        let now = try plant.points
        #expect(now.count == before.count && zip(now, before).allSatisfy { simd_distance($0, $1) < 0.015 }, "\(zip(now, before).map { simd_distance($0, $1) }.max()!)")
        #expect(try plant.plant.castsShadow)
    }

    /// **All of it comes along**: its leaves are round their hand, its vines hang down from there to the ground, and under it hangs the root.
    @Test func itComesUpWithTheirHand() throws {
        let plant = try Held()
        plant.pullUp()
        let hand = plant.foot + SIMD3(0, 0.75, -0.1), points = try plant.points, near = points.filter { simd_distance($0, hand) < 0.4 }, high = points.filter { plant.over($0) > 0.3 }
        #expect(near.count > points.count / 5 && high.count > points.count / 2, "\(near.count) and \(high.count) of \(points.count)")
        #expect(points.allSatisfy { plant.over($0) > -0.001 } && points.contains { plant.over($0) < 0.1 })
        let tuber = try plant.tuber, box = try #require(tuber.geometry).boundingBox, ends = [box.min.z, box.max.z].map { simd_make_float3(tuber.simdTransform * SIMD4(0, 0, Float($0), 1)) }
        let up = ends.max { $0.y < $1.y }!, down = ends.min { $0.y < $1.y }!, way = simd_normalize(up - down)
        #expect(!tuber.isHidden && simd_distance(up, hand) < 0.05 && way.y > 0.85, "\(up - hand), \(way)")
    }

    /// As long as it grows the wind has it. **In their hands it has not**: all of it is moved by those then, and the wind would tear it off them.
    @Test func theWindLetsGoOfIt() throws {
        let plant = try Held()
        func sways() throws -> Float { let node = try plant.plant; return try #require(node.geometry?.sources(for: .texcoord).dropFirst().first).pairs.map(\.y).max() ?? 0 }
        plant.pulled.take(plant.grown, on: plant.terrain)
        #expect(try sways() > 0.02)
        plant.go(0.35, from: .zero, to: SIMD3(0, 0.75, -0.1))
        #expect(try sways() == 0)
    }

    /// What hangs from it lags behind their hand.
    @Test func theRootSwingsAsTheyGo() throws {
        let plant = try Held(), high = SIMD3<Float>(0, 0.75, -0.1)
        plant.pullUp()
        for _ in 0..<20 { plant.go(high) }
        func aside() throws -> Float { try plant.tuber.simdWorldPosition.x - plant.foot.x }
        let still = try aside()
        #expect(abs(still) < 0.01)
        plant.go(0.2, from: high, to: high - SIMD3(0.4, 0, 0))
        let behind = try aside() + 0.4
        #expect(behind > 0.008, "\(behind) m")
    }

    /// **Whoever takes another one in passing still has the first one.** That one goes where their hand goes, and the other one falls.
    @Test func theOneInTheirHandsStaysTheSame() throws {
        let plant = try Held(), high = SIMD3<Float>(0, 0.75, -0.1)
        plant.pullUp()
        let had = try plant.plant
        plant.pulled.take(Plant(ForagePoint(id: 8, x: 33, z: 30, kind: .vine)), on: plant.terrain)
        for _ in 0..<30 { plant.go(high) }
        func top(_ node: SCNNode) throws -> Float { try #require(node.geometry?.sources(for: .vertex).first).places.map { plant.over(simd_make_float3(node.simdTransform * SIMD4($0, 1))) }.max()! }
        let other = try plant.plant
        #expect(other !== had)
        let (one, two) = (try top(had), try top(other))
        #expect(one > 0.7 && two < 0.3, "\(one) and \(two)")
    }

    /// The left hand has the root from then on. There is only one on it.
    @Test func theRootIsTakenOffItOnce() throws {
        let plant = try Held()
        #expect(plant.pulled.root() == nil)
        plant.pullUp()
        let root = try #require(plant.pulled.root()), hanging = try plant.tuber
        #expect(simd_distance(root.node.simdWorldPosition, hanging.simdWorldPosition) < 0.001 && root.half.z > 0.06)
        plant.go(SIMD3(0, 0.75, -0.1))
        #expect(try plant.tuber.isHidden && plant.pulled.root() == nil)
    }

    /// Under one that somebody has planted there are three. **Each of them is to be seen**, and where they come together the other hand takes all of them.
    @Test func threeOfThemHangFromARipeOne() throws {
        let one = try Held(), three = try Held(roots: CropRules.yield)
        one.pullUp()
        three.pullUp()
        let single = try #require(one.tuber.geometry), all = try #require(three.tuber.geometry), points = try #require(all.sources(for: .vertex).first).places
        #expect(points.count == 3 * (try #require(single.sources(for: .vertex).first).places.count))
        // Their middles are far enough from each other.
        let count = points.count / 3, middles = (0..<3).map { n in points[n * count..<(n + 1) * count].reduce(SIMD3<Float>.zero, +) / Float(count) }
        for n in 0..<3 { #expect(simd_distance(middles[n], middles[(n + 1) % 3]) > 0.055, "\(middles)") }
        let root = try #require(three.pulled.root()), hold = root.node.simdWorldPosition + root.node.simdWorldOrientation.act(root.at), top = three.foot + SIMD3(0, 0.75, -0.1)
        #expect(simd_distance(hold, top) < 0.08, "\(hold - top)")
        #expect(try three.tuber.isHidden && three.pulled.root() == nil)
    }

    /// **What is left of it falls down and lies there**, on the ground and not in it, and nothing about it moves any more.
    @Test func whatIsLeftFallsAndLiesThere() throws {
        let plant = try Held()
        plant.pullUp()
        plant.go(0.3, from: SIMD3(0, 0.75, -0.1), to: SIMD3(-0.45, 0.6, 0))
        var fell = 0
        for _ in 0..<90 {
            plant.go(nil)
            fell += plant.pulled.hasLanded ? 1 : 0
        }
        let over = try plant.points.map(plant.over), still = try plant.plant.geometry
        #expect(over.allSatisfy { $0 > -0.001 } && over.max()! < 0.16 && over.filter { $0 < 0.12 }.count > over.count * 3 / 4, "up to \(over.max()!)")
        #expect(fell == 1, "it is heard once: \(fell)")
        // It has gone on the way that it was thrown.
        let middle = try plant.points.reduce(.zero, +) / Float(over.count) - plant.foot
        #expect(middle.x < -0.4, "\(middle)")
        plant.wait(1)
        #expect(try plant.plant.geometry === still)
    }

    /// Whoever only passes takes it as they go. It is out of the ground all the same, and lies on its side.
    @Test func whoPassesHasPulledItUpAsWell() throws {
        let plant = try Held()
        plant.pulled.take(plant.grown, on: plant.terrain)
        let before = try { plant.go(.zero); return try plant.points.map(plant.over).max()! }()
        let other = try Held()
        other.pulled.take(other.grown, on: other.terrain)
        var fell = 0
        for _ in 0..<90 {
            other.go(nil)
            fell += other.pulled.hasLanded ? 1 : 0
        }
        let over = try other.points.map(other.over), still = try other.plant.geometry
        other.go(nil)
        #expect(try fell == 1 && other.plant.geometry === still, "it came down \(fell) times")
        #expect(over.max()! < before / 2 + 0.03 && over.allSatisfy { $0 > -0.001 }, "\(before) to \(over.max()!)")
        #expect(try other.tuber.isHidden)
    }

    /// A few of them lie about, and then the first one is not there any more.
    @Test func notAllOfThemStayForEver() throws {
        let plant = try Held()
        for _ in 0..<5 { plant.pullUp(); plant.wait(1) }
        #expect(plant.pulled.nodes.childNodes.filter { $0.geometry?.firstMaterial === plant.pulled.materials[0] && !$0.isHidden }.count == Pulled.most)
    }
}
