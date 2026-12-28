import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Hillsides of bare rock.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct StoneTests {
    private func eye() -> SCNNode {
        let eye = SCNNode()
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.bloomIntensity = 0
        return eye
    }

    /// One at `from` that looks at `spot`.
    private func eye(at from: SIMD3<Float>, lookingAt spot: SIMD3<Float>, wide: Double = 46) -> SCNNode {
        let eye = eye()
        eye.camera?.fieldOfView = CGFloat(wide)
        eye.simdPosition = from
        eye.simdLook(at: spot)
        return eye
    }

    /// One that sees so many metres each way of the middle of it from straight above, the way
    /// a map is drawn: east is right, and south is down.
    private func eye(over metres: Double) -> SCNNode {
        let eye = eye()
        eye.camera?.usesOrthographicProjection = true
        eye.camera?.orthographicScale = metres
        eye.simdPosition = SIMD3(32, 99, 32)
        eye.simdEulerAngles.x = -.pi / 2
        return eye
    }

    /// What it sees: dot by dot, row by row from the top, where 1 is as bright as the screen goes.
    private func photograph(_ terrain: Terrain, by eye: SCNNode, at hour: Double = 0.36, across: Int = 200, inPlainColors: Bool = false, floors: [Floor] = []) throws -> [SIMD3<Double>] {
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let ground = IslandLook.groundMaterial(for: terrain, in: .module), atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
        if inPlainColors {
            // Rock is red and everything else is blue, and nothing grows there.
            let red = SIMD4<UInt8>(255, 0, 0, 255), blue = SIMD4<UInt8>(0, 0, 255, 255)
            ground.setValue(try plain([blue, blue, blue, red], isStack: true), forKey: "gColors")
            ground.setValue(try plain([SIMD4(0, 128, 0, 255)], isStack: false), forKey: "gCover")
        }
        scene.rootNode.addChildNode(TerrainNode(terrain: terrain, material: ground))
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
        atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        if !floors.isEmpty { atmosphere.lay(floors, seenFrom: eye.simdPosition) }
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .multisampling4X).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        var dots: [SIMD3<Double>] = []
        for i in stride(from: 0, to: bytes.count, by: 4) { dots.append(SIMD3(Double(bytes[i]), Double(bytes[i + 1]), Double(bytes[i + 2])) / 255) }
        return dots
    }

    /// Pictures of one colour each.
    private func plain(_ colors: [SIMD4<UInt8>], isStack: Bool) throws -> SCNMaterialProperty {
        let shape = MTLTextureDescriptor()
        shape.textureType = isStack ? .type2DArray : .type2D
        shape.pixelFormat = .rgba8Unorm
        shape.width = 1
        shape.height = 1
        shape.arrayLength = colors.count
        shape.usage = .shaderRead
        let texture = try #require(Textures.device?.makeTexture(descriptor: shape))
        for (layer, color) in colors.enumerated() {
            texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, slice: layer, withBytes: [color.x, color.y, color.z, color.w], bytesPerRow: 4, bytesPerImage: 4)
        }
        return Textures.property(texture)
    }

    /// A hillside that goes up towards `turn` by `steep` metres for every metre, from straight in front of it.
    private func hillside(towards turn: Double, steep: Double, metresOff: Float = 4, wide: Double = 46, inPlainColors: Bool = false) throws -> [SIMD3<Double>] {
        let x: Double = cos(turn), z: Double = sin(turn), spot = SIMD3<Float>(32, 50, 32)
        let terrain = Ground.drawn(seaLevel: 10, like: IslandDefinition.farshore02.assetName) { 50 + (($0 - 32) * x + ($1 - 32) * z) * steep }
        let out = simd_normalize(SIMD3(Float(-x * steep), 1, Float(-z * steep)))
        return try photograph(terrain, by: eye(at: spot + out * metresOff, lookingAt: spot, wide: wide), inPlainColors: inPlainColors)
    }

    /// The bottom of a gully that also runs downhill, from close to one side of it.
    private func gully(across turn: Double) throws -> [SIMD3<Double>] {
        let x: Double = cos(turn), z: Double = sin(turn), wall = 4.0, fall = 2.0
        let terrain = Ground.drawn(like: IslandDefinition.farshore02.assetName) { east, south in
            let aside: Double = (east - 32) * x + (south - 32) * z, along: Double = (south - 32) * x - (east - 32) * z
            return 50 + abs(aside) * wall + along * fall
        }
        let spot = SIMD3(Float(32 - x / 2), Float(50 + wall / 2), Float(32 - z / 2))
        let out = simd_normalize(SIMD3(Float(x * wall + z * fall), 1, Float(z * wall - x * fall)))
        return try photograph(terrain, by: eye(at: spot + out * 0.8 + SIMD3(0, 0.6, 0), lookingAt: spot))
    }

    private func grey(_ dots: [SIMD3<Double>]) -> [Double] { dots.map { ($0 * SIMD3(0.3, 0.55, 0.15)).sum() } }

    /// How sharp a picture is: the usual step from one dot to the next, as a share of how
    /// bright it is. And how even: 1 when there is as much to see along it as across,
    /// whichever way along is, and next to nothing when it is all stripes.
    private func detail(_ dots: [SIMD3<Double>]) -> (sharp: Double, even: Double) {
        let across = Int(Double(dots.count).squareRoot()), grey = grey(dots)
        var light = 0.0, steps = 0.0, right = 0.0, down = 0.0, both = 0.0
        for y in 0..<(across - 1) {
            for x in 0..<(across - 1) {
                let here: Double = grey[y * across + x]
                let r: Double = grey[y * across + x + 1] - here, d: Double = grey[(y + 1) * across + x] - here
                light += here
                steps += (abs(r) + abs(d)) / 2
                right += r * r
                down += d * d
                both += r * d
            }
        }
        let middle: Double = (right + down) / 2, half: Double = (right - down) / 2
        let off: Double = (half * half + both * both).squareRoot()
        return (steps / light, ((middle - off) / (middle + off)).squareRoot())
    }

    /// **Rock is as sharp on a slope that faces between two walls as it is on a wall.** It is
    /// painted from three sides, and where two or three of those had as much to say it was all
    /// of them on top of each other: a smear.
    @Test(arguments: [1.4, 2.5, 4]) func rockIsAsSharpOnASlantAsOnAWall(_ steep: Double) throws {
        let one = try detail(hillside(towards: 0, steep: 4)).sharp, other = try detail(hillside(towards: .pi / 2, steep: 4)).sharp
        let slant = try detail(hillside(towards: .pi / 4, steep: steep)).sharp, walls = (one + other) / 2
        #expect(slant > walls * 0.85, "\(slant), and \(walls) on a wall")
    }

    /// **Nor is it drawn out at the bottom of a gully.** The light there is that of ground
    /// that faces somewhere in between, so that no edge shows. Painted from there as well, the
    /// rock ran down both sides in stripes.
    @Test(arguments: [0, Double.pi / 2]) func rockIsNotDrawnOutInAGully(_ turn: Double) throws {
        let even = try detail(gully(across: turn)).even
        #expect(even > 0.6, "\(even)")
    }

    /// **There are no seams in it.** Ground is made of flat pieces, a metre long. Painted each
    /// by the way it lies itself, craggy rock was a patchwork: straight lines, and a different
    /// stone on either side of them.
    @Test func rockHasNoSeams() throws {
        let craggy = Ground.drawn(like: IslandDefinition.farshore02.assetName) { x, z in
            let noise: Double = sin(x * 12.9898 + z * 78.233) * 43_758.5453
            return 50 + (x - 32) * 1.2 + (z - 32) * 1.2 + (noise - noise.rounded(.down)) * 2.4
        }
        // Twenty-five dots to the metre, and one piece ends where the next begins.
        let across = 200, grey = try grey(photograph(craggy, by: eye(over: 4), across: across))
        var steps = [Double](repeating: 0, count: 25)
        for y in 0..<(across - 1) {
            for x in 0..<(across - 1) {
                let here: Double = grey[y * across + x]
                steps[x % 25] += abs(grey[y * across + x + 1] - here)
                steps[y % 25] += abs(grey[(y + 1) * across + x] - here)
            }
        }
        let seam: Double = steps[24] / 7, inside: Double = steps[4..<20].reduce(0, +) / 16 / 8
        #expect(seam < inside * 1.15, "\(seam) from one piece to the next, \(inside) within one")
    }

    /// **Rock ends somewhere.** Between it and the grass there was a fog, half one and half
    /// the other, and on a slope just steep enough that was most of what there was to see.
    @Test func rockEndsInAClearEdge() throws {
        let dots = try hillside(towards: 0, steep: 0.94, metresOff: 9, inPlainColors: true)
        var rock = 0, neither = 0
        for dot in dots {
            let red: Double = dot.x / max(dot.x + dot.z, 0.001)
            if red > 0.7 { rock += 1 } else if red > 0.3 { neither += 1 }
        }
        let rocky = Double(rock) / Double(dots.count), foggy = Double(neither) / Double(dots.count)
        #expect(foggy < 0.35, "\(foggy)")
        #expect(rocky > 0.25 && rocky + foggy < 0.75, "\(rocky) rock: there is no edge in it")
    }

    /// **From close by there is grain in it.** Its picture has a dot every seven millimetres,
    /// and with nothing in between that is a blur as soon as you stand in front of it.
    @Test func rockHasGrainFromCloseBy() throws {
        let close = try detail(hillside(towards: 0, steep: 4, metresOff: 2, wide: 12)).sharp
        #expect(close > 0.025, "\(close)")
    }

    /// From farther off it is the dents in it that show, by the light on them.
    @Test func rockHasDentsInIt() throws {
        let far = try detail(hillside(towards: 0, steep: 4, metresOff: 20)).sharp
        #expect(far > 0.051, "\(far)")
    }

    // MARK: - Under a roof

    /// **Under the roof of a shelter there are dry leaves, whatever the ground is**, and it is dark. Beside it, everything is as it was.
    @Test(arguments: [50, 0.7]) func thereAreDryLeavesUnderARoof(_ high: Double) throws {
        let terrain = Ground.drawn(like: IslandDefinition.farshore02.assetName) { _, _ in high }, across = 200, turn: Float = 0.5
        let floor = Floor(middle: SIMD2(32.4, 31.7), side: SIMD2(cos(turn), -sin(turn)) * 0.95, deep: 0.6)
        let before = try photograph(terrain, by: eye(over: 2.5), across: across), after = try photograph(terrain, by: eye(over: 2.5), across: across, floors: [floor])
        var there: [(was: SIMD3<Double>, now: SIMD3<Double>)] = [], beside = there
        let along = simd_normalize(floor.side), aside = SIMD2<Float>(-along.y, along.x), dotWide: Float = 5 / Float(across), corner = SIMD2<Float>(29.5, 29.5) - floor.middle
        for (i, dot) in after.enumerated() {
            let spot = SIMD2<Float>(Float(i % across) + 0.5, Float(i / across) + 0.5), at: SIMD2<Float> = spot * dotWide + corner
            let side: Float = abs(simd_dot(at, along)) - 0.95, front: Float = abs(simd_dot(at, aside)) - 0.6, over: Float = max(side, front)
            if over < -0.35 { there.append((before[i], dot)) } else if over > 0.42 { beside.append((before[i], dot)) }
        }
        try #require(there.count > 500 && beside.count > 5_000)
        func usual(_ dots: [SIMD3<Double>]) -> SIMD3<Double> { dots.reduce(.zero, +) / Double(dots.count) }
        let was = usual(there.map(\.was)), now = usual(there.map(\.now))
        #expect(grey([now])[0] < grey([was])[0] * 0.88, "\(now), and \(was) without a roof")
        #expect(now.x > now.y * 1.15 && now.y > now.z * 1.15, "\(now) is not the colour of dry leaves")
        #expect(beside.allSatisfy { simd_reduce_max(simd_abs($0.now - $0.was)) < 0.02 }, "it has changed beside it as well")
    }

    // MARK: - Dry and wet

    /// How bright rock is when it is looked at from where the sun would be if it were a
    /// mirror. The sun is ahead and the rock goes up on one side, as in a gully.
    private func rock(metresAboveTheSea high: Double, at hour: Double) throws -> [Double] {
        let sun = SkyState(timeOfDay: hour).key, aside = simd_normalize(SIMD2(-sun.z, sun.x)), steep: Float = 1.6
        let terrain = Ground.drawn(seaLevel: 40, like: IslandDefinition.farshore02.assetName) { x, z in
            let along = (x - 32) * Double(aside.x) + (z - 32) * Double(aside.y)
            return 40 + high + along * Double(steep)
        }
        let out = simd_normalize(SIMD3(-aside.x * steep, 1, -aside.y * steep)), spot = SIMD3(32, Float(40 + high), 32)
        // Near enough to have none of the sea in between.
        let dots = try photograph(terrain, by: eye(at: spot + (2 * simd_dot(out, sun) * out - sun) * 2, lookingAt: spot, wide: 20), at: hour, across: 100)
        return dots.map { $0.min() }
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

    /// And there is still something to see in it. With the sun low and ahead, one dot in
    /// seven of a wet slope was plain white.
    @Test(arguments: [0.08, 0.12]) func wetRockIsNotPlainWhite(_ hour: Double) throws {
        let dots = try rock(metresAboveTheSea: 0.9, at: hour), white = Double(dots.count { $0 > 0.98 }) / Double(dots.count)
        #expect(white < 0.025, "\(white) of it")
    }
}
