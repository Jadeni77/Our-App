import Foundation
import SceneKit
import simd

/// What there is to be seen of a crab. `Crabs` says where it is and what it is about.
final class CrabBody {
    let node = SCNNode()
    let model: CrabModel
    let bones: [SCNNode], near: SCNNode, far: SCNNode
    /// Its shadow, on the ground under it.
    let shade: SCNNode

    /// Seconds. Each of them has begun at another time, or they would all move as one.
    private var clock: Double
    /// Steps that it has gone to its left. Those to its right are the same ones backwards.
    private var steps = 0.0
    /// How much of it goes, feeds, threatens and hangs in somebody's hand, 0 to 1. Each of them takes a moment to come and to go.
    private var goes = 0.0, feeds = 0.0, threatens = 0.0, hangs = 0.0
    /// How far it has got with feeding.
    private var fed = 0.0
    private var last: (place: SIMD2<Double>, heading: Double)?

    /// Metres. Nearer than `full` it has all of its corners, and it gets them back when it is nearer than `again`. Farther off than `gone` it is not drawn.
    static let reach: (full: Float, again: Float, gone: Float) = (7, 6, 45)
    /// Metres that it has to go down for nothing of it to be seen any more: as high as it is with its claws in front of it.
    private static let deep = 0.132
    /// How far out from its middle the slope of the ground is looked at.
    private static let wide = 0.12

    init(_ model: CrabModel, paint: SCNMaterial, shade sheet: SCNGeometry, startingAt clock: Double) {
        (self.model, self.clock) = (model, clock)
        bones = Skin.bones(of: model.figure)
        (near, far) = (model.skin("near", paint, on: bones), model.skin("far", paint, on: bones))
        far.isHidden = true
        shade = SCNNode(geometry: sheet)
        shade.castsShadow = false
        // After the ground, and before the water over that.
        shade.renderingOrder = 30
        for part in [bones[0], near, far, shade] { node.addChildNode(part) }
        wear(model.stand.pose(at: clock))
    }

    // MARK: - One picture

    /// - Parameters:
    ///   - held: where it is, if somebody has it in their hand.
    ///   - ground: how high that is there.
    func live(_ crab: Crab, seconds: Double, eye: SIMD3<Float>, held: simd_float4x4?, on ground: (SIMD2<Double>) -> Double) {
        node.simdTransform = held ?? Self.lie(crab, ground)
        let away = simd_distance(node.simdPosition, eye)
        node.isHidden = held == nil && (crab.sunk == 1 || away > Self.reach.gone)
        (near.isHidden, far.isHidden) = away < (near.isHidden ? Self.reach.again : Self.reach.full) ? (false, true) : (true, false)
        // It stays on the ground while the crab goes down into that. In somebody's hand it has none.
        shade.isHidden = held != nil
        shade.simdPosition.y = Float(Self.deep * crab.sunk)
        shade.opacity = CGFloat(1 - crab.sunk)
        let isNew = last.map { simd_distance($0.place, crab.place) > 1 } ?? true, before = isNew ? (crab.place, crab.heading) : last ?? (crab.place, crab.heading)
        last = (crab.place, crab.heading)
        clock += seconds
        guard !node.isHidden else { return }

        // As it turns on the spot it steps round, and to dig itself in it takes small steps as well.
        let turned = abs(crab.heading - before.1) * 0.145, isDigging = crab.sunk > 0 && crab.sunk < 1
        steps += (crab.speed * seconds + turned + (isDigging ? 0.3 * seconds : 0)) / model.run.stride
        let isGoing = held == nil && (abs(crab.speed) > 0.03 || turned > 0.05 * seconds || isDigging)
        var isFeeding = false
        if case .feeds(let long) = crab.doing { (isFeeding, fed) = (true, long) }
        let isThreatening = switch crab.doing { case .threatens, .isCaught: true; default: false }
        func come(_ share: inout Double, _ isThere: Bool, _ quick: Double) { share = isNew ? (isThere ? 1 : 0) : share + ((isThere ? 1 : 0) - share) * (1 - exp(-seconds * quick)) }
        come(&goes, isGoing, 16)
        come(&feeds, isFeeding, 7)
        come(&threatens, isThreatening && held == nil, 9)
        come(&hangs, held != nil, 9)

        var pose = model.stand.pose(at: clock).toward(model.feed.pose(at: fed), Float(feeds))
        pose = pose.toward(model.threat.pose(at: clock), Float(threatens))
        // It turns with its claws up.
        pose = legs(of: pose.toward(model.run.pose(through: steps - floor(steps)), Float(goes)), claws: pose)
        wear(pose.toward(model.held.pose(at: clock), Float(hangs)))
    }

    /// The legs of the one and the claws of the other.
    private func legs(of going: Figure.Pose, claws: Figure.Pose) -> Figure.Pose {
        var pose = going
        for bone in model.claws { pose.turns[bone] = claws.turns[bone] }
        return pose
    }

    private func wear(_ pose: Figure.Pose) {
        bones[0].simdPosition = pose.hips
        for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
    }

    /// On the ground, however steep that is, or some of the way into it.
    private static func lie(_ crab: Crab, _ ground: (SIMD2<Double>) -> Double) -> simd_float4x4 {
        let ahead = SIMD2(sin(crab.heading), cos(crab.heading)), left = SIMD2(ahead.y, -ahead.x)
        func rise(_ way: SIMD2<Double>) -> Double { (ground(crab.place + way * wide) - ground(crab.place - way * wide)) / (2 * wide) }
        let x = simd_normalize(SIMD3(left.x, rise(left), left.y)), up = simd_normalize(simd_cross(SIMD3(ahead.x, rise(ahead), ahead.y), x)), z = simd_cross(x, up)
        let at = SIMD3(crab.place.x, ground(crab.place), crab.place.y) - up * (deep * crab.sunk)
        return simd_float4x4(columns: (SIMD4(SIMD3<Float>(x), 0), SIMD4(SIMD3<Float>(up), 0), SIMD4(SIMD3<Float>(z), 0), SIMD4(SIMD3<Float>(at), 1)))
    }

    /// Small, there, and with both of its skins, for a picture that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
        for part in [node, near, far, shade] { part.isHidden = false }
        shade.opacity = 1
        last = nil
    }
}
