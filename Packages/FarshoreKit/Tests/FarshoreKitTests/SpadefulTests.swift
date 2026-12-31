import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A load of earth, on a spade and in the air.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct SpadefulTests {
    private static let mesh = Spadeful.mesh, points = mesh.points.map { simd_make_float3(Spade.holds * SIMD4($0, 1)) }

    /// It is on the blade, all of it, and does not hang over the edges.
    @Test func itLiesOnTheStone() {
        let low = Self.points.reduce(Self.points[0], simd_min), high = Self.points.reduce(Self.points[0], simd_max)
        #expect(max(-low.z, high.z) < Spade.wide / 2 + 0.012, "\(low) \(high)")
        #expect(low.y > Spade.head - 0.01 && high.y < Spade.long + 0.012, "\(low) \(high)")
        // As much as somebody would lift with it, and nothing of it comes out under the stone.
        let up = Self.mesh.points.map(\.y)
        #expect(up.max()! > 0.08 && up.max()! < 0.13 && up.min()! > -0.012, "\(up.min()!) to \(up.max()!)")
        let across = Self.mesh.points.map(\.x)
        #expect(across.max()! - across.min()! > Spade.wide * 0.85, "\(across.min()!) to \(across.max()!)")
    }

    /// From above there is earth on it, and no stone to be seen between the lumps.
    @Test func thereIsNoGapInIt() {
        var bare: [SIMD2<Float>] = [], all = 0
        for i in -8...8 {
            for j in -8...8 {
                let at = SIMD2(Float(i) / 8 * 0.075, Float(j) / 8 * 0.092)
                guard simd_length(at / SIMD2(0.075, 0.092)) <= 1 else { continue }
                all += 1
                let isHidden = stride(from: 0, to: Self.mesh.indices.count, by: 3).contains { n in
                    let p = (0..<3).map { Self.mesh.points[Int(Self.mesh.indices[n + $0])] }.map { SIMD2($0.x, $0.z) - at }
                    let turns = [(0, 1), (1, 2), (2, 0)].map { p[$0].x * p[$1].y - p[$0].y * p[$1].x }
                    return turns.allSatisfy { $0 >= 0 } || turns.allSatisfy { $0 <= 0 }
                }
                if !isHidden { bare.append(at) }
            }
        }
        #expect(Double(bare.count) < Double(all) * 0.04, "\(bare)")
        #expect(Self.mesh.indices.count / 3 < 1_800, "\(Self.mesh.indices.count / 3) triangles")
    }

    // MARK: - Drawn

    /// As seen from the side, four metres of it: where every dot of earth is, x along the way it flies and y up.
    private func earth(_ spadeful: Spadeful, on ground: SCNMaterial, _ terrain: Terrain, near middle: SIMD3<Double>) throws -> [SIMD2<Double>] {
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode(), across = 400, wide = 4.0
        let atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
        atmosphere.dress(spadeful.paint)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        (eye.camera!.bloomIntensity, eye.camera!.vignettingIntensity) = (0, 0)
        (eye.camera!.usesOrthographicProjection, eye.camera!.orthographicScale) = (true, wide / 2)
        eye.simdPosition = SIMD3<Float>(middle + SIMD3(0, 0, 6))
        // Behind it there is nothing.
        let wall = SCNNode(geometry: SCNPlane(width: 30, height: 30)), black = SCNMaterial()
        black.lightingModel = .constant
        black.diffuse.contents = CGColor(gray: 0, alpha: 1)
        wall.geometry?.firstMaterial = black
        wall.simdPosition = SIMD3<Float>(middle - SIMD3(0, 0, 3))
        for node in [eye, wall, spadeful.node] { scene.rootNode.addChildNode(node) }
        (renderer.scene, renderer.pointOfView) = (scene, eye)
        atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        var all: [SIMD2<Double>] = []
        for i in 0..<across * across where Int(bytes[i * 4]) + Int(bytes[i * 4 + 1]) + Int(bytes[i * 4 + 2]) > 24 {
            let right = (Double(i % across) + 0.5) / Double(across) - 0.5, up = 0.5 - (Double(i / across) + 0.5) / Double(across)
            all.append(SIMD2(middle.x + right * wide, middle.y + up * wide))
        }
        return all
    }

    /// **All of it goes where `Dig.Load` says**, whichever way the blade was as it left it. That is worked out here, and where every lump is only while it is drawn.
    @Test(arguments: [0, 0.6, -1.1]) func itIsDrawnWhereItIs(_ tilt: Float) throws {
        let terrain = Ground.drawn(seaLevel: 10) { x, _ in x < 4 ? 40 : 50 }, ground = IslandLook.groundMaterial(for: terrain, in: .module), spadeful = Spadeful(like: ground)
        let turn = simd_quatf(angle: tilt, axis: simd_normalize(SIMD3(0.3, 0.2, 1))), from = SIMD3<Double>(31, 52, 32)
        // So that the middle of what is on it is there.
        var spade = simd_float4x4(turn)
        spade.columns.3 = SIMD4(SIMD3<Float>(from) - turn.act(Spade.load), 1)
        let load = Dig.Load(from: from, to: SIMD3(32.3, 51, 32), rising: 2.7)
        var spread: [Double] = []
        for part in [0, 0.3, 0.6, 1] {
            let after = load.seconds * part
            spadeful.lie(on: spade, 1)
            if part > 0 { spadeful.fly(load, after: after) }
            #expect(spadeful.isInTheAir == (part > 0))
            let dots = try earth(spadeful, on: ground, terrain, near: SIMD3(31.6, 52, 32)), middle = dots.reduce(.zero, +) / Double(max(dots.count, 1)), place = load.place(after)
            #expect(dots.count > 60, "\(dots.count) dots at \(after) s")
            #expect(simd_distance(middle, SIMD2(place.x, place.y)) < 0.10, "\(middle), and it is at \(place) after \(after) s")
            spread.append((dots.reduce(0) { $0 + simd_distance_squared($1, middle) } / Double(max(dots.count, 1))).squareRoot())
        }
        // On the blade it holds together, and then it comes apart: more and more, and never all over the place.
        #expect(spread[0] < 0.09 && spread[1] > spread[0] * 1.3 && spread[2] > spread[1] && spread[3] > 0.15 && spread[3] < 0.40, "\(spread)")
    }

    /// From straight above, a load of that kind on ground that somebody has dug and made level: what colour each of the two is, 1 being as bright as
    /// the screen goes, and how much of the load is green.
    private func colors(_ kind: Spadeful.Kind, isBeach: Bool = false) throws -> (load: SIMD3<Double>, ground: SIMD3<Double>, green: Double) {
        var terrain = Ground.drawn(seaLevel: isBeach ? 49 : 10) { x, _ in x < 4 ? 40 : 50 }
        terrain.dig(SIMD2(32, 32), deep: 0.3, flat: 4)
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode(), across = 200, wide = 1.0
        let ground = IslandLook.groundMaterial(for: terrain, in: .module), atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module), spadeful = Spadeful(like: ground)
        atmosphere.dress(spadeful.paint)
        spadeful.kind = kind
        spadeful.lie(on: simd_float4x4(translation: SIMD3(32, 49.7, 32)) * Spade.holds.inverse, 1)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        (eye.camera!.bloomIntensity, eye.camera!.vignettingIntensity) = (0, 0)
        (eye.camera!.usesOrthographicProjection, eye.camera!.orthographicScale) = (true, wide / 2)
        (eye.simdPosition, eye.simdEulerAngles.x) = (SIMD3(32, 60, 32), -.pi / 2)
        for node in [eye, spadeful.node, TerrainNode(terrain: terrain, material: ground)] { scene.rootNode.addChildNode(node) }
        (renderer.scene, renderer.pointOfView) = (scene, eye)
        atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: eye)
        atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .multisampling4X).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: try #require(CGColorSpace(name: CGColorSpace.sRGB)),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        var all = [(sum: SIMD3<Double>.zero, count: 0.0), (.zero, 0)], green = 0.0
        for i in 0..<across * across {
            let away = simd_length(SIMD2(Double(i % across), Double(i / across)) + 0.5 - Double(across) / 2) * wide / Double(across)
            // It is about two hands wide, and right beside it the ground is in its shade.
            guard away < 0.06 || away > 0.35 else { continue }
            let dot = SIMD3((0..<3).map { pow(Double(bytes[i * 4 + $0]) / 255, 2.2) }), part = away < 0.06 ? 0 : 1
            all[part] = (all[part].sum + dot, all[part].count + 1)
            if part == 0, dot.y > dot.x { green += 1 }
        }
        return (all[0].sum / all[0].count, all[1].sum / all[1].count, green / all[0].count)
    }

    /// **It is the earth that it comes from**: as brown as it is in the ground, and as bright. On a beach it is sand, and with the first load there is
    /// some of what grew there on it.
    @Test func itIsTheEarthThatItComesFrom() throws {
        let earth = try colors(Spadeful.Kind(low: 0.75)), sand = try colors(Spadeful.Kind(sand: 1, low: 0.75), isBeach: true), turf = try colors(Spadeful.Kind(turf: 1))
        // The tops of its lumps are in the sun.
        for (load, ground, _) in [earth, sand] {
            #expect((0.9...1.9).contains(load.sum() / ground.sum()), "\(load), and the ground is \(ground)")
            #expect((0.85...1.25).contains(load.x / load.z / (ground.x / ground.z)), "\(load), and the ground is \(ground)")
        }
        #expect(sand.load.sum() > earth.load.sum() * 1.5, "\(sand.load) and \(earth.load)")
        #expect(turf.green > 0.25 && turf.green < 0.8 && earth.green < 0.02, "\(turf.green) of it, and \(earth.green) of what is from farther down")
    }

    /// As it comes out of the ground there is more and more of it. Without any there is nothing to be seen.
    @Test func thereIsMoreAndMoreOfIt() throws {
        let terrain = Ground.drawn(seaLevel: 10) { x, _ in x < 4 ? 40 : 50 }, ground = IslandLook.groundMaterial(for: terrain, in: .module), spadeful = Spadeful(like: ground)
        #expect(spadeful.node.isHidden)
        var spade = matrix_identity_float4x4, many: [Int] = []
        spade.columns.3 = SIMD4(32, 51, 32, 1)
        for much in [0, 0.5, 1] as [Float] {
            spadeful.lie(on: spade, much)
            #expect(spadeful.much == much && spadeful.node.isHidden == (much == 0))
            many.append(try earth(spadeful, on: ground, terrain, near: SIMD3(32, 52, 32)).count)
        }
        #expect(many[0] == 0 && many[1] > 30 && Double(many[2]) > Double(many[1]) * 3, "\(many)")
        spadeful.hide()
        #expect(spadeful.node.isHidden && spadeful.much == 0)
    }
}
