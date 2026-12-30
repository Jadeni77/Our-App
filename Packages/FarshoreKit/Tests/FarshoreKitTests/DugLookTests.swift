import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What ground looks like that somebody has been at, from straight above. East is right, and south is down.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct DugLookTests {
    private struct Picture {
        static let across = 240
        /// Where 1 is as bright as the screen goes.
        let dots: [SIMD3<Double>], wide: Double

        /// Where a dot is, in metres from the middle.
        func place(_ i: Int) -> SIMD2<Double> { (SIMD2(Double(i % Self.across), Double(i / Self.across)) + 0.5) * (wide / Double(Self.across)) - wide / 2 }
        func dots(where isMeant: (SIMD2<Double>) -> Bool) -> [SIMD3<Double>] { dots.indices.filter { isMeant(place($0)) }.map { dots[$0] } }
        func mean(_ away: Range<Double>) -> SIMD3<Double> {
            let meant = dots { away.contains(simd_length($0)) }
            return meant.reduce(.zero, +) / Double(meant.count)
        }
        /// How many of the dots in that ring are earth, in a picture in plain colours, and how many are rock.
        func earth(_ away: Range<Double>) -> Double { share(away, DugLookTests.isEarth) }
        func rock(_ away: Range<Double>) -> Double { share(away) { $0.x > $0.y && $0.x > $0.z } }
        private func share(_ away: Range<Double>, _ isSo: (SIMD3<Double>) -> Bool) -> Double {
            let meant = dots { away.contains(simd_length($0)) }
            return Double(meant.count(where: isSo)) / Double(meant.count)
        }
    }
    nonisolated private static func isEarth(_ dot: SIMD3<Double>) -> Bool { dot.y > dot.x && dot.y > dot.z }

    private static let middle = SIMD2(32.0, 32.0)
    /// A meadow, or a beach a metre above the sea. Far to the west there is something that is lower than any hole: under the lowest ground there is
    /// lies the plain floor of the sea.
    private static func ground(isBeach: Bool = false, _ dig: (inout Terrain) -> Void) -> Terrain {
        var terrain = Ground.drawn(seaLevel: isBeach ? 49 : 10) { x, _ in x < 4 ? 40 : 50 }
        dig(&terrain)
        return terrain
    }

    /// So many metres of it from side to side.
    /// - Parameter isPlain: earth is green, rock is red, and everything else is blue.
    private func look(_ terrain: Terrain, wide: Double = 3.2, isPlain: Bool = false, floors: [Floor] = []) throws -> Picture {
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode(), across = Picture.across
        let ground = IslandLook.groundMaterial(for: terrain, in: .module), atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
        if isPlain { ground.setValue(try Self.plain([SIMD3(0, 0, 255), SIMD3(0, 0, 255), SIMD3(0, 0, 255), SIMD3(255, 0, 0), SIMD3(0, 255, 0)]), forKey: "gColors") }
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.bloomIntensity = 0
        eye.camera?.vignettingIntensity = 0
        eye.camera?.usesOrthographicProjection = true
        eye.camera?.orthographicScale = wide / 2
        eye.simdPosition = SIMD3(Float(Self.middle.x), 60, Float(Self.middle.y))
        eye.simdEulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(TerrainNode(terrain: terrain, material: ground))
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
        atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        if !floors.isEmpty { atmosphere.lay(floors, seenFrom: eye.simdPosition) }
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .multisampling4X).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        func linear(_ byte: UInt8) -> Double { pow(Double(byte) / 255, 2.2) }
        var dots: [SIMD3<Double>] = []
        for i in stride(from: 0, to: bytes.count, by: 4) { dots.append(SIMD3(linear(bytes[i]), linear(bytes[i + 1]), linear(bytes[i + 2]))) }
        return Picture(dots: dots, wide: wide)
    }

    /// Sheets of one colour each.
    private static func plain(_ colors: [SIMD3<UInt8>]) throws -> SCNMaterialProperty {
        let shape = MTLTextureDescriptor()
        shape.textureType = .type2DArray
        shape.pixelFormat = .rgba8Unorm
        (shape.width, shape.height, shape.arrayLength, shape.usage) = (1, 1, colors.count, .shaderRead)
        let texture = try #require(Textures.device?.makeTexture(descriptor: shape))
        for (layer, color) in colors.enumerated() {
            texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, slice: layer, withBytes: [color.x, color.y, color.z, 255], bytesPerRow: 4, bytesPerImage: 4)
        }
        return Textures.property(texture)
    }

    // MARK: -

    /// It is all earth where they have been, and a step beside it nothing of it.
    @Test func whereSomebodyHasDugThereIsEarth() throws {
        let seen = try look(Self.ground { $0.dig(Self.middle, deep: 0.5) }, isPlain: true)
        #expect(seen.earth(0..<0.5) > 0.99, "\(seen.earth(0..<0.5))")
        #expect(seen.earth(1.05..<1.6) == 0, "\(seen.earth(1.05..<1.6))")
        #expect(try look(Self.ground { _ in }, isPlain: true).earth(0..<1.6) == 0)
    }

    /// Turf tears. Where it ends is no line, let alone one that goes from one point of a grid to the next.
    @Test func theTurfIsTornAtTheEdge() throws {
        // Two metres of a straight edge down the middle of the picture, and everything west of it is dug.
        var terrain = Self.ground { _ in }
        for j in 112...144 {
            for i in 112..<128 { terrain.earth[i, j] = -0.03 }
        }
        let seen = try look(terrain, wide: 2, isPlain: true), across = Picture.across
        var ends: [Double] = []
        for row in 0..<across {
            let last = (0..<across).last { Self.isEarth(seen.dots[row * across + $0]) }
            ends.append(seen.place(row * across + (last ?? 0)).x)
        }
        let middle = ends.reduce(0, +) / Double(ends.count), off = ends.map { abs($0 - middle) }
        #expect(abs(middle - -0.125) < 0.12, "\(middle) m")
        #expect(off.reduce(0, +) / Double(off.count) > 0.02, "\(off.reduce(0, +) / Double(off.count)) m")
        #expect((off.max() ?? 1) < 0.3, "\(off.max() ?? 1) m")
    }

    /// The sides of a hole are as steep as the rock is. They are earth like all of it, and so are the lumps that lie on them.
    @Test func aSteepSideIsNoRock() throws {
        for deep in [0.9, -0.9] {
            let seen = try look(Self.ground { $0.dig(Self.middle, deep: deep) }, isPlain: true)
            #expect(seen.rock(0..<1.6) == 0, "\(seen.rock(0..<1.6)) of it, \(deep) m deep")
        }
        // Nor where the turf is torn above one: a hundred metres of that, side by side.
        var trenches = Self.ground { _ in }
        for j in 100...156 {
            for i in 100...156 {
                let deep = 0.9 - abs((Double(i) / 4).truncatingRemainder(dividingBy: 3) - 1.5)
                if deep > 0 { trenches.earth[i, j] = -deep }
            }
        }
        let torn = try look(trenches, wide: 12, isPlain: true)
        #expect(torn.rock(0..<6) == 0, "\(torn.rock(0..<6)) of it")
        #expect((0.4...0.8).contains(torn.earth(0..<6)), "\(torn.earth(0..<6))")
        // Where there was rock before, there is.
        let cliff = try look(Ground.drawn(seaLevel: 1) { x, _ in 18 + x }, isPlain: true)
        #expect(cliff.rock(0..<1.6) > 0.9)
    }

    /// Down in a hole there is less of the sky to give any light.
    @Test func itIsDarkerInAHoleThanOnLevelGround() throws {
        let hole = try look(Self.ground { $0.dig(Self.middle, deep: 0.6, flat: 0.1) }).mean(0..<0.15), level = try look(Self.ground { $0.dig(Self.middle, deep: 0.6, flat: 4) }).mean(0..<0.15)
        #expect(hole.sum() < level.sum() * 0.75, "\(hole) and \(level)")
        #expect(hole.sum() > level.sum() * 0.25, "\(hole) and \(level)")
    }

    /// Brown, next to a meadow that is not.
    @Test func earthIsBrown() throws {
        let seen = try look(Self.ground { $0.dig(Self.middle, deep: 0.3, flat: 0.6) }), earth = seen.mean(0..<0.5), meadow = seen.mean(1.3..<1.6)
        #expect(earth.x > earth.y * 1.15 && earth.y > earth.z * 1.15, "\(earth)")
        #expect(earth.x / earth.y > meadow.x / meadow.y * 1.15, "\(earth) and \(meadow)")
        #expect(earth.x < earth.z * 3, "and not orange: \(earth)")
    }

    /// Under the sand of a beach there is sand. It is damp, and that is all there is to it.
    @Test func whatIsDugUpOnABeachIsSand() throws {
        let seen = try look(Self.ground(isBeach: true) { $0.dig(Self.middle, deep: 0.3, flat: 0.6) }), dug = seen.mean(0..<0.5), beach = seen.mean(1.3..<1.6)
        #expect((0.3...0.75).contains(dug.sum() / beach.sum()), "\(dug) and \(beach)")
        #expect((0.85...1.3).contains(dug.x / dug.z / (beach.x / beach.z)), "\(dug) and \(beach)")
    }

    /// Who builds on ground that they have made level has leaves on the floor like everybody.
    @Test func thereAreLeavesOnAFloorThatLiesOnIt() throws {
        let level = Self.ground { $0.dig(Self.middle, deep: 0.1, flat: 1.6) }, floor = Floor(middle: SIMD2<Float>(Self.middle), side: SIMD2(0.8, 0), deep: 0.8)
        #expect(try look(level, isPlain: true).earth(0..<0.4) > 0.99)
        #expect(try look(level, isPlain: true, floors: [floor]).earth(0..<0.4) == 0)
    }
}
