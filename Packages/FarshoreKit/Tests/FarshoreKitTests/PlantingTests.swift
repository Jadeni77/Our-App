import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody who sets a root into the ground, picture by picture.
@MainActor
struct PlantingTests {
    private func at(_ time: Double, _ looks: [Handy.Look]) throws -> Handy.Look { try #require(looks.first { $0.time > time - 1e-3 }) }
    /// Where they do that: as near and as far off as they get down for it (`PlayerNode`), on the flat and on a slope.
    private static let places: [(away: Float, slope: Float)] = [(0.6, 0), (Handy.usual, 0), (0.85, 0), (Handy.usual, 0.3), (Handy.usual, -0.3)]

    /// From when to when they draw the earth over it, both of the times.
    private static let draws = zip([Planting.Stage.out, .outAgain], Planting.draws).map { stage, to in (from: Planting.both.first { $0.stage == stage }!.at, to: to) }

    /// How far the middle finger of the right hand and that of the left one is bent, all of its joints together.
    private func bent(_ look: Handy.Look, _ somebody: Handy) -> [Float] {
        ["R", "L"].map { side in
            let ways = ["Hand", "Finger2", "Finger21", "Finger22"].map { look.joints.turns[somebody.bone("\(side) \($0)")].act(SIMD3<Float>(1, 0, 0)) }
            return zip(ways, ways.dropFirst()).reduce(0) { $0 + acos(simd_clamp(simd_dot($1.0, $1.1), -1, 1)) }
        }
    }

    /// **It comes out of the sack in their left hand, and is in the ground when that lets go of it.** Before that and afterwards there is nothing in it.
    @Test(arguments: Person.Who.allCases) func theRootGoesFromTheSackIntoTheGround(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (away, slope) in Self.places {
            somebody.slope = slope
            let looks = try somebody.go(.plant, away, seconds: 4.2), held = looks.filter { $0.lie != nil }, first = try #require(held.first), last = try #require(held.last)
            #expect(abs(first.time - Planting.has) < 0.03 && abs(last.time - Planting.set) < 0.03 && held.count == looks.filter { $0.time >= first.time && $0.time <= last.time }.count, "\(first.time) to \(last.time)")
            let hip = first.joints.places[somebody.bone("Pelvis")], off = last.middle - Handy.spot(for: .plant, away, away * slope)
            #expect(first.middle.z < hip.z + 0.05 && first.middle.x > hip.x, "\(first.middle - hip) from their hip, \(away) m away, rising \(slope)")
            #expect(simd_length(SIMD2(off.x, off.z)) < 0.05 && (-0.09 ... 0).contains(off.y), "\(off) from the place, \(away) m away, rising \(slope)")
        }
    }

    /// It lies in their hand and nowhere else, as large as it is.
    @Test(arguments: Person.Who.allCases) func theyHaveHoldOfIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.plant), held = looks.filter { $0.lie != nil }
        let off = held.map { simd_distance($0.middle, $0.palms[1]) }, long = held.map { look in look.thing.map { simd_distance($0, look.middle) }.max()! }
        #expect(off.max()! < 0.055, "\(off.max()!) m from their palm")
        #expect(long.min()! > 0.06 && long.max()! - long.min()! < 0.002, "\(long.min()!) to \(long.max()!)")
        // Their fingers are round it, and open once it is in there.
        let round = bent(try at(0.2, looks), somebody)[1], after = bent(try at(Planting.set + 0.3, looks), somebody)[1]
        #expect(round > after + 0.7, "\(round) and then \(after)")
    }

    /// **They draw the earth over it from both sides, twice**: out with their hands, and in again along the ground.
    @Test(arguments: Person.Who.allCases) func theyDrawTheEarthOverIt(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (away, slope) in Self.places {
            somebody.slope = slope
            let looks = try somebody.go(.plant, away, seconds: 4), spot = Handy.spot(for: .plant, away, away * slope)
            for (from, to) in Self.draws {
                let out = try at(from, looks), over = try at(to, looks)
                for (palm, side) in [(0, -1), (1, 1)] as [(Int, Float)] {
                    let (a, b) = ((out.palms[palm].x - spot.x) * side, (over.palms[palm].x - spot.x) * side)
                    #expect(a > 0.17 && (0.04...0.12).contains(b), "palm \(palm) comes from \(a) to \(b), \(away) m away, rising \(slope)")
                }
                // With the earth before them, and not over it in the air.
                let high = looks.filter { $0.time >= from && $0.time <= to }.flatMap { look in look.palms.map { $0.y - $0.z * slope } }
                #expect(high.min()! > -0.01 && high.max()! < 0.13, "\(high.min()!) to \(high.max()!) over the ground, \(away) m away, rising \(slope)")
            }
        }
    }

    /// With open hands, both of them. As they were recorded they had one of them closed to a fist down there.
    @Test(arguments: Person.Who.allCases) func theirHandsAreOpen(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.plant, seconds: 4).filter { $0.time > Planting.set + 0.15 && $0.time < Planting.seconds }
        let most = looks.map { bent($0, somebody).max()! }.max()!
        #expect(looks.count > 100 && most < 1.9, "\(most)")
    }

    /// Then they pat it down: on it, up, and on it again, with both hands.
    @Test(arguments: Person.Who.allCases) func theyPatIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.plant, seconds: 4), spot = Handy.spot(for: .plant, Handy.usual, 0)
        let on = try Planting.pats.map { try at($0, looks) }, between = try at((Planting.pats[0] + Planting.pats[1]) / 2, looks)
        for palm in 0...1 {
            for look in on {
                let off = look.palms[palm] - spot
                #expect((0.04...0.13).contains(off.y) && simd_length(SIMD2(off.x, off.z)) < 0.12, "\(off)")
                #expect(between.palms[palm].y > look.palms[palm].y + 0.03)
            }
        }
    }

    /// Neither of them goes into the ground, but for the left one with the root and their fingertips into what is loose, and neither through the other.
    @Test(arguments: Person.Who.allCases) func theirHandsStayOutOfTheGround(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (away, slope) in Self.places {
            somebody.slope = slope
            let looks = try somebody.go(.plant, away, seconds: 4)
            let low = looks.filter { $0.time > Planting.set + 0.12 }.flatMap { look in (look.palms + look.tips).map { $0.y - $0.z * slope } }.min()!
            let near = looks.filter { $0.time > -0.3 }.map { simd_distance($0.palms[0], $0.palms[1]) }.min()!
            #expect(low > -0.05 && near > 0.09, "\(low) m from the ground, and \(near) from each other, \(away) m away, rising \(slope)")
        }
    }

    /// **The heap grows under their hands**: while they draw at it and at no other time, and all of it is there before they pat it.
    @Test func theHeapGrowsUnderTheirHands() {
        func heaped(_ time: Double) -> Double { Planting.heaped(by: time / Planting.seconds) }
        #expect(heaped(0) == 0 && heaped(Self.draws[0].from) == 0 && heaped(Planting.draws[1]) == 1 && heaped(Planting.seconds) == 1)
        #expect(heaped(Planting.draws[0]) == heaped(Self.draws[1].from) && (0.4...0.8).contains(heaped(Planting.draws[0])))
        let all = stride(from: 0.0, through: Planting.seconds, by: 0.02).map(heaped)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.08 })
        // The root is in there before there is any of it, and gone from their hand.
        #expect(!Planting.isSet(by: 0.35 / Planting.seconds) && Planting.isSet(by: Planting.set / Planting.seconds) && Planting.set < Self.draws[0].from)
        // And there is something to be heard when their hands are at it.
        #expect(Planting.noises.allSatisfy { noise in Planting.both.contains { abs($0.at - noise) < 0.07 } })
    }

    /// Whoever walks off has nothing in their hand any more, whether it is in the ground by then or not.
    @Test(arguments: [0.1, 1.1]) func whoWalksOff(after time: Double) throws {
        let somebody = try Handy(.woman)
        somebody.stand()
        somebody.person.perform(.plant)
        var isAt = -1.0
        repeat {
            somebody.step(aim: somebody.there(for: .plant).aim)
            if isAt >= 0 { isAt += Handy.frame } else if somebody.looks.last!.heard.isAtIt { isAt = 0 }
        } while isAt < time && somebody.looks.count < 300
        #expect((somebody.person.hands?.thing != nil) == (time < Planting.set))
        somebody.person.leave()
        for _ in 0..<120 { somebody.step(at: 2.8) }
        #expect(somebody.person.hands?.thing == nil && somebody.person.hands?.isAtWork == false)
    }
}
