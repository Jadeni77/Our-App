import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How the deer get about: past trees and one another, out of every corner, and round whoever lives there.
struct DeerPathTests {
    private static let herds = IslandDefinition.farshore02.herds, island = WildlifeTests.island
    private static let picture = 1.0 / 30

    private func flees(_ deer: Deer) -> Bool { if case .flees = deer.doing { true } else { false } }
    private func turned(_ now: Deer, since was: Deer) -> Double { abs((now.heading - was.heading).remainder(dividingBy: 2 * .pi)) }

    /// Somebody who runs after the nearest of a group, as whoever plays does it: round trees, and not up a cliff.
    ///
    /// - Parameter each: what there was before that picture and what there is after it, and where they are by then.
    /// - Returns: where that has got them to.
    @discardableResult
    private func chase(_ wildlife: inout Wildlife, _ herd: Int, from start: SIMD2<Double>, seconds: Double, picture: Double = picture, hour: Double = 0.05,
                       on ground: DeerGround = island, each: ([Deer], [Deer], SIMD2<Double>) -> Void) -> SIMD2<Double> {
        var at = start
        for _ in 0..<Int(seconds / picture) {
            let before = wildlife.deer, group = before.filter { $0.herd == herd }.map(\.place)
            let next = group.min { simd_distance($0, at) < simd_distance($1, at) } ?? at, way = next - at, far = simd_length(way)
            let velocity = far > 0.3 ? way / far * LocomotionRules.walkSpeed : .zero
            at = Self.walk(from: at, velocity * picture, on: ground)
            wildlife.step(picture, hour: hour, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground)
            each(before, wildlife.deer, at)
        }
        return at
    }

    /// One step of theirs, as `PlayerNode` takes it.
    private static func walk(from at: SIMD2<Double>, _ step: SIMD2<Double>, on ground: DeerGround) -> SIMD2<Double> {
        guard step != .zero else { return at }
        let deepest = ground.terrain.definition.seaLevel - LocomotionRules.wadingDepth
        for (way, _) in LocomotionRules.ways(round: step) {
            let end = ground.obstacles.step(from: at, to: at + way)
            guard simd_dot(end - at, step) > 0, ground.terrain.height(atX: end.x, z: end.y) > deepest, LocomotionRules.canStand(atX: end.x, z: end.y, on: ground.terrain) else { continue }
            return end
        }
        return at
    }

    /// Where somebody may come from who is after that group: from all around it, wherever they can be.
    private static func sides(of herd: Int, hour: Double = 0.05) -> [SIMD2<Double>] {
        let home = herds[herd].place(at: hour)
        return (0..<8).map { side in
            let way = Double(side) * .pi / 4
            return home + SIMD2(sin(way), cos(way)) * 45
        }.filter { spot in
            let isDry = island.terrain.height(atX: spot.x, z: spot.y) > island.terrain.definition.seaLevel - 0.5
            return isDry && LocomotionRules.canStand(atX: spot.x, z: spot.y, on: island.terrain) && island.isClear(spot, 0.4)
        }
    }

    // MARK: - Somebody is after them

    /// **None of them ever stands there like a statue while it runs for its life**, whichever way it is chased and for how long. And as soon as there
    /// is nobody after them any more it is over, wherever that was.
    @Test(arguments: 0..<4) func whoeverIsAfterThemTheyGetOn(herd: Int) {
        var longest = 0.0, where_ = "", left: [String] = []
        for (n, start) in Self.sides(of: herd).enumerated() {
            for day in 1...2 {
                var wildlife = Wildlife(Self.herds, day: day, hour: 0.05, on: Self.island), still: [Int: Double] = [:]
                chase(&wildlife, herd, from: start, seconds: 60) { before, after, _ in
                    for (was, deer) in zip(before, after) {
                        let isStill = flees(deer) && simd_distance(was.place, deer.place) < 0.3 * Self.picture
                        still[deer.id] = isStill ? still[deer.id, default: 0] + Self.picture : 0
                        guard let long = still[deer.id], long > longest else { continue }
                        (longest, where_) = (long, "\(deer.id) from side \(n) on day \(day), at \(deer.place)")
                    }
                }
                for _ in 0..<Int(30 / 0.1) { wildlife.step(0.1, hour: 0.06, near: nil, on: Self.island) }
                for deer in wildlife.deer where flees(deer) { left.append("\(deer.id) from side \(n) on day \(day), at \(deer.place)") }
            }
        }
        #expect(longest < 0.7, "\(longest) s: \(where_)")
        #expect(left.isEmpty, "\(left.count) still run from nobody: \(left.prefix(3))")
    }

    /// One in a blind alley, with somebody in the mouth of it: it comes out past them, and not through them.
    @Test func whoIsCorneredBreaksOut() throws {
        // Ten metres wide and thirty deep, and open towards the south.
        let level = Ground.flat(), middle = 32.0
        var fence: [Obstacle] = []
        for n in 0...60 {
            let z = 12 + Double(n) * 0.5
            fence += [Obstacle(x: middle - 5, z: z, radius: 0.4), Obstacle(x: middle + 5, z: z, radius: 0.4)]
        }
        for n in 0...20 { fence.append(Obstacle(x: middle - 5 + Double(n) * 0.5, z: 12, radius: 0.4)) }
        let ground = DeerGround(terrain: level, cover: nil, obstacles: Obstacles(fence)), herd = Herd([.doe], open: [SIMD2(middle, 18)], shade: [SIMD2(middle, 18)])
        for day in 1...6 {
            var wildlife = Wildlife([herd], day: day, hour: 0, on: ground), nearest = Double.infinity, isOut = false
            chase(&wildlife, 0, from: SIMD2(middle, 46), seconds: 25, hour: 0, on: ground) { _, after, at in
                nearest = min(nearest, simd_distance(after[0].place, at))
                isOut = isOut || after[0].place.y > 43
            }
            #expect(isOut && nearest > 0.75, "on day \(day) it is \(isOut ? "out" : "in there"), and came as near as \(nearest) m")
        }
    }

    /// They run side by side, and not through one another.
    @Test(arguments: 0..<4) func inFlightTheyKeepApart(herd: Int) {
        var nearest = Double.infinity, inside = 0.0
        for start in Self.sides(of: herd) {
            for day in 1...2 {
                var wildlife = Wildlife(Self.herds, day: day, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 30) { _, after, _ in
                    for one in after { for other in after where other.id > one.id {
                        let far = simd_distance(one.place, other.place)
                        nearest = min(nearest, far)
                        if far < 0.6 { inside += Self.picture }
                    } }
                }
            }
        }
        #expect(nearest > 0.45 && inside < 0.5, "\(nearest) m, and \(inside) s nearer than that")
    }

    /// However it is pushed about, a body turns as quickly as a body does: at 30 pictures a second and at 60.
    @Test(arguments: [1.0 / 30, 1.0 / 60]) func nobodyTurnsInAnInstant(picture: Double) {
        var most = 0.0, which = ""
        for herd in Self.herds.indices {
            for start in Self.sides(of: herd) {
                var wildlife = Wildlife(Self.herds, day: 1, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 25, picture: picture) { before, after, _ in
                    for (was, deer) in zip(before, after) where turned(deer, since: was) / picture > most {
                        (most, which) = (turned(deer, since: was) / picture, "\(deer.id) at \(deer.place)")
                    }
                }
            }
        }
        #expect(most < 6, "\(most) radians a second: \(which)")
    }

    /// It runs until it has had enough of that, slows down, and looks where it goes until it stands.
    @Test func whoStopsRunningSlowsDownFirst() {
        var fastest = 0.0, ends = 0
        for herd in Self.herds.indices {
            for start in Self.sides(of: herd) {
                var wildlife = Wildlife(Self.herds, day: 2, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 40) { before, after, _ in
                    for (was, deer) in zip(before, after) where flees(was) && !flees(deer) { (fastest, ends) = (max(fastest, deer.speed), ends + 1) }
                }
            }
        }
        #expect(ends > 40 && fastest < 1.8, "one of \(ends) still goes at \(fastest) m/s")
    }

    /// It does not stop until whoever is after it is well behind.
    @Test func nobodyStopsInFrontOfWhoeverIsAfterThem() {
        var nearest = Double.infinity
        for herd in Self.herds.indices {
            for start in Self.sides(of: herd) {
                var wildlife = Wildlife(Self.herds, day: 1, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 40) { before, after, at in
                    for (was, deer) in zip(before, after) where flees(was) && !flees(deer) { nearest = min(nearest, simd_distance(deer.place, at)) }
                }
            }
        }
        #expect(nearest > 27, "\(nearest) m")
    }

    /// Low things and high ones, and a fire above all: they go round all of that.
    @Test(arguments: [0.3, 0.6, 1.2, .infinity]) func inFlightTheyGoRoundThings(high: Double) {
        let start = SIMD2(32.0, 44)
        for day in 1...8 {
            // Three of them across the way that it runs off, with room to go through between them.
            let things = [SIMD2(26.0, 30), SIMD2(32, 28), SIMD2(38, 30)]
            var ground = DeerGround(terrain: Ground.flat(), cover: nil, obstacles: Obstacles(things.map { Obstacle(x: $0.x, z: $0.y, radius: 0.8, top: high) }))
            if high < 0.5 {
                ground.obstacles = .none
                ground.obstacles.fires = things.map { Obstacle(x: $0.x, z: $0.y, radius: 0.8, top: high) }
            }
            var wildlife = Wildlife([Herd([.doe, .doe], open: [SIMD2(32, 36)], shade: [SIMD2(32, 36)])], day: day, hour: 0, on: ground), nearest = Double.infinity, hasRun = false
            chase(&wildlife, 0, from: start + SIMD2(0, 14), seconds: 8, hour: 0, on: ground) { _, after, _ in
                for deer in after {
                    hasRun = hasRun || flees(deer) && deer.speed > 5
                    nearest = things.reduce(nearest) { min($0, simd_distance($1, deer.place)) }
                }
            }
            #expect(hasRun && nearest > 0.8 + DeerGround.body - 0.01, "\(nearest) m from the middle of one on day \(day)")
        }
    }

    // MARK: - Nobody is after them

    /// Nobody walks through anybody else, or through a trunk with their head.
    @Test(arguments: 1...4) func leftAloneTheyKeepOutOfEachOther(day: Int) {
        var wildlife = Wildlife(Self.herds, day: day, hour: 0, on: Self.island), nearest = Double.infinity, which = "", inWood = 0.0, stood = 0.0
        let picture = 0.05
        for step in 0..<Int(SessionClock.dayLength / picture) {
            wildlife.step(picture, hour: Double(step) * picture / SessionClock.dayLength, near: nil, on: Self.island)
            for one in wildlife.deer {
                for other in wildlife.deer where other.id > one.id {
                    let far = simd_distance(one.place, other.place)
                    if far < nearest { (nearest, which) = (far, "\(one.id) \(one.doing) and \(other.id) \(other.doing) after \(Double(step) * picture) s") }
                }
                guard case .grazes = one.doing else { continue }
                let ahead = SIMD2(sin(one.heading), cos(one.heading))
                stood += picture
                if [0.45, 0.6, 0.75, 0.9].contains(where: { !Self.island.isClear(one.place + ahead * $0, 0.02) }) { inWood += picture }
            }
        }
        #expect(nearest > 0.85, "\(nearest) m: \(which)")
        #expect(inWood < stood * 0.0005, "\(inWood) s of \(stood)")
    }

    /// A flight may take them anywhere, and they find home again from there.
    @Test(arguments: 0..<4) func fromWhereverTheyRanToTheyComeHome(herd: Int) {
        var lost: [String] = []
        for (n, start) in Self.sides(of: herd).enumerated() {
            var wildlife = Wildlife(Self.herds, day: n + 1, hour: 0.05, on: Self.island)
            chase(&wildlife, herd, from: start, seconds: 40) { _, _, _ in }
            for _ in 0..<Int(600 / 0.1) { wildlife.step(0.1, hour: 0.05, near: nil, on: Self.island) }
            let home = Self.herds[herd].place(at: 0.05)
            for deer in wildlife.deer where deer.herd == herd && simd_distance(deer.place, home) > 22 { lost.append("\(deer.id) from side \(n): at \(deer.place)") }
        }
        #expect(lost.isEmpty, "\(lost.count): \(lost.prefix(3))")
    }

    /// It goes home the way it came. But if somebody has built there meanwhile it goes round them, and does not try to get through again and again.
    @Test func whoeverHasBuiltOnTheirWayHomeIsLeftAlone() {
        let home = SIMD2(150.0, 90), picture = 0.05
        for day in 1...6 {
            var ground = WildlifeTests.meadow, wildlife = Wildlife([Herd([.doe], open: [home], shade: [home])], day: day, hour: 0, on: ground), nearest = Double.infinity, long = 0.0
            chase(&wildlife, 0, from: home - SIMD2(0, 20), seconds: 50, hour: 0, on: ground) { _, _, _ in }
            let way = wildlife.deer[0].place - home, camp = home + simd_normalize(way) * 62
            ground.camps = [camp]
            while simd_distance(wildlife.deer[0].place, home) > 16, long < 900 {
                wildlife.step(picture, hour: 0, near: nil, on: ground)
                nearest = min(nearest, simd_distance(wildlife.deer[0].place, camp))
                long += picture
            }
            #expect(simd_length(way) > 110 && nearest > DeerGround.shy - 1 && long < 330, "on day \(day) it is \(simd_length(way)) m away, comes as near as \(nearest) m and is home after \(long) s")
        }
    }

    /// **They go round whoever lives there**, on their way from one place to the next as well. And nobody who just sits there drives them off.
    @Test(arguments: 0..<4) func theyGoRoundACamp(herd: Int) {
        let places = Self.herds[herd].open + Self.herds[herd].shade
        for (from, to) in zip(places, places.dropFirst()) {
            var ground = Self.island
            let camp = (from + to) / 2, picture = 0.05
            ground.camps = [camp]
            ground.obstacles.fires = [Obstacle(x: camp.x, z: camp.y, radius: 0.8, top: 0.3)]
            var wildlife = Wildlife(Self.herds, day: 1, hour: 0, on: ground), nearest = Double.infinity, flights = 0
            for step in 0..<Int(SessionClock.dayLength / picture) {
                let before = wildlife.deer
                wildlife.step(picture, hour: Double(step) * picture / SessionClock.dayLength, near: Wildlife.Somebody(place: camp + SIMD2(1.9, 0), speed: 0), on: ground)
                for (was, deer) in zip(before, wildlife.deer) where deer.herd == herd {
                    nearest = min(nearest, simd_distance(deer.place, camp))
                    if flees(deer), !flees(was) { flights += 1 }
                }
            }
            #expect(nearest > DeerGround.shy - 1 && flights == 0, "with one between \(from) and \(to): \(nearest) m, and \(flights) flights")
        }
    }

    /// Somebody lives in the middle of their meadow and goes about there all day. They move farther off, and are not driven away again and again.
    @Test(arguments: 0..<4) func whoLivesThereIsNoTroubleToThem(herd: Int) {
        let camp = Self.herds[herd].open[0], picture = 0.05
        var ground = Self.island, random = SeededRandom(seed: UInt64(herd) + 5)
        ground.camps = [camp]
        ground.obstacles.fires = [Obstacle(x: camp.x, z: camp.y, radius: 0.8, top: 0.3)]
        var wildlife = Wildlife(Self.herds, day: 2, hour: 0, on: ground), at = camp + SIMD2(1.9, 0), goal = at, wait = 10.0, snorts = 0
        for step in 0..<Int(SessionClock.dayLength / picture) {
            var velocity = SIMD2<Double>.zero
            let way = goal - at, far = simd_length(way)
            if wait > 0 { wait -= picture } else if far > 0.4 { velocity = way / far * LocomotionRules.walkSpeed } else {
                let turn = random.nextDouble() * 2 * .pi
                (wait, goal) = (8 + 14 * random.nextDouble(), camp + SIMD2(sin(turn), cos(turn)) * (2 + 6 * random.nextDouble()))
            }
            at = Self.walk(from: at, velocity * picture, on: ground)
            snorts += wildlife.step(picture, hour: Double(step) * picture / SessionClock.dayLength, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground).count
        }
        #expect(snorts <= 2, "\(snorts) times on one day")
    }
}
