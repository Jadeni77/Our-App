import Metal
import SceneKit
import Testing
@testable import FarshoreKit

/// What the sun does to whoever is playing, photographed from where the camera hangs
/// for most of the game: behind them.
@MainActor
@Suite(.serialized, .fewAtATime, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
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

    /// The whole island, through its own camera.
    @MainActor private final class Outside {
        let terrain: Terrain, island: IslandEngine, sun: SCNLight
        /// How many dots the picture has across and down.
        let across: Int, down: Int
        private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        private var time: TimeInterval = 100
        /// What time it is. It stays that: a slow machine must not move the sun.
        private let now = Date()

        /// With as many dots as on a phone, or only a part of them.
        init(_ who: Person.Who = .woman, part: Int = 1) throws {
            (across, down) = (2622 / part, 1206 / part)
            terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
            island = IslandEngine(terrain: terrain, store: nil, worldID: nil, who: who)
            island.wallClock = { [now] in now }
            sun = try #require(island.scene.rootNode.childNodes { node, _ in node.light?.type == .directional }.first?.light)
            renderer.scene = island.scene
            renderer.pointOfView = island.camera
            run(frames: IslandEngine.framesUnseen + 1)
        }

        private func run(frames: Int) {
            for _ in 0..<frames {
                time += 1.0 / 30
                island.renderer(renderer, updateAtTime: time)
            }
        }

        /// Puts them there at that hour, with the camera that far behind them.
        func stand(x: Double, z: Double, facing way: Double, at hour: Double, pitch: Double, from away: Double = FollowCamera.distance) {
            // In this order: whoever wakes does so beside the fire.
            island.wake(now: now.addingTimeInterval(-hour * SessionClock.dayLength), heading: way)
            island.player.place(x: x, z: z, facing: way, on: terrain)
            island.camera.distance = away
            island.write { $0.heading = way; $0.pitch = pitch }
            run(frames: 40)
        }

        /// How bright every dot of the picture is.
        func light() throws -> [Double] {
            let size = CGSize(width: across, height: down)
            let image = try #require(renderer.snapshot(atTime: time, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: across * down * 4)
            CGContext(data: &bytes, width: across, height: down, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
            return (0..<across * down).map { Double(bytes[$0 * 4 + 1]) / 255 }
        }
    }

    /// **A shadow begins at the heels.** SceneKit draws the sun's shadows in zones, one
    /// behind the other, and in the nearest of them whatever is closer to its shadow than
    /// sixty centimetres throws only a part of it. That zone once reached past whoever is
    /// playing, and when the sun was low their shadow only began a foot's length behind
    /// their boots. On the whole island, because those centimetres come from its size:
    /// somebody on their own, with nothing round them, gets a perfect shadow either way.
    /// From where the camera usually hangs, and from close by, as when a rock pushes it in.
    @Test(arguments: Person.Who.allCases) func aShadowBeginsAtTheHeels(_ who: Person.Who) throws {
        let outside = try Outside(who), across = outside.across, down = outside.down, eye = outside.island.camera
        let body = try #require(outside.island.player.person?.node), lens = try #require(eye.camera)
        // On the beach and towards the sun, so that the shadow falls towards the camera.
        let hour = 0.655, key = SkyState(timeOfDay: hour).key, way = Double(atan2(key.x, key.z))
        for (away, pitch) in [(FollowCamera.distance, 0.3), (1.9, FollowCamera.pitchRange.upperBound)] {
            outside.stand(x: 210.5, z: 256, facing: way, at: hour, pitch: pitch, from: away)
            let seen = try outside.light(), bright = outside.sun.intensity
            body.isHidden = true
            let sunny = try outside.light()
            outside.sun.intensity = 0
            let dark = try outside.light()
            body.isHidden = false
            let there = zip(try outside.light(), dark).map { abs($0 - $1) > 0.03 }
            outside.sun.intensity = bright

            /// How far behind their feet the ground is that is seen in that row of the picture.
            let feet = outside.island.player.simdWorldPosition, ahead = SIMD3(Float(sin(way)), 0, Float(cos(way)))
            let half = tan(Float(lens.fieldOfView) / 2 * .pi / 180)
            func behind(_ row: Int) -> Float {
                let up = 1 - (2 * Float(row) + 1) / Float(down)
                let look = eye.simdWorldOrientation.act(SIMD3(0, up * half, -1))
                let spot = eye.simdWorldPosition + look * ((feet.y - eye.simdWorldPosition.y) / look.y)
                return -simd_dot(spot - feet, ahead)
            }

            // How much of the sunlight is gone: right behind the heels, and a little way off.
            var near: [Double] = [], far: [Double] = []
            for x in 0..<across {
                guard let heel = (0..<down).last(where: { there[$0 * across + x] }), (-0.1...0.25).contains(behind(heel)) else { continue }
                for y in heel + 1..<down {
                    let at = y * across + x, all = sunny[at] - dark[at]
                    guard all > 0.02 else { continue }
                    switch behind(y) - behind(heel) {
                    case 0.01..<0.2: near.append((sunny[at] - seen[at]) / all)
                    case 0.3..<0.45: far.append((sunny[at] - seen[at]) / all)
                    default: break
                    }
                }
            }
            try #require(near.count > 1_000 && far.count > 1_000)
            let start = near.reduce(0, +) / Double(near.count), rest = far.reduce(0, +) / Double(far.count)
            #expect(rest > 0.2 && start > rest * 0.7, "\(start) behind the heels, \(rest) further off, from \(away) m")
        }
    }

    /// **Shade has no holes in it.** At the edges of the picture, where one zone of shadow
    /// ends and the next begins, SceneKit lets some of the sun through, and the fewer zones
    /// there are the more it is: with three, a piece was missing from the shadow of a tree.
    /// So: a wall before the sun as big as the island, and how much of the ground still has
    /// the sun on it, at two places where three zones let plenty through.
    @Test func shadeHasNoHolesInIt() throws {
        let outside = try Outside(part: 3), root = outside.island.scene.rootNode
        for node in root.childNodes where !(node is TerrainNode) && node.childNodes(passingTest: { inside, _ in inside.light != nil }).isEmpty { node.isHidden = true }
        let wall = SCNNode(geometry: SCNPlane(width: 600, height: 600))
        wall.geometry?.firstMaterial?.isDoubleSided = true
        root.addChildNode(wall)

        var lit = 0, ground = 0
        for (x, z, way, hour, pitch) in [(280, 236, 2.2, 0.10, 0.14), (292, 250, 0.85, 0.36, 0.2)] as [(Double, Double, Double, Double, Double)] {
            outside.stand(x: x, z: z, facing: way, at: hour, pitch: pitch)
            let feet = outside.island.player.simdWorldPosition, bright = outside.sun.intensity
            wall.simdPosition = feet + SkyState(timeOfDay: hour).key * 60
            wall.simdLook(at: feet, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, 1))
            wall.isHidden = false
            let shaded = try outside.light()
            wall.isHidden = true
            let sunny = try outside.light()
            outside.sun.intensity = 0
            let dark = try outside.light()
            outside.sun.intensity = bright
            for (at, all) in zip(sunny, dark).map({ $0 - $1 }).enumerated() where all > 0.05 {
                ground += 1
                if shaded[at] - dark[at] > all * 0.6 { lit += 1 }
            }
        }
        let share = Double(lit) / Double(ground)
        #expect(ground > 400_000 && share < 0.014, "\(share) of \(ground) dots")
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

    /// **What is white underneath a deer is not blue in the shade.** By the light of the sky alone it would be, and one that lies there with its belly to
    /// whoever is looking was a blue blot in the grass. The ground in the sun is as bright as the sky, and warm.
    @Test(arguments: [0.10, 0.36, 0.62]) func theBellyOfADeerIsNotBlue(_ hour: Double) throws {
        let under = try shade(at: hour).under
        #expect(under.z < under.x * 0.93 && under.z > under.x * 0.7, "\(under)")
    }

    /// And at night that is the light of the moon, as blue as it is and no more of it than there is: nothing about them glows.
    @Test func noDeerGlowsAtNight() throws {
        let seen = try shade(at: 0.86), below = seen.under.sum(), above = seen.over.sum()
        #expect(below < above * 0.97, "\(below) below and \(above) above")
        #expect(seen.under.z > seen.under.x * 1.1, "\(seen.under)")
    }

    /// The colour of the side in the shade of a ball that wears what a doe has on her belly: of what looks down there, and of what looks up.
    private func shade(at hour: Double) throws -> (under: SIMD3<Double>, over: SIMD3<Double>) {
        let doe = try #require(Figure(named: "deer-doe", in: .module)), coat = Coat.material(in: .module)
        let belly = try #require(doe.points.indices.first {
            abs(doe.points[$0].x) < 0.04 && (-0.35 ... -0.10).contains(doe.points[$0].z) && doe.points[$0].y > 0.4 && doe.normals[$0].y < -0.9
        })
        // Round and round, from the top down, with next to nothing of the picture on it: that has to have a way it runs.
        let many = 48, spots = (0...many).flatMap { down in (0...many).map { SIMD2(Float($0), Float(down)) / Float(many) } }
        let points = spots.map { SIMD3(sin($0.y * .pi) * sin($0.x * 2 * .pi), cos($0.y * .pi), sin($0.y * .pi) * cos($0.x * 2 * .pi)) }
        let indices = (0..<many).flatMap { down in (0..<many).flatMap { along -> [UInt32] in
            let a = UInt32(down * (many + 1) + along), b = a + UInt32(many + 1)
            return [a, b, a + 1, a + 1, b, b + 1]
        } }
        let ball = SCNGeometry(sources: [.points(points), .normals(points), .uvs(spots.map { doe.uvs[belly] + ($0 - 0.5) * 0.004 })],
                               elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        ball.materials = [coat]
        let scene = SCNScene(), eye = SCNNode(), node = SCNNode(geometry: ball), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let atmosphere = Atmosphere(scene: scene, terrain: Ground.flat(), ground: SCNMaterial(), in: .module)
        atmosphere.dress(coat)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.bloomIntensity = 0
        eye.camera?.fieldOfView = 20
        [eye, node].forEach(scene.rootNode.addChildNode)
        let key = SkyState(timeOfDay: hour).key, away = simd_normalize(SIMD3(-key.x, 0, -key.z))
        node.simdPosition = SIMD3(0, 52, 0)
        eye.simdPosition = node.simdPosition + away * 7
        eye.simdLook(at: node.simdPosition)
        atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        (renderer.scene, renderer.pointOfView) = (scene, eye)
        let across = 200, image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        // The ball is 164 dots high: these are 35 to 55 degrees above and below its middle.
        func mean(_ rows: Range<Int>) -> SIMD3<Double> {
            let dots = rows.flatMap { y in (80..<120).map { x in (y * across + x) * 4 } }
            return dots.map { SIMD3(Double(bytes[$0]), Double(bytes[$0 + 1]), Double(bytes[$0 + 2])) / 255 }.reduce(.zero, +) / Double(dots.count)
        }
        return (mean(147..<167), mean(33..<53))
    }
}
