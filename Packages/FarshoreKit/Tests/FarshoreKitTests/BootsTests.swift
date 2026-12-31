import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What stands on the ground stays there until it is lifted.
struct BootsTests {
    private struct Picture { var place: SIMD2<Double>, facing: Double, boots: [Boots.Boot], hasStepped: Bool }
    /// Where somebody's boots are who stands there.
    private static let stood = [Boots.Place(at: SIMD2(0.12, 0.02)), Boots.Place(at: SIMD2(-0.12, -0.03))]

    /// Where a boot is in the world, seen from where the body is there.
    private func world(_ picture: Picture, _ foot: Int) -> SIMD2<Double> {
        let (sine, cosine, at) = (sin(picture.facing), cos(picture.facing), picture.boots[foot].at)
        return picture.place + SIMD2(at.x * cosine + at.y * sine, at.y * cosine - at.x * sine)
    }

    /// Somebody who stands there and turns, picture by picture, for so many seconds.
    private func turn(by much: Double, _ haste: FacingRules.Haste = .unhurried, every dt: Double = 1.0 / 30, seconds: Double = 3) -> [Picture] {
        var boots = Boots(), now = (facing: 0.0, speed: 0.0)
        _ = boots.go(.init(), to: Self.stood, on: dt)
        return [Picture(place: .zero, facing: 0, boots: boots.all, hasStepped: false)] + (0..<Int((seconds / dt).rounded())).map { _ in
            let was = now.facing
            now = FacingRules.turn(now.facing, at: now.speed, to: much, haste, dt: dt)
            let hasStepped = boots.go(.init(turned: now.facing - was, left: FacingRules.left(from: now.facing, to: much)), to: Self.stood, on: dt) > 0
            return Picture(place: .zero, facing: now.facing, boots: boots.all, hasStepped: hasStepped)
        }
    }
    /// The farthest that one of them has gone over the ground without being lifted, and the farthest it has turned there.
    private func slid(_ all: [Picture]) -> (far: Double, round: Double) {
        var most = (far: 0.0, round: 0.0)
        for (one, next) in zip(all, all.dropFirst()) {
            for foot in 0...1 where one.boots[foot].lift == 0 && next.boots[foot].lift == 0 {
                most.far = max(most.far, simd_distance(world(one, foot), world(next, foot)))
                most.round = max(most.round, abs(next.facing + next.boots[foot].way - one.facing - one.boots[foot].way))
            }
        }
        return most
    }

    /// **What was wrong.** They went round like something on a turntable, and their boots with them.
    @Test(arguments: [0.3, 1.0, 2.1, 3.1], [1.0, -1]) func theBootThatIsDownStaysWhereItIs(_ much: Double, side: Double) {
        let slid = slid(turn(by: much * side))
        // Half a millimetre is what nobody sees, once they stand.
        #expect(slid.far < 0.0006 && slid.round < 1e-9, "\(slid)")
    }

    /// Nor does the other one get anywhere without being lifted.
    @Test(arguments: [0.3, 2.1, -3.1]) func oneAtATime(_ much: Double) {
        let lifts = turn(by: much).map { SIMD2($0.boots[0].lift, $0.boots[1].lift) }
        #expect(lifts.allSatisfy { $0.min() == 0 && $0.max() <= 1 })
        #expect(lifts.contains { $0[0] > 0 } && lifts.contains { $0[1] > 0 })
    }

    /// No leg is wrung round, and in the end they stand as they did.
    @Test(arguments: [0.12, 0.3, 1.0, 2.1, 3.1], [1.0, -1]) func theyEndUpOnBothFeet(_ much: Double, side: Double) throws {
        let all = turn(by: much * side), last = try #require(all.last), most = all.flatMap { $0.boots.map { abs($0.way) } }.max() ?? 0
        #expect(most < 0.95, "\(most)")
        for (boot, place) in zip(last.boots, Self.stood) { #expect(abs(boot.way) < 0.06 && simd_distance(boot.at, place.at) < 0.025, "\(boot)") }
        #expect(all.suffix(30).allSatisfy { $0.boots.allSatisfy { $0.lift == 0 } && !$0.hasStepped })
    }

    @Test func theBootOnThatSideGoesFirst() throws {
        for (much, first) in [(1.5, 0), (-1.5, 1)] {
            let step = try #require(turn(by: much).first { $0.boots.contains { $0.lift > 0 } })
            #expect(step.boots[first].lift > 0)
        }
    }

    @Test func theFartherTheMoreSteps() {
        /// How many there are, and how many of them are heard.
        func steps(_ much: Double) -> (seen: Int, heard: Int) {
            let all = turn(by: much), seen = zip(all, all.dropFirst()).reduce(0) { sum, pair in sum + (0...1).filter { pair.0.boots[$0].lift == 0 && pair.1.boots[$0].lift > 0 }.count }
            return (seen, all.filter(\.hasStepped).count)
        }
        #expect(steps(0.04) == (0, 0))
        // One that only puts a boot right makes no noise.
        #expect(steps(0.15) == (2, 0))
        #expect((3...5).contains(steps(1.5).seen) && steps(1.5).heard >= 2)
        #expect((4...7).contains(steps(3.1).seen) && steps(3.1).heard >= 3)
    }

    /// From one picture to the next no boot goes farther than somebody can move it.
    @Test(arguments: [1.0 / 60, 1.0 / 30]) func noBootJumps(every dt: Double) {
        let all = turn(by: 3.1, every: dt)
        var most = 0.0, high = 0.0
        for (one, next) in zip(all, all.dropFirst()) {
            for foot in 0...1 {
                most = max(most, simd_distance(world(one, foot), world(next, foot)))
                high = max(high, abs(next.boots[foot].lift - one.boots[foot].lift))
            }
        }
        #expect(most / dt < 2.5, "\(most / dt) m/s")
        #expect(high / dt < 18, "\(high / dt)")
    }

    /// **Whoever sets off in the middle of a turn is heard once with that foot.** It was on its way down from the turn, and the walk had it in the air already: it was
    /// heard as if it had come down, and again when it did.
    @Test(arguments: [0, 1]) func whoSetsOffInTheMiddleOfATurnIsHeardOnce(_ foot: Int) {
        let dt = 1.0 / 60, side: Double = foot == 0 ? 1 : -1
        var boots = Boots(), places = Self.stood, heard: [Int] = [], high: [Double] = []
        _ = boots.go(.init(), to: places, on: dt)
        for n in 0..<60 {
            // They turn for a quarter of a second, and the walk has that foot in the air from soon after that until it is half over.
            let turned = n < 15 ? 1.2 / 15 * side : 0, isUp = (6..<36).contains(n)
            places[foot].up = isUp ? 1 : 0
            let walk = n == 36 && boots.hear(foot) ? 1 : 0
            heard.append(boots.go(.init(turned: turned, left: n < 15 ? (1.2 - 1.2 / 15 * Double(n + 1)) * side : 0), to: places, on: dt) + walk)
            high.append(boots.all[foot].lift)
        }
        let first = heard.firstIndex { $0 > 0 }
        #expect(heard.prefix(48).reduce(0, +) == 1 && first.map { $0 >= 36 } == true, "\(heard)")
        #expect(high[8] > 0.1 && high[24] >= 0, "or that foot was never on its way: \(high)")
    }

    /// Whoever stops with one foot ahead of the other brings them together again.
    @Test func whoStopsStandsOnBothFeet() throws {
        var boots = Boots()
        _ = boots.go(.init(), to: [.init(at: SIMD2(0.1, 0.3)), .init(at: SIMD2(-0.1, -0.25))], on: 1.0 / 30)
        var all: [Picture] = [Picture(place: .zero, facing: 0, boots: boots.all, hasStepped: false)]
        for _ in 0..<40 {
            let hasStepped = boots.go(.init(), to: Self.stood, on: 1.0 / 30) > 0
            all.append(Picture(place: .zero, facing: 0, boots: boots.all, hasStepped: hasStepped))
        }
        #expect(slid(all).far < 0.0006)
        #expect(all.filter(\.hasStepped).count == 2)
        for (boot, place) in zip(boots.all, Self.stood) { #expect(simd_distance(boot.at, place.at) < 0.025 && boot.lift == 0) }
    }

    /// What a walk has in the air goes where the walk has it. What it has on the ground stays there, also in a bend.
    @Test func inABendABootStaysWhereItCameDown() {
        var boots = Boots(), spots: [SIMD2<Double>] = [], place = SIMD2<Double>.zero, facing = 0.0
        for i in 0..<12 {
            let now = Double(i), turned = i == 0 ? 0 : 0.05
            facing += turned
            let by = SIMD2(0, i == 0 ? 0 : 0.045)
            place += SIMD2(sin(facing), cos(facing)) * by.y
            // The one on the ground goes back as they go ahead, and the other one comes ahead twice as fast.
            _ = boots.go(.init(by: by, turned: turned, left: 0.2), to: [.init(at: SIMD2(0.1, 0.25 - now * 0.045)), .init(at: SIMD2(-0.1, -0.3 + now * 0.05), up: 1)], on: 1.0 / 30)
            spots.append(world(Picture(place: place, facing: facing, boots: boots.all, hasStepped: false), 0))
        }
        #expect(spots.allSatisfy { simd_distance($0, spots[0]) < 1e-9 })
        #expect(simd_distance(boots.all[1].at, SIMD2(-0.1, 0.25)) < 0.02 && abs(boots.all[1].way) < 0.01)
        #expect(boots.all.allSatisfy { $0.lift == 0 })
    }

    /// Whoever creeps lifts a boot less often than the walk puts one down. **What has stood there all along is not heard**, and what comes down is heard once.
    @Test func onlyWhatComesDownIsHeard() {
        var boots = Boots()
        for _ in 0..<3 { _ = boots.go(.init(), to: Self.stood, on: 1.0 / 30) }
        let before = boots.hear(0)
        for n in 0..<6 { _ = boots.go(.init(by: SIMD2(0, 0.03)), to: [.init(at: Self.stood[0].at + SIMD2(0, 0.04 * Double(n)), up: 1), .init(at: Self.stood[1].at - SIMD2(0, 0.03 * Double(n)))], on: 1.0 / 30) }
        let once = boots.hear(0), again = boots.hear(0), other = boots.hear(1)
        #expect(!before && once && !again && !other)
    }

    /// The quicker a step is over, the lower it is.
    @Test func aQuickStepIsALowOne() {
        func high(_ haste: FacingRules.Haste) -> Double { turn(by: 1.9, haste).flatMap { $0.boots.map(\.lift) }.max()! }
        let slowly = high(.unhurried), quickly = high(.steered)
        #expect(quickly < 0.8 && quickly > 0.3 && slowly > quickly * 1.2, "\(quickly) \(slowly)")
    }

    /// A step in what they do moves the boot with it. One pose that only turns into another moves none. Where they were when they began with it is put right by a step.
    @Test func whatTheyDoMovesTheirFeet() throws {
        var boots = Boots(), all: [Picture] = []
        _ = boots.go(.init(), to: Self.stood.map { .init(at: $0.at + SIMD2(0, 0.2)) }, on: 1.0 / 30)
        // The left one goes ahead, over the ground, and the right one stays.
        for i in 0..<30 {
            let there = [Boots.Place(at: Self.stood[0].at + SIMD2(0, 0.2 + Double(min(i, 10)) * 0.04), goes: 1), .init(at: Self.stood[1].at + SIMD2(0, 0.2 + Double(min(i, 10)) * 0.003))]
            let was = boots.all, hasStepped = boots.go(.init(), to: there, isBusy: true, on: 1.0 / 30) > 0
            #expect(!hasStepped && boots.all[1] == was[1] && simd_distance(boots.all[0].at, there[0].at) < 1e-9)
        }
        // Somewhere else all at once, one of them takes a step.
        let place = Self.stood.map { Boots.Place(at: $0.at) }
        for _ in 0..<40 {
            let hasStepped = boots.go(.init(turned: 0.005, left: 0.1), to: place, isBusy: true, on: 1.0 / 30) > 0
            all.append(Picture(place: .zero, facing: 0, boots: boots.all, hasStepped: hasStepped))
        }
        #expect(all.contains { $0.boots[0].lift > 0 } && all.contains { $0.boots[1].lift > 0 })
        for (boot, place) in zip(boots.all, place) { #expect(simd_distance(boot.at, place.at) < 0.045 && boot.lift == 0) }
        #expect(boots.all.allSatisfy { $0.way < -0.1 }, "nobody turns a boot under them for that: \(boots.all)")
    }
}
