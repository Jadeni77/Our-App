import SceneKit
import simd

/// The hares of the island, to be seen.
final class HareNodes {
    let root = SCNNode()
    /// What the ones that sit and the ones that do not are painted with. The light of the hour gets at both.
    let fur: (sits: SCNMaterial, runs: SCNMaterial)
    /// In the order of `Hares.all`.
    let bodies: [HareBody]

    /// - Returns: `nil` if there are no pictures of one. The island has none then.
    init?(_ hares: [Hare], in bundle: Bundle) {
        guard let model = HareModel(in: bundle) else { return nil }
        let paint = (sits: Fur.material("hare-sits", in: bundle), runs: Fur.material("hare-runs", in: bundle))
        fur = paint
        bodies = hares.map { HareBody(model, paint: paint, startingAt: Double($0.id) * 0.86) }
        for body in bodies { root.addChildNode(body.node) }
    }

    /// - Parameter held: where the one is that somebody has in their hands.
    func show(_ hares: [Hare], seconds: Double, eye: SIMD3<Float>, held: (what: Catch, at: simd_float4x4)?, on ground: (SIMD2<Double>) -> Double) {
        for (hare, body) in zip(hares, bodies) { body.live(hare, seconds: seconds, eye: eye, held: held?.what == .hare(hare.id) ? held?.at : nil, on: ground) }
    }

    /// How somebody takes hold of one that lies there: by its body, with a hand on either side.
    func grasp(of id: Int) -> Grasp { Grasp(node: bodies[id].node, at: SIMD3(-0.032, 0.067, -0.05), along: nil, half: SIMD3(0.062, 0.05, 0.09)) }

    /// Every one of them, with both bodies and all of their skins, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
