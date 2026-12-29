import SceneKit
import simd

/// The gulls of the island, to be seen.
final class GullNodes {
    let root = SCNNode()
    /// What the ones that stand and the ones that fly are painted with. The light of the hour gets at both.
    let plumage: (stands: SCNMaterial, flies: SCNMaterial)
    /// In the order of `Gulls.all`. None of them is ever gone for good.
    let bodies: [GullBody]

    /// - Returns: `nil` if there are no pictures of one. The island has none then.
    init?(_ gulls: [Gull], in bundle: Bundle) {
        guard let model = GullModel(in: bundle) else { return nil }
        let paint = (stands: Plumage.material("gull-stands", in: bundle), flies: Plumage.material("gull-flies", in: bundle))
        plumage = paint
        bodies = gulls.map { GullBody(model, paint: paint, startingAt: Double($0.id) * 2.3) }
        for body in bodies { root.addChildNode(body.node) }
    }

    func show(_ gulls: [Gull], seconds: Double, eye: SIMD3<Float>) {
        for (gull, body) in zip(gulls, bodies) { body.live(gull, seconds: seconds, eye: eye) }
    }

    /// Every one of them, standing and with its wings open, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
