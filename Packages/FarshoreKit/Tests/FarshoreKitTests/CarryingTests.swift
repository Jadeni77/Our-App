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

    /// Somebody at a log of a tree that is so big, who has just got their hands on it.
    private func hands(_ who: Person.Who, on size: Double, yaw: Double = 1.4) throws -> Yard {
        let yard = try Yard(who, [try Yard.log(size, at: 32.05, 33.1, yaw: yaw)])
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
        var n = 0
        while yard.player.shouldered == nil, n < 200 {
            let look = try #require(yard.look), off = look.palms.map(look.off)
            // The right one lets go of it when it is up there.
            if n < 105 { #expect(off.allSatisfy { abs($0) < 0.045 }, "their palms are \(off) off it, \(n) pictures after") }
            if n % 7 == 0 {
                let near = look.nearest
                for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it, \(n) pictures after") }
            }
            yard.go(Yard.frame)
            n += 1
        }
        #expect((110...130).contains(n), "after \(n) pictures")
    }

    /// **It lies on their left shoulder, beside their head**, and about level, whichever of its ends is in front.
    /// The right hand swings as they walk, and the left one stays where it is.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func theyWalkWithIt(_ who: Person.Who, _ size: Double) throws {
        for yaw in [1.4, 1.4 + .pi] {
            let yard = try hands(who, on: size, yaw: yaw)
            yard.go(5) { yard.player.shouldered != nil }
            yard.go(1.5, input: SIMD2(0, 1))
            var swing: (low: Float, high: Float) = (9, -9)
            for n in 0..<75 {
                yard.go(Yard.frame, input: SIMD2(0, 1))
                let look = try #require(yard.look), left = look.joint("L UpperArm"), along = look.along
                swing = (min(swing.low, look.palms[0].z), max(swing.high, look.palms[0].z))
                #expect(abs(look.off(look.palms[1])) < 0.045, "their left palm is \(look.off(look.palms[1])) off it")
                #expect(abs(along.y) < 0.2 && abs(along.z) > 0.95 && (along.z > 0) == (yaw > 3), "it goes \(along)")
                #expect((0.0...0.16).contains(look.off(left)), "it is \(look.off(left)) off their shoulder")
                if n % 15 == 0 {
                    let near = look.nearest
                    for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it") }
                    #expect(near[.head]! < 0.12 && near[.body]! < 0.02, "it is off their shoulder")
                }
            }
            #expect(swing.high - swing.low > 0.12, "their right hand goes \(swing.high - swing.low) m to and fro")
        }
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
    /// across then, with its thinner end where that was when they lifted it. And their hands are beside them again.
    @Test(arguments: Person.Who.allCases, Yard.sizes) func theyLetGoOfIt(_ who: Person.Who, _ size: Double) throws {
        for (way, yaw) in [(Carrying.Way.down, 1.4), (.onFire, 1.4), (.down, 1.4 + .pi)] {
            let yard = try hands(who, on: size, yaw: yaw)
            yard.go(3)
            let still = try #require(yard.look?.joint("Pelvis"))
            yard.player.getRid(way)
            var last = try #require(yard.look), before = last, n = 0, low = still.y
            while let look = yard.look, n < 200 {
                if n % 6 == 0 {
                    let near = look.nearest
                    for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.045, "their \(part) is \(near[part]!) off it, \(n) pictures after") }
                }
                if n > 25 { #expect(look.palms.allSatisfy { abs(look.off($0)) < 0.05 }, "their palms are \(look.palms.map(look.off)) off it, \(n) pictures after") }
                (before, last, low) = (last, look, min(low, look.joint("Pelvis").y))
                yard.go(Yard.frame)
                n += 1
            }
            let speed = (last.middle - before.middle) / Float(Yard.frame), isThinLeft = last.along.x > 0
            #expect(abs(Double(n) * Yard.frame - Carrying.letsGo) < 0.04, "after \(n) pictures")
            #expect(last.middle.z > 0.35 && abs(last.middle.x) < 0.2 && abs(last.along.x) > 0.95 && isThinLeft == (yaw < 3), "at \(last.middle), along \(last.along)")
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
