import Foundation
import Metal
import OSLog
import SceneKit
import Testing
import UIKit
@testable import FarshoreKit

/// **Every shader, compiled, by the thing that compiles them.**
///
/// A shader SceneKit cannot compile is not an error anywhere. What it was for is
/// drawn plain, or not at all, and a line goes into the system log that nobody
/// reads. So this draws the whole island, dressed, the way the app does, and
/// then reads the log.
@MainActor
@Suite(.serialized, .fewAtATime, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct IslandRenderTests {
    /// A picture, in a few numbers.
    private struct Seen {
        let brightness: Double
        let spread: Double
        let magenta: Int

        init(_ image: UIImage) throws {
            let cg = try #require(image.cgImage), width = 160, height = 90
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let space = CGColorSpaceCreateDeviceRGB()
            pixels.withUnsafeMutableBytes { raw in
                CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            var values: [Double] = [], pink = 0
            for i in stride(from: 0, to: pixels.count, by: 4) {
                let (r, g, b) = (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
                values.append((r + g + b) / 765)
                if r > 220, b > 220, g < 60 { pink += 1 }
            }
            let mean = values.reduce(0, +) / Double(values.count)
            brightness = mean
            spread = (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
            magenta = pink
        }
    }

    @Test func theIslandIsDrawnByDayAndByNightAndNoShaderFails() throws {
        let began = Date()
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let engine = IslandEngine(terrain: terrain, store: nil, worldID: nil)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = engine.scene
        renderer.pointOfView = engine.camera

        var time: TimeInterval = 100
        // Past the frames that look all round before anybody is watching.
        for _ in 0...IslandEngine.framesUnseen {
            time += 1.0 / 30
            engine.renderer(renderer, updateAtTime: time)
        }
        func picture(at hour: Double) throws -> Seen {
            engine.wake(now: Date().addingTimeInterval(-hour * SessionClock.dayLength), heading: terrain.definition.outlook)
            for _ in 0..<3 {
                time += 1.0 / 30
                engine.renderer(renderer, updateAtTime: time)
            }
            return try Seen(renderer.snapshot(atTime: time, with: CGSize(width: 640, height: 360), antialiasingMode: .none))
        }
        let noon = try picture(at: 0.36), midnight = try picture(at: 0.86)

        // And everything that is only there some of the time, at once: about to
        // go out, on a night cold enough to see your breath, beside something to
        // eat.
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 2_200, isNight: false, now: Date())
        #expect(!engine.driver.state.isDead && NeedSignalRules.sight(engine.driver.state).swimming > 0)
        for kind in [ForagePoint.Kind.berries, .spring] {
            let thing = try #require(engine.forage.first { $0.kind == kind })
            engine.player.place(x: thing.x, z: thing.z - 1.9, facing: 0, on: terrain)
            engine.write { $0.held = .buildFire; $0.heading = 0; $0.pitch = 0.5 }
            for _ in 0..<12 {
                time += 0.1
                engine.renderer(renderer, updateAtTime: time)
            }
            _ = try Seen(renderer.snapshot(atTime: time, with: CGSize(width: 640, height: 360), antialiasingMode: .none))
        }

        #expect(noon.brightness > 0.3)
        #expect(noon.spread > 0.08, "one flat colour is not a picture of an island")
        #expect(midnight.brightness < noon.brightness * 0.6)
        #expect(midnight.brightness > 0.015, "night is dark, and never black")
        #expect(noon.magenta + midnight.magenta == 0, "the colour SceneKit draws what it could not compile")

        let log = try OSLogStore(scope: .currentProcessIdentifier)
        // It gives back what was there before that as well, and that is about what other tests have drawn.
        let complaints = try log.getEntries(at: log.position(date: began), matching: NSPredicate(format: "subsystem == 'com.apple.scenekit'"))
            .filter { $0.date >= began }.compactMap { ($0 as? OSLogEntryLog)?.composedMessage }
            .filter { message in ["compil", "shader", "missing value"].contains { message.localizedCaseInsensitiveContains($0) } }
        #expect(complaints.isEmpty, "\(complaints.prefix(3).joined(separator: "\n"))")

        // Shadows that come and go as you walk: see `SCNGeometry.toItself`.
        // What is drawn in its place from farther off casts one as well.
        let casting = engine.scene.rootNode.childNodes { node, _ in node.castsShadow && node.geometry != nil }.compactMap(\.geometry)
            .flatMap { [$0] + ($0.levelsOfDetail ?? []).compactMap(\.geometry) }
        #expect(casting.count > 40)
        #expect(Set(casting.map(ObjectIdentifier.init)).count == casting.count, "two things share a shape, and both cast a shadow")
    }

    /// Three fires are three rings of stones, and each casts its own shadow.
    /// The island above has only the one, and nobody for it to share with.
    @Test func noTwoFiresShareAStone() throws {
        let fires = PlacementNodes(on: Ground.flat(), kit: FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module))))
        fires.reconcile((0..<3).map { (id: UUID(), kind: .campfire, x: 20 + Double($0) * 5, z: 20) })
        let casting = fires.childNodes { node, _ in node.castsShadow && node.geometry != nil }.compactMap(\.geometry)
        #expect(casting.count == 6, "stones and wood, three times")
        #expect(Set(casting.map(ObjectIdentifier.init)).count == casting.count)
    }

    /// Firewood is put together here and not in a modelling program, where a side
    /// that faces the wrong way would have been seen at once.
    @Test(arguments: [Float(1.7), 2.9, 3.5]) func aLogHasNoSideFacingIn(_ arc: Float) {
        let log = FireKit.split(arc: arc, turned: 1.3)
        #expect(log.points.count == log.normals.count && log.points.count == log.uvs.count && log.points.count == log.extras.count)
        for side in stride(from: 0, to: log.indices.count, by: 3) {
            let (a, b, c) = (Int(log.indices[side]), Int(log.indices[side + 1]), Int(log.indices[side + 2]))
            let faces = simd_cross(log.points[b] - log.points[a], log.points[c] - log.points[a])
            #expect(simd_dot(faces, log.normals[a] + log.normals[b] + log.normals[c]) > 0, "side \(side / 3)")
        }
    }

    /// Nothing burns on the wrong side of the stones, or stands out of the top.
    @Test func theWoodIsInsideTheRing() throws {
        let kit = FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module)))
        let wood = try #require(kit.logs).boundingBox
        #expect(max(-wood.min.x, wood.max.x, -wood.min.z, wood.max.z) < 0.56)
        #expect(wood.max.y > 0.4 && wood.max.y < 0.64)
    }

    /// A bump in a normal map is lit on the side the light is, and so is a
    /// person's nose. Metal counts pixels down the screen, and a shader that
    /// forgets it turns every face inside out — which still looks like a face.
    @Test(arguments: [(SIMD2<Double>(0.6, 0), SCNVector3(1, 0, 1)), (SIMD2(0, 0.6), SCNVector3(0, 1, 1))])
    func aBumpIsNotADent(lean: SIMD2<Double>, light: SCNVector3) throws {
        func picture(from side: SCNVector3) throws -> Double {
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.shaderModifiers = [.geometry: Shaders.personShape, .surface: Shaders.person]
            func flat(_ r: Double, _ g: Double, _ b: Double) throws -> SCNMaterialProperty {
                let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
                let texture = try #require(Textures.device?.makeTexture(descriptor: shape))
                texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [r, g, b, 1].map { UInt8(($0 * 255).rounded()) }, bytesPerRow: 4)
                return Textures.property(texture)
            }
            material.setValue(try flat(0.5, 0.5, 0.5), forKey: "personColor")
            material.setValue(try flat(0.5 + lean.x / 2, 0.5 + lean.y / 2, 0.9), forKey: "personShape")
            material.setValue(NSValue(scnVector4: SCNVector4(0, -1000, 0, 0)), forKey: "personLook")
            let wall = SCNPlane(width: 2, height: 2)
            wall.materials = [material]
            let scene = SCNScene(), eye = SCNNode(), lamp = SCNNode()
            scene.rootNode.addChildNode(SCNNode(geometry: wall))
            eye.camera = SCNCamera()
            eye.position = SCNVector3(0, 0, 1.5)
            lamp.light = SCNLight()
            lamp.light?.type = .directional
            lamp.position = side
            lamp.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(eye)
            scene.rootNode.addChildNode(lamp)
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = scene
            renderer.pointOfView = eye
            return try Seen(renderer.snapshot(atTime: 0, with: CGSize(width: 64, height: 36), antialiasingMode: .none)).brightness
        }
        let near = try picture(from: light), far = try picture(from: SCNVector3(-light.x, -light.y, light.z))
        #expect(near > far + 0.1, "\(near) with the light, \(far) against it")
    }
}
