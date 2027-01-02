import Foundation
import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What is drawn of a rod and its cord, against what is said of it: both are bent while they are drawn.
@MainActor @Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct TackleTests {
    /// Somebody's rod, as they stand there and wait for a fish, and its cord with the float in the water.
    private static let lie: simd_float4x4 = {
        var lie = simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(SIMD3(0.1, 0.35, 0.94))))
        lie.columns.3 = SIMD4(-0.1, 1.3, 0.16, 1)
        return lie
    }()
    private static func cord(_ end: Cord.End, hard: Float = 0) -> Cord {
        var cord = Cord()
        _ = cord.step(1 / 60, rod: lie, .rod)
        for _ in 0..<240 { _ = cord.step(1 / 60, rod: lie, end, hard: hard) }
        return cord
    }

    /// A picture of that in white on black, and where in it something would be.
    private func drawn(_ node: SCNNode, _ shape: String, from eye: SIMD3<Float>, to middle: SIMD3<Float>, dots: Int = 1200) throws -> (isWhite: (SIMD3<Float>, Int) -> Bool, count: Int) {
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), camera = SCNNode()
        let geometry = try #require(node.geometry?.copy() as? SCNGeometry), white = SCNMaterial(), old = try #require(node.geometry?.firstMaterial)
        white.lightingModel = .constant
        white.emission.contents = CGColor(gray: 1, alpha: 1)
        white.isDoubleSided = true
        white.shaderModifiers = [.geometry: shape]
        for key in ["rodBend", "cordFloat", "cordHook", "cordBelly"] where shape.contains(key) { white.setValue(old.value(forKey: key), forKey: key) }
        geometry.materials = [white]
        let again = SCNNode(geometry: geometry)
        (again.simdTransform, again.boundingBox) = (node.simdWorldTransform, (SCNVector3(-9, -9, -9), SCNVector3(9, 9, 9)))
        scene.background.contents = CGColor(gray: 0, alpha: 1)
        camera.camera = SCNCamera()
        (camera.camera!.fieldOfView, camera.camera!.zNear) = (40, 0.1)
        for each in [camera, again] { scene.rootNode.addChildNode(each) }
        camera.simdPosition = eye
        camera.simdLook(at: middle, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        (renderer.scene, renderer.pointOfView) = (scene, camera)
        SCNTransaction.flush()
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: dots, height: dots), antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: dots * dots * 4)
        CGContext(data: &bytes, width: dots, height: dots, bitsPerComponent: 8, bytesPerRow: dots * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: dots, height: dots))
        let view = camera.simdWorldTransform.inverse, scale = Float(dots) / 2 / tan(20 * .pi / 180), count = stride(from: 0, to: bytes.count, by: 4).filter { bytes[$0] > 127 }.count
        return ({ place, off in
            let at = view * SIMD4(place, 1), x = Int((Float(dots) / 2 + at.x / -at.z * scale).rounded(.down)), y = Int((Float(dots) / 2 - at.y / -at.z * scale).rounded(.down))
            for dy in -off...off {
                for dx in -off...off where (0..<dots).contains(x + dx) && (0..<dots).contains(y + dy) && bytes[((y + dy) * dots + x + dx) * 4] > 127 { return true }
            }
            return false
        }, count)
    }

    /// **The rod is bent as far as `Rod.bent` says**, which is where its cord begins, and not at all where hands have it.
    @Test(arguments: [.zero, [0.3, 0, 0.2], [-0.55, 0, 0.1]] as [SIMD3<Float>]) func theRodIsBentAsFarAsIsSaid(_ bend: SIMD3<Float>) throws {
        let node = SCNNode(geometry: Rod.bare.geometry()), paint = SCNMaterial()
        paint.setValue(NSValue(scnVector4: SCNVector4(SIMD4(bend, 0))), forKey: "rodBend")
        node.geometry?.materials = [paint]
        let picture = try drawn(node, Shaders.rodShape, from: SIMD3(0, 1.1, 4), to: SIMD3(0, 1.1, 0)), tip = Rod.end + Rod.bent(bend, along: SIMD3(0, 1, 0))
        #expect(picture.isWhite(tip - SIMD3(0, 0.004, 0), 2), "there is nothing at \(tip)")
        #expect(!picture.isWhite(tip + simd_normalize(SIMD3(bend.x, 0.6, 0)) * 0.03, 3), "and it goes on after that")
        // Their hands have it as it was. A finger's breadth there would be a gap in them.
        let straight = try drawn(SCNNode(geometry: Rod.bare.geometry()), "", from: SIMD3(0, 1.1, 4), to: SIMD3(0, 1.1, 0))
        let moved = ([0.02, Rod.left, 0.18, Rod.right] as [Float]).map { up in (-15...15).filter { picture.isWhite(SIMD3(Float($0) * 0.002, up, 0), 0) != straight.isWhite(SIMD3(Float($0) * 0.002, up, 0), 0) }.count }
        #expect(moved.max()! < 2 && picture.isWhite(SIMD3(0, Rod.right, 0), 1), "it is bent where they have it: \(moved)")
        #expect(bend == .zero || !picture.isWhite(Rod.end, 4), "it is not straight any more")
        // It is as long as before.
        var long: Float = 0, last = SIMD3<Float>(0, Rod.stiff, 0)
        for n in 1...200 {
            let t = Float(n) / 200, now = SIMD3(0, Rod.stiff + (Rod.long - Rod.stiff) * t, 0) + bend * pow(t, Rod.limber) - SIMD3(0, Rod.less * simd_length_squared(bend) * pow(t, 2 * Rod.limber - 1), 0)
            long += simd_distance(now, last)
            last = now
        }
        #expect(abs(long - (Rod.long - Rod.stiff)) < 0.012, "\(long) m of it, and not \(Rod.long - Rod.stiff)")
        #expect(simd_distance(last, SIMD3(0, Rod.long, 0) + Rod.bent(bend, along: SIMD3(0, 1, 0))) < 1e-4)
    }

    /// **The cord goes from the tip of the rod to the float, and on to the hook**, and wherever somebody looks at it from, there is no gap in it.
    @Test(arguments: [(SIMD3(-4, 2, 2), 1200), (SIMD3(-0.6, 2.4, -3.4), 1200), (SIMD3(-9, 3, 3), 500)] as [(SIMD3<Float>, Int)]) func theCordGoesAllTheWay(from eye: SIMD3<Float>, dots: Int) throws {
        let spot = SIMD3<Float>(0.2, 0, 4.9), cord = Self.cord(.water(spot)), tackle = Tackle(SCNMaterial())
        tackle.show(cord, sea: -1, eye: eye)
        let picture = try drawn(tackle.string, Shaders.cordShape, from: eye, to: SIMD3(0, 1, 3), dots: dots), way = cord.float - cord.tip
        #expect(cord.belly.y < -0.15, "it is not tight: \(cord.belly)")
        var gaps: [Float] = []
        for n in 1..<120 {
            let t = Float(n) / 120
            if !picture.isWhite(cord.tip + way * t + cord.belly * (4 * t * (1 - t)), 1) { gaps.append(t) }
            if !picture.isWhite(simd_mix(cord.float, cord.hook, SIMD3(repeating: t)), 1) { gaps.append(1 + t) }
        }
        #expect(gaps.isEmpty, "nothing of it at \(gaps)")
        // It is a cord, and no rope.
        #expect(picture.count < dots * 5, "\(picture.count) dots of it")
        #expect(!picture.isWhite(cord.tip + way * 0.5, 2), "and not straight to there")
    }

    /// **What there is too much of it lies on the water**, and goes down to the float only where that is.
    @Test func itLiesOnTheWater() throws {
        let spot = SIMD3<Float>(0.2, 0, 3.9), cord = Self.cord(.water(spot)), tackle = Tackle(SCNMaterial()), way = cord.float - cord.tip
        tackle.show(cord, sea: 0, eye: .zero)
        let picture = try drawn(tackle.string, Shaders.cordShape, from: SIMD3(-4, 1, 2.5), to: SIMD3(0, 0.6, 2.5))
        let under = (1..<100).map { n -> SIMD3<Float> in
            let t = Float(n) / 100
            return cord.tip + way * t + cord.belly * (4 * t * (1 - t))
        }.filter { $0.y < -0.06 && simd_distance($0, cord.float) > 0.25 }
        try #require(under.count > 4, "all of it is over the water anyway")
        let (still, off) = (under.filter { picture.isWhite($0, 1) }, under.filter { !picture.isWhite(SIMD3($0.x, 0.004, $0.z), 2) })
        #expect(still.isEmpty && off.isEmpty, "\(under.count) of them: in the water \(still), not on it \(off)")
    }

    /// The float is where it is said to be, with its feather up, and the hook hangs under it. With all of it bound to the rod there is nothing to be seen of it.
    @Test func theyAreWhereTheyAreSaidToBe() {
        let spot = SIMD3<Float>(0.2, 0, 4.9), cord = Self.cord(.water(spot)), tackle = Tackle(SCNMaterial())
        #expect(tackle.root.isHidden)
        tackle.show(cord, sea: 0, eye: SIMD3(0, 2, -3))
        #expect(!tackle.root.isHidden)
        for (node, place, up) in [(tackle.float, cord.float, cord.up), (tackle.hook, cord.hook, simd_normalize(cord.float - cord.hook))] {
            let lie = node.simdWorldTransform
            #expect(simd_distance(simd_make_float3(lie.columns.3), place) < 1e-5 && simd_distance(simd_make_float3(lie.columns.1), up) < 1e-5, "\(lie)")
        }
        #expect([tackle.float, tackle.hook, tackle.string].allSatisfy { !$0.castsShadow })
        tackle.show(Self.cord(.rod), sea: 0, eye: .zero)
        #expect(tackle.root.isHidden)
    }

    /// The feather is as wide as it is for whoever looks at it, wherever from: seen from its edge it would be a line and no more.
    @Test func theFeatherIsSeenFromItsFlatSide() {
        let spot = SIMD3<Float>(0.2, 0, 4.9), cord = Self.cord(.water(spot)), tackle = Tackle(SCNMaterial()), feather = Rod.float.points.filter { $0.y > 0.08 }
        var (wide, off) = (Float.infinity, Float(0))
        for turn in stride(from: Float(0), to: 2 * .pi, by: 0.4) {
            let eye = spot + SIMD3(sin(turn) * 5, 1.7, cos(turn) * 5)
            tackle.show(cord, sea: 0, eye: eye)
            let lie = tackle.float.simdTransform, right = simd_normalize(simd_cross(spot - eye, SIMD3(0, 1, 0)))
            let across = feather.map { simd_dot(simd_make_float3(lie * SIMD4($0, 1)), right) }
            wide = min(wide, (across.max() ?? 0) - (across.min() ?? 0))
            off = max(off, simd_distance(simd_make_float3(lie.columns.1), cord.up), abs(simd_determinant(lie) - 1))
        }
        #expect(wide > 0.03, "\(wide) m of it")
        #expect(off < 1e-4)
    }

    /// **On their back a rod has its float bound to it, and in their hands it is a stick that bends.**
    @Test func theFloatIsOffItInTheirHands() throws {
        let somebody = try Handy(.woman, tools: Set(Tool.allCases)), harness = somebody.harness, whole = harness.rod.geometry
        func given() -> SIMD4<Float>? { (harness.rod.geometry?.firstMaterial?.value(forKey: "rodBend") as? NSValue).map { SIMD4<Float>($0.scnVector4Value) } }
        #expect(harness.bent == nil && given() == .zero)
        harness.bent = .zero
        let bare = harness.rod.geometry
        #expect(bare !== whole && bare?.materials.count == 1, "the float is off it")
        harness.bent = SIMD3(0.2, 0, 0.1)
        #expect(harness.rod.geometry === bare && given() == SIMD4(0.2, 0, 0.1, 0))
        harness.bent = nil
        #expect(harness.rod.geometry === whole && given() == .zero)
    }
}
