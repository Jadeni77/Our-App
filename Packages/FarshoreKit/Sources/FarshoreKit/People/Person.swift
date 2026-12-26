import Foundation
import os
import SceneKit
import simd

/// Somebody on the island: a figure, dressed, moving, and standing on whatever
/// ground is under them.
final class Person {
    enum Who: String, Codable, CaseIterable, Sendable {
        case woman = "f", man = "m"
    }

    /// Something done with the hands, down on one knee.
    enum Act: Equatable {
        /// A stick off the ground and over the shoulder, and a stone into the sack.
        case stick, stone
        /// Berries, or water: from there to the mouth.
        case eat
        /// A stick off their back and onto a fire.
        case stoke
        /// Getting together what lies there.
        case gather
        /// Laying a fire, and putting one out and taking it apart.
        case lay, clear
        /// Going down and not getting up.
        case fall
    }

    /// What there was to hear of them in one frame.
    struct Sounds: Equatable {
        /// Feet that came down, and how much of a hurry they were in: 0 walking, 1
        /// running.
        var feet = 0
        var hurry = 0.0
        /// Whether their hands have just got to what they went down for.
        var isAtIt = false
        /// Whether they have just taken something off their back.
        var hasDrawn = false
    }

    /// Turned by whoever owns this to face the way they are going.
    let node = SCNNode()
    let materials: [SCNMaterial]

    let who: Who
    let figure: Figure
    private let footing: Footing?
    let hands: Hands?
    let bones: [SCNNode]
    private let neck: Int?, head: Int?
    private let shoulders: [Int]
    /// When in each way of going along each foot comes down.
    private let landing: [String: SIMD2<Double>]
    private let kneeling: Kneeling?

    private var pace = 0.0
    private var phase = 0.0
    private var feet = GaitRules.Feet()
    private var clock = 0.0
    private var stillFor = 0.0
    /// How they looked around when they last did, and how much of that is still in them.
    private var glance: (pose: Figure.Pose, part: Float)?
    private var weariness: Float = 0
    private var gaze: Float = 0
    /// They were as low as after that many seconds of going down when they were asked, and do
    /// not come up from there for it. Or they do it on their feet.
    private var act: (what: Act, elapsed: Double, low: Double, isUpright: Bool)?
    private var actWeight: Float = 0
    /// How fast that is changing, a second.
    private var actSpeed: Float = 0
    /// How the body was held when it was last asked for something, and how long
    /// ago that was.
    private var interrupted: (pose: Figure.Pose, elapsed: Double)?

    /// Whether something they need is running out. It shows in how they walk,
    /// which on an island with no meters is one of the ways you find out.
    var isWeary = false
    /// How cold they are, 0 to 1. It shows as shivering.
    var chill = 0.0
    /// What they carry, once somebody has given them something to carry it with.
    var harness: Harness? { didSet { hands?.harness = harness } }

    init?(_ who: Who, in bundle: Bundle) {
        guard let figure = Figure(named: "person-\(who.rawValue)", in: bundle), figure.clips["idle"] != nil,
              figure.clips["walk"] != nil, figure.clips["run"] != nil else {
            Logger(subsystem: "FarshoreKit", category: "Person").error("no figure called \(who.rawValue, privacy: .public)")
            return nil
        }
        self.who = who
        self.figure = figure
        footing = Footing(figure)
        hands = Hands(figure, on: node)
        neck = figure.bone("Neck")
        head = figure.bone("Head")
        shoulders = ["Spine1", "L Clavicle", "R Clavicle", "L Forearm", "R Forearm"].compactMap(figure.bone)
        landing = figure.clips.filter { ["walk", "weary", "run"].contains($0.key) }.mapValues(figure.landing)
        kneeling = Kneeling(figure)
        let paints = figure.parts.map { Self.paint(who, $0.material, in: bundle) }
        materials = paints
        let made = Self.build(figure, paints)
        bones = made.bones
        node.addChildNode(bones[0])
        made.skins.forEach(node.addChildNode)
        wear(figure.clips["idle"]!.pose(at: 0))
    }

    /// Asked while they are already down, they stay down and go on with it;
    /// asked on the way up, they go back down from there.
    /// - Parameter isUpright: on their feet, and only leaning over as far as their arms need it.
    func perform(_ what: Act, isUpright: Bool = false) {
        defer { if let act, let down = times(of: what)?.down { hands?.begin(what, in: down - act.elapsed) } }
        guard actWeight > 0, let body, let down = kneeling?.down else { return act = (what, 0, 0, isUpright) }
        // The way they are held now fades into going down, from the moment at which that is as low
        // as they are. From its beginning, they came up again first.
        interrupted = (body, 0)
        (actWeight, actSpeed) = (1, 0)
        let low = down.time(asLowAs: body.hips.y)
        act = (what, min(low, down.seconds - Hands.least(for: what)), low, isUpright)
    }

    /// Off again. Nobody walks off from a fall.
    func leave() {
        guard let act, act.what != .fall else { return }
        self.act = nil
        interrupted = nil
        hands?.leave()
    }

    /// On their feet and standing still, at once, whatever they were in the middle
    /// of. A foot that was in the air does not come down here.
    func getUp() {
        act = nil
        actWeight = 0
        actSpeed = 0
        interrupted = nil
        pace = 0
        feet = GaitRules.Feet()
        hands?.rest()
    }

    /// Seconds down, at it, and up again.
    private func times(of what: Act) -> (down: Double, busy: Double, up: Double)? {
        kneeling.map { ($0.down.seconds, Self.busy(what), $0.up.seconds + Kneeling.ease) }
    }

    /// Seconds they stay down there.
    static func busy(_ what: Act) -> Double {
        switch what {
        case .stick, .stoke: 0.35
        case .stone: 0.4
        case .eat, .gather: 0.9
        case .lay, .clear: Laying.seconds
        case .fall: .infinity
        }
    }

    /// Where the breath comes from, in the world.
    var mouth: SIMD3<Float>? { head.map { bones[$0].simdConvertPosition(SIMD3(0, 0, 0), to: nil) + SIMD3(0, 0.05, 0) } }

    /// How high the top of their head is above their feet, just now.
    var tall: Float { mouth.map { $0.y + 0.15 - node.simdWorldPosition.y } ?? 0 }

    /// How far down whatever they are doing has got: 0 standing, 1 at work.
    var isBusy: Bool { act != nil }

    /// Whether their hands do more for that than was recorded. Then it is they who say when they
    /// are there and when they are done, and nobody else: two clocks came apart by a picture.
    private func isByHand(_ what: Act) -> Bool { hands != nil && Hands.isPlanned(what) }

    /// Whether their hands are not done yet with what they went down for. They may be on their
    /// way again by then, and still putting it away.
    var isReaching: Bool {
        if hands?.isAtWork == true { return true }
        guard let act, !isByHand(act.what), let (down, busy, _) = times(of: act.what) else { return false }
        return act.elapsed < down + busy
    }

    /// How much of what they went down for their hands have done, 0 to 1. `nil` until they are at it.
    var done: Double? {
        guard let act else { return hands?.done }
        guard !isByHand(act.what), let (down, busy, _) = times(of: act.what) else { return hands?.done }
        return act.elapsed < down ? nil : min((act.elapsed - down) / busy, 1)
    }

    /// One frame.
    ///
    /// - Parameters:
    ///   - travelled: metres covered since the last one — what the ground says,
    ///     not what the thumb asked for.
    ///   - gaze: where the camera looks, as an angle from where the body faces.
    ///   - aim: what they are to take, while they have not got to it.
    ///   - rise: how far the ground is above the feet, at a spot in the
    ///     figure's own space.
    @discardableResult
    func live(travelled: Double, seconds: Double, gaze toward: Double, aim: Hands.Aim? = nil, on rise: (SIMD2<Float>) -> Float) -> Sounds {
        var heard = Sounds()
        guard seconds > 0 else { return heard }
        clock += seconds
        pace += (travelled / seconds - pace) * (1 - exp(-seconds * 11))
        if travelled == 0, pace < 0.02 { pace = 0 }
        stillFor = pace == 0 && act == nil ? stillFor + seconds : 0
        weariness += ((isWeary ? 1 : 0) - weariness) * Float(1 - exp(-seconds * 1.5))

        var pose = standing(seconds)
        let walk = figure.clips["walk"]!, run = figure.clips["run"]!
        let gait = GaitRules.gait(speed: pace, walk: .init(speed: walk.speed, stride: walk.stride),
                                  run: .init(speed: run.speed, stride: run.stride))
        phase = GaitRules.advance(phase, by: travelled, stride: gait.stride)
        if gait.moving > 0 {
            var step = walk.pose(through: phase), lands = landing["walk"]!
            // The moment a foot comes down moves with the legs it belongs to.
            func turn(into way: String, _ part: Double) {
                guard part > 0.01, let clip = figure.clips[way], let there = landing[way] else { return }
                step = step.toward(clip.pose(through: phase), Float(part))
                lands = GaitRules.between(lands, there, part)
            }
            turn(into: "weary", Double(weariness) * 0.85)
            turn(into: "run", gait.running)
            pose = pose.toward(step, Float(gait.moving))
            heard.hurry = gait.running
            // Nearly standing, neither of them is off the ground to speak of.
            heard.feet = gait.moving > 0.1 ? feet.move(to: phase, landing: lands) : feet.stand()
        }
        pose = doing(pose, seconds, &heard)
        if let news = hands?.go(on: seconds, to: aim) { (heard.isAtIt, heard.hasDrawn) = (heard.isAtIt || news.isThere, news.hasDrawn) }
        look(&pose, toward, seconds)
        shiver(&pose)
        hands?.lean(&pose, downAt: knelt(from: pose), on: rise)
        if let footing { pose = footing.settle(pose, on: rise) }
        hands?.reach(&pose)
        wear(pose)
        hands?.carry(pose, seconds)
        return heard
    }

    // MARK: - What the body does

    private func standing(_ seconds: Double) -> Figure.Pose {
        var pose = figure.clips["idle"]!.pose(at: clock)
        // Left alone long enough, anybody looks around. Off in the middle of it, they are done
        // with it soon, but not from one picture to the next.
        if let look = figure.clips["look"] {
            let into = (stillFor - 9).truncatingRemainder(dividingBy: 23)
            if stillFor > 9, into < look.seconds {
                let edge = min(into, look.seconds - into) / 0.5
                glance = (look.pose(at: into), Float(min(max(edge, 0), 1)))
            } else if let last = glance {
                let part = last.part - Float(seconds) / 0.3
                glance = part > 0 ? (last.pose, part) : nil
            }
        }
        if let glance { pose = pose.toward(glance.pose, glance.part) }
        if weariness > 0.01, let breathe = figure.clips["breathe"] { pose = pose.toward(breathe.pose(at: clock), weariness) }
        return pose
    }

    /// Down on one knee, busy for a moment, and up again.
    private func doing(_ pose: Figure.Pose, _ seconds: Double, _ heard: inout Sounds) -> Figure.Pose {
        guard let kneeling else { return pose }
        var wanted: Float = 0
        if var going = act, let (down, busy, up) = times(of: going.what) {
            let before = going.elapsed
            going.elapsed += seconds
            if going.elapsed > down + busy + up {
                act = nil
            } else {
                act = going
                wanted = going.isUpright ? 0 : 1
                let t = going.elapsed
                if going.what != .fall, !isByHand(going.what), before <= down, t > down { heard.isAtIt = true }
                /// How much of that time is over, slowly at first and slowly at last.
                func part(from: Double, to: Double, _ now: Double) -> Float { simd_smoothstep(Float(from), Float(to), Float(now)) }
                if t < down || going.what == .fall {
                    let now = max(t, going.low)
                    actPose = pose.toward(kneeling.down.pose(at: now), part(from: 0, to: 0.4, now))
                } else {
                    // Every recording goes on while the next one takes over, and that one has begun by
                    // then. Held still where they meet, they stopped dead there.
                    let now = t - down, atIt = part(from: 0, to: 0.5, now) * (1 - part(from: busy - 0.5, to: busy, now))
                    actPose = kneeling.down.pose(at: t).toward(kneeling.up.pose(at: now - busy), part(from: 0, to: busy, now))
                        .toward(kneeling.work.pose(at: now), atIt).toward(pose, part(from: busy + up - 2 * Kneeling.ease, to: busy + up, now))
                }
                if var held = interrupted, let next = actPose {
                    held.elapsed += seconds
                    interrupted = held.elapsed < 0.3 ? held : nil
                    actPose = held.pose.toward(next, simd_smoothstep(0, 0.3, Float(held.elapsed)))
                }
            }
        }
        // From rest and back to rest, in about a quarter of a second. At full speed from the first
        // picture on, whoever walked off from their knees jumped up.
        let left = actWeight - wanted, push = actSpeed + 20 * left, fade = Float(exp(-20 * seconds))
        actWeight = min(max(wanted + (left + push * Float(seconds)) * fade, 0), 1)
        actSpeed = (actSpeed - 20 * push * Float(seconds)) * fade
        // At a hundredth it is not over yet: a leg that is almost straight makes centimetres at the
        // knee of millimetres at the hips. At a millionth it is. Left alone it would never quite be.
        if wanted == 0, actWeight < 1e-6 { (actWeight, actSpeed) = (0, 0) }
        let now = actPose.map { pose.toward($0, actWeight) } ?? pose
        body = now
        return now
    }
    /// How they are held once they are down there, for as long as they are not. The nearer they are to
    /// it the more it is how they are held now, and they come to rest there without a jerk.
    private func knelt(from now: Figure.Pose) -> Figure.Pose? {
        guard let act, let down = kneeling?.down, !act.isUpright, act.elapsed < down.seconds else { return nil }
        return down.pose(at: down.seconds).toward(now, simd_smoothstep(0.4, 1, Float(act.elapsed / down.seconds)))
    }
    private var actPose: Figure.Pose?
    /// How they were held in the last picture, before the ground and the camera had their say.
    private var body: Figure.Pose?

    /// Eyes go where the camera goes, as far as a neck allows.
    private func look(_ pose: inout Figure.Pose, _ toward: Double, _ seconds: Double) {
        guard let neck, let head else { return }
        var angle = toward.truncatingRemainder(dividingBy: 2 * .pi)
        if angle > .pi { angle -= 2 * .pi }
        if angle < -.pi { angle += 2 * .pi }
        // Straight behind is nowhere: a head that snapped from one shoulder to
        // the other would be worse than one that stayed put.
        let wanted = abs(angle) > 2.3 || act != nil ? 0 : Float(min(max(angle, -1.0), 1.0))
        gaze += (wanted - gaze) * Float(1 - exp(-seconds * 5))
        guard abs(gaze) > 0.01 else { return }
        let turns = figure.joints(of: pose).turns
        let part = simd_quatf(angle: gaze * 0.42, axis: SIMD3(0, 1, 0))
        let above = figure.bones[neck].parent
        let bent = part * turns[neck]
        pose.turns[neck] = turns[above].inverse * bent
        pose.turns[head] = bent.inverse * (part * part) * turns[head]
    }

    /// It comes in fits, through the shoulders and down the arms.
    private func shiver(_ pose: inout Figure.Pose) {
        guard chill > 0.01 else { return }
        let fit = 0.3 + 0.7 * max(sin(clock * 1.7) * sin(clock * 0.61 + 1), 0)
        for (i, bone) in shoulders.enumerated() {
            let shake = Float(sin(clock * 55 + Double(i) * 1.9) * 0.030 * chill * fit)
            pose.turns[bone] = pose.turns[bone] * simd_quatf(angle: shake, axis: simd_normalize(SIMD3(1, 0.4, 0.6)))
        }
    }

    private func wear(_ pose: Figure.Pose) {
        bones[0].simdPosition = pose.hips
        for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
    }

    // MARK: - The body

    private static func build(_ figure: Figure, _ paints: [SCNMaterial]) -> (skins: [SCNNode], bones: [SCNNode]) {
        let bones = figure.bones.map { bone in
            let node = SCNNode()
            node.name = bone.name
            node.simdPosition = bone.offset
            return node
        }
        for (i, bone) in figure.bones.enumerated() where bone.parent >= 0 { bones[bone.parent].addChildNode(bones[i]) }

        let sources: [SCNGeometrySource] = [.points(figure.points), .normals(figure.normals), .uvs(figure.uvs)]
        let skins = [false, true].map { isHair in
            let worn = zip(figure.parts, paints).filter { ($0.0.material == hair) == isHair }
            let geometry = SCNGeometry(sources: sources, elements: worn.map { part, _ in
                SCNGeometryElement(indices: Array(figure.indices[part.first..<(part.first + part.count)]), primitiveType: .triangles)
            })
            geometry.materials = worn.map(\.1)
            let skin = Self.skin(geometry, weights: figure.weights, holds: figure.holds, bones: bones, unposed: figure.unposed)
            // Hair stands up in strips, and each would draw a dark line across the next.
            // The head under it has a shadow already.
            skin.castsShadow = !isHair
            return skin
        }
        return (skins, bones)
    }

    /// Something that is held by bones, and moves as they do.
    static func skin(_ geometry: SCNGeometry, weights: [SIMD4<Float>], holds: [SIMD4<UInt16>], bones: [SCNNode], unposed: [simd_float4x4]) -> SCNNode {
        let parts = SCNGeometrySource(data: weights.withUnsafeBytes { Data($0) }, semantic: .boneWeights,
                                      vectorCount: weights.count, usesFloatComponents: true, componentsPerVector: 4,
                                      bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let which = SCNGeometrySource(data: holds.withUnsafeBytes { Data($0) }, semantic: .boneIndices,
                                      vectorCount: holds.count, usesFloatComponents: false, componentsPerVector: 4,
                                      bytesPerComponent: 2, dataOffset: 0, dataStride: MemoryLayout<SIMD4<UInt16>>.stride)
        let skin = SCNNode(geometry: geometry)
        skin.skinner = SCNSkinner(baseGeometry: geometry, bones: bones, boneInverseBindTransforms: unposed.map { NSValue(scnMatrix4: SCNMatrix4($0)) },
                                  boneWeights: parts, boneIndices: which)
        skin.skinner?.skeleton = bones[0]
        // Modelled with arms out; what they are doing now fits in the same box.
        skin.boundingBox = (SCNVector3(-1.1, -0.6, -1.1), SCNVector3(1.1, 2.2, 1.1))
        return skin
    }

    /// What the file of a figure calls that part of it.
    static let hair = "opacity"

    /// What something they are made of, or have on, is painted as.
    enum Stuff { case skin, hair, cloth }

    private static func paint(_ who: Who, _ part: String, in bundle: Bundle) -> SCNMaterial {
        let material = paint("person-\(who.rawValue)-\(part)", as: part == hair ? .hair : .skin, in: bundle)
        material.name = part
        return material
    }

    /// A colour, how it is folded, and wet up to where the water has been.
    static func paint(_ name: String, as stuff: Stuff, in bundle: Bundle) -> SCNMaterial {
        let material = SCNMaterial(), isHair = stuff == .hair
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color(name, isHair ? "png" : "jpg", in: bundle)), forKey: "personColor")
        material.setValue(Textures.property(isHair ? nil : Textures.data(name + "-n", in: bundle)), forKey: "personShape")
        material.setValue(NSValue(scnVector4: SCNVector4(isHair ? 1 : 0, -1000, 0, 0)), forKey: "personLook")
        // Nowhere, until somebody says.
        material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "personSun")
        return stuff == .cloth ? IslandLook.outdoors(material, surface: Shaders.cloth, geometry: Shaders.clothShape)
            : IslandLook.outdoors(material, surface: Shaders.person, geometry: Shaders.personShape)
    }
}

/// Getting down on one knee, being busy there, and getting up, out of three recordings.
private struct Kneeling {
    let down: Part, work: Figure.Clip, up: Part
    /// Seconds after they are up until they stand at ease. They begin with it as long before that.
    static let ease = 0.2

    /// In the studio they were somewhere else each time. Here their feet are where they were when
    /// they had knelt down, or they would slide there.
    init?(_ figure: Figure) {
        guard let kneel = figure.clips["kneel"], var work = figure.clips["work"], var rise = figure.clips["rise"], min(kneel.frames, rise.frames) > 1 else { return nil }
        let toes = ["L Toe0", "R Toe0"].compactMap(figure.bone)
        func stand(_ clip: Figure.Clip, at time: Double) -> SIMD3<Float> {
            let places = figure.joints(of: clip.pose(at: time)).places
            return toes.reduce(.zero) { $0 + places[$1] / Float(toes.count) } * SIMD3(1, 0, 1)
        }
        let there = stand(kneel, at: kneel.seconds), way = (work: there - stand(work, at: 0), rise: there - stand(rise, at: 0))
        for i in work.hips.indices { work.hips[i] += way.work }
        for i in rise.hips.indices { rise.hips[i] += way.rise }
        (self.work, down, up) = (work, Part(kneel, within: 0.85), Part(rise, within: 1.05))
    }

    /// So much of a recording as they move in. They stood about before it and stayed there after it,
    /// for longer than it took them.
    struct Part {
        private let clip: Figure.Clip
        /// Where in it that begins, and how many seconds of it go by in one: they recorded it at
        /// their leisure, and here it is done by somebody who is hungry.
        private let from: Double, rate: Double
        let seconds: Double

        init(_ clip: Figure.Clip, within most: Double) {
            // Slower than that they only sway.
            let moves = zip(clip.hips, clip.hips.dropFirst()).map { simd_distance($0, $1) * Float(clip.fps) > 0.2 }
            let first = moves.firstIndex(of: true) ?? 0, last = moves.lastIndex(of: true) ?? moves.count - 1
            let long = Double(last + 1 - first) / clip.fps
            self.clip = clip
            from = Double(first) / clip.fps
            seconds = min(long, most)
            rate = long / seconds
        }

        /// It goes on after that for as long as they stayed there.
        func pose(at time: Double) -> Figure.Pose { clip.pose(at: from + time * rate) }

        /// When they are as low as that, going down.
        func time(asLowAs high: Float) -> Double {
            let frame = clip.hips.firstIndex { $0.y <= high } ?? clip.frames - 1
            return min(max(Double(frame) / clip.fps - from, 0) / rate, seconds)
        }
    }
}
