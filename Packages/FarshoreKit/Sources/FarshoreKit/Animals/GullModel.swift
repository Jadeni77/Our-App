import Foundation
import SceneKit

/// What all the gulls have in common. It is read once, however many of them there are.
///
/// It has two bodies: one stands, with its wings folded, and one flies. There is no bending the one until it is the other.
final class GullModel {
    let stands: Figure, flies: Figure
    let stand: Figure.Clip, alert: Figure.Clip, walk: Figure.Clip, peck: Figure.Clip, call: Figure.Clip, spring: Figure.Clip
    let flap: Figure.Clip, climb: Figure.Clip, glide: Figure.Clip, brake: Figure.Clip, spread: Figure.Clip

    private let patterns: (stands: Skin.Pattern, flies: Skin.Pattern)
    /// The points of the one that flies which are on its feet.
    private let toes: [Int]

    init?(in bundle: Bundle) {
        guard let stands = Figure(named: "gull-stands", in: bundle), let flies = Figure(named: "gull-flies", in: bundle),
              let stand = stands.clips["stand"], let alert = stands.clips["alert"], let walk = stands.clips["walk"], let peck = stands.clips["peck"],
              let call = stands.clips["call"], let spring = stands.clips["spring"], let flap = flies.clips["flap"], let climb = flies.clips["climb"],
              let glide = flies.clips["glide"], let brake = flies.clips["brake"], let spread = flies.clips["spread"] else { return nil }
        (self.stands, self.flies) = (stands, flies)
        (self.stand, self.alert, self.walk, self.peck, self.call, self.spring) = (stand, alert, walk, peck, call, spring)
        (self.flap, self.climb, self.glide, self.brake, self.spread) = (flap, climb, glide, brake, spread)
        patterns = (Skin.Pattern(stands), Skin.Pattern(flies))
        toes = flies.points.indices.filter { point in
            (0..<4).contains { flies.weights[point][$0] > 0.5 && flies.bones[Int(flies.holds[point][$0])].name.hasPrefix("toes") }
        }
    }

    /// How far its toes are below the middle of its body when it is held like that, with its wings open.
    func reach(_ pose: Figure.Pose) -> Float {
        let joints = flies.joints(of: pose)
        return -toes.reduce(Float(0)) { min($0, flies.skin($1, joints).y) }
    }

    /// What it turns its head with, and how much of that each of them does.
    static func neck(of figure: Figure) -> [(bone: Int, share: Float)] {
        [("neck1", 0.25), ("neck2", 0.30), ("head", 0.45)].compactMap { name, share in figure.bone(name).map { ($0, share) } }
    }

    func skin(_ name: String, _ paint: SCNMaterial, isFlying: Bool, on bones: [SCNNode]) -> SCNNode {
        isFlying ? patterns.flies.skin(name, paint, on: bones, within: (SCNVector3(-0.9, -0.8, -0.6), SCNVector3(0.9, 0.9, 0.6)))
                 : patterns.stands.skin(name, paint, on: bones, within: (SCNVector3(-0.4, -0.1, -0.5), SCNVector3(0.4, 0.7, 0.6)))
    }
}
