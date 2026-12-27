import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody with a log: off the ground, onto their shoulder, along with it, and out of their hands again.
///
/// How they get to where it lies, and where it goes, is in `HaulingTests`.
@MainActor
struct CarryingTests {
    private static let name = LogName(tree: 7, n: 0)
    /// Whether the fingers of a hand lie on it whose tips are so far off its bark, in metres, down the middle of them. The thumb
    /// comes first: next to it the bark bulges here and there, and it goes a little into that.
    private func lieOnIt(_ tips: [Float]) -> Bool {
        tips.count == 5 && tips[0] > -0.012 && tips[1...].allSatisfy { $0 > -0.002 } && tips.allSatisfy { $0 < 0.018 }
    }
    /// Whether palms are on it that are so far off its bark. They give a little. Over the stump of a branch a hand does not lie flat.
    private func areOnIt(_ palms: [Float]) -> Bool {
        palms.count > 1 && palms.allSatisfy { $0 > -0.03 && $0 < 0.005 } && palms.filter { $0 > -0.022 && $0 < -0.008 }.count * 10 >= palms.count * 8
    }

    /// Somebody at a log of a tree that is so big, who has just got their hands on it.
    private func hands(_ who: Person.Who, on size: Double, yaw: Double = 1.4, on terrain: Terrain = Ground.flat()) throws -> Yard {
        let yard = try Yard(who, [try Yard.log(size, at: 32.05, 33.1, yaw: yaw, on: terrain)], on: terrain)
        yard.player.see(to: .lifting(try #require(yard.logs[Self.name]), from: try yard.stand(at: Self.name)))
        yard.go(6) { yard.player.carried != nil }
        try #require(yard.player.carried == Self.name)
        yard.go(Yard.frame)
        return yard
    }

    /// **Both of their hands are on the bark, from when it leaves the ground until it is on their shoulder**, and
    /// nothing of them is in it on the way: not their knees, not their chest, and not their head.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func theyLiftIt(_ who: Person.Who, _ size: Double) throws {
        let yard = try hands(who, on: size)
        var n = 0, palms: [Float] = []
        while yard.player.shouldered == nil, n < 200 {
            let look = try #require(yard.look)
            // The right one lets go of it when it is up there.
            if n < 105, n % 5 == 0 {
                let tips = look.tips.map { $0.map(look.bark) }
                palms += look.palms.map(look.bark)
                if n > 10 { #expect(tips.allSatisfy(lieOnIt), "their fingers are \(tips) off it, \(n) pictures after") }
            }
            if n % 7 == 0 {
                let near = look.nearest
                for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it, \(n) pictures after") }
            }
            yard.go(Yard.frame)
            n += 1
        }
        #expect((110...130).contains(n), "after \(n) pictures")
        #expect(areOnIt(palms), "their palms are \(palms) off it")
    }

    /// **Nobody's arms get any longer**: getting up with it they do not get anywhere without it. It counts most where it lies
    /// farther down than they stand.
    @Test(arguments: Person.Who.allCases, [-0.35, 0.35]) func itHangsFromTheirArms(_ who: Person.Who, _ rise: Double) throws {
        let yard = try hands(who, on: 1.97, on: Ground.drawn { _, z in 40 + rise * z })
        var palms: [Float] = []
        for _ in 0..<21 {
            let look = try #require(yard.look)
            palms += look.palms.map(look.bark)
            yard.go(5 * Yard.frame)
        }
        #expect(areOnIt(palms), "their palms are \(palms) off it")
    }

    /// **It lies on their left shoulder, beside their head**, which is out of its way, and about level, whichever of its ends is in
    /// front. The right hand swings as they walk, and the left one stays where it is.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func theyWalkWithIt(_ who: Person.Who, _ size: Double) throws {
        for yaw in [1.4, 1.4 + .pi] {
            let yard = try hands(who, on: size, yaw: yaw)
            yard.go(5) { yard.player.shouldered != nil }
            yard.go(1.5, input: SIMD2(0, 1))
            var swing: (low: Float, high: Float) = (9, -9), palms: [Float] = []
            for n in 0..<75 {
                yard.go(Yard.frame, input: SIMD2(0, 1))
                let look = try #require(yard.look), left = look.joint("L UpperArm"), along = look.along
                swing = (min(swing.low, look.palms[0].z), max(swing.high, look.palms[0].z))
                #expect(abs(along.y) < 0.2 && abs(along.z) > 0.95 && (along.z > 0) == (yaw > 3), "it goes \(along)")
                #expect((0.0...0.16).contains(look.off(left)), "it is \(look.off(left)) off their shoulder")
                #expect(look.tilt > 0.13, "their head is over by \(look.tilt)")
                if n % 15 == 0 {
                    let near = look.nearest, tips = look.tips[1].map(look.bark)
                    palms.append(look.bark(look.palms[1]))
                    #expect(lieOnIt(tips), "their fingers are \(tips) off it")
                    for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it") }
                    #expect(near[.head]! < 0.12 && near[.body]! < 0.02, "it is off their shoulder")
                }
            }
            #expect(areOnIt(palms), "their left palm is \(palms) off it")
            #expect(swing.high - swing.low > 0.12, "their right hand goes \(swing.high - swing.low) m to and fro")
        }
    }

    /// **They feel it come down on their shoulder**: their knees give, and they stay a little lower for as long as they have it.
    @Test(arguments: Person.Who.allCases) func theirKneesGiveUnderIt(_ who: Person.Who) throws {
        /// How high their hips are in every picture of the next seconds.
        func hips(_ yard: Yard, _ seconds: Double) throws -> [Float] {
            let person = try #require(yard.player.person), pelvis = person.bones[person.figure.bone("Pelvis")!]
            var all: [Float] = []
            yard.go(seconds) { all.append(pelvis.simdWorldPosition.y); return false }
            return all
        }
        let without = try Yard(who), high = try #require(try hips(without, 2).last)
        let yard = try hands(who, on: 1.97)
        yard.go(1.7)
        let down = try #require(try hips(yard, 0.7).min()), after = try #require(try hips(yard, 1.5).last)
        #expect(high - after > 0.01 && high - after < 0.05, "they stand \(high - after) m lower with it")
        #expect(after - down > 0.02 && after - down < 0.06, "their knees give by \(after - down) m")
    }

    /// **It is heavy**: it goes up with their back, and nowhere is it somewhere else all at once, or turned round.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func itNeverJumps(_ who: Person.Who, _ size: Double) throws {
        let yard = try hands(who, on: size), node = try #require(yard.logs.childNodes.first)
        let lay = try #require(yard.logs[Self.name]).lie
        #expect(simd_distance(node.simdTransform.columns.3, lay.columns.3) < 0.01, "it is \(simd_distance(node.simdTransform.columns.3, lay.columns.3)) m from where it lay")
        var before = node.simdWorldTransform, most: (speed: Float, turn: Float) = (0, 0)
        func see() {
            let now = node.simdWorldTransform, turn = simd_dot(simd_normalize(simd_make_float3(now.columns.0)), simd_normalize(simd_make_float3(before.columns.0)))
            most = (max(most.speed, simd_distance(now.columns.3, before.columns.3) / Float(Yard.frame)), max(most.turn, acos(min(max(turn, -1), 1)) / Float(Yard.frame)))
            before = now
        }
        yard.go(3) { see(); return false }
        #expect(most.speed > 0.8 && most.speed < 2.2 && most.turn < 4, "\(most.speed) m/s, and \(most.turn) round")
        // Along, round, and to a stop.
        most = (0, 0)
        yard.go(2, input: SIMD2(0, 1)) { see(); return false }
        yard.heading += 2
        yard.go(2, input: SIMD2(0, 1)) { see(); return false }
        yard.go(1) { see(); return false }
        #expect(most.speed < 3.2 && most.turn < 4, "\(most.speed) m/s, and \(most.turn) round")
    }

    /// **They let go of it in front of them, and it is on its way there already**: down, or out over the stones of a fire. It lies
    /// across then, with its thinner end where that was when they lifted it, and where they say it is. And their hands are beside
    /// them again.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func theyLetGoOfIt(_ who: Person.Who, _ size: Double) throws {
        for (way, yaw) in [(Carrying.Way.down, 1.4), (.onFire, 1.4), (.down, 1.4 + .pi)] {
            let yard = try hands(who, on: size, yaw: yaw)
            yard.go(3)
            let still = try #require(yard.look?.joint("Pelvis"))
            yard.player.getRid(way)
            var last = try #require(yard.look), before = last, n = 0, low = still.y, thin: Float = 0, palms: [Float] = []
            while let look = yard.look, n < 200 {
                if n % 6 == 0 {
                    let near = look.nearest
                    for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it, \(n) pictures after") }
                }
                if n > 25, n % 4 == 0 { palms += look.palms.map(look.bark) }
                (before, last, low) = (last, look, min(low, look.joint("Pelvis").y))
                if let said = yard.player.thinWay, let node = yard.node { thin = simd_dot(said, simd_normalize(simd_make_float3(node.simdTransform.columns.0))) }
                yard.go(Yard.frame)
                n += 1
            }
            let speed = (last.middle - before.middle) / Float(Yard.frame), isThinLeft = last.along.x > 0
            #expect(abs(Double(n) * Yard.frame - Carrying.letsGo) < 0.04, "after \(n) pictures")
            #expect(last.middle.z > 0.35 && abs(last.middle.x) < 0.2 && abs(last.along.x) > 0.95 && isThinLeft == (yaw < 3), "at \(last.middle), along \(last.along)")
            #expect(areOnIt(palms), "their palms are \(palms) off it")
            #expect(thin > 0.95, "its thinner end is not where they say: \(thin)")
            if way == .down { #expect(speed.y < -0.8 && speed.z > 0 && last.middle.y < 1.2, "\(speed)") } else { #expect(speed.z > 1.4 && speed.y > -0.6, "\(speed)") }
            #expect(still.y - low > (way == .down ? 0.06 : 0.025), "they bend their knees by \(still.y - low) m for it")
            yard.go(1.5)
            #expect(!yard.player.isHauling && yard.look == nil && yard.player.person?.hands?.isAtWork == false)
        }
    }

    /// Nobody looks through a log: with one beside their head they look to their left past it, and as far to their right as ever.
    @Test func theyLookPastIt() throws {
        func turned(_ gaze: Double, with log: Bool) throws -> Float {
            let yard = log ? try hands(.woman, on: 1.97) : try Yard(.woman)
            yard.go(3)
            yard.heading = yard.player.facing + gaze
            yard.go(2)
            let person = try #require(yard.player.person), head = person.bones[person.figure.bone("Head")!]
            // Which way their face looks, in their own space.
            let look = person.node.simdConvertVector(head.simdConvertVector(SIMD3(0, 1, 0), to: nil), from: nil)
            return atan2(look.x, look.z)
        }
        let (left, right) = (try turned(0.9, with: true), try turned(-0.9, with: true)), (freeLeft, freeRight) = (try turned(0.9, with: false), try turned(-0.9, with: false))
        #expect(abs(left) < abs(freeLeft) - 0.3 && abs(right - freeRight) < 0.25)
    }
}
