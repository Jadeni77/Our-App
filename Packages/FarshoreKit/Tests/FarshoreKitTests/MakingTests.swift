import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// An axe out of a stick and a stone, in somebody's hands and picture by picture: the stone goes into the end
/// of the stick, a cord goes round both of them, and then it is on their back.
@MainActor
struct MakingTests {
    /// Somebody who makes one, as the engine has them do it.
    @MainActor private final class Maker {
        /// What there is to see in one picture.
        struct Look {
            let look: Handy.Look
            /// How much there is of it, whether it can be seen, and how the stone lies that is not in it yet.
            let making: Int?, isShown: Bool, chip: simd_float4x4?
            /// That far up the handle, and that far toward the edge.
            func axe(_ up: Float, _ out: Float = 0) -> SIMD3<Float> { simd_make_float3(look.axe * SIMD4(out, up, 0, 1)) }
        }
        let somebody: Handy
        private(set) var looks: [Look] = []
        var person: Person { somebody.person }
        var harness: Harness { somebody.harness }
        var isAtIt: Bool { person.hands?.isAtWork == true }

        init(_ who: Person.Who) throws {
            somebody = try Handy(who)
            harness.show(Stock(wood: 4, stone: 2), tools: [])
            somebody.stand()
        }

        func step(at speed: Double = 0) {
            somebody.step(at: speed)
            harness.show(harness.shown, tools: [.axe], making: isAtIt ? .axe : nil)
            looks.append(Look(look: somebody.looks.last!, making: harness.making, isShown: !harness.axe.isHidden, chip: chip?.simdWorldTransform))
        }
        var chip: SCNNode? { person.node.childNodes.first { $0.geometry === harness.chip } }

        /// All of it, and so many seconds more.
        func make(and seconds: Double = 1.5) {
            person.perform(.make)
            repeat { step() } while isAtIt && looks.count < 600
            for _ in 0..<Int(seconds / Handy.frame) { step() }
        }
        /// The picture so long after the stick was in front of them.
        func at(_ time: Double) throws -> Look { try #require(looks.first { $0.look.time > time - 1e-3 }) }
    }

    // MARK: - One thing after the other

    /// **There is more and more of it**: a handle, a stone in the end of it, and then one turn of the cord after
    /// the other. Nothing of it can be seen before there is any.
    @Test(arguments: Person.Who.allCases) func thereIsMoreAndMoreOfIt(_ who: Person.Who) throws {
        let maker = try Maker(who)
        var seen: [Int?] = [], much: [Int] = []
        maker.person.perform(.make)
        for _ in 0..<420 {
            maker.step()
            let last = maker.looks.last!
            #expect(last.isShown == (last.making != nil || !maker.isAtIt), "\(last.look.time) s: \(last.making.map(String.init) ?? "nothing") of it")
            guard seen.last != .some(last.making) else { continue }
            seen.append(last.making)
            much.append(last.making == nil ? 0 : maker.harness.axe.geometry!.elements.map(\.primitiveCount).reduce(0, +))
        }
        var all: [Int?] = [nil]
        for part in 0...(Axe.turns.count + 1) { all.append(part) }
        all.append(nil)
        #expect(seen == all, "\(seen)")
        let growing = Array(much.dropLast())
        #expect(zip(growing, growing.dropFirst()).allSatisfy { $0 < $1 }, "\(much)")
        // On their back it is all there.
        let whole: Int = maker.harness.axe.geometry!.elements.map(\.primitiveCount).reduce(0, +)
        #expect(whole == growing.last!)
    }

    /// The stick comes off their back, and is a handle before anybody sees that it was longer: in the same place,
    /// and lying the same way.
    @Test(arguments: Person.Who.allCases) func theHandleIsThatStick(_ who: Person.Who) throws {
        let maker = try Maker(who)
        maker.make()
        let first = try #require(maker.looks.firstIndex { $0.making == 0 }), stick = try #require(maker.looks[first - 1].look.lie)
        #expect(maker.looks.contains { $0.look.heard.hasDrawn } && maker.looks[first].look.lie == nil, "it is in their hand twice")
        let along = simd_normalize(simd_make_float3(stick.columns.1)), handle = simd_normalize(maker.looks[first].axe(1) - maker.looks[first].axe(0))
        #expect(abs(simd_dot(along, handle)) > 0.98, "\(along), and then \(handle)")
        // Where it was taken it is taken still.
        #expect(maker.looks[first].look.palms[0].z > 0.05, "\(maker.looks[first].look.palms[0]) is not in front of them")
    }

    /// **The right hand has it by the handle** all the time, with the thumb toward the stone, and what is made
    /// there is in front of them: where they can see it, and so can whoever looks at them from the side.
    @Test(arguments: Person.Who.allCases) func theRightHandHasIt(_ who: Person.Who) throws {
        let maker = try Maker(who), hand = maker.somebody.bone("R Hand"), head = maker.somebody.bone("Head"), chest = maker.somebody.bone("Spine2")
        maker.make()
        for look in maker.looks where look.making != nil && look.look.time < Making.seconds {
            let palm = look.look.palms[0], along = simd_normalize(look.axe(1) - look.axe(0)), up = simd_dot(palm - look.axe(0), along)
            #expect(distance(palm, look.axe(0), look.axe(Axe.long)) < 0.015 && (0.08...0.25).contains(up), "\(up) m up the handle after \(look.look.time) s")
            // Across the palm, as far as anybody holds something that long.
            #expect(simd_dot(look.look.joints.turns[hand].act(SIMD3(0, 0, 1)), along) > 0.85, "after \(look.look.time) s")
        }
        var eyes: [Float] = []
        for time in stride(from: 0.3, to: Making.seconds, by: 0.3) {
            let look = try maker.at(time), stone = look.axe(Axe.head), from = stone - look.look.joints.places[chest]
            #expect(from.z > 0.25 && abs(from.x) < 0.3, "the end of it is \(from) from their chest after \(time) s")
            // They look at it. Their eyes do the rest of it.
            let brow = look.look.joints.places[head], face = look.look.joints.turns[head].act(maker.person.figure.joints(of: maker.person.figure.clips["idle"]!.pose(at: 0)).turns[head].inverse.act(SIMD3(0, 0, 1)))
            eyes.append(simd_dot(face, simd_normalize(stone - brow)))
            #expect(eyes.last! > 0.7, "they look \(face) after \(time) s")
        }
        let most = eyes.sorted()[eyes.count / 2]
        #expect(most > 0.977, "most of the time they look \(acos(most)) past it")
    }

    /// **The stone comes with the left hand**, out of the sack, and is in the same place in the picture in which it
    /// is part of the axe.
    @Test(arguments: Person.Who.allCases) func theStoneComesWithTheLeftHand(_ who: Person.Who) throws {
        let maker = try Maker(who)
        maker.make()
        let there = maker.looks.indices.filter { maker.looks[$0].chip != nil }, last = try #require(there.last), first = try #require(there.first)
        #expect(there == Array(first...last) && maker.looks[last].making == 0 && maker.looks[last + 1].making == 1)
        func middle(_ lie: simd_float4x4) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(0, Axe.head, 0, 1)) }
        for i in there {
            let look = maker.looks[i], off = simd_distance(middle(look.chip!), look.look.palms[1])
            // In the end the fingers have it, and they are as long as the palm.
            #expect(off < (look.look.time < Making.stone - 0.15 ? 0.08 : 0.12), "\(off) m from the palm after \(look.look.time) s")
            guard i > first else { continue }
            let step = simd_distance(middle(look.chip!), middle(maker.looks[i - 1].chip!))
            #expect(step < 0.09, "it goes \(step) m in one picture after \(look.look.time) s")
        }
        let end = maker.looks[last].chip!, axe = maker.looks[last + 1].look.axe
        #expect(simd_distance(middle(end), middle(axe)) < 0.012 && simd_dot(simd_make_float3(end.columns.0), simd_make_float3(axe.columns.0)) > 0.98, "it jumps into it")
        #expect(maker.chip == nil)
    }

    /// **Then the hand goes round it**, so many times: just below the stone, and never through the handle.
    @Test(arguments: Person.Who.allCases) func theirHandGoesRoundAndRound(_ who: Person.Who) throws {
        let maker = try Maker(who)
        maker.make()
        let during = maker.looks.filter { Making.cord.contains($0.look.time) }
        var gone: Float = 0, last: SIMD3<Float>?, near = Float.infinity, far: Float = 0
        for look in during {
            let along = simd_normalize(look.axe(1) - look.axe(0)), from = look.look.palms[1] - look.axe(Axe.head), out = from - along * simd_dot(from, along)
            (near, far) = (min(near, simd_length(out)), max(far, simd_length(out)))
            if let last { gone += atan2(simd_dot(simd_cross(last, out), along), simd_dot(last, out)) }
            last = out
        }
        #expect((3.5...4.5).contains(abs(gone) / (2 * .pi)), "\(gone / (2 * .pi)) times")
        #expect(near > 0.06 && far < 0.16, "from \(near) to \(far) m off it")
    }

    /// Nothing of it is in them, neither while they make it nor on its way over their shoulder.
    @Test(arguments: Person.Who.allCases) func itIsNotInThem(_ who: Person.Who) throws {
        let maker = try Maker(who)
        maker.make()
        // From the middle of a bone to the skin, less what a hand may press it in.
        let limbs: [(from: String, to: String, thick: Float)] = [("R Thigh", "R Calf", 0.07), ("L Thigh", "L Calf", 0.07), ("R Calf", "R Foot", 0.05), ("L Calf", "L Foot", 0.05), ("Pelvis", "Neck", 0.10), ("Head", "Head", 0.09)]
        var closest = (off: Float.infinity, what: "")
        for look in maker.looks where look.making != nil {
            for limb in limbs {
                let places = look.look.joints.places, a = places[maker.somebody.bone(limb.from)], b = limb.from == "Head" ? a + SIMD3(0, 0.10, 0) : places[maker.somebody.bone(limb.to)]
                for up in stride(from: Float(0), through: Axe.long, by: 0.06) {
                    let off = distance(look.axe(up), a, b) - limb.thick
                    if off < closest.off { closest = (off, "\(up) m up it is \(-off) m into the \(limb.from) after \(look.look.time) s") }
                }
            }
        }
        #expect(closest.off > 0, "\(closest.what)")
    }

    // MARK: - And then it is theirs

    /// **It goes over their shoulder** out of the hand that has it, and hangs there as it always will. It never is
    /// anywhere else from one picture to the next.
    @Test(arguments: Person.Who.allCases) func itGoesOverTheirShoulder(_ who: Person.Who) throws {
        let maker = try Maker(who)
        maker.make()
        let shown = maker.looks.filter(\.isShown)
        for (was, now) in zip(shown, shown.dropFirst()) {
            for up in [0, Axe.head] {
                let step = simd_distance(now.axe(up), was.axe(up))
                #expect(step < 0.11, "what is \(up) m up it goes \(step) m in one picture, after \(now.look.time) s")
            }
        }
        #expect(!maker.isAtIt && maker.harness.making == nil && maker.person.hands?.thing == nil)
        #expect(simd_distance(maker.harness.axe.simdTransform.columns.3, maker.harness.hung.columns.3) < 1e-5)
        #expect(simd_distance(maker.harness.axe.simdTransform.columns.1, maker.harness.hung.columns.1) < 1e-5)
        let took = Double(try #require(maker.looks.lastIndex { $0.making != nil })) * Handy.frame
        #expect((4.0...6.0).contains(took), "\(took) s")
    }

    /// **Whoever walks off in the middle has it all the same**, because it is theirs: it was written down when they
    /// were asked. What there is of it is whole by the time that it is on their back, and nothing is left in the air.
    @Test(arguments: Person.Who.allCases) func whoWalksOffHasItAllTheSame(_ who: Person.Who) throws {
        for after in [0.1, 0.4, 0.6, 0.75, 0.9, 1.2, 1.5, 2.4, 3.6, 4.2, 4.6] {
            let maker = try Maker(who)
            maker.person.perform(.make)
            for _ in 0..<Int(after / Handy.frame) { maker.step() }
            maker.person.leave()
            var speed = 0.0
            for _ in 0..<150 {
                speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                maker.step(at: speed)
            }
            #expect(!maker.isAtIt && maker.chip == nil && maker.person.hands?.thing == nil && maker.harness.making == nil, "after \(after) s")
            #expect(maker.looks.last!.isShown && simd_distance(maker.harness.axe.simdTransform.columns.3, maker.harness.hung.columns.3) < 1e-5, "after \(after) s it is not on their back")
            // As their chest has it. The rest of them is up at once, and it goes along with that.
            let shown = maker.looks.filter(\.isShown), chest = maker.somebody.bone("Spine2")
            func end(_ look: Maker.Look) -> SIMD3<Float> { look.look.joints.turns[chest].inverse.act(look.axe(Axe.head) - look.look.joints.places[chest]) }
            for (was, now) in zip(shown, shown.dropFirst()) where was.making != nil && now.making != nil {
                let step = simd_distance(end(now), end(was))
                #expect(step < 0.10, "after \(after) s it goes \(step) m in one picture")
            }
        }
    }

    /// Nor is there anything left of it if they pass out, or are somewhere else all at once.
    @Test func nothingOfItIsLeftBehind() throws {
        for after in [0.4, 0.75, 1.0, 2.0, 4.4] {
            for isAtOnce in [false, true] {
                let maker = try Maker(.woman)
                maker.person.perform(.make)
                for _ in 0..<Int(after / Handy.frame) { maker.step() }
                if isAtOnce { maker.person.getUp() } else { maker.person.perform(.fall) }
                for _ in 0..<90 { maker.step() }
                #expect(maker.chip == nil && maker.harness.making == nil && maker.person.hands?.thing == nil, "after \(after) s")
                #expect(simd_distance(maker.harness.axe.simdTransform.columns.3, maker.harness.hung.columns.3) < 1e-5, "after \(after) s")
            }
        }
    }
}
