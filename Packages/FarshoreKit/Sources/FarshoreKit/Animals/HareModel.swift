import Foundation
import SceneKit

/// What all the hares have in common. It is read once, however many of them there are.
///
/// It has two bodies: one sits, as round as a ball, and one has its legs free. There is no bending the one until it is the other.
final class HareModel {
    let sits: Figure, runs: Figure
    let sit: Figure.Clip
    let crouch: Figure.Clip, nibble: Figure.Clip, listen: Figure.Clip, lie: Figure.Clip, hop: Figure.Clip, run: Figure.Clip, fall: Figure.Clip, held: Figure.Clip
    private let patterns: (sits: Skin.Pattern, runs: Skin.Pattern)
    /// The points of the one that runs which are on its feet.
    private let feet: [Int]

    init?(in bundle: Bundle) {
        guard let sits = Figure(named: "hare-sits", in: bundle), let runs = Figure(named: "hare-runs", in: bundle), let sit = sits.clips["sit"],
              let crouch = runs.clips["crouch"], let nibble = runs.clips["nibble"], let listen = runs.clips["listen"], let lie = runs.clips["lie"],
              let hop = runs.clips["hop"], let run = runs.clips["run"], let fall = runs.clips["fall"], let held = runs.clips["held"] else { return nil }
        (self.sits, self.runs, self.sit) = (sits, runs, sit)
        (self.crouch, self.nibble, self.listen, self.lie) = (crouch, nibble, listen, lie)
        (self.hop, self.run, self.fall, self.held) = (hop, run, fall, held)
        patterns = (Skin.Pattern(sits), Skin.Pattern(runs))
        feet = runs.points.indices.filter { point in runs.weights[point][0] > 0.5 && ["toes", "paw"].contains { runs.bones[Int(runs.holds[point][0])].name.hasPrefix($0) } }
    }

    /// How low its feet are when it is held like that, from where it stands.
    func sole(_ pose: Figure.Pose) -> Float {
        let joints = runs.joints(of: pose)
        return feet.reduce(Float.infinity) { min($0, runs.skin($1, joints).y) }
    }

    func pelt(_ paint: SCNMaterial, isSitting: Bool) -> Pelt {
        // Stretched out as it runs, and up on its haunches.
        isSitting ? Pelt(sits, patterns.sits, paint, within: (SCNVector3(-0.2, -0.05, -0.3), SCNVector3(0.2, 0.55, 0.3)))
                  : Pelt(runs, patterns.runs, paint, within: (SCNVector3(-0.4, -0.2, -0.6), SCNVector3(0.4, 0.8, 0.6)))
    }
}
