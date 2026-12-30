import Foundation
import SceneKit
import simd

/// What there is to be seen of a gull. `Gulls` says where it is and what it is about.
final class GullBody {
    let node = SCNNode()
    let model: GullModel
    /// It is one of these two, and never both.
    let stands: Half, flies: Half

    /// Seconds. Each of them has begun at another time, or they would all look round as one.
    private var clock: Double
    /// Steps that it has gone, and beats of its wings.
    private var steps = 0.0, beat = 0.0
    /// How much of it is walking, and how much of it is all attention: 0 to 1.
    private var going = 0.0, keen = 0.0
    /// How far it has turned its head, in radians.
    private var gaze: Float = 0
    /// How steep it goes up and how hard it brakes, 0 to 1.
    private var work = (steep: 0.0, brakes: 0.0)
    /// How it was held in the last picture, and what it was about. Out of that it comes to be held as whatever is next.
    private var held: (pose: Figure.Pose, isFlying: Bool)?
    private var was = -1, since = 1.0, before: Figure.Pose?
    private var last: (place: SIMD2<Double>, heading: Double)?
    /// What went by while it was too far away for every picture.
    private var missed = (seconds: 0.0, metres: 0.0, turned: 0.0, pictures: 0)

    /// Metres. Nearer than `full` it has all of its feathers, and it gets them back when it is nearer than `again`.
    typealias Reach = (full: Float, again: Float)
    static let onFoot: Reach = (12, 10.5), onTheWing: Reach = (20, 18)
    /// Farther off it is not drawn at all. That is as far on its feet as in the air, or it would be gone the moment that it is down.
    static let gone: Float = 280
    /// Seconds after it has left the ground until its wings are open.
    static let opening = 0.16

    /// One of its two bodies.
    final class Half {
        let root = SCNNode(), bones: [SCNNode], near: SCNNode, far: SCNNode
        fileprivate let neck: [(bone: Int, share: Float)]

        fileprivate init(_ model: GullModel, _ paint: SCNMaterial, isFlying: Bool) {
            let figure = isFlying ? model.flies : model.stands
            bones = Skin.bones(of: figure)
            neck = GullModel.neck(of: figure)
            (near, far) = (model.skin("near", paint, isFlying: isFlying, on: bones), model.skin("far", paint, isFlying: isFlying, on: bones))
            far.isHidden = true
            for part in [bones[0], near, far] { root.addChildNode(part) }
        }

        fileprivate func wear(_ pose: Figure.Pose) {
            bones[0].simdPosition = pose.hips
            for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
        }

        fileprivate func show(from away: Float, _ reach: Reach) {
            (near.isHidden, far.isHidden) = away < (near.isHidden ? reach.again : reach.full) ? (false, true) : (true, false)
        }
    }

    init(_ model: GullModel, paint: (stands: SCNMaterial, flies: SCNMaterial), startingAt clock: Double) {
        (self.model, self.clock) = (model, clock)
        (stands, flies) = (Half(model, paint.stands, isFlying: false), Half(model, paint.flies, isFlying: true))
        for half in [stands, flies] { node.addChildNode(half.root) }
        flies.root.isHidden = true
        stands.wear(model.stand.pose(at: clock))
        flies.wear(model.glide.pose(at: clock))
    }

    // MARK: - One picture

    func live(_ gull: Gull, seconds: Double, eye: SIMD3<Float>) {
        let isFlying = Self.isOpen(gull), reach = isFlying ? Self.onTheWing : Self.onFoot, half = isFlying ? flies : stands
        let at = SIMD3(Float(gull.place.x), Float(gull.height), Float(gull.place.y)), away = simd_distance(at, eye)
        let isNew = last.map { simd_distance($0.place, gull.place) > 3 } ?? true, before = isNew ? (gull.place, gull.heading) : last ?? (gull.place, gull.heading)
        last = (gull.place, gull.heading)
        // It has been put there, and has not flown all that way.
        if isNew { rest(gull) }
        if isFlying { strain(gull, held?.isFlying == true ? seconds : .infinity) }
        node.simdTransform = simd_float4x4(translation: at) * simd_float4x4(isFlying ? way(gull) : simd_quatf(angle: Float(gull.heading), axis: SIMD3(0, 1, 0)))
        node.isHidden = away > Self.gone
        (stands.root.isHidden, flies.root.isHidden) = (isFlying, !isFlying)
        half.show(from: away, reach)
        guard !node.isHidden else { return }
        missed = (missed.seconds + seconds, missed.metres + simd_distance(gull.place, before.0), missed.turned + abs(gull.heading - before.1), missed.pictures + 1)
        // From far off nobody sees all of what it does.
        let isDue = missed.pictures >= (away < (isFlying ? 70 : 35) ? 1 : 2)
        if isDue || held?.isFlying != isFlying {
            clock += missed.seconds
            let pose = isFlying ? fly(gull, missed.seconds) : stand(gull, missed.seconds)
            missed = (0, 0, 0, 0)
            held = (pose, isFlying)
            half.wear(pose)
        }
        // It is down, and its wings are still open.
        if isFlying, !gull.isAloft, let held { node.simdPosition.y += model.reach(held.pose) }
    }

    /// Whether its wings are open.
    private static func isOpen(_ gull: Gull) -> Bool {
        switch gull.doing {
        case .flies, .lands: return true
        case .folds(let long): return long < GullRules.folding
        default: return false
        }
    }

    /// Small, there, and with both bodies and all of their skins, for a picture that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
        for part in [node, stands.root, stands.near, stands.far, flies.root, flies.near, flies.far] { part.isHidden = false }
        last = nil
    }

    /// Whatever it is about, it has been at that for a while.
    private func rest(_ gull: Gull) {
        (going, keen, gaze, missed, held, before, since) = (0, 0, 0, (0, 0, 0, 0), nil, nil, 1)
        was = Self.kind(gull.doing)
    }

    // MARK: - On its feet

    private func stand(_ gull: Gull, _ seconds: Double) -> Figure.Pose {
        // It turns on the spot with small steps.
        steps += (missed.metres + missed.turned * 0.06) / model.walk.stride
        let isGoing = missed.metres / max(seconds, 1e-6) > 0.04 || missed.turned / max(seconds, 1e-6) > 0.25
        var isKeen = false
        if case .looks = gull.doing { isKeen = true }
        going += ((isGoing ? 1 : 0) - going) * (1 - exp(-seconds * 12))
        keen += ((isKeen ? 1 : 0) - keen) * (1 - exp(-seconds * 7))
        let still = model.stand.pose(at: clock).toward(model.alert.pose(at: clock), Float(keen))
        var pose = still.toward(model.walk.pose(through: steps - floor(steps)), Float(going))
        switch gull.doing {
        case .pecks(let long): pose = model.peck.pose(at: long)
        case .calls(let long): pose = model.call.pose(at: long)
        case .springs(let long): pose = model.spring.pose(at: long)
        case .folds(let long):
            // The way that it came off the ground, backwards.
            pose = model.spring.pose(through: 1 - (long - GullRules.folding) / (GullRules.settling - GullRules.folding))
        default: break
        }
        pose = out(of: gull.doing, to: pose, seconds, isFlying: false)
        turnHead(&pose, gull, seconds)
        return pose
    }

    /// Whatever it has just been at, it takes a moment to be at the next thing.
    private func out(of doing: Gull.Doing, to pose: Figure.Pose, _ seconds: Double, isFlying: Bool) -> Figure.Pose {
        let now = Self.kind(doing)
        // From one body to the other there is nothing in between.
        if held?.isFlying != isFlying { (was, before) = (now, nil) }
        if now != was { (was, since, before) = (now, 0, held?.pose) }
        since += seconds
        let long = 0.18
        guard let before, since < long else { return pose }
        return before.toward(pose, Float(simd_smoothstep(0, long, since)))
    }
    private static func kind(_ doing: Gull.Doing) -> Int {
        switch doing {
        case .stands, .walks, .looks: return 0
        case .pecks: return 1
        case .calls: return 2
        case .springs: return 3
        case .folds: return 4
        case .flies: return 5
        case .lands: return 6
        }
    }

    /// Its head comes round to whatever it has noticed. It looks at that with one eye: they are on the sides of its head.
    private func turnHead(_ pose: inout Figure.Pose, _ gull: Gull, _ seconds: Double) {
        var wanted: Float = 0
        if case .looks = gull.doing, let minds = gull.minds {
            let way = minds - gull.place, off = (atan2(way.x, way.y) - gull.heading).remainder(dividingBy: 2 * .pi)
            wanted = Float(min(max(off - (off < 0 ? -0.6 : 0.6), -1.5), 1.5))
        }
        gaze += (wanted - gaze) * Float(1 - exp(-seconds * 11))
        guard abs(gaze) > 0.005 else { return }
        turn(&pose, stands.neck, in: model.stands) { simd_quatf(angle: self.gaze * $0, axis: SIMD3(0, 1, 0)) }
    }

    /// Every bone of its neck does its share of a turn.
    /// - Parameter by: how far a bone is turned that has done so much of it.
    private func turn(_ pose: inout Figure.Pose, _ neck: [(bone: Int, share: Float)], in figure: Figure, by: (Float) -> simd_quatf) {
        let turns = figure.joints(of: pose).turns
        var (whole, above) = (Float(0), neck.first.map { turns[figure.bones[$0.bone].parent] } ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        for (bone, share) in neck {
            whole += share
            let turned = by(whole) * turns[bone]
            pose.turns[bone] = above.inverse * turned
            above = turned
        }
    }

    // MARK: - On the wing

    /// It takes a moment to go from braking to climbing, however suddenly it has to.
    private func strain(_ gull: Gull, _ seconds: Double) {
        var wanted = (steep: 0.0, brakes: 0.0)
        switch gull.doing {
        case .flies(let long): wanted.steep = 1 - simd_smoothstep(1.1, 2.1, long)
        case .lands: wanted.brakes = 1 - simd_smoothstep(4.8, 8.2, gull.speed)
        case .folds: wanted.brakes = 1
        default: break
        }
        let most = seconds * 5
        work.steep += min(max(wanted.steep - work.steep, -most), most)
        work.brakes += min(max(wanted.brakes - work.brakes, -most), most)
    }

    /// Which way all of it points: its bill where it goes, and its wings as it leans.
    private func way(_ gull: Gull) -> simd_quatf {
        let level = (1 - work.steep) * (1 - work.brakes), up = atan2(gull.climb, max(gull.speed, 2)) * 0.6 * level
        return simd_quatf(angle: Float(gull.heading), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -Float(up), axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: -Float(gull.bank), axis: SIMD3(0, 0, 1))
    }

    private func fly(_ gull: Gull, _ seconds: Double) -> Figure.Pose {
        let takes = simd_mix(simd_mix(model.flap.seconds, model.climb.seconds, work.steep), model.brake.seconds, work.brakes)
        beat += seconds / takes
        var pose = model.glide.pose(at: clock).toward(model.flap.pose(through: beat - floor(beat)), Float(gull.beats))
        pose = pose.toward(model.climb.pose(through: beat - floor(beat)), Float(work.steep))
        pose = pose.toward(model.brake.pose(through: beat - floor(beat)), Float(work.brakes))
        switch gull.doing {
        case .flies(let long) where long < Self.opening:
            // The first beat begins where its wings are open and up.
            beat = 0
            return model.spread.pose(through: long / Self.opening)
        case .folds(let long):
            let share = long / GullRules.folding
            return pose.toward(model.spread.pose(through: 1 - share), Float(simd_smoothstep(0, 0.6, share)))
        default: break
        }
        // In a turn its head stays level, or nearly.
        turn(&pose, flies.neck, in: model.flies) { simd_quatf(angle: Float(gull.bank) * 0.7 * $0, axis: SIMD3(0, 0, 1)) }
        return pose
    }
}
