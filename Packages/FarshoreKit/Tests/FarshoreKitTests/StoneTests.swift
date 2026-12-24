import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A hillside of bare rock, looked at from where the sun would be if it were a mirror.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct StoneTests {
    /// How bright a piece of it is, dot by dot, where 1 is as bright as the screen goes.
    /// The sun is ahead and the rock goes up on one side, as in a gully.
    private func rock(metresAboveTheSea high: Double, at hour: Double) throws -> [Double] {
        let sun = SkyState(timeOfDay: hour).key, aside = simd_normalize(SIMD2(-sun.z, sun.x)), steep: Float = 1.6
        let terrain = Ground.drawn(seaLevel: 40, like: IslandDefinition.farshore02.assetName) { x, z in
            let along = (x - 32) * Double(aside.x) + (z - 32) * Double(aside.y)
            return 40 + high + along * Double(steep)
        }
        let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let ground = IslandLook.groundMaterial(for: terrain, in: .module), atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
        scene.rootNode.addChildNode(TerrainNode(terrain: terrain, material: ground))
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.bloomIntensity = 0
        eye.camera?.fieldOfView = 20
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
        let out = simd_normalize(SIMD3(-aside.x * steep, 1, -aside.y * steep)), spot = SIMD3(32, Float(40 + high), 32)
        // Near enough to have none of the sea in between.
        eye.simdPosition = spot + (2 * simd_dot(out, sun) * out - sun) * 2
        eye.simdLook(at: spot)
        atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        let across = 100, image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .multisampling4X).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        return stride(from: 0, to: bytes.count, by: 4).map { Double(min(bytes[$0], bytes[$0 + 1], bytes[$0 + 2])) / 255 }
    }

    /// **Dry rock does not shine.** As smooth as its picture says it is, a quarter of what
    /// there was to see of it was plain white with the sun ahead, like plastic.
    @Test(arguments: [0.12, 0.28, 0.45]) func dryRockDoesNotShine(_ hour: Double) throws {
        let dots = try rock(metresAboveTheSea: 10, at: hour).sorted(), usual = dots[dots.count / 2], brightest = dots[dots.count * 99 / 100]
        #expect(usual > 0.3 && usual < 0.65, "\(usual)")
        #expect(brightest < 0.8, "\(brightest)")
    }

    /// Where the sea gets to it, it does. It is darker there, and still there is more light on it.
    @Test func wetRockShines() throws {
        func usual(_ high: Double) throws -> Double { let dots = try rock(metresAboveTheSea: high, at: 0.12).sorted(); return dots[dots.count / 2] }
        let (wet, dry) = (try usual(0.9), try usual(10))
        #expect(wet > dry, "\(wet) wet, \(dry) dry")
    }
}
