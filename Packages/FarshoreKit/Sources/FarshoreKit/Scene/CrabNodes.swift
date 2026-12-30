import SceneKit
import simd

/// The crabs of the island, to be seen.
final class CrabNodes {
    let root = SCNNode()
    /// What all of them are painted with, and their shadows. The light of the hour gets at both.
    let shell: SCNMaterial, shade = Shade.material()
    /// In the order of `Crabs.all`.
    let bodies: [CrabBody]

    /// - Returns: `nil` if there are no pictures of one. The island has none then.
    init?(_ crabs: [Crab], in bundle: Bundle) {
        guard let model = CrabModel(in: bundle) else { return nil }
        let paint = Shell.material(in: bundle), sheet = Shade.sheet(shade)
        shell = paint
        bodies = crabs.map { CrabBody(model, paint: paint, shade: sheet, startingAt: Double($0.id) * 1.7) }
        for body in bodies { root.addChildNode(body.node) }
    }

    /// - Parameter held: where the one is that somebody has in their hand.
    func show(_ crabs: [Crab], seconds: Double, eye: SIMD3<Float>, held: (what: Catch, at: simd_float4x4)?, on ground: (SIMD2<Double>) -> Double) {
        for (crab, body) in zip(crabs, bodies) { body.live(crab, seconds: seconds, eye: eye, held: held?.what == .crab(crab.id) ? held?.at : nil, on: ground) }
    }

    /// How somebody takes hold of one: by its shell, with a hand on either side.
    func grasp(of id: Int) -> Grasp { Grasp(node: bodies[id].node, at: SIMD3(0, 0.066, 0), along: nil, half: SIMD3(0.09, 0.03, 0.06)) }

    /// Every one of them, with both of its skins, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
