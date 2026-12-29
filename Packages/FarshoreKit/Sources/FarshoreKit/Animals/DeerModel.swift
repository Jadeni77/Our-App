import Foundation
import SceneKit
import simd

/// What all the deer of one kind have in common. It is read once, however many of them there are.
final class DeerModel {
    let figure: Figure, hooves: Hooves, strides: PaceRules.Strides
    let stand: Figure.Clip, alert: Figure.Clip, graze: Figure.Clip
    /// Its forelegs give way, then the others, and it rolls onto its right side, or onto its left one.
    let fall: (right: Figure.Clip, left: Figure.Clip)
    let paces: [PaceRules.Pace: Figure.Clip]
    /// What it turns its head with, and how much of that each of them does.
    let neck: [(bone: Int, share: Float)]

    private let sources: [SCNGeometrySource], hold: Skin.Hold

    convenience init?(_ kind: Deer.Kind, in bundle: Bundle) {
        guard let figure = Figure(named: "deer-\(kind.rawValue)", in: bundle) else { return nil }
        self.init(figure)
    }

    init?(_ figure: Figure) {
        guard let hooves = Hooves(figure), let stand = figure.clips["stand"], let alert = figure.clips["alert"], let graze = figure.clips["graze"],
              let fall = figure.clips["fall"] else { return nil }
        var paces: [PaceRules.Pace: Figure.Clip] = [:]
        for pace in PaceRules.Pace.allCases { paces[pace] = figure.clips[pace.rawValue] }
        guard let walk = paces[.walk], let trot = paces[.trot], let canter = paces[.canter], let flight = paces[.flight] else { return nil }
        func pace(_ clip: Figure.Clip) -> GaitRules.Pace { .init(speed: clip.speed, stride: clip.stride) }
        var strides = PaceRules.Strides(walk: pace(walk), trot: pace(trot), canter: pace(canter), flight: pace(flight))
        strides.landing = paces.mapValues(Self.landing)
        (self.figure, self.hooves, self.strides, self.stand, self.alert, self.graze, self.fall, self.paces) = (figure, hooves, strides, stand, alert, graze, (fall, fall.mirrored), paces)
        neck = [("neck1", 0.2), ("neck2", 0.22), ("neck3", 0.22), ("head", 0.36)].compactMap { name, share in figure.bone(name).map { ($0, share) } }
        sources = [.points(figure.points), .normals(figure.normals), .uvs(figure.uvs)]
        hold = Skin.Hold(figure.weights, by: figure.holds)
    }

    /// One of its skins, on those bones. Each deer has a shape of its own: see `SCNGeometry.toItself`.
    func skin(_ name: String, _ paint: SCNMaterial, on bones: [SCNNode]) -> SCNNode {
        let elements = figure.parts.filter { $0.material == name }.map {
            SCNGeometryElement(indices: Array(figure.indices[$0.first..<($0.first + $0.count)]), primitiveType: .triangles)
        }
        let geometry = SCNGeometry(sources: sources, elements: elements)
        geometry.materials = [paint]
        let skin = Skin.node(geometry, hold, bones: bones, unposed: figure.unposed)
        // From its nose to its rump, stretched out in flight, with its antlers up. Lying on its side it is as wide as it was tall.
        skin.boundingBox = (SCNVector3(-1.3, -0.5, -1.4), SCNVector3(1.3, 2.0, 1.4))
        return skin
    }

    /// When in a stride the left forehoof comes down: the first moment that it is as low as it gets, from the top of its way there.
    private static func landing(of clip: Figure.Clip) -> Double {
        let many = 60, highs = (0..<many).map { clip.pose(through: Double($0) / Double(many)).ankles.first?.y ?? 0 }
        guard let low = highs.min(), let high = highs.max(), let top = highs.firstIndex(of: high) else { return 0 }
        let down = (1...many).first { highs[(top + $0) % many] < low + 0.012 } ?? 0
        return Double((top + down) % many) / Double(many)
    }
}
