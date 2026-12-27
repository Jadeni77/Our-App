import SceneKit
import simd

/// Shows where logs would go, before they are there: a whole shelter while somebody is about to begin one, and the
/// place of the next log in every one that is not done, for whoever has one on their shoulder. And, while they are
/// about to take one out again, which of them that is.
///
/// What there is to see is the log itself, see through and with a bright edge, and as it will lie there in the end.
final class Outlines: SCNNode {
    /// Which of them that is: the so many-eth of a shelter that there is not yet, or the next one or the last one of that shelter.
    enum Of: Hashable { case new(Int), next(UUID), last(UUID) }
    /// - Parameter clear: how well it is to be seen, 0 to 1.
    struct Outline { let of: Of, log: Logs.Log, lie: simd_float4x4, clear: Double }

    private struct Shown { let node: SCNNode, shape: SCNGeometry; var seen: Double }
    private var shown: [Of: Shown] = [:]
    /// What all of them are made of.
    let glass = Outlines.glass()
    private let sample = SCNNode()
    /// How fast they come and go.
    private static let rate = 9.0

    override init() {
        super.init()
        sample.castsShadow = false
        sample.isHidden = true
        addChildNode(sample)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// One picture. What was there and is not any more fades away where it was.
    /// - Parameter light: how much of it falls on the ground, 1 by day. At night they would blind anybody.
    func show(_ outlines: [Outline], light: Float, _ dt: Double) {
        var gone = Set(shown.keys)
        for outline in outlines {
            gone.remove(outline.of)
            if shown[outline.of]?.shape !== outline.log.shape {
                let was = shown[outline.of], node = SCNNode(geometry: copy(of: outline.log.shape))
                was?.node.removeFromParentNode()
                node.renderingOrder = 60
                node.castsShadow = false
                addChildNode(node)
                shown[outline.of] = Shown(node: node, shape: outline.log.shape, seen: was?.seen ?? 0)
            }
            shown[outline.of]!.node.simdTransform = outline.lie
            fade(outline.of, to: outline.clear, dt)
        }
        for of in gone {
            fade(of, to: 0, dt)
            guard shown[of]!.seen < 0.01 else { continue }
            shown.removeValue(forKey: of)?.node.removeFromParentNode()
        }
        glass.setValue(SCNVector4(0.972, 0.945, 0.898, 0.35 + 0.65 * min(light, 1)), forKey: "outlineLight")
    }

    private func fade(_ of: Of, to clear: Double, _ dt: Double) {
        shown[of]!.seen += (clear - shown[of]!.seen) * (1 - exp(-dt * Self.rate))
        shown[of]!.node.opacity = CGFloat(shown[of]!.seen)
    }

    /// The same shape, made of glass. As one of its own: what a log is made of belongs to the geometry of it.
    private func copy(of shape: SCNGeometry) -> SCNGeometry {
        if let known = shown.values.first(where: { $0.shape === shape })?.node.geometry { return known }
        let copy = SCNGeometry(sources: shape.sources, elements: shape.elements)
        copy.materials = [glass]
        return copy
    }

    /// Dark where one looks right at it and bright at the edge, so that it can be told from sand as well as from a wood in the evening.
    private static func glass() -> SCNMaterial {
        let glass = SCNMaterial()
        glass.lightingModel = .constant
        glass.blendMode = .alpha
        glass.writesToDepthBuffer = false
        glass.shaderModifiers = [.geometry: Shaders.outlineShape, .fragment: Shaders.outline]
        return glass
    }

    /// Something of glass, there, for the pictures that nobody sees: the first one takes longer than there is time for.
    func rehearse(_ shape: () -> SCNGeometry, at place: SIMD3<Float>) {
        sample.geometry = sample.geometry ?? copy(of: shape())
        sample.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
        sample.isHidden = false
    }

    /// Another day.
    func settle() {
        for it in shown.values { it.node.removeFromParentNode() }
        shown = [:]
        sample.isHidden = true
    }
}
