import Foundation
import SceneKit
import simd

/// What there is to be seen of a deer.
///
/// `Wildlife` says where it is and what it is about, and this holds it accordingly: legs that go as far as the ground goes by, hooves on
/// a hillside, its head in the grass or up and towards whatever it has noticed.
final class DeerBody {
    let node = SCNNode()
    let model: DeerModel
    let bones: [SCNNode]
    /// All of its skin, and a plainer one for when it is so far off that nobody sees the difference.
    let near: SCNNode, far: SCNNode

    private var legs = PaceRules.Legs()
    private var stance: Stance
    /// Seconds. Each of them has begun at another time, or they would all breathe as one.
    private var clock: Double
    /// How far its head is down, and how far up: 0 to 1, as time goes by.
    private var down = 0.0, keen = 0.0
    /// How far it has turned its head, in radians.
    private var gaze: Float = 0
    /// How much lower it goes for a hillside: see `Hooves`.
    private var low: Float = 0
    /// How it was held in the last picture, on the flat.
    private var held: Figure.Pose
    private var last: (place: SIMD2<Double>, heading: Double)?
    /// What went by while it was too far away for every picture.
    private var missed = (seconds: 0.0, metres: 0.0, turned: 0.0, pictures: 0)

    /// Metres. The full skin up to there. Once it has the other one, it has to come a little nearer to get it back.
    static let full: Float = 26, again: Float = 23
    /// Farther off it is not drawn at all: it is as tall as a few dots there.
    static let gone: Float = 170
    /// Seconds from when it is hit until its side comes down on the ground.
    private static let lands = 0.92

    init(_ model: DeerModel, paint: SCNMaterial, startingAt clock: Double) {
        (self.model, self.clock) = (model, clock)
        let still = model.stand.pose(at: 0)
        (stance, held) = (Stance(still.ankles), still)
        bones = Skin.bones(of: model.figure)
        (near, far) = (model.skin("near", paint, on: bones), model.skin("far", paint, on: bones))
        far.isHidden = true
        for part in [bones[0], near, far] { node.addChildNode(part) }
        wear(still)
    }

    // MARK: - One picture

    /// - Parameters:
    ///   - ground: how high it is there, in the world.
    /// - Returns: what there is to hear of it: that it has just come down on its forelegs, running, or on its side.
    @discardableResult
    func live(_ deer: Deer, seconds: Double, eye: SIMD3<Float>, ground: (SIMD2<Double>) -> Double) -> Noise? {
        let foot = ground(deer.place), at = SIMD3(Float(deer.place.x), Float(foot), Float(deer.place.y)), away = simd_distance(at, eye)
        node.simdTransform = simd_float4x4(simd_quatf(angle: Float(deer.heading), axis: SIMD3(0, 1, 0)))
        node.simdPosition = at
        let isNew = last.map { simd_distance($0.place, deer.place) > 3 } ?? true
        let before = isNew ? (place: deer.place, heading: deer.heading) : last ?? (deer.place, deer.heading)
        last = (deer.place, deer.heading)
        node.isHidden = away > Self.gone
        (near.isHidden, far.isHidden) = away < (near.isHidden ? Self.again : Self.full) ? (false, true) : (true, false)
        // It has been put there, and has not run all that way.
        if isNew { rest(deer) }
        guard !node.isHidden else { return nil }
        let way = deer.place - before.place, turned = deer.heading - before.heading, (sine, cosine) = (sin(deer.heading), cos(deer.heading))
        stance.leave(SIMD2(Float(way.x * cosine - way.y * sine), Float(way.x * sine + way.y * cosine)), turning: Float(turned))
        // From far off nobody sees every one of its steps.
        missed = (missed.seconds + seconds, missed.metres + simd_length(way), missed.turned + turned, missed.pictures + 1)
        guard missed.pictures >= (away < 45 ? 1 : away < 90 ? 2 : 4), missed.seconds > 0 else { return nil }
        defer { missed = (0, 0, 0, 0) }
        if case .falls(let long) = deer.doing {
            fall(deer, long, foot, ground)
            return long >= Self.lands && long - missed.seconds < Self.lands ? .collapse : nil
        }
        return move(deer, foot, ground) ? .hooves : nil
    }

    /// Small, there, and with both skins, for a picture that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.2, 0.2, 0.2, 1))
        for part in [node, near, far] { part.isHidden = false }
        last = nil
    }

    /// Whatever it is about, it has been at that for a while.
    private func rest(_ deer: Deer) {
        (legs, low, gaze, missed) = (PaceRules.Legs(), 0, 0, (0, 0, 0, 0))
        if case .grazes = deer.doing { down = 1 } else { down = 0 }
        keen = 0
        stance.put((down == 1 ? model.graze : model.stand).pose(at: clock).ankles)
    }

    private func move(_ deer: Deer, _ foot: Double, _ ground: (SIMD2<Double>) -> Double) -> Bool {
        let seconds = missed.seconds, before = legs.mix.last
        clock += seconds
        legs.go(missed.metres, turning: missed.turned, seconds: seconds, model.strides)

        // Down it takes its time, and up it does not if something is the matter.
        var (isDown, isKeen, isAfraid) = (false, 0.0, deer.fear > 0.2)
        switch deer.doing {
        case .grazes: isDown = true
        case .minds: isKeen = 0.55
        case .looks: isKeen = 1
        case .walks: break
        case .flees: isAfraid = true
        case .falls: break
        }
        down = isDown ? min(down + seconds / 1.15, 1) : max(down - seconds / (isAfraid ? 0.32 : 0.95), 0)
        keen += (isKeen - keen) * (1 - exp(-seconds * (isAfraid ? 9 : 3)))

        let standing = model.stand.pose(at: clock).toward(model.alert.pose(at: clock), Float(keen)), eating = model.graze.pose(at: clock)
        let lower = simd_smoothstep(0, 1, Float(down))
        var pose = standing.toward(eating, lower)
        if let going = stride() {
            // Its legs swing as far as it gets on, and are lifted all the same.
            let ankles = pose.ankles, ahead = simd_quatf(angle: Float(legs.ahead), axis: SIMD3(0, 1, 0))
            pose = pose.toward(going, Float(legs.along))
            for i in ankles.indices { pose.ankles[i].y = simd_mix(ankles[i].y, going.ankles[i].y, Float(legs.moving)) }
            stance.go(toward: pose.ankles.map(ahead.act), seconds: seconds)
        } else {
            // Its feet are where it has put them, and go where they belong one by one.
            stance.stand(toward: down > 0.25 && isDown ? eating.ankles : standing.ankles, seconds: seconds)
        }
        pose.ankles = stance.spots
        look(&pose, deer, seconds, lower)
        held = pose
        wear(model.hooves.settle(pose, low: &low, seconds: seconds) { Self.rise($0, deer, foot, ground) })
        return isRunning(deer) && hasLanded(before, legs.mix.last)
    }

    /// How much higher than its own feet the ground is, at a spot in its own space.
    private static func rise(_ spot: SIMD2<Float>, _ deer: Deer, _ foot: Double, _ ground: (SIMD2<Double>) -> Double) -> Float {
        let x = Double(spot.x), z = Double(spot.y), (sine, cosine) = (sin(deer.heading), cos(deer.heading))
        return Float(ground(deer.place + SIMD2(x * cosine + z * sine, z * cosine - x * sine)) - foot)
    }

    /// Out of whatever it was at it falls onto its side, away from where it was hit from. All of it comes to lie along the ground, whichever way that
    /// goes there.
    private func fall(_ deer: Deer, _ long: Double, _ foot: Double, _ ground: (SIMD2<Double>) -> Double) {
        func rise(_ spot: SIMD2<Float>) -> Float { Self.rise(spot, deer, foot, ground) }
        let lies = Float(simd_smoothstep(0.1, 0.5, long)), reach: Float = 0.45
        let (left, right, front, back) = (rise(SIMD2(reach, 0)), rise(SIMD2(-reach, 0)), rise(SIMD2(0, reach)), rise(SIMD2(0, -reach)))
        let slope = SIMD2(left - right, front - back) / (2 * reach) * lies, high = (left + right + front + back) / 4 * lies
        let tilt = simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(SIMD3(-slope.x, 1, -slope.y)))
        node.simdOrientation = simd_quatf(angle: Float(deer.heading), axis: SIMD3(0, 1, 0)) * tilt
        node.simdPosition.y = Float(foot) + high
        let from = (deer.minds ?? deer.place) - deer.place, clip = from.x * cos(deer.heading) < from.y * sin(deer.heading) ? model.fall.left : model.fall.right
        // Its head may still be down in the grass, and does not come up any more.
        var pose = held.toward(clip.pose(at: long), Float(simd_smoothstep(0, 0.55, long)))
        let places = model.figure.joints(of: pose).places
        pose.ankles = clip.feet.map { places[$0] }
        // It stands on the hillside until its legs fold up. There is no bending those any more.
        let stands = model.hooves.settle(pose, low: &low, seconds: missed.seconds) { rise($0) - high - simd_dot(slope, $0) }
        wear(stands.toward(pose, Float(simd_smoothstep(0.2, 0.4, long))))
    }

    /// What its legs do under way: all of the paces that it is in just now. `nil` while it stands.
    private func stride() -> Figure.Pose? {
        var going: Figure.Pose?, whole = 0.0
        for one in legs.mix where one.part > 0 {
            guard let next = model.paces[one.pace]?.pose(through: one.phase) else { continue }
            whole += one.part
            going = going?.toward(next, Float(one.part / whole)) ?? next
        }
        return going
    }

    private func isRunning(_ deer: Deer) -> Bool { if case .flees = deer.doing { deer.speed > 3 } else { false } }

    /// Whether its left forehoof has come down since then.
    private func hasLanded(_ before: PaceRules.Legs.Going?, _ now: PaceRules.Legs.Going?) -> Bool {
        guard let before, let now, before.pace == now.pace else { return false }
        let landing = model.strides.landing[now.pace] ?? 0, was = before.phase - landing, `is` = now.phase - landing
        return `is` - floor(`is`) < was - floor(was)
    }

    /// Its head comes round to what it has noticed, as far as a neck goes. With nothing in particular to look at it looks round.
    private func look(_ pose: inout Figure.Pose, _ deer: Deer, _ seconds: Double, _ lower: Float) {
        var wanted: Float = 0
        switch deer.doing {
        case .looks:
            if let minds = deer.minds {
                let way = minds - deer.place, off = (atan2(way.x, way.y) - deer.heading).remainder(dividingBy: 2 * .pi)
                wanted = Float(min(max(off, -2.2), 2.2))
            }
        case .minds: wanted = 0.75 * Float(sin(clock * 0.9 + Double(deer.id) * 2))
        case .grazes, .walks, .flees, .falls: break
        }
        let most = Float(seconds) * 4.5
        gaze += min(max((wanted - gaze) * Float(1 - exp(-seconds * 7)), -most), most)
        guard abs(gaze) > 0.005 else { return }
        let turns = model.figure.joints(of: pose).turns
        var (whole, above) = (Float(0), model.neck.first.map { turns[model.figure.bones[$0.bone].parent] } ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        for (bone, share) in model.neck {
            whole += share
            let turned = simd_quatf(angle: gaze * whole, axis: SIMD3(0, 1, 0)) * turns[bone]
            pose.turns[bone] = above.inverse * turned
            above = turned
        }
    }

    private func wear(_ pose: Figure.Pose) {
        bones[0].simdPosition = pose.hips
        for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
        for (i, bone) in model.figure.bones.enumerated() where bone.slide != nil { bones[i].simdPosition = pose.offset(of: i, in: model.figure.bones) }
    }
}
