import Foundation
import SceneKit
import simd

/// What somebody has on their back: a bundle of sticks over the one shoulder and a sack of
/// stones over the other, each on a strap of its own.
///
/// It is fitted to whoever wears it, standing at ease. The straps are held by the same bones as
/// what they lie on, so they go along with it; the bundle and the sack do not bend, and hang
/// from one bone each.
final class Harness {
    private let kit: PackKit
    private let strap: SCNMaterial
    private(set) var straps: [Supply: SCNNode] = [:], loads: [Supply: SCNNode] = [:]
    private(set) var shown = Stock.none
    /// Where a hand takes a stick out of the bundle, in the space of that.
    static let top = SIMD3<Float>(-0.01, 0.22, -0.03)
    /// One of the sticks by itself, as it is in a hand.
    var stick: SCNGeometry? { kit.stick }

    /// What gets wet as clothes do: see `PlayerNode`.
    var cloth: [SCNMaterial] { [kit.cloth, strap] }
    /// What the light of a fire does not reach through whoever carries it. The straps are not
    /// part of that: they are where the clothes are.
    var load: [SCNMaterial] { kit.outdoors }

    init?(_ props: Props, on person: Person, in bundle: Bundle) {
        kit = PackKit(props, in: bundle)
        strap = PackKit.sacking(in: bundle)
        let figure = person.figure
        guard let ease = figure.clips["idle"]?.pose(at: 0), let chest = figure.bone("Spine2"), let pelvis = figure.bone("Pelvis") else { return nil }
        let joints = figure.joints(of: ease), torso = Torso(figure, joints)
        func joint(_ name: String) -> SIMD3<Float>? { figure.bone(name).map { joints.places[$0] } }
        for (supply, over, under) in [(Supply.wood, "L", "R"), (.stone, "R", "L")] {
            guard let neck = joint(over + " Clavicle"), let arm = joint(over + " UpperArm"), let leg = joint(under + " Thigh") else { return nil }
            let shoulder = simd_mix(neck, arm, SIMD3(repeating: 0.32)), hip = leg + SIMD3(leg.x * 0.7, 0.07, 0)
            let middle = (shoulder + hip) / 2, down = simd_normalize(hip - shoulder), across = simd_normalize(simd_cross(down, SIMD3(0, 0, 1)))
            guard let band = Band(round: torso.points, torso.indices, middle: middle, axis: across, wide: 0.038, thick: 0.005) else { return nil }
            let strap = Self.skin(band, figure, joints, person.bones, self.strap)
            let load = SCNNode(geometry: kit.geometry(supply, 1))
            let bone = supply == .wood ? chest : pelvis
            // The bundle stands steeper than its strap, or it would stick out past the arm.
            let spine = SIMD3(joints.places[chest].x, joints.places[chest].y - 0.05, middle.z)
            let place = supply == .wood ? torso.lying(along: simd_normalize(SIMD3(0, 1, 0) - down), at: spine, wide: 0.075, long: PackKit.half * 0.8)
                : torso.hanging(at: shoulder + down * ((leg.x * 1.05 - shoulder.x) / down.x), wide: 0.10, long: PackKit.deep)
            load.simdTransform = (simd_float4x4(translation: joints.places[bone]) * simd_float4x4(joints.turns[bone])).inverse * place
            person.bones[bone].addChildNode(load)
            person.node.addChildNode(strap)
            for node in [strap, load] { node.isHidden = true }
            (straps[supply], loads[supply]) = (strap, load)
        }
    }

    /// What they have there now.
    func show(_ carried: Stock) {
        for supply in Supply.allCases {
            let now = min(max(carried[supply], 0), PackRules.most)
            guard now != shown[supply] else { continue }
            shown[supply] = now
            loads[supply]?.geometry = kit.geometry(supply, now) ?? loads[supply]?.geometry
            for node in [straps[supply], loads[supply]] { node?.isHidden = now == 0 }
        }
    }

    // MARK: - The straps

    /// A strip that was laid round somebody standing at ease, held by what is under it.
    private static func skin(_ band: Band, _ figure: Figure, _ joints: Figure.Joints, _ bones: [SCNNode], _ paint: SCNMaterial) -> SCNNode {
        let moves = figure.bones.indices.map { simd_float4x4(translation: joints.places[$0]) * simd_float4x4(joints.turns[$0]) * figure.unposed[$0] }
        var mesh = band.mesh, weights: [SIMD4<Float>] = [], holds: [SIMD4<UInt16>] = []
        for (i, hold) in band.holds.enumerated() {
            var parts: [UInt16: Float] = [:]
            for (point, part) in hold {
                for k in 0..<4 { parts[figure.holds[point][k], default: 0] += figure.weights[point][k] * part }
            }
            let most = parts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4), sum = most.reduce(0) { $0 + $1.value }
            var (weight, held) = (SIMD4<Float>.zero, SIMD4<UInt16>.zero)
            for (k, part) in most.enumerated() { (weight[k], held[k]) = (part.value / sum, part.key) }
            weights.append(weight)
            holds.append(held)
            // Back to where it would be if they stood as they were modelled.
            var move = simd_float4x4()
            for k in 0..<4 { move += moves[Int(held[k])] * weight[k] }
            let back = move.inverse, at = back * SIMD4(mesh.points[i], 1), out = back * SIMD4(mesh.normals[i], 0)
            mesh.points[i] = SIMD3(at.x, at.y, at.z)
            mesh.normals[i] = simd_normalize(SIMD3(out.x, out.y, out.z))
        }
        let geometry = mesh.geometry()
        geometry.materials = [paint]
        return Person.skin(geometry, weights: weights, holds: holds, bones: bones, unposed: figure.unposed)
    }
}

/// Somebody's body without the arms and the head, standing as they are: what a strap can go
/// round and a load can lie on.
private struct Torso {
    private(set) var points: [SIMD3<Float>] = []
    private(set) var indices: [UInt32] = []

    init(_ figure: Figure, _ joints: Figure.Joints) {
        var isOut = [Bool](repeating: false, count: figure.bones.count)
        for (i, bone) in figure.bones.enumerated() where bone.parent >= 0 {
            isOut[i] = isOut[bone.parent] || bone.name.hasSuffix("UpperArm") || bone.name.hasSuffix("Head")
        }
        points = figure.points.indices.map { figure.skin($0, joints) }
        let isTorso = figure.points.indices.map { point in
            (0..<4).reduce(Float(0)) { $0 + (isOut[Int(figure.holds[point][$1])] ? figure.weights[point][$1] : 0) } < 0.3
        }
        for part in figure.parts where part.material != Person.hair {
            for at in stride(from: part.first, to: part.first + part.count, by: 3) {
                let corners = (0..<3).map { Int(figure.indices[at + $0]) }
                if corners.allSatisfy({ isTorso[$0] }) { indices += corners.map(UInt32.init) }
            }
        }
    }

    private var own: [SIMD3<Float>] { Set(indices).map { points[Int($0)] } }

    /// How something stiff lies on their back that goes this way, through there: on the two
    /// places that stand out the most, one above its middle and one below. Its y is the way it
    /// goes and its −z the way off their back.
    func lying(along way: SIMD3<Float>, at middle: SIMD3<Float>, wide: Float, long: Float) -> simd_float4x4 {
        let across = simd_normalize(simd_cross(way, SIMD3(0, 0, 1))), off = simd_normalize(simd_cross(way, across)) * (simd_cross(way, across).z > 0 ? -1 : 1)
        let under = own.compactMap { point -> SIMD2<Float>? in
            let from = point - middle, at = SIMD2(simd_dot(from, way), simd_dot(from, off))
            return abs(simd_dot(from, across)) < wide && abs(at.x) < long && at.y > 0 ? at : nil
        }
        // The two that everything else is under the line through.
        var best = (height: Float.infinity, slope: Float(0))
        for slope in stride(from: Float(-0.5), through: 0.5, by: 0.01) {
            let height = under.map { $0.y - slope * $0.x }.max() ?? 0
            if height < best.height { best = (height, slope) }
        }
        let up = simd_normalize(way + off * best.slope), out = simd_normalize(off - way * best.slope), at = middle + off * best.height
        return simd_float4x4(SIMD4(simd_cross(up, -out), 0), SIMD4(up, 0), SIMD4(-out, 0), SIMD4(at, 1))
    }

    /// How something hangs from there behind them: straight down, on whatever stands out most.
    func hanging(at top: SIMD3<Float>, wide: Float, long: Float) -> simd_float4x4 {
        let back = own.filter { abs($0.x - top.x) < wide && $0.y < top.y && $0.y > top.y - long }.map(\.z).min() ?? top.z
        return simd_float4x4(translation: SIMD3(top.x, top.y, back))
    }
}
