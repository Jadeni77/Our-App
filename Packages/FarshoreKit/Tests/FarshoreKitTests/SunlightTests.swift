import Metal
import SceneKit
import Testing
@testable import FarshoreKit

/// What the sun does to whoever is playing, photographed from where the camera hangs
/// for most of the game: behind them.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct SunlightTests {
    /// Somebody on their own under the sky, with the sun low and ahead of them, seen
    /// from behind.
    private struct Back {
        let scene = SCNScene(), eye = SCNNode()
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let person: Person, sun: SCNLight, away: Float
        /// How many dots there are to a side of the picture, and how many degrees it takes
        /// in: a dot is as fine as on a phone.
        static let across = 400, wide: Float = 14

        /// `turn`: how far to the side of them the sun is. `high`: what the camera looks
        /// at, in metres above their feet, and `above`: how much higher it hangs itself.
        /// `away`: how far behind them.
        @MainActor init(_ who: Person.Who, at hour: Double, turn: Float = 0, high: Float, above: Float, away: Float = 1.5) throws {
            let atmosphere = Atmosphere(scene: scene, terrain: Ground.flat(), ground: SCNMaterial(), in: .module)
            person = try #require(Person(who, in: .module))
            self.away = away
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            eye.camera?.fieldOfView = CGFloat(Self.wide)
            eye.camera?.bloomIntensity = 0
            renderer.scene = scene
            renderer.pointOfView = eye
            [eye, person.node].forEach(scene.rootNode.addChildNode)
            atmosphere.dress(player: person.node)

            let feet = SIMD3<Float>(0, 50, 0), key = SkyState(timeOfDay: hour).key
            let way = atan2(key.x, key.z) + turn, ahead = SIMD3(sin(way), 0, cos(way))
            person.node.simdPosition = feet
            person.node.simdOrientation = simd_quatf(angle: way, axis: SIMD3(0, 1, 0))
            let aim = feet + SIMD3(0, high, 0)
            eye.simdPosition = aim - ahead * away + SIMD3(0, above, 0)
            eye.simdLook(at: aim)
            atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
            atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))

            var suns: [SCNLight] = []
            scene.rootNode.enumerateHierarchy { node, _ in if let light = node.light, light.type == .directional { suns.append(light) } }
            sun = try #require(suns.first)
        }

        /// How wide that many dots are, where they stand.
        func metres(across dots: Int) -> Float { Float(dots) / Float(Self.across) * 2 * away * tan(Self.wide / 2 * .pi / 180) }

        /// How bright every dot of the picture is. `middle`: only that much of it, across
        /// and down, round the middle.
        @MainActor func light(middle: Double = 1) throws -> [Double] {
            let across = Self.across, size = CGSize(width: across, height: across), out = Int(Double(across) * (1 - middle) / 2)
            let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: across * across * 4)
            CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
            let seen = out..<(across - out)
            return seen.flatMap { y in seen.map { x in Double(bytes[(y * across + x) * 4 + 1]) / 255 } }
        }
    }

    /// **The sun does not come through anybody.** A shadow with a soft edge has holes in
    /// it where a surface is edge-on, and there the hem of a hood was a bright line
    /// across a dark back, for as long as they walked towards the sun. From close by and
    /// from where the camera usually is, looking up, and from the shoulders down: those
    /// have the sun on them, and should.
    @Test(arguments: Person.Who.allCases, [0.10, 0.62, 0.655]) func noSunComesThroughABack(_ who: Person.Who, _ hour: Double) throws {
        for (away, above, high) in [(1.5, -0.3, 1.26), (4.2, -0.84, 0.88)] as [(Float, Float, Float)] {
            let back = try Back(who, at: hour, high: high, above: above, away: away), lit = try back.light()
            back.sun.intensity = 0
            let more = zip(lit, try back.light()).map { $0 - $1 }.max() ?? 1
            #expect(more < 0.2, "\(more), \(away) m away")
        }
    }

    /// **The top of a hem is not a row of sparks.** From above, the sun does get to it. But
    /// it is a fold narrower than a dot of the picture, so one dot was all sun, the next
    /// had none, and they changed places as she walked.
    @Test(arguments: [0.10, 0.62, 0.655]) func aHemIsNotARowOfSparks(_ hour: Double) throws {
        let back = try Back(.woman, at: hour, high: 1.42, above: 1.2, away: 4.2), lit = try back.light()
        back.sun.intensity = 0
        let unlit = try back.light(), across = Back.across

        // Behind her neck and to the right of it. Above that is the front of her collar.
        var brightest = 0.0, dots = 0
        for y in 0..<across where (-0.04...0.03).contains(back.metres(across: across / 2 - y)) {
            for x in 0..<across where (-0.01...0.09).contains(back.metres(across: x - across / 2)) {
                brightest = max(brightest, lit[y * across + x] - unlit[y * across + x])
                dots += 1
            }
        }
        #expect(dots > 800 && brightest < 0.15, "\(brightest)")
    }

    /// **A shoulder is bright to its very edge.** The top of one is as edge-on as a hem
    /// is, but it faces the sky, and there the sun belongs. When it was told to do without
    /// as well, a dark line ran along both of his, outside a bright one.
    @Test(arguments: [0.10, 0.62, 0.655], [SIMD2<Float>(1.5, 0.35), SIMD2(4.2, 0.5)]) func theSunReachesTheEdgeOfAShoulder(_ hour: Double, _ eye: SIMD2<Float>) throws {
        let back = try Back(.man, at: hour, high: 1.42, above: eye.y, away: eye.x), lit = try back.light()
        back.sun.intensity = 0
        let unlit = try back.light(), across = Back.across
        back.person.node.isHidden = true
        let nobody = try back.light()

        // Down every column of the picture that has a shoulder in it, from the sky: how
        // much sun there is on the very first of him.
        var columns = 0, bright = 0
        for x in 0..<across where (0.10...0.20).contains(back.metres(across: abs(x - across / 2))) {
            func sun(_ y: Int) -> Double { lit[y * across + x] - unlit[y * across + x] }
            var top = 0
            while top < across - 2, abs(unlit[top * across + x] - nobody[top * across + x]) <= 0.05 { top += 1 }
            guard top < across - 2 else { continue }
            columns += 1
            if max(sun(top + 1), sun(top + 2)) > 0.1 { bright += 1 }
        }
        #expect(columns > 60 && Double(bright) > Double(columns) * 0.9, "\(bright) of \(columns) columns")
    }

    /// **Hair has a bright rim** with the sun ahead of it, which is what hair does. When it
    /// was told to do without, as a hem is, a head had a dark line round it.
    @Test(arguments: [0.10, 0.62]) func theSunIsOnTheRimOfAHead(_ hour: Double) throws {
        let head = try Back(.woman, at: hour, high: 1.70, above: 0.1), lit = try head.light()
        head.sun.intensity = 0
        let bright = zip(lit, try head.light()).filter { $0 - $1 > 0.2 }.count
        #expect(bright > 550, "\(bright) dots")
    }

    /// **Dark hair stays dark.** From as low as a morning or an evening sun, even the most
    /// matte of surfaces throws the light back, and as bright as it came: with it ahead of
    /// him he had a grey cap on, with a notched edge where the strips of his hair end.
    @Test(arguments: [0.10, 0.62, 0.655]) func aLowSunDoesNotTurnHisHairGrey(_ hour: Double) throws {
        let crown = try Back(.man, at: hour, high: 1.76, above: 0.4).light(middle: 0.3).sorted()
        #expect(crown[crown.count * 9 / 10] < 0.35, "\(crown[crown.count * 9 / 10])")
    }

    /// **You cannot see what hair is made of.** It stands up in strips, which used to be
    /// lit as strips: they shone, and threw shadows on one another, and he had a grid of
    /// white stripes over his head. A grid is hard edges, so those are what is counted.
    @Test(arguments: [0.10, 0.36, 0.62], [0, 0.6]) func hairDoesNotLookLikeStrips(_ hour: Double, _ turn: Float) throws {
        let hair = try Back(.man, at: hour, turn: turn, high: 1.76, above: 0.4).light(middle: 0.2), across = 80, apart = 3
        #expect(hair.count == across * across)
        let within = 0..<(across - apart)
        let steps = within.flatMap { y in
            within.map { x in
                let here = hair[y * across + x]
                return max(abs(here - hair[y * across + x + apart]), abs(here - hair[(y + apart) * across + x]))
            }
        }
        let hard = Double(steps.filter { $0 > 0.09 }.count) / Double(steps.count)
        #expect(hard < 0.12, "\(hard)")
    }
}
