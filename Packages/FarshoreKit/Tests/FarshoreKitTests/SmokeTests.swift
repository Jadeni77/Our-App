import Metal
import SceneKit
import Testing
@testable import FarshoreKit

/// The smoke of a camp, which is how it is found from the other side of the island.
/// Photographed in front of nothing at all, where there is no sky to lose it in.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct SmokeTests {
    private let kit: FireKit

    init() throws { kit = FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module))) }

    /// How thick it is, dot by dot. `middle` is what the picture is of, in metres from
    /// the foot of the fire, and `tall` how much there is of it.
    private func photograph(_ smoke: SCNGeometry, after seconds: Double = 0, middle: SIMD2<Float>, tall: Double, across: Int) throws -> [Double] {
        let scene = SCNScene(), cards = SCNNode(geometry: smoke), eye = SCNNode(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        // They are put where they belong as they are drawn, and SceneKit does not know.
        cards.boundingBox = (SCNVector3(-20, -20, -20), SCNVector3(20, 20, 20))
        eye.camera = SCNCamera()
        eye.camera?.usesOrthographicProjection = true
        eye.camera?.orthographicScale = tall / 2
        eye.simdPosition = SIMD3(middle, 12)
        scene.background.contents = UIColor.black
        [cards, eye].forEach(scene.rootNode.addChildNode)
        renderer.scene = scene
        renderer.pointOfView = eye
        kit.apply(seconds: seconds, eye: eye.simdPosition, sky: SkyState(timeOfDay: 0.36))
        let size = CGSize(width: across, height: across), image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
        return stride(from: 0, to: bytes.count, by: 4).map { pow(Double(bytes[$0 + 1]) / 255, 2.2) }
    }

    /// **A puff has no edge.** Each is a square card, and where a wisp of it reached the
    /// side of that it was cut off: straight lines across the sky.
    @Test(arguments: Array(stride(from: Float(0.05), to: 1, by: 0.1))) func noPuffIsCutOff(_ own: Float) throws {
        let corners: [SIMD2<Float>] = [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
        let puff = SCNGeometry(sources: [.points(corners.map { SIMD3($0, 0) }), .normals(corners.map { _ in SIMD3(0.4, own, 0.5) }), .uvs(corners)],
                               elements: [SCNGeometryElement(indices: [UInt16(0), 1, 2, 0, 2, 3], primitiveType: .triangles)])
        puff.materials = kit.smoke.materials
        let across = 200, smoke = try photograph(puff, middle: SIMD2(1.3, 8.5), tall: 4.8, across: across), thickest = smoke.max() ?? 0
        var hardest = 0.0
        for row in 0..<(across - 1) {
            for dot in (row * across)..<((row + 1) * across - 1) {
                hardest = max(hardest, abs(smoke[dot] - smoke[dot + 1]), abs(smoke[dot] - smoke[dot + across]))
            }
        }
        #expect(thickest > 0.02, "or there is none to look at: \(thickest)")
        #expect(hardest < thickest * 0.15, "\(hardest) of \(thickest)")
    }

    /// **It goes up in one piece.** Seen from far away it was a string of balls, with sky
    /// in between where they were still small.
    @Test(arguments: [0, 0.7, 1.9, 3.1, 40.3]) func smokeIsOneColumn(_ seconds: Double) throws {
        let across = 160, tall = 16.0, smoke = try photograph(kit.smoke, after: seconds, middle: SIMD2(2, 8), tall: tall, across: across)
        // From where it has come up out of the flames to where it begins to come apart.
        var column: [Double] = []
        for row in 0..<across {
            let high = tall * (1 - (Double(row) + 0.5) / Double(across))
            if (2.5...9).contains(high) { column.append(smoke[(row * across)..<((row + 1) * across)].max() ?? 0) }
        }
        let usual = column.sorted()[column.count / 2], thinnest = column.min() ?? 0
        #expect(usual > 0.02, "or there is none to look at: \(usual)")
        #expect(thinnest > usual * 0.5, "\(thinnest), and \(usual) is usual")
    }
}
