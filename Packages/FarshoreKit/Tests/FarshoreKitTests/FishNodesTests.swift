import Foundation
import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The fish as they are to be seen, without an island round them. What they do is tested in `ShoalsTests`, and whether that is to be seen on the island in
/// `IslandFishTests`.
@MainActor
struct FishNodesTests {
    private func nodes() throws -> FishNodes { try #require(FishNodes(in: .module)) }
    private func given(_ paint: SCNMaterial, _ key: String) throws -> SIMD4<Float> { SIMD4<Float>(try #require(paint.value(forKey: key) as? NSValue).scnVector4Value) }

    /// **Each of them is where it swims**, looks the way that it swims, and is bent as it is. Whichever somebody has, and those that are too far off, are not to
    /// be seen.
    @Test func eachOfThemIsWhereItSwims() throws {
        let nodes = try nodes()
        let all = [Fish(id: 0, place: SIMD2(90, 20), under: 0.4, heading: 0),
                   Fish(id: 3, place: SIMD2(10, 20), under: 0.4, heading: 0.7, bend: 0.5, sweep: 0.03, beat: 2),
                   Fish(id: 4, place: SIMD2(11, 20), under: 0.4, heading: 0, doing: .isGone),
                   Fish(id: 9, place: SIMD2(12, 18), under: -0.3, heading: -2, pitch: 0.6, bend: -1, sweep: 0.01, beat: 5, doing: .leaps(0.5, fast: 3))]
        nodes.show(all, eye: SIMD3(11, 14, 16)) { (12 + $0.x * 0.01, 1.1) }
        let seen = nodes.bodies.filter { !$0.node.isHidden }
        try #require(seen.count == 2)
        for (body, fish) in zip(seen, [all[1], all[3]]) {
            let lie = body.node.simdWorldTransform, out = Float(cos(fish.pitch))
            let front = SIMD3(Float(sin(fish.heading)) * out, Float(sin(fish.pitch)), Float(cos(fish.heading)) * out)
            #expect(simd_distance(simd_make_float3(lie.columns.3), SIMD3(Float(fish.place.x), Float(12 + fish.place.x * 0.01 - fish.under), Float(fish.place.y))) < 1e-4)
            #expect(simd_distance(simd_make_float3(lie.columns.2), front) < 1e-5 && lie.columns.1.y > 0.8, "\(lie)")
            let bent = try given(body.paint, "fishBend")
            #expect(simd_distance(bent, SIMD4(Float(fish.sweep), Float(fish.beat), Float(fish.bend), 0)) < 1e-5, "\(bent)")
            // It is as dark in the sea as the sea there has it.
            let (again, around) = (try given(body.dark, "fishBend"), try given(body.dark, "fishIn"))
            #expect(again == bent && simd_distance(SIMD2(around.x, around.y), SIMD2(Float(12 + fish.place.x * 0.01), 1.1)) < 1e-5, "\(again), \(around)")
        }
        // And one after the other they are gone.
        nodes.show([], eye: SIMD3(11, 14, 16)) { _ in (12, 1) }
        #expect(nodes.bodies.filter { !$0.node.isHidden }.isEmpty)
    }

    /// From farther off it has fewer corners. Every one of them is bent by itself, so none of them shares anything with another one.
    @Test func eachOfThemIsItsOwn() throws {
        let nodes = try nodes(), fish = Fish(id: 0, place: .zero, under: 0.4, heading: 0)
        func corners(from away: Float) throws -> Int {
            nodes.show([fish], eye: SIMD3(0, 12, away)) { _ in (12, 1) }
            let body = try #require(nodes.bodies.first { !$0.node.isHidden }), shown = body.node.childNodes.filter { !$0.isHidden }
            return try #require(shown.first?.geometry, "there are \(shown.count)").elements.reduce(0) { $0 + $1.primitiveCount } * (shown.count == 1 ? 1 : 0)
        }
        let (near, far) = (try corners(from: 3), try corners(from: 30))
        #expect(near > 600 && far > 100 && far < near / 2, "\(near) and \(far)")
        let shapes = nodes.bodies.flatMap { [$0.near, $0.far] }.compactMap(\.geometry), paints = nodes.bodies.map(\.paint)
        #expect(nodes.bodies.count == FishNodes.most && Set(shapes.map(ObjectIdentifier.init)).count == 2 * FishNodes.most && Set(paints.map(ObjectIdentifier.init)).count == FishNodes.most)
        #expect(zip(nodes.bodies, paints).allSatisfy { body, paint in [body.near, body.far].allSatisfy { $0.geometry?.materials == [paint] } })
        // Over the sand it has a shadow, and only one.
        #expect(nodes.bodies.allSatisfy { $0.near.castsShadow && $0.far.castsShadow })
        let again = nodes.bodies.flatMap { [$0.near, $0.far] }.flatMap(\.childNodes)
        #expect(again.count == 2 * FishNodes.most && again.allSatisfy { !$0.castsShadow && $0.renderingOrder > 50 })
    }

    /// Wherever somebody is, there are bodies for all that are near them, and for the one that only comes by.
    @Test func thereIsABodyForEveryOneOfThem() {
        let homes = IslandDefinition.farshore02.shoals
        var most = 0
        for x in stride(from: 0.0, to: 512, by: 2) {
            for z in stride(from: 0.0, to: 512, by: 2) { most = max(most, homes.filter { simd_distance($0, SIMD2(x, z)) < FishRules.seen }.count) }
        }
        #expect(most > 1 && most * FishRules.school + 1 <= FishNodes.most, "\(most) schools")
    }

    /// From straight above: how far to its left it is there, in metres, so many metres in front of its middle.
    private func back(_ fish: Fish, at places: [Double]) throws -> [Double] {
        let nodes = try nodes(), scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode(), across = 300, wide = 0.6
        nodes.show([fish], eye: SIMD3(0, 13, 0)) { _ in (12, 1) }
        let body = try #require(nodes.bodies.first { !$0.node.isHidden }), white = SCNMaterial()
        white.lightingModel = .constant
        white.emission.contents = CGColor(gray: 1, alpha: 1)
        white.shaderModifiers = [.geometry: Shaders.fishShape]
        white.setValue(body.paint.value(forKey: "fishBend"), forKey: "fishBend")
        for part in [body.near, body.far] { part.geometry?.materials = [white] }
        scene.background.contents = CGColor(gray: 0, alpha: 1)
        eye.camera = SCNCamera()
        (eye.camera!.usesOrthographicProjection, eye.camera!.orthographicScale) = (true, wide / 2)
        // Its head is up in the picture then, and its left is on the left.
        eye.simdTransform = simd_float4x4(columns: (SIMD4(-1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 20, 0, 1)))
        for node in [eye, nodes.root] { scene.rootNode.addChildNode(node) }
        (renderer.scene, renderer.pointOfView) = (scene, eye)
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        return try places.map { place in
            let row = Int((0.5 - place / wide) * Double(across)), dots = (0..<across).filter { bytes[(row * across + $0) * 4] > 127 }
            try #require(!dots.isEmpty, "there is nothing of it \(place) m in front of its middle")
            return (Double(across) / 2 - (Double(dots.reduce(0, +)) / Double(dots.count) + 0.5)) / Double(across) * wide
        }
    }

    /// **Its tail goes to and fro and its head hardly**, and when it turns both of its ends are on the side that it turns to.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with")) func itIsBentAsItSwims() throws {
        func fish(_ bend: Double, _ sweep: Double, _ beat: Double) -> Fish { Fish(id: 0, place: .zero, under: 0, heading: 0, bend: bend, sweep: sweep, beat: beat) }
        // Where its tail begins, its middle, and right behind its mouth. Farther back it is so thin that there is nothing to be seen of it from above.
        let places = [-0.18, 0, 0.17], still = try back(fish(0, 0, 0), at: places)
        #expect(still.allSatisfy { abs($0) < 0.004 }, "\(still)")
        var (least, most) = ([0.0, 0, 0], [0.0, 0, 0])
        for n in 0..<8 {
            let back = try back(fish(0, 0.04, Double(n) * .pi / 4), at: places)
            for k in 0..<3 { (least[k], most[k]) = (min(least[k], back[k]), max(most[k], back[k])) }
        }
        #expect(least[0] < -0.022 && least[0] > -0.034 && most[0] > 0.022 && most[0] < 0.034, "\(least[0]) to \(most[0]) m")
        #expect(most[2] - least[2] < 0.014, "\(least[2]) to \(most[2]) m")
        for side in [1.0, -1] {
            let back = try back(fish(1.2 * side, 0, 0), at: places).map { $0 * side }
            #expect(back[0] > 0.03 && abs(back[1]) < 0.004 && back[2] > 0.025, "\(back)")
        }
    }
}
