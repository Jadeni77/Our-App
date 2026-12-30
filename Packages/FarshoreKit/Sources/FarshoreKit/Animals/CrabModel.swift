import SceneKit

/// What all the crabs have in common. It is read once, however many of them there are.
final class CrabModel {
    let figure: Figure
    let stand: Figure.Clip, run: Figure.Clip, feed: Figure.Clip, threat: Figure.Clip, held: Figure.Clip
    /// The bones of its claws, from the shoulder on.
    let claws: [Int]
    private let pattern: Skin.Pattern

    init?(in bundle: Bundle) {
        guard let figure = Figure(named: "crab", in: bundle), let stand = figure.clips["stand"], let run = figure.clips["run"], let feed = figure.clips["feed"],
              let threat = figure.clips["threat"], let held = figure.clips["held"] else { return nil }
        self.figure = figure
        (self.stand, self.run, self.feed, self.threat, self.held) = (stand, run, feed, threat, held)
        claws = figure.bones.indices.filter { bone in ["arm", "wrist", "hand", "finger"].contains { figure.bones[bone].name.hasPrefix($0) } }
        pattern = Skin.Pattern(figure)
    }

    func skin(_ name: String, _ paint: SCNMaterial, on bones: [SCNNode]) -> SCNNode {
        pattern.skin(name, paint, on: bones, within: (SCNVector3(-0.26, -0.08, -0.22), SCNVector3(0.26, 0.26, 0.3)))
    }
}
