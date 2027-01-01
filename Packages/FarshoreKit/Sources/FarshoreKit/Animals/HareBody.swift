import Foundation
import SceneKit
import simd

/// What there is to be seen of a hare. `Hares` says where it is and what it is about.
final class HareBody {
    let node = SCNNode()
    let model: HareModel
    /// It is one of these two, and never both.
    let sits: Pelt, runs: Pelt

    /// Seconds. Each of them has begun at another time, or they would all move their ears as one.
    private var clock: Double
    /// Hops and leaps that it has gone.
    private var strides = 0.0
    /// What it is about, for how long, and how it was held before that. Out of that it comes to be held as it is for this.
    private var was = -1, since = 1.0, before: Figure.Pose?
    /// Seconds that it takes at least to get out of that.
    private var slowly = 0.0
    /// Whether it is held as something in between of two that it does. Its feet would go through the ground then, now and again.
    private var isBetween = false
    private var pose: Figure.Pose
    /// How round it is, 0 to 1. One that sits there is a ball, and one that gets up is not lean all at once.
    private var round = 0.0
    /// How much of it hangs in somebody's hands, 0 to 1.
    private var hangs = 0.0
    /// How far it leans as the ground does, 0 to 1. One that sits up holds itself straight.
    private var leans = 1.0
    private var up = SIMD3<Float>(0, 1, 0)
    private var last: (place: SIMD2<Double>, heading: Double)?
    /// What went by while it was too far away for every picture.
    private var missed = (seconds: 0.0, metres: 0.0, turned: 0.0, pictures: 0)

    /// Metres. Nearer than `full` it has all of its corners, and it gets them back when it is nearer than `again`. Farther off than `gone` it is not drawn.
    static let reach: (full: Float, again: Float, gone: Float) = (10, 8, 110)
    /// Seconds that it takes to sit down. And how far out from its middle the slope of the ground is looked at, in metres.
    private static let settling = 0.28, wide = 0.2

    init(_ model: HareModel, paint: (sits: SCNMaterial, runs: SCNMaterial), startingAt clock: Double) {
        (self.model, self.clock) = (model, clock)
        (sits, runs) = (model.pelt(paint.sits, isSitting: true), model.pelt(paint.runs, isSitting: false))
        pose = model.crouch.pose(at: 0)
        for pelt in [sits, runs] { node.addChildNode(pelt.root) }
        runs.root.isHidden = true
        sits.wear(model.sit.pose(at: clock))
        runs.wear(pose)
    }

    // MARK: - One picture

    /// - Parameters:
    ///   - held: where it is, if somebody has it in their hands.
    ///   - ground: how high that is there.
    func live(_ hare: Hare, seconds: Double, eye: SIMD3<Float>, held: simd_float4x4?, on ground: (SIMD2<Double>) -> Double) {
        let isNew = last.map { simd_distance($0.place, hare.place) > 4 } ?? true, from = isNew ? (hare.place, hare.heading) : last ?? (hare.place, hare.heading)
        last = (hare.place, hare.heading)
        // It has been put there, and whatever it is about it has been at for a while.
        if isNew { (was, since, before, round, hangs, missed) = (Self.kind(hare.doing), 1, nil, 0, held == nil ? 0 : 1, (0, 0, 0, 0)) }
        node.simdTransform = held ?? lie(hare, isNew ? .infinity : seconds, ground)
        let away = simd_distance(node.simdPosition, eye)
        node.isHidden = hare.isGone || held == nil && away > Self.reach.gone
        guard !node.isHidden else { return }

        missed = (missed.seconds + seconds, missed.metres + simd_distance(hare.place, from.0), missed.turned + abs(hare.heading - from.1), missed.pictures + 1)
        // From far off nobody sees all of what it does, as long as it does not run.
        let isDue = isNew || missed.pictures >= (away < 30 || hare.speed > 1 ? 1 : 2)
        if isDue {
            clock += missed.seconds
            move(hare, held: held != nil, missed.seconds)
            missed = (0, 0, 0, 0)
        }
        let isSitting = was == 0 && since >= Self.settling && held == nil, pelt = isSitting ? sits : runs
        (sits.root.isHidden, runs.root.isHidden) = (!isSitting, isSitting)
        pelt.show(from: away, full: Self.reach.full, again: Self.reach.again)
        guard isDue else { return }
        if isSitting { return sits.wear(model.sit.pose(at: clock)) }
        runs.other = simd_smoothstep(0, 1, round)
        runs.root.simdPosition.y = isBetween && held == nil ? max(-model.sole(pose), 0) : 0
        runs.wear(pose)
    }

    private static func kind(_ doing: Hare.Doing) -> Int {
        switch doing {
        case .sits: return 0
        case .nibbles: return 1
        case .listens: return 2
        case .hops: return 3
        case .lies: return 4
        case .flees: return 5
        case .falls: return 6
        case .isGone: return 7
        case .isCaught(_, let isFlat): return isFlat ? 4 : 0
        }
    }

    private func move(_ hare: Hare, held isHeld: Bool, _ seconds: Double) {
        let now = Self.kind(hare.doing)
        if now != was {
            // The one that sits has hardly moved, and like this the other one looks as it does.
            if was == 0, since >= Self.settling { (pose, round) = (model.crouch.pose(at: 0), 1) }
            // It goes off with both of its hind feet.
            if now == 3 || now == 5, was != 3, was != 5 { strides = 0 }
            let isUp = was == 2 && now != 5 && now != 6
            (was, since, before, slowly) = (now, 0, pose, isUp ? 0.3 : 0)
        }
        since += seconds
        round = min(max(round + (now == 0 ? 1 : -1) * seconds / Self.settling, 0), 1)
        hangs += ((isHeld ? 1 : 0) - hangs) * (1 - exp(-seconds * 9))
        isBetween = false
        let (wanted, into) = aim(hare, seconds), long = max(into, slowly)
        pose = before.map { $0.toward(wanted, Float(simd_smoothstep(0, long, since))) } ?? wanted
        if since >= long { before = nil } else { isBetween = true }
        if hangs > 0.001 { pose = pose.toward(model.held.pose(at: 0), Float(hangs)) }
    }

    /// How it is held for what it is about, and how many seconds it takes to get there.
    private func aim(_ hare: Hare, _ seconds: Double) -> (Figure.Pose, Double) {
        switch hare.doing {
        case .sits, .isGone: return (model.crouch.pose(at: 0), Self.settling)
        case .nibbles: return (model.nibble.pose(at: clock), 0.35)
        case .listens: return (model.listen.pose(at: clock), 0.35)
        case .lies, .isCaught(_, isFlat: true): return (model.lie.pose(at: clock), 0.30)
        case .isCaught: return (model.crouch.pose(at: 0), Self.settling)
        case .falls(let long): return (model.fall.pose(at: long), 0.10)
        case .hops, .flees:
            // The faster it is, the longer are its leaps. And as it turns on the spot it hops round.
            let pace = missed.metres / max(seconds, 1e-6), gallops = simd_smoothstep(1.5, 5.0, pace)
            strides += missed.metres / simd_mix(model.hop.stride, model.run.stride, gallops) + (pace < 0.2 ? missed.turned * 0.25 : 0)
            isBetween = gallops > 0 && gallops < 1
            let through = strides - floor(strides)
            return (model.hop.pose(through: through).toward(model.run.pose(through: through), Float(gallops)), 0.12)
        }
    }

    /// On the ground, however steep that is.
    private func lie(_ hare: Hare, _ seconds: Double, _ ground: (SIMD2<Double>) -> Double) -> simd_float4x4 {
        let isUp = if case .listens = hare.doing { true } else { false }
        leans += ((isUp ? 0.25 : 1) - leans) * (1 - exp(-seconds * 8))
        let x = (ground(hare.place + SIMD2(Self.wide, 0)) - ground(hare.place - SIMD2(Self.wide, 0))) / (2 * Self.wide)
        let z = (ground(hare.place + SIMD2(0, Self.wide)) - ground(hare.place - SIMD2(0, Self.wide))) / (2 * Self.wide)
        // It does not follow every bump of the ground that it runs over.
        up = simd_normalize(simd_mix(up, simd_normalize(SIMD3<Float>(Float(-x), 1, Float(-z))), SIMD3(repeating: Float(1 - exp(-seconds * 14)))))
        let own = simd_normalize(simd_mix(SIMD3(0, 1, 0), up, SIMD3(repeating: Float(leans))))
        let side = simd_normalize(simd_cross(own, SIMD3<Float>(SIMD3(hare.ahead.x, 0, hare.ahead.y)))), ahead = simd_cross(side, own)
        let at = SIMD3(Float(hare.place.x), Float(ground(hare.place)), Float(hare.place.y))
        return simd_float4x4(columns: (SIMD4(side, 0), SIMD4(own, 0), SIMD4(ahead, 0), SIMD4(at, 1)))
    }

    /// Small, there, and with both bodies, all of their skins and all of their shapes, for a picture that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
        for part in [node, sits.root, sits.near, sits.far, runs.root, runs.near, runs.far] { part.isHidden = false }
        runs.other = 1
        last = nil
    }
}
