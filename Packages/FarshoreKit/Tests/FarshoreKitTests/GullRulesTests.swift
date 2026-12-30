import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How near a gull lets somebody come, and how it flies, for one of them alone.
struct GullRulesTests {
    private static let picture = 1.0 / 30
    private func gull(at place: SIMD2<Double> = .zero, high: Double = 30, heading: Double = 0, speed: Double = GullRules.cruise) -> Gull {
        var one = Gull(id: 0, flock: 0, place: place, height: high, heading: heading, doing: .flies(20))
        one.speed = speed
        return one
    }

    // MARK: - Somebody comes

    /// **Whoever goes slowly gets nearer.** It always looks up some steps before it flies, so that somebody can still stop.
    @Test func whoGoesSlowlyGetsNearer() {
        var before = GullRules.reach(speed: 0)
        #expect(before.flies == 4 && before.looks == 9)
        for speed in stride(from: 0.1, through: LocomotionRules.walkSpeed, by: 0.1) {
            let reach = GullRules.reach(speed: speed)
            #expect(reach.flies > before.flies && reach.looks > before.looks && reach.looks >= reach.flies + 5, "at \(speed) m/s")
            before = reach
        }
        for speed in [LocomotionRules.walkSpeed, 9] {
            let reach = GullRules.reach(speed: speed)
            #expect(reach.flies == 14 && reach.looks == 20, "nobody goes faster than that")
        }
    }

    /// A tree that comes down is heard farther off than an axe, and an axe farther than a spear in the sand.
    @Test func whatFrightensThemFromHowFar() {
        #expect(GullRules.reach(of: .tree) > GullRules.reach(of: .chopping) && GullRules.reach(of: .chopping) > GullRules.reach(of: .spear))
        #expect(GullRules.reach(of: .chopping) < DeerRules.Racket.chopping.reach, "gulls are used to a lot more than deer are")
        #expect(GullRules.reach(of: .digging) < GullRules.reach(of: .chopping) && DeerRules.Racket.digging.reach < DeerRules.Racket.chopping.reach / 2, "a spade is not as loud as an axe")
    }

    // MARK: - On the wing

    /// **In a turn it leans over, to the side that it turns to, and as much as the turn needs.** Anything else looks like a toy on a string.
    @Test(arguments: [1.0, -1.0]) func itLeansIntoATurn(side: Double) {
        var one = gull(), most = 0.0, worst = 0.0
        for _ in 0..<130 {
            let was = one
            one.fly(side * 1.5, to: 30, at: GullRules.cruise, up: 2, seconds: Self.picture)
            let turn = (one.heading - was.heading) / Self.picture, needs = atan(was.speed * turn / 9.81)
            most = max(most, abs(one.bank))
            worst = max(worst, abs(needs - one.bank))
            #expect(one.bank * side >= -0.03, "it leans the other way")
            #expect(abs(one.bank - was.bank) < 3 * Self.picture, "it falls over")
        }
        #expect(worst < 0.03, "\(worst)")
        #expect((0.4...GullRules.steepest).contains(most), "\(most)")
        #expect(abs(one.heading - side * 1.5) < 0.02 && abs(one.bank) < 0.05, "it is there, and level again: \(one.heading), \(one.bank)")
    }

    /// It comes round to where it wants to go and does not swing past it.
    @Test func itDoesNotSwingPast() {
        for course in [0.3, 1.2, 2.4, 3.0] {
            var one = gull(), beyond = 0.0
            for _ in 0..<240 {
                one.fly(course, to: 30, at: GullRules.cruise, up: 2, seconds: Self.picture)
                beyond = max(beyond, one.heading - course)
            }
            #expect(beyond < 0.06, "\(beyond) past \(course)")
            #expect(abs(one.heading - course) < 0.01)
        }
    }

    /// The shorter way round, over north as well.
    @Test func itTurnsTheShorterWay() {
        var one = gull(heading: 3.0)
        for _ in 0..<150 { one.fly(-3.0, to: 30, at: GullRules.cruise, up: 2, seconds: Self.picture) }
        #expect(abs(one.heading - (2 * .pi - 3.0)) < 0.02, "\(one.heading)")
    }

    /// Up as fast as it is told to at most, down no faster than it glides, and there it stays.
    @Test func itGetsAsHighAsItWants() {
        var one = gull(high: 20), up = 0.0, down = 0.0, turns = 0.0
        for n in 0..<600 {
            let was = one
            one.fly(0, to: n < 300 ? 28 : 21, at: GullRules.cruise, up: 2.2, seconds: Self.picture)
            up = max(up, one.climb)
            down = min(down, one.climb)
            turns = max(turns, abs(one.climb - was.climb) / Self.picture)
            if n == 299 { #expect(abs(one.height - 28) < 0.4, "\(one.height)") }
        }
        #expect(abs(one.height - 21) < 0.4, "\(one.height)")
        #expect((1.8...2.2).contains(up) && (-2.0 ... -1.2).contains(down), "\(up), \(down)")
        #expect(turns < 8)
    }

    /// Off the ground it is slow, and it is on its way within two seconds.
    @Test func itGetsFaster() {
        var one = gull(speed: 1.6), seconds = 0.0
        while one.speed < GullRules.cruise - 0.3, seconds < 10 {
            one.fly(0, to: 40, at: GullRules.cruise, up: 3.4, seconds: Self.picture)
            seconds += Self.picture
        }
        #expect((0.8...2.2).contains(seconds), "\(seconds)")
    }

    /// **It works to get up**, and once it is as high as it wants to be it glides. Its wings begin and end with small beats.
    @Test func itBeatsItsWingsToGetUp() {
        var one = gull(), jump = 0.0, atWork = 0.0, atRest = 1.0
        for n in 0..<450 {
            let was = one.beats
            one.fly(0, to: 38, at: GullRules.cruise, up: 2.2, seconds: Self.picture)
            jump = max(jump, abs(one.beats - was))
            if n == 60 { atWork = one.beats }
            atRest = one.beats
        }
        #expect(atWork > 0.95 && atRest < 0.05, "\(atWork), \(atRest)")
        #expect(jump < 0.25, "\(jump) of it from one picture to the next")
    }

    // MARK: - The way down

    /// It glides down, and leans into the bend that there is in its way: all of that a little at a time.
    @Test func itGlidesDown() {
        var one = gull(high: 19, heading: 0.1), seconds = 0.0, jump = (bank: 0.0, beats: 0.0), most = 0.0, beating = 0.0
        (one.beats, one.bank) = (1, 0.3)
        one.doing = .lands(Gull.Descent(of: one, to: SIMD3(30, 12.6, 26)))
        while case .lands(let descent) = one.doing, descent.left > 0, seconds < 30 {
            let was = one
            one.land(descent, seconds: Self.picture)
            seconds += Self.picture
            jump = (max(jump.bank, abs(one.bank - was.bank)), max(jump.beats, abs(one.beats - was.beats)))
            if seconds > 0.3 { most = max(most, one.bank) }
            if seconds > 1.2 { beating = max(beating, one.beats) }
        }
        #expect(jump.bank < 3 * Self.picture && jump.beats < 0.25, "\(jump)")
        #expect((0.08...0.6).contains(most), "\(most)")
        #expect(beating < 0.05 && seconds < 12, "\(beating), \(seconds) s")
    }


    /// **It comes down where it was going to stand**, on a way without a corner in it, slower and slower.
    @Test func theWayDownEndsWhereItWillStand() {
        for (away, high) in [(24.0, 6.0), (45, 7), (90, 8)] {
            let spot = SIMD3(away * 0.9, 12.6, away * 0.436)
            var one = gull(at: .zero, high: 12.6 + high, heading: atan2(0.9, 0.436) + 0.1)
            one.climb = -0.4
            var descent = Gull.Descent(of: one, to: spot), seconds = 0.0, was = SIMD3(0, 12.6 + high, 0), speed = one.speed, lowest = 99.0, bend = 0.0, way = simd_normalize(descent.way)
            #expect(simd_distance(descent.point, was) < 1e-6)
            #expect(simd_dot(way, simd_normalize(SIMD3(sin(one.heading), -0.4 / one.speed, cos(one.heading)))) > 0.999, "it begins as it was flying")
            while descent.left > 0, seconds < 30 {
                let slower = descent.go(Self.picture), at = descent.point, next = simd_normalize(descent.way)
                #expect(simd_distance(at, was) <= speed * Self.picture * 1.05 + 1e-6)
                #expect(slower <= speed + 1e-9, "it gets faster on its way down")
                #expect(at.y <= was.y + 0.01, "it goes up again")
                bend = max(bend, acos(min(simd_dot(way, next), 1)) / Self.picture)
                (was, speed, way) = (at, slower, next)
                lowest = min(lowest, at.y)
                seconds += Self.picture
            }
            #expect(simd_distance(was, spot) < 1e-6, "from \(away) m it ends at \(was)")
            #expect(lowest >= spot.y - 1e-6, "in the sand")
            #expect((0.6...1.2).contains(speed), "it comes down at \(speed) m/s")
            #expect((3.0...14).contains(seconds), "it takes \(seconds) s from \(away) m")
            #expect(bend < 1.6, "a corner: \(bend) radians a second")
        }
    }
}
