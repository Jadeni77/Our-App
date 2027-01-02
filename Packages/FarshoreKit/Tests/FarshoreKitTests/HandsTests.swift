import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody with sticks and stones on their back, and what is there for their hands, picture by
/// picture. All of it is in their own space: +z is in front of them, and +x is their left.
@MainActor final class Handy {
    static let frame = 1.0 / 60
    /// How far off a stick or a stone is from where they get down for it.
    static let usual = Float(PlayerNode.arm) + 0.15
    /// Once for all of them: it is a hundred megabytes of pictures.
    static let island = Props(terrain: Ground.flat(), in: .module)

    /// What there is to see in one picture.
    struct Look {
        /// Since their hands were at it.
        var time: Double
        let joints: Figure.Joints
        /// The middle of the right palm and of the left one, and where the middle fingers end.
        let palms: [SIMD3<Float>], tips: [SIMD3<Float>]
        /// How what they have in their hand lies there, and the corners of it.
        let lie: simd_float4x4?, thing: [SIMD3<Float>]
        /// How their axe lies there, on their back or in their hands, their spear, their spade and their rod.
        let axe: simd_float4x4, spear: simd_float4x4, spade: simd_float4x4, rod: simd_float4x4
        let heard: Person.Sounds
        var middle: SIMD3<Float> { thing.reduce(.zero, +) / Float(max(thing.count, 1)) }
    }

    let person: Person, harness: Harness
    private let figure: Figure, bones: [SCNNode]
    /// How far the ground rises in front of them, per metre.
    var slope: Float = 0
    private(set) var looks: [Look] = []

    init(_ who: Person.Who, tools: Set<Tool> = [.axe]) throws {
        let island = try #require(Self.island)
        person = try #require(Person(who, in: .module))
        harness = try #require(Harness(island, on: person, in: .module))
        harness.show(Stock(wood: 3, stone: 2), tools: tools)
        person.harness = harness
        (figure, bones) = (person.figure, person.bones)
        stand()
    }

    /// On their feet, and nothing in their hands.
    func stand() {
        person.getUp()
        for _ in 0..<15 { step() }
        looks = []
    }

    /// Asked for in every picture, and there are hundreds of them: each is looked for once.
    func bone(_ name: String) -> Int {
        if let i = found[name] { return i }
        let i = figure.bone(name)!
        found[name] = i
        return i
    }
    private var found: [String: Int] = [:]

    func step(to grasp: Grasp? = nil, aim: Hands.Aim? = nil, at speed: Double = 0) {
        let heard = person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0, aim: aim ?? grasp?.aim(for: person.node)) { [slope] in $0.y * slope }
        if heard.isAtIt, let grasp { person.hands?.take(grasp) }
        // As SceneKit has it, only sooner than it would say.
        var joints: Figure.Joints = ([], [])
        for (bone, node) in zip(figure.bones, bones) {
            let above = bone.parent < 0 ? (turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), at: SIMD3<Float>.zero) : (turn: joints.turns[bone.parent], at: joints.places[bone.parent])
            joints.places.append(above.at + above.turn.act(node.simdPosition))
            joints.turns.append(above.turn * node.simdOrientation)
        }
        func at(_ name: String, _ spot: SIMD3<Float>) -> SIMD3<Float> { let bone = bone(name); return joints.places[bone] + joints.turns[bone].act(spot) }
        let thing = person.hands?.thing
        var corners: [SIMD3<Float>] = []
        if let thing {
            let (low, high) = thing.boundingBox, lie = thing.simdWorldTransform
            for i in 0..<8 {
                let corner = SIMD4<Float>(i & 1 == 0 ? low.x : high.x, i & 2 == 0 ? low.y : high.y, i & 4 == 0 ? low.z : high.z, 1), there = lie * corner
                corners.append(SIMD3(there.x, there.y, there.z))
            }
        }
        let time = heard.isAtIt ? 0 : (looks.last?.time ?? -100) + Self.frame
        looks.append(Look(time: time, joints: joints, palms: ["R Hand", "L Hand"].map { at($0, SIMD3(0.095, 0.035, 0)) },
                          tips: ["R Finger22", "L Finger22"].map { at($0, SIMD3(0.025, 0, 0)) }, lie: thing?.simdWorldTransform, thing: corners, axe: harness.axe.simdWorldTransform,
                          spear: harness.spear.simdWorldTransform, spade: harness.spade.simdWorldTransform, rod: harness.rod.simdWorldTransform, heard: heard))
    }

    /// From standing down for it, and up again.
    /// - Parameter asRecorded: with nothing there for their hands to go to.
    /// - Returns: every picture of that, the ones before their hands were at it as well.
    func go(_ act: Person.Act, _ away: Float = usual, turned: Float = 0.7, seconds: Double = 2.9, asRecorded: Bool = false) throws -> [Look] {
        stand()
        person.perform(act)
        let (grasp, aim) = asRecorded ? (nil, nil) : there(for: act, away, turned: turned)
        for _ in 0..<Int(seconds / Self.frame) {
            let isTaken = looks.contains { $0.time >= 0 }
            step(to: isTaken ? nil : grasp, aim: isTaken ? nil : aim)
        }
        let first = try #require(looks.firstIndex { $0.heard.isAtIt })
        return looks.indices.map { i in
            var look = looks[i]
            look.time = Double(i - first) * Self.frame
            return look
        }
    }

    /// What there is for that, that far in front of them: a stick or a stone that lies there turned
    /// by so much, the water of a spring, a fire that burns, or the stones round one.
    func there(for act: Person.Act, _ away: Float = usual, turned: Float = 0.7) -> (grasp: Grasp?, aim: Hands.Aim?) {
        let ground = away * slope
        switch act {
        case .stick, .stone:
            let isStick = act == .stick, size = isStick ? SIMD3<Float>(0.05, 0.05, 1.2) : Self.stone
            let node = SCNNode(geometry: SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0))
            node.simdPosition = Self.spot(for: act, away, ground)
            node.simdOrientation = simd_quatf(angle: turned, axis: SIMD3(0, 1, 0))
            return (Grasp(node: node, at: .zero, along: isStick ? SIMD3(0, 0, 1) : nil, half: size / 2), nil)
        case .eat: return (nil, Hands.Aim(at: Self.spot(for: act, away, ground)))
        case .lay, .clear, .gather: return (nil, Hands.Aim(at: Self.spot(for: act, away, ground), wide: Self.apart))
        case .putUp, .takeApart, .stow: return (nil, Hands.Aim(at: SIMD3(0, 0, Self.rack.columns.3.z), lie: Self.rack))
        case .set, .fold: return (nil, Hands.Aim(at: SIMD3(0, 0, Self.trap.columns.3.z), lie: Self.trap, isGoing: act == .fold))
        default: return (nil, Hands.Aim(at: Self.spot(for: act, away, ground), along: SIMD3(0, -0.25, 1)))
        }
    }
    static let stone = SIMD3<Float>(0.25, 0.17, 0.37), apart: Float = 0.15
    /// How a rack stands there that they are at, as they see it: see `Racking`. Its right is theirs, and it faces them.
    static let rack = simd_float4x4(translation: SIMD3(0, 0, Float(Rack.front))) * simd_float4x4(simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0)))
    /// And a trap that they kneel before.
    static let trap = simd_float4x4(translation: SIMD3(0, 0, Float(Trap.front))) * simd_float4x4(simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0)))
    static func spot(for act: Person.Act, _ away: Float, _ ground: Float) -> SIMD3<Float> {
        switch act {
        case .stick: SIMD3(0.03, 0.03 + ground, away)
        case .stone: SIMD3(0, 0.06 + ground, away)
        case .eat: SIMD3(0, 0.05 + ground, away)
        case .lay, .clear, .gather: SIMD3(0, 0.15 + ground, away)
        case .pull: SIMD3(0, 0.02 + ground, away)
        case .plant: SIMD3(0, ground, away)
        default: SIMD3(0, 0.34 + ground, away)
        }
    }
}

/// What there is of somebody that something long could go through: skin and clothes, as the bone has them that they go with the most. But for the right
/// forearm and the hand on it: those are about it anyway.
@MainActor struct Flesh {
    private var parts: [(name: String, bone: Int, points: [SIMD3<Float>])] = []

    init(_ somebody: Handy) {
        let figure = somebody.person.figure
        for name in ["Head", "Neck", "Spine2", "Spine1", "Spine", "Pelvis", "L Clavicle", "R Clavicle", "L UpperArm", "L Forearm", "R UpperArm", "R Thigh", "L Thigh"] {
            let bone = somebody.bone(name), own = figure.points.indices.filter { i in (0..<4).contains { figure.holds[i][$0] == UInt16(bone) && figure.weights[i][$0] > 0.55 } }
            parts.append((name, bone, stride(from: 0, to: own.count, by: 4).map { simd_make_float3(figure.unposed[bone] * SIMD4(figure.points[own[$0]], 1)) }))
        }
    }

    /// How near something comes to it in that picture that goes from there to there, and to what of it.
    func apart(_ look: Handy.Look, _ low: SIMD3<Float>, _ high: SIMD3<Float>) -> (off: Float, name: String) {
        var near = (off: Float.infinity, name: "")
        for (name, bone, points) in parts {
            let back = look.joints.turns[bone].inverse, a = back.act(low - look.joints.places[bone]), b = back.act(high - look.joints.places[bone])
            for point in points {
                let off = distance(point, a, b)
                if off < near.off { near = (off, name) }
            }
        }
        return near
    }
}

/// How far a spot is from the line between two others.
func distance(_ spot: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    let way = b - a, part = min(max(simd_dot(spot - a, way) / simd_length_squared(way), 0), 1)
    return simd_distance(spot, a + way * part)
}

private extension simd_float4x4 {
    /// Which way its sides go, each as long as it is, and where it is.
    var sides: [SIMD3<Float>] { [columns.0, columns.1, columns.2].map { SIMD3($0.x, $0.y, $0.z) } }
    var at: SIMD3<Float> { SIMD3(columns.3.x, columns.3.y, columns.3.z) }
}

/// What their hands do with what is there: down to it, and with it to where it belongs.
@MainActor
struct HandsTests {
    private static let everything: [Person.Act] = [.stick, .stone, .eat, .stoke, .lay, .clear, .gather, .pull, .plant]
    /// And an axe, a spear and a spade, for which there is nothing there but what they have on their back: see `MakingTests`.
    private static let making: [Person.Act] = Tool.allCases.map { .make($0) }
    private static let all = everything + making
    /// From when they are asked for it until they stand again as if nothing had been.
    private static func whole(_ act: Person.Act) -> Double { (act == .pull ? Pulling.seconds : Person.busy(act)) + 3.1 }
    /// What they are at for a while, with both hands, and leave where it is.
    private nonisolated static let slow: [Person.Act] = [.lay, .clear, .gather]

    // MARK: - Down to it

    /// **A hand is where the thing is at the moment that it is taken**, near their feet or as far
    /// off as they get down for it, on the flat and on a slope. A stone is taken from both sides,
    /// and a fire is laid with both hands.
    @Test(arguments: Person.Who.allCases) func theirHandsAreAtItWhenItIsTaken(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        // A root that they plant is in the left one: see `PlantingTests`.
        for act in Self.everything where act != .plant {
            for (away, slope) in [(0.45, 0), (Handy.usual, 0), (0.9, 0), (Handy.usual, 0.35), (Handy.usual, -0.35)] as [(Float, Float)] {
                somebody.slope = slope
                let there = try #require(somebody.go(act, away).first { $0.time == 0 }), spot = Handy.spot(for: act, away, away * slope) + (act == .pull ? SIMD3(-Pulling.wide, Pulling.high, 0) : .zero)
                if Self.slow.contains(act) {
                    for (palm, side) in [(0, -1), (1, 1)] as [(Int, Float)] {
                        let off = there.palms[palm] - spot - SIMD3(side * Handy.apart, 0, 0)
                        #expect(simd_length(off) < 0.04, "\(act): palm \(palm) is \(off) off it, \(away) m away, rising \(slope)")
                    }
                    continue
                }
                guard act == .stone else {
                    #expect(simd_distance(there.palms[0], spot) < 0.03, "\(act): \(there.palms[0] - spot) off it, \(away) m away, rising \(slope)")
                    continue
                }
                let sides = simd_float3x3(simd_quatf(angle: 0.7, axis: SIMD3(0, 1, 0))), half = Handy.stone / 2
                let wide = simd_length(SIMD2(sides.columns.0.x * half.x, sides.columns.2.x * half.z))
                for (palm, side) in [(0, -1), (1, 1)] as [(Int, Float)] {
                    let off = there.palms[palm] - spot - SIMD3(side * wide, 0, 0)
                    // Right at their feet one of them gets it from a little higher up.
                    #expect(simd_length(off) < (away < Handy.usual ? 0.075 : 0.05), "\(act): palm \(palm) is \(off) off it, \(away) m away, rising \(slope)")
                }
            }
        }
    }

    /// **What is right at their feet they take from in front of them.** People walk onto things. With
    /// their hands where it lay, under them or behind them, they bent over backwards.
    @Test(arguments: Person.Who.allCases) func nobodyBendsOverBackwards(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for act in Self.everything {
            for away in [-0.9, -0.2, 0, 0.1] as [Float] {
                let there = try #require(somebody.go(act, away).first { $0.time == 0 })
                let over = there.joints.places[somebody.bone("Neck")].z - there.joints.places[somebody.bone("Pelvis")].z
                #expect(over > 0, "\(act), \(away) m away: they lean back by \(-over) m")
                #expect(there.palms[0].z > 0.1, "\(act), \(away) m away: their hand is \(there.palms[0].z) m in front of them")
            }
        }
    }

    /// **And they are at it when they are done with it.** That is when the stones of a fire are
    /// gone from the ground, and what they had left behind. In between they go back and forth.
    @Test(arguments: Person.Who.allCases) func theirHandsAreStillAtItInTheEnd(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for act in Self.slow {
            somebody.stand()
            somebody.person.perform(act)
            let aim = somebody.there(for: act).aim, spot = Handy.spot(for: act, Handy.usual, 0)
            var off: [Float] = []
            repeat {
                somebody.step(aim: aim)
                if somebody.looks.last!.time >= 0 { off.append(simd_distance(somebody.looks.last!.palms[0], spot - SIMD3(Handy.apart, 0, 0))) }
            } while somebody.person.hands?.isAtWork == true && somebody.looks.count < 300
            let palms = somebody.looks.last!.palms
            for (palm, side) in [(0, -1), (1, 1)] as [(Int, Float)] {
                #expect(simd_distance(palms[palm], spot + SIMD3(side * Handy.apart, 0, 0)) < 0.05, "\(act): \(palms)")
            }
            #expect(act == .gather || off.max()! > 0.15, "they never moved: \(off.max()!)")
        }
    }

    // MARK: - A fire

    /// **Now the one hand and now the other**, and each of them is where `Laying` says that something
    /// leaves it, or gets to it, and holds still there. A fire is taken apart the other way round.
    @Test(arguments: Person.Who.allCases, [Person.Act.lay, .clear]) func oneHandAfterTheOther(who: Person.Who, act: Person.Act) throws {
        let looks = try Handy(who).go(act, seconds: 4.4)
        for (i, beat) in (Laying.stones + Laying.wood).enumerated() where i > 0 {
            let at = act == .lay ? beat : Laying.seconds - beat, now = try #require(looks.firstIndex { $0.time > at - 1e-3 }), side = SIMD3<Float>(i % 2 == 0 ? -1 : 1, 1, 1)
            func speed(_ hand: Int) -> Float { simd_distance(looks[now + 1].palms[hand], looks[now - 1].palms[hand]) / Float(2 * Handy.frame) }
            let off = simd_distance(looks[now].palms[i % 2], Handy.spot(for: act, Handy.usual, 0) + (SIMD3(Handy.apart, 0, 0) + Laying.reach(i)) * side)
            #expect(off < 0.05 && speed(i % 2) < 0.2, "\(i): the hand is \(off) m off it after \(at) s, and goes \(speed(i % 2)) m/s")
            // The first and the last time both of them are there.
            #expect(i == 1 || speed(1 - i % 2) > 0.5, "\(i): the other goes \(speed(1 - i % 2)) m/s after \(at) s")
        }
    }

    /// Each time a little farther round the ring, as far as they can reach, and then in to where the
    /// wood goes. In between a hand comes up, but not all the way to their knees.
    @Test(arguments: Person.Who.allCases) func theyLayTheStonesRoundIt(who: Person.Who) throws {
        let looks = try Handy(who).go(.lay, seconds: 4.4)
        func palm(_ beat: Int) throws -> SIMD3<Float> { try #require(looks.first { $0.time > (Laying.stones + Laying.wood)[beat] - 1e-3 }).palms[beat % 2] }
        for beat in 0..<4 {
            let side: Float = beat % 2 == 0 ? -1 : 1, on = try palm(beat + 2) - palm(beat)
            #expect(on.x * side > 0.04 && on.z > 0.08, "from \(beat) to \(beat + 2) their hand goes on by \(on)")
        }
        for beat in 6..<10 {
            let there = try palm(beat), first = try palm(beat % 2)
            #expect(abs(there.x) < abs(first.x) && there.z > first.z + 0.2 && there.y > first.y + 0.05, "\(there) with wood, and \(first) with the first stone")
        }
        for beat in 0..<8 {
            let from = (Laying.stones + Laying.wood)[beat], to = (Laying.stones + Laying.wood)[beat + 2], up = looks.filter { $0.time > from && $0.time < to }.map { $0.palms[beat % 2].y }.max()!
            let low = try max(palm(beat).y, palm(beat + 2).y)
            #expect((0.08...0.35).contains(up - low), "\(up - low) m up between \(beat) and \(beat + 2)")
        }
    }

    /// **It is their hands that go up and down, and not they.** Whoever lays a fire stays bent over it,
    /// and sways with it. Nothing about them ever starts or stops from one picture to the next.
    @Test(arguments: Person.Who.allCases, [Person.Act.lay, .clear]) func theyStayBentOverIt(who: Person.Who, act: Person.Act) throws {
        let somebody = try Handy(who), looks = try somebody.go(act, seconds: 4.4).filter { $0.time >= 0 && $0.time <= Laying.seconds }
        for bone in ["Head", "Pelvis"] {
            let at = looks.map { $0.joints.places[somebody.bone(bone)] }, up = at.map(\.y)
            #expect(up.max()! - up.min()! < 0.16, "\(bone): from \(up.min()!) to \(up.max()!) m")
            let speeds = zip(at, at.dropFirst()).map { ($1 - $0) / Float(Handy.frame) }
            #expect(speeds.map { simd_length($0) }.max()! < 0.7, "\(bone): at up to \(speeds.map { simd_length($0) }.max()!) m/s")
            let jolts = zip(speeds, speeds.dropFirst()).map { simd_distance($0, $1) }, worst = jolts.indices.max { jolts[$0] < jolts[$1] }!
            #expect(jolts[worst] < 0.135, "\(bone): \(jolts[worst]) m/s faster or slower all at once, after \(looks[worst].time) s")
        }
    }

    /// They say how far they have got with it: not at all before they are at it, and all of it in
    /// the picture in which they are done.
    @Test(arguments: slow) func theySayHowFarTheyHaveGot(with act: Person.Act) throws {
        let somebody = try Handy(.woman), aim = somebody.there(for: act).aim
        somebody.person.perform(act)
        var done: [Double?] = []
        repeat {
            somebody.step(aim: aim)
            done.append(somebody.person.hands?.done)
        } while somebody.person.hands?.isAtWork == true && done.count < 400
        let first = try #require(done.firstIndex { $0 != nil }), at = somebody.looks.firstIndex { $0.heard.isAtIt }, there = done[first...].compactMap { $0 }
        #expect(first == at && there.count == done.count - first && there[0] < 0.03 && there.last == 1, "\(there)")
        let more = zip(there, there.dropFirst()).filter { $1 < 1 }.map { $1 - $0 }, each = Handy.frame / Person.busy(act)
        #expect(more.allSatisfy { abs($0 - each) < 1e-6 }, "\(there)")
    }

    /// **They lean over as far as it takes, and no farther**: with an arm that is all but straight.
    /// On a slope their hips come down to where the lower foot can reach, and that much less is
    /// left for their back to do.
    @Test(arguments: Person.Who.allCases) func theyLeanOverNoFartherThanItTakes(_ who: Person.Who) throws {
        let somebody = try Handy(who), arm = ["R UpperArm", "R Forearm", "R Hand"].map(somebody.bone)
        for slope in [0, 0.35, -0.35] as [Float] {
            somebody.slope = slope
            let at = try #require(somebody.go(.stick).first { $0.time == 0 }).joints.places
            let long = simd_distance(at[arm[0]], at[arm[1]]) + simd_distance(at[arm[1]], at[arm[2]]), straight = simd_distance(at[arm[0]], at[arm[2]]) / long
            #expect(straight > 0.9, "rising \(slope): \(straight)")
        }
    }

    /// They say so once, and not once with their hands and once more with their knees. Those get
    /// there at the same time, and which of them is a picture later is up to how long pictures are.
    @Test func theySayOnceThatTheyAreThere() throws {
        let person = try #require(Person(.woman, in: .module))
        for pictures in 20...60 {
            person.getUp()
            person.perform(.stick)
            let times = (0..<pictures * 2).filter { _ in person.live(travelled: 0, seconds: 0.85 / Double(pictures), gaze: 0) { _ in 0 }.isAtIt }.count
            #expect(times == 1, "\(times) times, at \(pictures) pictures on the way down")
        }
    }

    /// Off again, nobody's hands go on laying a fire that is behind them.
    @Test(arguments: Person.Who.allCases) func whoWalksOffLeavesItAlone(_ who: Person.Who) throws {
        for act in Self.slow {
            let somebody = try Handy(who), plain = try Handy(who)
            for (one, aim) in [(somebody, somebody.there(for: act).aim), (plain, nil)] {
                one.person.perform(act)
                for _ in 0..<66 { one.step(aim: aim) }
                one.person.leave()
                #expect(one.person.hands?.isAtWork == false)
                for _ in 0..<40 { one.step(at: 2.8) }
            }
            let apart = zip(somebody.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
            #expect(apart < 0.01, "\(act): \(apart) m from how anybody walks")
        }
    }

    /// Round a stick, whichever way it lies: with the thumb along it.
    @Test(arguments: Person.Who.allCases) func theyCloseTheirHandRoundAStick(_ who: Person.Who) throws {
        let somebody = try Handy(who), hand = somebody.bone("R Hand")
        for angle in stride(from: Float(0), to: .pi, by: 0.5) {
            let looks = try somebody.go(.stick, turned: angle, seconds: 1.3), there = try #require(looks.first { $0.time >= 0.05 })
            let thumb = there.joints.turns[hand].act(SIMD3(0, 0, 1)), along = SIMD3(sin(angle), 0, cos(angle))
            #expect(abs(simd_dot(thumb, along)) > 0.97, "\(thumb) for one that lies along \(along)")
            // From the end of the middle finger to the palm, on the way there and with the stick in it.
            func open(_ look: Handy.Look) -> Float { simd_distance(look.tips[0], look.palms[0]) }
            let before = open(try #require(looks.first { $0.time >= -0.1 })), after = open(try #require(looks.first { $0.time >= 0.12 }))
            #expect(after < before * 0.7, "\(before) m before, \(after) m after")
        }
    }

    /// **They go round themselves and not through.** Going down, her hands went through her
    /// thighs; the stone came up through his leg, and then his hand went through his hip.
    @Test(arguments: Person.Who.allCases) func nothingGoesThroughThem(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        // From the middle of a bone to the skin, less what a hand may press it in.
        let limbs: [(from: String, to: String, thick: Float)] = [("R Thigh", "R Calf", 0.07), ("L Thigh", "L Calf", 0.07), ("R Calf", "R Foot", 0.05), ("L Calf", "L Foot", 0.05), ("Pelvis", "Neck", 0.10)]
        for act in Self.all {
            var closest = (off: Float.infinity, what: "")
            let last = act == .stoke ? 0.4 : ([.lay, .clear, .pull, .plant] + Self.making).contains(act) ? Person.busy(act) + 0.8 : 0.9
            for look in try somebody.go(act, Handy.usual + (act == .eat ? 0.07 : 0), seconds: Self.whole(act)) where look.time > -0.4 && look.time < last {
                for limb in limbs {
                    let a = look.joints.places[somebody.bone(limb.from)], b = look.joints.places[somebody.bone(limb.to)]
                    func see(_ spot: SIMD3<Float>, _ thick: Float, _ what: String) {
                        let off = distance(spot, a, b) - thick
                        if off < closest.off { closest = (off, "\(act): the \(what) is \(-off) m into the \(limb.from) after \(look.time) s") }
                    }
                    for hand in ([.stone, .pull, .plant] + Self.making + Self.slow).contains(act) ? ["R Hand", "L Hand"] : ["R Hand"] {
                        see(look.joints.places[somebody.bone(hand)] + look.joints.turns[somebody.bone(hand)].act(SIMD3(0.07, 0, 0)), limb.thick, hand)
                    }
                    // The middle of a stone, and that is a hand's breadth inside it.
                    if act == .stone, look.lie != nil { see(look.middle, limb.thick + 0.05, "stone") }
                }
            }
            #expect(closest.off > 0, "\(closest.what)")
        }
    }

    // MARK: - What is in them

    /// **What they hold stays where they hold it**, and does not swim about in the hand or beside
    /// it: in the right one a stick, and against the left one a stone.
    @Test(arguments: Person.Who.allCases) func whatTheyHoldStaysInTheirHand(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for act in [Person.Act.stick, .stone] {
            let looks = try somebody.go(act).filter { $0.lie != nil && $0.time > 0.2 }, hand = somebody.bone(act == .stick ? "R Hand" : "L Hand")
            #expect(looks.count > 20, "or there is nothing in it")
            var most: (off: Float, turned: Float) = (0, 0)
            for look in looks {
                let turn = look.joints.turns[hand], palm = look.joints.places[hand] + turn.act(SIMD3(0.095, act == .stick ? 0.035 : 0.012, 0)), lie = look.lie!
                // Where the palm is within it, as long as it is by now.
                let off = palm - lie.at, sides = lie.sides, within = SIMD3(simd_dot(off, simd_normalize(sides[0])), simd_dot(off, simd_normalize(sides[1])), simd_dot(off, simd_normalize(sides[2])))
                let half = act == .stick ? .zero : Handy.stone / 2 * SIMD3(simd_length(sides[0]), simd_length(sides[1]), simd_length(sides[2]))
                most.off = max(most.off, simd_length(simd_max(simd_abs(within) - half, .zero)))
                if act == .stick { most.turned = max(most.turned, 1 - abs(simd_dot(simd_normalize(sides[2]), turn.act(SIMD3(0, 0, 1))))) }
            }
            #expect(most.off < (act == .stick ? 0.01 : 0.05) && most.turned < 0.01, "\(act): \(most)")
        }
    }

    /// Both hands bring a stone up in front of them, and only then does the left one take it.
    @Test(arguments: Person.Who.allCases) func aStoneComesUpBetweenTheirHands(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.stone), chest = somebody.bone("Spine2")
        let was = try #require(looks.first { $0.time >= 0.1 }), up = try #require(looks.first { $0.time >= 0.47 })
        func apart(_ look: Handy.Look) -> Float { simd_distance(look.palms[0], look.palms[1]) }
        let wider = looks.filter { $0.time >= 0.1 && $0.time < 0.5 }.map { abs(apart($0) - apart(was)) }.max()!
        #expect(wider < 0.06, "\(wider) m")
        let from = up.middle - up.joints.places[chest]
        #expect(from.z > 0.2 && abs(from.x) < 0.1 && from.y > -0.2 && from.y < 0.3, "\(from) from their chest")
        #expect(simd_distance(up.thing[0], up.thing[7]) > 0.95 * simd_distance(was.thing[0], was.thing[7]), "and it is as big as it was")
    }

    /// Down there and up to the mouth, with the fingertips. And there for a moment, or nobody
    /// would see it.
    @Test(arguments: Person.Who.allCases) func whatTheyEatGetsToTheirMouth(_ who: Person.Who) throws {
        let somebody = try Handy(who), head = somebody.bone("Head")
        let far = try somebody.go(.eat, Handy.usual + 0.07).filter { $0.time > 0.55 && $0.time < 0.76 }.map { simd_distance($0.tips[0], $0.joints.places[head] + $0.joints.turns[head].act(SIMD3(0.044, 0.118, 0))) }
        #expect(far.count > 10 && far.max()! < 0.07, "\(far.max()!) m from it")
    }

    // MARK: - Where it belongs

    /// **A stick is with the others when it is out of their hand**: over the shoulder and down
    /// their back, the way those lie, and no longer than they are. One picture later it is one of
    /// them, and nobody should see it jump.
    @Test(arguments: Person.Who.allCases) func aStickEndsUpInTheBundle(_ who: Person.Who) throws {
        let somebody = try Handy(who), bundle = try #require(somebody.harness.loads[.bundle])
        for angle in [0.2, 1.2, 2.4] as [Float] {
            somebody.stand()
            somebody.person.perform(.stick)
            let grasp = somebody.there(for: .stick, turned: angle).grasp
            var last: (stick: simd_float4x4, bundle: simd_float4x4)?
            for _ in 0..<120 {
                somebody.step(to: somebody.looks.contains { $0.time >= 0 } ? nil : grasp)
                if let lie = somebody.looks.last!.lie { last = (lie, bundle.simdWorldTransform) } else if last != nil { break }
            }
            let end = try #require(last), way = end.stick.sides[2], along = simd_normalize(end.bundle.sides[1]), middle = end.bundle.at
            let off = distance(end.stick.at, middle - along * PackKit.half, middle + along * PackKit.half), long = simd_length(way) * 1.2
            #expect(off < 0.12 && abs(simd_dot(simd_normalize(way), along)) > 0.94, "\(off) m off, \(way) and the bundle \(along)")
            #expect(abs(long - 2 * PackKit.half) < 0.1, "\(long) m long")
        }
    }

    /// **A stick for a fire comes off their back.** In the first picture it is where the bundle
    /// is, and there it is taken away in the same picture. The fire has it in the picture in which
    /// they are there, so in that one it is out of their hand.
    @Test(arguments: Person.Who.allCases) func aStickForAFireComesOutOfTheBundle(_ who: Person.Who) throws {
        let somebody = try Handy(who), bundle = try #require(somebody.harness.loads[.bundle]), looks: [Handy.Look]
        var off = Float.infinity
        somebody.person.perform(.stoke)
        for _ in 0..<90 {
            somebody.step(aim: somebody.there(for: .stoke).aim)
            let look = somebody.looks.last!
            if look.heard.hasDrawn, let lie = look.lie { off = zip(lie.sides + [lie.at], bundle.simdWorldTransform.sides + [bundle.simdWorldTransform.at]).map { simd_distance($0, $1) }.max()! }
        }
        looks = somebody.looks
        #expect(off < 0.01, "\(off)")
        #expect(looks.filter(\.heard.hasDrawn).count == 1 && looks.first { $0.lie != nil }?.heard.hasDrawn == true)
        let last = try #require(looks.lastIndex { $0.lie != nil }), there = try #require(looks.firstIndex { $0.heard.isAtIt })
        #expect(last == there - 1, "\(last - there) pictures after they got there")
        #expect(simd_distance(looks[last].palms[0], Handy.spot(for: .stoke, Handy.usual, 0)) < 0.03)
    }

    // MARK: - The rest of them

    /// **Where a hand goes its shoulder goes along.** Only their arm moved as they took something off their back, and all the rest of them stood there
    /// like a post: whoever reaches behind their hip turns to there, and over their shoulder they lean to the other side, on their way down to a fire as well.
    @Test(arguments: Person.Who.allCases) func theirShouldersGoWithTheirHands(_ who: Person.Who) throws {
        for act in [Person.Act.dig, .chop, .stoke] {
            let somebody = try Handy(who), chest = somebody.bone("Spine2"), there = somebody.there(for: act)
            somebody.step()
            let stood = try #require(somebody.looks.last).joints.turns[chest].inverse
            somebody.person.perform(act)
            var round: Float = 0, over: Float = 0
            for _ in 0..<50 {
                somebody.step(to: there.grasp, aim: there.aim)
                let turn = try #require(somebody.looks.last).joints.turns[chest] * stood, ahead = turn.act(SIMD3(0, 0, 1))
                // Over to the left is with the left shoulder lower than the right one, and that is so for whoever bends down as well.
                (round, over) = (min(round, atan2(ahead.x, ahead.z)), max(over, -turn.act(SIMD3(1, 0, 0)).y))
            }
            #expect(act == .dig ? round < -0.12 : over > (act == .chop ? 0.06 : 0.04), "\(who), \(act): \(-round) to the right, and \(over) over to the left")
        }
    }

    /// **They bend at the hips for what is on the ground, and not in the middle of their back,** and the knee that is down stays on the ground. They were folded up like a
    /// pocket knife, with a knee in the earth.
    @Test(arguments: Person.Who.allCases, [0.6, 0.7, 0.8] as [Float]) func theyBendAtTheHips(_ who: Person.Who, away: Float) throws {
        let somebody = try Handy(who), (chest, pelvis) = (somebody.bone("Spine2"), somebody.bone("Pelvis")), knees = ["L Calf", "R Calf"].map { somebody.bone($0) }
        /// How far their back is bent, all of it, and how low the lower knee is.
        func held(_ look: Handy.Look) -> (bent: Float, knee: Float) {
            let turned = look.joints.turns[chest] * look.joints.turns[pelvis].inverse
            return (2 * acos(min(abs(turned.real), 1)), knees.map { look.joints.places[$0].y }.min()!)
        }
        for act in [Person.Act.stick, .stone, .gather, .lay] {
            let was = held(try #require(try somebody.go(act, away, seconds: 1.5, asRecorded: true).first { $0.time > 0 }))
            let looks = try somebody.go(act, away, seconds: 1.5).filter { $0.time <= 0.1 }.map(held)
            let most = looks.map(\.bent).max()!, low = looks.map(\.knee).min()!
            #expect(most < was.bent + 0.12, "\(act): their back is bent by \(most), and as it was recorded by \(was.bent)")
            #expect(low > 0.035, "\(act): a knee is \(low) m over the ground")
        }
    }

    /// **Nobody leans over twice for the same thing.** Whoever fells a tree is bent over for it with all of them already, and what their shoulders do for their
    /// hands comes to nothing then. On top of that it was half as much again.
    @Test(arguments: Person.Who.allCases) func nobodyLeansOverTwice(_ who: Person.Who) throws {
        let somebody = try Handy(who), chest = somebody.bone("Spine2"), there = somebody.there(for: .chop)
        somebody.step()
        let stood = try #require(somebody.looks.last).joints.turns[chest].inverse
        somebody.person.perform(.chop)
        var ahead: Float = 0
        for _ in 0..<200 {
            somebody.step(to: there.grasp, aim: there.aim)
            let up = (try #require(somebody.looks.last).joints.turns[chest] * stood).act(SIMD3(0, 1, 0))
            ahead = max(ahead, atan2(up.z, up.y))
        }
        #expect((0.2...0.42).contains(ahead), "\(who): \(ahead)")
    }

    /// **No hand is anywhere else from one picture to the next**, not even when they are asked for
    /// something else in the middle of it, or walk off.
    @Test(arguments: Person.Who.allCases) func noHandJumps(_ who: Person.Who) throws {
        let somebody = try Handy(who), names = ["R Hand", "L Hand", "R Forearm", "L Forearm"], joints = names.map(somebody.bone)
        for (i, act) in Self.all.enumerated() {
            for (j, after) in [0.3, 0.7, 0.9, 1.1, 1.3, 1.6, 2.0, 2.7, 3.4, 4.2, 4.6].enumerated() where after < Self.whole(act) - 1.4 {
                for next in [nil, Self.all[(i + j) % Self.all.count]] {
                    somebody.stand()
                    somebody.person.perform(act)
                    func step(_ act: Person.Act?, _ speed: Double = 0) {
                        let there = act.map { somebody.there(for: $0) }
                        somebody.step(to: there?.grasp, aim: there?.aim, at: speed)
                    }
                    for _ in 0..<Int(after / Handy.frame) { step(act) }
                    var speed = 0.0
                    if let next { somebody.person.perform(next) } else { somebody.person.leave() }
                    for _ in 0..<70 {
                        if next == nil { speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085)) }
                        step(next, speed)
                    }
                    /// The most there is of something, and where that is.
                    var most: (step: Float, jerk: Float) = (0, 0), what = ""
                    for (joint, name) in zip(joints, names) {
                        let steps = zip(somebody.looks, somebody.looks.dropFirst()).map { $1.joints.places[joint] - $0.joints.places[joint] }
                        for (i, step) in steps.enumerated() {
                            let long = simd_length(step), jerk = i > 0 ? simd_distance(step, steps[i - 1]) : 0
                            if long > most.step { (most.step, what) = (long, what + " \(name) goes \(long) at \(Double(i) * Handy.frame)") }
                            if jerk > most.jerk { (most.jerk, what) = (jerk, what + " \(name) jerks \(jerk) at \(Double(i) * Handy.frame)") }
                        }
                    }
                    #expect(most.step < 0.16 && most.jerk < 0.08, "\(act), and \(next.map { "\($0)" } ?? "off") after \(after) s: \(what.suffix(110))")
                }
            }
        }
    }

    /// **Nor do their eyes jump** from the one thing that they look at to the next. Their shoulders turn with the neck: an elbow was ten centimetres farther on in one picture.
    @Test(arguments: Person.Who.allCases) func theyLookFromTheOneThingToTheNext(_ who: Person.Who) throws {
        let somebody = try Handy(who), head = somebody.bone("Head"), shoulder = somebody.bone("L UpperArm")
        for next in [Person.Act.pull, .roast, .make(.axe)] {
            somebody.stand()
            for (act, seconds) in [(Person.Act.make(.spade), 3.3), (next, 0.8)] {
                somebody.person.perform(act)
                for _ in 0..<Int(seconds / Handy.frame) { somebody.step(aim: somebody.there(for: act).aim) }
            }
            let looks = somebody.looks.suffix(60), pairs = zip(looks, looks.dropFirst())
            let turned = pairs.map { ($0.joints.turns[head].inverse * $1.joints.turns[head]).angle }.map { min($0, 2 * .pi - $0) }.max()!, moved = pairs.map { simd_distance($0.joints.places[shoulder], $1.joints.places[shoulder]) }.max()!
            #expect(turned < 0.12 && moved < 0.035, "\(who), \(next): their head turns by \(turned), and their shoulder goes \(moved) m")
        }
    }

    /// **No hand turns over from one picture to the next.** Where it had about half a turn to go, the shorter way was now the one and now the other: her
    /// left hand did it whenever she was done at a tree, and the right one on its way to a spade.
    @Test(arguments: Person.Who.allCases, [Person.Act.chop, .dig, .roast, .make(.spade)]) func noHandTurnsOver(who: Person.Who, act: Person.Act) throws {
        var worst: (much: Float, when: String) = (0, "")
        for (i, after) in [0.7, 1.1, 1.5, 4.3, 4.9].enumerated() {
            for isOff in [true, false] {
                let somebody = try Handy(who), hands = ["R Hand", "L Hand"].map(somebody.bone)
                somebody.stand()
                // Not always with the same foot.
                for _ in 0..<(i * 14 % 40) { somebody.step() }
                somebody.person.perform(act)
                let there = somebody.there(for: act)
                for _ in 0..<Int(after / Handy.frame) { somebody.step(to: there.grasp, aim: there.aim) }
                if isOff { somebody.person.leave() } else { somebody.person.finish() }
                var speed = 0.0
                for _ in 0..<100 {
                    if isOff { speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085)) }
                    somebody.step(at: speed)
                }
                for hand in hands {
                    let turns = somebody.looks.map { $0.joints.turns[hand] }
                    for (i, (was, turn)) in zip(turns, turns.dropFirst()).enumerated() {
                        let much = (was.inverse * turn).angle, least = min(much, 2 * .pi - much)
                        if least > worst.much { worst = (least, "\(hand == hands[0] ? "the right one" : "the left one") in picture \(i), \(isOff ? "off" : "done") after \(after) s") }
                    }
                }
            }
        }
        #expect(worst.much < 0.6, "\(who), \(act): \(worst.when) turns by \(worst.much)")
    }

    /// **No arm gives a start**, neither as they begin on something nor when they are done with it.
    /// Both elbows jumped by two centimetres in the first picture of everything they did, and his left
    /// one by three as he got up from a fire.
    @Test(arguments: Person.Who.allCases) func noArmGivesAStart(_ who: Person.Who) throws {
        let somebody = try Handy(who), names = ["R Hand", "R Forearm", "L Hand", "L Forearm"]
        for act in Self.all {
            somebody.stand()
            for _ in 0..<5 { somebody.step() }
            somebody.person.perform(act)
            let (grasp, aim) = somebody.there(for: act)
            for _ in 0..<Int((Person.busy(act) + 2.4) / Handy.frame) { somebody.step(to: somebody.looks.contains { $0.heard.isAtIt } ? nil : grasp, aim: aim) }
            // His right hand is off to his back at once for some of them, and comes past his shoulder.
            for name in names where !(name.hasPrefix("R") && ([.stick, .stoke] + Self.making).contains(act)) {
                let at = somebody.looks.map { $0.joints.places[somebody.bone(name)] }, steps = zip(at, at.dropFirst()).map { $1 - $0 }
                let starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, worst = starts.indices.max { starts[$0] < starts[$1] }!
                #expect(starts.prefix(12).max()! < 0.005, "\(who), \(act): the \(name) starts by \(starts.prefix(12).max()!) m as they begin")
                #expect(starts[worst] < 0.019, "\(who), \(act): the \(name) starts by \(starts[worst]) m, in picture \(worst) of \(starts.count)")
            }
        }
    }

    /// Whoever gets up from a fire takes their hands with them, and does not snatch them back.
    @Test(arguments: Person.Who.allCases, [Person.Act.lay, .clear]) func theyTakeTheirHandsBackAtTheirLeisure(who: Person.Who, act: Person.Act) throws {
        let looks = try Handy(who).go(act, seconds: 4.8).filter { $0.time >= Laying.seconds }
        for hand in 0...1 {
            let fastest = zip(looks, looks.dropFirst()).map { simd_distance($0.palms[hand], $1.palms[hand]) / Float(Handy.frame) }.max()!
            #expect(fastest < 2.7, "\(who), \(act): hand \(hand) at \(fastest) m/s")
        }
    }

    /// An elbow bends the one way, and only so far.
    @Test(arguments: Person.Who.allCases) func anElbowIsAHinge(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for act in Self.all {
            var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
            for look in try somebody.go(act, seconds: Self.whole(act)) {
                for side in ["R", "L"] {
                    let turn = look.joints.turns[somebody.bone(side + " UpperArm")].inverse * look.joints.turns[somebody.bone(side + " Forearm")]
                    let angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                    aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                    bent = (min(bent.least, angle), max(bent.most, angle))
                }
            }
            #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.7, "\(act): \(aside) aside, \(bent)")
        }
    }

    /// **However far they lean, their feet stay where they are**, and as they are: a boot does not
    /// tip over with the body.
    @Test(arguments: Person.Who.allCases) func theirFeetStayWhereTheyAre(_ who: Person.Who) throws {
        // Nobody leans in what was recorded.
        let somebody = try Handy(who), plain = try Handy(who), feet = ["R Foot", "L Foot", "R Toe0", "L Toe0"].map(somebody.bone)
        for act in Self.all {
            for away in [0.45, 0.9] as [Float] {
                let looks = try somebody.go(act, away), usual = try plain.go(act, asRecorded: true)
                // Up again they are done with one of them sooner than with the other.
                let off = zip(looks, usual).filter { $0.0.time < 0.3 }.map { look, usually in feet.map { simd_distance(look.joints.places[$0], usually.joints.places[$0]) }.max()! }
                #expect(off.max()! < 0.02, "\(act), \(away) m away: \(off.max()!) m, \(looks[off.firstIndex(of: off.max()!)!].time) s after")
            }
        }
    }

    /// **They go down and get up like somebody who weighs something.** Their hips never get faster or
    /// slower by more than two thirds of what they would in falling. Their head is at the far end of
    /// them, and it may do twice as much. All of it was recorded thirty times a second, and that is
    /// how long such a change takes at least.
    @Test(arguments: Person.Who.allCases) func theyWeighSomething(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for act in Self.all {
            let looks = try somebody.go(act, seconds: Self.whole(act))
            for (bone, times) in [("Pelvis", 1), ("Head", 2)] as [(String, Float)] {
                let at = looks.map { $0.joints.places[somebody.bone(bone)] }, speeds = zip(at, at.dropFirst()).map { ($1 - $0) / Float(Handy.frame) }
                let fast = speeds.map { simd_length($0) }, jolts = zip(speeds, speeds.dropFirst()).map { simd_distance($0, $1) }
                let fastest = fast.indices.max { fast[$0] < fast[$1] }!, hardest = jolts.indices.max { jolts[$0] < jolts[$1] }!
                #expect(fast[fastest] < 1.7 * times, "\(who), \(act): \(bone) at \(fast[fastest]) m/s, after \(looks[fastest].time) s")
                #expect(jolts[hardest] < 9.8 * 2 / 3 / 30 * times, "\(who), \(act): \(bone) \(jolts[hardest]) m/s faster or slower all at once, after \(looks[hardest].time) s")
            }
        }
    }

    /// **A foot either takes a step or it stands.** Nobody drags one over the ground as they kneel
    /// down, and it does not creep about under them while they are busy. And one of them always
    /// stands, whatever the rest of them does. Down there the one is as far in front of the other as
    /// it was in the studio.
    @Test(arguments: Person.Who.allCases) func theyDoNotDragTheirFeet(_ who: Person.Who) throws {
        let somebody = try Handy(who), feet = ["R Toe0", "L Toe0"], figure = somebody.person.figure
        let studio = figure.joints(of: try #require(figure.clips["work"]).pose(at: 0)).places, wide = studio[somebody.bone(feet[1])] - studio[somebody.bone(feet[0])]
        for act in Self.all {
            let looks = try somebody.go(act, seconds: Self.whole(act))
            let spots = feet.map { foot in looks.map { $0.joints.places[somebody.bone(foot)] * SIMD3(1, 0, 1) } }
            for (foot, at) in zip(feet, spots) {
                var stood = at[0], slid: Float = 0
                for (was, now) in zip(at, at.dropFirst()) {
                    // A step is faster than that, but for its first picture and its last.
                    if simd_distance(was, now) > 0.3 * Float(Handy.frame) { stood = now }
                    slid = max(slid, simd_distance(stood, now))
                }
                #expect(slid < 0.015, "\(who), \(act): \(foot) goes \(slid) m over the ground without a step")
            }
            let kneel = try #require(looks.firstIndex { $0.time >= 0 }), apart = spots[1][kneel] - spots[0][kneel]
            #expect(simd_distance(apart, wide * SIMD3(1, 0, 1)) < 0.1, "\(who), \(act): \(apart) between their feet, and \(wide) in the studio")
            let ways = spots.map { at in zip(at, at.dropFirst()).map { simd_distance($0, $1) } }
            let both = zip(ways[0], ways[1]).map { min($0, $1) }, worst = both.indices.max { both[$0] < both[$1] }!
            #expect(both[worst] < 0.05 * Float(Handy.frame), "\(who), \(act): both of them go at \(both[worst] / Float(Handy.frame)) m/s, after \(looks[worst].time) s")
        }
    }

    /// Nobody goes on holding their arms like that.
    @Test(arguments: Person.Who.allCases) func afterwardsTheyStandAsBefore(_ who: Person.Who) throws {
        for act in Self.all {
            let somebody = try Handy(who), plain = try Handy(who), count = try somebody.go(act, seconds: Self.whole(act)).count
            plain.stand()
            for _ in 0..<count { plain.step() }
            let apart = zip(somebody.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
            #expect(apart < 0.002, "\(act): \(apart) m")
            #expect(somebody.person.hands?.isAtWork == false && somebody.person.hands?.thing == nil)
        }
    }
}
