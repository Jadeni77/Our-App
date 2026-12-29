import SceneKit
import simd

/// The deer of the island, to be seen.
final class WildlifeNodes {
    let root = SCNNode()
    let coat: SCNMaterial
    let bodies: [DeerBody]
    /// Whose they are.
    private let ids: [Int]

    /// - Parameter deer: all that there can ever be.
    /// - Returns: `nil` if there is no picture of one of them. The island has none then.
    init?(_ deer: [Deer], in bundle: Bundle) {
        var models: [Deer.Kind: DeerModel] = [:]
        for kind in Set(deer.map(\.kind)) {
            guard let model = DeerModel(kind, in: bundle) else { return nil }
            models[kind] = model
        }
        let coat = Coat.material(in: bundle)
        self.coat = coat
        ids = deer.map(\.id)
        bodies = deer.compactMap { one in models[one.kind].map { DeerBody($0, paint: coat, startingAt: Double(one.id) * 1.37) } }
        for body in bodies { root.addChildNode(body.node) }
    }

    func body(of id: Int) -> DeerBody? { ids.firstIndex(of: id).map { bodies[$0] } }

    /// Those, and none of the others.
    /// - Returns: what there is to hear of them, and where.
    @discardableResult
    func show(_ deer: [Deer], seconds: Double, eye: SIMD3<Float>, ground: (SIMD2<Double>) -> Double) -> [(what: Noise, at: SIMD2<Double>)] {
        zip(ids, bodies).compactMap { id, body in
            guard let one = deer.first(where: { $0.id == id }) else {
                body.node.isHidden = true
                return nil
            }
            return body.live(one, seconds: seconds, eye: eye, ground: ground).map { ($0, one.place) }
        }
    }

    /// One of each kind with either skin, there, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        for body in bodies { body.rehearse(at: place) }
    }
}
