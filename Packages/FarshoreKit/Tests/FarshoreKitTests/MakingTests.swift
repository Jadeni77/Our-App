import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A tool out of a stick and a stone, in somebody's hands and picture by picture: the stone goes into
/// the end of the stick, a cord goes round both of them, and then it is on their back.
@MainActor
struct MakingTests {
    /// What is what on each of them: from its lower end to the other and to the middle of its stone, how many turns of cord there are,
    /// where the right hand has it, whether with the thumb toward the stone, and how far any of it gets in a picture.
    private struct Kind {
        let long: Float, head: Float, turns: Int, right: ClosedRange<Float>, isThumbUp: Bool, fast: Float
        init(_ tool: Tool) {
            switch tool {
            case .axe: (long, head, turns, right, isThumbUp, fast) = (Axe.long, Axe.head, Axe.turns.count, 0.08...0.25, true, 0.11)
            case .spear: (long, head, turns, right, isThumbUp, fast) = (Spear.long, Spear.head, Spear.turns.count, 1.0...1.2, false, 0.16)
            case .spade: (long, head, turns, right, isThumbUp, fast) = (Spade.long, Spade.head, Spade.turns.count, 0.68...0.82, true, 0.16)
            case .rod: (long, head, turns, right, isThumbUp, fast) = (Rod.long, Rod.head, Rod.turns.count, 0.20...0.32, true, 0.16)
            }
        }
    }

    /// Somebody who makes one, as the engine has them do it.
    @MainActor private final class Maker {
        /// What there is to see in one picture.
        struct Look {
            let look: Handy.Look
            /// How it lies, how much there is of it, whether it can be seen, and how the stone lies that is not in it yet.
            let lie: simd_float4x4, making: Int?, isShown: Bool, chip: simd_float4x4?
            /// That far up it.
            func at(_ up: Float) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(0, up, 0, 1)) }
        }
        let somebody: Handy, tool: Tool, kind: Kind
        private(set) var looks: [Look] = []
        var person: Person { somebody.person }
        var harness: Harness { somebody.harness }
        var isAtIt: Bool { person.hands?.isAtWork == true }
        /// What they make, and how it hangs on their back.
        var node: SCNNode { harness.node(of: tool) }
        var hung: simd_float4x4 {
            switch tool {
            case .axe: harness.hung
            case .spear: harness.slung
            case .spade: harness.stowed
            case .rod: harness.shouldered
            }
        }

        init(_ who: Person.Who, _ tool: Tool) throws {
            (somebody, self.tool, kind) = (try Handy(who), tool, Kind(tool))
            harness.show(Stock(wood: 4, stone: 2), tools: [])
            somebody.stand()
        }

        func step(at speed: Double = 0) {
            somebody.step(at: speed)
            harness.show(harness.shown, tools: [.axe, tool], making: isAtIt ? tool : nil)
            looks.append(Look(look: somebody.looks.last!, lie: node.simdWorldTransform, making: harness.making?.parts, isShown: !node.isHidden, chip: chip?.simdWorldTransform))
        }
        var chip: SCNNode? { person.node.childNodes.first { $0.geometry === harness.chip(of: tool) } }

        /// All of it, and so many seconds more.
        func make(and seconds: Double = 1.5) {
            person.perform(.make(tool))
            repeat { step() } while isAtIt && looks.count < 600
            for _ in 0..<Int(seconds / Handy.frame) { step() }
        }
        /// The picture so long after the stick was in front of them.
        func at(_ time: Double) throws -> Look { try #require(looks.first { $0.look.time > time - 1e-3 }) }
    }

    // MARK: - One thing after the other

    /// **There is more and more of it**: a handle, a stone in the end of it, and then one turn of the cord after
    /// the other. Nothing of it can be seen before there is any.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func thereIsMoreAndMoreOfIt(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        var seen: [Int?] = [], much: [Int] = []
        maker.person.perform(.make(maker.tool))
        for _ in 0..<420 {
            maker.step()
            let last = maker.looks.last!
            #expect(last.isShown == (last.making != nil || !maker.isAtIt), "\(last.look.time) s: \(last.making.map(String.init) ?? "nothing") of it")
            guard seen.last != .some(last.making) else { continue }
            seen.append(last.making)
            much.append(last.making == nil ? 0 : maker.node.geometry!.elements.map(\.primitiveCount).reduce(0, +))
        }
        var all: [Int?] = [nil]
        for part in 0...(maker.kind.turns + 1) { all.append(part) }
        all.append(nil)
        #expect(seen == all, "\(seen)")
        let growing = Array(much.dropLast())
        #expect(zip(growing, growing.dropFirst()).allSatisfy { $0 < $1 }, "\(much)")
        // On their back it is all there.
        let whole: Int = maker.node.geometry!.elements.map(\.primitiveCount).reduce(0, +)
        #expect(whole == growing.last!)
    }

    /// The stick comes off their back, and is a handle before anybody sees that it was longer: in the same place,
    /// and lying the same way.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func theHandleIsThatStick(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let first = try #require(maker.looks.firstIndex { $0.making == 0 }), stick = try #require(maker.looks[first - 1].look.lie)
        #expect(maker.looks.contains { $0.look.heard.hasDrawn } && maker.looks[first].look.lie == nil, "it is in their hand twice")
        let along = simd_normalize(simd_make_float3(stick.columns.1)), handle = simd_normalize(maker.looks[first].at(1) - maker.looks[first].at(0))
        #expect(abs(simd_dot(along, handle)) > 0.98, "\(along), and then \(handle)")
        // Where it was taken it is taken still.
        #expect(maker.looks[first].look.palms[0].z > 0.05, "\(maker.looks[first].look.palms[0]) is not in front of them")
    }

    /// **A stick does not become twice as long all at once.** In their hand it lies as it did, no longer than it was, and it gets longer on the
    /// way to the front: they draw it out of the bundle. By the time that the stone goes into it all of it is there.
    @Test(arguments: Person.Who.allCases, [Tool.spear, .spade, .rod]) func aPoleComesOutOfTheBundle(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let first = try #require(maker.looks.firstIndex { $0.making == 0 }), stick = try #require(maker.looks[first - 1].look.lie)
        func long(_ look: Maker.Look) -> Float { simd_distance(look.at(0), look.at(maker.kind.long)) }
        // The hand itself is on its way to the front, and turns.
        let hand = maker.somebody.bone("R Hand")
        func inHand(_ at: SIMD3<Float>, _ n: Int) -> SIMD3<Float> { let joints = maker.looks[n].look.joints; return joints.turns[hand].inverse.act(at - joints.places[hand]) }
        let was = [-PackKit.half, PackKit.half].map { inHand(simd_make_float3(stick * SIMD4(0, $0, 0, 1)), first - 1) }, ends = [0, tool == .spear ? Spear.stick : tool == .rod ? Rod.long : Spade.stick].map { inHand(maker.looks[first].at($0), first) }
        for end in ends { #expect(was.map { simd_distance($0, end) }.min()! < 0.05, "it has its ends at \(ends) in their hand, and had them at \(was)") }
        let growing = maker.looks[first...].prefix { $0.look.time < Making.stone }.map(long)
        for (was, now) in zip(growing, growing.dropFirst()) { #expect(now > was - 0.001 && now - was < max(0.08, maker.kind.long * 0.045), "it grows from \(was) to \(now) m") }
        #expect(try abs(long(maker.at(0.2)) - maker.kind.long) < 0.001)
    }

    /// **The right hand has it in the same place** all the time: an axe by the handle and a spade in the middle, with the thumb toward the stone, and
    /// a spear from below, with the thumb the other way, as they need each for their back. What is made there is in front of them: where they can see it, and so
    /// can whoever looks at them from the side.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func theRightHandHasIt(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool), hand = maker.somebody.bone("R Hand"), head = maker.somebody.bone("Head"), chest = maker.somebody.bone("Spine2")
        maker.make()
        for look in maker.looks where look.making != nil && look.look.time < Making.seconds {
            let palm = look.look.palms[0], along = simd_normalize(look.at(1) - look.at(0)), up = simd_dot(palm - look.at(maker.kind.right.lowerBound), along) + maker.kind.right.lowerBound
            // While it still comes out of the bundle, that far up it is somewhere else.
            #expect(distance(palm, look.at(0), look.at(maker.kind.long)) < 0.015 && (look.look.time < 0.2 && tool != .axe || maker.kind.right.contains(up)), "\(up) m up it after \(look.look.time) s")
            // Across the palm, as far as anybody holds something that long.
            #expect(simd_dot(look.look.joints.turns[hand].act(SIMD3(0, 0, 1)), along) * (maker.kind.isThumbUp ? 1 : -1) > 0.85, "after \(look.look.time) s")
        }
        var eyes: [Float] = []
        for time in stride(from: 0.3, to: Making.seconds, by: 0.3) {
            let look = try maker.at(time), stone = look.at(maker.kind.head), from = stone - look.look.joints.places[chest]
            #expect(from.z > 0.25 && abs(from.x) < 0.33, "the end of it is \(from) from their chest after \(time) s")
            // They look at it. Their eyes do the rest of it.
            let brow = look.look.joints.places[head], face = look.look.joints.turns[head].act(maker.person.figure.joints(of: maker.person.figure.clips["idle"]!.pose(at: 0)).turns[head].inverse.act(SIMD3(0, 0, 1)))
            eyes.append(simd_dot(face, simd_normalize(stone - brow)))
            #expect(eyes.last! > 0.7, "they look \(face) after \(time) s")
        }
        let most = eyes.sorted()[eyes.count / 2]
        // The others lie lower than the end of an axe, and that is for the eyes. A rod has its float nearer to the hand than they have their stone.
        let past: Float = tool == .axe ? 0.215 : tool == .rod ? 0.35 : 0.29
        #expect(acos(most) < past, "most of the time they look \(acos(most)) past it")
    }

    /// **The stone comes with the left hand**, out of the sack, and is in the same place in the picture in which it
    /// is part of it.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func theStoneComesWithTheLeftHand(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let there = maker.looks.indices.filter { maker.looks[$0].chip != nil }, last = try #require(there.last), first = try #require(there.first)
        #expect(there == Array(first...last) && maker.looks[last].making == 0 && maker.looks[last + 1].making == 1)
        func middle(_ lie: simd_float4x4) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(0, maker.kind.head, 0, 1)) }
        for i in there {
            let look = maker.looks[i], off = simd_distance(middle(look.chip!), look.look.palms[1])
            // In the end the fingers have it, and they are as long as the palm.
            #expect(off < (look.look.time < Making.stone - 0.15 ? 0.08 : 0.12), "\(off) m from the palm after \(look.look.time) s")
            guard i > first else { continue }
            let step = simd_distance(middle(look.chip!), middle(maker.looks[i - 1].chip!))
            #expect(step < 0.09, "it goes \(step) m in one picture after \(look.look.time) s")
        }
        let end = maker.looks[last].chip!, next = maker.looks[last + 1].lie
        #expect(simd_distance(middle(end), middle(next)) < 0.012 && simd_dot(simd_make_float3(end.columns.0), simd_make_float3(next.columns.0)) > 0.98, "it jumps into it")
        #expect(maker.chip == nil)
    }

    /// **Then the hand goes round it**, so many times: just below the stone, and never through the stick.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func theirHandGoesRoundAndRound(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let during = maker.looks.filter { Making.cord.contains($0.look.time) }
        var gone: Float = 0, last: SIMD3<Float>?, near = Float.infinity, far: Float = 0
        for look in during {
            let along = simd_normalize(look.at(1) - look.at(0)), from = look.look.palms[1] - look.at(maker.kind.head), out = from - along * simd_dot(from, along)
            (near, far) = (min(near, simd_length(out)), max(far, simd_length(out)))
            if let last { gone += atan2(simd_dot(simd_cross(last, out), along), simd_dot(last, out)) }
            last = out
        }
        #expect((3.5...4.5).contains(abs(gone) / (2 * .pi)), "\(gone / (2 * .pi)) times")
        #expect(near > 0.05 && far < 0.16, "from \(near) to \(far) m off it")
    }

    /// **All of them is at it.** For three seconds only their left hand moved, and they looked like something that is wound up.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func theirBackIsInItToo(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let chest = maker.somebody.bone("Spine2"), turns = maker.looks.filter { $0.look.time > 0.9 && $0.look.time < Making.seconds - 0.1 }.map { $0.look.joints.turns[chest] }
        let steps = zip(turns, turns.dropFirst()).map { was, now -> Float in
            let much = (now * was.inverse).angle
            return min(much, 2 * .pi - much) / Float(Handy.frame)
        }
        let mean = steps.reduce(0, +) / Float(steps.count)
        #expect(mean > 0.3 && steps.max()! < 1, "\(mean) a second, and \(steps.max()!) at most")
    }

    /// They press the stone in with all of them, bend over it for as long as the cord goes round, a little to and fro and round with every time, and pull it tight with their shoulders.
    @Test func whatTheirBackDoesForIt() {
        func ahead(_ now: Double) -> Float { Making.sway(at: now).x }
        #expect(ahead(Making.stone + 0.05) - max(ahead(Making.stone - 0.35), ahead(Making.stone + 0.36)) > 0.05)
        #expect(ahead(Making.cord.upperBound + 0.1) < ahead(Making.cord.upperBound - 0.4) - 0.05)
        // How much of it goes with the hand, and how much of it is a quarter of a turn behind.
        var with = SIMD3<Float>.zero, after = SIMD3<Float>.zero, mean = SIMD3<Float>.zero, count: Float = 0
        for now in stride(from: Making.cord.lowerBound + 0.45, to: Making.cord.upperBound - 0.55, by: 0.005) {
            let turn = Float(2 * .pi * Making.round(at: now)), sway = Making.sway(at: now)
            (with, after, mean, count) = (with + 2 * sin(turn) * sway, after + 2 * cos(turn) * sway, mean + sway, count + 1)
        }
        (with, after, mean) = (with / count, after / count, mean / count)
        #expect(mean.x > 0.03 && with.x > 0.01 && with.y < -0.02 && after.z < -0.008, "\(mean) \(with) \(after)")
    }

    /// Nothing of it is in them, neither while they make it nor on its way over their shoulder.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func itIsNotInThem(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        // From the middle of a bone to the skin, less what a hand may press it in.
        let limbs: [(from: String, to: String, thick: Float)] = [("R Thigh", "R Calf", 0.07), ("L Thigh", "L Calf", 0.07), ("R Calf", "R Foot", 0.05), ("L Calf", "L Foot", 0.05), ("Pelvis", "Neck", 0.10), ("Head", "Head", 0.09)]
        var closest = (off: Float.infinity, what: "")
        for look in maker.looks where look.making != nil {
            for limb in limbs {
                let places = look.look.joints.places, a = places[maker.somebody.bone(limb.from)], b = limb.from == "Head" ? a + SIMD3(0, 0.10, 0) : places[maker.somebody.bone(limb.to)]
                for up in stride(from: Float(0), through: maker.kind.long, by: 0.06) {
                    let off = distance(look.at(up), a, b) - limb.thick
                    if off < closest.off { closest = (off, "\(up) m up it is \(-off) m into the \(limb.from) after \(look.look.time) s") }
                }
            }
        }
        #expect(closest.off > 0, "\(closest.what)")
    }

    // MARK: - And then it is theirs

    /// **It goes over their shoulder** out of the hand that has it, and hangs there as it always will. It never is
    /// anywhere else from one picture to the next.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func itGoesOverTheirShoulder(who: Person.Who, tool: Tool) throws {
        let maker = try Maker(who, tool)
        maker.make()
        let shown = maker.looks.filter(\.isShown)
        for (was, now) in zip(shown, shown.dropFirst()) {
            for up in [0, maker.kind.head] where was.look.time > 0.2 {
                let step = simd_distance(now.at(up), was.at(up))
                #expect(step < maker.kind.fast, "what is \(up) m up it goes \(step) m in one picture, after \(now.look.time) s")
            }
        }
        #expect(!maker.isAtIt && maker.harness.making == nil && maker.person.hands?.thing == nil)
        #expect(simd_distance(maker.node.simdTransform.columns.3, maker.hung.columns.3) < 1e-5)
        #expect(simd_distance(maker.node.simdTransform.columns.1, maker.hung.columns.1) < 1e-5)
        let took = Double(try #require(maker.looks.lastIndex { $0.making != nil })) * Handy.frame
        #expect((4.0...6.5).contains(took), "\(took) s")
    }

    /// **Whoever walks off in the middle has it all the same**, because it is theirs: it was written down when they
    /// were asked. What there is of it is whole by the time that it is on their back, and nothing is left in the air.
    @Test(arguments: Person.Who.allCases, Tool.allCases) func whoWalksOffHasItAllTheSame(who: Person.Who, tool: Tool) throws {
        for after in [0.1, 0.4, 0.6, 0.75, 0.9, 1.2, 1.5, 2.4, 3.6, 4.2, 4.6] {
            let maker = try Maker(who, tool)
            maker.person.perform(.make(maker.tool))
            for _ in 0..<Int(after / Handy.frame) { maker.step() }
            maker.person.leave()
            var speed = 0.0
            for _ in 0..<150 {
                speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                maker.step(at: speed)
            }
            #expect(!maker.isAtIt && maker.chip == nil && maker.person.hands?.thing == nil && maker.harness.making == nil, "after \(after) s")
            #expect(maker.looks.last!.isShown && simd_distance(maker.node.simdTransform.columns.3, maker.hung.columns.3) < 1e-5, "after \(after) s it is not on their back")
            // As their chest has it. The rest of them is up at once, and it goes along with that.
            let shown = maker.looks.filter(\.isShown), chest = maker.somebody.bone("Spine2")
            func end(_ look: Maker.Look) -> SIMD3<Float> { look.look.joints.turns[chest].inverse.act(look.at(maker.kind.head) - look.look.joints.places[chest]) }
            for (was, now) in zip(shown, shown.dropFirst()) where was.making != nil && now.making != nil {
                let step = simd_distance(end(now), end(was))
                #expect(step < maker.kind.fast - 0.01, "after \(after) s it goes \(step) m in one picture")
            }
        }
    }

    /// Nor is there anything left of it if they pass out, or are somewhere else all at once.
    @Test(arguments: Tool.allCases) func nothingOfItIsLeftBehind(tool: Tool) throws {
        for after in [0.4, 0.75, 1.0, 2.0, 4.4] {
            for isAtOnce in [false, true] {
                let maker = try Maker(.woman, tool)
                maker.person.perform(.make(maker.tool))
                for _ in 0..<Int(after / Handy.frame) { maker.step() }
                if isAtOnce { maker.person.getUp() } else { maker.person.perform(.fall) }
                for _ in 0..<90 { maker.step() }
                #expect(maker.chip == nil && maker.harness.making == nil && maker.person.hands?.thing == nil, "after \(after) s")
                #expect(simd_distance(maker.node.simdTransform.columns.3, maker.hung.columns.3) < 1e-5, "after \(after) s")
            }
        }
    }
}
