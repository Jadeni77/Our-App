import SceneKit
import simd

/// The crabs of the island, to be seen.
final class CrabNodes {
    let root = SCNNode()
    /// What all of them are painted with. The light of the hour gets at it.
    let shell: SCNMaterial
    /// In the order of `Crabs.all`.
    let bodies: [CrabBody]

    /// - Returns: `nil` if there are no pictures of one. The island has none then.
    init?(_ crabs: [Crab], in bundle: Bundle) {
        guard let model = CrabModel(in: bundle) else { return nil }
        let paint = Shell.material(in: bundle)
        shell = paint
        bodies = crabs.map { CrabBody(model, paint: paint, startingAt: Double($0.id) * 1.7) }
        for body in bodies { root.addChildNode(body.node) }
    }

    /// - Parameter held: where the one is that somebody has in their hand.
    func show(_ crabs: [Crab], seconds: Double, eye: SIMD3<Float>, held: (id: Int, at: simd_float4x4)?, on ground: (SIMD2<Double>) -> Double) {
        for (crab, body) in zip(crabs, bodies) { body.live(crab, seconds: seconds, eye: eye, held: held?.id == crab.id ? held?.at : nil, on: ground) }
    }

    /// Every one of them, with both of its skins, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
