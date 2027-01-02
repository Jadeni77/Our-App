import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody's rod, held still or swung, and what its cord makes of that. The sea is at 0, and they stand 30 cm over it.
private struct Swung {
    var cord: Cord
    /// Where the lower end of the rod is, and which way it goes from there.
    var end = SIMD3<Float>(-0.1, 1.3, 0.16), along = simd_normalize(SIMD3<Float>(0.05, 0.74, 0.67))
    private(set) var seen: [Cord] = []
    private(set) var hasLanded: [Int] = []
    let frame: Float

    var lie: simd_float4x4 {
        var lie = simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: along))
        lie.columns.3 = SIMD4(end, 1)
        return lie
    }
    init(every frame: Float = 1 / 60) {
        self.frame = frame
        cord = Cord()
        for _ in 0..<3 { _ = cord.step(frame, rod: lie, .rod) }
    }
    mutating func step(_ what: Cord.End, hard: Float = 0) {
        if cord.step(frame, rod: lie, what, hard: hard) { hasLanded.append(seen.count) }
        seen.append(cord)
    }
    mutating func wait(_ seconds: Float, _ what: Cord.End = .air, hard: Float = 0) { for _ in 0..<Int((seconds / frame).rounded()) { step(what, hard: hard) } }
    /// Back over the shoulder, and out with it: as somebody does, and the float leaves it on the way.
    mutating func cast(to spot: SIMD3<Float>) {
        wait(1.5)
        let hip = end
        var picture = Fishing.begins, isGone = false
        while picture < 116 {
            picture += Fishing.rate(at: picture) * Double(frame)
            let now = Fishing.swing(at: picture), part = simd_smoothstep(Float(Fishing.begins), 30, Float(picture))
            along = simd_normalize(simd_mix(SIMD3(0.05, 0.74, 0.67), now.along, SIMD3(repeating: part)))
            end = simd_mix(hip, hip + SIMD3(0.1, 0.03, -0.21) + now.hand * 0.5 - now.along * Rod.right, SIMD3(repeating: part))
            if picture >= Fishing.letsGo, !isGone { isGone = true; cord.fly(to: spot) }
            step(.air)
        }
    }
    /// How far every one of these is from where it was in the picture before, at most, and how much that changes from one picture to the next.
    func worst(_ what: (Cord) -> SIMD3<Float>, from first: Int = 0) -> (step: Float, start: Float, at: Int) {
        let all = seen[first...].map(what), steps = zip(all, all.dropFirst()).map { $1 - $0 }, starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
        let most = starts.max() ?? 0
        return (steps.map { simd_length($0) }.max() ?? 0, most, first + (starts.firstIndex(of: most) ?? 0))
    }
}

struct CordTests {
    private static let out = SIMD3<Float>(0.3, 0, 4.7)

    // MARK: - Over the ground

    /// Two pictures at the same moment are one: nothing about it changes from the one to the other, whatever has hold of it, and it goes on as before.
    @Test func aPictureWithoutTimeChangesNothing() {
        let ends: [Cord.End] = [.air, .water(Self.out, hook: nil), .fish(Self.out - SIMD3(0, 0.2, 0)), .over(SIMD3(0.3, 1.2, 0.6)), .hand(SIMD3(0.1, 1.3, 0.5)), .rod]
        for end in ends {
            var swung = Swung()
            swung.cast(to: Self.out)
            swung.wait(1, .water(Self.out, hook: nil))
            swung.wait(0.3, end)
            let was = swung.cord
            _ = swung.cord.step(0, rod: swung.lie, end)
            #expect(simd_distance(swung.cord.float, was.float) < 1e-4 && simd_distance(swung.cord.hook, was.hook) < 1e-4, "\(end)")
            swung.step(end)
            #expect(simd_distance(swung.cord.float, was.float) < 0.3 && simd_distance(swung.cord.hook, was.hook) < 0.3, "\(end)")
        }
    }

    /// **Off the rod, the float hangs from its tip, and the hook from the float.**
    @Test func itHangsFromTheTip() {
        var it = Swung()
        let bound = it.cord
        it.wait(5)
        let cord = it.cord, off = cord.float - cord.tip, under = cord.hook - cord.float
        #expect(simd_distance(off, SIMD3(0, -Cord.short, 0)) < 0.03, "the float is \(off) from the tip")
        #expect(simd_distance(under, SIMD3(0, -Float(AnglingRules.hook), 0)) < 0.03, "the hook is \(under) from the float")
        #expect(cord.up.y > 0.9, "the feather points to \(cord.up)")
        #expect(simd_length(cord.belly) < 0.02, "and the cord is straight: \(cord.belly)")
        // Until then it was part of the rod: where that has it, and along it.
        let place = simd_make_float3(it.lie * SIMD4(Rod.home, 1))
        #expect(simd_distance(bound.float, place) < 1e-4 && simd_dot(bound.up, it.along) > 0.999 && bound.isBound && !cord.isBound)
    }

    /// **A cord does not get longer**, whatever somebody does with the rod, and nobody sees either of them anywhere else all of a sudden.
    @Test func itIsNoLongerThanItIs() {
        var it = Swung(), long = (tip: Float(0), hook: Float(0))
        it.wait(1)
        for n in 0..<600 {
            let t = Float(n) / 60
            it.along = simd_normalize(SIMD3(0.05 + 0.5 * sin(t * 3.1), 0.74, 0.67 + 0.9 * sin(t * 4.3)))
            it.end = SIMD3(-0.1 + 0.3 * sin(t * 2.3), 1.3 + 0.2 * sin(t * 5), 0.16 + 0.2 * sin(t * 3.7))
            it.step(.air)
            long = (max(long.tip, simd_distance(it.cord.tip, it.cord.float)), max(long.hook, simd_distance(it.cord.float, it.cord.hook)))
        }
        #expect(long.tip < Cord.short + 0.01 && long.hook < Float(AnglingRules.hook) + 0.01, "\(long)")
        #expect(it.worst(\.float).step < 0.35, "\(it.worst(\.float))")
    }

    /// **Bound to the rod again it is where it was**, from wherever it is, and before the rod is on their back.
    @Test(arguments: [0.5, 4.7] as [Float]) func itIsBoundToTheRodAgain(far: Float) {
        var it = Swung()
        if far > 1 {
            it.cast(to: SIMD3(0, 0, far))
            it.wait(2, .water(SIMD3(0, 0, far)))
        } else {
            it.wait(3)
        }
        let first = it.seen.count - 1
        var long: Float = 0
        while !it.cord.isBound, long < 2 {
            it.end += SIMD3(0, 0.002, -0.004)
            it.step(.rod)
            long += it.frame
        }
        #expect(long < Float(Fisher.draw) * 0.85 && long > 0.25, "after \(long) s")
        let place = simd_make_float3(it.lie * SIMD4(Rod.home, 1))
        #expect(simd_distance(it.cord.float, place) < 1e-3 && simd_dot(it.cord.up, it.along) > 0.999, "\(it.cord.float) and not \(place)")
        let most = it.worst(\.float, from: first)
        #expect(most.step < 0.25 && most.start < 0.06, "\(most)")
    }

    // MARK: - Out

    /// **Thrown, it comes down where it is to come down.** It goes on from how it was swung, in an arc, and slower and slower. And then there is a plop, once.
    @Test(arguments: [3.6, 4.7, 5.6] as [Float], [-0.5, 0, 0.7] as [Float]) func itComesDownWhereItIsThrown(far: Float, high: Float) throws {
        var it = Swung()
        let spot = SIMD3<Float>(0.3, 0.3 - high, far)
        it.cast(to: spot)
        it.wait(1, .water(spot))
        let landed = try #require(it.hasLanded.first)
        #expect(it.hasLanded.count == 1)
        #expect(simd_distance(it.seen[landed].float, spot) < 0.025, "it comes down at \(it.seen[landed].float)")
        let left = landed - Int(0.95 * 60), before = it.seen[landed - 4].float, last = (it.seen[landed].float - before) * 15
        #expect(last.y < -2 && abs(last.y) > simd_length(SIMD2(last.x, last.z)), "from above: \(last) m/s")
        let worst = it.worst(\.float)
        #expect(worst.step < 0.5, "\(worst)")
        // What has been swung goes on. It is not stopped in the air, and nobody throws it a second time.
        let speeds = (left..<landed).map { simd_distance(it.seen[$0].float, it.seen[$0 + 1].float) * 60 }, fast = speeds.max()!
        #expect(fast > 8 && fast < 32, "\(fast) m/s at most")
        // Nobody breaks their rod like that.
        #expect(it.seen.map { simd_length($0.bend) }.max()! < Cord.most * 0.9, "it is bent by \(it.seen.map { simd_length($0.bend) }.max()!) m")
        #expect(zip(speeds, speeds.dropFirst()).map { $0 - $1 }.max()! < 4.5, "it loses \(zip(speeds, speeds.dropFirst()).map { $0 - $1 }.max()!) m/s from one picture to the next")
        #expect(it.seen.map { simd_distance($0.float, $0.hook) }.max()! < Float(AnglingRules.hook) + 0.01)
    }

    /// **It goes under as it comes down, comes up again, and stands there with its feather up.** The hook hangs under it, and the cord is not tight.
    @Test func thenItStandsInTheWater() throws {
        var it = Swung()
        it.cast(to: Self.out)
        it.wait(4, .water(Self.out))
        let landed = try #require(it.hasLanded.first), highs = it.seen[landed...].map(\.float.y), last = it.cord
        #expect(highs.min()! < -0.03 && highs.min()! > -0.14, "\(-highs.min()!) m under")
        #expect(highs.max()! < 0.05, "and \(highs.max()!) m over it")
        #expect(highs.dropFirst(90).allSatisfy { abs($0) < 0.006 }, "after one and a half seconds it is still")
        #expect(it.seen[landed + 75].up.y > 0.93 && last.up.y > 0.97, "the feather points to \(it.seen[landed + 75].up), and to \(last.up)")
        #expect(simd_distance(last.hook, Self.out - SIMD3(0, Float(AnglingRules.hook), 0)) < 0.03, "the hook is at \(last.hook)")
        #expect(last.belly.y < -0.10 && last.belly.y > -0.9, "the cord hangs through by \(last.belly)")
        let all = it.worst(\.hook)
        #expect(all.step < 0.5, "\(all)")
    }

    /// **Whatever pulls it under takes it along**, and the rod nods to that.
    @Test func aFishTakesItUnder() {
        var it = Swung()
        it.cast(to: Self.out)
        it.wait(3, .water(Self.out))
        let still = it.cord
        for n in 1...60 {
            let t = Float(n) / 60, at = Self.out + SIMD3(0.3 * t, -0.24 * simd_smoothstep(0, 0.3, t), 0.2 * t)
            it.step(.water(at, hook: at + SIMD3(0.25, -0.35, 0.2)), hard: 0.14)
        }
        #expect(abs(it.cord.float.y + 0.24) < 0.01 && it.cord.float.x > Self.out.x + 0.2, "\(it.cord.float)")
        #expect(it.cord.up.y < 0.97 && it.cord.up.x < -0.1, "its foot goes to the fish, and its feather points to \(it.cord.up)")
        #expect(simd_distance(it.cord.hook, it.cord.float) < Float(AnglingRules.hook) + 0.05)
        #expect(it.cord.tip.y < still.tip.y - 0.05, "the tip is \(still.tip.y - it.cord.tip.y) m lower")
    }

    // MARK: - With a fish on it

    /// **A cord that somebody pulls at is straight**, and the float is on it. The rod bends to where the fish is, and springs back when that is gone.
    @Test func aTightCordIsStraight() {
        var it = Swung()
        it.cast(to: Self.out)
        it.wait(2, .water(Self.out))
        let fish = Self.out + SIMD3(0.1, -0.2, -0.3), first = it.seen.count - 1
        it.wait(1, .fish(fish), hard: 0.5)
        let cord = it.cord, way = simd_normalize(cord.tip - fish), bent = cord.tip - simd_make_float3(it.lie * SIMD4(Rod.end, 1))
        #expect(simd_distance(cord.hook, fish) < 0.01 && simd_distance(cord.float, fish + way * Float(AnglingRules.hook)) < 0.03, "\(cord.hook), \(cord.float)")
        #expect(simd_length(cord.belly) < 0.02, "\(cord.belly)")
        #expect(simd_dot(cord.up, way) > 0.85, "the feather points to \(cord.up)")
        #expect(simd_length(bent) > 0.3 && simd_length(bent) < 0.6 && simd_dot(simd_normalize(bent), -way) > 0.5, "it is bent by \(bent)")
        // The fish is gone. What it was bent by lets go, and that goes past the middle, a few times.
        let gone = it.seen.count
        it.wait(3)
        let beats = it.seen[gone...].map { simd_dot($0.bend, simd_normalize(cord.bend)) }
        #expect(beats.min()! < -0.05, "it does not go past the middle: \(beats.min()!)")
        #expect(simd_length(it.cord.bend) < 0.04, "and in the end it is straight: \(it.cord.bend)")
        let float = it.worst(\.float, from: first)
        #expect(float.step < 0.22 && float.start < 0.09, "\(float)")
    }

    /// **The thin end of a rod comes after the rest of it**, and goes on when that stops.
    @Test func theTipComesAfterTheRest() {
        var it = Swung()
        it.wait(2)
        let first = it.seen.count
        for n in 0..<24 {
            // To one side with it, and then they stop.
            let turn = 0.9 * simd_smoothstep(0, 1, Float(n) / 12)
            it.along = simd_normalize(SIMD3(sin(turn), 0.8 * cos(turn), 0.6 * cos(turn)))
            it.step(.air)
        }
        let asides = it.seen[first...].map(\.bend.x)
        #expect(asides.prefix(8).min()! < -0.03 && asides.suffix(14).max()! > 0.03, "\(asides.prefix(8).min()!) m behind it, and then \(asides.suffix(14).max()!) m in front")
        #expect(it.seen.allSatisfy { simd_length($0.bend) < Cord.most + 1e-4 })
    }

    /// **Out of the water they swing it over to where their other hand can have it**, and there it hangs. From farther away it takes longer, and is not any faster.
    @Test(arguments: [1.4, 3.6] as [Float]) func itComesOverToThem(from far: Float) {
        var it = Swung()
        it.cast(to: Self.out)
        it.wait(1, .water(Self.out))
        it.wait(1, .fish(SIMD3(0.1, -0.15, far)), hard: 0.5)
        let place = SIMD3<Float>(-0.02, 1.25, 0.42), first = it.seen.count - 1
        it.wait(1.4, .over(place), hard: 0.25)
        // From farther away it still swings by then, and not by much.
        #expect(simd_distance(it.cord.hook, place) < (far > 2 ? 0.12 : 0.05), "it is at \(it.cord.hook)")
        #expect(it.seen[first...].map(\.hook.z).min()! > place.z - 0.14, "it swings to \(it.seen[first...].map(\.hook.z).min()!)")
        let most = it.worst(\.hook, from: first)
        #expect(most.step < 0.08 && most.start < 0.012, "\(most)")
        // They have it in their hand, and lift it up.
        var hand = it.cord.hook + SIMD3(0, Fishing.held, 0), off: Float = 0
        let held = it.seen.count - 1
        for n in 0..<90 {
            hand.y += n < 40 ? 0.004 : 0
            it.step(.hand(hand))
            off = max(off, abs(simd_distance(it.cord.hook, hand) - Fishing.held))
        }
        #expect(off < 0.01, "the hook is \(off) m from where it hangs")
        #expect(it.worst(\.hook, from: held).start < 0.02 && it.worst(\.float, from: held).start < 0.035, "\(it.worst(\.hook, from: held)), \(it.worst(\.float, from: held))")
        #expect(simd_distance(it.cord.float, hand) < Float(AnglingRules.hook) - Fishing.held + 0.01, "the float is on the same cord")
    }

    // MARK: - Always

    /// **It is the same with few pictures a second and with many.**
    @Test func itGoesTheSameAtAnyRate() {
        func run(_ frame: Float) -> [SIMD3<Float>] {
            var it = Swung(every: frame), at: [SIMD3<Float>] = []
            it.cast(to: Self.out)
            it.wait(1.2, .water(Self.out))
            at.append(SIMD3(Float(it.hasLanded[0]) * frame, 0, 0))
            at.append(it.cord.float)
            it.wait(0.5, .fish(Self.out + SIMD3(0, -0.2, 0)), hard: 0.4)
            at += [it.cord.float, it.cord.tip]
            it.wait(0.4)
            at.append(it.cord.float)
            it.wait(4)
            return at + [it.cord.float, it.cord.hook]
        }
        let usual = run(1 / 60)
        for frame in [1 / 120, 1 / 30] as [Float] {
            let off = zip(run(frame), usual).map { simd_distance($0, $1) }
            #expect(off.max()! < 0.14 && off.suffix(2).max()! < 0.02, "every \(frame) s: \(off)")
        }
    }

    /// **Nothing comes of a picture that took too long, or of somebody who is somewhere else all of a sudden.**
    @Test func nothingGetsOutOfHand() {
        var it = Swung(every: 0.1)
        it.wait(2)
        it.end += SIMD3(60, 5, -40)
        it.wait(0.2)
        #expect(simd_distance(it.cord.float, it.cord.tip) < Cord.short + 0.01 && simd_length(it.cord.bend) < 0.1, "\(it.cord.float), \(it.cord.tip), \(it.cord.bend)")
        it.cast(to: it.end + SIMD3(0, -1.5, 5))
        it.wait(3)
        #expect(simd_distance(it.cord.float, it.cord.tip) < Cord.short + 0.01)
    }

    /// **How much a cord hangs through goes by how much of it there is.** It touches the water, and is not under it.
    @Test func itHangsThroughAsFarAsItIsLong() {
        for (long, far) in [(3.9, 3.6), (3.9, 3.0), (2, 1.9)] as [(Float, Float)] {
            let deep = Cord.sag(of: long, over: far)
            // As long as a curve that goes so far down.
            var sum: Float = 0, last = SIMD2<Float>.zero
            for n in 1...400 {
                let t = Float(n) / 400, at = SIMD2(far * t, -4 * t * (1 - t) * deep)
                sum += simd_distance(at, last)
                last = at
            }
            #expect(abs(sum - long) < 0.06, "\(long) m over \(far) m: \(deep) m, and that would be \(sum) m of it")
        }
        #expect(Cord.sag(of: 2, over: 2.1) == 0)
    }
}
