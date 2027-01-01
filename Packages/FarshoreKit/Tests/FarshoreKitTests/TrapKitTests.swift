import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a trap is made of: whether it could stand there as it is drawn, and whether there is room in it for a hare.
///
/// How somebody puts it together is in `TrappingTests`, and what there is to be seen of it on the island in `TrapsTests`.
@MainActor @Suite struct TrapKitTests {
    private static let kit = Handy.island.map { TrapKit($0, in: .module) }
    private static func points(_ shape: SCNGeometry?) -> [SIMD3<Float>] { shape?.sources(for: .vertex).first?.places ?? [] }
    private static func put(_ spot: SIMD3<Float>, by lie: simd_float4x4) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(spot, 1)) }
    /// How thick the wood of it is at the most, from the middle of a stick to its bark.
    private static let bark = TrapKit.sticks.map { $0.thick / 2 }.max()!

    /// **It is the wood that it costs:** four of these are one of those on their back.
    @Test func itIsTheWoodThatItCosts() {
        #expect(TrapKit.sticks.count + 1 == 4 * TrapRules.price.wood && TrapRules.price == Stock(wood: 6))
    }

    /// **The first one is drawn without a stutter,** because a rack has been drawn by then, and nothing about this is new to whatever draws it: it has the same things to say
    /// about each of its points, and they are turned into a picture by the same lines.
    @Test func itIsDrawnLikeARack() throws {
        let kit = try #require(Self.kit), rack = RackKit(try #require(Handy.island), in: .module)
        func form(_ shape: SCNGeometry) -> [String] {
            shape.sources.map { "\($0.semantic.rawValue) \($0.componentsPerVector) of \($0.bytesPerComponent), \($0.usesFloatComponents)" }.sorted() + shape.elements.map { "\($0.primitiveType.rawValue) \($0.bytesPerIndex)" }.sorted()
        }
        func lines(_ shape: SCNGeometry) -> Set<String> {
            Set(shape.materials.map { material in
                let own = (material.shaderModifiers ?? [:]).map { "\($0.key.rawValue): \($0.value)" }.sorted().joined()
                return "\(own) \(material.lightingModel.rawValue) \(material.isDoubleSided) \(material.blendMode.rawValue) \(material.transparencyMode.rawValue) \(material.diffuse.contents is SCNMaterialProperty)"
            })
        }
        let known = lines(rack.frame)
        for shape in [kit.cage, kit.prop, kit.cord] + kit.sticks {
            #expect(Set(form(shape)).isSubset(of: form(rack.frame)) && lines(shape).isSubset(of: known), "\(form(shape)) and not \(form(rack.frame))")
        }
    }

    /// Each of them goes from where it begins to where it ends, and is as thick as it says. None of them is quite straight.
    @Test func eachOfThemIsWhereItSays() throws {
        let kit = try #require(Self.kit)
        for (stick, shape) in zip(TrapKit.sticks + [TrapKit.prop], kit.sticks + [kit.prop]) {
            let far = Self.points(shape).map { distance($0, stick.from, stick.to) }.max() ?? 1, long = Self.points(shape).map { simd_dot($0 - stick.from, simd_normalize(stick.to - stick.from)) }
            #expect(far < stick.thick && far > stick.thick * 0.5, "\(far) m from the middle of one that is \(stick.thick) m thick")
            let ends = (long.min()!, long.max()! - simd_distance(stick.from, stick.to))
            #expect(abs(ends.0) < 0.03 && abs(ends.1) < 0.03, "\(ends)")
        }
    }

    /// **Each of them lies on the two below it, and across those:** none hangs in the air, and none goes through another one.
    @Test func eachOfThemLiesOnTheTwoBelowIt() {
        let sticks = TrapKit.sticks, last = TrapKit.pairs - 1
        func flat(_ spot: SIMD3<Float>) -> SIMD2<Double> { SIMD2(Double(spot.x), Double(spot.z)) }
        for n in 2..<sticks.count {
            let own = sticks[n], below = min(n / 2 - 1, last)
            for other in [sticks[2 * below], sticks[2 * below + 1]] {
                let (p, d, q, e) = (flat(own.from), flat(own.to) - flat(own.from), flat(other.from), flat(other.to) - flat(other.from)), across = d.x * e.y - d.y * e.x
                let t = ((q - p).x * e.y - (q - p).y * e.x) / across, s = ((q - p).x * d.y - (q - p).y * d.x) / across
                let over = min(t, 1 - t) * simd_length(d), under = min(s, 1 - s) * simd_length(e)
                #expect(over > 0.02 && over < 0.08 && under > 0.02, "stick \(n) ends \(over) m past where it lies, and that one \(under) m")
                let gap = own.from.y - other.from.y - (own.thick + other.thick) / 2
                #expect(abs(gap) < 0.006, "stick \(n) is \(gap) m above the one below it")
            }
        }
        #expect(sticks[0].from.y > 0.008 && sticks[0].from.y < 0.025 && sticks[1].from.y == sticks[0].from.y, "and the first two lie on the ground")
    }

    /// The cord goes along the corners from the bottom to the top and down again, on the outside of all of them. And nothing of it hangs in the air.
    @Test func theCordGoesRoundAllOfThem() throws {
        let points = Self.points(try #require(Self.kit).cord)
        var (deep, off) = (Float.infinity, Float(0))
        for point in points {
            let near = TrapKit.sticks.map { distance(point, $0.from, $0.to) - $0.thick / 2 }.min()!
            (deep, off) = (min(deep, near), max(off, near))
        }
        #expect(deep > -0.009 && off < 0.03, "\(deep) m in the wood, and \(off) m away from it")
        let high = points.map(\.y).max()!, low = points.map(\.y).min()!, top = TrapKit.sticks.last!
        #expect(high > top.from.y + top.thick / 2 && high < top.from.y + 0.04 && low < 0.03)
    }

    /// In one it is the same as in pieces.
    @Test func inOneItIsAllOfThem() throws {
        let kit = try #require(Self.kit)
        func triangles(_ shapes: [SCNGeometry]) -> Int { shapes.flatMap(\.elements).map(\.primitiveCount).reduce(0, +) }
        #expect(triangles([kit.cage]) == triangles(kit.sticks + [kit.cord]) && triangles([kit.cage]) < 9_000, "\(triangles([kit.cage]))")
        #expect(kit.cage.materials.allSatisfy { material in kit.outdoors.contains { $0 === material } } && kit.outdoors.count == 2)
    }

    // MARK: - Up

    /// **Up it stands on that last stick** and on the edge at the back of it, and nothing of it is in the ground.
    @Test func upItStandsOnTheLastStick() {
        let up = TrapKit.raised(TrapKit.open), sticks = TrapKit.sticks.map { (from: Self.put($0.from, by: up), to: Self.put($0.to, by: up), thick: $0.thick) }, prop = TrapKit.prop
        let low = sticks.flatMap { [$0.from.y, $0.to.y] }.min()!, back = sticks[0], front = sticks[1]
        #expect(low > -0.005, "one of them ends \(low) m high")
        #expect(abs(back.from.y - TrapKit.sticks[0].from.y) < 0.01 && front.from.y > 0.4 && front.from.y < 0.55, "the front of it is \(front.from.y) m high")
        let under = distance(prop.to, front.from, front.to) - front.thick / 2
        #expect(abs(under) < 0.006, "\(under) m between that and what it holds")
        #expect(abs(prop.from.y) < 0.02 && abs(prop.from.x - prop.to.x) < 0.05 && abs(prop.from.z - prop.to.z) < 0.08, "it stands")
        for (n, stick) in sticks.enumerated() where n != 1 {
            let near = stride(from: Float(0), through: 1, by: 0.05).map { distance(simd_mix(prop.from, prop.to, SIMD3(repeating: $0)), stick.from, stick.to) }.min()!
            #expect(near > (stick.thick + prop.thick) / 2, "and does not go through stick \(n)")
        }
        // Down it is where it was made.
        #expect(simd_distance(TrapKit.edge(0, 0.2), SIMD3(0.2, TrapKit.sticks[1].from.y, Float(Trap.half))) < 0.001)
    }

    // MARK: - A hare

    private func body() throws -> HareBody { HareBody(try #require(HareModel(in: .module)), paint: (SCNMaterial(), SCNMaterial()), startingAt: 3) }
    /// The skin of one just now, in the world. Every third point of it is enough.
    private func skin(_ body: HareBody, _ model: HareModel) -> [SIMD3<Float>] {
        let isSitting = body.runs.root.isHidden, pelt = isSitting ? body.sits : body.runs, figure = isSitting ? model.sits : model.runs
        let joints: Figure.Joints = (pelt.bones.map(\.simdWorldOrientation), pelt.bones.map(\.simdWorldPosition))
        return stride(from: 0, to: figure.points.count, by: 3).map { figure.skin($0, joints) }
    }
    /// How far all of that is from those sticks, and how far the nearest of it.
    private func room(_ skin: [SIMD3<Float>], _ sticks: [TrapKit.Stick]) -> Float { sticks.map { stick in skin.map { distance($0, stick.from, stick.to) }.min()! - stick.thick / 2 }.min()! }

    /// **A hare fits in there,** whichever way it lies: no ear of it and no foot goes through the wood.
    @Test func aHareFitsInThere() throws {
        let model = try #require(HareModel(in: .module))
        var least = Float.infinity, high: Float = 0
        for turn in 0..<8 {
            let body = try body(), hare = Hare(id: 0, place: .zero, heading: Double(turn) * .pi / 4, doing: .isCaught(UUID()), speed: 0)
            for _ in 0..<45 { body.live(hare, seconds: 1.0 / 30, eye: SIMD3(2, 1, 2), held: nil) { _ in 0 } }
            let skin = skin(body, model)
            least = min(least, room(skin, TrapKit.sticks))
            high = max(high, skin.map(\.y).max()!)
            // And all of it is under them.
            #expect(skin.allSatisfy { max(abs($0.x), abs($0.z)) < Float(Trap.half) - max($0.y, 0) * 0.034 / 0.0315 }, "turned by \(turn) eighths")
        }
        #expect(least > 0.01 && high > 0.1, "\(least) m, and \(high) m high")
    }

    /// **And it gets in there,** under the front of it and past what that stands on.
    @Test func aHareGetsInThere() throws {
        let model = try #require(HareModel(in: .module)), up = TrapKit.raised(TrapKit.open), sticks = TrapKit.sticks.map { (from: Self.put($0.from, by: up), to: Self.put($0.to, by: up), thick: $0.thick) } + [TrapKit.prop]
        let body = try body()
        var place = SIMD2(0, Trap.half + 0.55), least = Float.infinity
        while place.y > 0.03 {
            place.y -= 1.6 / 30
            body.live(Hare(id: 0, place: place, heading: .pi, doing: .hops(.zero), speed: 1.6), seconds: 1.0 / 30, eye: SIMD3(2, 1, 2), held: nil) { _ in 0 }
            least = min(least, room(skin(body, model), sticks))
        }
        #expect(least > 0.005, "\(least) m")
    }
}
