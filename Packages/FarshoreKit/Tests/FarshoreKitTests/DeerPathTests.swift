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

    /// Somebody who runs after the nearest of a group, as whoever plays does it: round trees and the deer themselves, and not up a cliff.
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
            at = Self.walk(from: at, velocity * picture, past: wildlife.bodies(round: at), on: ground)
            wildlife.step(picture, hour: hour, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground)
            each(before, wildlife.deer, at)
        }
        return at
    }

    /// One step of theirs, as `PlayerNode` takes it.
    private static func walk(from at: SIMD2<Double>, _ step: SIMD2<Double>, past deer: [Obstacle], on ground: DeerGround) -> SIMD2<Double> {
        guard step != .zero else { return at }
        var obstacles = ground.obstacles
        obstacles.others = deer
        let deepest = ground.terrain.definition.seaLevel - LocomotionRules.wadingDepth
        for (way, _) in LocomotionRules.ways(round: step) {
            let end = obstacles.step(from: at, to: at + way)
            guard simd_dot(end - at, step) > 0, ground.terrain.height(atX: end.x, z: end.y) > deepest, LocomotionRules.canStand(atX: end.x, z: end.y, on: ground.terrain) else { continue }
            return end
        }
        return at
    }

    /// Forty-five metres from where that group is at that hour. The first of the eight sides is south of it, the third one east.
    private static func side(_ side: Int, of herd: Int, hour: Double) -> SIMD2<Double> {
        let way = Double(side) * .pi / 4
        return herds[herd].place(at: hour) + SIMD2(sin(way), cos(way)) * 45
    }
    /// Where somebody may come from who is after that group: from all around it, wherever they can be.
    private static func sides(of herd: Int) -> [SIMD2<Double>] {
        (0..<8).map { side($0, of: herd, hour: 0.05) }.filter { spot in
            let isDry = island.terrain.height(atX: spot.x, z: spot.y) > island.terrain.definition.seaLevel - 0.5
            return isDry && LocomotionRules.canStand(atX: spot.x, z: spot.y, on: island.terrain) && island.isClear(spot, 0.4)
        }
    }

    // MARK: - Somebody is after them

    /// **None of them ever stands there like a statue while it runs for its life, and none runs round and round**, whichever way it is chased and for
    /// how long. And as soon as there is nobody after them any more it is over, wherever that was.
    @Test(arguments: 0..<4) func whoeverIsAfterThemTheyGetOn(herd: Int) {
        var longest = 0.0, where_ = "", left: [String] = [], pictures = 0, isAsFarAsBefore = 0
        for (n, start) in Self.sides(of: herd).enumerated() {
            for day in 1...2 {
                var wildlife = Wildlife(Self.herds, day: day, hour: 0.05, on: Self.island), still: [Int: Double] = [:], trail: [Int: [SIMD2<Double>]] = [:]
                chase(&wildlife, herd, from: start, seconds: 60) { before, after, _ in
                    for (was, deer) in zip(before, after) {
                        let isStill = flees(deer) && simd_distance(was.place, deer.place) < 0.3 * Self.picture
                        still[deer.id] = isStill ? still[deer.id, default: 0] + Self.picture : 0
                        trail[deer.id] = flees(deer) ? trail[deer.id, default: []] + [deer.place] : []
                        if let spots = trail[deer.id], case let then = spots.count - 1 - Int(3 / Self.picture), then >= 0 {
                            pictures += 1
                            if simd_distance(spots[then], deer.place) < 4 { isAsFarAsBefore += 1 }
                        }
                        guard let long = still[deer.id], long > longest else { continue }
                        (longest, where_) = (long, "\(deer.id) from side \(n) on day \(day), at \(deer.place)")
                    }
                }
                for _ in 0..<Int(30 / 0.1) { wildlife.step(0.1, hour: 0.06, near: nil, on: Self.island) }
                for deer in wildlife.deer where flees(deer) { left.append("\(deer.id) from side \(n) on day \(day), at \(deer.place)") }
            }
        }
        #expect(longest < 0.7, "\(longest) s: \(where_)")
        let share = Double(isAsFarAsBefore) / Double(max(pictures, 1))
        #expect(share < 0.1, "in \(100 * share) % of the time they are where they were three seconds before")
        #expect(left.isEmpty, "\(left.count) still run from nobody: \(left.prefix(3))")
    }

    /// A row of posts with no way through between them.
    private static func fence(from: SIMD2<Double>, to: SIMD2<Double>) -> [Obstacle] {
        let posts = Int(simd_distance(from, to) / 0.5)
        return (0...posts).map { n in
            let at = from + (to - from) * Double(n) / Double(posts)
            return Obstacle(x: at.x, z: at.y, radius: 0.4)
        }
    }
    /// Thirty metres deep, and open towards the south.
    private static func alley(_ wide: Double) -> DeerGround {
        let west = 32 - wide / 2, east = 32 + wide / 2
        let sides = fence(from: SIMD2(west, 12), to: SIMD2(west, 42)) + fence(from: SIMD2(east, 12), to: SIMD2(east, 42))
        return DeerGround(terrain: Ground.flat(), cover: nil, obstacles: Obstacles(sides + fence(from: SIMD2(west, 12), to: SIMD2(east, 12))))
    }
    private func one(at place: SIMD2<Double>) -> [Herd] { [Herd([.doe], open: [place], shade: [place])] }

    /// **Nor do they after a minute of it**, when they have come to the cliffs. There are pockets in those where a way that looks like one is none, and
    /// whoever tried the same one again and again would stand there for half a minute, as they did in these.
    @Test(arguments: [(0, 0.05, 1, 7), (0, 0.05, 4, 1), (0, 0.3, 1, 4), (0, 0.3, 3, 3), (1, 0.05, 3, 5), (1, 0.3, 3, 5)]) func theyGetOutOfThePocketsInTheCliffs(herd: Int, hour: Double, day: Int, side: Int) {
        var wildlife = Wildlife(Self.herds, day: day, hour: hour, on: Self.island), still = [Double](repeating: 0, count: wildlife.deer.count), longest = 0.0
        chase(&wildlife, herd, from: Self.side(side, of: herd, hour: hour), seconds: 90, hour: hour) { before, after, _ in
            for (was, deer) in zip(before, after) where deer.herd == herd {
                still[deer.id] = flees(deer) && simd_distance(was.place, deer.place) < 0.001 ? still[deer.id] + Self.picture : 0
                longest = max(longest, still[deer.id])
            }
        }
        #expect(longest < 2, "one of them stands there for \(longest) s")
    }

    /// One in a blind alley, with somebody in the mouth of it: it comes out past them, and not through them. Where there is hardly room for the two
    /// of them side by side it brushes past.
    @Test(arguments: [(10.0, 1.2), (5, 0.43), (3, 0.43), (2.2, 0.43)]) func whoIsCorneredBreaksOut(wide: Double, near: Double) {
        let alley = Self.alley(wide), end = SIMD2(32.0, 18)
        for heading in 1...6 {
            var wildlife = Wildlife(one(at: end), day: 1, hour: 0, on: alley), nearest = Double.infinity, isOut = false
            wildlife.put([Deer(id: heading, kind: .doe, herd: 0, place: end, heading: Double(heading), doing: .grazes(1e6))])
            chase(&wildlife, 0, from: SIMD2(32, 46), seconds: 30, hour: 0, on: alley) { _, after, at in
                nearest = min(nearest, simd_distance(after[0].place, at))
                isOut = isOut || after[0].place.y > 43
            }
            #expect(isOut, "looking \(heading) it is still in there")
            #expect(nearest > near, "looking \(heading) it comes as near as \(nearest) m")
        }
    }

    /// **Whoever stands still is not after them any more.** One that cannot get farther from them than this does not run to and fro there for good.
    @Test(arguments: 1...6) func itIsOverWhenNobodyMoves(heading: Int) {
        var pen = Self.alley(18)
        for post in Self.fence(from: SIMD2(23, 36), to: SIMD2(41, 36)) { pen.obstacles.add(post) }
        var wildlife = Wildlife(one(at: SIMD2(32, 24)), day: 1, hour: 0, on: pen), long = 0.0
        wildlife.put([Deer(id: heading, kind: .doe, herd: 0, place: SIMD2(32, 24), heading: Double(heading), doing: .grazes(1e6))])
        let at = chase(&wildlife, 0, from: SIMD2(32, 46), seconds: 10, hour: 0, on: pen) { _, _, _ in }
        #expect(flees(wildlife.deer[0]))
        while flees(wildlife.deer[0]), long < 60 {
            wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: at, speed: 0), on: pen)
            long += Self.picture
        }
        #expect(long < 15, "looking \(heading) it runs for \(long) s, \(simd_distance(wildlife.deer[0].place, at)) m from somebody who only stands there")
    }

    /// Whoever only walks on while one of them brushes past them walks on, and is not thrown aside by it.
    @Test(arguments: [3.0, 2.2]) func whoeverTheyBrushPastWalksOn(wide: Double) {
        let alley = Self.alley(wide), end = SIMD2(32.0, 18), step = SIMD2(0, -LocomotionRules.walkSpeed * Self.picture)
        var most = 0.0, nearest = Double.infinity
        for heading in 1...12 {
            var wildlife = Wildlife(one(at: end), day: 1, hour: 0, on: alley), at = SIMD2(31.6 + Double(heading) / 15, 46)
            wildlife.put([Deer(id: heading, kind: .doe, herd: 0, place: end, heading: Double(heading), doing: .grazes(1e6))])
            for _ in 0..<Int(20 / Self.picture) {
                let was = at
                at = Self.walk(from: at, step, past: wildlife.bodies(round: at), on: alley)
                wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: at, speed: LocomotionRules.walkSpeed), on: alley)
                most = max(most, simd_distance(was, at))
                nearest = min(nearest, simd_distance(wildlife.deer[0].place, at))
            }
        }
        #expect(nearest < 0.6, "none of them came near")
        #expect(most < simd_length(step) * 1.05, "\(most) m in one picture")
    }

    /// Two on a ledge that has only one way out, out of breath, and each of them a little in the way of the other: one goes first.
    @Test(arguments: [30.0, 60, 120]) func nobodyWaitsForOneThatWaitsForThem(pictures: Double) {
        let danger = SIMD2(414.46, 223.02), ledge = [(SIMD2(450.89, 208.56), -1.31), (SIMD2(450.70, 209.39), Double.pi)]
        var wildlife = Wildlife(Self.herds, day: 1, hour: 0.3, on: Self.island)
        wildlife.put(ledge.enumerated().map { Deer(id: $0, kind: .doe, herd: 1, place: $1.0, heading: $1.1, speed: 0.5, doing: .flees(15), fear: 1, minds: danger) })
        for _ in 0..<Int(4 * pictures) { wildlife.step(1 / pictures, hour: 0.3, near: Wildlife.Somebody(place: danger, speed: 2.8), on: Self.island) }
        for (deer, was) in zip(wildlife.deer, ledge) {
            let far = simd_distance(deer.place, was.0)
            #expect(far > 6, "\(deer.id) has got \(far) m away")
        }
    }

    /// Two that stand back to back set off, and do not throw each other forward.
    @Test func nobodyIsThrownForwardByOneBehindThem() {
        let ground = DeerGround(terrain: Ground.flat(), cover: nil, obstacles: .none), danger = SIMD2(20.0, 32)
        var wildlife = Wildlife(one(at: SIMD2(32, 32)), day: 1, hour: 0, on: ground), most = 0.0
        wildlife.put([0, 1].map { Deer(id: $0, kind: .doe, herd: 0, place: SIMD2(32, 32 + 0.5 * Double($0)), heading: $0 == 0 ? .pi : 0, doing: .flees(0), fear: 1, minds: danger) })
        for _ in 0..<15 {
            let before = wildlife.deer
            wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: danger, speed: 2.8), on: ground)
            for (was, deer) in zip(before, wildlife.deer) { most = max(most, simd_distance(was.place, deer.place) - deer.speed * Self.picture) }
        }
        #expect(most < 0.02, "\(most) m farther than its legs take it")
    }

    /// It slows down before a wall. And if it has run against something all the same it gets up speed again from there.
    @Test func nobodyGallopsIntoAWall() {
        let alley = Self.alley(10)
        var stops = 0, most = 0.0
        for day in 1...12 {
            var wildlife = Wildlife(one(at: SIMD2(32, 18)), day: day, hour: 0, on: alley), paces: [Double] = [], since = 0
            chase(&wildlife, 0, from: SIMD2(32, 46), seconds: 25, hour: 0, on: alley) { before, after, _ in
                paces = paces.suffix(3) + [simd_distance(before[0].place, after[0].place) / Self.picture]
                since += 1
                guard paces.count == 4 else { return }
                // Within a tenth of a second.
                most = max(most, paces[3] - paces[0])
                if paces[0] - paces[3] > 2.5, since > 10 { (stops, since) = (stops + 1, 0) }
            }
        }
        #expect(stops < 12, "\(stops) times it stops dead")
        #expect(most < 1.5, "it is \(most) m/s faster a tenth of a second later")
    }

    /// With somebody below them they get away along a hillside, and not straight up it.
    @Test func theyRunAlongAHillsideRatherThanUpIt() {
        var steep = 0.0, all = 0.0
        for day in 1...8 {
            var wildlife = Wildlife(one(at: SIMD2(32, 45)), day: day, hour: 0, on: Self.hillside)
            chase(&wildlife, 0, from: SIMD2(32, 62), seconds: 5, hour: 0, on: Self.hillside) { before, after, _ in
                guard flees(after[0]) else { return }
                let far = simd_distance(before[0].place, after[0].place)
                all += far
                if !Self.hillside.canStand(after[0].place) { steep += far }
            }
        }
        #expect(all > 200 && steep < all * 0.6, "\(steep) m of \(all)")
    }

    /// Running for its life it goes where it would not stand about: out of a pit with sides as steep as a roof.
    @Test func inFlightItGetsOutOfAPit() {
        let middle = SIMD2(32.0, 32), ground = DeerGround(terrain: Ground.drawn { x, z in 40 + min(max(simd_distance(SIMD2(x, z), middle) - 9, 0), 12) }, cover: nil, obstacles: .none)
        for day in 1...6 {
            var wildlife = Wildlife(one(at: middle), day: day, hour: 0, on: ground)
            chase(&wildlife, 0, from: middle + SIMD2(0, 8), seconds: 10, hour: 0, on: ground) { _, _, _ in }
            let far = simd_distance(wildlife.deer[0].place, middle)
            #expect(far > 20, "on day \(day) it is \(far) m from the middle")
        }
    }

    /// A step in the ground that is narrower than its stride does not hold it up.
    @Test func aStepInTheGroundIsNoWall() {
        let ground = DeerGround(terrain: Ground.drawn { _, z in z < 31.5 ? 51.5 : 50 }, cover: nil, obstacles: .none)
        var longest = 0.0, over = 0
        for day in 1...12 {
            var wildlife = Wildlife(one(at: SIMD2(32, 40)), day: day, hour: 0, on: ground), still = 0.0
            chase(&wildlife, 0, from: SIMD2(32, 56), seconds: 5, hour: 0, on: ground) { before, after, _ in
                still = flees(after[0]) && simd_distance(before[0].place, after[0].place) < 0.3 * Self.picture ? still + Self.picture : 0
                longest = max(longest, still)
            }
            if wildlife.deer[0].place.y < 31 { over += 1 }
        }
        #expect(longest < 0.3 && over > 2, "it stands there for \(longest) s, and \(over) get over")
    }

    /// It runs in a bow round whatever there is, and does not change its mind at every step.
    @Test func inFlightTheyDoNotDither() {
        var round = 0.0, far = 0.0
        for herd in Self.herds.indices {
            for start in Self.sides(of: herd) {
                var wildlife = Wildlife(Self.herds, day: 1, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 45) { before, after, _ in
                    for (was, deer) in zip(before, after) where flees(deer) {
                        round += turned(deer, since: was)
                        far += simd_distance(was.place, deer.place)
                    }
                }
            }
        }
        #expect(round < far * 0.09, "\(round) radians in \(far) m")
    }

    /// Where it cannot get away it runs on for as long as somebody is after it, out of breath or not.
    @Test func inAPenItKeepsRunning() {
        let middle = SIMD2(32.0, 32), herd = Herd([.doe], open: [middle], shade: [middle])
        let fence = (0..<180).map { n -> Obstacle in
            let way = Double(n) * .pi / 90
            return Obstacle(x: middle.x + sin(way) * 15, z: middle.y + cos(way) * 15, radius: 0.4)
        }
        let ground = DeerGround(terrain: Ground.flat(), cover: nil, obstacles: Obstacles(fence))
        for day in 1...4 {
            var wildlife = Wildlife([herd], day: day, hour: 0, on: ground), stops = 0
            chase(&wildlife, 0, from: middle + SIMD2(0, 10), seconds: 40, hour: 0, on: ground) { before, after, _ in
                if flees(before[0]), !flees(after[0]) { stops += 1 }
            }
            #expect(flees(wildlife.deer[0]) && stops == 0, "on day \(day) it stopped \(stops) times")
        }
    }

    /// As steep as a roof in the north, and level from there on.
    private static let hillside = DeerGround(terrain: Ground.drawn { _, z in 30 + max(40 - z, 0) * 0.95 }, cover: nil, obstacles: .none)

    /// Out of breath on a hillside it goes on to where it can stand about, and past the one that stands there already.
    @Test func whoComesToRestOnAHillsideGoesOnToLevelGround() {
        for (beside, heading) in [(0.0, 0.0), (0.1, 0.0), (0.4, 0.0), (3.0, 0.0), (3.0, Double.pi)] {
            var wildlife = Wildlife([], day: 1, hour: 0, on: Self.hillside), longest = 0.0, still = 0.0, long = 0.0
            wildlife.put([Deer(id: 0, kind: .doe, herd: 0, place: SIMD2(32, 40.4), heading: 0, doing: .minds(60)),
                          Deer(id: 1, kind: .doe, herd: 1, place: SIMD2(32 + beside, 38.4), heading: heading, speed: DeerRules.trot, doing: .flees(20))])
            while flees(wildlife.deer[1]), long < 20 {
                let was = wildlife.deer[1].place
                wildlife.step(Self.picture, hour: 0, near: nil, on: Self.hillside)
                still = simd_distance(was, wildlife.deer[1].place) < 0.3 * Self.picture ? still + Self.picture : 0
                (longest, long) = (max(longest, still), long + Self.picture)
            }
            #expect(longest < 0.7 && long < 4, "\(beside) m beside the other one, looking \(heading), it is still for \(longest) s, and stops after \(long) s")
            let end = wildlife.deer[1].place, steep = Self.hillside.terrain.steepness(atX: end.x, z: end.y, within: 0.6)
            #expect(steep < 0.85, "\(beside) m beside the other one, looking \(heading), it stops at \(end)")
        }
    }

    /// They run side by side, and not through one another. And as they make way for each other they do not slide sideways.
    @Test(arguments: 0..<4) func inFlightTheyKeepApart(herd: Int) {
        var nearest = Double.infinity, inside = 0.0, aside = 0.0
        for start in Self.sides(of: herd) {
            for day in 1...2 {
                var wildlife = Wildlife(Self.herds, day: day, hour: 0.05, on: Self.island)
                chase(&wildlife, herd, from: start, seconds: 30) { before, after, _ in
                    for (was, deer) in zip(before, after) {
                        let way = deer.place - was.place, ahead = SIMD2(sin(deer.heading), cos(deer.heading)), forth = simd_dot(way, ahead)
                        aside += max(simd_length(way - ahead * forth) - 0.55 * abs(forth) - 0.0005, 0)
                    }
                    for one in after { for other in after where other.id > one.id {
                        let far = simd_distance(one.place, other.place)
                        nearest = min(nearest, far)
                        if far < 0.6 { inside += Self.picture }
                    } }
                }
            }
        }
        #expect(nearest > 0.45 && inside < 0.5, "\(nearest) m, and \(inside) s nearer than that")
        #expect(aside < 0.4, "\(aside) m sideways")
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

    /// Something that grows there or lies there, and a fire above all: they go round all of that.
    @Test(arguments: [false, true]) func inFlightTheyGoRoundThings(isAFire: Bool) {
        let start = SIMD2(32.0, 44)
        for day in 1...8 {
            // Three of them across the way that it runs off, with room to go through between them.
            let things = [SIMD2(26.0, 30), SIMD2(32, 28), SIMD2(38, 30)], round = things.map { Obstacle(x: $0.x, z: $0.y, radius: 0.8, top: 0.3) }
            var ground = DeerGround(terrain: Ground.flat(), cover: nil, obstacles: .none)
            if isAFire { ground.obstacles.fires = round } else { ground.obstacles = Obstacles(round) }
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

    /// It goes home the way it came, but not twice round a ring that it has run twice.
    @Test func theyDoNotGoRoundInRingsAgainOnTheirWayHome() {
        let home = SIMD2(150.0, 150), ground = WildlifeTests.meadow, picture = 0.05
        var wildlife = Wildlife(one(at: home), day: 1, hour: 0, on: ground), ran = 0.0, long = 0.0, time = 0.0
        /// Lets one picture go by.
        /// - Returns: how far that has got it.
        func go(_ somebody: SIMD2<Double>?) -> Double {
            let was = wildlife.deer[0].place
            wildlife.step(picture, hour: 0, near: somebody.map { Wildlife.Somebody(place: $0, speed: 2.8) }, on: ground)
            return simd_distance(was, wildlife.deer[0].place)
        }
        // Somebody is always right behind it, on the outside of a ring round its home.
        for _ in 0..<Int(70 / picture) {
            let me = wildlife.deer[0].place, out = me - home, far = max(simd_length(out), 0.1)
            let way = simd_normalize(SIMD2(out.y, -out.x) / far + out / far * min(max((45 - far) / 15, -1), 1))
            ran += go(me - way * 9)
        }
        while simd_distance(wildlife.deer[0].place, home) > 16, time < 900 { (long, time) = (long + go(nil), time + picture) }
        #expect(ran > 520 && long < 360 && time < 900, "it ran \(ran) m, and walks \(long) m until it is home, in \(time) s")
    }

    /// **They do not walk back up to whoever has chased them**, and has only stood there since: they go home in a bow round them.
    @Test(arguments: 0..<4) func theyKeepOffWhoeverHasChasedThem(herd: Int) {
        let picture = 0.05
        var flights = 0, nearest = (far: Double.infinity, what: "")
        for from in Self.sides(of: herd) {
            var wildlife = Wildlife(Self.herds, day: 1, hour: 0.05, on: Self.island)
            let at = chase(&wildlife, herd, from: from, seconds: 20, picture: picture) { _, _, _ in }
            for step in 0..<Int(300 / picture) {
                let before = wildlife.deer
                wildlife.step(picture, hour: 0.05, near: Wildlife.Somebody(place: at, speed: 0), on: Self.island)
                // It takes them a while to be out of breath.
                guard Double(step) * picture > 30 else { continue }
                for (was, deer) in zip(before, wildlife.deer) where deer.herd == herd {
                    let far = simd_distance(deer.place, at)
                    if far < nearest.far { nearest = (far, "\(far) m from \(at) after \(Double(step) * picture) s, chased from \(from)") }
                    if flees(deer), !flees(was) { flights += 1 }
                }
            }
        }
        #expect(flights == 0, "they took flight \(flights) times more")
        #expect(nearest.far > 9, "one comes as near as \(nearest.what)")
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

    /// **And past two of them**, as with the fire where they came ashore and a shelter not far from it.
    @Test(arguments: [(SIMD2(262.0, 276), SIMD2(292.0, 254)), (SIMD2(250, 264), SIMD2(259, 228)), (SIMD2(262, 270), SIMD2(222, 230))])
    func theyGetHomePastTwoCamps(shelter: SIMD2<Double>, from: SIMD2<Double>) {
        let landing = IslandDefinition.farshore02.landing!, picture = 0.05
        var ground = Self.island
        ground.camps = [landing, shelter]
        // Where they are of a morning if somebody lives there.
        let group = Wildlife(Self.herds, day: 1, hour: 0.05, on: ground).deer.filter { $0.herd == 0 }, home = group.map(\.place).reduce(.zero, +) / Double(group.count)
        var wildlife = Wildlife(Self.herds, day: 1, hour: 0.05, on: ground), long = 0.0, walked = 0.0
        wildlife.put([Deer(id: 0, kind: .doe, herd: 0, place: from, heading: 0, doing: .grazes(0.1))])
        while simd_distance(wildlife.deer[0].place, home) > 20, long < 900 {
            let was = wildlife.deer[0].place
            wildlife.step(picture, hour: 0.05, near: nil, on: ground)
            (long, walked) = (long + picture, walked + simd_distance(was, wildlife.deer[0].place))
        }
        #expect(long < 330, "with a shelter at \(shelter) it has walked \(walked) m after \(long) s, and it was \(simd_distance(from, home)) m from home")
    }

    /// If there is a wall on one side of somebody's camp they find the way round the other side of it.
    @Test(arguments: [-1.0, 1]) func ifThereIsNoWayRoundOnOneSideTheyTryTheOther(side: Double) {
        let home = SIMD2(150.0, 90), camp = SIMD2(150.0, 160)
        var ground = WildlifeTests.meadow
        ground.camps = [camp]
        ground.obstacles = Obstacles(Self.fence(from: camp + SIMD2(side * 5, 0), to: camp + SIMD2(side * 120, 0)))
        for day in 1...4 {
            // Its shortest way would be past that side.
            var wildlife = Wildlife([Herd([.doe], open: [home], shade: [SIMD2(150 + side * 3, 232)])], day: day, hour: 0.4, on: ground), long = 0.0, nearest = Double.infinity
            while simd_distance(wildlife.deer[0].place, home) > 16, long < 900 {
                wildlife.step(0.05, hour: 0, near: nil, on: ground)
                (long, nearest) = (long + 0.05, min(nearest, simd_distance(wildlife.deer[0].place, camp)))
            }
            #expect(long < 400 && nearest > DeerGround.shy - 1, "on day \(day) it is there after \(long) s, and comes as near as \(nearest) m")
        }
    }

    /// Whoever is after them, they do not run through a camp either.
    @Test func inFlightTheyKeepOffACamp() {
        let place = SIMD2(150.0, 150), camp = SIMD2(150.0, 128)
        var nearest = Double.infinity
        for day in 1...12 {
            // Somebody has only just begun to live there.
            var ground = WildlifeTests.meadow, wildlife = Wildlife(one(at: place), day: day, hour: 0, on: ground)
            ground.camps = [camp]
            chase(&wildlife, 0, from: place + SIMD2(0, 16), seconds: 20, hour: 0, on: ground) { _, after, _ in nearest = min(nearest, simd_distance(after[0].place, camp)) }
        }
        #expect(nearest > 3 && nearest < 12, "\(nearest) m")
    }

    // MARK: - Room for their heads

    /// Wherever the day begins for them, there is no trunk where their heads go down.
    @Test func theDayBeginsWithRoomForTheirHeads() {
        var without: [String] = []
        for day in 0..<40 {
            for hour in [0.0, 0.3, 0.6] {
                for deer in Wildlife(Self.herds, day: day, hour: hour, on: Self.island).deer where !Self.island.hasHeadroom(deer.place, deer.heading) { without.append("\(deer.id) on day \(day) at \(hour)") }
            }
        }
        #expect(without.isEmpty, "\(without.count): \(without.prefix(3))")
    }

    /// One that has stopped right in front of a trunk takes a few steps before it eats.
    @Test func whoHasNoRoomForItsHeadGoesOnFirst() {
        let place = SIMD2(32.0, 32)
        for heading in stride(from: 0.0, to: 6, by: 0.8) {
            let trunk = place + SIMD2(sin(heading), cos(heading)) * 0.9, ground = DeerGround(terrain: Ground.flat(), cover: nil, obstacles: Obstacles([Obstacle(x: trunk.x, z: trunk.y, radius: 0.25)]))
            var wildlife = Wildlife(one(at: place), day: 1, hour: 0, on: ground), long = 0.0, isEating = false
            wildlife.put([Deer(id: 0, kind: .doe, herd: 0, place: place, heading: heading, doing: .looks(3))])
            while !isEating, long < 60 {
                wildlife.step(Self.picture, hour: 0, near: nil, on: ground)
                long += Self.picture
                if case .grazes = wildlife.deer[0].doing { isEating = true }
            }
            let end = wildlife.deer[0], hasRoom = ground.hasHeadroom(end.place, end.heading)
            #expect(isEating && hasRoom, "looking \(heading) it eats at \(end.place), looking \(end.heading)")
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
            at = Self.walk(from: at, velocity * picture, past: wildlife.bodies(round: at), on: ground)
            snorts += wildlife.step(picture, hour: Double(step) * picture / SessionClock.dayLength, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground).count
        }
        #expect(snorts <= 2, "\(snorts) times on one day")
    }
}
