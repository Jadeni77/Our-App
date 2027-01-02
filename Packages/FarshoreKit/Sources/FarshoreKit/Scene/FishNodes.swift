import SceneKit
import simd

/// The fish round the island, to be seen.
///
/// There are far more of them than anybody ever has near them. So these are only bodies, and whichever fish are there right now have them.
final class FishNodes {
    let root = SCNNode()
    let bodies: [FishBody]
    /// As many as there can be near somebody: those of three schools, and the one that only comes by.
    static let most = 3 * FishRules.school + 1

    /// - Returns: `nil` if there are no pictures of one. The island has none then.
    init?(in bundle: Bundle) {
        guard let kit = FishKit(in: bundle) else { return nil }
        bodies = (0..<Self.most).map { _ in FishBody(kit) }
        for body in bodies { root.addChildNode(body.node) }
    }

    /// - Parameter sea: how high it stands there right now, and how deep it is.
    func show(_ fish: [Fish], eye: SIMD3<Float>, sea: (SIMD2<Double>) -> (high: Double, deep: Double)) {
        let from = SIMD2(Double(eye.x), Double(eye.z)), here = fish.filter { $0.doing != .isGone && simd_distance($0.place, from) < FishRules.seen }
        for (n, body) in bodies.enumerated() {
            body.node.isHidden = n >= here.count
            if n < here.count { body.live(here[n], eye: eye, sea: sea(here[n].place)) }
        }
    }

    /// Every one of them, in both of its shapes, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}

/// What there is to be seen of one fish. `Shoals` says where it is and what it is about.
final class FishBody {
    let node = SCNNode(), near: SCNNode, far: SCNNode
    /// What it is painted with, and how dark the sea is where it is.
    let paint: SCNMaterial, dark: SCNMaterial
    /// Metres. Farther off than that it has fewer corners.
    static let full: Float = 9

    init(_ kit: FishKit) {
        let one = kit.swimmer()
        (near, far, paint, dark) = (SCNNode(geometry: one.near), SCNNode(geometry: one.far), one.paint, one.dark)
        for part in [near, far] {
            let again = SCNNode(geometry: part.geometry?.copy() as? SCNGeometry)
            again.geometry?.materials = [dark]
            again.castsShadow = false
            // After the sea. And a hair's breadth bigger, or it would be a matter of luck which of the two is in front.
            again.renderingOrder = 60
            again.simdScale = SIMD3(repeating: 1.02)
            part.addChildNode(again)
            node.addChildNode(part)
        }
    }

    /// Where one is that swims there, with the sea so high.
    static func lie(of fish: Fish, sea high: Double) -> simd_float4x4 {
        let turn = simd_quatf(angle: Float(fish.heading), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -Float(fish.pitch), axis: SIMD3(1, 0, 0))
        var lie = simd_float4x4(turn)
        lie.columns.3 = SIMD4(Float(fish.place.x), Float(high - fish.under), Float(fish.place.y), 1)
        return lie
    }
    /// Its mouth, from its middle.
    static let mouth = SIMD3<Float>(0, 0, FishKit.ahead)

    func live(_ fish: Fish, eye: SIMD3<Float>, sea: (high: Double, deep: Double)) {
        show(Self.lie(of: fish, sea: sea.high), sweep: fish.sweep, beat: fish.beat, bend: fish.bend, eye: eye, sea: sea)
    }

    /// - Parameters:
    ///   - sweep: how far its tail goes to either side, and `beat` where in that it is.
    ///   - bend: how far all of it is bent: see `Shaders.fishShape`.
    func show(_ lie: simd_float4x4, sweep: Double, beat: Double, bend: Double, eye: SIMD3<Float>, sea: (high: Double, deep: Double)) {
        node.simdTransform = lie
        let isNear = simd_distance(node.simdPosition, eye) < Self.full
        (near.isHidden, far.isHidden) = (!isNear, isNear)
        for part in [paint, dark] { part.setValue(NSValue(scnVector4: SCNVector4(sweep, beat, bend, 0)), forKey: "fishBend") }
        dark.setValue(NSValue(scnVector4: SCNVector4(sea.high, sea.deep, 0, 0)), forKey: "fishIn")
    }

    /// Small, there, and in both of its shapes, for a picture that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
        for part in [node, near, far] { part.isHidden = false }
    }
}
