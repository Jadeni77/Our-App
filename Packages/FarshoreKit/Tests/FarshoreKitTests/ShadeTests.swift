import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The shadow that a crab brings along, because the sun's own do not begin until half a metre from what casts them.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct ShadeTests {
    /// How many dots each way, and how many metres that is from the middle to the edge.
    private static let across = 160, wide = 0.8

    /// Level sand from straight above, east to the right and south down: how bright every dot is, row by row from the top, as light and not as the screen has it.
    private func light(at hour: Double, with things: [SCNNode], shade: SCNMaterial? = nil, on terrain: Terrain = level) throws -> [Double] {
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode()
        let ground = IslandLook.groundMaterial(for: terrain, in: .module), atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
        if let shade { atmosphere.shade(shade) }
        // An eye without the film of the game's camera, which makes less of whatever is bright.
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Self.wide
        eye.camera = camera
        eye.simdPosition = Self.middle + SIMD3(0, 20, 0)
        eye.simdEulerAngles.x = -.pi / 2
        for node in things + [TerrainNode(terrain: terrain, material: ground), eye] { scene.rootNode.addChildNode(node) }
        renderer.scene = scene
        renderer.pointOfView = eye
        atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        let size = Self.across
        // Nothing of one picture is there any more when the next is taken.
        return try autoreleasepool {
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: size * size * 4)
            CGContext(data: &bytes, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return stride(from: 0, to: bytes.count, by: 4).map { i in (0..<3).map { pow(Double(bytes[i + $0]) / 255, 2.2) }.reduce(0, +) / 3 }
        }
    }
    /// On wet sand, right over the sea.
    private static let middle = SIMD3<Float>(32.3, 0.15, 31.6), level = Ground.flat(at: Double(middle.y))

    /// What share of the light the shadow takes away, dot by dot, and where that is: metres to the east and to the south of the middle.
    /// - Parameter turned: which way the crab looks.
    private func shadow(at hour: Double, turned: Float = 0, on terrain: Terrain = level) throws -> [(at: SIMD2<Double>, dark: Double)] {
        let paint = Shade.material(), sheet = SCNNode(geometry: Shade.sheet(paint))
        sheet.simdPosition = Self.middle
        sheet.simdOrientation = simd_quatf(angle: turned, axis: SIMD3(0, 1, 0))
        let without = try light(at: hour, with: [], on: terrain), with = try light(at: hour, with: [sheet], shade: paint, on: terrain)
        return zip(without, with).enumerated().map { i, dots in
            let x = Double(i % Self.across) + 0.5, y = Double(i / Self.across) + 0.5, half = Double(Self.across) / 2
            return (SIMD2(x / half - 1, y / half - 1) * Self.wide, 1 - dots.1 / max(dots.0, 1e-6))
        }
    }

    /// How dark it is there on average, for two centimetres each way.
    private func dark(_ dots: [(at: SIMD2<Double>, dark: Double)], at place: SIMD2<Double>) -> Double {
        let near = dots.filter { abs($0.at.x - place.x) < 0.02 && abs($0.at.y - place.y) < 0.02 }.map(\.dark)
        return near.reduce(0, +) / Double(max(near.count, 1))
    }
    /// The way that shadows fall, on the ground.
    private func away(_ sun: SIMD3<Float>) -> SIMD2<Double> { -simd_normalize(SIMD2(Double(sun.x), Double(sun.z))) }

    /// **It falls away from the sun**, or from the moon, whichever way the crab looks, and the lower that is, the farther.
    @Test func itFallsAwayFromTheSun() throws {
        var far: [Double] = []
        // Early in the morning, at noon, late in the afternoon and with the moon up.
        for (n, hour) in [0.05, 0.12, 0.3, 0.6, 0.86].enumerated() {
            let dots = try shadow(at: hour, turned: Float(n) * 1.1), all = dots.reduce(0) { $0 + $1.dark }
            let middle = dots.reduce(SIMD2<Double>.zero) { $0 + $1.at * ($1.dark / all) }, away = away(SkyState(timeOfDay: hour).key)
            far.append(simd_dot(middle, away))
            #expect(abs(simd_dot(middle, SIMD2(-away.y, away.x))) < 0.01, "at \(hour) it falls to \(middle)")
        }
        #expect(far[0] > far[1] + 0.02 && far[1] > far[2] + 0.02 && far[2] > 0.01, "\(far) m")
        #expect(far[3] > far[2] + 0.02 && far[4] > 0.01, "\(far) m")
    }

    /// **It is as dark as the shadow of anything else** is at that hour.
    @Test func itIsAsDarkAsAnyOther() throws {
        let hour = 0.05, state = SkyState(timeOfDay: hour), away = away(state.key), box = SCNNode(geometry: SCNBox(width: 2.4, height: 2.4, length: 2.4, chamferRadius: 0))
        // In front of the sun, and beside the picture.
        box.simdPosition = Self.middle + state.key * 5
        let without = try light(at: hour, with: []), under = try light(at: hour, with: [box])
        let other = 1 - under.reduce(0, +) / without.reduce(0, +)
        #expect(other > 0.2, "the box throws no shadow here: \(other)")
        // As far off as the shadow of its shell falls, where it has as much of the sky as anybody.
        let own = try dark(shadow(at: hour), at: away * 0.34)
        #expect(abs(own - other) < 0.03, "\(own), and others \(other)")
    }

    /// Its legs let some of the light through: on either side of the shadow of its shell there is a lighter one.
    @Test func itsLegsHaveOneAsWell() throws {
        let hour = 0.3, dots = try shadow(at: hour), key = SkyState(timeOfDay: hour).key
        // Where the middle of its shell throws its own.
        let there = away(key) * 0.066 * Double(simd_length(SIMD2(key.x, key.z)) / key.y)
        let middle = dark(dots, at: there), beside = (dark(dots, at: there + SIMD2(0.13, 0)) + dark(dots, at: there - SIMD2(0.13, 0))) / 2
        #expect(middle > 0.7 && (0.18...0.5).contains(beside), "\(middle) in the middle, and \(beside) beside that")
    }

    /// The sand is never quite level, and does not come through it.
    @Test func theSandDoesNotComeThroughIt() throws {
        // Every other metre it is some millimetres higher, and lower in between.
        let uneven = Ground.drawn(seaLevel: 0) { x, z in Double(Self.middle.y) + (Int(x + z) % 2 == 0 ? 0.008 : -0.004) }
        let all = try [Self.level, uneven].map { try shadow(at: 0.3, on: $0).reduce(0) { $0 + $1.dark } }
        #expect(abs(all[1] / all[0] - 1) < 0.1, "\(all)")
    }

    /// Without a sun and a moon it is a soft dark spot right under it, because there it has little of the sky.
    @Test func withoutASunItIsUnderIt() throws {
        let hour = 0.752, dots = try shadow(at: hour), all = dots.reduce(0) { $0 + $1.dark }
        #expect(SkyState(timeOfDay: hour).sunshine < 0.01)
        #expect(simd_length(dots.reduce(SIMD2<Double>.zero) { $0 + $1.at * ($1.dark / all) }) < 0.01)
        let middle = dark(dots, at: .zero), beside = dark(dots, at: SIMD2(0.12, 0)), off = dark(dots, at: SIMD2(0, 0.35))
        #expect(middle > 0.7 && beside < middle - 0.1 && beside > 0.2 && off < 0.03, "\(middle), \(beside) and \(off)")
    }

    /// **Nobody sees what it is painted on**: there is nothing left of it where that ends, however low the sun is.
    @Test func itHasNoEdge() throws {
        for hour in [0.03, 0.05, 0.3, 0.69, 0.752, 0.80] {
            let edge = try shadow(at: hour).filter { max(abs($0.at.x), abs($0.at.y)) > 0.57 }
            let most = edge.max { $0.dark < $1.dark }
            #expect((most?.dark ?? 1) < 0.02, "at \(hour): \(String(describing: most))")
        }
    }
}
