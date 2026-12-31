import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody who pulls a plant out of the ground, picture by picture.
@MainActor
struct PullingTests {
    /// How high the right palm is over where the stalks come out of the ground.
    private func high(_ look: Handy.Look) -> Float { look.palms[0].y - Handy.spot(for: .pull, Handy.usual, 0).y }
    private func at(_ time: Double, _ looks: [Handy.Look]) throws -> Handy.Look { try #require(looks.first { $0.time > time - 1e-3 }) }

    /// **Both of them are round the stalks**, one beside the other, near their feet and farther off, on the flat and on a slope.
    @Test(arguments: Person.Who.allCases) func bothHandsAreRoundTheStalks(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (away, slope) in [(0.45, 0), (Handy.usual, 0), (0.85, 0), (Handy.usual, 0.3), (Handy.usual, -0.3)] as [(Float, Float)] {
            somebody.slope = slope
            let looks = try somebody.go(.pull, away, seconds: 1.6), there = try at(0, looks), closed = try at(0.15, looks), spot = Handy.spot(for: .pull, away, away * slope)
            for (palm, side) in [(0, -1), (1, 1)] as [(Int, Float)] {
                #expect(simd_distance(there.palms[palm], spot + SIMD3(side * Pulling.wide, Pulling.high, 0)) < (away < Handy.usual ? 0.075 : 0.04), "palm \(palm) is \(there.palms[palm] - spot) from it, \(away) m away, rising \(slope)")
            }
            // They close round them.
            for hand in 0...1 { #expect(simd_distance(there.tips[hand], there.palms[hand]) > simd_distance(closed.tips[hand], closed.palms[hand]) * 1.3) }
        }
    }

    /// **It does not want to come.** Twice they tug at it, and it gives a little and goes back. Then it comes all at once.
    @Test(arguments: Person.Who.allCases) func itHoldsOutTwiceAndThenItComes(_ who: Person.Who) throws {
        let looks = try Handy(who).go(.pull, seconds: 4), low = high(try at(0, looks)), held = looks.filter { $0.time >= 0 && $0.time <= Pulling.gives - 0.15 }.map { high($0) - low }
        let tops = held.indices.dropFirst().dropLast().filter { held[$0] > held[$0 - 1] && held[$0] >= held[$0 + 1] && held[$0] > 0.012 }
        #expect(tops.count == 2, "\(held)")
        #expect(held.max()! < 0.06 && tops.allSatisfy { top in held[top...].contains { $0 < 0.008 } })
        let before = high(try at(Pulling.gives, looks)) - low, after = high(try at(Pulling.up, looks)) - low
        #expect(before < 0.07 && after > 0.35, "\(before) \(after)")
        // As fast as an arm can that something has given way to.
        let fastest = zip(looks, looks.dropFirst()).filter { $0.0.time >= Pulling.gives && $0.0.time < Pulling.up }.map { simd_distance($0.palms[0], $1.palms[0]) / Float(Handy.frame) }.max()!
        #expect((1.2...4.5).contains(fastest), "\(fastest) m/s")
    }

    /// Nobody pulls with their hands alone.
    @Test(arguments: Person.Who.allCases) func theyPutTheirBackIntoIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.pull, seconds: 4), chest = somebody.bone("Spine2")
        func over(_ time: Double) throws -> Float { let up = try at(time, looks).joints.turns[chest].act(SIMD3(1, 0, 0)); return atan2(up.z, up.y) }
        let between = try over((Pulling.tugs[0] + Pulling.tugs[1]) / 2), most = try Pulling.tugs.map { try over($0) }, last = try over(Pulling.gives)
        #expect(most.allSatisfy { $0 < between - 0.05 } && last < between - 0.1, "\(most) \(between) \(last)")
        // Their arms are long enough for that, and their hands do not slip off it.
        let spot = Handy.spot(for: .pull, Handy.usual, 0), off = looks.filter { $0.time >= 0.05 && $0.time <= Pulling.gives }.map { simd_length(SIMD2($0.palms[0].x + Pulling.wide - spot.x, $0.palms[0].z - spot.z)) }.max()!
        #expect(off < 0.035, "\(off) m from where it grows")
    }

    /// **Nobody has their head in the leaves.** Those are up to 40 cm high, and it is over them, and higher than their hips. Nor do they hang it: they see what they do from
    /// under their brows.
    @Test(arguments: Person.Who.allCases) func theirHeadStaysOverIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), skull = somebody.bone("Head")
        for away in [0.6, Handy.usual, 0.85] as [Float] {
            // They still stand upright in the first of them.
            let all = try somebody.go(.pull, away, seconds: 2), level = all[0].joints.turns[skull].inverse, looks = all.filter { $0.time >= -0.2 && $0.time <= Pulling.gives }
            let head = looks.map { $0.joints.places[somebody.bone("Head")].y }.min()!, hips = looks.map { $0.joints.places[somebody.bone("Pelvis")].y }.max()!
            let down = looks.map { asin(-($0.joints.turns[skull] * level).act(SIMD3(0, 0, 1)).y) }.max()!
            #expect(head > 0.55 && head > hips - 0.05 && down < 1.1, "their head is \(head) m over the ground, and their hips \(hips), \(away) m away, and it is turned down by \(down)")
        }
    }

    /// Then it is in front of them, and the left hand is at the root, and takes it round to the sack.
    @Test(arguments: Person.Who.allCases) func theLeftHandTakesTheRoot(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.pull, seconds: 4), neck = somebody.bone("Neck")
        for time in [Pulling.up + 0.05, Pulling.off] {
            let look = try at(time, looks), front = look.palms[0] - look.joints.places[neck]
            #expect(front.z > 0.28 && abs(front.x) < 0.16 && (-0.5 ... -0.15).contains(front.y), "\(front) from their neck after \(time) s")
        }
        let there = try at(Pulling.off, looks), under = there.palms[0] - there.palms[1]
        #expect(abs(under.y - Pulling.under) < 0.03 && hypot(under.x, under.z) < 0.05, "\(under)")
        let last = try at(Pulling.seconds, looks), hip = last.joints.places[somebody.bone("Pelvis")]
        #expect(last.palms[1].z < hip.z + 0.05 && last.palms[1].x > hip.x, "\(last.palms[1] - hip) from their hip")
        // It is open on its way down to the root, and closed from there to the sack.
        func open(_ time: Double) throws -> Float { let look = try at(time, looks); return simd_distance(look.tips[1], look.palms[1]) }
        let wide = try open((Pulling.up + Pulling.root) / 2), closed = try [Pulling.off, Pulling.flung, Pulling.seconds - 0.1].map(open)
        #expect(closed.allSatisfy { $0 < wide * 0.6 }, "\(closed) of \(wide)")
    }

    /// The rest of it goes: to their right, and not straight up or into their face.
    @Test(arguments: Person.Who.allCases) func theRestGoesAside(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.pull, seconds: 4), one = try at(Pulling.flung - Handy.frame, looks), next = try at(Pulling.flung, looks), way = (next.palms[0] - one.palms[0]) / Float(Handy.frame)
        #expect(way.x < -0.9 && abs(way.y) < 1.2 && simd_length(way) < 4, "\(way) m/s")
        // Nobody throws with nothing but their arm: their chest goes round after it.
        let chest = somebody.bone("Spine2")
        func round(_ time: Double) throws -> Float { let ahead = try (at(time, looks).joints.turns[chest] * looks[0].joints.turns[chest].inverse).act(SIMD3(0, 0, 1)); return atan2(ahead.x, ahead.z) }
        let (before, then) = (try round(Pulling.off), try round(Pulling.flung - 0.12))
        #expect(then < before - 0.05, "\(before) to \(then)")
    }

    /// Where the stalks are, for whoever draws the plant: where they came out of the ground as long as nobody has pulled, then wherever that hand is, and nowhere once it has
    /// let go of them.
    @Test func theStalksGoWithTheRightHand() throws {
        let somebody = try Handy(.woman), spot = Handy.spot(for: .pull, Handy.usual, 0)
        somebody.stand()
        somebody.person.perform(.pull)
        var held: [(time: Double, at: SIMD3<Float>, turn: simd_quatf)] = [], palms: [SIMD3<Float>] = []
        for _ in 0..<240 {
            somebody.step(aim: somebody.there(for: .pull).aim)
            guard let stalks = somebody.person.hands?.stalks else { continue }
            held.append((stalks.now, stalks.at, stalks.turn))
            palms.append(somebody.looks.last!.palms[0])
        }
        let first = try #require(held.first), last = try #require(held.last)
        #expect(first.time < 0.02 && abs(last.time - Pulling.flung) < 0.03)
        #expect(simd_distance(first.at, spot) < 0.04 && min(first.turn.angle, 2 * .pi - first.turn.angle) < 0.05, "\(first)")
        // About as far from the palm as they took it.
        let off = zip(held, palms).map { simd_distance($0.at, $1) }
        #expect(off.max()! - off.min()! < 0.015 && abs(off[0] - Pulling.high) < 0.04, "\(off.min()!) to \(off.max()!)")
        // It stays more or less upright until it goes aside. Then it goes over with their hand.
        func tilted(_ turn: simd_quatf) -> Float { acos(min(turn.act(SIMD3(0, 1, 0)).y, 1)) }
        let upright = held.filter { $0.time < Pulling.off }.map { tilted($0.turn) }.max()!
        #expect(upright < 0.6 && tilted(last.turn) > upright + 0.2, "\(upright) and \(tilted(last.turn))")
    }

    /// Whoever walks off before it has come leaves it be. Afterwards they have it, and take the root along.
    @Test(arguments: [(0.5, false), (1.6, true)]) func whoWalksOff(after time: Double, hasIt: Bool) throws {
        let somebody = try Handy(.man)
        somebody.stand()
        somebody.person.perform(.pull)
        repeat { somebody.step(aim: somebody.there(for: .pull).aim) } while (somebody.person.hands?.stalks?.now ?? -1) < time && somebody.looks.count < 300
        somebody.person.leave()
        #expect(somebody.person.hands?.isAtWork == hasIt)
        somebody.step(at: 1)
        #expect((somebody.person.hands?.stalks != nil) == hasIt)
        for _ in 0..<120 { somebody.step(at: 2.8) }
        #expect(somebody.person.hands?.isAtWork == false && somebody.person.hands?.stalks == nil)
    }
}
