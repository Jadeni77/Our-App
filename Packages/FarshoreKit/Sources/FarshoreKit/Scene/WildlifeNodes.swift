import SceneKit
import simd

/// The deer of the island, to be seen.
final class WildlifeNodes {
    let root = SCNNode()
    let coat: SCNMaterial
    let bodies: [DeerBody]

    /// - Returns: `nil` if there is no picture of one of them. The island has none then.
    init?(_ deer: [Deer], in bundle: Bundle) {
        var models: [Deer.Kind: DeerModel] = [:]
        for kind in Set(deer.map(\.kind)) {
            guard let model = DeerModel(kind, in: bundle) else { return nil }
            models[kind] = model
        }
        let coat = Coat.material(in: bundle)
        self.coat = coat
        bodies = deer.compactMap { one in models[one.kind].map { DeerBody($0, paint: coat, startingAt: Double(one.id) * 1.37) } }
        for body in bodies { root.addChildNode(body.node) }
    }

    /// - Returns: which of them have just come down on their forelegs, running.
    @discardableResult
    func show(_ deer: [Deer], seconds: Double, eye: SIMD3<Float>, ground: (SIMD2<Double>) -> Double) -> [Deer] {
        zip(deer, bodies).filter { one, body in body.live(one, seconds: seconds, eye: eye, ground: ground) }.map(\.0)
    }

    /// One of each kind with either skin, there, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
