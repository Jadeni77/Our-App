import SceneKit
import simd

/// The bones of an animal with its skin on them, once as it is seen from near by and once from far off.
final class Pelt {
    let root = SCNNode(), bones: [SCNNode], near: SCNNode, far: SCNNode
    private let figure: Figure
    /// Those of its bones that go to and fro besides turning.
    private let slides: [Int]

    /// - Parameter room: all the space that it ever takes up, whatever it does.
    init(_ figure: Figure, _ pattern: Skin.Pattern, _ paint: SCNMaterial, within room: (SCNVector3, SCNVector3)) {
        (self.figure, bones) = (figure, Skin.bones(of: figure))
        slides = figure.bones.indices.filter { figure.bones[$0].slide != nil }
        (near, far) = (pattern.skin("near", paint, on: bones, within: room), pattern.skin("far", paint, on: bones, within: room))
        far.isHidden = true
        for part in [bones[0], near, far] { root.addChildNode(part) }
    }

    func wear(_ pose: Figure.Pose) {
        bones[0].simdPosition = pose.hips
        for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
        for i in slides { bones[i].simdPosition = pose.offset(of: i, in: figure.bones) }
    }

    /// How much it has of the other shape that there is of it, 0 to 1.
    var other = 0.0 {
        didSet { if other != oldValue { for skin in [near, far] { skin.morpher?.setWeight(other, forTargetAt: 0) } } }
    }

    /// Nearer than `full` it has all of its corners, and it gets them back when it is nearer than `again`.
    func show(from away: Float, full: Float, again: Float) {
        (near.isHidden, far.isHidden) = away < (near.isHidden ? again : full) ? (false, true) : (true, false)
    }
}
