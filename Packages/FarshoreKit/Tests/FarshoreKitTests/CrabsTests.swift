import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The crabs as they live, without anything to be seen of them.
struct CrabsTests {
    /// A beach that goes straight north: the sea to the west of it. The water's edge is at 150, and five metres to the west of that it is as deep as a crab needs it.
    static let beach: Shore = {
        let n = 361, row: [UInt16] = (0..<n).map { x in
            let high: Double = 12.0 + min(max((Double(x) - 150) * 0.18, -6), 2.5)
            return UInt16(high / 64 * 65_535)
        }
        let field = HeightField(width: n, depth: n, samples: (0..<n).flatMap { _ in row })
        return Shore(terrain: Terrain(field: field, definition: IslandDefinition(assetName: "beach", cellSize: 1, heightScale: 64, seaLevel: 12)), obstacles: .none)
    }()
    private static let homes = [SIMD2(151.2, 120.0), SIMD2(151.2, 180), SIMD2(151.2, 240)]
    private static let picture = 1.0 / 30, fast = LocomotionRules.walkSpeed

    private func some(_ homes: [SIMD2<Double>] = homes, day: Int = 1, on shore: Shore = beach) -> Crabs { Crabs(homes, day: day, on: shore) }
    /// Metres of water over the ground that it is on.
    private func depth(_ one: Crab, on shore: Shore = beach) -> Double { shore.sea - shore.ground(one.place) }
    private func isOff(_ one: Crab) -> Bool { if case .flees = one.doing { true } else { false } }
    private func threatens(_ one: Crab) -> Bool { if case .threatens = one.doing { true } else { false } }

    /// Lets time go by, with somebody who goes where they are told to. `nil` ends it.
    @discardableResult
    private func live(_ crabs: inout Crabs, from start: SIMD2<Double>, seconds: Double, on shore: Shore = beach,
                      steers: (Crabs, SIMD2<Double>) -> SIMD2<Double>?) -> SIMD2<Double> {
        var at = start
        for _ in 0..<Int(seconds / Self.picture) {
            guard let velocity = steers(crabs, at) else { break }
            at += velocity * Self.picture
            crabs.step(Self.picture, near: .init(place: at, speed: simd_length(velocity)), on: shore)
        }
        return at
    }
    private func pass(_ crabs: inout Crabs, _ seconds: Double, on shore: Shore = beach, each: (Crabs) -> Void = { _ in }) {
        for _ in 0..<Int(seconds / Self.picture) {
            crabs.step(Self.picture, near: nil, on: shore)
            each(crabs)
        }
    }
    private func toward(_ goal: SIMD2<Double>, from at: SIMD2<Double>, _ pace: Double) -> SIMD2<Double> {
        let way = goal - at, far = simd_length(way)
        return far < 0.05 ? .zero : way / far * pace
    }

    // MARK: - Nobody about

    /// They sit where the waves have just been, each of them at its own place, and another day not quite where they sat the day before.
    @Test func theySitOnWetSand() {
        var spots: Set<Int> = []
        for day in 0..<12 {
            let crabs = some(day: day)
            #expect(crabs.all.map(\.id) == [0, 1, 2])
            for (one, home) in zip(crabs.all, Self.homes) {
                #expect(Self.beach.isWet(one.place) && simd_distance(one.place, home) < 3.1 && one.sunk == 0 && one.speed == 0, "day \(day): \(one)")
                #expect((-0.41 ... -0.03).contains(depth(one)))
                spots.insert(Int(one.place.y * 100))
            }
        }
        #expect(spots.count > 30, "\(spots.count)")
    }

    /// The same day goes the same way, and another one does not.
    @Test func aDayIsWhatItIs() {
        func after(_ day: Int) -> [Crab] { var crabs = some(day: day); pass(&crabs, 60); return crabs.all }
        #expect(after(3) == after(3) && after(3) != after(4))
    }

    /// They pick at the sand and go a few steps along the water, and are never in a hurry about it. Nor do they get far, or up the beach.
    @Test func theyHaveSomethingToDo() {
        var crabs = some(day: 2), was = crabs.all, fed: [Int: Double] = [:], gone: [Int: Double] = [:], fastest = 0.0, farthest = 0.0, isWet = true
        pass(&crabs, 1_800) { crabs in
            for (one, before) in zip(crabs.all, was) {
                if case .feeds = one.doing { fed[one.id, default: 0] += Self.picture }
                let step = simd_distance(one.place, before.place)
                gone[one.id, default: 0] += step
                fastest = max(fastest, step / Self.picture)
                farthest = max(farthest, simd_distance(one.place, Self.homes[one.id]))
                isWet = isWet && Self.beach.isWet(one.place)
            }
            was = crabs.all
        }
        for id in 0..<3 { #expect((270...1_350).contains(fed[id] ?? 0) && (12...180).contains(gone[id] ?? 0), "number \(id): \(fed[id] ?? 0) s, \(gone[id] ?? 0) m") }
        #expect(isWet && farthest < 3.5, "\(farthest) m")
        #expect((0.15...0.3).contains(fastest), "\(fastest) m/s")
    }

    /// **A crab goes sideways**, whatever it is up to, and never ahead or back.
    @Test func theyGoSideways() {
        var crabs = some(day: 5), was = crabs.all, worst = 0.0, left = 0.0, right = 0.0, n = 0
        live(&crabs, from: SIMD2(170, 120), seconds: 600) { crabs, at in
            for (one, before) in zip(crabs.all, was) where before.sunk < 1 {
                let step = one.place - before.place, ahead = SIMD2(sin(one.heading), cos(one.heading)), side = SIMD2(cos(one.heading), -sin(one.heading))
                worst = max(worst, abs(simd_dot(step, ahead)))
                let along = simd_dot(step, side)
                #expect(abs(along - one.speed * Self.picture) < 1e-9)
                if along > 0 { left += along } else { right -= along }
            }
            was = crabs.all
            n += 1
            // From one of them to the next.
            return toward(Self.homes[(n / 1_500) % 3], from: at, Self.fast)
        }
        #expect(worst < 1e-9, "\(worst) m in one picture")
        #expect(left > 3 && right > 3, "\(left) m to its left and \(right) m to its right")
    }

    // MARK: - Somebody comes

    /// **Whoever comes sends them into the sea**, from whichever side that is, and there nobody sees them any more.
    @Test(arguments: [SIMD2(1.0, 0.0), SIMD2(0.7, 0.7), SIMD2(0, 1), SIMD2(0.05, -1), SIMD2(-1, 0.1)]) func whoeverComesSendsThemIntoTheSea(side: SIMD2<Double>) {
        for day in 1...8 {
            var crabs = some(day: day), second = 0.0, began: Double?, over: Double?, first = 99.0
            let sat = crabs.all[1].place
            live(&crabs, from: sat + side * 8, seconds: 30) { crabs, at in
                second += Self.picture
                let one = crabs.all[1], away = simd_distance(one.place, at)
                if isOff(one), began == nil { (began, first) = (second, away) }
                if one.sunk == 1 { over = second }
                // They stop two metres short of it.
                return over != nil ? nil : away > 2 ? toward(one.place, from: at, Self.fast) : .zero
            }
            #expect(began != nil && (3.0...3.8).contains(first), "day \(day): it lets them come to \(first) m")
            #expect((over ?? 99) - (began ?? 0) < 16, "day \(day): \(over ?? 99) s")
            #expect(depth(crabs.all[1]) > 0.8, "day \(day): \(depth(crabs.all[1])) m deep")
            #expect(crabs.all[0].sunk == 0 && crabs.all[2].sunk == 0, "the others have noticed nothing")
        }
    }

    /// **Nobody who runs up to one is too late.** From the land they have got to it before it is in water that is too deep, and they have some seconds.
    @Test func whoeverRunsGetsToIt() {
        for day in 1...8 {
            var crabs = some(day: day), seconds = 0.0
            live(&crabs, from: SIMD2(165, 172), seconds: 20) { crabs, at in
                if crabs.nearest(to: at, on: Self.beach)?.id == 1 { seconds += Self.picture }
                return crabs.all[1].sunk > 0 ? nil : toward(crabs.all[1].place, from: at, simd_distance(crabs.all[1].place, at) > 1.4 ? Self.fast : 0.8)
            }
            #expect(seconds > 2.5, "day \(day): \(seconds) s")
        }
    }

    /// **Whoever stands still may watch them**, from two steps away.
    @Test func whoeverStandsStillMayWatch() {
        var isOffAtAll = false, fed = 0
        for day in 1...6 {
            var crabs = some(day: day)
            let at = crabs.all[1].place + SIMD2(2.9, 0)
            live(&crabs, from: at, seconds: 40) { crabs, _ in
                isOffAtAll = isOffAtAll || isOff(crabs.all[1]) || threatens(crabs.all[1])
                if case .feeds = crabs.all[1].doing { fed += 1 }
                return .zero
            }
        }
        #expect(!isOffAtAll && fed > 200)
    }

    /// It does not run past somebody who is in its way, if there is another one.
    @Test func itDoesNotRunPastSomebody() {
        for day in 1...8 {
            var crabs = some(day: day), nearest = 99.0
            let at = crabs.all[1].place + SIMD2(-3.4, 0.3)
            // Out of the water, and then they stand there.
            live(&crabs, from: at, seconds: 25) { crabs, at in
                let one = crabs.all[1]
                nearest = min(nearest, simd_distance(one.place, at))
                return one.sunk == 1 ? nil : isOff(one) || nearest < 1.9 ? .zero : toward(one.place, from: at, Self.fast)
            }
            #expect(nearest > 1.3, "day \(day): \(nearest) m")
            #expect(crabs.all[1].sunk == 1, "day \(day): it is still there")
        }
    }

    /// **Whoever gets into its way later on it runs round as well.**
    @Test func itFindsAnotherWayIfItHasTo() throws {
        for day in 1...8 {
            var crabs = some(day: day), nearest = 99.0
            let at = crabs.all[1].place + SIMD2(3.2, 0)
            live(&crabs, from: at, seconds: 2) { crabs, _ in isOff(crabs.all[1]) ? nil : SIMD2(-Self.fast, 0) }
            var goal: SIMD2<Double>?
            if case .flees(let there) = crabs.all[1].doing { goal = there }
            // Two of them, then: the other one stands between it and where it wants to go.
            let from = crabs.all[1].place, other = from + simd_normalize(try #require(goal) - from) * 2.4
            live(&crabs, from: other, seconds: 25) { crabs, at in
                nearest = min(nearest, simd_distance(crabs.all[1].place, at))
                return crabs.all[1].sunk == 1 ? nil : .zero
            }
            #expect(nearest > 1.1 && crabs.all[1].sunk == 1, "day \(day): \(nearest) m")
        }
    }

    /// Where somebody has built all round it, it stands its ground for as long as they are there.
    @Test func withNoWayOutItThreatens() throws {
        var crabs = some([Self.homes[1]]), up = 0.0, down = 0, wall = Self.beach
        let sat = crabs.all[0].place
        for n in 0..<40 { wall.obstacles.add(Obstacle(x: sat.x + sin(Double(n) * .pi / 20) * 1.6, z: sat.y + cos(Double(n) * .pi / 20) * 1.6, radius: 0.2)) }
        #expect(wall.wayOut(from: sat, past: nil) == nil)
        let at = live(&crabs, from: sat + SIMD2(8, 0), seconds: 12, on: wall) { crabs, at in
            if threatens(crabs.all[0]) { up += Self.picture } else if up > 0 { down += 1 }
            return simd_distance(crabs.all[0].place, at) > 1.4 ? toward(crabs.all[0].place, from: at, Self.fast) : .zero
        }
        #expect(up > 8 && down == 0 && simd_distance(crabs.all[0].place, at) < 2, "for \(up) s, and not in \(down) pictures after that")
        // Whoever has gone off a few steps is not somebody to be afraid of any more, although they are still there.
        let away = live(&crabs, from: at, seconds: 6, on: wall) { crabs, at in simd_distance(crabs.all[0].place, at) < 5 ? SIMD2(Self.fast, 0) : .zero }
        up = 0
        live(&crabs, from: away, seconds: 30, on: wall) { crabs, _ in
            if threatens(crabs.all[0]) { up += Self.picture }
            return .zero
        }
        #expect(up == 0 && crabs.all[0].sunk == 0, "for \(up) s with nobody within five metres")
    }

    /// **Somebody right beside it it threatens**: it turns to them and holds up its claws. After that it is off again, and has no time for that for a while.
    @Test func itHoldsUpItsClaws() {
        for day in 1...8 {
            var crabs = some(day: day), longest = 0.0, now = 0.0, all = 0.0, off = 9.0, wentOn = false, deepest = -9.0
            live(&crabs, from: crabs.all[1].place + SIMD2(6, -2), seconds: 12) { crabs, at in
                let one = crabs.all[1], way = at - one.place
                if threatens(one) {
                    (now, all) = (now + Self.picture, all + Self.picture)
                    longest = max(longest, now)
                    deepest = max(deepest, depth(one))
                    #expect(one.speed.magnitude < 0.8)
                    off = abs((atan2(way.x, way.y) - one.heading).remainder(dividingBy: 2 * .pi))
                } else {
                    if longest > 0, isOff(one) { wentOn = true }
                    now = 0
                }
                return simd_length(way) > 0.8 ? toward(one.place, from: at, Self.fast) : .zero
            }
            #expect((1.5...4).contains(longest) && off < 0.15 && wentOn, "day \(day): for \(longest) s, \(off) radians off, \(wentOn)")
            #expect(all < 6, "day \(day): for \(all) of 12 s")
            #expect(deepest < 0.2, "day \(day): it holds them up in the water, \(deepest) m deep")
            // The next time it does it again.
            pass(&crabs, 150)
            var isAgain = false
            live(&crabs, from: crabs.all[1].place + SIMD2(6, -2), seconds: 8) { crabs, at in
                isAgain = isAgain || threatens(crabs.all[1])
                return simd_distance(crabs.all[1].place, at) > 0.8 ? toward(crabs.all[1].place, from: at, Self.fast) : .zero
            }
            #expect(isAgain, "day \(day)")
        }
    }

    /// **They come back when nobody is there any more**, and out of the water it is a while before they do.
    @Test func theyComeBack() {
        var spots: Set<Int> = [], long = 0.0
        for day in 1...6 {
            var crabs = some(day: day), seconds = 0.0
            func chase(_ crabs: inout Crabs) -> SIMD2<Double> {
                live(&crabs, from: crabs.all[1].place + SIMD2(9, 0), seconds: 30) { crabs, at in
                    crabs.all[1].sunk == 1 ? nil : simd_distance(crabs.all[1].place, at) > 2 ? toward(crabs.all[1].place, from: at, Self.fast) : .zero
                }
            }
            let at = chase(&crabs)
            #expect(crabs.nearest(to: at, on: Self.beach) == nil)
            var isOut = false
            live(&crabs, from: at, seconds: 150) { crabs, _ in
                isOut = isOut || crabs.all[1].sunk < 1
                return .zero
            }
            #expect(!isOut && crabs.all[1].sunk == 1, "day \(day): it comes out with somebody there")
            pass(&crabs, 60)
            #expect(crabs.all[1].sunk == 0 && Self.beach.isWet(crabs.all[1].place) && simd_distance(crabs.all[1].place, Self.homes[1]) < 3.5, "day \(day): \(crabs.all[1])")
            // And from the moment that it is gone, if nobody waits for it.
            var again = some(day: day)
            _ = chase(&again)
            for _ in 0..<Int(120 / Self.picture) where again.all[1].sunk == 1 {
                again.step(Self.picture, near: nil, on: Self.beach)
                seconds += Self.picture
            }
            #expect((20...90).contains(seconds), "day \(day): \(seconds) s")
            if case .goes(let goal) = again.all[1].doing { spots.insert(Int(goal.y * 10)) }
            // Through the water it does not take its time as it does on the sand.
            pass(&again, 60) { crabs in if case .goes = crabs.all[1].doing { long += Self.picture } }
        }
        #expect(spots.count > 3, "it always comes back to the same spot")
        #expect(long / 6 < 30, "it takes them \(long / 6) s")
    }

    // MARK: - Somebody takes one

    /// **From when somebody reaches for it, it stays where it is**, with its claws up, and nobody else can have it. Then it is gone, and in its place there is
    /// another one the next day.
    @Test func whoeverIsTakenIsGone() throws {
        var crabs = some(day: 3)
        let at = crabs.all[1].place + SIMD2(2.2, 0.4)
        let one = try #require(crabs.nearest(to: at, on: Self.beach))
        #expect(one.id == 1)
        crabs.reach(for: 1)
        #expect(crabs.nearest(to: at, on: Self.beach) == nil)
        live(&crabs, from: at, seconds: 6) { crabs, at in toward(crabs.all[1].place + SIMD2(0.5, 0), from: at, 1.4) }
        #expect(simd_distance(crabs.all[1].place, one.place) < 0.12 && crabs.all[1].isCaught && crabs.all[1].sunk == 0)
        let way = crabs.all[1].place + SIMD2(0.5, 0) - crabs.all[1].place
        #expect(abs((atan2(way.x, way.y) - crabs.all[1].heading).remainder(dividingBy: 2 * .pi)) < 0.2, "it looks somewhere else")
        crabs.take(1)
        #expect(crabs.all[1].sunk == 1 && !crabs.all[1].isCaught)
        #expect(crabs.nearest(to: crabs.all[1].place, on: Self.beach) == nil, "it can be had a second time")
        pass(&crabs, 0.9 * SessionClock.dayLength)
        #expect(crabs.all[1].sunk == 1 && crabs.all[0].sunk == 0)
        var next = crabs
        next.settle(day: 4, on: Self.beach)
        #expect(next.all.allSatisfy { $0.sunk == 0 && Self.beach.isWet($0.place) })
        // Whoever stays up all night sees it come out of the sea.
        var first: Double?
        pass(&crabs, 0.2 * SessionClock.dayLength) { crabs in if first == nil, crabs.all[1].sunk < 1 { first = depth(crabs.all[1]) } }
        #expect(crabs.all[1].sunk == 0 && Self.beach.isWet(crabs.all[1].place))
        #expect(first ?? 0 > 0.8, "\(String(describing: first)) m under water")
    }

    /// **Whoever only reached for it has not got it.** If they go away again it is off into the sea, as it would have been.
    @Test func whoeverLetsGoOfItHasNotGotIt() {
        var crabs = some(day: 3)
        let at = crabs.all[1].place + SIMD2(1.0, 0)
        crabs.reach(for: 1)
        live(&crabs, from: at, seconds: 6) { _, _ in .zero }
        #expect(crabs.all[1].isCaught && crabs.all[1].sunk == 0 && crabs.nearest(to: at, on: Self.beach) == nil)
        crabs.letGo(1)
        #expect(!crabs.all[1].isCaught && crabs.nearest(to: at, on: Self.beach)?.id == 1)
        live(&crabs, from: at, seconds: 0.2) { _, _ in .zero }
        #expect(isOff(crabs.all[1]) || threatens(crabs.all[1]), "\(crabs.all[1].doing)")
        // One that they have not reached for, or have already, does not mind.
        crabs.take(2)
        let before = crabs.all
        crabs.letGo(0)
        crabs.letGo(2)
        #expect(crabs.all == before)
    }

    /// **What comes down beside it sends it off**, a tree from farther away than a spear. An axe is nothing to it, and neither is anything while it is in the sand
    /// or somebody has it.
    @Test func whatComesDownBesideItSendsItOff() {
        func hears(_ racket: DeerRules.Racket, _ away: Double, _ before: (inout Crabs) -> Void = { _ in }) -> Bool {
            var crabs = some(day: 5)
            before(&crabs)
            crabs.hear(racket, at: crabs.all[1].place + SIMD2(away, 0), on: Self.beach)
            let others = [crabs.all[0], crabs.all[2]].contains { isOff($0) }
            #expect(!others, "\(racket), \(away) m")
            return isOff(crabs.all[1])
        }
        #expect(hears(.spear, 0.3) && hears(.spear, 2.8) && !hears(.spear, 3.2))
        #expect(hears(.tree, 11) && !hears(.tree, 13))
        #expect(!hears(.chopping, 0.5) && !hears(.digging, 0.5))
        // And so does one that is on its way somewhere.
        var walks = some(day: 5), isOnItsWay = false
        for _ in 0..<Int(300 / Self.picture) where !isOnItsWay {
            walks.step(Self.picture, near: nil, on: Self.beach)
            if case .goes = walks.all[1].doing { isOnItsWay = true }
        }
        walks.hear(.spear, at: walks.all[1].place + SIMD2(1, 0), on: Self.beach)
        #expect(isOnItsWay && isOff(walks.all[1]), "\(walks.all[1].doing)")
        let caught = hears(.tree, 0.3) { $0.reach(for: 1) }, hidden = hears(.tree, 0.3) { $0.take(1) }
        #expect(!caught && !hidden)
        // Nobody is there, so it goes to where the sea is nearest, and digs itself in.
        var crabs = some(day: 5)
        crabs.hear(.spear, at: crabs.all[1].place + SIMD2(0.4, 0), on: Self.beach)
        pass(&crabs, 14)
        #expect(crabs.all[1].sunk == 1 && depth(crabs.all[1]) > 0.8)
    }

    /// Within reach is what is near enough and not too deep in the water.
    @Test func whatIsWithinReach() {
        var crabs = some([SIMD2(151.2, 180), SIMD2(151.2, 187)], day: 1), near = 0
        let (a, b) = (crabs.all[0].place, crabs.all[1].place), middle = (a + b) / 2, way = simd_normalize(b - a)
        #expect(crabs.nearest(to: a - way * 2.4, on: Self.beach)?.id == 0 && crabs.nearest(to: a - way * 2.6, on: Self.beach) == nil)
        #expect(crabs.nearest(to: b + way, on: Self.beach)?.id == 1 && (simd_distance(a, b) < 5 || crabs.nearest(to: middle, on: Self.beach) == nil))
        // Of two it is the one that they stand beside.
        for day in 1...20 {
            let two = some([SIMD2(151.2, 180), SIMD2(151.2, 181)], day: day), (a, b) = (two.all[0].place, two.all[1].place)
            guard simd_distance(a, b) < 2 else { continue }
            #expect(two.nearest(to: a, on: Self.beach)?.id == 0 && two.nearest(to: b, on: Self.beach)?.id == 1, "day \(day)")
            near += 1
        }
        #expect(near > 3)
        // As it goes into the sea.
        var deepest = -9.0
        live(&crabs, from: a + SIMD2(5, 0), seconds: 20) { crabs, at in
            if crabs.nearest(to: crabs.all[0].place + SIMD2(1.4, 0), on: Self.beach)?.id == 0 { deepest = max(deepest, depth(crabs.all[0])) }
            return simd_distance(crabs.all[0].place, at) > 1.4 ? toward(crabs.all[0].place, from: at, Self.fast) : .zero
        }
        #expect((0.25...0.45).contains(deepest), "\(deepest) m")
    }

    // MARK: - What is in their way

    /// Where somebody has built something they sit beside it, and they run round it.
    @Test func nothingIsInTheirWay() {
        var shore = Self.beach
        // A fire where one of them sits, and a trunk between the next one and the sea.
        shore.obstacles.add(Obstacle(x: Self.homes[0].x, z: Self.homes[0].y, radius: 0.9))
        for z in stride(from: -1.6, through: 1.6, by: 0.4) { shore.obstacles.add(Obstacle(x: 148.6, z: Self.homes[1].y + z, radius: 0.35)) }
        for day in 1...10 {
            var crabs = some(day: day, on: shore), isClear = true
            #expect(crabs.all.allSatisfy { shore.isWet($0.place) }, "day \(day)")
            for id in 0..<2 {
                live(&crabs, from: crabs.all[id].place + SIMD2(9, 0), seconds: 30, on: shore) { crabs, at in
                    let one = crabs.all[id]
                    isClear = isClear && shore.obstacles.isClear(x: one.place.x, z: one.place.y, radius: 0.02)
                    return one.sunk == 1 ? nil : simd_distance(one.place, at) > 2 ? toward(one.place, from: at, Self.fast) : .zero
                }
                #expect(crabs.all[id].sunk == 1, "day \(day), number \(id): \(crabs.all[id])")
            }
            #expect(isClear, "day \(day)")
        }
    }

    /// Where somebody has built all over its place it sits some way off, and not on what is there.
    @Test func thereIsAlwaysRoomSomewhere() {
        var shore = Self.beach
        for z in stride(from: -3.6, through: 3.6, by: 0.6) { for x in stride(from: -1.8, through: 2.4, by: 0.6) { shore.obstacles.add(Obstacle(x: Self.homes[1].x + x, z: Self.homes[1].y + z, radius: 0.4)) } }
        for day in 1...6 {
            let one = some(day: day, on: shore).all[1], away = simd_distance(one.place, Self.homes[1])
            #expect(shore.isWet(one.place) && away > 3 && away < 10, "day \(day): \(away) m")
        }
    }

    /// How near the middle of that one is to the edge of the nearest of those things.
    private func room(_ one: Crab, _ things: [Obstacle]) -> Double { things.map { hypot($0.x - one.place.x, $0.z - one.place.y) - $0.radius }.min() ?? 9 }

    /// **They come back round what somebody has built** in the meantime, between their place and the sea or in the middle of it, and never through it.
    @Test func theyComeBackRoundWhatSomebodyHasBuilt() {
        var returns = 0
        for spot in [SIMD2(149.4, 180.0), SIMD2(150.2, 178.8), SIMD2(150.8, 181.2), SIMD2(148.6, 180.6)] {
            var shore = Self.beach
            let fire = Obstacle(x: spot.x, z: spot.y, radius: 0.7)
            for day in 0..<8 {
                shore.obstacles = .none
                var crabs = some(day: day, on: shore), nearest = 9.0
                live(&crabs, from: crabs.all[1].place + SIMD2(9, 0), seconds: 30, on: shore) { crabs, at in
                    crabs.all[1].sunk == 1 ? nil : simd_distance(crabs.all[1].place, at) > 2 ? toward(crabs.all[1].place, from: at, Self.fast) : .zero
                }
                shore.obstacles.add(fire)
                pass(&crabs, 120, on: shore) { crabs in if crabs.all[1].sunk < 1 { nearest = min(nearest, room(crabs.all[1], [fire])) } }
                if crabs.all[1].sunk == 0 { returns += 1 }
                #expect(nearest > 0.1, "\(spot), day \(day): \(nearest) m from the edge of it")
            }
        }
        #expect(returns == 32)
    }

    /// Nor do they go through it when they only take a few steps.
    @Test func theyStrollRoundIt() {
        let posts = (0..<18).map { n in Obstacle(x: 150.6 + 1.2 * Double(n % 2), z: 176.6 + Double(n) * 0.4, radius: 0.12) }
        var shore = Self.beach, nearest = 9.0, gone = 0.0
        shore.obstacles = Obstacles(posts)
        for day in 0..<8 {
            var crabs = some(day: day, on: shore), was = crabs.all[1].place
            pass(&crabs, 600, on: shore) { crabs in
                nearest = min(nearest, room(crabs.all[1], posts))
                gone += simd_distance(crabs.all[1].place, was)
                was = crabs.all[1].place
            }
        }
        #expect(nearest > 0.1 && gone > 20, "\(nearest) m from the edge of one, in \(gone) m")
    }

    /// **Whoever builds something right on top of one drives it out**, in the middle of a meal too, and it does not come back into that.
    @Test(arguments: [false, true]) func whatIsBuiltOverItDrivesItOut(asItEats: Bool) {
        func eats(_ one: Crab) -> Bool { if case .feeds = one.doing { true } else { false } }
        for day in 0..<8 {
            var shore = Self.beach, crabs = some(day: day), inside = 0.0, after = 0.0
            for _ in 0..<Int(120 / Self.picture) where asItEats && !eats(crabs.all[1]) { crabs.step(Self.picture, near: nil, on: shore) }
            #expect(eats(crabs.all[1]) == asItEats)
            let sat = crabs.all[1].place, fire = Obstacle(x: sat.x + 0.2, z: sat.y - 0.1, radius: 0.6)
            shore.obstacles.add(fire)
            // Whoever stands that far off does not frighten it.
            live(&crabs, from: sat + SIMD2(2.2, 0), seconds: 25, on: shore) { crabs, _ in
                if room(crabs.all[1], [fire]) < 0.1 { inside += Self.picture }
                return .zero
            }
            #expect(inside < 2 && crabs.all[1].sunk == 1, "day \(day): for \(inside) s, \(crabs.all[1])")
            pass(&crabs, 120, on: shore) { crabs in if crabs.all[1].sunk < 1, room(crabs.all[1], [fire]) < 0.1 { after += Self.picture } }
            #expect(after == 0 && crabs.all[1].sunk == 0, "day \(day): \(after) s")
        }
    }

    /// None of them sits where it has no way into the sea, behind a wall that somebody has built.
    @Test func noneSitsWhereItCannotGetAway() {
        var shore = Self.beach
        for z in stride(from: -4.0, through: 4, by: 0.4) { shore.obstacles.add(Obstacle(x: 150.0, z: 180 + z, radius: 0.3)) }
        for x in stride(from: 0.4, through: 5, by: 0.4) { for z in [-4.0, 4] { shore.obstacles.add(Obstacle(x: 150 + x, z: 180 + z, radius: 0.3)) } }
        #expect(shore.isWet(SIMD2(151.4, 180)) && shore.wayOut(from: SIMD2(151.4, 180), past: nil) == nil)
        for day in 0..<12 {
            let one = some(day: day, on: shore).all[1]
            #expect(shore.wayOut(from: one.place, past: nil) != nil && one.sunk == 0, "day \(day): \(one)")
        }
    }

    /// Where all of the beach is built over there is none, until some of that is gone again.
    @Test func withNoRoomAtAllItStaysInTheSea() {
        var shore = Self.beach
        for z in stride(from: -11.0, through: 11, by: 0.6) { for x in stride(from: -0.6, through: 3, by: 0.6) { shore.obstacles.add(Obstacle(x: 150 + x, z: 180 + z, radius: 0.45)) } }
        var crabs = some(day: 3, on: shore), isSeen = false, rests = 0.0
        pass(&crabs, 200, on: shore) { crabs in
            isSeen = isSeen || crabs.all[1].sunk < 1
            if case .hides(let left) = crabs.all[1].doing, left > 0.5 { rests += Self.picture }
        }
        #expect(!isSeen && crabs.all[0].sunk == 0)
        // It takes a while each time before it looks again, for that is a lot of looking.
        #expect(rests > 190, "only for \(rests) s of 200 it does not")
        pass(&crabs, 120)
        #expect(crabs.all[1].sunk == 0 && Self.beach.isWet(crabs.all[1].place))
    }

    // MARK: - From one picture to the next

    /// **It turns before it goes**, with whichever side is nearer to that, and it stops where it wanted to go and not behind that.
    @Test func itTurnsBeforeItGoes() {
        for turn in 0..<24 {
            var one = Crab(id: 0, place: SIMD2(5, 5), heading: Double(turn) * .pi / 12), isThere = false, off = 0.0, past = 0.0, second = 0.0
            let goal = SIMD2(7.0, 5)
            while second < 8, !isThere || one.speed != 0 {
                isThere = one.go(to: goal, at: CrabRules.flight, seconds: Self.picture)
                (off, past, second) = (max(off, abs(one.place.y - 5)), max(past, one.place.x - goal.x), second + Self.picture)
            }
            #expect(off < 0.035 && past < 0.01 && simd_distance(one.place, goal) < 0.04, "turned by \(turn * 15) degrees it goes \(off) m to the side and \(past) m too far, and stops at \(one.place)")
        }
    }

    /// **Nothing about them ever jumps**, whatever happens to them.
    @Test func nothingJumps() {
        for day in 1...6 {
            var crabs = some(day: day), was = crabs.all, worst = (gone: 0.0, turned: 0.0, faster: 0.0, sunk: 0.0), stuck = 0.0
            var random = SeededRandom(seed: UInt64(day)), goal = SIMD2(155.0, 180.0), rest = 0.0
            live(&crabs, from: goal, seconds: 600) { crabs, at in
                for (one, before) in zip(crabs.all, was) where before.sunk < 1 {
                    worst.gone = max(worst.gone, simd_distance(one.place, before.place) / Self.picture)
                    worst.turned = max(worst.turned, abs((one.heading - before.heading).remainder(dividingBy: 2 * .pi)) / Self.picture)
                    worst.faster = max(worst.faster, abs(one.speed - before.speed) / Self.picture)
                    worst.sunk = max(worst.sunk, abs(one.sunk - before.sunk) / Self.picture)
                    if one.sunk > 0, one.sunk < before.sunk { stuck = max(stuck, simd_distance(one.place, before.place)) }
                }
                was = crabs.all
                rest -= Self.picture
                if simd_distance(goal, at) < 0.6 {
                    (goal, rest) = (crabs.all[Int(random.nextDouble() * 3)].place + SIMD2(random.nextDouble() * 6 - 1, random.nextDouble() * 6 - 3), 8 * random.nextDouble())
                }
                return rest > 0 ? .zero : toward(goal, from: at, random.nextDouble() < 0.5 ? 1.4 : Self.fast)
            }
            #expect((0.6...0.85).contains(worst.gone), "day \(day): \(worst.gone) m/s")
            #expect(worst.turned < 6.1 && worst.faster < 7.1 && worst.sunk < 1.6, "day \(day): \(worst)")
            #expect(stuck == 0, "day \(day): it goes \(stuck) m before it is out of the sand")
        }
    }

    // MARK: - What a beach is to them

    /// They sit where the waves get to, on ground that is level enough for that, and beside what is there and not on it.
    @Test func whereTheyCanSit() {
        // The edge of the sea is at 150, and from there it goes up by eighteen centimetres in every metre.
        for (x, isWet) in [(149.0, false), (150, false), (151, true), (152, true), (153, false), (156, false)] {
            #expect(Self.beach.isWet(SIMD2(x, 180)) == isWet, "\(x)")
        }
        func bank(_ steep: Double) -> Shore { Shore(terrain: Ground.drawn(seaLevel: 12) { x, _ in 12.2 + (x - 32) * steep }, obstacles: .none) }
        #expect(bank(0).isWet(SIMD2(32, 32)) && bank(0.3).isWet(SIMD2(32, 32)) && !bank(0.6).isWet(SIMD2(32, 32)))
        var shore = Self.beach
        shore.obstacles = Obstacles([Obstacle(x: 151.5, z: 180, radius: 0.4)])
        #expect(!shore.isWet(SIMD2(151.5, 180.5)) && shore.isWet(SIMD2(151.5, 180.7)))
    }

    /// **The way into the sea is the shortest one that there is**, but not over a bank: a crab that sits in front of one runs away from it, however near the water
    /// behind it is.
    @Test func itRunsRoundAHill() throws {
        // To the east of it a bank as high as somebody's chest, and the sea right behind that. To the west the beach.
        let shore = Shore(terrain: Ground.drawn(seaLevel: 12) { x, _ in
            x > 32 ? (x < 36 ? 12.2 + 1.3 * min((x - 32) / 2, 1) : 13.5 - 1.6 * (x - 36)) : 12.2 - 0.18 * max(29 - x, 0)
        }, obstacles: .none)
        let home = SIMD2(31.5, 32.0), behind = try #require(Self.sea(of: shore, from: home, toward: 1)), before = try #require(Self.sea(of: shore, from: home, toward: -1))
        try #require(behind < before - 0.5, "or this proves nothing: \(behind) and \(before) m")
        let way = try #require(shore.wayOut(from: home, past: nil)) - home
        #expect(way.x < 0 && abs(simd_length(way) - before) < 0.5, "\(way)")
    }
    /// How far it is to where it is deep enough, straight along the beach's own way down.
    private static func sea(of shore: Shore, from place: SIMD2<Double>, toward side: Double) -> Double? {
        stride(from: 0.0, through: 12, by: 0.05).first { shore.sea - shore.ground(place + SIMD2(side * $0, 0)) > CrabRules.deep }
    }

    // MARK: - On the island

    /// **Every place of theirs is at the edge of the water**, with a way out into the sea, and some of them near where somebody comes ashore.
    @Test func everyPlaceIsAtTheWater() throws {
        let shore = GullsTests.island, homes = IslandDefinition.farshore02.crabs, landing = try #require(IslandDefinition.farshore02.landing)
        #expect((5...8).contains(homes.count))
        for (n, home) in homes.enumerated() {
            #expect(shore.isWet(home), "number \(n) at \(home): \(shore.ground(home) - shore.sea) m up")
            let way = try #require(shore.wayOut(from: home, past: nil), "number \(n) has no way out")
            #expect((2...7).contains(simd_distance(way, home)), "number \(n): \(simd_distance(way, home)) m")
            #expect(simd_distance(home, landing) > 18, "somebody comes ashore on top of it")
            for other in homes where other != home { #expect(simd_distance(home, other) > 12) }
            // Room for whoever wants to get at it.
            #expect(shore.obstacles.isClear(x: home.x, z: home.y, radius: 2), "number \(n)")
        }
        #expect(homes.filter { simd_distance($0, landing) < 60 }.count >= 3)
        let crabs = Crabs(homes, day: 1, on: shore)
        #expect(crabs.all.allSatisfy { shore.isWet($0.place) })
    }
}
