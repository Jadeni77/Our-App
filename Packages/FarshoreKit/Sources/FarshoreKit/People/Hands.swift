import Foundation
import SceneKit
import simd

/// What their hands do that nobody recorded.
///
/// In the recordings the hands of whoever kneels are busy with nothing, at the height of their
/// knees. These go down to what is there, and with it to where it belongs: a stick over the
/// shoulder to the others, a stone round into the sack, water and berries to the mouth, and a
/// stick off their back onto a fire. They lay the fire, too, and take it apart. The rest of the
/// body does what was recorded, and leans over as far as the arms need it to.
///
/// **A hand goes from one place to the other, and the arm is bent to fit.** Turning the joints
/// from the one to the other instead put it through her thighs and his hip, and an arm that had
/// to go half way round went the one way in one picture and the other way in the next.
final class Hands {
    /// What there is to take, in the figure's own space.
    struct Aim {
        var at: SIMD3<Float>
        /// Which way it goes, if it is long.
        var along: SIMD3<Float>?
        /// How far out it is to either side, for a hand on each.
        var wide: Float = 0
        /// If it is a log.
        var log: Carrying?
        /// How it lies there, if it is their spear. Of a rack it is how all of it stands there, as they see it: see `Racking`. So it is of a trap, and whether they
        /// take that apart: see `Trapping`.
        var lie: simd_float4x4?
        var isGoing = false
        /// Where the earth goes, if they dig there.
        var onto: SIMD3<Float>?
        /// If it is the float of their rod, or the fish on the hook of it.
        var line: Fishing.Line?
    }

    private struct Arm {
        let upper, fore, hand: Int
        /// The joints of each finger, the thumb first, and how far each of them bends to close the hand.
        let fingers: [[(bone: Int, bend: Float)]]
        /// Which way it is from the middle of them: −1 for the right one, 1 for the left one.
        let side: Float
    }

    /// Where a wrist is, how the hand is turned there, and which way the elbow points.
    private struct Hold {
        var wrist: SIMD3<Float>, turn: simd_quatf, elbow: SIMD3<Float>
        /// How much of that is as it was recorded, 0 to 1.
        var own: Float = 0

        init(wrist: SIMD3<Float>, turn: simd_quatf, elbow: SIMD3<Float>, own: Float = 0) { (self.wrist, self.turn, self.elbow, self.own) = (wrist, turn, elbow, own) }

        /// With that spot in the palm, so far from the bones of it.
        init(at spot: SIMD3<Float>, turn: simd_quatf, elbow: SIMD3<Float>, deep: Float = 0.035) {
            self.init(wrist: spot - turn.act(SIMD3(Hands.palm, deep, 0)), turn: turn, elbow: elbow)
        }

        func toward(_ other: Hold, _ t: Float) -> Hold {
            let part = SIMD3<Float>(repeating: t)
            return Hold(wrist: simd_mix(wrist, other.wrist, part), turn: Figure.between(turn, other.turn, t), elbow: simd_normalize(simd_mix(elbow, other.elbow, part)), own: simd_mix(own, other.own, t))
        }

        /// The same within a joint, and out of it again.
        func within(_ at: SIMD3<Float>, _ turned: simd_quatf) -> Hold {
            let back = turned.inverse
            return Hold(wrist: back.act(wrist - at), turn: back * turn, elbow: back.act(elbow), own: own)
        }
        func out(of at: SIMD3<Float>, _ turned: simd_quatf) -> Hold { Hold(wrist: at + turned.act(wrist), turn: turned * turn, elbow: turned.act(elbow), own: own) }
    }
    /// From the wrist to where the hand closes round something.
    private static let palm: Float = 0.095
    /// Where in a hand something is that it is closed round.
    static let within = SIMD3<Float>(palm, 0.035, 0)
    /// How far in front of them they put their hands down at least. For what lies nearer than
    /// that they would have to bend over backwards.
    static let nearest: Float = 0.3

    /// Where a hand can go: to what is there, to where a fire is laid the so many-eth time, to what
    /// they have on their back, to the mouth, in front of the chest, and to the axe that they make there:
    /// round its handle, and round the end with the stone. `nil` is wherever it was
    /// recorded. The last three are only passed: round the shoulder or the hip on the way to their
    /// back, beside the hip on the way to the end of a spade there, and in front of the knees. When they roast something it is to the
    /// stick, to the end of it that the meat goes onto, and to their thigh. With a plant that they have pulled up it is up in front of them, to the root of it, and
    /// to the side that the rest of it goes to.
    private enum Place: Equatable {
        case there, laying(Int), shelf(Int), cage(Int), pack, hip, mouth, chest, handle, head, stick, point, thigh, front, below, aside, round, beside, knees

        /// Whether they lean over for it.
        var isDown: Bool {
            switch self {
            case .there, .laying, .shelf, .cage: return true
            default: return false
            }
        }
        var isShelf: Bool { if case .shelf = self { true } else { false } }
        /// Whether the other hand may be somewhere else altogether at the same time.
        var isWide: Bool { if case .cage = self { true } else { isShelf } }
    }
    private typealias Way = [(at: Double, place: Place?)]

    /// Where a hand is, which place that is near, and how fast it goes there, a second.
    private struct Spot {
        var hold: Hold, place: Place? = nil
        var speed = SIMD3<Float>.zero, swing = SIMD3<Float>.zero

        /// So long after they were asked for something else. No hand stops all at once.
        func after(_ seconds: Double) -> Hold {
            let on = 0.06 * (1 - exp(-Float(seconds) / 0.06))
            return Hold(wrist: hold.wrist + speed * on, turn: hold.turn, elbow: simd_normalize(hold.elbow + swing * on), own: hold.own)
        }
    }

    /// What there is on the way from the one to the other.
    private static func detour(_ from: Place?, _ to: Place?) -> Place? {
        if from == to { return nil }
        if from == .pack || to == .pack { return .round }
        if from == .hip || to == .hip { return .beside }
        // Nobody's knees are in the way of somebody on their feet.
        if from?.isShelf == true || to?.isShelf == true { return nil }
        return to?.isDown == true || (from?.isDown == true && to != .mouth) ? .knees : nil
    }

    /// All in seconds from when their hands are at what is there.
    private struct Plan {
        var right: Way = [], left: Way = []
        /// From when to when they have something in their hand. After that it is where it
        /// belongs, and they can go on to the next.
        var from = 0.0, to: Double
        /// When it is not in there any more, if they go on without it.
        var sets: Double?
        /// How far the hand closes.
        var fist: Float = 1
        /// Seconds until their back is straight again, once they have it.
        var rises = 0.45
        /// Whether they have it in their hand as they walk off, and put it away as they go. A fire
        /// they leave where it is.
        var isCarried = true

        var isAtRack: Bool { (right + left).contains { $0.place?.isShelf == true } }
        var isWide: Bool { (right + left).contains { $0.place?.isWide == true } }

        /// The way of the hand that has it.
        var carrying: Way { left.isEmpty ? right : left }
        /// It gets there in the last part of that way, and is by then as small as what is there.
        var last: (from: Double, to: Double) {
            let end = carrying.lastIndex { $0.at <= to } ?? 0
            return (carrying[max(end - 1, 0)].at, to)
        }
        /// When it opens again: as it leaves there.
        var opens: Double {
            let there = carrying.last { $0.at <= to }?.place
            return carrying.last { $0.place == there }?.at ?? to
        }
    }

    private static func plan(_ what: Person.Act) -> Plan? {
        switch what {
        case .stick:
            return Plan(right: [(-0.45, nil), (0, .there), (0.08, .there), (0.70, .pack), (0.76, .pack), (1.24, nil)], to: 0.72)
        case .stone:
            let both: Way = [(-0.45, nil), (0, .there), (0.10, .there), (0.46, .chest), (0.50, .chest)]
            return Plan(right: both + [(0.85, nil)], left: both + [(0.86, .pack), (0.92, .pack), (1.30, nil)], to: 0.88, fist: 0.15)
        case .eat:
            return Plan(right: [(-0.42, nil), (0, .there), (0.14, .there), (0.52, .mouth), (0.78, .mouth), (1.15, nil)], to: 0.62, fist: 0.5)
        case .stoke:
            // The fire has it in the picture in which they are there, so their hand has it no more.
            return Plan(right: [(-0.89, nil), (-0.51, .pack), (-0.47, .pack), (0, .there), (0.10, .there), (0.50, nil)], from: -0.49, to: 0)
        case .lay, .clear:
            // Now the one and now the other, and both of them there in the beginning and in the end.
            func way(_ hand: Int) -> Way {
                let times = Laying.stones + Laying.wood, own = times.indices.filter { $0 % 2 == hand }
                var down = own.map { (from: times[$0] - 0.03, to: times[$0] + 0.10, place: Place.laying($0)) } + [(Laying.seconds - 0.09, Laying.seconds, .laying(times.count))]
                if what == .clear { down = down.reversed().map { (Laying.seconds - $0.to, Laying.seconds - $0.from, $0.place) } }
                (down[0].from, down[down.count - 1].to) = (0, Laying.seconds + 0.04)
                return [(-0.45 + 0.09 * Double(hand), nil)] + down.flatMap { [($0.from, $0.place), ($0.to, $0.place)] } + [(Laying.seconds + 0.86, nil)]
            }
            return Plan(right: way(0), left: way(1), to: Laying.seconds, fist: 0.2, isCarried: false)
        case .set, .fold:
            func way(_ hand: Int) -> Way {
                var down = Trapping.ways[hand].enumerated().map { (from: $0.element.from, to: $0.element.to, place: Place.cage($0.offset)) }
                if what == .fold { down = down.reversed().map { (Trapping.seconds - $0.to, Trapping.seconds - $0.from, $0.place) } }
                return [(-0.45 + 0.09 * Double(hand), nil)] + down.flatMap { [($0.from, $0.place), ($0.to, $0.place)] } + [(Trapping.seconds + 0.86, nil)]
            }
            return Plan(right: way(0), left: way(1), to: Trapping.seconds, rises: 0.7, isCarried: false)
        case .gather:
            let both: Way = [(-0.45, nil), (0, .there), (Person.busy(what) + 0.04, .there), (1.40, nil)]
            return Plan(right: both, left: both, to: Person.busy(what), fist: 0.4, isCarried: false)
        case .lift:
            // Once they have it `Carrying` says where their hands are.
            let both: Way = [(-0.45, nil), (0, .there), (0.05, .there), (Carrying.free, nil)]
            return Plan(right: both, left: both, to: Carrying.free, fist: 0, rises: 1.0)
        case .make:
            return Plan(right: [(-0.89, nil), (-0.51, .pack), (-0.47, .pack), (0, .handle), (Making.seconds, .handle)],
                        left: [(-0.89, nil), (-0.27, .pack), (-0.19, .pack), (0.42, .head), (Making.seconds, .head)],
                        from: -0.49, to: Making.seconds, fist: 0.9)
        case .roast:
            return Plan(right: [(-0.89, nil), (-0.51, .pack), (-0.47, .pack), (0, .stick), (Roasting.beside, .stick), (Roasting.seconds, .pack), (Roasting.seconds + 0.04, .pack), (Roasting.seconds + 0.52, nil)],
                        left: [(-0.89, nil), (-0.27, .pack), (-0.19, .pack), (Roasting.point, .point), (Roasting.on, .point), (Roasting.on + 0.55, .thigh), (Roasting.back, .thigh), (Roasting.seconds, nil)],
                        from: -0.49, to: Roasting.seconds)
        case .pull:
            // Farther down than for anything else that they do with both of them.
            let both: Way = [(-0.55, nil), (0, .there), (Pulling.gives, .there), (Pulling.up, .front)]
            // It is still on its way when the right hand lets go of it.
            return Plan(right: both + [(Pulling.off, .front), (Pulling.flung + 0.16, .aside), (Pulling.flung + 0.20, .aside), (Pulling.flung + 0.7, nil)],
                        left: both + [(Pulling.up + 0.06, .front), (Pulling.root, .below), (Pulling.off, .below), (Pulling.seconds - 0.02, .pack), (Pulling.seconds + 0.04, .pack), (Pulling.seconds + 0.42, nil)],
                        to: Pulling.seconds, rises: 0.5)
        case .plant:
            func way(_ begins: Way) -> Way { begins + Planting.both.map { ($0.at, .laying($0.stage.rawValue)) } + [(Planting.seconds + 0.86, nil)] }
            func place(_ stage: Planting.Stage) -> Place { .laying(stage.rawValue) }
            return Plan(right: way([(-0.45, nil), (0.06, place(.beside)), (Planting.set + 0.06, place(.beside))]),
                        left: way([(-0.89, nil), (Planting.has - 0.02, .pack), (Planting.has + 0.04, .pack), (0.16, place(.over)), (Planting.set, place(.within)), (Planting.set + 0.04, place(.within))]),
                        from: Planting.has, to: Planting.seconds, sets: Planting.set, rises: 0.7, isCarried: false)
        case .putUp, .takeApart:
            func way(_ hand: Int) -> Way {
                var there = Racking.steps.enumerated().filter { ($0.element.hand ?? hand) == hand }.map { (from: $0.element.at - 0.04, to: $0.element.at + 0.08, place: Place.shelf($0.offset)) }
                if what == .takeApart { there = there.reversed().map { (Racking.seconds - $0.to, Racking.seconds - $0.from, $0.place) } }
                // For what lies low they take their time, on the way down to it and on the way up.
                return [(0.06 * Double(hand) - 0.12, nil)] + there.flatMap { [($0.from, $0.place), ($0.to, $0.place)] } + [(there.last!.to + (what == .putUp ? 0.5 : 0.7), nil)]
            }
            return Plan(right: way(0), left: way(1), to: Racking.seconds, isCarried: false)
        case .stow(let stowing):
            func way(_ hand: Int) -> Way {
                let trips = stowing.trips.filter { $0.hand == hand }
                guard let first = trips.first, let last = trips.last else { return [] }
                let begins = (stowing.isIn ? first.pack - 0.36 : first.from - 0.42, Place?.none)
                let there: Way = trips.flatMap { trip -> Way in
                    let there = Place.shelf(Supply.allCases.firstIndex(of: trip.supply)!), rack: Way = [(trip.from, there), (trip.to, there)], pack: Way = [(trip.pack, .pack), (trip.pack + 0.05, .pack)]
                    return stowing.isIn ? pack + rack : rack + pack
                }
                return [begins] + there + [((stowing.isIn ? last.to : last.pack + 0.05) + 0.46, nil)]
            }
            return Plan(right: way(0), left: way(1), to: stowing.seconds, isCarried: false)
        case .chop, .dig, .aim, .fetch, .pick, .fish, .fall, .bed, .wake:
            return nil
        }
    }

    private let figure: Figure
    private let root: SCNNode
    /// What bends when they lean over, from the bottom up, and what does not come along.
    private let back: [Int], thighs: [Int]
    /// How long each leg is, the right one first.
    private let legs: [Float]
    private let chest, neck, head, pelvis: Int, knees: [Int]
    /// The right one and the left one.
    private let arms: [Arm]
    /// How everything is turned when they stand at ease. What is behind them or in front of them
    /// then is so however they lean.
    private let ease: Figure.Joints
    /// How each hand goes on from its forearm then.
    private lazy var easy = arms.map { turns($0, hold(of: $0, ease), ease)[2] }
    var harness: Harness?

    private var work: (what: Person.Act, now: Double)?
    private var aim: (Aim, for: Person.Act)?

    /// Felling a tree: how that is done, how far they are with it, where it stands and how thick it is,
    /// and where the axe is in this picture.
    let chopping: Chopping?
    private(set) var strokes: Strokes?
    private var trunk: (at: SIMD3<Float>, thick: Float)?, axe: Chopping.Held?
    /// Digging: how that is done, where they do it and where the earth goes, and where the spade is in this picture.
    let digging: Digging?
    private var ground: Digging.Goal?, spade: Chopping.Held?
    /// Throwing a spear: how that is done, how far they are with it, what they throw it at and which way it goes there, and where it is
    /// in this picture.
    let throwing: Throwing?
    private(set) var cast: Cast?
    private var mark: (at: SIMD3<Float>, along: SIMD3<Float>)?, spear: Chopping.Held?
    /// Fishing: how that is done, how far they are with it, where the float or the fish is and where their other hand gets hold of the cord, and where the
    /// rod is in this picture.
    let fishing: Fishing?
    private(set) var fisher: Fisher?
    private var water: SIMD3<Float>?, cord: SIMD3<Float>?, rod: Chopping.Held?
    /// Whichever of them they have in their hands.
    private var tool: Chopping.Held? { axe ?? spear ?? (spade ?? rod) }
    /// How it was where they get it from, and where on it they take it.
    private var lain: Chopping.Held?
    /// The one that they have just made, as their chest has it, until it is on their back. And its stone, on
    /// the way from the sack to the stick.
    private var made: Chopping.Held?
    private let chip = SCNNode()

    /// The log that they have, and how it is in this picture, from its own space into theirs.
    var log: Carrying? {
        // It can be gone from one picture to the next: see `PlayerNode.loseLog`. Their hands go on from where they had it.
        didSet { if log == nil, oldValue?.isHeld == true { before = shown.map { ($0.arms, $0.lean, 0) } } }
    }
    private(set) var lie: simd_float4x4?
    /// How far a finger bends on it, from straighter than it was recorded to closed, and how far out a thumb swings, in radians.
    private static let bends: ClosedRange<Float> = -1...1, swing: Float = 0.9
    /// How far the middle of the tip of a finger is off the bark then, half as much as it is thick, and how far it is from there to
    /// the last joint.
    private static let finger: Float = 0.008, tip: Float = 0.025

    /// How far they lean over: about which axis, as long as the angle, and how far their hips
    /// come along.
    private struct Lean {
        var turn = SIMD3<Float>.zero, hips = SIMD3<Float>.zero
        /// How much of that turn is in their hips, 0 to 1. What is left of it is in their back.
        var low: Float = 0.4
        func toward(_ other: Lean, _ t: Float) -> Lean {
            let part = SIMD3<Float>(repeating: t)
            return Lean(turn: simd_mix(turn, other.turn, part), hips: simd_mix(hips, other.hips, part), low: low + (other.low - low) * t)
        }
    }
    /// How it all was in the last picture, the arms within the chest. And how it was when they
    /// were last asked for something, and how long ago that is: they go on from there.
    private var shown: (arms: [Spot], lean: Lean)?
    private var before: (arms: [Spot], lean: Lean, since: Double)?
    private static let handover = 0.35
    /// What they look at while they make something, in their own space, and how much of them does. And what that was when they were last asked for something.
    private var gaze: (at: SIMD3<Float>, much: Float)?, gazed: (at: SIMD3<Float>, much: Float)?
    /// How far over they have to be for it, how much of that they are meant to be by now, and how
    /// far each hand has closed, 0 to 1.
    private var needed = Lean(), bow: Float = 0, fists = SIMD2<Float>.zero
    /// How far their back turns with their hands, about which axis and as long as the angle, and how fast that changes.
    private var sway = SIMD3<Float>.zero, swaying = SIMD3<Float>.zero

    private var joints: Figure.Joints
    private var held: Held?
    private var isDrawing = false
    /// How long the last picture was.
    private var frame = 0.0

    init?(_ figure: Figure, on root: SCNNode) {
        func arm(_ letter: String, _ side: Float) -> Arm? {
            guard let upper = figure.bone(letter + " UpperArm"), let fore = figure.bone(letter + " Forearm"), let hand = figure.bone(letter + " Hand") else { return nil }
            func finger(_ n: Int, _ bends: [Float]) -> [(bone: Int, bend: Float)] {
                zip(["", "1", "2"], bends).compactMap { joint, bend in figure.bone("\(letter) Finger\(n)\(joint)").map { ($0, bend) } }
            }
            let fingers = [finger(0, [0.2, 0.4, 0.3])] + (1...4).map { finger($0, [0.75, 1.0, 0.6]) }
            return Arm(upper: upper, fore: fore, hand: hand, fingers: fingers, side: side)
        }
        guard let pelvis = figure.bone("Pelvis"), let low = figure.bone("Spine1"), let chest = figure.bone("Spine2"), let neck = figure.bone("Neck"), let head = figure.bone("Head"),
              let right = arm("R", -1), let left = arm("L", 1), let ease = figure.clips["idle"]?.pose(at: 0) else { return nil }
        (self.figure, self.root, arms) = (figure, root, [right, left])
        (self.pelvis, self.chest, self.neck, self.head) = (pelvis, chest, neck, head)
        knees = ["R Calf", "L Calf"].compactMap(figure.bone)
        legs = zip(knees, ["R Foot", "L Foot"].compactMap(figure.bone)).map { simd_length(figure.bones[$0].offset) + simd_length(figure.bones[$1].offset) }
        thighs = ["R Thigh", "L Thigh"].compactMap(figure.bone)
        back = [pelvis, low, chest]
        self.ease = figure.joints(of: ease)
        joints = self.ease
        chopping = Chopping(figure)
        digging = Digging(figure)
        throwing = Throwing(figure)
        fishing = Fishing(figure)
    }

    // MARK: - What they are at

    /// Whether it takes both hands.
    private static func isWithBoth(_ what: Person.Act) -> Bool { plan(what)?.left.isEmpty == false }
    /// How long it takes at least to be at it, for whoever is down there already.
    static func least(for what: Person.Act) -> Double { what == .pick ? Cast.reach : plan(what).map { -min($0.right.first?.at ?? 0, $0.left.first?.at ?? 0) } ?? 0 }
    /// How long after that it is where it belongs. There is something to hear then, and it is in
    /// the same recording.
    static func away(for what: Person.Act) -> Double? { plan(what)?.to }

    /// Whether they are not done yet with what they were last asked for. The rest of them may be on
    /// its way up again by then, and they still putting it away.
    var isAtWork: Bool { cast?.isAtWork ?? fisher?.isAtWork ?? strokes?.isAtWork ?? work.map { $0.now < Self.plan($0.what)!.to } ?? false }

    /// How much of that is done, 0 to 1. `nil` until they are at it.
    var done: Double? {
        guard let work, work.now >= 0 else { return nil }
        let to = Self.plan(work.what)!.to
        return to > 0 ? min(work.now / to, 1) : 1
    }

    /// Where the middle of each palm is in the world, the right one first, for as long as they are at
    /// something.
    var palms: [SIMD3<Float>] {
        arms.map { root.simdConvertPosition(joints.places[$0.hand] + joints.turns[$0.hand].act(SIMD3(Self.palm, 0.02, 0)), to: nil) }
    }

    /// How each of them is in the world, the right one first: with the middle of the palm at 0, y out of that and z along the thumb.
    var grips: [simd_float4x4] {
        arms.map { root.simdWorldTransform * simd_float4x4(translation: joints.places[$0.hand]) * simd_float4x4(joints.turns[$0.hand]) * simd_float4x4(translation: SIMD3(Self.palm, 0.012, 0)) }
    }

    /// More of the same that they are at.
    func goOn(with stowing: Stowing) { if let now = work?.now { work = (.stow(stowing), now) } }

    /// - Parameter seconds: until they are at it.
    func begin(_ what: Person.Act, in seconds: Double) {
        // Passing out they let go of it as well.
        if what == .fall || what == .bed, strokes != nil || cast != nil || fisher != nil {
            leave()
            fisher?.drop()
            return
        }
        if what == .chop || what == .dig, strokes != nil { return strokes!.again(what == .dig ? .spade : .axe) }
        if what == .aim, cast != nil { return cast!.again() }
        if what == .fish, fisher != nil { return fisher!.again() }
        stop()
        if Self.plan(what) != nil { work = (what, -seconds) }
        if what == .chop, chopping != nil { strokes = Strokes(.axe) }
        if what == .dig, digging != nil { strokes = Strokes(.spade) }
        if what == .aim, throwing != nil { cast = Cast() }
        if what == .fish, fishing != nil { fisher = Fisher() }
        if what == .fetch || what == .pick { (cast, lain) = (Cast(fetching: what == .pick, in: seconds), nil) }
    }

    /// What to strike at for the edge to go in there, after it went in at the other place.
    func aim(from last: SIMD3<Float>, to next: SIMD3<Float>, thick: Float) -> Aim? {
        guard let strokes, let chopping else { return nil }
        return chopping.aim(for: simd_mix(last, next, SIMD3(repeating: strokes.onward)), thick)
    }
    /// What to dig at for the blade to go in there, after it went in at the other place.
    func aim(from last: Aim, to next: Aim) -> Aim? {
        guard let strokes, strokes.tool == .spade, let onto = (last.onto, next.onto) as? (SIMD3<Float>, SIMD3<Float>) else { return nil }
        let part = SIMD3<Float>(repeating: strokes.onward)
        return Aim(at: simd_mix(last.at, next.at, part), onto: simd_mix(onto.0, onto.1, part))
    }

    /// How they are held at their strokes, so much of it as is in it by now. `nil` if they are at nothing of that kind.
    func body(over pose: Figure.Pose) -> Figure.Pose? {
        if let fisher, let fishing { return fisher.isAtWork ? fishing.body(at: fisher.picture, over: pose) : nil }
        guard isAtWork, let strokes else { return nil }
        if strokes.tool == .spade { return digging?.body(at: strokes.beat, over: pose, strokes.body) }
        return chopping.map { pose.toward($0.body(at: strokes.beat, over: pose), strokes.body) }
    }

    /// How they stand while they dig: that has steps in it.
    var stance: Figure.Pose? { strokes.flatMap { $0.tool == .spade && $0.body > 0.5 ? digging?.stance(at: $0.beat) : nil } }

    /// Done with the tree or the hole, so many seconds from now.
    func finish(after seconds: Double) { strokes?.finish(after: seconds) }
    /// Off to another place with it.
    func carry() { strokes?.carry() }

    /// Off with the spear, if they have drawn it back by now. And back with it to where it was.
    func letGo() { cast?.letGo() }
    func lower() { cast?.lower() }
    /// Up with the rod. And what has become of the fish then.
    func strike(_ isOn: Bool) { fisher?.strike(isOn) }
    func lose() { fisher?.lose() }
    func land() { fisher?.land() }
    /// How the rod lies in their hands, in the world.
    var angled: simd_float4x4? { rod.map { root.simdWorldTransform * $0.lie } }
    /// How the spear lies in their hand, in the world: that is how it is when it leaves it.
    var aimed: simd_float4x4? { spear.map { root.simdWorldTransform * $0.lie } }

    /// Off again. What they have in their hand they put away on the way.
    func leave() {
        strokes?.leave()
        fisher?.leave()
        if cast?.isReaching == true { return stop() }
        cast?.leave()
        // As much as there is of it is an axe by the time that it is on their back. Before the stick is in
        // front of them there is nothing yet to put there.
        if let tool = makes, let work, work.now >= 0, self.tool != nil {
            make(tool, Making.seconds)
            // The other hand goes down first. As they get up it came past close to their shoulder, and its elbow went over to the back in three pictures.
            before?.arms[1].speed += joints.turns[chest].inverse.act(out(chest, joints, SIMD3(0.6, -1.5, 0)))
            return
        }
        // Whoever roasts something has eaten it, as far as the rules go. The stick goes back to where it came from.
        if let now = roasts, let plan = Self.plan(.roast), now >= plan.from {
            guard now < Roasting.back else { return }
            (before, left) = (shown.map { ($0.arms, $0.lean, 0) }, roasted)
            // What is at their mouth goes straight away from their face first, or the point of the stick would be in it as they get up.
            before?.arms[0].speed += joints.turns[chest].inverse.act(out(head, joints, SIMD3(0, 0, 1.8))) * Roasting.up(at: now)
            return work = (.roast, Roasting.back)
        }
        // Before it has come out of the ground there is nothing to take along either.
        if let work, work.now < (work.what == .pull ? Pulling.gives : 0) || Self.plan(work.what)?.isCarried == false { stop() }
    }

    /// Whatever it was, it is over. They go from there to wherever they belong now.
    func stop() {
        // Whoever has been as they were recorded for a while has nothing to go on from.
        before = work != nil || strokes != nil || cast != nil || fisher != nil || handedOver() < 1 ? shown.map { ($0.arms, $0.lean, 0) } : nil
        gazed = gaze
        (work, bow, strokes, trunk, ground, cast, mark) = (nil, 0, nil, nil, nil, nil, nil)
        (fisher, water, cord) = (nil, nil, nil)
        hang()
        drop()
    }

    /// At once, and as if there had never been anything.
    func rest() {
        (work, aim, bow, fists, shown, before, sway, swaying) = (nil, nil, 0, .zero, nil, nil, .zero, .zero)
        (strokes, trunk, ground, log, lie, cast, mark, gaze, gazed) = (nil, nil, nil, nil, nil, nil, nil, nil, nil)
        (fisher, water, cord) = (nil, nil, nil)
        hang()
        drop()
    }

    // MARK: - One picture

    /// - Returns: whether they have just got to it, whether they have just taken something off their
    ///   back, whether an axe has just gone into the wood, whether a spear has just left their hand, and what
    ///   there is to hear of that.
    func go(on seconds: Double, to aim: Aim?) -> (isThere: Bool, hasDrawn: Bool, hasStruck: Bool, hasThrown: Bool, noise: Noise?) {
        frame = seconds
        // Longer than the hand-over takes: the way to the next thing depends on where they were.
        if let since = before?.since { before = since > 1 ? nil : before.map { ($0.arms, $0.lean, since + seconds) } }
        var fist: Float = 0, news = (isThere: false, hasDrawn: false, hasStruck: false, hasThrown: false, noise: Noise?.none)
        if strokes != nil { return go(on: seconds, at: aim) }
        if cast != nil { return go(on: seconds, toward: aim) }
        if fisher != nil { return go(on: seconds, over: aim) }
        if let (what, was) = work, let plan = Self.plan(what) {
            let now = was + seconds
            // Where it was when they took it. They may be on their way by now.
            if now <= 0 || was < 0 || what.isAtRack, var aim {
                aim.at.z = max(aim.at.z, Self.nearest)
                self.aim = (aim, what)
            }
            bow = Self.bow(plan, now)
            let isOver = bow == 0 && now > max(plan.right.last?.at ?? 0, plan.left.last?.at ?? 0)
            work = isOver ? nil : (what, now)
            news = (was < 0 && now >= 0, plan.from < 0 && was < plan.from && now >= plan.from, false, false, nil)
            if news.hasDrawn, what != .roast { isDrawing = true }
            if now >= plan.sets ?? plan.to { drop() }
            if case .make(let tool) = what { make(tool, now) }
            fist = now >= plan.from && now < plan.opens ? plan.fist : 0
        }
        close(log.map { SIMD2($0.right, $0.left) } ?? work.flatMap { Self.grips($0.what, $0.now) } ?? pulls.map(Pulling.grips) ?? plants.map(Planting.grips) ?? SIMD2(fist, roasts.map(Roasting.grip) ?? (work.map { Self.isWithBoth($0.what) } == true ? fist : 0)), seconds)
        return news
    }

    /// How far each of them closes at a rack: round a stick all of the way, round many of them less, and round anything else a little.
    private static func grips(_ what: Person.Act, _ now: Double) -> SIMD2<Float>? {
        switch what {
        case .putUp, .takeApart: return now < Racking.seconds ? SIMD2(0.4, 0.4) : .zero
        case .set, .fold: return now < Trapping.seconds ? SIMD2(0.5, 0.5) : .zero
        case .stow(let stowing):
            return SIMD2(stowing.inHand(0, at: now).map { 1 - 0.1 * Float(min($0.many, 5) - 1) } ?? 0, stowing.inHand(1, at: now) == nil ? 0 : 0.3)
        default: return nil
        }
    }

    private func close(_ wanted: SIMD2<Float>, _ seconds: Double) {
        let most = Float(seconds) * 12
        fists += simd_clamp(wanted - fists, SIMD2(repeating: -most), SIMD2(repeating: most))
        loose += simd_clamp((pulls ?? plants) == nil ? -loose : 1 - loose, -most / 4, most / 4)
    }
    /// How far their fingers are as they have them when they stand at ease, and not as they were recorded. Down there one hand of each of them was a fist, and they
    /// drew the earth over a root with that and patted it.
    private var loose: Float = 0

    /// How far they are with a plant, if they have hold of one, and with a root that they set into the ground.
    private var pulls: Double? { work.flatMap { $0.what == .pull ? $0.now : nil } }
    private var plants: Double? { work.flatMap { $0.what == .plant ? $0.now : nil } }
    /// Where the stalks of it are for as long as they have hold of them, in the world, and how far round they have turned since they took them. `nil` once they have let go.
    var stalks: (now: Double, at: SIMD3<Float>, turn: simd_quatf)? {
        guard let now = pulls, now >= 0, now < Pulling.flung, let aim, joints.places.count > arms[0].hand else { return nil }
        // They hang straight down from it when it has them from above, and when it has them up in front of them with the thumb on top.
        let up = Pulling.risen(at: now), straight = simd_slerp(there(arms[0], .there, aim).turn, Self.turned(round: SIMD3(0, 1, 0), fingers: SIMD3(0.4, -0.25, 0.9)), up)
        let hand = joints.turns[arms[0].hand], turn = hand * straight.inverse
        let palm = joints.places[arms[0].hand] + hand.act(Self.within)
        return (now, root.simdConvertPosition(palm - turn.act(SIMD3(-Pulling.wide * (1 - up), Pulling.high, 0)), to: nil), root.simdWorldOrientation * turn * root.simdWorldOrientation.inverse)
    }

    /// What they make, if that is what they are at.
    private var makes: Tool? { if case .make(let tool)? = work?.what { tool } else { nil } }

    /// They are so far with it.
    private func make(_ tool: Tool, _ now: Double) {
        guard now >= Making.handle else { return }
        // It was that stick.
        drop()
        harness?.making = (tool, Making.parts(of: tool, at: now))
        guard now >= Making.seconds, let own = self.tool else { return }
        let back = joints.turns[chest].inverse
        made = Chopping.Held(grip: back.act(own.grip - joints.places[chest]), turn: back * own.turn, right: own.right, left: own.left)
        before = shown.map { ($0.arms, $0.lean, 0) }
        (work, lain) = (nil, nil)
        switch tool {
        case .axe: strokes = chopping.map { _ in .away(.axe) }
        case .spear: cast = throwing.map { _ in .made }
        case .rod: fisher = fishing.map { _ in .made }
        case .spade: strokes = digging.map { _ in .away(.spade) }
        }
    }
    /// The one that they have just made, as they have it from there on.
    private func made(_ joints: Figure.Joints) -> Chopping.Held? {
        made.map { Chopping.Held(grip: joints.places[chest] + joints.turns[chest].act($0.grip), turn: joints.turns[chest] * $0.turn, right: $0.right, left: $0.left) }
    }

    /// The same, at a tree or in the ground.
    private func go(on seconds: Double, at aim: Aim?) -> (isThere: Bool, hasDrawn: Bool, hasStruck: Bool, hasThrown: Bool, noise: Noise?) {
        guard var strokes, let rate = strokes.tool == .spade ? digging?.rate(at: strokes.beat) : chopping?.rate(at: strokes.beat) else { return (false, false, false, false, nil) }
        if strokes.tool == .spade {
            if let aim, let onto = aim.onto { ground = (aim.at, onto) }
        } else if let aim {
            trunk = (aim.at, aim.wide)
        }
        let news = strokes.go(on: seconds, rate: rate)
        self.strokes = strokes
        if strokes.isOver { (self.strokes, trunk, ground) = (nil, nil, nil) }
        if strokes.drawn == 0 { made = nil }
        close(SIMD2(strokes.right > 0.9 ? 1 : 0, strokes.left > 0.9 ? 1 : 0), seconds)
        return (news.isThere, false, news.hasStruck, false, nil)
    }

    /// And with a spear.
    private func go(on seconds: Double, toward aim: Aim?) -> (isThere: Bool, hasDrawn: Bool, hasStruck: Bool, hasThrown: Bool, noise: Noise?) {
        guard var cast else { return (false, false, false, false, nil) }
        if let lie = aim?.lie, let aim {
            lain = Chopping.Held(grip: aim.at, turn: simd_quatf(lie), right: simd_distance(aim.at, simd_make_float3(lie.columns.3)), left: 0)
        } else if let aim {
            mark = (aim.at, simd_normalize(aim.along ?? aim.at))
        }
        let news = cast.go(on: seconds)
        self.cast = cast.isOver ? nil : cast
        close(SIMD2(cast.isHeld ? 1 : 0, 0), seconds)
        return (news.hasTaken, false, false, news.hasThrown, news.noise)
    }

    /// And with a rod. They are there once what was on it is in their sack.
    private func go(on seconds: Double, over aim: Aim?) -> (isThere: Bool, hasDrawn: Bool, hasStruck: Bool, hasThrown: Bool, noise: Noise?) {
        guard var fisher else { return (false, false, false, false, nil) }
        if let aim { (water, cord) = (aim.at, aim.line?.cord ?? cord) }
        let news = fisher.go(on: seconds, aim?.line ?? Fishing.Line())
        self.fisher = fisher.isOver ? nil : fisher
        if fisher.isOver { (water, cord) = (nil, nil) }
        if fisher.drawn == 0 { made = nil }
        let left: Float = fisher.takes > 0 ? (fisher.takes > 0.9 && fisher.stows < 0.95 ? 1 : 0.2) : fisher.left > 0.9 && fisher.stows == 0 ? 1 : 0
        close(SIMD2(fisher.hand > 0.9 ? 1 : 0, left), seconds)
        return (news.hasStowed, false, false, news.hasThrown, news.noise)
    }

    /// From one place to another, and how much of the way.
    private static func stage(_ way: Way, _ now: Double) -> (from: Place?, to: Place?, part: Float) {
        guard let next = way.firstIndex(where: { $0.at > now }), next > 0 else { return (nil, nil, 0) }
        return (way[next - 1].place, way[next].place, simd_smoothstep(Float(way[next - 1].at), Float(way[next].at), Float(now)))
    }

    /// How far over they are for a hand that goes that way, 0 to 1. They get there with it, and come up
    /// at their leisure: a hand with a stone in it is at their chest before they are.
    private static func bow(_ plan: Plan, _ now: Double) -> Float {
        if plan.isAtRack {
            let much = atRack(plan, now)
            return 1 - (1 - much.x) * (1 - much.y)
        }
        let way = plan.right
        guard let first = way.firstIndex(where: { $0.place?.isDown == true }), let last = way.last(where: { $0.place?.isDown == true })?.at, first > 0 else { return 0 }
        func part(_ from: Double, _ to: Double) -> Float { simd_smoothstep(Float(from), Float(to), Float(now)) }
        return part(way[first - 1].at, way[first].at) * (1 - part(last, last + plan.rises))
    }

    /// How much each hand is at a rack, 0 to 1. Either of them may be there alone, and for something that is on their back they come up again.
    private static func atRack(_ plan: Plan, _ now: Double) -> SIMD2<Float> {
        func much(_ way: Way) -> Float {
            let (from, to, part) = stage(way, now)
            return simd_mix(from?.isShelf == true ? 1 : 0, to?.isShelf == true ? 1 : 0, part)
        }
        return SIMD2(much(plan.right), much(plan.left))
    }

    /// How much of what they were at before is over.
    private func handedOver() -> Float { simd_smoothstep(0, Float(Self.handover), Float(before?.since ?? 1)) }

    // MARK: - Leaning over

    /// Until the arms are long enough. The feet stay where they are: the legs are seen to
    /// afterwards, by `Footing`.
    /// - Parameter knelt: how they are held when they get there, if they are still on their way down.
    ///   They lean over as far as it takes from there. From where they are now it would be much
    ///   farther, and they would come up again.
    func lean(_ pose: inout Figure.Pose, downAt knelt: Figure.Pose? = nil, on rise: (SIMD2<Float>) -> Float) {
        // Until they have it. Whoever gets up with it does not bend down again for where it was.
        if bow > 0, let work, let aim, let plan = Self.plan(work.what), work.now <= (plan.isCarried ? 0 : plan.to) {
            let much = plan.isAtRack ? Self.atRack(plan, work.now) : SIMD2(1, 1)
            let goals = zip(arms, [(plan.right, much.x), (plan.left, much.y)]).compactMap { arm, way in goal(arm, way.0, work.now, aim).map { (arm: arm, at: $0, much: way.1) } }
            if !goals.isEmpty { needed = wanted(knelt ?? pose, goals, isWide: plan.isWide, isAtRack: plan.isAtRack, rise) }
        }
        var bow = bow
        if let cast, cast.isFetching, let lain {
            // They lean over for where it lay, and come up from there as it does. They may still be on their way down when they have it.
            let joints = figure.joints(of: pose)
            bow = cast.hand * (1 - (cast.isLow ? cast.raised : cast.lifted))
            if bow > 0 { needed = wanted(knelt ?? pose, [(arms[0], hold(arms[0], on: lain, isOver: true, elbow: elbow(cast, joints), joints).wrist, 1)], rise) }
        }
        var lean = Lean().toward(needed, bow)
        if let strokes, strokes.tool == .spade {
            if let ground, let (turn, hips) = digging?.lean(at: strokes.beat, ground) { lean = Lean(turn: turn * strokes.body, hips: hips * strokes.body) }
        } else if let strokes, let chopping {
            // If the tree is not quite where it would be best, their hips are over there with it.
            let off = trunk.map { SIMD2($0.at.x, $0.at.z) - chopping.stand(by: $0.thick) } ?? .zero
            lean.turn.y = chopping.twist(at: strokes.beat) * strokes.body
            lean.hips = SIMD3(off.x, 0, off.y) * min(0.1 / max(simd_length(off), 1e-4), 1) * strokes.body
        }
        if let log {
            lean.turn += log.lean
            lean.hips.y -= log.low
        }
        if let sway = makes != nil ? work.map({ Making.sway(at: $0.now) }) : pulls.map(Pulling.sway) { lean.turn += (joints.turns[chest] * ease.turns[chest].inverse).act(sway) }
        // Up at something they lean back, and down at it they lean over.
        if let cast, !cast.isFetching { lean.turn = SIMD3(-upward / 2 * cast.body, Throwing.turned * Throwing.aims(at: cast.picture), 0) }
        if let fisher, case let (turn, hips) = Fishing.lean(fisher) { lean = Lean(turn: turn, hips: hips) }
        if let before { lean = before.lean.toward(lean, handedOver()) }
        // The arms have their say in the same picture.
        shown = work == nil && strokes == nil && cast == nil && fisher == nil && before == nil && log == nil ? nil : (shown?.arms ?? [], lean)
        goAlong()
        lean.turn += sway
        apply(lean, to: &pose)
        if let log { tilt(&pose, log.tilt) }
        if let strokes, let spot = trunk?.at ?? ground.flatMap({ digging?.look(at: strokes.beat, $0) }) { look(&pose, at: spot, strokes.body) }
        if let cast, let mark { look(&pose, at: mark.at, cast.body) }
        if let fisher, let water { look(&pose, at: water, fisher.looks) }
        if let tool = makes, let work {
            gaze = (bench(tool, figure.joints(of: pose), work.now).at(Making.measures(of: tool).head), Making.look(at: work.now))
        } else if let now = pulls, now < Pulling.flung, let aim {
            // At where it comes out of the ground, and then at the root of it. That is right under them, and there only their eyes look: with their face to the ground
            // they hung their head.
            let joints = figure.joints(of: pose)
            var spot = simd_mix(aim.0.at, front(joints) - SIMD3(0, Pulling.under * 0.6, 0), SIMD3(repeating: Pulling.risen(at: now)))
            spot.z = max(spot.z, joints.places[head].z + 0.3)
            gaze = (spot, Pulling.look(at: now))
        } else if let now = roasts, now < Roasting.back {
            gaze = (spit(figure.joints(of: pose), now).at(Spit.meat), Roasting.look(at: now))
        } else if let (what, now) = work, what.isAtRack, let aim, let plan = Self.plan(what) {
            // At what their hands are at, and a little farther down: that is where it goes. They go on looking there while they get something from their back.
            let much = Self.atRack(plan, now) + 0.05, ways = [(way: plan.right, much: much.x), (way: plan.left, much: much.y)], ends = ways.compactMap { way in way.way.last { $0.place?.isShelf == true }?.at }
            let there = zip(arms, ways).compactMap { arm, way in goal(arm, way.way, now, aim).map { (at: $0, much: way.much) } }, all = there.map(\.much).reduce(0, +), last = ends.max() ?? 0
            let begins = simd_smoothstep(0, 0.45, Float(now)), stops = simd_smoothstep(Float(last), Float(last) + 0.45, Float(now))
            gaze = (there.reduce(SIMD3(0, -0.10, 0.25)) { $0 + $1.at * ($1.much / all) }, begins * (1 - stops))
        } else if let last = gaze {
            // Whoever walks off in the middle of it looks up on the way. All at once it gave their arms a start: the shoulders turn with the neck.
            gaze = last.much > 0 ? (last.at, last.much - Float(frame) / 0.3) : nil
        }
        // From the one thing to the next their eyes take a moment as well.
        if makes != nil || pulls != nil || roasts != nil || work?.what.isAtRack == true, let last = gazed, let now = gaze, case let part = handedOver(), part < 1 {
            gaze = (simd_mix(last.at, now.at, SIMD3(repeating: part)), simd_mix(last.much, now.much, part))
        }
        if let gaze { look(&pose, at: gaze.at, gaze.much) }
    }

    /// **Where a hand goes its shoulder goes a part of the way**, and the back turns for that: only their arms moved, and all the rest of them stood
    /// there like a post. A swing with an axe or a throw was recorded with everything that belongs to it.
    private func goAlong() {
        var wanted = SIMD3<Float>.zero
        if work != nil || strokes != nil || cast != nil || fisher != nil, let arms = shown?.arms, arms.count == 2 {
            // Where they were in the last picture, from where they hang.
            let off = zip(arms, self.arms).map { hand, arm in ease.turns[chest].act(hand.hold.wrist) - ease.places[arm.hand] + ease.places[chest] }
            let high = ease.places[self.arms[0].upper].y - ease.places[pelvis].y, wide = simd_distance(ease.places[self.arms[0].upper], ease.places[self.arms[1].upper])
            wanted = SIMD3((off[0].z + off[1].z) / (2 * high), (off[0].z - off[1].z) / wide, -(off[0].x + off[1].x) / (2 * high)) * (strokes == nil ? Self.along : Self.behind)
            // Whoever reaches up on one side leans over to the other one.
            wanted.z += (off[1].y - off[0].y) / wide * Self.over
            // Whoever leans over for something does that with their hands already. At a rack it is part of it: see `wanted`.
            wanted *= 1 - max(work?.what.isAtRack == true ? 0 : bow, strokes?.body ?? 0, cast?.body ?? 0, fisher.map { Fishing.moved(at: $0.picture) } ?? 0)
            let much = simd_length(wanted)
            if much > Self.most { wanted *= Self.most / much }
            wanted = (joints.turns[chest] * ease.turns[chest].inverse).act(wanted)
        }
        let left = sway - wanted, push = swaying + Self.eager * left, fade = exp(-Self.eager * Float(frame))
        (sway, swaying) = (wanted + (left + push * Float(frame)) * fade, (swaying - Self.eager * push * Float(frame)) * fade)
    }
    /// How much of the way ahead and across a shoulder goes, how much of it for what hangs behind them, and how much of the way up. How far a back
    /// turns for that at most, and how soon.
    private static let along: Float = 0.14, behind: Float = 0.22, over: Float = 0.05, most: Float = 0.3, eager: Float = 9

    /// Whoever was recorded looked up after the axe. Nobody does who means to hit something: the head
    /// stays with that, whatever the shoulders do, and half of the way down is for the eyes.
    private func look(_ pose: inout Figure.Pose, at spot: SIMD3<Float>, _ much: Float) {
        guard much > 0 else { return }
        let joints = figure.joints(of: pose), way = spot - joints.places[head], still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let turn = simd_quatf(from: out(head, joints, SIMD3(0, 0, 1)), to: simd_normalize(SIMD3(way.x, way.y / 2, way.z)))
        let bent = Figure.between(still, turn, much / 2) * joints.turns[neck]
        pose.turns[neck] = joints.turns[figure.bones[neck].parent].inverse * bent
        pose.turns[head] = bent.inverse * (Figure.between(still, turn, much) * joints.turns[head])
    }

    /// Their head so far to the right.
    private func tilt(_ pose: inout Figure.Pose, _ much: Float) {
        guard much > 0 else { return }
        let joints = figure.joints(of: pose), ahead = SIMD3<Float>(0, 0, 1)
        let bent = simd_quatf(angle: much / 2, axis: ahead) * joints.turns[neck]
        pose.turns[neck] = joints.turns[figure.bones[neck].parent].inverse * bent
        pose.turns[head] = bent.inverse * (simd_quatf(angle: much, axis: ahead) * joints.turns[head])
    }

    /// Where the wrist is meant to be of an arm that goes that way, as far as they have to lean over
    /// for it: down there, or on the way from one place down there to the next, whatever it does in between. Until it sets off for
    /// the first of them it counts as if it was there, and after the last one as if it still was: the second hand drew them over to its side
    /// when it did.
    ///
    /// **Over a trap they lean once, and only their arms go back for more:** what lies beside their knee is near enough. With the rest of them going along their head went up and down with
    /// each of those, as if it hung on a string.
    private func goal(_ arm: Arm, _ way: Way, _ now: Double, _ aim: (Aim, for: Person.Act)) -> SIMD3<Float>? {
        let down = way.compactMap { stop in stop.place.flatMap { $0.isDown && !isBeside(arm, $0) ? (at: stop.at, place: $0) : nil } }
        guard let first = down.first, let last = down.last else { return nil }
        guard let next = down.firstIndex(where: { $0.at > now }), next > 0 else { return there(arm, (now < first.at ? first : last).place, aim).wrist }
        let (a, b) = (down[next - 1], down[next])
        return simd_mix(there(arm, a.place, aim).wrist, there(arm, b.place, aim).wrist, SIMD3(repeating: simd_smoothstep(Float(a.at), Float(b.at), Float(now))))
    }

    private func isBeside(_ arm: Arm, _ place: Place) -> Bool { if case .cage(let n) = place { Trapping.ways[arm.side < 0 ? 0 : 1][n].place == .heap } else { false } }

    /// - Parameters:
    ///   - goals: where the wrist of each arm goes, and how much that one has to say.
    ///   - isWide: whether those may be far to either side of them, and not right in front of them. At a rack they are on their feet then.
    private func wanted(_ pose: Figure.Pose, _ goals: [(arm: Arm, at: SIMD3<Float>, much: Float)], isWide: Bool = false, isAtRack: Bool = false, _ rise: (SIMD2<Float>) -> Float) -> Lean {
        let long = self.long(goals[0].arm) * 0.95
        var much = goals.map(\.much)
        if isWide, !isAtRack {
            // On their knee the one that has to reach the farthest has the most to say. With as much for the other one, which is beside them, it did not get there.
            let joints = figure.joints(of: pose), far = goals.map { simd_distance($0.at, joints.places[$0.arm.upper]) }, most = far.max() ?? 0
            much = far.map { exp(($0 - most) / 0.06) }
        }
        let all = much.reduce(0, +)
        // On a slope the hips come down to where the lower foot can reach: see `Footing`.
        let low = min(pose.ankles.map { rise(SIMD2($0.x, $0.z)) }.min() ?? 0, 0)
        let goals = zip(goals, much).map { (arm: $0.arm, at: $0.at - SIMD3(0, low, 0), share: $1 / all) }, goal = goals.reduce(.zero) { $0 + $1.at * $1.share }
        // **They bend at the hips,** and hold their back as they held it. With most of that in the back they were folded up like a pocket knife.
        var lean = Lean(low: 1), axis: SIMD3<Float>?, angle: Float = 0, down = SIMD3<Float>.zero, early: Float = 0
        /// Where the hips and the shoulders are then, how far they are still off it, and how near they have to be.
        func now() -> (low: SIMD3<Float>, high: SIMD3<Float>, short: Float, near: Float) {
            var leant = pose
            if isWide {
                // Their shoulders turn with that hand, and with where they look. And whoever leans over to one side has the other hip higher up than that leg is long.
                apply(Lean(turn: lean.turn + sway, hips: lean.hips, low: lean.low), to: &leant)
                if let gaze { look(&leant, at: gaze.at, gaze.much) }
                down.y = -tooHigh(leant, from: pose)
                leant.hips += down
            } else { apply(lean, to: &leant) }
            let joints = figure.joints(of: leant), high = goals.reduce(.zero) { $0 + joints.places[$1.arm.upper] * $1.share }
            // What lies there is farther from either arm than the middle of it all is from the middle of them.
            let aside = isWide ? goals.reduce(0) { $0 + simd_length_squared($1.at - joints.places[$1.arm.upper] - goal + high) * $1.share } : 0
            let near = sqrt(max(long * long - aside, long * long / 4)) - early
            return (joints.places[pelvis], high, simd_distance(high, goal) - near, near)
        }
        /// How far the back turns when it ought to turn so much. No farther than 1.2, and nobody sees
        /// when it is that far: at a hard stop so did they.
        func bent(_ much: Float) -> Float {
            let part = simd_clamp(0.5 + 0.5 * (1.2 - much) / 0.3, 0, 1)
            return max(simd_mix(1.2, much, part) - 0.3 * part * (1 - part), 0)
        }
        // The hips hardly come along, or the knee that is down goes into the ground. They turn as far as that goes, and only then they do the rest of it.
        func done() -> Lean { Lean(turn: lean.turn, hips: lean.hips + down, low: lean.low) }
        let first = now(), soft: Float = isWide ? 0.05 : 0
        guard first.short > -soft else { return done() }
        // What they go to next at a rack may get out of their reach at once. Whoever began to lean over only then did it with a start, and so they begin a little earlier.
        if first.short < soft { early = (first.short + soft) * (first.short + soft) / (4 * soft) - first.short }
        let ahead = SIMD3(goal.x - first.high.x, 0, goal.z - first.high.z)
        lean.hips = simd_normalize(ahead + SIMD3(0, 0, 1e-4)) * min(0.03, (first.short + early) * 0.3)
        for _ in 0..<5 {
            let (low, high, short, near) = now()
            // Off by as much as could be seen, it was a twitch whenever it took one turn more.
            guard short > 0.0002 else { return done() }
            let body = high - low, way = goal - low, r = simd_length(body), t = simd_length(way)
            axis = axis ?? simd_normalize(simd_cross(body, way))
            let between = acos(min(max(simd_dot(body, way) / (r * t), -1), 1)), left = acos(min(max((r * r + t * t - near * near) / (2 * r * t), -1), 1))
            // At a rack the limit is for all of it together. Where it is for each turn they come out less bent after five of them than after one, and from one picture to
            // the next that was a start. In front of them nothing ever lay just there, and they bend for that as they always did.
            angle = (isWide ? angle : simd_length(lean.turn)) + between - left
            lean.turn = axis! * bent(angle)
        }
        let rest = now()
        if rest.short > 0 { lean.hips += simd_normalize(goal - rest.high) * min(rest.short, 0.25) }
        return done()
    }

    /// How far their hips have to come down for both of their feet to stay where they are. No leg is straighter than it was, or than any leg: see `Footing.put`.
    private func tooHigh(_ leant: Figure.Pose, from pose: Figure.Pose) -> Float {
        let (now, was) = (figure.joints(of: leant).places, figure.joints(of: pose).places)
        return thighs.indices.map { i in
            // The ankles have the left one first.
            let hip = now[thighs[i]], ankle = pose.ankles[1 - i], long = max(simd_distance(was[thighs[i]], ankle), 0.985 * legs[i]), far = simd_distance(SIMD2(hip.x, hip.z), SIMD2(ankle.x, ankle.z))
            return hip.y - ankle.y - max(long * long - far * far, 0).squareRoot()
        }.reduce(0, max)
    }

    /// Their shoulders so far round to the left.
    func turn(_ pose: inout Figure.Pose, by angle: Float) { apply(Lean(turn: SIMD3(0, angle, 0)), to: &pose) }

    /// The legs stay as they are, or the boots would tip over with the rest of them.
    private func apply(_ lean: Lean, to pose: inout Figure.Pose) {
        pose.hips += lean.hips
        let angle = simd_length(lean.turn)
        guard angle > 1e-4 else { return }
        let joints = figure.joints(of: pose), axis = lean.turn / angle, still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var above = still, done: Float = 0
        for (bone, share) in zip(back, [lean.low, (1 - lean.low) / 2, (1 - lean.low) / 2]) {
            let parent = figure.bones[bone].parent, hung = parent >= 0 ? above * joints.turns[parent] : still
            done += share
            above = simd_quatf(angle: angle * done, axis: axis)
            pose.turns[bone] = hung.inverse * (above * joints.turns[bone])
        }
        let leant = figure.joints(of: pose)
        for thigh in thighs { pose.turns[thigh] = leant.turns[figure.bones[thigh].parent].inverse * joints.turns[thigh] }
    }

    // MARK: - The arms

    /// Once everything else is where it will be.
    func reach(_ pose: inout Figure.Pose) {
        guard shown != nil || fists != .zero else { return }
        let joints = figure.joints(of: pose), at = joints.places[chest], turned = joints.turns[chest]
        var now: [Spot] = []
        (axe, spear, spade, rod) = (swung(joints), drawn(joints), brought(joints), swungOut(joints))
        let there = log.map { place(of: $0, joints) }
        lie = there.flatMap { place in log.flatMap { $0.isHeld ? $0.lie(place) : nil } }
        for (i, arm) in arms.enumerated() {
            let own = Spot(hold: hold(of: arm, joints))
            var spot = own
            if let before, before.arms.count > i {
                let was = Spot(hold: before.arms[i].after(before.since).out(of: at, turned), place: before.arms[i].place)
                spot = Spot(hold: way(arm, from: was, to: own, handedOver(), joints), place: was.place)
            }
            if let (what, time) = work, let plan = Self.plan(what) {
                let (from, to, part) = Self.stage(i == 0 ? plan.right : plan.left, time)
                func at(_ place: Place?, or other: Spot) -> Spot { place.flatMap { hold(arm, $0, joints) }.map { Spot(hold: $0, place: place) } ?? other }
                let a = at(from, or: spot), b = at(to, or: from == nil ? spot : own)
                spot = Spot(hold: way(arm, from: a, to: b, part, joints), place: part < 0.5 ? a.place : b.place)
                // Whoever walks off in the middle of it is somewhere on its way all at once, and goes over there from where their hands were.
                if from != nil, let before, before.arms.count > i, handedOver() < 1 { spot.hold = over(arm, before.arms[i].after(before.since).out(of: joints.places[chest], turned), spot.hold, handedOver(), joints) }
            }
            if let strokes, let own = axe ?? spade {
                let part = i == 0 ? strokes.right : strokes.left, place: Place = strokes.tool == .spade ? .hip : .pack
                // At their hip a spade goes up from their hand nearly the way that their arm comes down.
                let on = Spot(hold: hold(arm, on: own, bent: place == .hip && i == 0 ? 0.95 : 0.3, elbow: out(chest, joints, elbow(arm, strokes)), joints), place: i == 0 ? place : nil)
                spot = Spot(hold: way(arm, from: spot, to: on, part, joints), place: part < 0.5 ? spot.place : on.place)
            }
            if i == 0, let cast, let spear {
                // Once it is away the hand is on its way down, and not round from their back. Nor is it when they reach for it somewhere else.
                var on = Spot(hold: hold(arm, on: spear, isOver: true, elbow: elbow(cast, joints), joints), place: cast.isAway || cast.isReaching ? nil : .pack)
                // On their way down to it they do not stretch their arm out for it all at once.
                if cast.isReaching, case let shoulder = joints.places[arm.upper], case let off = on.hold.wrist - shoulder, case let most = long(arm) * Self.stretched, simd_length(off) > most {
                    on.hold.wrist = shoulder + off * (most / simd_length(off))
                }
                // Up at something high it goes in front of them, and not close past their shoulder.
                let up = cast.isReaching ? max(on.hold.wrist.y - joints.places[arm.upper].y + 0.1, 0) : 0, h = cast.hand
                if up > 0 {
                    var by = spot.hold.toward(on.hold, 0.5)
                    by.wrist += out(chest, joints, SIMD3(0, 0, 1.1 * up))
                    spot.hold = over(arm, over(arm, spot.hold, by, h, joints), over(arm, by, on.hold, h, joints), h, joints)
                } else {
                    spot.hold = way(arm, from: spot, to: on, h, joints)
                }
                if h >= 0.5 { spot.place = on.place }
            }
            if i == 1, let cast { spot.hold = over(arm, spot.hold, ahead(arm, joints), Throwing.aims(at: cast.picture), joints) }
            if let fisher, let rod { spot = angling(arm, fisher, rod, from: spot, joints) }
            // How far each finger bends that is on the bark of a log. Round anything else the whole hand closes.
            var onLog: [Float]?
            if let log, let there {
                let on = hold(arm, on: log, there) { out(chest, joints, $0) }, part = i == 0 ? log.right : log.left
                if let detour = log.detour(isLeft: i == 1) {
                    var by = spot.hold.toward(on, 0.5)
                    by.wrist += detour
                    spot = Spot(hold: over(arm, over(arm, spot.hold, by, part, joints), over(arm, by, on, part, joints), part, joints))
                } else {
                    spot = Spot(hold: way(arm, from: spot, to: Spot(hold: on), part, joints))
                }
                onLog = arm.fingers.indices.map { bend(arm, $0, of: on, pose, on: log, there) }
            }
            for (bone, turn) in zip([arm.upper, arm.fore, arm.hand], turns(arm, spot.hold, joints)) { pose.turns[bone] = turn }
            for joint in arm.fingers.joined() where loose > 0 {
                pose.turns[joint.bone] = simd_slerp(pose.turns[joint.bone], ease.turns[figure.bones[joint.bone].parent].inverse * ease.turns[joint.bone], loose)
            }
            for (n, finger) in arm.fingers.enumerated() where fists[i] > 0 {
                for (joint, turn) in zip(finger, turns(arm, n, bent: (onLog?[n] ?? 1) * fists[i], isOnLog: onLog != nil, pose)) { pose.turns[joint.bone] = turn }
            }
            spot.hold = spot.hold.within(at, turned)
            if let last = shown?.arms, last.count > i {
                (spot.speed, spot.swing) = ((spot.hold.wrist - last[i].hold.wrist) / Float(frame), (spot.hold.elbow - last[i].hold.elbow) / Float(frame))
            }
            now.append(spot)
        }
        shown?.arms = now
    }

    /// Where the axe is, from their back to the tree and back again: over the shoulder, with the stone
    /// behind them and then above them.
    private func swung(_ joints: Figure.Joints) -> Chopping.Held? {
        guard let strokes, strokes.tool == .axe, let chopping, let harness else { return nil }
        let there = hung(harness.hung, at: 0.08, Chopping.lower, joints)
        guard strokes.drawn > 0 else { return there }
        /// Turned from there as little as it takes for the stone to be that way.
        func over(_ from: Chopping.Held, _ at: SIMD3<Float>, _ way: SIMD3<Float>, _ right: Float) -> Chopping.Held {
            let along = simd_normalize(out(chest, joints, way))
            return Chopping.Held(grip: joints.places[arms[0].upper] + out(chest, joints, at), turn: simd_quatf(from: from.along, to: along) * from.turn, right: right, left: Chopping.lower)
        }
        let behind = over(there, SIMD3(-0.08, 0.34, -0.10), SIMD3(-0.05, -0.30, -0.95), 0.10), above = over(behind, SIMD3(-0.20, 0.30, 0.15), SIMD3(-0.35, 0.65, -0.68), 0.22)
        let shoulders = (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2, turned = joints.turns[chest] * ease.turns[chest].inverse
        let front = made(joints) ?? chopping.held(at: strokes.beat, from: shoulders, chest: turned, to: trunk ?? (SIMD3(0, Chopping.high, 0.85), 0.15))
        let t = strokes.drawn, a = there.toward(behind, t), b = behind.toward(above, t), c = above.toward(front, t)
        return a.toward(b, t).toward(b.toward(c, t), t)
    }

    /// What hangs on their back like that, for a hand that far up it.
    private func hung(_ lie: simd_float4x4, at right: Float, _ left: Float, _ joints: Figure.Joints) -> Chopping.Held {
        let there = simd_float4x4(translation: joints.places[chest]) * simd_float4x4(joints.turns[chest]) * lie
        let turn = simd_quatf(simd_float3x3(simd_make_float3(there.columns.0), simd_make_float3(there.columns.1), simd_make_float3(there.columns.2)))
        return Chopping.Held(grip: simd_make_float3(there * SIMD4(0, right, 0, 1)), turn: turn, right: right, left: left)
    }

    /// Where the spade is, from their back to the ground and back again: the end of it out past their right hip and forward beside them, with the
    /// stone up behind them and then over in front.
    private func brought(_ joints: Figure.Joints) -> Chopping.Held? {
        guard let strokes, strokes.tool == .spade, let digging, let harness else { return nil }
        let there = hung(harness.stowed, at: Harness.low, 0.55, joints)
        guard strokes.drawn > 0 else { return there }
        let hips = joints.places[pelvis]
        func over(_ from: Chopping.Held, _ at: SIMD3<Float>, _ way: SIMD3<Float>, _ right: Float) -> Chopping.Held {
            Chopping.Held(grip: hips + out(pelvis, joints, at), turn: simd_quatf(from: from.along, to: simd_normalize(out(pelvis, joints, way))) * from.turn, right: right, left: 0.60)
        }
        let behind = over(there, SIMD3(-0.32, 0.06, -0.33), SIMD3(-0.05, 0.98, -0.15), Harness.low), isNew = made != nil
        // One that they have just made has its stone on their left, and goes past in front of their face: farther out.
        let beside = over(behind, isNew ? SIMD3(-0.46, 0.18, 0.14) : SIMD3(-0.42, 0.10, 0.02), isNew ? SIMD3(-0.12, 0.70, 0.70) : SIMD3(-0.22, 0.93, 0.28), 0.16)
        let spot = SIMD2(Float(sin(DiggingRules.aside)), Float(cos(DiggingRules.aside)))
        var front = made(joints) ?? digging.held(at: strokes.beat, from: hips, to: ground ?? (SIMD3(spot.x, 0, spot.y) * 1.1, SIMD3(spot.x, 0, spot.y) * 2.7))
        // As they walk with it they have it across in front of them, with the stone up at their left shoulder.
        if strokes.carried > 0 { front = front.toward(over(front, SIMD3(-0.20, 0.05, 0.23), SIMD3(0.50, 0.74, 0.45), 0.14), strokes.carried) }
        let t = strokes.drawn, a = there.toward(behind, t), b = behind.toward(beside, t), c = beside.toward(front, t)
        return a.toward(b, t).toward(b.toward(c, t), t)
    }

    /// Which way they throw it, and how far up that is.
    private var along: SIMD3<Float> { mark?.along ?? SIMD3(0, 0, 1) }
    private var upward: Float { asin(min(max(along.y, -1), 1)) }
    private func risen(_ much: Float) -> simd_quatf { simd_quatf(angle: -upward * much, axis: SIMD3(1, 0, 0)) }

    /// Where the spear is, from their back to over their shoulder: out past the right side of their head, over the shoulder with the point up,
    /// and only then down beside their face, with the blunt end behind them. From there on it goes the way that it is thrown: see `Throwing`.
    private func drawn(_ joints: Figure.Joints) -> Chopping.Held? {
        guard let cast, let harness else { return nil }
        let there = hung(harness.slung, at: Harness.taken, 0, joints)
        guard cast.drawn > 0 else { return there }
        let shoulder = joints.places[arms[0].upper]
        func over(_ from: Chopping.Held, _ at: SIMD3<Float>, _ way: SIMD3<Float>) -> Chopping.Held {
            Chopping.Held(grip: shoulder + at, turn: simd_quatf(from: from.along, to: simd_normalize(way)) * from.turn, right: Spear.grip, left: 0)
        }
        let aside = over(there, out(chest, joints, SIMD3(-0.28, 0.33, -0.11)), out(chest, joints, SIMD3(0.28, 0.29, 0.87)))
        let above = over(aside, out(chest, joints, SIMD3(-0.01, 0.39, 0.24)), out(chest, joints, SIMD3(0.05, 1.17, 0.61)))
        var front = over(above, risen(0.5).act(Throwing.hand(at: cast.picture)) * long(arms[0]), along)
        if cast.isFetching, let up = made(joints) ?? raised(cast, joints) {
            front = lifted(up, to: front, cast.lifted, joints)
            // No farther off than their arm is long.
            let off = hold(arms[0], on: front, isOver: true, elbow: elbow(cast, joints), joints).wrist - shoulder, most = long(arms[0]) * Self.stretched
            if simd_length(off) > most { front.grip -= off * (1 - most / simd_length(off)) * simd_smoothstep(0, 0.3, cast.raised) }
        }
        let t = cast.drawn, a = there.toward(aside, t), b = aside.toward(above, t), c = above.toward(front, t)
        return a.toward(b, t).toward(b.toward(c, t), t)
    }

    /// And where it is on its way out of what it was in: straight out of that. Up from the ground it comes with the end first that they have it by.
    private func raised(_ cast: Cast, _ joints: Figure.Joints) -> Chopping.Held? {
        guard let lain else { return nil }
        var up = lain
        if cast.isLow {
            up.grip = joints.places[arms[0].upper] + out(chest, joints, SIMD3(0.49, 0.10, 0.34))
            up.turn = simd_quatf(from: lain.along, to: simd_normalize(lain.at(Spear.long) - up.grip)) * lain.turn
        } else {
            up.grip -= lain.along * 0.15
        }
        return lain.toward(up, cast.raised)
    }

    /// And from there to over their shoulder: up in front of them in a bow, with the point swinging round past their right side.
    ///
    /// Only the way it points is led like that, and what it is turned about that way is made up for little by little. Led as a whole it would
    /// now and then turn right over in one picture.
    private func lifted(_ up: Chopping.Held, to front: Chopping.Held, _ t: Float, _ joints: Figure.Joints) -> Chopping.Held {
        // One that they have just made has its point on their left, and it goes from there straight to the front.
        let (bow, swing): (SIMD3<Float>, SIMD3<Float>) = made == nil ? (SIMD3(0.23, 0.86, 0.39), SIMD3(-1, -0.21, 1)) : (SIMD3(-0.18, 0.20, 0.42), SIMD3(0.55, 0.45, 0.75))
        let s = 1 - t, by = joints.places[arms[0].upper] + out(chest, joints, bow), aside = simd_normalize(out(chest, joints, swing))
        let at = Self.bow(up.grip, by, front.grip, t), way = simd_normalize(Self.bow(up.along, aside, front.along, t))
        func turned(_ way: SIMD3<Float>) -> simd_quatf { simd_quatf(from: front.along, to: way) * front.turn }
        let rest = up.turn * turned(up.along).inverse, about = remainder(2 * atan2(simd_dot(rest.imag, up.along), rest.real), 2 * .pi)
        // On the second half of that their hand slides along it to where it is thrown from.
        let late = max(t - 0.57, 0) / 0.43, slid = late * late * (2 - late)
        return Chopping.Held(grip: at, turn: simd_quatf(angle: about * s, axis: way) * turned(way), right: simd_mix(up.right, front.right, slid), left: 0)
    }

    /// Where the rod is, from their back to in front of them and back again, and wherever they have it there. It goes round them as a spade does, with the tip
    /// high over their head.
    private func swungOut(_ joints: Figure.Joints) -> Chopping.Held? {
        guard let fisher, let harness else { return nil }
        let there = hung(harness.shouldered, at: Rod.right, Rod.left, joints)
        guard fisher.drawn > 0 else { return there }
        let hips = joints.places[pelvis], shoulders = arms.map { joints.places[$0.upper] }
        func over(_ from: Chopping.Held, _ at: SIMD3<Float>, _ along: SIMD3<Float>) -> Chopping.Held {
            Chopping.Held(grip: at, turn: simd_quatf(from: from.along, to: simd_normalize(along)) * from.turn, right: Rod.right, left: Rod.left)
        }
        func round(_ from: Chopping.Held, _ at: SIMD3<Float>, _ along: SIMD3<Float>) -> Chopping.Held { over(from, hips + out(pelvis, joints, at), out(pelvis, joints, along)) }
        let behind = round(there, SIMD3(-0.32, 0.06, -0.33), SIMD3(-0.05, 0.98, -0.15)), isNew = made != nil
        // One that they have just made has its tip on their left, as a spade has its stone there.
        let beside = round(behind, isNew ? SIMD3(-0.44, 0.13, 0.32) : SIMD3(-0.45, 0.10, 0.05), isNew ? SIMD3(0, 0.34, 0.94) : SIMD3(-0.24, 0.93, 0.28))
        var way = Fishing.ready
        if let water { way = way.toward(Fishing.waiting(for: water - hips), fisher.low) }
        way = way.toward(Fishing.up, fisher.up).toward(Fishing.given(fisher.side), fisher.gives).toward(Fishing.pulled(fisher.side), fisher.pulls).toward(Fishing.landing, fisher.lands)
        var at = hips + way.end + way.along * Rod.right, along = way.along
        let swung = Fishing.swung(at: fisher.picture)
        if swung > 0 {
            let now = Fishing.swing(at: fisher.picture)
            at = simd_mix(at, (shoulders[0] + shoulders[1]) / 2 + now.hand * long(arms[0]), SIMD3(repeating: swung))
            along = Chopping.arc(along, now.along, swung)
        }
        // No farther off than their arms are long.
        for _ in 0..<2 {
            for (i, up) in [Rod.right, Rod.left].enumerated() {
                let off = at + along * (up - Rod.right) - shoulders[i], most = long(arms[i]) * Self.stretched + Self.palm * 0.8, far = simd_length(off)
                if far > most { at -= off * (1 - most / far) * (i == 0 ? 1 : fisher.left) }
            }
        }
        let t = fisher.drawn
        var front = over(beside, at, along), about: Float = 0
        if let new = made(joints) {
            // Only the way it points is led like that, and what it is turned about that way is made up for little by little: see `lifted`. That is about half a turn, and it
            // always goes the same way round.
            front = over(beside, new.grip, new.along)
            let rest = new.turn * front.turn.inverse
            about = 2 * atan2(simd_dot(rest.imag, new.along), rest.real)
            about -= 2 * .pi * (about / (2 * .pi)).rounded(.down)
        }
        let a = there.toward(behind, t), b = behind.toward(beside, t), c = beside.toward(front, t)
        var held = a.toward(b, t).toward(b.toward(c, t), t)
        if about != 0 { held.turn = simd_quatf(angle: about * simd_smoothstep(0, 1, t), axis: held.along) * held.turn }
        return held
    }

    /// Where a hand is that has to do with a rod, or with what hangs on the cord of it.
    private func angling(_ arm: Arm, _ fisher: Fisher, _ rod: Chopping.Held, from spot: Spot, _ joints: Figure.Joints) -> Spot {
        let isRight = arm.side < 0, part = isRight ? fisher.hand : fisher.left
        let on = Spot(hold: hold(arm, on: rod, bent: 0.95, along: 0.9, easy: 0.4 * simd_smoothstep(0.6, 1, fisher.drawn), elbow: elbow(arm, fisher, rod, joints), joints), place: isRight ? .hip : nil)
        var spot = Spot(hold: way(arm, from: spot, to: on, part, joints), place: part < 0.5 ? spot.place : on.place)
        guard !isRight else { return spot }
        if fisher.takes > 0, let cord {
            // Round the cord with the thumb up, and with it up in front of them.
            let turn = Self.turned(round: SIMD3(0, -1, 0), fingers: out(chest, joints, SIMD3(-0.6, 0, 0.8))), elbow = out(chest, joints, SIMD3(0.75, -0.65, -0.1))
            let high = (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2 + out(chest, joints, Fishing.seen)
            spot.hold = over(arm, spot.hold, Hold(at: simd_mix(cord, high, SIMD3(repeating: fisher.raises)), turn: turn, elbow: elbow), fisher.takes, joints)
        }
        if fisher.stows > 0, let pack = hold(arm, .pack, joints) { spot = Spot(hold: way(arm, from: spot, to: Spot(hold: pack, place: .pack), fisher.stows, joints), place: fisher.stows < 0.5 ? spot.place : .pack) }
        return spot
    }

    /// Which way an elbow points then. As they swing it out that is away from where the rod goes, as far as it can: in front of them with the rod behind them, and
    /// down with the rod up in front of them. A wrist can turn no other way.
    private func elbow(_ arm: Arm, _ fisher: Fisher, _ rod: Chopping.Held, _ joints: Figure.Joints) -> SIMD3<Float> {
        let isRight = arm.side < 0, front = simd_normalize(isRight ? SIMD3<Float>(-0.80, -0.58, -0.12) : SIMD3<Float>(0.72, -0.68, -0.10))
        // Behind them it goes back past their side, as with a spade.
        let way = out(chest, joints, isRight ? Self.bow(SIMD3(-0.60, -0.30, -0.70), SIMD3(-0.75, -0.35, -0.55), made == nil ? front : Self.aside, fisher.drawn) : front)
        return simd_normalize(way) - rod.along * (2 * Fishing.swung(at: fisher.picture))
    }

    /// Their other arm, out toward what they throw it at, and not quite straight.
    private func ahead(_ arm: Arm, _ joints: Figure.Joints) -> Hold {
        let up = risen(1)
        return Hold(wrist: joints.places[arm.upper] + up.act(SIMD3(0.35, -0.12, 0.84)) * long(arm), turn: Self.turned(fingers: up.act(SIMD3(0.1, 0.05, 1)), palm: SIMD3(-0.5, -0.85, 0)), elbow: SIMD3(0.7, -1, 0))
    }

    /// Which way an elbow points then, as their chest has it.
    private func elbow(_ arm: Arm, _ strokes: Strokes) -> SIMD3<Float> {
        let isRight = arm.side < 0, elbow = (strokes.tool == .spade ? digging?.elbows(at: strokes.beat) : chopping?.elbows(at: strokes.beat))?[isRight ? 0 : 1] ?? SIMD3(arm.side, -1, 0)
        let along = isRight ? SIMD3<Float>(-0.75, -0.60, -0.30) : SIMD3<Float>(0.55, -0.82, -0.10), front = simd_mix(elbow, along, SIMD3(repeating: strokes.carried))
        guard isRight else { return front }
        // To a spade it goes back past their side. With one that they have just made it goes there from where it was as they made it.
        return strokes.tool == .spade ? Self.bow(SIMD3(-0.60, -0.30, -0.70), SIMD3(-0.75, -0.35, -0.55), made == nil ? front : Self.aside, strokes.drawn) : Self.elbow(to: front, strokes.drawn)
    }
    /// Behind their shoulder it points up, and it gets down from there by way of their side.
    private static func elbow(to end: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        bow(SIMD3(-0.45, 0.75, 0.5), SIMD3(-0.9, 0.2, 0.3), end, t)
    }
    /// From the one to the other, by way of a third.
    private static func bow(_ from: SIMD3<Float>, _ by: SIMD3<Float>, _ to: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        let s = 1 - t
        return from * (s * s) + by * (2 * s * t) + to * (t * t)
    }
    /// With a spear, in their own space: up beside their head for as long as it is behind it, then out to the side, and at last as they throw.
    private func elbow(_ cast: Cast, _ joints: Figure.Joints) -> SIMD3<Float> {
        let t = cast.drawn, up = SIMD3<Float>(-0.07, 1.17, 1), aside = SIMD3<Float>(-0.12, 0.77, 0.38)
        var front = Throwing.elbow(at: cast.picture)
        if cast.isFetching {
            let low = made == nil ? SIMD3<Float>(-1.12, -0.96, -0.44) : out(chest, joints, Self.under)
            front = Self.bow(low, SIMD3(0.02, -0.89, -0.24), front, cast.lifted)
        }
        return Self.bow(out(chest, joints, up), out(chest, joints, aside), front, t)
    }

    /// And with one that they are just making, from below: close to their side, and down. With a spade it is out to the side.
    private static let under = SIMD3<Float>(-0.35, -1, -0.35), aside = SIMD3<Float>(-0.85, -0.60, -0.20)

    /// Round the handle, as far up it as that hand has it. The hand goes on from the forearm as nearly
    /// as a wrist can.
    /// - Parameter bent: how far back along it their fingers may lie at most, for every bit that they go across it.
    /// - Parameter along: the same for how far up along it.
    /// - Parameter easy: how much they go round it the way that they do with the thumb up and the elbow down. That is for what goes nearly the same way as their forearm
    ///   does: there is hardly any way left then that a hand goes on across it, and it turned over for a little more or less of that.
    /// - Parameter isOver: with the thumb toward the lower end of it, as whoever throws something long has it over their shoulder.
    private func hold(_ arm: Arm, on axe: Chopping.Held, isOver: Bool = false, bent: Float = 0.3, along: Float = 0.6, easy: Float = 0, elbow: SIMD3<Float>, _ joints: Figure.Joints) -> Hold {
        let isRight = arm.side < 0, spot = axe.at(isRight ? axe.right : axe.left), up = isOver ? -axe.along : axe.along, thumb = up * (isRight ? 1 : -1), shoulder = joints.places[arm.upper]
        let elbow = simd_normalize(elbow)
        var hold = Hold(wrist: spot - simd_normalize(spot - shoulder) * 0.08, turn: joints.turns[arm.hand], elbow: elbow)
        for _ in 0..<3 {
            let upper = joints.turns[figure.bones[arm.upper].parent] * turns(arm, hold, joints)[0], way = simd_normalize(spot - shoulder - upper.act(figure.bones[arm.fore].offset))
            let lean = simd_dot(way, up), long = max(simd_length(way - up * lean), 1e-3)
            var across = way - up * lean
            if easy > 0 {
                // Less and less of that the straighter the arm is: it says nothing then about how the hand is turned.
                let arm = upper.act(SIMD3(1, 0, 0)), down = arm - way * simd_dot(arm, way)
                across += (down - up * simd_dot(down, up)) * easy
            }
            let level: SIMD3<Float> = across / max(simd_length(across), 1e-3), rise: Float = min(max(lean / long, -bent), along)
            let fingers = simd_normalize(level + up * rise), palm = simd_normalize(simd_cross(thumb, fingers))
            hold = Hold(at: spot, turn: simd_quatf(simd_float3x3(fingers, palm, simd_cross(fingers, palm))), elbow: elbow)
        }
        return hold
    }

    /// How a log is in this picture. Getting up with it they do not get anywhere without it: it hangs from their arms as soon
    /// as those are straight.
    private func place(of log: Carrying, _ joints: Figure.Joints) -> Carrying.Place {
        var place = log.place(from: (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2, chest: joints.turns[chest] * ease.turns[chest].inverse)
        guard log.hangs > 0 else { return place }
        for arm in arms {
            let way = hold(arm, on: log, place) { out(chest, joints, $0) }.wrist - joints.places[arm.upper], most = long(arm) * (0.95 + log.stretch)
            guard simd_length(way) > most else { continue }
            // Up, and only a little toward them: their knees are there. Or straight to them, if up alone would not do.
            let up = -simd_normalize(way * SIMD3(0.25, 1, 0.25)), along = simd_dot(way, up), left = along * along - simd_length_squared(way) + most * most
            place.at += (left > 0 ? up * (-along - left.squareRoot()) : way * (most / simd_length(way) - 1)) * log.hangs
        }
        return place
    }

    /// On a log, with the palm on the bark and the fingers round it.
    /// - Parameter elbow: what their elbow points at, from how their chest has it.
    private func hold(_ arm: Arm, on log: Carrying, _ place: Carrying.Place, elbow: (SIMD3<Float>) -> SIMD3<Float>) -> Hold {
        let grip = log.grip(isLeft: arm.side > 0, on: place), spot = log.spot(grip, on: place)
        return Hold(at: spot.at, turn: Self.turned(fingers: spot.fingers, palm: -spot.out), elbow: simd_normalize(elbow(grip.elbow)), deep: 0.02)
    }

    /// The joints of a finger when it bends that much: 0 is as it was recorded, and 1 is closed. The thumb of a hand that lies on a log does
    /// not bend. It swings out to the side, all of it.
    private func turns(_ arm: Arm, _ finger: Int, bent much: Float, isOnLog: Bool, _ pose: Figure.Pose) -> [simd_quatf] {
        let joints = arm.fingers[finger]
        guard isOnLog, finger == 0 else { return joints.map { pose.turns[$0.bone] * simd_quatf(angle: $0.bend * much, axis: SIMD3(0, 0, 1)) } }
        let out = simd_quatf(angle: arm.side * Self.swing * much, axis: SIMD3(1, 0, 0))
        return joints.enumerated().map { $0 == 0 ? out * pose.turns[$1.bone] : pose.turns[$1.bone] }
    }

    /// How far a finger of a hand bends that has hold of a log like that, so that its tip is on the bark: they are not all as long, and
    /// hardly two logs are as thick.
    private func bend(_ arm: Arm, _ finger: Int, of hand: Hold, _ pose: Figure.Pose, on log: Carrying, _ place: Carrying.Place) -> Float {
        /// How far its tip is off the bark when it bends that much.
        func off(_ much: Float) -> Float {
            var at = hand.wrist, turn = hand.turn
            for (joint, own) in zip(arm.fingers[finger], turns(arm, finger, bent: much, isOnLog: true, pose)) {
                at += turn.act(figure.bones[joint.bone].offset)
                turn = turn * own
            }
            return log.off(at + turn.act(SIMD3(Self.tip, 0, 0)), on: place)
        }
        var open = Self.bends.lowerBound, closed = Self.bends.upperBound
        for _ in 0..<10 {
            let middle = (open + closed) / 2
            if off(middle) > Self.finger { open = middle } else { closed = middle }
        }
        return open
    }

    /// On the way from one place to the other, and round themselves if they are in the way.
    private func way(_ arm: Arm, from a: Spot, to b: Spot, _ part: Float, _ joints: Figure.Joints) -> Hold {
        guard part > 0 else { return a.hold }
        guard part < 1, let by = by(arm, a, b, joints) else { return over(arm, a.hold, b.hold, part, joints) }
        return over(arm, over(arm, a.hold, by, part, joints), over(arm, by, b.hold, part, joints), part, joints)
    }

    /// From the one hold to the other. **A hand turns over the way that its forearm lets it**: with about half a turn between the two the shorter
    /// way is now the one and now the other, and it flipped over from one picture to the next.
    private func over(_ arm: Arm, _ a: Hold, _ b: Hold, _ part: Float, _ joints: Figure.Joints) -> Hold {
        var hold = a.toward(b, part)
        // Nearer to each other than that there is only one way that comes into question.
        guard part > 0, part < 1, abs(simd_dot(a.turn.vector, b.turn.vector)) < 0.5 else { return hold }
        let easy = easy[arm.side < 0 ? 0 : 1], half = a.toward(b, 0.5)
        /// How it goes on from the forearm, from how it does when they stand at ease.
        func own(_ hold: Hold) -> SIMD4<Float> {
            let way = (easy.inverse * turns(arm, hold, joints)[2]).vector
            return way.w < 0 ? -way : way
        }
        let there = turns(arm, half, joints), fore = joints.turns[figure.bones[arm.upper].parent] * there[0] * there[1]
        let halfway = fore * easy * simd_quatf(vector: simd_normalize(own(a) + own(b))), near = simd_dot(halfway.vector, half.turn.vector)
        // Half way the two of them are half a turn apart. It is the one that is less than a quarter off from how the hand would be then.
        if near * near < 0.5 { hold.turn = Figure.between(a.turn, b.turn, part, isLong: true) }
        return hold
    }

    /// What there is on that way that it goes toward, without quite getting there.
    private func by(_ arm: Arm, _ a: Spot, _ b: Spot, _ joints: Figure.Joints) -> Hold? {
        if a.place?.isShelf == true, b.place?.isShelf == true, a.place != b.place {
            // Back toward them, for the next thing.
            var by = a.hold.toward(b.hold, 0.5)
            by.wrist += SIMD3(0, 0.04, -0.22)
            return by
        }
        if case .cage? = a.place, case .cage? = b.place, a.place != b.place {
            // Over what lies there by then.
            var by = a.hold.toward(b.hold, 0.5)
            by.wrist.y += 0.14
            return by
        }
        guard case .laying? = a.place, case .laying? = b.place, a.place != b.place else { return Self.detour(a.place, b.place).flatMap { hold(arm, $0, joints) } }
        var by = a.hold.toward(b.hold, 0.5)
        if plants != nil {
            guard case .laying(let from)? = a.place, case .laying(let to)? = b.place, let from = Planting.Stage(rawValue: from), let to = Planting.Stage(rawValue: to) else { return nil }
            // It gets half as high as what it goes toward.
            by.wrist.y += 2 * Planting.lifted(from: from, to: to)
            return by
        }
        // Up and a little toward them, for the next stone.
        by.wrist += SIMD3(0, 0.32, -0.10)
        return by
    }

    private func long(_ arm: Arm) -> Float { simd_length(figure.bones[arm.fore].offset) + simd_length(figure.bones[arm.hand].offset) }
    /// How much of that an arm reaches at most that gets hold of something. The last bit of it takes an elbow a long way.
    private static let stretched: Float = 0.97

    /// How to hold an arm so that its hand is there: the upper arm, the forearm and the hand,
    /// each within the one before. What is out of reach is reached toward.
    ///
    /// **An elbow is a hinge**, as a knee is: see `Footing`.
    private func turns(_ arm: Arm, _ hold: Hold, _ joints: Figure.Joints) -> [simd_quatf] {
        let a = simd_length(figure.bones[arm.fore].offset), b = simd_length(figure.bones[arm.hand].offset)
        let way = hold.wrist - joints.places[arm.upper], far = max(simd_length(way), 1e-4), ahead = way / far
        // Never quite straight. An elbow that has been comes out of it all at once. As straight as it
        // was recorded it may be: both of them jumped when somebody began on something, and again when
        // they were done.
        let long = a + b, near = long * 0.93, room = long * 0.07, soft = far < near ? far : near + room * (1 - exp((near - far) / room))
        let reach = max(simd_mix(soft, min(far, long), hold.own), abs(a - b) + 0.01), out = simd_normalize(hold.elbow - ahead * simd_dot(hold.elbow, ahead))
        let lift = acos(min(max((a * a + reach * reach - b * b) / (2 * a * reach), -1), 1)), inside = acos(min(max((a * a + b * b - reach * reach) / (2 * a * b), -1), 1))
        let along = ahead * cos(lift) + out * sin(lift), hinge = simd_normalize(simd_cross(ahead, out))
        let upper = simd_quatf(simd_float3x3(along, simd_cross(hinge, along), hinge)), fore = simd_quatf(angle: inside - .pi, axis: SIMD3(0, 0, 1))
        return [joints.turns[figure.bones[arm.upper].parent].inverse * upper, fore, (upper * fore).inverse * hold.turn]
    }

    /// The other way round: how it is held already. A straight arm has an elbow too.
    private func hold(of arm: Arm, _ joints: Figure.Joints) -> Hold {
        let wrist = joints.places[arm.hand], hinge = joints.turns[arm.upper].act(SIMD3(0, 0, 1))
        return Hold(wrist: wrist, turn: joints.turns[arm.hand], elbow: simd_normalize(simd_cross(hinge, wrist - joints.places[arm.upper])), own: 1)
    }

    /// The fingers this way, and the palm that way as nearly as it can.
    private static func turned(fingers: SIMD3<Float>, palm: SIMD3<Float>) -> simd_quatf {
        let x = simd_normalize(fingers), z = simd_normalize(simd_cross(x, palm))
        return simd_quatf(simd_float3x3(x, simd_cross(z, x), z))
    }

    /// Round something that goes this way, with the fingers that way as nearly as they can: the
    /// right hand, whose thumb is at the front end of it.
    private static func turned(round along: SIMD3<Float>, fingers: SIMD3<Float>) -> simd_quatf {
        let z = simd_normalize(along), y = simd_normalize(simd_cross(z, fingers))
        return simd_quatf(simd_float3x3(simd_cross(y, z), y, z))
    }

    /// Where they hold what they make: above their knees, with the end up that the stone is on. It gives a little to
    /// the hand that goes round it. A spear lies across in front of them, and the long end of it goes past their right side.
    ///
    /// He leans over it much farther than she does, and as far as that it does not go with them: the lower
    /// end of the axe was in his thigh then.
    private func bench(_ tool: Tool, _ joints: Figure.Joints, _ now: Double) -> Chopping.Held {
        let middle = (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2, turn = Float(Making.round(at: now)) * 2 * .pi
        let leant = Figure.between(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), joints.turns[chest] * ease.turns[chest].inverse, 0.25)
        let give = SIMD3(cos(turn) - 1, 0, sin(turn)) * 0.05, right = Making.measures(of: tool).right
        switch tool {
        case .axe:
            return Chopping.Held(grip: middle + leant.act(SIMD3(-0.07, -0.18, 0.22)), turn: Chopping.turned(leant.act(SIMD3(0.36, 0.74, 0.57) + give), leant.act(SIMD3(-0.2, -0.5, 0.8))),
                                 right: right, left: Chopping.lower)
        case .spear, .spade, .rod:
            return Chopping.Held(grip: middle + leant.act(SIMD3(-0.25, -0.19, 0.26)), turn: Chopping.turned(leant.act(SIMD3(0.92, 0.34, 0.24) + give * 0.5), leant.act(SIMD3(-0.2, 0.9, 0.3))),
                                 right: right, left: 0)
        }
    }

    /// Which way the elbow of the hand points that has it there.
    private func benched(_ tool: Tool, _ joints: Figure.Joints) -> SIMD3<Float> {
        switch tool {
        case .axe: out(chest, joints, elbow(arms[0], .away(.axe)))
        case .spear: out(chest, joints, Self.under)
        case .spade, .rod: out(chest, joints, Self.aside)
        }
    }

    // MARK: - The places

    /// What was that way from there when they stood at ease.
    private func out(_ bone: Int, _ joints: Figure.Joints, _ way: SIMD3<Float>) -> SIMD3<Float> { joints.turns[bone].act(ease.turns[bone].inverse.act(way)) }

    private func hold(_ arm: Arm, _ place: Place, _ joints: Figure.Joints) -> Hold? {
        let side = arm.side, isRight = side < 0
        switch place {
        case .there, .laying, .shelf, .cage:
            return aim.map { there(arm, place, $0) }
        case .pack:
            guard let harness, let load = harness.loads[isRight ? .bundle : .sack]?.simdTransform else { return nil }
            func at(_ bone: Int, _ spot: SIMD3<Float>) -> SIMD3<Float> {
                let there = load * SIMD4(spot, 1)
                return joints.places[bone] + joints.turns[bone].act(SIMD3(there.x, there.y, there.z))
            }
            if isRight {
                // Over the shoulder, at the upper end of the bundle, with the thumb down.
                let down = joints.turns[chest].act(-SIMD3(load.columns.1.x, load.columns.1.y, load.columns.1.z))
                return Hold(at: at(chest, Harness.top), turn: Self.turned(round: down, fingers: out(chest, joints, SIMD3(0.5, -0.1, -0.85))),
                            elbow: out(chest, joints, SIMD3(-0.45, 0.75, 0.5)))
            }
            // Round the hip, and behind the mouth of the sack.
            return Hold(at: at(pelvis, SIMD3(0.02, 0.05, -0.16)), turn: Self.turned(fingers: out(pelvis, joints, SIMD3(-0.35, -0.85, -0.25)), palm: out(pelvis, joints, SIMD3(-0.5, 0, 0.87))),
                        elbow: out(pelvis, joints, SIMD3(0.5, 0.1, -0.85)), deep: 0.012)
        case .mouth:
            // The tips of the fingers are there, and the palm is before it.
            let mouth = joints.places[head] + joints.turns[head].act(SIMD3(0.044, 0.118, 0))
            return Hold(at: mouth + out(head, joints, SIMD3(0.014, -0.015, 0.048)), turn: Self.turned(fingers: out(head, joints, SIMD3(0.62, 0.55, -0.35)), palm: out(head, joints, SIMD3(0.1, 0.4, -0.9))),
                        elbow: out(chest, joints, SIMD3(-0.75, -0.65, 0.05)), deep: 0.02)
        case .chest:
            // Above the knees, however low they are, and not in them.
            let middle = (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2 + SIMD3(0, -0.20, 0.36)
            return Hold(at: middle + SIMD3(side * (aim?.0.wide ?? 0), 0, 0), turn: Self.turned(fingers: SIMD3(0, -0.25, 0.97), palm: SIMD3(-side, 0, 0)),
                        elbow: SIMD3(side * 0.8, -0.5, -0.3), deep: 0.012)
        case .handle:
            guard let tool = makes, let now = work?.now else { return nil }
            return hold(arm, on: bench(tool, joints, now), isOver: tool == .spear, elbow: benched(tool, joints), joints)
        case .head:
            // The stone comes from their left. From there the hand goes round just below it, over the far side
            // and back between it and them, with the fingers toward it as nearly as they can.
            guard let tool = makes, let now = work?.now else { return nil }
            let axe = bench(tool, joints, now), turn = Float(Making.round(at: now)) * 2 * .pi
            let left = simd_normalize(simd_cross(axe.along, out(chest, joints, SIMD3(0, 0, 1)))), far = simd_cross(left, axe.along), aside = left * cos(turn) + far * sin(turn)
            return Hold(at: axe.at(Making.measures(of: tool).head - 0.08 * Making.low(at: now)) + aside * Making.wide(at: now),
                        turn: Self.turned(fingers: out(chest, joints, SIMD3(-0.75, 0.35, 0.55)) - aside * 0.5, palm: out(chest, joints, SIMD3(-0.35, -0.85, -0.2))),
                        elbow: out(chest, joints, SIMD3(0.8, -0.6, 0)), deep: 0.02)
        case .stick:
            return roasts.map { hold(arm, on: spit(joints, $0), elbow: spitting(joints, $0), joints) }
        case .point:
            // From the side that is away from them, with the meat in the fingers, and along the stick with it. Once the meat is where it stays
            // that hand lets go, and does not go out over the flames as well.
            guard let now = roasts.map({ min($0, Roasting.on) }) else { return nil }
            let stick = spit(joints, now), far = out(chest, joints, SIMD3(0, 0.25, 0.97)), aside = simd_normalize(far - stick.along * simd_dot(far, stick.along))
            return Hold(at: stick.at(Self.up(it: now)) + aside * 0.035, turn: Self.turned(fingers: out(chest, joints, SIMD3(-0.80, 0.25, 0.45)), palm: -aside), elbow: out(chest, joints, SIMD3(0.8, -0.6, 0)), deep: 0.02)
        case .thigh:
            let (hip, knee) = (joints.places[thighs[1]], joints.places[knees[1]]), along = simd_normalize(knee - hip)
            return Hold(at: simd_mix(hip, knee, SIMD3(repeating: 0.72)) + SIMD3(0, 0.085, 0), turn: Self.turned(fingers: along * 0.9 + SIMD3(-0.35, 0, 0), palm: SIMD3(0, -1, 0)),
                        elbow: out(chest, joints, SIMD3(0.75, -0.35, -0.55)), deep: 0.02)
        case .front, .below:
            // The one hand over the other, and all those leaves a little away from their face.
            let down = place == .below ? Pulling.under : isRight ? 0 : Pulling.below
            return Hold(at: front(joints) - SIMD3(0, down, 0), turn: Self.turned(round: SIMD3(0, 0.94, 0.34) * -side, fingers: out(chest, joints, SIMD3(-side * 0.55, 0, 0.8))), elbow: SIMD3(side * 0.75, -0.55, -0.3))
        case .aside:
            return Hold(at: front(joints) + out(chest, joints, SIMD3(-0.62, -0.12, -0.10)), turn: Self.turned(round: out(chest, joints, SIMD3(-0.75, 0.55, 0.35)), fingers: out(chest, joints, SIMD3(-0.3, -0.5, 0.8))),
                        elbow: out(chest, joints, SIMD3(-0.6, -0.3, -0.75)))
        case .round:
            if isRight {
                // A spear is taken higher up than anything else that they have there. The hand gets to it closer to them, with the elbow lower.
                let (at, elbow): (SIMD3<Float>, SIMD3<Float>) = cast == nil ? (SIMD3(-0.24, 0.50, 0.42), SIMD3(-0.95, 0.15, -0.1)) : (SIMD3(-0.12, 0.55, 0.32), SIMD3(-0.69, -0.81, -0.13))
                return Hold(at: joints.places[arm.upper] + out(chest, joints, at), turn: Self.turned(round: out(chest, joints, SIMD3(0.1, 0.85, -0.5)), fingers: out(chest, joints, SIMD3(0.2, 0.3, 0.9))),
                            elbow: out(chest, joints, elbow))
            }
            return Hold(at: joints.places[pelvis] + out(pelvis, joints, SIMD3(0.44, 0.12, 0.05)), turn: Self.turned(fingers: out(pelvis, joints, SIMD3(0, -0.75, 0.65)), palm: out(pelvis, joints, SIMD3(-1, 0, 0))),
                        elbow: out(pelvis, joints, SIMD3(0.5, 0.1, -0.85)), deep: 0.012)
        case .hip:
            return nil
        case .beside:
            return Hold(at: joints.places[pelvis] + out(pelvis, joints, SIMD3(-0.42, 0.02, -0.10)), turn: Self.turned(fingers: out(pelvis, joints, SIMD3(0.1, -0.75, -0.65)), palm: out(pelvis, joints, SIMD3(1, 0, 0))),
                        elbow: out(pelvis, joints, SIMD3(-0.6, 0.1, -0.8)))
        case .knees:
            let high = knees.map { joints.places[$0].y }.max() ?? 0, front = knees.map { joints.places[$0].z }.max() ?? 0
            return Hold(at: SIMD3(side * 0.17, high + 0.15, front + 0.26), turn: Self.turned(fingers: SIMD3(0, -0.5, 0.87), palm: SIMD3(-side * 0.6, -0.8, 0)),
                        elbow: SIMD3(side * 0.8, 0, -0.6))
        }
    }

    /// Where they have a plant that they have pulled up: ahead of the middle of their shoulders, and below their chin.
    private func front(_ joints: Figure.Joints) -> SIMD3<Float> { (joints.places[arms[0].upper] + joints.places[arms[1].upper]) / 2 + SIMD3(-0.02, -0.20, 0.35) }

    private func there(_ arm: Arm, _ place: Place, _ aim: (Aim, for: Person.Act)) -> Hold {
        let side = arm.side, elbow = SIMD3(side * 0.6, 0.3, -0.75), what = aim.for
        var aim = aim.0
        let stage: Planting.Stage? = if what == .plant, case .laying(let n) = place { Planting.Stage(rawValue: n) } else { nil }
        if case .laying(let time) = place { aim.at += (stage?.reach ?? Laying.reach(time)) * SIMD3(side, 1, 1) }
        switch what {
        case .stone:
            return Hold(at: aim.at + SIMD3(side * aim.wide, 0, 0), turn: Self.turned(fingers: SIMD3(0, -0.6, 0.8), palm: SIMD3(-side, 0, 0)), elbow: elbow, deep: 0.012)
        case .eat:
            // The palm half way up, to scoop with.
            return Hold(at: aim.at, turn: Self.turned(fingers: SIMD3(0.15, -0.35, 0.92), palm: SIMD3(0.7, 0.7, 0.1)), elbow: elbow, deep: 0.02)
        case .pull:
            // From above, with the thumbs toward each other, and up with it as far as it gives.
            let up = Pulling.high + (work.map { Pulling.lifted(at: $0.now) } ?? 0)
            return Hold(at: aim.at + SIMD3(side * Pulling.wide, up, 0), turn: Self.turned(round: SIMD3(-side * 0.8, 0.5, 0.33) * -side, fingers: SIMD3(-side * 0.2, -0.8, 0.55)), elbow: elbow)
        case .plant:
            // Round the root, or with the earth before the palm, or on it.
            let (fingers, palm) = (stage ?? .beside).turned(side)
            return Hold(at: aim.at, turn: Self.turned(fingers: fingers, palm: palm), elbow: elbow, deep: stage == .over || stage == .within ? 0.035 : 0.015)
        case .lay, .clear, .gather:
            // On it from above, and turned in a little.
            return Hold(at: aim.at + SIMD3(side * aim.wide, 0, 0), turn: Self.turned(fingers: SIMD3(-side * 0.25, -0.55, 0.8), palm: SIMD3(-side * 0.6, -0.8, 0)), elbow: elbow, deep: 0.02)
        case .set, .fold:
            let hand = side < 0 ? 0 : 1, now = work?.now ?? 0
            guard case .cage(let n) = place, let lie = aim.lie, case let what = Trapping.ways[hand][n].place else { return Hold(at: aim.at, turn: Self.turned(fingers: SIMD3(0, 0, 1), palm: SIMD3(0, -1, 0)), elbow: elbow) }
            let by = aim.isGoing ? Trapping.seconds - now : now, at = simd_make_float3(lie * SIMD4(Trapping.palm(what, hand, at: by), 1))
            switch what {
            case .step, .heap: return Hold(at: at, turn: Self.turned(fingers: SIMD3(-side * 0.25, -0.5, 0.85), palm: SIMD3(-side * 0.5, -0.85, 0)), elbow: elbow, deep: 0.02)
            // Round it, from above. Their fingers come up with it.
            case .edge: return Hold(at: at, turn: Self.turned(round: SIMD3(1, 0, 0), fingers: SIMD3(0, 0.9 * Trapping.angle(at: by) / TrapKit.open - 0.6, 0.85)), elbow: elbow)
            case .prop: return Hold(at: at, turn: Self.turned(round: SIMD3(0, 1, 0) * -side, fingers: SIMD3(-side * 0.35, 0, 0.9)), elbow: elbow)
            }
        case .putUp, .takeApart, .stow:
            guard case .shelf(let n) = place, let lie = aim.lie else { return Hold(at: aim.at, turn: Self.turned(fingers: SIMD3(0, 0, 1), palm: SIMD3(0, -1, 0)), elbow: elbow) }
            let (palm, grip) = Self.shelf(what, n, side), low = SIMD3(side * 0.7, -0.5, -0.45)
            let at = simd_make_float3(lie * SIMD4(palm, 1))
            switch grip {
            case .above: return Hold(at: at, turn: Self.turned(fingers: SIMD3(-side * 0.25, -0.5, 0.85), palm: SIMD3(-side * 0.5, -0.85, 0)), elbow: low, deep: 0.02)
            case .upright: return Hold(at: at, turn: Self.turned(round: SIMD3(0, 1, 0) * -side, fingers: SIMD3(-side * 0.35, 0, 0.9)), elbow: low)
            case .across(let isLow): return Hold(at: at, turn: Self.turned(round: SIMD3(1, 0, 0), fingers: SIMD3(0, isLow ? -0.45 : 0.45, 0.85)), elbow: low)
            case .ahead: return Hold(at: at, turn: Self.turned(round: SIMD3(0, 0.12, 1) * -side, fingers: SIMD3(-side * 0.45, -0.9, 0)), elbow: low)
            case .hung: return Hold(at: at, turn: Self.turned(fingers: SIMD3(-side * 0.2, 0.5, 0.85), palm: SIMD3(-side * 0.9, -0.3, 0)), elbow: low, deep: 0.02)
            }
        case .lift where aim.log != nil:
            let log = aim.log!
            return hold(arm, on: log, log.place(from: .zero, chest: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))) { $0 }
        case .stick, .stoke, .chop, .dig, .aim, .fetch, .pick, .fish, .make, .roast, .lift, .fall, .bed, .wake:
            // From above, and with the thumb at whichever end of it is more to the front.
            let along = simd_normalize(aim.along ?? SIMD3(0.8, 0, 0.6)), thumb = simd_dot(along, SIMD3(0.5, 0, 0.87)) < 0 ? -along : along
            let over = simd_normalize(simd_cross(thumb, SIMD3(0, 1, 0)))
            return Hold(at: aim.at, turn: Self.turned(round: thumb, fingers: over * 0.45 - SIMD3(0, 0.9, 0)), elbow: elbow)
        }
    }

    /// How a hand is at a rack: on something from above, round a pole that stands up or goes across, round what goes straight ahead, and at what hangs in front of them.
    private enum Grip { case above, upright, across(isLow: Bool), ahead, hung }
    /// Where it is then, as they see it: see `Racking`. Each of them stays on its own side.
    private static func shelf(_ what: Person.Act, _ n: Int, _ side: Float) -> (palm: SIMD3<Float>, grip: Grip) {
        if case .stow(let stowing) = what {
            let supply = Supply.allCases[n]
            return (stowing.palm(for: supply), supply == .wood ? .ahead : supply == .meat ? .hung : .above)
        }
        let step = Racking.steps[n], at = step.palm * SIMD3(step.hand == nil ? -side : 1, 1, 1)
        switch step.what {
        case .foot, .twigs: return (at, .above)
        case .pole(let n): return (at, n < 4 ? .upright : .across(isLow: n != 4))
        }
    }

    // MARK: - What is in them

    /// All of it as it is within the hand.
    private struct Held {
        let node: SCNNode, hand: Int
        /// How it lay there when they took it, and how it lies in the hand.
        let was, turn: simd_quatf
        /// Where in the thing it is taken, where that was, and where it is in the hand.
        let grip, from, to: SIMD3<Float>
        /// How far off the palm that is: a stone lies against it, and they do not reach into it.
        let off: Float
        let size: SIMD3<Float>
        /// How much smaller it is by the time they have put it away: what they carry on their
        /// back does not look like what lies about.
        let least: Float
        var since = 0.0
    }

    /// What is seen in their hand.
    var thing: SCNNode? { held?.node }

    /// That is in their hand from now on, from where it lies.
    func take(_ grasp: Grasp) {
        guard let work else { return }
        hold(grasp.node.geometry, grasp, lying: root.simdWorldTransform.inverse * grasp.node.simdWorldTransform, in: arms[work.what == .stone || work.what == .pull ? 1 : 0])
    }

    private func drop() {
        held?.node.removeFromParentNode()
        (held, isDrawing) = (nil, false)
        if roasted != nil {
            (roasted, left) = (nil, nil)
            harness?.roast = nil
        }
    }

    /// Brings along what is in their hand.
    func carry(_ pose: Figure.Pose, _ seconds: Double) {
        let isSettling = harness?.settle(seconds) == true
        guard isSettling || work != nil || strokes != nil || cast != nil || fisher != nil || tool != nil || log != nil else { return }
        joints = figure.joints(of: pose)
        if let tool = makes, let work {
            let own = work.now < Making.handle ? nil : inHand(tool, work.now)
            (axe, spear, spade, rod) = (tool == .axe ? own : nil, tool == .spear ? own : nil, tool == .spade ? own : nil, tool == .rod ? own : nil)
        }
        hang()
        bring()
        roast()
        if isDrawing, plants != nil {
            isDrawing = false
            let hand = arms[1].hand, lying = simd_float4x4(translation: joints.places[hand] + joints.turns[hand].act(Self.within)) * simd_float4x4(joints.turns[hand])
            harness?.tuber.map { hold($0.shape, Grasp(node: root, at: .zero, along: SIMD3(0, 0, 1), half: $0.half), lying: lying, in: arms[1]) }
        } else if isDrawing, let harness, let load = harness.loads[.bundle], let stick = harness.stick {
            isDrawing = false
            let bone = simd_float4x4(translation: joints.places[chest]) * simd_float4x4(joints.turns[chest])
            hold(stick, Grasp(node: load, at: Harness.top, along: SIMD3(0, -1, 0), half: .zero), lying: bone * load.simdTransform, in: arms[0])
        }
        held?.since += seconds
        place()
    }

    /// What they make goes wherever the right hand does. In the beginning it lies in it as the stick
    /// did, and by the time that it is in front of them as it is held there.
    private func inHand(_ tool: Tool, _ now: Double) -> Chopping.Held {
        let axe = bench(tool, joints, now), hold = hold(arms[0], on: axe, isOver: tool == .spear, elbow: benched(tool, joints), joints)
        return inHand(axe, as: hold, thumb: tool == .spear ? -1 : 1, simd_smoothstep(Float(Making.handle), 0, Float(now)))
    }
    /// - Parameter part: how far it is held as it is there, 0 to 1. At nought it goes along the thumb, as anything does that is off their back.
    private func inHand(_ stick: Chopping.Held, as hold: Hold, thumb: Float, _ part: Float) -> Chopping.Held {
        let hand = arms[0].hand, turned = joints.turns[hand] * hold.turn.inverse, turn = turned * stick.turn
        let along = simd_quatf(from: turn.act(SIMD3(0, 1, 0)), to: joints.turns[hand].act(SIMD3(0, 0, thumb))) * turn
        return Chopping.Held(grip: joints.places[hand] + turned.act(stick.grip - hold.wrist), turn: simd_slerp(along, turn, part), right: stick.right, left: stick.left)
    }

    // MARK: - Roasting

    /// How far they are with it, if that is what they are at.
    private var roasts: Double? { work?.what == .roast ? work?.now : nil }

    /// Where they have the stick by then: across in front of them until the meat is on it, out over the flames, up to the mouth, and upright beside
    /// their head. The hand goes up it on the way to the mouth, or the arm would be too short, and down it again after that.
    private func spit(_ joints: Figure.Joints, _ now: Double) -> Chopping.Held {
        let shoulder = joints.places[arms[0].upper], middle = (shoulder + joints.places[arms[1].upper]) / 2
        let leant = Figure.between(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), joints.turns[chest] * ease.turns[chest].inverse, 0.25)
        let front = Chopping.Held(grip: middle + leant.act(SIMD3(-0.17, -0.25, 0.30)), turn: Chopping.turned(leant.act(SIMD3(0.80, 0.36, 0.48)), leant.act(SIMD3(0.3, 0.2, -0.9))), right: 0.30, left: 0)
        // As far out as the arm can hold it, and the meat where it was said to be. Whoever stands farther off has it a little less far in.
        let fire = aim?.0.at ?? middle + SIMD3(0, -0.4, 1), from = shoulder + SIMD3(0.03, -0.17, 0.33), way = simd_normalize(fire - from), low: Float = 0.13
        let there = from + way * min(max(simd_distance(fire, from) - (Spit.meat - low), -0.12), 0.10)
        let over = Chopping.Held(grip: there, turn: simd_quatf(angle: Roasting.turned(at: now), axis: way) * Chopping.turned(way, SIMD3(-0.35, 0.9, 0)), right: low, left: 0)
        // Its side toward them is at their teeth, or a little way off.
        let mouth = joints.places[head] + joints.turns[head].act(SIMD3(0.044, 0.118, 0)), across = simd_normalize(out(head, joints, SIMD3(0.86, 0.50, 0.06))), off = Roasting.off(at: now), high = Spit.meat - 0.335
        let eats = Chopping.Held(grip: mouth + out(head, joints, SIMD3(0, -0.004 - 0.045 * off, 0.032 + 0.075 * off)) - across * (Spit.meat - high), turn: Chopping.turned(across, out(head, joints, SIMD3(0, 0.05, -1))), right: high, left: 0)
        let beside = Chopping.Held(grip: shoulder + leant.act(SIMD3(-0.17, 0.06, 0.36)), turn: Chopping.turned(leant.act(SIMD3(-0.10, 1, -0.05)), leant.act(SIMD3(0, -0.05, -1))), right: 0.08, left: 0)
        // Whoever walks off from it takes it straight there from wherever they have it, and not by way of their mouth.
        return left == nil ? front.toward(over, Roasting.out(at: now)).toward(eats, Roasting.up(at: now)).toward(beside, Roasting.away(at: now)) : beside
    }
    /// And which way their elbow points then.
    private func spitting(_ joints: Figure.Joints, _ now: Double) -> SIMD3<Float> {
        let front = SIMD3<Float>(-0.8, -0.75, -0.1), over = SIMD3<Float>(-0.55, -0.85, -0.1), eats = SIMD3<Float>(-0.75, -0.65, 0.05)
        return out(chest, joints, simd_mix(simd_mix(front, over, SIMD3(repeating: Roasting.out(at: now))), eats, SIMD3(repeating: Roasting.up(at: now))))
    }
    /// How far up the stick the middle of the meat is, once it is at it.
    private static func up(it now: Double) -> Float { simd_mix(Spit.long + Spit.half.y, Spit.meat, Roasting.along(at: now)) }

    /// How the stick lies in their hand, how far up they have it, and how much of it there is. And the meat, once there is any: how far it is on its
    /// way from their left hand to the stick, how far up that, how brown, and how many bites are out of it.
    private struct Roasted {
        var turn: simd_quatf, right: Float, long: Float, there: Float?, up: Float, brown: Float, eaten: Int

        /// Once they walk off. As much as there is of the stick stays out, and the meat stays as it is: on the stick, or in their hand if it is nearer
        /// to that. Between the two it does not stay for long, because they go apart.
        func toward(_ next: Roasted, _ part: Float) -> Roasted {
            Roasted(turn: simd_slerp(turn, next.turn, part), right: simd_mix(right, next.right, part), long: long,
                    there: there.map { simd_mix($0, $0 < 0.5 ? 0 : 1, min(part * 5, 1)) }, up: simd_mix(up, next.up, part), brown: brown, eaten: eaten)
        }
    }
    /// How it was in the last picture, and when they walked off from it.
    private var roasted: Roasted?, left: Roasted?

    /// The stick goes wherever the right hand does. The meat comes with the left one until it is on it.
    private func roast() {
        guard let harness, let now = roasts, let plan = Self.plan(.roast), now >= plan.from, now < plan.to else { return }
        let held = spit(joints, now), hold = hold(arms[0], on: held, elbow: spitting(joints, now), joints), hand = joints.turns[arms[0].hand], time = Float(now)
        let isBack = simd_smoothstep(Float(Roasting.beside), Float(Roasting.beside) + 0.25, time), isIn = simd_smoothstep(Float(Roasting.beside) + 0.15, Float(plan.to), time)
        var stick = inHand(held, as: hold, thumb: 1, simd_smoothstep(Float(Making.handle), 0, time) * (1 - isBack))
        // It comes out of the bundle as they draw it to the front.
        var it = Roasted(turn: hand.inverse * stick.turn, right: stick.right, long: simd_smoothstep(Float(plan.from) - 0.05, 0, time),
                         there: now < Roasting.taken ? nil : simd_smoothstep(Float(Roasting.point) - 0.2, Float(Roasting.point), time),
                         up: Self.up(it: now), brown: Roasting.brown(at: now), eaten: Roasting.eaten(at: now))
        if let left { it = left.toward(it, handedOver()) }
        (roasted, stick.turn, stick.right) = (it, hand * it.turn, it.right)
        // And it goes back in there. What they still have in their left hand by then is gone sooner.
        let rest = max(it.long * (1 - isIn), 0.02), grown = simd_float4x4(translation: SIMD3(0, stick.right * (1 - rest), 0)) * simd_float4x4(diagonal: SIMD4(1, rest, 1, 1))
        var meat: simd_float4x4?
        if let there = it.there {
            let other = arms[1].hand, own = joints.turns[other] * simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)), middle = joints.places[other] + joints.turns[other].act(SIMD3(Self.palm + 0.03, 0.045, 0))
            let size = max(1 - (left != nil && there < 0.5 ? handedOver() : isIn), 0.02)
            meat = simd_float4x4(translation: simd_mix(middle, stick.at(simd_mix(stick.right, it.up, rest)), SIMD3(repeating: there))) * simd_float4x4(simd_slerp(own, stick.turn, there)) * simd_float4x4(diagonal: SIMD4(size, size, size, 1))
        }
        harness.roast = (stick.lie * grown, meat, it.brown, it.eaten)
    }

    /// The stone comes with the left hand, and goes in where it belongs.
    private func bring() {
        guard let harness, let tool = makes, let work, work.now >= Making.taken, work.now < Making.stone else { return chip.removeFromParentNode() }
        if chip.parent == nil {
            chip.geometry = harness.chip(of: tool)
            root.addChildNode(chip)
        }
        let hand = arms[1].hand, turn = joints.turns[hand] * simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)), middle = joints.places[hand] + joints.turns[hand].act(SIMD3(Self.palm + 0.03, 0.03, 0))
        let there = simd_smoothstep(Float(Making.stone) - 0.2, Float(Making.stone), Float(work.now)), head = Making.measures(of: tool).head, end = self.tool ?? Chopping.Held(grip: middle, turn: turn, right: head, left: 0)
        let turned = simd_slerp(turn, end.turn, there), at = simd_mix(middle, end.at(head), SIMD3(repeating: there))
        chip.simdTransform = simd_float4x4(translation: at - turned.act(SIMD3(0, head, 0))) * simd_float4x4(turned)
    }

    /// Each of their tools is where they have it, and on their back when they do not.
    private func hang() {
        guard let harness else { return }
        if makes == nil {
            if strokes == nil { (axe, spade) = (nil, nil) }
            if cast == nil { spear = nil }
            if fisher == nil { rod = nil }
            // Until it is on their back it is what they have made.
            if strokes == nil, cast == nil && fisher == nil || made == nil { (made, harness.making) = (nil, nil) }
            chip.removeFromParentNode()
        }
        let back = (simd_float4x4(translation: joints.places[chest]) * simd_float4x4(joints.turns[chest])).inverse
        harness.axe.simdTransform = axe.map { back * $0.lie } ?? harness.hung
        // As long as they only reach for it, it is not on them.
        let isHeld = cast?.isReaching != true
        harness.held = spear.flatMap { isHeld ? back * $0.lie * pole : nil }
        harness.wielded = spade.map { back * $0.lie * pole }
        harness.angled = rod.map { back * $0.lie * pole }
    }

    /// As much of its length as there is of it by now, with the hand where it has it.
    private var pole: simd_float4x4 {
        guard let tool = makes, tool != .axe, let now = work?.now, case let (long, right) = Making.pole(of: tool, at: now), long < 1 else { return matrix_identity_float4x4 }
        return simd_float4x4(translation: SIMD3(0, Making.measures(of: tool).right - right, 0)) * simd_float4x4(diagonal: SIMD4(1, long, 1, 1))
    }

    /// - Parameter geometry: `nil` for what is alive. Whoever draws that asks where it is in their hand.
    private func hold(_ geometry: SCNGeometry?, _ grasp: Grasp, lying: simd_float4x4, in arm: Arm) {
        drop()
        let hand = simd_float4x4(translation: joints.places[arm.hand]) * simd_float4x4(joints.turns[arm.hand]), within = hand.inverse * lying
        let columns = [within.columns.0, within.columns.1, within.columns.2].map { SIMD3($0.x, $0.y, $0.z) }, size = SIMD3(simd_length(columns[0]), simd_length(columns[1]), simd_length(columns[2]))
        let was = simd_quatf(simd_float3x3(columns[0] / size.x, columns[1] / size.y, columns[2] / size.z)), at = within * SIMD4(grasp.at, 1)
        var turn = was, off: Float = 0, least: Float = 0.55
        if let along = grasp.along {
            // Along the hand, whichever way round is nearer.
            let way = simd_normalize(was.act(along * size)), long = 2 * simd_length(along * grasp.half * size)
            turn = simd_quatf(from: way, to: SIMD3(0, 0, way.z < 0 ? -1 : 1)) * was
            least = min(2 * PackKit.half / max(long, 0.01), 1)
        } else {
            let sides = columns.map(\.y), half = grasp.half
            off = simd_length(SIMD3(sides[0] * half.x, sides[1] * half.y, sides[2] * half.z))
        }
        let node = SCNNode(geometry: geometry)
        root.addChildNode(node)
        held = Held(node: node, hand: arm.hand, was: was, turn: turn, grip: grasp.at, from: SIMD3(at.x, at.y, at.z),
                    to: SIMD3(Self.palm, grasp.along == nil ? 0.012 : 0.035, 0), off: off, size: size, least: least)
        place()
    }

    private func place() {
        guard let held, let (what, now) = work, let plan = Self.plan(what) else { return }
        let settled = simd_smoothstep(0, 0.15, Float(held.since)), turn = simd_slerp(held.was, held.turn, settled)
        let small = simd_mix(1, held.least, simd_smoothstep(Float(plan.last.from), Float(plan.last.to), Float(now))), size = held.size * small
        let at = simd_mix(held.from, held.to + SIMD3(0, held.off * small, 0), SIMD3(repeating: settled)) - turn.act(size * held.grip)
        var within = simd_float4x4(turn)
        within.columns.0 *= size.x
        within.columns.1 *= size.y
        within.columns.2 *= size.z
        within.columns.3 = SIMD4(at, 1)
        held.node.simdTransform = simd_float4x4(translation: joints.places[held.hand]) * simd_float4x4(joints.turns[held.hand]) * within
    }
}

/// Something that can be in a hand, as it lies there, and how it is taken.
struct Grasp {
    let node: SCNNode
    /// In its own space: where a hand takes it, which way it goes if it is long, and how far out
    /// it is from there each way.
    let at: SIMD3<Float>, along: SIMD3<Float>?, half: SIMD3<Float>

    /// The same, for somebody whose own space that node is.
    func aim(for body: SCNNode) -> Hands.Aim {
        let lying = body.simdWorldTransform.inverse * node.simdWorldTransform, middle = lying * SIMD4(at, 1)
        func turned(_ way: SIMD3<Float>) -> SIMD3<Float> { let to = lying * SIMD4(way, 0); return SIMD3(to.x, to.y, to.z) }
        let sides = [SIMD3(half.x, 0, 0), SIMD3(0, half.y, 0), SIMD3(0, 0, half.z)].map { turned($0).x }
        return Hands.Aim(at: SIMD3(middle.x, middle.y, middle.z), along: along.map(turned), wide: sides.map { $0 * $0 }.reduce(0, +).squareRoot())
    }
}
