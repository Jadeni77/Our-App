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
        /// A plant out of the ground with both hands, and the root of it into the sack. And one of those into the ground.
        case pull, plant
        /// Laying a fire, and putting one out and taking it apart.
        case lay, clear
        /// Making one of those.
        case make(Tool)
        /// Roasting a piece of meat over a fire, and eating it.
        case roast
        /// A log off the ground and onto the shoulder.
        case lift
        /// Felling a tree, and digging, on their feet: one stroke after the other, until they are told that it is done.
        case chop, dig
        /// Drawing back their spear, on their feet as well, until they let go of it or lower it.
        case aim
        /// Getting it from where it is, on their feet, or off the ground.
        case fetch, pick
        /// Swinging out their rod, and standing there with it until they are told what to do with what is on it.
        case fish
        /// Going down and not getting up.
        case fall
        /// Getting down in front of a shelter, and staying there until they lie in it. And getting up there again.
        case bed, wake
        /// Setting up a trap, and taking one apart.
        case set, fold
        /// Putting up a rack, and taking it apart. And putting things into one, or taking them out of it. All of that they do on their feet.
        case putUp, takeApart, stow(Stowing)

        var isAtRack: Bool { switch self { case .putUp, .takeApart, .stow: true; default: false } }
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
        /// Whether an axe has just gone into the wood.
        var hasStruck = false
        /// Whether a spear has just left their hand, and what there is to hear of it until then.
        var hasThrown = false
        var noise: Noise?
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
    /// When in their walk the left foot swings past the right one.
    private let passing: Double
    private let kneeling: Kneeling?

    private var pace = 0.0
    private var phase = 0.0
    private var feet = GaitRules.Feet()
    /// Where their boots are, and how much of a turn is still to come, as their shoulders have it.
    private var boots = Boots()
    private var stood = Footing.Stood(), lead: Float = 0
    private var clock = 0.0
    private var stillFor = 0.0
    /// The step back they are taking: how much of it they have done, how long it is, and how much of
    /// that is still to be seen in how they stand.
    private var back: (gone: Double, whole: Double, part: Float)?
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
    /// Whether they lie there with their eyes shut, breathing, and do nothing else.
    private(set) var isAsleep = false
    private let eyes: SCNMorpher?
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
        passing = figure.passing(of: figure.clips["walk"]!)
        kneeling = Kneeling(figure)
        let paints = figure.parts.map { Self.paint(who, $0.material, in: bundle) }
        materials = paints
        let made = Self.build(figure, paints)
        bones = made.bones
        eyes = made.eyes
        node.addChildNode(bones[0])
        made.skins.forEach(node.addChildNode)
        wear(figure.clips["idle"]!.pose(at: 0))
    }

    /// Asked while they are already down, they stay down and go on with it;
    /// asked on the way up, they go back down from there.
    /// - Parameter isUpright: on their feet, and only leaning over as far as their arms need it.
    func perform(_ what: Act, isUpright: Bool = false) {
        guard what != .chop, what != .dig, what != .aim, what != .fetch, what != .fish else {
            // Whoever still has their spear in their hand goes on with it from there, and does not stop first. Nor does anybody who is at it already.
            let goesOn = what == .chop || what == .dig || what == .fish ? act?.what == what : hands?.cast != nil
            if !goesOn, actWeight > 0, let body { (interrupted, actWeight, actSpeed) = ((body, 0), 1, 0) }
            act = (what, 0, 0, true)
            hands?.begin(what, in: 0)
            return
        }
        guard !what.isAtRack else {
            act = (what, 0, 0, true)
            hands?.begin(what, in: Hands.least(for: what) + 0.05)
            return
        }
        defer { if let act, let down = times(of: what)?.down { hands?.begin(what, in: down - act.elapsed) } }
        guard actWeight > 0, let body, let down = kneeling?.down else { return act = (what, 0, 0, isUpright) }
        // The way they are held now fades into going down, from the moment at which that is as low
        // as they are. From its beginning, they came up again first.
        interrupted = (body, 0)
        (actWeight, actSpeed) = (1, 0)
        let low = down.time(asLowAs: body.hips.y)
        act = (what, min(low, down.seconds - Hands.least(for: what)), low, isUpright)
    }

    /// Off again. Nobody walks off from a fall, or from their spear with a hand on it before that is out of the ground, or up from it.
    func leave() {
        guard let act, act.what != .fall, hands?.cast?.isStuck != true else { return }
        self.act = nil
        interrupted = nil
        hands?.leave()
    }

    /// More of the same that they are at: see `Stowing.and`.
    func goOn(with stowing: Stowing) {
        act?.what = .stow(stowing)
        hands?.goOn(with: stowing)
    }

    /// That was the last stroke: the axe goes back to where it was. When a tree goes over they watch it
    /// first.
    func finish(watching: Bool = false) { hands?.finish(after: watching ? 2.8 : 0.05) }

    /// They are to go on somewhere else, and take the spade along in their hands. Whether they can set off with it, and until they are at it again.
    func takeAlong() { hands?.carry() }
    var hasItAlong: Bool { hands?.strokes?.isCarried == true }

    /// They let go of the spear, or put it back.
    func letGo() { hands?.letGo() }
    func lower() { hands?.lower() }

    /// They pull up their rod, and there is a fish on it or not. It gets away. They have it out of the water.
    func strike(_ isOn: Bool) { hands?.strike(isOn) }
    func lose() { hands?.lose() }
    func land() { hands?.land() }

    /// Where the middle of a tree is best that is so thick, to be felled from where they stand: how far
    /// to their left, and how far in front of them.
    func stand(by thick: Double) -> SIMD2<Double>? { hands?.chopping.map { SIMD2($0.stand(by: Float(thick))) } }

    /// One step back, to that far from where they are now.
    func stepBack(by left: Double) {
        let gone = back?.gone ?? 0
        back = (gone, gone + left, back?.part ?? 1)
    }

    /// On their feet and standing still, at once, whatever they were in the middle
    /// of. A foot that was in the air does not come down here.
    func getUp() {
        act = nil
        actWeight = 0
        actSpeed = 0
        interrupted = nil
        isAsleep = false
        pace = 0
        back = nil
        feet = GaitRules.Feet()
        (boots, stood, lead) = (Boots(), Footing.Stood(), 0)
        hands?.rest()
    }

    /// Asleep on their right side, at once: with their face to where they would look if they stood, and their head to their right.
    func lieDown() {
        getUp()
        isAsleep = figure.clips["sleep"] != nil
    }

    /// Down on one knee, at once, and about to get up, so many seconds from now.
    func wakeUp(after seconds: Double = 0) {
        getUp()
        guard let down = times(of: .wake)?.down else { return }
        (act, actWeight) = ((.wake, down - seconds, down, false), 1)
    }

    /// Whether their boots have not come round yet with the rest of them.
    var isWrung: Bool { boots.isWrung }

    /// How much room their boots take up in front of where they stand, down on one knee.
    var room: Double { kneeling.map { Double($0.room) } ?? 0 }

    /// Seconds down, at it, and up again.
    private func times(of what: Act) -> (down: Double, busy: Double, up: Double)? {
        kneeling.map { ($0.down.seconds, Self.busy(what), $0.up.seconds * Self.heavy(what) + Kneeling.ease) }
    }

    /// How many times as long it takes them to get up again as it would without what they have by then.
    private static func heavy(_ what: Act) -> Double { what == .lift ? 1.35 : 1 }

    /// Seconds they stay down there.
    static func busy(_ what: Act) -> Double {
        switch what {
        case .stick, .stoke: 0.35
        case .pick: 0.2
        case .stone: 0.4
        case .eat, .gather: 0.9
        case .lay, .clear: Laying.seconds
        case .set, .fold: Trapping.seconds
        case .make: Making.seconds
        case .pull: Pulling.rises
        case .plant: Planting.seconds
        case .roast: Roasting.seconds
        case .lift: 0.15
        case .wake: 0.5
        case .chop, .dig, .aim, .fetch, .fish, .fall, .bed, .putUp, .takeApart, .stow: .infinity
        }
    }

    /// Where the breath comes from, in the world.
    var mouth: SIMD3<Float>? { head.map { bones[$0].simdConvertPosition(SIMD3(0, 0, 0), to: nil) + SIMD3(0, 0.05, 0) } }

    /// How high the top of their head is above their feet, just now.
    var tall: Float { mouth.map { $0.y + 0.15 - node.simdWorldPosition.y } ?? 0 }

    /// Whether they are down for something, or on their way there or up again.
    var isBusy: Bool { act != nil }

    /// One frame.
    ///
    /// - Parameters:
    ///   - travelled: metres covered since the last one — what the ground says,
    ///     not what the thumb asked for. Less than nothing is backwards.
    ///   - move: the same as seen from how they stand, and how they turn round. Straight ahead, if nobody says.
    ///   - gaze: where the camera looks, as an angle from where the body faces.
    ///   - aim: what they are to take, while they have not got to it.
    ///   - log: the one that they have.
    ///   - rise: how far the ground is above the feet, at a spot in the
    ///     figure's own space.
    @discardableResult
    func live(travelled: Double, move: Boots.Move? = nil, seconds: Double, gaze toward: Double, aim: Hands.Aim? = nil, log: Carrying? = nil, on rise: (SIMD2<Float>) -> Float) -> Sounds {
        var heard = Sounds()
        guard seconds > 0 else { return heard }
        hands?.log = log
        clock += seconds
        blink(seconds)
        if isAsleep, let sleep = figure.clips["sleep"] {
            wear(sleep.pose(at: clock))
            return heard
        }
        pace += (travelled / seconds - pace) * (1 - exp(-seconds * 11))
        if travelled == 0, pace < 0.02 { pace = 0 }
        stillFor = pace == 0 && act == nil ? stillFor + seconds : 0
        weariness += ((isWeary ? 1 : 0) - weariness) * Float(1 - exp(-seconds * 1.5))

        var pose = standing(seconds)
        let walk = figure.clips["walk"]!, run = figure.clips["run"]!
        let gait = GaitRules.gait(speed: pace, walk: .init(speed: walk.speed, stride: walk.stride),
                                  run: .init(speed: run.speed, stride: run.stride))
        // From a stand they set off with the foot in the air that is on the side they turn to, and not in the middle of a stride with both feet apart.
        if pace == 0 { phase = passing + ((move?.left ?? 0) < 0 ? 0.5 : 0) }
        phase = GaitRules.advance(phase, by: travelled, stride: gait.stride)
        var landed: [Int] = []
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
            // Whoever stops has that foot in the air for longer than the walk does.
            if gait.moving > 0.1, travelled > pace * seconds / 2 { landed = feet.move(to: phase, landing: lands) } else { feet.stand() }
        }
        let (ahead, isUp, down) = steppingBack(&pose, max(-travelled, 0), seconds, &heard)
        if let news = hands?.go(on: seconds, to: aim) { (heard.isAtIt, heard.hasDrawn, heard.hasStruck, heard.hasThrown, heard.noise) = (news.isThere, news.hasDrawn, news.hasStruck, news.hasThrown, news.noise) }
        pose = doing(pose, seconds)
        for i in pose.ankles.indices { pose.ankles[i].z += ahead[i] }
        if let footing {
            var places = footing.places(in: pose)
            // Of a step back they only have the heels in the air. Whoever walks on in the middle of it does that as always.
            let isGoingBack = back != nil && travelled <= 0
            if isGoingBack { for i in places.indices { places[i].up = isUp[i] ? 1 : 0 } }
            // Going down on a knee has a step in it, and so has digging. Whoever is still stepping back takes that one first.
            let own = back == nil ? recorded.map { footing.places(in: $0) } : nil
            if let own, let recordedFeet { for i in places.indices { places[i].goes = simd_smoothstep(0.1, 0.5, simd_distance(own[i].at, recordedFeet[i]) / seconds) } }
            recordedFeet = own?.map(\.at)
            if act?.isUpright == true { for i in places.indices { places[i].isHeard = own != nil } }
            let isBusy = act.map { ($0.isUpright ? own != nil : $0.elapsed > 0.15) && back == nil && gait.moving < 0.5 } ?? false
            // Of a step back they have heard that one already.
            if isGoingBack { landed = down }
            let heels = landed.filter { boots.hear($0) }.count, late = boots.go(move ?? Boots.Move(by: SIMD2(0, travelled)), to: places, isBusy: isBusy, on: seconds)
            heard.feet += late + (isGoingBack ? 0 : heels)
            pose = footing.put(pose, at: boots.all, &stood, seconds: seconds)
        } else {
            heard.feet += landed.count
        }
        look(&pose, toward, seconds)
        // Whoever turns round does it from the top: first their eyes, then their shoulders, and their feet last.
        lead += (min(max(Float(move?.left ?? 0), -1), 1) - lead) * Float(1 - exp(-seconds * 10))
        if abs(lead) > 0.001 { hands?.turn(&pose, by: lead * 0.25) }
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

    /// First with the left foot and then with the right one, like half a stride the other way round.
    /// While one of them is on its way the other one stays where it is.
    ///
    /// - Returns: how far each of them is in front of where it belongs, whether it is in the air, and which of them are down again and have been heard.
    private func steppingBack(_ pose: inout Figure.Pose, _ covered: Double, _ seconds: Double, _ heard: inout Sounds) -> (ahead: SIMD2<Float>, isUp: [Bool], down: [Int]) {
        // One that they have not begun is asked for again in the next picture, or it is not wanted any more. It held both of their feet on the ground for good.
        if let back, back.gone == 0, covered == 0 { self.back = nil }
        guard var step = back else { return (.zero, [false, false], []) }
        let was = step.gone / step.whole
        step.gone += covered
        // They are there, or something is in their way.
        if covered == 0, step.gone > 0 { step.part *= Float(exp(-seconds * 12)) }
        back = step.part > 0.01 ? step : nil

        let now = min(step.gone / step.whole, 1), ways = [(lifts: 0.0, lands: 0.42), (lifts: 0.5, lands: 0.95)]
        heard.feet += ways.filter { was < $0.lands && now >= $0.lands }.count
        let stood = pose, feet = figure.feet(of: stood), much = 0.6 * simd_smoothstep(0, 0.15, now) * simd_smoothstep(0, 0.15, 1 - now)
        pose = pose.toward(figure.clips["walk"]!.pose(through: passing - now / 2), Float(much) * step.part)
        // It is the toes that stay where they are. The heels come up.
        for (i, foot) in figure.feet(of: pose).enumerated() {
            let at = stood.ankles[i] + feet[i] - foot
            (pose.ankles[i].x, pose.ankles[i].z) = (at.x, at.z)
        }
        let left = ways.map { step.gone - step.whole * simd_smoothstep($0.lifts, $0.lands, now) }
        return (SIMD2(Float(left[0]), Float(left[1])) * step.part, ways.map { now > $0.lifts && now < $0.lands }, ways.indices.filter { now >= ways[$0].lands })
    }

    /// Down on one knee, busy for a moment, and up again. Or at a tree, or with their spear.
    private func doing(_ pose: Figure.Pose, _ seconds: Double) -> Figure.Pose {
        recorded = nil
        guard let kneeling else { return pose }
        var wanted: Float = 0
        if act?.what == .chop || act?.what == .dig || act?.what == .fish {
            // For as long as the axe, the spade or the rod is anywhere but on their back.
            if let own = hands?.body(over: pose) {
                wanted = 1
                (recorded, actPose) = (hands?.stance, goingOn(to: own, seconds))
            } else {
                act = nil
            }
        } else if act?.what == .aim || act?.what == .fetch, hands?.isAtWork == true {
            wanted = 1
        } else if act?.what == .aim || act?.what == .fetch {
            // They stand on both feet again.
            act = nil
        } else if act?.what.isAtRack == true {
            // They stand there as they stand anywhere. Only their hands know how long that takes.
            if hands?.isAtWork != true { act = nil }
        } else if var going = act, let (down, busy, up) = times(of: going.what) {
            going.elapsed += seconds
            if going.elapsed > down + busy + up {
                act = nil
            } else {
                act = going
                wanted = going.isUpright ? 0 : 1
                let t = going.elapsed
                /// How much of that time is over, slowly at first and slowly at last.
                func part(from: Double, to: Double, _ now: Double) -> Float { simd_smoothstep(Float(from), Float(to), Float(now)) }
                if t < down || going.what == .fall || going.what == .bed {
                    let now = max(t, going.low)
                    let down = kneeling.down.pose(at: now)
                    (recorded, actPose) = (down, pose.toward(down, part(from: 0, to: 0.4, now)))
                } else {
                    // Every recording goes on while the next one takes over, and that one has begun by
                    // then. Held still where they meet, they stopped dead there.
                    let now = t - down, atIt = part(from: 0, to: 0.5, now) * (1 - part(from: busy - 0.5, to: busy, now))
                    let own = kneeling.down.pose(at: t).toward(kneeling.up.pose(at: (now - busy) / Self.heavy(going.what)), part(from: 0, to: busy, now))
                        .toward(kneeling.work.pose(at: now), atIt)
                    (recorded, actPose) = (own, own.toward(pose, part(from: busy + up - 2 * Kneeling.ease, to: busy + up, now)))
                }
                actPose = actPose.map { goingOn(to: $0, seconds) }
            }
        }
        // This one goes on while they go over to something else, or their arms would stop dead. Off with a spear that they have only
        // picked up or made, they are not on their feet yet, and get up like anybody else.
        if let hands, let cast = hands.cast, let throwing = hands.throwing, act?.what == .aim || act?.what == .fetch || act == nil && !cast.isFetching {
            actPose = goingOn(to: throwing.body(at: cast.picture, over: pose), seconds)
        }
        // And so does the one with a rod that they were just swinging.
        if act == nil, let hands, let fisher = hands.fisher, fisher.picture < Fishing.ends, let own = hands.body(over: pose) { actPose = goingOn(to: own, seconds) }
        // From rest and back to rest, in about a quarter of a second. At full speed from the first
        // picture on, whoever walked off from their knees jumped up.
        // Whoever was swinging a rod is bent over much farther than anybody else, and takes a little longer for that.
        let quick: Float = hands?.fisher == nil ? 20 : 14
        let left = actWeight - wanted, push = actSpeed + quick * left, fade = exp(-quick * Float(seconds))
        actWeight = min(max(wanted + (left + push * Float(seconds)) * fade, 0), 1)
        actSpeed = (actSpeed - quick * push * Float(seconds)) * fade
        // At a hundredth it is not over yet: a leg that is almost straight makes centimetres at the
        // knee of millimetres at the hips. At a millionth it is. Left alone it would never quite be.
        if wanted == 0, actWeight < 1e-6 { (actWeight, actSpeed) = (0, 0) }
        let now = actPose.map { pose.toward($0, actWeight) } ?? pose
        body = now
        return now
    }
    /// From how they were held when they were last asked for something.
    private func goingOn(to next: Figure.Pose, _ seconds: Double) -> Figure.Pose {
        guard var held = interrupted else { return next }
        held.elapsed += seconds
        interrupted = held.elapsed < 0.3 ? held : nil
        return held.pose.toward(next, simd_smoothstep(0, 0.3, Float(held.elapsed)))
    }

    /// How they are held once they are down there, for as long as they are not. The nearer they are to
    /// it the more it is how they are held now, and they come to rest there without a jerk.
    private func knelt(from now: Figure.Pose) -> Figure.Pose? {
        guard let act, let down = kneeling?.down, !act.isUpright, act.elapsed < down.seconds else { return nil }
        return down.pose(at: down.seconds).toward(now, simd_smoothstep(0.4, 1, Float(act.elapsed / down.seconds)))
    }
    private var actPose: Figure.Pose?
    /// What they do as it was recorded, before it is faded in or out, and where its feet were in the last picture.
    private var recorded: Figure.Pose?, recordedFeet: [SIMD2<Double>]?
    /// How they were held in the last picture, before the ground and the camera had their say.
    private var body: Figure.Pose?

    /// Eyes go where the camera goes, as far as a neck allows.
    private func look(_ pose: inout Figure.Pose, _ toward: Double, _ seconds: Double) {
        guard let neck, let head else { return }
        var angle = toward.truncatingRemainder(dividingBy: 2 * .pi)
        if angle > .pi { angle -= 2 * .pi }
        if angle < -.pi { angle += 2 * .pi }
        // Straight behind is nowhere: a head that snapped from one shoulder to
        // the other would be worse than one that stayed put. And nobody looks through a log.
        let wanted = abs(angle) > 2.3 || act != nil ? 0 : min(max(Float(angle), -1), hands?.log?.view ?? 1)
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

    /// Nobody keeps their eyes open for long, and nobody blinks like a clock.
    private func blink(_ seconds: Double) {
        guard let eyes else { return }
        lids.wait -= seconds
        if lids.wait < -Self.blinking { lids.wait = 1.6 + 4.4 * lids.random.nextDouble() }
        // Shut before one can see them go, and open again a little more slowly.
        let into = -lids.wait / Self.blinking, shut = isAsleep ? 1 : into > 0 ? simd_smoothstep(0, 0.35, into) * (1 - simd_smoothstep(0.5, 1, into)) : 0
        guard shut != lids.shut else { return }
        lids.shut = shut
        eyes.setWeight(CGFloat(shut), forTargetAt: 0)
    }
    /// It begins with one, while nobody is looking yet: the first time that anything is drawn takes the longest.
    private var lids = (wait: 0.0, shut: 0.0, random: SeededRandom(seed: 0xE7E5))
    private static let blinking = 0.2

    private func wear(_ pose: Figure.Pose) {
        bones[0].simdPosition = pose.hips
        for (bone, turn) in zip(bones, pose.turns) { bone.simdOrientation = turn }
    }

    // MARK: - The body

    private static func build(_ figure: Figure, _ paints: [SCNMaterial]) -> (skins: [SCNNode], bones: [SCNNode], eyes: SCNMorpher?) {
        let bones = Skin.bones(of: figure)
        let sources: [SCNGeometrySource] = [.points(figure.points), .normals(figure.normals), .uvs(figure.uvs)]
        let hold = Skin.Hold(figure.weights, by: figure.holds)
        let skins = [false, true].map { isHair in
            let worn = zip(figure.parts, paints).filter { ($0.0.material == hair) == isHair }
            let geometry = SCNGeometry(sources: sources, elements: worn.map { part, _ in
                SCNGeometryElement(indices: Array(figure.indices[part.first..<(part.first + part.count)]), primitiveType: .triangles)
            })
            geometry.materials = worn.map(\.1)
            let skin = Skin.node(geometry, hold, bones: bones, unposed: figure.unposed)
            if !isHair { skin.morpher = Skin.Other(figure)?.morpher(geometry.elements) }
            // Hair stands up in strips, and each would draw a dark line across the next.
            // The head under it has a shadow already.
            skin.castsShadow = !isHair
            return skin
        }
        return (skins, bones, skins[0].morpher)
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
        let isCloth = stuff == .cloth, isHair = stuff == .hair
        let material = IslandLook.outdoors(surface: isCloth ? Shaders.cloth : Shaders.person, geometry: isCloth ? Shaders.clothShape : Shaders.personShape)
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color(name, isHair ? "png" : "jpg", in: bundle)), forKey: "personColor")
        material.setValue(Textures.property(isHair ? nil : Textures.data(name + "-n", in: bundle)), forKey: "personShape")
        material.setValue(NSValue(scnVector4: SCNVector4(isHair ? 1 : 0, -1000, 0, 0)), forKey: "personLook")
        // Nowhere, until somebody says.
        material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "personSun")
        return material
    }
}

/// Getting down on one knee, being busy there, and getting up, out of three recordings.
private struct Kneeling {
    let down: Part, work: Figure.Clip, up: Part
    /// How far the tip of their front boot is then from where they stood.
    let room: Float
    /// Seconds after they are up until they stand at ease. They begin with it as long before that.
    static let ease = 0.2

    /// They kneel down where they stand, and get up again there. In the studio they were somewhere
    /// else each time.
    init?(_ figure: Figure) {
        guard let idle = figure.clips["idle"], let kneel = figure.clips["kneel"], let work = figure.clips["work"], let rise = figure.clips["rise"],
              min(kneel.frames, rise.frames) > 1 else { return nil }
        let stand = figure.toes(of: idle.frame(0)), down = Self.planted(kneel, of: figure, from: stand)
        self.down = Part(down.clip, within: 0.9)
        self.work = Self.planted(work, of: figure, from: down.feet).clip
        up = Part(Self.planted(rise, of: figure, from: down.feet, to: stand[0]).clip, within: 1.1)
        room = down.feet.map(\.z).max()! + 0.09
    }

    /// The same recording, and what stands on the ground stays where it is. In the studio they
    /// dragged their feet over the floor by up to twelve centimetres.
    ///
    /// The right one never leaves the ground, and all the rest of them goes along with it. With the
    /// left one they may take a step. Then it stays where it comes down.
    ///
    /// - Parameters:
    ///   - feet: where they are in the beginning.
    ///   - back: where the left one comes down, if not where it would by itself.
    /// - Returns: where they are in the end as well.
    private static func planted(_ clip: Figure.Clip, of figure: Figure, from feet: [SIMD3<Float>], to back: SIMD3<Float>? = nil) -> (clip: Figure.Clip, feet: [SIMD3<Float>]) {
        let was = (0..<clip.frames).map { figure.toes(of: clip.frame($0)) }
        // They dragged it in fits and starts, and the rest of them is too heavy for that.
        let along = was.indices.map { n in
            let near = was[max(n - 4, 0)...min(n + 4, was.count - 1)]
            return near.reduce(.zero) { $0 + feet[1] - $1[1] } / Float(near.count)
        }
        var left = was.map { feet[0] - $0[0] }, end = feet[0]
        let speeds = zip(was, was.dropFirst()).map { simd_distance($0[0], $1[0]) * Float(clip.fps) }
        if let top = speeds.indices.max(by: { speeds[$0] < speeds[$1] }), speeds[top] > 0.4 {
            // They never dragged it as fast as that.
            let lifts = (speeds[..<top].lastIndex { $0 < 0.15 } ?? -1) + 1, lands = speeds[top...].firstIndex { $0 < 0.15 } ?? was.count - 1
            end = back ?? was[lands][0] + along[lands]
            left = was.indices.map { n in
                let part = simd_smoothstep(Float(lifts), Float(lands), Float(n))
                return simd_mix(feet[0] - was[min(n, lifts)][0], end - was[max(n, lands)][0], SIMD3(repeating: part))
            }
        }
        var clip = clip
        for n in was.indices { clip.hips[n] += along[n] }
        clip.shifts = was.indices.map { [left[$0] - along[$0], feet[1] - was[$0][1] - along[$0]] }
        return (clip, [end, feet[1]])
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
