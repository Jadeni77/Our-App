import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// Where the sea meets the sand. Seen from straight above, over a beach that falls
/// one metre in ten: up the picture is along the shore, and to the right is out to sea.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct ShoreTests {
    private static let sea = 40.0, slope = 0.1
    /// Where the water ends when it is level. Not in the middle of the ground: that is
    /// the one place where a picture of it read half a dot wrong is right.
    private static let edge = 44.0
    /// The sea breathes, once in eleven seconds. Level both times: running up the sand
    /// at the first, running back at the second. As high and as low as it gets.
    private static let rising = 0.0, falling = Double.pi / Shaders.breath
    private static let highest = falling / 2, lowest = falling * 1.5
    private static let noon = 0.36, morning = 0.12

    private let beach = Ground.drawn(seaLevel: sea, like: IslandDefinition.farshore02.assetName) { x, _ in sea + (edge - x) * slope }
    private let scene = SCNScene(), eye = SCNNode(), sand: SCNMaterial, atmosphere: Atmosphere
    private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)

    init() {
        sand = IslandLook.groundMaterial(for: beach, in: .module)
        atmosphere = Atmosphere(scene: scene, terrain: beach, ground: sand, in: .module)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.vignettingIntensity = 0
        eye.camera?.bloomIntensity = 0
        eye.camera?.fieldOfView = 2 * atan(0.5) * 180 / .pi
        // Down is ahead, and the top of the picture is up the shore.
        eye.simdOrientation = simd_quatf(simd_float3x3(SIMD3(1, 0, 0), SIMD3(0, 0, -1), SIMD3(0, 1, 0)))
        scene.rootNode.addChildNode(eye)
        // Shallow water is clear. Under it a black floor, so that what is bright is the
        // water and what is on it, and not the sky below.
        let floor = SCNNode(geometry: SCNPlane(width: 80, height: 80))
        floor.geometry?.firstMaterial?.lightingModel = .constant
        floor.geometry?.firstMaterial?.diffuse.contents = UIColor.black
        floor.simdOrientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        floor.simdPosition = SIMD3(Float(Self.edge), Float(Self.sea) - 4, 32)
        scene.rootNode.addChildNode(floor)
        renderer.scene = scene
        renderer.pointOfView = eye
    }

    /// A square of the shore, `wide` metres of it, a hundred dots to a side. Row by row;
    /// red, green and blue, where 1 is as bright as the screen goes.
    private func look(out: Double, wide: Double, along: Double = 32, hour: Double = noon, seconds: Double) throws -> [[SIMD3<Double>]] {
        eye.simdPosition = SIMD3(Float(Self.edge + out), Float(Self.sea + wide), Float(along))
        return try see(hour: hour, seconds: seconds)
    }

    /// What there is to see from where the camera is.
    private func see(hour: Double, seconds: Double) throws -> [[SIMD3<Double>]] {
        let across = 100
        atmosphere.apply(timeOfDay: hour, seconds: seconds, clouds: 0, camera: eye)
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .multisampling4X).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        func linear(_ byte: UInt8) -> Double { pow(Double(byte) / 255, 2.2) }
        return (0..<across).map { y in (0..<across).map { x in
            let at = (y * across + x) * 4
            return SIMD3(linear(bytes[at]), linear(bytes[at + 1]), linear(bytes[at + 2]))
        } }
    }

    /// Ten metres of the water's edge at noon, two of them here and two there, from ten
    /// centimetres up the sand to nearly two metres out. A dot is two centimetres.
    private func edge(seconds: Double) throws -> [[SIMD3<Double>]] {
        try stride(from: 12.0, through: 52, by: 10).flatMap { try look(out: 0.9, wide: 2, along: $0, seconds: seconds) }
    }

    /// There is next to no red in water. Foam is white, and its threads are grey.
    private func isFoam(_ dot: SIMD3<Double>) -> Bool { dot.min() > 0.2 }

    /// How much of the picture of the edge is foam, from so many metres out to so many.
    private func share(_ edge: [[SIMD3<Double>]], from: Double, to: Double) -> Double {
        let columns = Int(((from + 0.1) * 50).rounded())..<Int(((to + 0.1) * 50).rounded())
        return Double(edge.reduce(0) { sum, row in sum + columns.count { isFoam(row[$0]) } }) / Double(edge.count * columns.count)
    }

    // MARK: - Foam

    /// Foam is the whitest thing on the beach, and there is still something to see in
    /// it at noon. As bright as the screen goes it is a hole in the picture.
    @Test func foamAtNoonIsNotPlainWhite() throws {
        for seconds in [Self.rising, Self.falling] {
            let dots = try edge(seconds: seconds).flatMap { $0 }
            func share(above: Double) -> Double { Double(dots.count { $0.min() > above }) / Double(dots.count) }
            #expect(share(above: 0.97) < 0.01, "\(share(above: 0.97))")
            #expect(share(above: 0.6) > (seconds == Self.rising ? 0.10 : 0.01), "\(share(above: 0.6)): and it is white all the same")
        }
    }

    /// The light that swims on the sand under the shallows does not outshine the foam next
    /// to it: next to none of it is as bright as even the dullest of that. It was as bright
    /// as the screen goes, and yellow, and nobody looked at the foam.
    @Test func foamIsBrighterThanTheLightUnderTheWater() throws {
        func look() throws -> [SIMD3<Double>] {
            try stride(from: 12.0, through: 52, by: 10).flatMap { try self.look(out: 1.4, wide: 2.4, along: $0, seconds: Self.rising).flatMap { $0 } }
        }
        // Over a black floor there is only the foam to see.
        let foam = try look()
        scene.rootNode.addChildNode(TerrainNode(terrain: beach, material: sand))
        let both = try look()
        func brightness(where isIt: (SIMD3<Double>) -> Bool) -> [Double] {
            zip(both, foam).filter { isIt($1) }.map { simd_dot($0.0, SIMD3(0.2126, 0.7152, 0.0722)) }.sorted()
        }
        let onTheWater = brightness { $0.min() > 0.4 }, underIt = brightness { $0.min() < 0.05 }
        try #require(min(onTheWater.count, underIt.count) > 500, "\(onTheWater.count) dots of foam and \(underIt.count) without")
        let (dullest, brightest) = (onTheWater[onTheWater.count / 10], underIt[underIt.count * 99 / 100])
        #expect(brightest < dullest, "\(brightest) under the water, \(dullest) on it")
    }

    /// It is bubbles, and there is water between them: going along the shore you come
    /// from one into the other every hand's breadth, even when there is most of it.
    @Test func foamIsANetAndNotASheet() throws {
        let edge = try edge(seconds: Self.rising)
        var changes = 0
        for x in 10..<90 {
            for row in 1..<edge.count where isFoam(edge[row][x]) != isFoam(edge[row - 1][x]) { changes += 1 }
        }
        let metres = 80 * Double(edge.count) * 0.02
        #expect(Double(changes) / metres > 4, "\(Double(changes) / metres) a metre")
    }

    /// Thick where the water runs up the sand, torn into threads behind that, and
    /// little of it left while the water runs back.
    @Test func foamIsThickestWhereTheWaterRunsUpTheSand() throws {
        let up = try edge(seconds: Self.rising), back = try edge(seconds: Self.falling)
        let first = share(up, from: 0.1, to: 0.5), then = share(up, from: 1.2, to: 1.8)
        #expect(first > 0.6 && then < first * 0.6 && then > 0.1, "\(first) at the edge, \(then) behind it")
        #expect(share(back, from: 0.1, to: 1.8) < share(up, from: 0.1, to: 1.8) * 0.4)
    }

    /// Sixty metres along the beach, from the dunes behind it and from across the bay, there
    /// is a white line where the sea begins, while it runs up the sand and while it runs
    /// back. Foam that is only right close by is grey from there, or thinner than a dot, and
    /// the sea just stops.
    @Test(arguments: [SIMD3<Float>(36, 3.2, -28), SIMD3(8, 6, 32), SIMD3(194, 3.2, 32)]) func theEdgeOfTheSeaIsAWhiteLineFromAfar(_ from: SIMD3<Float>) throws {
        scene.rootNode.addChildNode(TerrainNode(terrain: beach, material: sand))
        // Dots as small as they are on a phone.
        eye.camera?.fieldOfView = 5
        eye.simdPosition = from + SIMD3(0, Float(Self.sea), 0)
        eye.simdLook(at: SIMD3(Float(Self.edge), Float(Self.sea), 32), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        for seconds in [Self.rising, Self.falling] {
            let dots = try see(hour: Self.noon, seconds: seconds)
            // Every hand's breadth along the edge, the whitest dot there.
            let line = stride(from: 1.0, through: 63, by: 0.1).compactMap { along -> Double? in
                let at = renderer.projectPoint(SCNVector3(Self.edge + 0.2, Self.sea, along)), x = Int(at.x), y = 99 - Int(at.y)
                guard 1..<99 ~= x, 1..<99 ~= y else { return nil }
                return (y - 1...y + 1).flatMap { dots[$0][x - 1...x + 1] }.map { $0.min() }.max()
            }
            let white = Double(line.count { $0 > 0.95 }) / Double(line.count)
            #expect(line.count > 20 && white > 0.9, "\(white) of it, at \(seconds) s")
        }
    }

    /// And from a hill there is a step or two of it, more here and less there. As wide
    /// everywhere as it is next to it, it is a stripe of paint round the island.
    @Test func fromAHillTheWhiteLineIsWideAndUneven() throws {
        for seconds in [Self.rising, Self.falling] {
            // From forty metres up, where a dot is forty centimetres and the thirtieth is the
            // last one that is dry. How many are white from there on, without a gap.
            let widths = try look(out: 8, wide: 40, seconds: seconds).map { row -> Int in
                guard let first = (29..<33).first(where: { row[$0].min() > 0.5 }) else { return 0 }
                return row[first...].prefix { $0.min() > 0.5 }.count
            }.sorted()
            let (narrow, half, wide) = (widths[10], widths[50], widths[90])
            #expect(half >= 2 && wide >= narrow * 2, "\(narrow), \(half) and \(wide) dots")
        }
    }

    /// The last of it is gone before the water is. Where it was not, the triangles of
    /// the beach cut it off like scissors.
    @Test func foamGivesOutBeforeTheWaterDoes() throws {
        for seconds in [Self.rising, Self.falling] {
            let edge = try edge(seconds: seconds)
            #expect(share(edge, from: -0.1, to: 0.06) < 0.05, "\(share(edge, from: -0.1, to: 0.06))")
        }
    }

    /// The sea goes up the sand and back, and the foam at its edge goes with it: half a
    /// metre each way.
    @Test func foamGoesUpTheSandAndBackWithTheSea() throws {
        let high = try edge(seconds: Self.highest), low = try edge(seconds: Self.lowest)
        #expect(share(high, from: -0.1, to: 0.04) > 0.2, "\(share(high, from: -0.1, to: 0.04)) where it was dry")
        #expect(share(low, from: -0.1, to: 0.5) < 0.01, "\(share(low, from: -0.1, to: 0.5)) where the water has gone")
    }

    /// A wave has a front, and it is towards the beach: coming from there the foam
    /// begins at once, and out to sea it thins away. They used to come in backwards.
    @Test func theFrontOfAWaveIsTowardsTheBeach() throws {
        // Steps up against steps down, on the way out to sea. Cubed: the few steep ones
        // are the fronts, and the many small ones of the net cancel out. In the morning,
        // when the sun does not glitter back from the water.
        var ahead = 0.0, all = 0.0
        for seconds in stride(from: 0.0, to: 24, by: 3) {
            let far = try look(out: 10, wide: 16, hour: Self.morning, seconds: seconds)
            for block in stride(from: 0, to: far.count, by: 4) {
                let line = far[block].indices.map { x in (block..<block + 4).map { far[$0][x].min() }.reduce(0, +) / 4 }
                for (here, next) in zip(line, line.dropFirst()) {
                    ahead += pow(next - here, 3)
                    all += pow(abs(next - here), 3)
                }
            }
        }
        #expect(ahead / all > 0.15, "\(ahead / all): 1 is all front, and below 0 they come in backwards")
    }

    /// And it lies along the beach. It may lean to one side or the other, but hardly a
    /// piece of it stands across: from a rise those looked like hooks in the water.
    @Test func theFrontsOfWavesLieAlongTheBeach() throws {
        var fronts: [SIMD2<Double>] = []
        for seconds in stride(from: 0.0, to: 120, by: 5) {
            for along in [16.0, 32, 48] {
                let near = try look(out: 10, wide: 16, along: along, hour: Self.morning, seconds: seconds)
                // In blocks of a metre and a half. The net is finer than that, and a front is not.
                var blocks = [[Double]](repeating: [Double](repeating: 0, count: 10), count: 10)
                for (z, row) in near.enumerated() { for (x, dot) in row.enumerated() { blocks[z / 10][x / 10] += dot.min() } }
                for z in 1..<9 {
                    for x in 1..<9 {
                        // How much whiter it gets on the way out, and on the way along.
                        var way = SIMD2<Double>.zero
                        for (aside, weight) in [(-1, 1.0), (0, 2.0), (1, 1.0)] {
                            way.x += weight * (blocks[z + aside][x + 1] - blocks[z + aside][x - 1])
                            way.y += weight * (blocks[z + 1][x + aside] - blocks[z - 1][x + aside])
                        }
                        fronts.append(way)
                    }
                }
            }
        }
        let steepest = fronts.sorted { simd_length($0) > simd_length($1) }.prefix(fronts.count / 20)
        let across = Double(steepest.count { abs($0.y) > abs($0.x) }) / Double(steepest.count)
        #expect(across < 0.07, "\(across) of them")
    }

    // MARK: - Wet sand

    /// The beach from where the sand mirrors the sun, which is where you see it shine: what
    /// there is so far `above` the level of the sea, and so far to the side.
    private func sunInTheSand(at hour: Double, above: Double, metresOff: Float) throws -> (Double, Double) -> SIMD3<Double> {
        func place(_ above: Double, _ side: Double) -> SCNVector3 { SCNVector3(Self.edge - above / Self.slope, Self.sea + above, 32 + side) }
        scene.rootNode.addChildNode(TerrainNode(terrain: beach, material: sand))
        let sun = SkyState(timeOfDay: hour).key, spot = SIMD3<Float>(place(above, 0))
        eye.simdPosition = spot - simd_reflect(sun, simd_normalize(SIMD3(Float(Self.slope), 1, 0))) * metresOff
        eye.simdLook(at: spot, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        let dots = try see(hour: hour, seconds: Self.lowest)
        return { [renderer] above, side in
            let at = renderer.projectPoint(place(above, side))
            return dots[99 - min(max(Int(at.y), 0), 99)][min(max(Int(at.x), 0), 99)]
        }
    }

    /// Where the sea has only just drawn back the sand is as wet, and shines as much, as
    /// the sand above it. Taken for ground under water it was dull, and the line where
    /// the sea stands when it is level could be seen on the beach like a step.
    @Test func theSandTheSeaHasLeftStillShines() throws {
        let dots = try sunInTheSand(at: Self.noon, above: 0, metresOff: 3)
        /// How bright the sand is that far above the level of the sea.
        func bright(above: Double) -> Double {
            let along = stride(from: -0.6, through: 0.6, by: 0.01).map { side -> Double in
                let dot = dots(above, side)
                return (dot.x + dot.y + dot.z) / 3
            }
            return along.reduce(0, +) / Double(along.count)
        }
        // From the dry sand to where the water is a hand deep, half a hand at a time.
        let way = stride(from: 0.05, through: -0.10, by: -0.005).map(bright)
        let step = zip(way, way.dropFirst()).map { max($0, $1) / min($0, $1) }.max()!
        #expect(step < 1.2, "\(step) times as bright beside it: \(way)")
        #expect(way.min()! > 0.5, "or it does not shine at all")
    }

    /// With a low sun ahead there is nothing on the beach as bright as wet sand, and there is
    /// still something to see in it. Half of it was as bright as the screen goes and more,
    /// and every evening that was a hole in the picture.
    @Test(arguments: [0.08, 0.10, 0.12]) func inALowSunWetSandIsBrightAndNotPlainWhite(_ hour: Double) throws {
        let dots = try sunInTheSand(at: hour, above: 0.15, metresOff: 9)
        var seen: [SIMD3<Double>] = []
        for above in stride(from: 0.05, through: 0.35, by: 0.01) {
            for side in stride(from: -1.5, through: 1.5, by: 0.1) { seen.append(dots(above, side)) }
        }
        let white = Double(seen.count { $0.min() > 0.96 }) / Double(seen.count), brightest = seen.map { $0.max() }.max()!
        #expect(white < 0.12, "\(white) of it")
        #expect(brightest > 0.9, "or it does not shine at all: \(brightest)")
    }
}

/// Far out. Ground that lies so deep is not drawn as ground: there is a plain floor instead, under the sea and beyond the edge of the map.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct DeepWaterTests {
    /// The sea with what is under it, and an eye.
    @MainActor private final class Water {
        let scene = SCNScene(), eye = SCNNode(), terrain: Terrain, ground: SCNMaterial
        private let atmosphere: Atmosphere, renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), wide: Int, tall: Int

        init(over terrain: Terrain, _ wide: Int = 40, _ tall: Int = 40) {
            (self.terrain, self.wide, self.tall) = (terrain, wide, tall)
            ground = IslandLook.groundMaterial(for: terrain, in: .module)
            atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            for node in [eye, TerrainNode(terrain: terrain, material: ground)] { scene.rootNode.addChildNode(node) }
            renderer.scene = scene
            renderer.pointOfView = eye
        }

        /// From that far above the ground, or above the water where there is some, that way and that far down, in degrees.
        func stand(at spot: SIMD2<Double>, up: Double, way: Double, down: Double) {
            eye.simdPosition = SIMD3(Float(spot.x), Float(max(terrain.height(atX: spot.x, z: spot.y), terrain.definition.seaLevel) + up), Float(spot.y))
            eye.simdOrientation = simd_quatf(angle: Float(way + 180) * .pi / 180, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -Float(down) * .pi / 180, axis: SIMD3(1, 0, 0))
        }

        /// Something flat in there that is all one colour.
        func sheet(_ size: CGFloat, at spot: SIMD3<Double>) -> SCNNode {
            let sheet = SCNNode(geometry: SCNPlane(width: size, height: size))
            sheet.simdOrientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
            sheet.simdPosition = SIMD3<Float>(spot)
            sheet.geometry?.firstMaterial?.lightingModel = .constant
            scene.rootNode.addChildNode(sheet)
            return sheet
        }

        /// The same, drawn as ground is where nobody has been at it.
        func ground(_ size: Float, at spot: SIMD3<Double>) -> SCNNode {
            var mesh = TerrainMeshBuilder.Mesh(name: "flat")
            for corner in [SIMD3<Float>(-1, 0, -1), SIMD3(-1, 0, 1), SIMD3(1, 0, -1), SIMD3(1, 0, 1)] {
                mesh.indices.append(mesh.add(corner * size / 2, SIMD3(0, 1, 0), was: SIMD2(1, 0)))
            }
            mesh.indices += [2, 1]
            let node = SCNNode(geometry: mesh.geometry())
            node.simdPosition = SIMD3<Float>(spot)
            node.geometry?.firstMaterial = ground
            scene.rootNode.addChildNode(node)
            return node
        }

        func picture(at hour: Double) throws -> [UInt8] {
            atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
            return try autoreleasepool {
                let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: wide, height: tall), antialiasingMode: .none).cgImage)
                var bytes = [UInt8](repeating: 0, count: wide * tall * 4)
                CGContext(data: &bytes, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: tall))
                return bytes
            }
        }

        /// How much brighter it is with this in white than in black: at most, of 255.
        func difference(of thing: SCNNode, at hour: Double) throws -> Int {
            func look(_ colour: UIColor) throws -> [UInt8] {
                thing.geometry?.firstMaterial?.diffuse.contents = colour
                return try picture(at: hour)
            }
            return DeepWaterTests.most(try look(.white), try look(.black))
        }
    }

    private static func most(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0 }
    private static func island() throws -> Terrain { Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02) }

    /// Where they stand, how far up their eye is, which way they look and how far down, in degrees. All of them have deep water before them, the last four
    /// the edge of the map as well.
    private static let views: [(at: SIMD2<Double>, up: Double, way: Double, down: Double)] = [
        (SIMD2(227.5, 253.6), 2.4, 280, 8), (SIMD2(195.1, 219.6), 1.9, 300, 8), (SIMD2(323, 84), 2.0, 180, 8), (SIMD2(386.3, 336.2), 1.7, 30, 8),
        (SIMD2(94.2, 143.2), 2.4, 330, 16), (SIMD2(107.6, 147.7), 2.4, 310, 16), (SIMD2(275.8, 83.8), 2.1, 180, 28), (SIMD2(447.5, 208.8), 2.4, 130, 16),
        (SIMD2(477.3, 182.7), 2.6, 90, 28), (SIMD2(472.6, 117.7), 2.3, 67.5, 14), (SIMD2(482.5, 178.6), 2.4, 135, 14), (SIMD2(483.1, 171.7), 2.4, 45, 28)]

    /// **Nothing shines through the sea from under it**, wherever one looks at it from: there is the same to see over something white as over something black.
    /// The sky did, wherever a piece of the ground was missing. From up on a cliff those were bright squares in the water, and from the beach pale pieces with
    /// straight edges: a line of sight goes in where it is shallow, and comes to where the ground is missing after that.
    @Test func nobodySeesWhatIsUnderIt() throws {
        let terrain = try Self.island(), above = Water(over: terrain, 120, 120), shore = Water(over: terrain, 320, 180), under = SIMD3(terrain.extent / 2, -60, terrain.extent / 2)
        let sheets = (above.sheet(5000, at: under), shore.sheet(5000, at: under))
        var seen: [Int] = []
        // All of it from high up, and some of what is beyond the map.
        for x in stride(from: -60.0, through: terrain.extent + 60, by: 125) {
            for z in stride(from: -60.0, through: terrain.extent + 60, by: 125) {
                above.stand(at: SIMD2(x, z), up: 130, way: 0, down: 90)
                seen.append(try above.difference(of: sheets.0, at: 0.36))
            }
        }
        #expect(seen.max()! <= 1, "from above: \(seen) of 255 brighter")
        // Once, with many other tests beside it, the very first picture from there was lighter than the next one.
        shore.stand(at: Self.views[0].at, up: Self.views[0].up, way: Self.views[0].way, down: Self.views[0].down)
        _ = try shore.picture(at: 0.688)
        seen = try Self.views.map { shore.stand(at: $0.at, up: $0.up, way: $0.way, down: $0.down); return try shore.difference(of: sheets.1, at: 0.688) }
        #expect(seen.max()! <= 1, "from the shore: \(seen) of 255 brighter")
    }

    /// **And nobody can tell where the ground ends and the plain floor begins.** With all of it drawn as ground, and more ground beyond the edge of the map, it
    /// looks the same.
    @Test(arguments: [0.36, 0.688]) func nobodySeesWhereTheGroundEnds(at hour: Double) throws {
        let terrain = try Self.island(), water = Water(over: terrain, 320, 180), all = SCNNode()
        for x in 0..<terrain.chunkCountX {
            for z in 0..<terrain.chunkCountZ where TerrainNode.isUnseen(ChunkIndex(x: x, z: z), in: terrain) {
                let piece = SCNNode(geometry: TerrainMeshBuilder.geometry(for: ChunkIndex(x: x, z: z), in: terrain))
                piece.simdPosition = TerrainMeshBuilder.middle(of: ChunkIndex(x: x, z: z), in: terrain)
                piece.geometry?.firstMaterial = water.ground
                all.addChildNode(piece)
            }
        }
        #expect(all.childNodes.count > 40, "or there is nothing to compare")
        let beyond = water.ground(3000, at: SIMD3(terrain.extent / 2, terrain.height(atX: 0, z: 0) - 0.05, terrain.extent / 2))
        water.scene.rootNode.addChildNode(all)
        let plain = try #require(water.scene.rootNode.childNode(withName: "seabed", recursively: true))
        var seen: [Int] = []
        for view in Self.views {
            water.stand(at: view.at, up: view.up, way: view.way, down: view.down)
            let pictures = try [true, false].map { isPlain in
                (plain.isHidden, all.isHidden, beyond.isHidden) = (!isPlain, isPlain, isPlain)
                return try water.picture(at: hour)
            }
            // A speck of foam comes out differently now and then.
            seen.append(zip(pictures[0], pictures[1]).filter { abs(Int($0) - Int($1)) > 3 }.count)
        }
        #expect(seen.max()! <= 30, "\(seen) of 172800 are more than 3 of 255 apart")
    }

    /// Ground that lies so deep, seen without the water: as it is, and how it would be if it did not turn into the floor.
    private func seabed(at depth: Double, hour: Double) throws -> (asItIs: [UInt8], itsOwn: [UInt8]) {
        let level = 40.0, water = Water(over: Ground.drawn(seaLevel: level) { _, _ in level - depth })
        for node in water.scene.rootNode.childNodes(passingTest: { node, _ in node.renderingOrder == 50 }) { node.isHidden = true }
        // Drawn as ground, even where it is left out in the game.
        _ = water.ground(200, at: SIMD3(32, level - depth + 0.02, 32))
        water.stand(at: SIMD2(32, 32), up: 6, way: 0, down: 90)
        let asItIs = try water.picture(at: hour)
        water.ground.shaderModifiers?[.fragment] = Shaders.outdoors
        return (asItIs, try water.picture(at: hour))
    }

    /// It is as bright as the ground it stands for, at every hour. The ground turns into it on the way down, and must not get lighter as it does.
    @Test(arguments: [0.04, 0.2, 0.36, 0.6, 0.688, 0.72, 0.88], [6.5, 11]) func itIsAsBrightAsTheGround(at hour: Double, _ depth: Double) throws {
        func mean(_ picture: [UInt8]) -> SIMD3<Double> {
            var sum = SIMD3<Double>()
            for i in stride(from: 0, to: picture.count, by: 4) { sum += SIMD3(Double(picture[i]), Double(picture[i + 1]), Double(picture[i + 2])) }
            return sum / Double(picture.count / 4)
        }
        let seen = try seabed(at: depth, hour: hour), plain = mean(seen.asItIs), own = mean(seen.itsOwn)
        #expect(simd_reduce_max(simd_abs(plain - own)) < 8, "\(plain) and not \(own)")
        #expect(plain != own, "or they are the same thing")
    }

    /// Down to where the light swims, it is sand.
    @Test func theShallowsKeepTheirSand() throws {
        let seen = try seabed(at: 3, hour: 0.36)
        #expect(Self.most(seen.asItIs, seen.itsOwn) == 0)
    }

    /// **Near the beach one sees the sand through the water**, less and less of it as that gets deeper.
    @Test func theSandIsSeenThroughTheShallows() throws {
        let level = 40.0
        let seen = try [0.5, 1.5, 3, 4.5].map { depth in
            let water = Water(over: Ground.drawn(seaLevel: level) { _, _ in level - depth })
            water.stand(at: SIMD2(32, 32), up: 12, way: 0, down: 90)
            return try water.difference(of: water.sheet(200, at: SIMD3(32, level - depth + 0.02, 32)), at: 0.36)
        }
        #expect(zip(seen, seen.dropFirst()).allSatisfy { $0 > $1 } && seen[0] > 180 && seen[2] > 110 && seen[3] > 60, "\(seen) of 255 brighter")
    }

    /// So is whoever stands in the shallows, however deep it is right behind them. To make the sea solid wherever a line of sight comes to the deep would take
    /// their legs away.
    @Test func whatStandsInTheShallowsIsSeen() throws {
        let level = 12.0, water = Water(over: Ground.drawn(seaLevel: level) { x, _ in x < 32 ? level - 1 : 0 }, 80, 60), leg = SCNNode(geometry: SCNBox(width: 0.2, height: 0.6, length: 0.6, chamferRadius: 0))
        leg.simdPosition = SIMD3(31, Float(level) - 0.5, 32)
        leg.geometry?.firstMaterial?.lightingModel = .constant
        water.scene.rootNode.addChildNode(leg)
        water.stand(at: SIMD2(26, 32), up: 2.4, way: 90, down: 24)
        let seen = try water.difference(of: leg, at: 0.36)
        #expect(seen > 120, "\(seen) of 255 brighter")
    }
}
