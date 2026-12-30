import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What their eyelids do to how they look, photographed. Where the points of them go is in `FigureTests`.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct EyelidTests {
    /// Somebody on their own in the morning, looked at from the front, with the sun in their face.
    private struct Portrait {
        static let across = 400
        let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let person: Person

        /// `high`: what the camera looks at, in metres above their feet. `wide`: how many metres there it takes in.
        @MainActor init(_ who: Person.Who, high: Float, wide: Float) throws {
            let atmosphere = Atmosphere(scene: scene, terrain: Ground.flat(), ground: SCNMaterial(), in: .module), away: Float = 1.5, hour = 0.3
            person = try #require(Person(who, in: .module))
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            let half: Float = atan(wide / 2 / away)
            eye.camera?.fieldOfView = CGFloat(half * 360 / Float.pi)
            eye.camera?.bloomIntensity = 0
            renderer.scene = scene
            renderer.pointOfView = eye
            [eye, person.node].forEach(scene.rootNode.addChildNode)
            atmosphere.dress(player: person.node)
            let feet = SIMD3<Float>(0, 50, 0), key = SkyState(timeOfDay: hour).key, way = atan2(key.x, key.z) + 0.1
            person.node.simdPosition = feet
            person.node.simdOrientation = simd_quatf(angle: way, axis: SIMD3(0, 1, 0))
            eye.simdPosition = feet + SIMD3(sin(way) * away, high, cos(way) * away)
            eye.simdLook(at: feet + SIMD3(0, high, 0))
            atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
            atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        }

        @MainActor func shut(_ part: Double) { person.node.childNodes.compactMap(\.morpher).forEach { $0.setWeight(CGFloat(part), forTargetAt: 0) } }

        /// How bright every dot of the picture is, line by line from the top.
        @MainActor func light() throws -> [Double] {
            let across = Self.across, size = CGSize(width: across, height: across)
            let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: across * across * 4)
            CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
            return (0..<across * across).map { Double(bytes[$0 * 4 + 1]) / 255 }
        }
    }

    /// How much light it is that two pictures are apart, for each of their dots.
    private func apart(_ one: [Double], _ other: [Double]) -> Double {
        var off = 0.0
        for (a, b) in zip(one, other) { off += abs(a - b) }
        return off / Double(one.count)
    }

    /// **Whoever shuts their eyes shuts nothing but their eyes.** What moves the lids also has a say in which way every point of the body faces. Once it
    /// said nothing about that, and whoever blinked for the first time was black from head to foot from then on.
    @Test(arguments: Person.Who.allCases) func whoeverBlinksIsAsLightAsBefore(who: Person.Who) throws {
        let portrait = try Portrait(who, high: 0.9, wide: 2.2), before = try portrait.light()
        portrait.shut(1)
        #expect(try apart(portrait.light(), before) < 0.002)
        portrait.shut(0)
        #expect(try apart(portrait.light(), before) < 0.0005)
    }

    /// **And what is over their eyes then is skin with the sun on it.** The lid of an open eye looks at the ground, and one that is shut looks where they look:
    /// lit as if it still looked down, there are two dark holes in their face. And nothing around their eyes has changed.
    @Test(arguments: Person.Who.allCases) func aShutEyeIsSkin(who: Person.Who) throws {
        let figure = try #require(Figure(named: "person-\(who.rawValue)", in: .module)), wide: Float = 0.2
        var high: Float = 0
        for lid in figure.other { high += figure.points[lid.point].y / Float(figure.other.count) }
        let portrait = try Portrait(who, high: high, wide: wide), across = Portrait.across, open = try portrait.light()
        portrait.shut(1)
        let shut = try portrait.light()
        var changed = 0, eyes = 0.0, lids = 0.0, left = across, right = 0, top = across, bottom = 0
        for y in 0..<across {
            for x in 0..<across {
                let at = y * across + x
                guard abs(shut[at] - open[at]) > 0.06 else { continue }
                changed += 1
                eyes += open[at]
                lids += shut[at]
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        #expect(changed > 1_000)
        let broad = Float(right - left) / Float(across) * wide, down = Float(bottom - top) / Float(across) * wide
        #expect(broad < 0.125 && down < 0.025, "\(broad) m wide and \(down) m high")
        #expect(lids / eyes > 0.95, "\(lids / eyes) as light as their open eyes")
    }
}
