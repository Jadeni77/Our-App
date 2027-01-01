import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody who sets up a trap or takes one apart: the clock that all of that goes by, and their hands, picture by picture.
///
/// What it is made of is in `TrapKitTests`, and what there is to be seen of it meanwhile in `TrapsTests`.
@MainActor @Suite struct TrappingTests {
    private static let trap = Trap(id: UUID(), place: Trap.Place(x: 0, z: 0, yaw: 0), since: .distantPast, isShut: false), there = SIMD2(0.0, Trap.front)

    // MARK: - One thing after the other

    /// **Every stick of it is put there once,** from the bottom up, two at a time, and by the one hand and the other in turn.
    @Test func everyStickIsPutThereOnce() {
        let steps = Trapping.steps
        #expect(steps.flatMap(\.sticks) == Array(0..<TrapKit.sticks.count), "and each pair on the one before")
        #expect(steps.enumerated().allSatisfy { $0.element.hand == $0.offset % 2 && ($0.element.palm.x > 0) == ($0.element.hand == 0) })
        #expect(steps.allSatisfy { $0.sticks.count <= 3 } && zip(steps, steps.dropFirst()).allSatisfy { $0.at < $1.at })
        // It is over the place where they go, and not in what stands there by then.
        #expect(steps.allSatisfy { step in step.sticks.allSatisfy { step.palm.y > TrapKit.sticks[$0].from.y + 0.04 } })
        #expect(Trapping.laid(by: 0) == .none && Trapping.laid(by: Trapping.seconds) == TrapRules.price)
    }

    /// Nobody lets go of what they have not got yet, and when they go down for something their hand has nothing left.
    @Test func everyHandHasWhatItLaysDown() {
        for hand in 0...1 {
            let own = Trapping.steps.filter { $0.hand == hand }, trips = Set(own.map(\.has)).sorted()
            #expect(own.allSatisfy { $0.at > $0.has + 0.2 } && trips.count == (own.count + 1) / 2, "they go there \(trips.count) times for \(own.count)")
            for (trip, next) in zip(trips, trips.dropFirst()) {
                let last = own.filter { $0.has == trip }.map { $0.at + Trapping.apart * Double($0.sticks.count - 1) }.max()!
                #expect(next > last + 0.1, "hand \(hand) is down there at \(next), and has had something until \(last)")
            }
        }
        #expect(Trapping.takes > Trapping.up && Trapping.prop > Trapping.takes)
    }

    /// **Nothing hangs in the air:** the cord comes when all of it is there, nobody lifts it before both hands are at it, and one of them has it until it stands.
    @Test func nothingHangsInTheAir() {
        let landed = Trapping.steps.map { $0.at + Trapping.fall + Trapping.apart * Double($0.sticks.count - 1) }.max()!
        #expect(landed <= Trapping.cord && Trapping.cord <= Trapping.holds && Trapping.holds < Trapping.lifts)
        func edge(_ hand: Int) -> (from: Double, to: Double) { let all = Trapping.ways[hand].filter { $0.place == .edge }; return (all[0].from, all[0].to) }
        #expect([0, 1].allSatisfy { edge($0).from <= Trapping.lifts && edge($0).to >= Trapping.up } && edge(1).to >= Trapping.prop + Trapping.fall)
        #expect(Trapping.angle(at: Trapping.lifts) == 0 && abs(Trapping.angle(at: Trapping.seconds) - TrapKit.open) < 1e-5)
        var last: Float = 0
        for now in stride(from: 0, through: Trapping.up, by: 0.01) { let angle = Trapping.angle(at: now); #expect(angle >= last - 1e-6); last = angle }
        // They lift it a little farther than in the end, or the stick would not go under there.
        #expect(Trapping.angle(at: Trapping.prop) > TrapKit.open * 1.02 && Trapping.free <= Trapping.seconds)
        for now in stride(from: Trapping.up, through: Trapping.seconds, by: 0.01) { #expect(Trapping.angle(at: now) >= TrapKit.open - 1e-5) }
    }

    /// What there is to hear of it comes when something lands, and when they lift it.
    @Test func itIsHeardWhenItLands() {
        let noises = Trapping.noises, lands = Trapping.steps.map { $0.at + Trapping.fall } + [Trapping.prop + Trapping.fall]
        #expect(noises.allSatisfy { $0.at > 0 && $0.at <= Trapping.seconds } && noises.filter { $0.what == .feed }.map(\.at) == lands)
        #expect(noises.filter { $0.what == .cord }.count == 1 && noises.filter { $0.what == .wood }.count == 1 && noises.count == lands.count + 2)
    }

    /// **What is on their back and what stands there is always the same together,** whether they set it up, or take it apart and get all of it back.
    @Test func whatTheyPutThereIsOffTheirBack() {
        let price = TrapRules.price
        var up = Errand.setting(Self.trap, from: Self.there, for: price), down = Errand.folding(Self.trap, from: Self.there, for: price), most = 0
        #expect(up.missing == .none - price && down.missing == price, "nobody has touched it")
        for now in stride(from: 0.0, through: Trapping.seconds, by: 0.05) {
            _ = (up.go(on: now / Trapping.seconds), down.go(on: now / Trapping.seconds))
            // By the book they have paid for it already, and have got back what they get of it.
            let back = Stock.none - up.missing, again = price - down.missing
            #expect(back + Trapping.laid(by: now) == price, "\(back) on their back at \(now)")
            #expect(again + Trapping.laid(by: Trapping.seconds - now) == price, "\(again) on their back at \(now)")
            most = max(most, back.wood)
        }
        #expect(up.missing == .none && down.missing == .none && most > 3)
    }
    /// With a full back they get only some of it. There is never more on it than they have by then.
    @Test func theyCarryNoMoreThanTheyGet() {
        var down = Errand.folding(Self.trap, from: Self.there, for: Stock(wood: 2))
        var last = 0
        for now in stride(from: 0.0, through: Trapping.seconds, by: 0.05) {
            _ = down.go(on: now / Trapping.seconds)
            let has = 2 - down.missing.wood
            #expect(has >= last && has <= 2)
            last = has
        }
        #expect(last == 2)
    }

    // MARK: - Their hands

    private static let acts: [(name: String, act: Person.Act)] = [("up", .set), ("apart", .fold)]
    private func at(_ time: Double, _ looks: [Handy.Look]) throws -> Handy.Look { try #require(looks.first { $0.time > time - 1e-3 }) }
    /// In the space of the trap.
    private func own(_ spot: SIMD3<Float>) -> SIMD3<Float> { simd_make_float3(Handy.trap.inverse * SIMD4(spot, 1)) }

    /// **A hand is where something is as long as it is at that:** beside their knee, over the next two, on the front of the cage all the way up, and on the stick that goes under it.
    @Test(arguments: Person.Who.allCases) func theirHandsAreWhereItIs(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (name, act) in Self.acts {
            let looks = try somebody.go(act, seconds: Trapping.seconds + 3)
            var far: [String] = []
            for hand in 0...1 {
                for (from, to, place) in Trapping.ways[hand] {
                    for time in stride(from: from, through: to, by: 0.04) {
                        let look = try at(act == .set ? time : Trapping.seconds - time, looks), by = act == .set ? look.time : Trapping.seconds - look.time
                        let off = simd_distance(own(look.palms[hand]), Trapping.palm(place, hand, at: by))
                        if off > 0.04 { far.append("hand \(hand) is \(off) m from \(place) at \(time)") }
                    }
                }
            }
            #expect(far.isEmpty, "\(who), \(name): \(far.count), \(far.prefix(4))")
        }
    }

    /// **They move like somebody who has done it before:** no hand jumps or gives a start, no elbow bends the wrong way, and neither hand goes through the other.
    @Test(arguments: Person.Who.allCases) func theyMoveLikePeople(_ who: Person.Who) throws {
        for (what, act) in Self.acts {
            let somebody = try Handy(who), looks = try somebody.go(act, seconds: Trapping.seconds + 7), name = "\(who), \(what)"
            for (joint, hard) in [("R Hand", 0.03), ("L Hand", 0.03), ("R Forearm", 0.03), ("L Forearm", 0.03), ("Pelvis", 0.006), ("Head", 0.01)] as [(String, Float)] {
                let places = looks.map { $0.joints.places[somebody.bone(joint)] }, steps = zip(places, places.dropFirst()).map { $1 - $0 }, jerks = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
                let fast = steps.map { simd_length($0) }.max()!, worst = jerks.indices.max { jerks[$0] < jerks[$1] }!
                #expect(fast < 0.09 && jerks[worst] < hard, "\(name): the \(joint) goes \(fast) m in a picture, and jerks by \(jerks[worst]) after \(looks[worst].time) s")
            }
            var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
            for look in looks {
                for side in ["R", "L"] {
                    let turn = look.joints.turns[somebody.bone(side + " UpperArm")].inverse * look.joints.turns[somebody.bone(side + " Forearm")], angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                    aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                    bent = (min(bent.least, angle), max(bent.most, angle))
                }
            }
            #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.7, "\(name): an elbow bends by \(bent), and \(aside) aside")
            let near = looks.map { simd_distance($0.palms[0], $0.palms[1]) }.min()!
            #expect(near > 0.12, "\(name): their palms are \(near) m from each other")
            // **Over it they lean once:** their head does not go down and up again with each of their hands.
            let heads = looks.filter { $0.time > 0.1 && $0.time < Trapping.seconds - 0.1 }.map { $0.joints.places[somebody.bone("Head")] }
            let gone = zip(heads, heads.dropFirst()).map { simd_distance($0, $1) }.reduce(0, +)
            #expect(gone > 0.3 && gone < 1.7, "\(name): their head goes \(gone) m")
            #expect(somebody.person.hands?.isAtWork == false && somebody.person.isBusy == false, "\(name) is over")
        }
    }

    /// **It comes up before them, and not through them.** Nor do they have a foot or a knee in it.
    @Test(arguments: Person.Who.allCases) func itDoesNotGoThroughThem(_ who: Person.Who) throws {
        let somebody = try Handy(who), flesh = Flesh(somebody), looks = try somebody.go(.set, seconds: Trapping.seconds + 3)
        var near = (off: Float.infinity, name: "", time: 0.0)
        for time in stride(from: 0.5, through: Trapping.seconds, by: 0.3) {
            let look = try at(time, looks), up = Handy.trap * TrapKit.raised(Trapping.angle(at: time)), there = Trapping.steps.filter { $0.at + Trapping.fall < time }.flatMap(\.sticks)
            for n in there {
                let ends = [TrapKit.sticks[n].from, TrapKit.sticks[n].to].map { simd_make_float3(up * SIMD4($0, 1)) }, found = flesh.apart(look, ends[0], ends[1])
                if found.off < near.off { near = (found.off, found.name, time) }
            }
            for name in ["R Toe0", "L Toe0", "R Calf", "L Calf"] {
                let joint = own(look.joints.places[somebody.bone(name)])
                #expect(joint.z > Float(Trap.half) + 0.03, "\(who): the \(name) is at \(joint) at \(time)")
            }
        }
        #expect(near.off > 0.03, "\(who): it is \(near.off) m from their \(near.name) at \(near.time)")
    }

    /// Whoever walks off in the middle of it lets go of it, and their arms swing as they always do.
    @Test(arguments: Person.Who.allCases) func whoWalksOffLetsGoOfIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), names = ["R Hand", "L Hand", "R Forearm", "L Forearm"], joints = names.map(somebody.bone)
        for (what, act) in Self.acts {
            for part in [0.1, 0.35, 0.6, 0.85] {
                somebody.stand()
                somebody.person.perform(act)
                for _ in 0..<Int((Trapping.seconds * part + 0.8) / Handy.frame) { somebody.step(aim: somebody.there(for: act).aim) }
                somebody.person.leave()
                var speed = 0.0
                for _ in 0..<80 {
                    speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                    somebody.step(at: speed)
                }
                for (joint, name) in zip(joints, names) {
                    let places = somebody.looks.map { $0.joints.places[joint] }, steps = zip(places, places.dropFirst()).map { $1 - $0 }
                    let fast = steps.map { simd_length($0) }.max()!, jerk = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }.max()!
                    #expect(fast < 0.16 && jerk < 0.08, "\(who), off after \(part) of \(what): the \(name) goes \(fast) m in a picture, and jerks by \(jerk)")
                }
                #expect(somebody.person.hands?.isAtWork == false)
            }
        }
    }
}
