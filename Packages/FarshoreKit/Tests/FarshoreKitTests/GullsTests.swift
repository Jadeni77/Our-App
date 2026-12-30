import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The gulls as they live, without anything to be seen of them.
struct GullsTests {
    /// A beach that goes straight north: the sea to the west of it, and level land behind. Nothing stands on it.
    static let beach: Shore = {
        let n = 361, row: [UInt16] = (0..<n).map { x in
            let high: Double = 12.0 + min(max(Double(x) - 150, -100) * 0.05, 2.5)
            return UInt16(high / 64 * 65_535)
        }
        let field = HeightField(width: n, depth: n, samples: (0..<n).flatMap { _ in row })
        return Shore(terrain: Terrain(field: field, definition: IslandDefinition(assetName: "beach", cellSize: 1, heightScale: 64, seaLevel: 12)), obstacles: .none)
    }()
    /// - Parameter out: metres from the sand to the middle of where they fly round.
    private static func place(_ z: Double, out: Double = 42) -> Flock.Place { .init(sand: SIMD2(160, z), sea: SIMD2(160 - out, z)) }
    static let flock = Flock(4, places: [place(180), place(240), place(120)])
    private static let picture = 1.0 / 30, walk = 1.4
    private static let noon = 0.3, night = 0.85

    private func some(_ flocks: [Flock] = [flock], day: Int = 1, hour: Double = noon, on shore: Shore = beach) -> Gulls { Gulls(flocks, day: day, hour: hour, on: shore) }
    private func isUp(_ one: Gull) -> Bool { one.isAloft }
    private func springs(_ one: Gull) -> Bool { if case .springs = one.doing { true } else { false } }
    /// Metres. The middle of its body, on its feet and in the air.
    private func middle(_ one: Gull) -> Double { one.isAloft ? one.height : one.height + 0.21 }
    private func home(of gulls: Gulls) -> SIMD2<Double> {
        let standing = gulls.all.filter { !$0.isAloft }.map(\.place)
        return standing.reduce(.zero, +) / Double(max(standing.count, 1))
    }

    /// Lets time go by, with somebody who goes where they are told to. `nil` ends it.
    @discardableResult
    private func live(_ gulls: inout Gulls, from start: SIMD2<Double>, seconds: Double, hour: Double = noon, on shore: Shore = beach,
                      steers: (Gulls, SIMD2<Double>) -> SIMD2<Double>?) -> SIMD2<Double> {
        var at = start
        for _ in 0..<Int(seconds / Self.picture) {
            guard let velocity = steers(gulls, at) else { break }
            at += velocity * Self.picture
            gulls.step(Self.picture, hour: hour, near: .init(place: at, speed: simd_length(velocity)), on: shore)
        }
        return at
    }
    /// And with nobody about.
    private func pass(_ gulls: inout Gulls, _ seconds: Double, hour: Double = noon, on shore: Shore = beach, each: (Gulls) -> Void = { _ in }) {
        for _ in 0..<Int(seconds / Self.picture) {
            gulls.step(Self.picture, hour: hour, near: nil, on: shore)
            each(gulls)
        }
    }

    // MARK: - Nobody about

    /// They stand on the sand, not on top of each other, and with their bills to the wind.
    @Test func theyStandOnTheSandWithTheirBillsToTheWind() {
        var spread = 0.0
        for day in 0..<12 {
            let gulls = some(day: day, hour: Self.night), into = atan2(-Breeze.way.x, -Breeze.way.y)
            #expect(gulls.all.count == 4 && Set(gulls.all.map(\.id)).count == 4)
            for one in gulls.all {
                #expect(!one.isAloft && Self.beach.isSand(one.place) && abs(one.height - Self.beach.ground(one.place)) < 1e-9)
                #expect(Self.flock.places.contains { simd_distance($0.sand, one.place) < 4 }, "\(one.place)")
                #expect(abs((one.heading - into).remainder(dividingBy: 2 * .pi)) < 0.9)
                for other in gulls.all where other.id != one.id { #expect(simd_distance(one.place, other.place) > 0.85) }
            }
            // Each of them a little differently: they are not soldiers.
            let ways = gulls.all.map { ($0.heading - into).remainder(dividingBy: 2 * .pi) }.sorted()
            #expect(zip(ways, ways.dropFirst()).allSatisfy { $1 - $0 > 0.001 }, "day \(day): \(ways)")
            spread += (ways[3] - ways[0]) / 12
        }
        #expect(spread > 0.5, "\(spread)")
    }

    /// **By day there is nearly always one of them on the wing, and never all of them.**
    @Test func oneOfThemIsOnTheWing() {
        var gulls = some(), up = 0, pictures = 0, most = 0, whole: Set<Int> = []
        #expect(gulls.all.filter(isUp).count == 1, "as the day begins")
        pass(&gulls, 600) { gulls in
            let now = gulls.all.filter(isUp)
            pictures += 1
            if !now.isEmpty { up += 1 }
            most = max(most, now.count)
            whole.formUnion(now.map(\.id))
        }
        #expect(Double(up) > 0.6 * Double(pictures), "\(up) of \(pictures)")
        #expect(most <= 2 && whole.count >= 3, "\(most), \(whole)")
    }

    /// **Where somebody lives none of them does**, neither as the day begins nor after something has frightened them.
    @Test func theyKeepAwayFromWhereSomebodyLives() {
        var shore = Self.beach, kept: Set<Int> = []
        shore.camps = [Self.place(180).sand + SIMD2(9, 5)]
        func nearest(_ gulls: Gulls) -> Double { gulls.all.filter { !$0.isAloft }.map { simd_distance($0.place, shore.camps[0]) }.min() ?? 99 }
        for day in 1...10 {
            var gulls = some(day: day, on: shore)
            #expect(nearest(gulls) > 14, "day \(day): \(nearest(gulls)) m")
            let first = home(of: gulls)
            gulls.hear(.tree, at: first + SIMD2(6, first.y > 180 ? 20 : -20))
            pass(&gulls, 100, on: shore)
            #expect(nearest(gulls) > 14, "day \(day), after a tree has come down: \(nearest(gulls)) m")
            if simd_distance(home(of: gulls), first) > 30 { kept.insert(day) }
        }
        #expect(kept.count > 7, "they have not gone anywhere")
    }

    /// By night they stand where they are, and one that was up comes down.
    @Test func byNightTheyStand() {
        var gulls = some()
        #expect(gulls.all.contains(where: isUp))
        pass(&gulls, 90, hour: Self.night)
        #expect(!gulls.all.contains(where: isUp), "one still flies")
        let before = gulls.all.map(\.place)
        var moved = 0.0, calls = 0
        for _ in 0..<(30 * 200) {
            calls += gulls.step(Self.picture, hour: Self.night, near: nil, on: Self.beach).count
            for (one, was) in zip(gulls.all, before) { moved = max(moved, simd_distance(one.place, was)) }
        }
        #expect(moved < 0.01 && calls == 0, "\(moved) m, \(calls) calls")
    }

    /// **Whoever is up at nightfall comes down at once**, and not when they would have done anyway.
    @Test func atNightfallTheyComeDown() {
        var longest = 0.0
        for day in 1...16 {
            var gulls = some(day: day), seconds = 0.0
            pass(&gulls, 20)
            while gulls.all.contains(where: isUp), seconds < 90 {
                pass(&gulls, 1, hour: Self.night)
                seconds += 1
            }
            longest = max(longest, seconds)
        }
        #expect(longest < 25, "\(longest) s")
    }

    /// They have something to do, all of them, and never go into the sea or into each other for it.
    @Test func theyWalkAndPeckAndCall() {
        var gulls = some(day: 3), done: [Int: Set<String>] = [:], fastest = 0.0, nearest = 9.0, isWet = false
        var was = gulls.all
        pass(&gulls, 900) { gulls in
            for (one, before) in zip(gulls.all, was) where !one.isAloft && !before.isAloft {
                switch one.doing {
                case .walks:
                    done[one.id, default: []].insert("walks")
                    fastest = max(fastest, simd_distance(one.place, before.place) / Self.picture)
                case .pecks: done[one.id, default: []].insert("pecks")
                case .calls: done[one.id, default: []].insert("calls")
                default: break
                }
                isWet = isWet || Self.beach.ground(one.place) < Self.beach.sea + 0.1
                for other in gulls.all where other.id != one.id && !other.isAloft { nearest = min(nearest, simd_distance(one.place, other.place)) }
            }
            was = gulls.all
        }
        for id in 0..<4 { #expect(done[id]?.isSuperset(of: ["walks", "pecks"]) == true, "number \(id) only \(done[id] ?? [])") }
        #expect(done.values.contains { $0.contains("calls") })
        #expect((0.4...0.55).contains(fastest), "\(fastest) m/s")
        #expect(!isWet && nearest > 0.45, "\(nearest) m")
    }

    /// They are heard by day, not all the time, and it is one of them that calls: it does so where it stands, or as it flies.
    @Test func whoeverIsHeardIsThere() {
        var gulls = some(day: 5), calls: [(at: SIMD2<Double>, second: Double)] = [], second = 0.0, isTrue = true
        for _ in 0..<(30 * 900) {
            for noise in gulls.step(Self.picture, hour: Self.noon, near: nil, on: Self.beach) where noise.what == .gull {
                let one = gulls.all.min { simd_distance($0.place, noise.at) < simd_distance($1.place, noise.at) }
                let isCaller = one.map { one in if case .calls(let long) = one.doing { long < 0.05 } else { one.isAloft } } ?? false
                isTrue = isTrue && isCaller && one.map { simd_distance($0.place, noise.at) < 0.5 } == true
                calls.append((noise.at, second))
            }
            second += Self.picture
        }
        #expect((12...45).contains(calls.count), "\(calls.count) in a quarter of an hour")
        #expect(isTrue)
        let quiet = zip(calls, calls.dropFirst()).map { $1.second - $0.second }.max() ?? 0
        #expect((35...100).contains(quiet), "\(quiet) s")
    }

    /// The same day goes the same way, and another one does not.
    @Test func aDayIsWhatItIs() {
        func after(_ day: Int) -> [Gull] { var gulls = some(day: day); pass(&gulls, 60); return gulls.all }
        let one = after(7), again = after(7), other = after(8)
        #expect(one == again && one != other)
    }

    // MARK: - Somebody comes

    /// **They look up first, then they fly**, from about as far as the rules have it, and nobody gets to one that is still on its feet.
    @Test(arguments: [walk, LocomotionRules.walkSpeed]) func theyLookUpAndThenTheyFly(speed: Double) throws {
        for day in 1...8 {
            var gulls = some(day: day), looked: Double?, flew: Double?, nearest = 99.0
            let goal = home(of: gulls), reach = GullRules.reach(speed: speed)
            live(&gulls, from: goal + SIMD2(38, 6), seconds: 60) { gulls, at in
                for one in gulls.all where !one.isAloft {
                    let away = simd_distance(one.place, at)
                    nearest = min(nearest, away)
                    if case .looks = one.doing, looked == nil { looked = away }
                    if case .springs = one.doing, one.minds != nil, flew == nil { flew = away }
                }
                return simd_distance(goal, at) < 1 ? nil : simd_normalize(goal - at) * speed
            }
            let (first, then) = (try #require(looked), try #require(flew))
            #expect(first > then + 2 && first < reach.looks * 1.16 && first > reach.looks * 0.7, "day \(day): it looks up at \(first) m")
            #expect(then < reach.flies * 1.16 && then > reach.flies * 0.8, "day \(day): it flies at \(then) m")
            #expect(nearest > reach.flies * 0.55, "day \(day): \(nearest) m")
        }
    }

    /// **Nobody comes near without being noticed**, whatever one of them is at just then. It looks at them for as long as they are there, wherever they go, and
    /// then goes on with its day.
    @Test func whoeverComesIsNoticed() {
        let slow = 0.5, looks = GullRules.reach(speed: slow).looks * 0.85
        var overlooked = 0, astray = 0.0, looked = 0, busy: Set<String> = [], after = 0
        for day in 1...20 {
            var gulls = some(day: day), was = gulls.all
            let middle = home(of: gulls)
            func see(_ gulls: Gulls, _ at: SIMD2<Double>) {
                for (one, before) in zip(gulls.all, was) where one.isStanding {
                    let isNear = simd_distance(one.place, at) < looks
                    if isNear, one.minds == nil { overlooked += 1 }
                    guard case .looks(let long) = one.doing, let minds = one.minds else { continue }
                    if before.minds == nil { busy.insert(String("\(before.doing)".prefix(5))) }
                    if isNear, long > 0.1 { (astray, looked) = (max(astray, simd_distance(minds, at)), looked + 1) }
                }
                was = gulls.all
            }
            // Up to eight metres from them, some of the way round them, and away again.
            var at = live(&gulls, from: middle + SIMD2(20, 0), seconds: 40) { gulls, at in
                see(gulls, at)
                return simd_distance(at, middle) > 8.5 ? simd_normalize(middle - at) * slow : nil
            }
            at = live(&gulls, from: at, seconds: 14) { gulls, at in
                see(gulls, at)
                let off = simd_normalize(at - middle)
                return SIMD2(off.y, -off.x) * slow
            }
            live(&gulls, from: at, seconds: 30) { _, at in simd_normalize(at - middle) * slow }
            after += gulls.all.count { one in if case .looks = one.doing { true } else { false } }
        }
        #expect(overlooked == 0 && astray < 0.1 && looked > 1_000, "\(overlooked) times overlooked, \(astray) m")
        #expect(busy.isSuperset(of: ["walks", "pecks", "stand"]), "\(busy)")
        #expect(after == 0, "\(after) of them still look up")
    }

    /// **It would rather walk than fly**: out of the way of whoever stands there, faster than it walks about otherwise, and not into another one.
    @Test func theyWalkOutOfTheWay() {
        var walks = 0, fastest = 0.0, nearer = 0
        for day in 1...16 {
            var gulls = some(day: day), was = gulls.all
            let middle = home(of: gulls)
            live(&gulls, from: middle + SIMD2(26, 1), seconds: 90) { gulls, at in
                for (one, before) in zip(gulls.all, was) {
                    if case .walks(let goal) = one.doing, one.minds != nil {
                        fastest = max(fastest, one.speed)
                        if case .looks = before.doing { walks += 1; if simd_distance(goal, at) < simd_distance(one.place, at) + 1 { nearer += 1 } }
                    }
                }
                was = gulls.all
                let nearest = gulls.all.filter(\.isStanding).map { simd_distance($0.place, at) }.min() ?? 0
                return nearest > 5.8 ? simd_normalize(middle - at) * 0.3 : .zero
            }
        }
        #expect(walks > 10 && nearer == 0, "\(walks) times, \(nearer) of them the wrong way")
        #expect((GullRules.walk + 0.1...GullRules.hurry + 0.01).contains(fastest), "\(fastest) m/s")
    }

    /// Whoever stands still a few steps away can look at them for as long as they like.
    @Test func whoStandsStillMaySeeThem() {
        var gulls = some(day: 2)
        let home = home(of: gulls)
        var frightened = false
        live(&gulls, from: home + SIMD2(9, 0), seconds: 120) { gulls, _ in
            frightened = frightened || gulls.all.contains { $0.minds != nil && springs($0) }
            return .zero
        }
        #expect(!frightened)
        #expect(gulls.all.filter { !$0.isAloft }.count >= 2)
    }

    /// **When one of them goes they all go**, one after the other and all within a moment.
    @Test func whenOneGoesTheyAllGo() throws {
        for day in 1...8 {
            var gulls = some(day: day), firsts: [Int: Double] = [:], second = 0.0
            let goal = home(of: gulls), standing = Set(gulls.all.filter { !$0.isAloft }.map(\.id))
            live(&gulls, from: goal + SIMD2(30, 0), seconds: 40) { gulls, at in
                second += Self.picture
                for one in gulls.all where one.isAloft && standing.contains(one.id) && firsts[one.id] == nil { firsts[one.id] = second }
                return firsts.count == standing.count ? nil : simd_normalize(goal - at) * Self.walk
            }
            #expect(Set(firsts.keys) == standing, "day \(day): \(firsts)")
            let times = firsts.values.sorted(), apart = try #require(times.last) - (try #require(times.first))
            #expect(apart < 0.75, "day \(day): \(apart) s")
            #expect(Set(times).count >= 2, "all of them in the same picture")
        }
    }

    /// **They keep away from whoever has frightened them**, whichever side that is: out over the sea, and never over their head within reach.
    @Test(arguments: [SIMD2(1.0, 0.0), SIMD2(0, 1), SIMD2(0, -1), SIMD2(-1, 0.05), SIMD2(0.7, -0.7)]) func theyFlyAway(from side: SIMD2<Double>) {
        for day in 1...5 {
            var gulls = some(day: day), nearest = 99.0, since = 0.0
            let goal = home(of: gulls), standing = Set(gulls.all.filter { !$0.isAloft }.map(\.id))
            live(&gulls, from: goal + side * 24, seconds: 40) { gulls, at in
                let up = gulls.all.filter { $0.isAloft && standing.contains($0.id) }
                for one in up {
                    let off = one.place - at, high = one.height - Self.beach.ground(at) - 1
                    nearest = min(nearest, simd_length(SIMD3(off.x, high, off.y)))
                }
                if up.count == standing.count { since += Self.picture }
                return since > 6 ? nil : up.isEmpty ? simd_normalize(goal - at) * Self.walk : .zero
            }
            #expect(since > 6, "they have not all gone")
            #expect(nearest > 5, "day \(day): \(nearest) m from somebody at \(side)")
        }
    }

    /// **They settle again somewhere else**, on the sand, far from whoever has frightened them.
    @Test func theySettleSomewhereElse() {
        for day in 1...10 {
            var gulls = some(day: day), seconds = 0.0
            let goal = home(of: gulls)
            var at = goal + SIMD2(20, 3)
            at = live(&gulls, from: at, seconds: 30) { gulls, at in
                gulls.all.filter { !$0.isAloft }.isEmpty ? nil : simd_normalize(goal - at) * Self.walk
            }
            #expect(gulls.all.allSatisfy { $0.isAloft }, "day \(day)")
            live(&gulls, from: at, seconds: 120) { gulls, _ in
                seconds += Self.picture
                return gulls.all.filter { !$0.isAloft }.count >= 3 ? nil : .zero
            }
            #expect((10...75).contains(seconds), "day \(day): \(seconds) s")
            let down = gulls.all.filter { !$0.isAloft }
            for one in down {
                #expect(simd_distance(one.place, at) > 36 && Self.beach.isSand(one.place), "day \(day): \(one.place)")
                for other in down where other.id != one.id { #expect(simd_distance(one.place, other.place) > 0.8) }
            }
        }
    }

    /// **They go no farther than they have to**: to the nearest of their places that is far enough from there.
    @Test func theySettleAtTheNearestPlace() {
        let flock = Flock(4, places: [180.0, 240, 330, 90].map { Self.place($0) })
        for day in 1...8 {
            var gulls = some([flock], day: day)
            let first = home(of: gulls), scare = first + SIMD2(6, 0)
            let near = flock.places.map(\.sand).filter { simd_distance($0, scare) > GullRules.far }.min { simd_distance($0, first) < simd_distance($1, first) }!
            gulls.hear(.tree, at: scare)
            pass(&gulls, 110)
            #expect(simd_distance(home(of: gulls), near) < 5, "day \(day): from \(first) to \(home(of: gulls)), and not to \(near)")
        }
    }

    /// Up there it glides, and now and then beats its wings. **It comes down in a long flat glide** and does not drop out of the sky, not even where they fly
    /// round close to the sand.
    @Test func itGlidesAndComesDownFlat() {
        var beating = 0.0, all = 0.0, steepest = 0.0, landings = 0
        for day in 1...12 {
            let flock = Flock(4, places: [180.0, 240, 120].map { Self.place($0, out: day > 6 ? 30 : 42) })
            var gulls = some([flock], day: day), was = gulls.all
            pass(&gulls, 300) { gulls in
                for (one, before) in zip(gulls.all, was) {
                    if case .flies(let long) = one.doing, long > 8 { (beating, all) = (beating + one.beats, all + 1) }
                    if case .lands(let descent) = one.doing, case .flies = before.doing {
                        landings += 1
                        steepest = max(steepest, (before.height - descent.to.y) / simd_distance(before.place, SIMD2(descent.to.x, descent.to.z)))
                    }
                }
                was = gulls.all
            }
        }
        #expect((0.15...0.6).contains(beating / all), "\(beating / all) of the time")
        #expect(landings > 40 && steepest < 0.33, "\(landings) times, \(steepest) steep")
    }

    /// Somebody who is where they are about to come down is a reason to go round once more.
    @Test func theyDoNotComeDownOnSomebody() {
        for day in 1...6 {
            var gulls = some(day: day), nearest = 99.0
            // Always where one of them is about to land.
            live(&gulls, from: home(of: gulls) + SIMD2(12, 0), seconds: 200) { gulls, at in
                for one in gulls.all where !one.isAloft { nearest = min(nearest, simd_distance(one.place, at)) }
                let goal = gulls.all.lazy.compactMap { one in if case .lands(let descent) = one.doing { SIMD2(descent.to.x, descent.to.z) } else { nil } }.first ?? home(of: gulls)
                let way = goal - at
                return simd_length(way) < 0.5 ? .zero : simd_normalize(way) * LocomotionRules.walkSpeed
            }
            #expect(nearest > 3, "day \(day): \(nearest) m")
        }
    }

    // MARK: - Something is heard

    /// An axe, a tree and a spear, from as far off as the rules have it and no farther.
    @Test(arguments: [DeerRules.Racket.chopping, .tree, .spear]) func whatTheyHearFrightensThem(racket: DeerRules.Racket) {
        for (share, flies) in [(0.8, true), (1.25, false)] {
            var gulls = some(day: 4)
            let standing = gulls.all.filter { !$0.isAloft }, spot = home(of: gulls) + SIMD2(GullRules.reach(of: racket) * share + (flies ? -3 : 3), 0)
            gulls.hear(racket, at: spot)
            pass(&gulls, 1.4)
            let gone = gulls.all.filter { one in one.isAloft && standing.contains { $0.id == one.id } }.count
            #expect(gone == (flies ? standing.count : 0), "\(gone) of \(standing.count) from \(share) times as far")
        }
    }

    /// **Whoever is within reach of it hears it**, whichever flock that is.
    @Test func everyFlockHearsIt() {
        let flocks = [180.0, 206, 420].map { Flock(4, places: [Self.place($0)]) }
        var gulls = some(flocks, day: 2)
        let standing = gulls.all.filter { !$0.isAloft }
        gulls.hear(.tree, at: SIMD2(164, 193))
        pass(&gulls, 1.4)
        for n in flocks.indices {
            let gone = gulls.all.filter { one in one.isAloft && standing.contains { $0.id == one.id && $0.flock == n } }.count
            #expect(gone == (n < 2 ? 3 : 0), "\(gone) of flock number \(n)")
        }
    }

    /// **They complain about it as they fly**, and soon.
    @Test func theyComplainAboutIt() {
        for day in 1...10 {
            var gulls = some(day: day), second = 0.0, called: Double?, isAloft = false
            gulls.hear(.tree, at: home(of: gulls) + SIMD2(10, 0))
            while second < 5, called == nil {
                for noise in gulls.step(Self.picture, hour: Self.noon, near: nil, on: Self.beach) where noise.what == .gull {
                    called = second
                    isAloft = gulls.all.contains { $0.isAloft && simd_distance($0.place, noise.at) < 0.5 }
                }
                second += Self.picture
            }
            #expect((called ?? 99) > 1 && (called ?? 99) < 4.5 && isAloft, "day \(day): \(called ?? 99) s")
        }
    }

    // MARK: - On the island

    static let island: Shore = {
        let ground = WildlifeTests.island
        return Shore(terrain: ground.terrain, obstacles: ground.obstacles)
    }()
    private static let things = IslandThings.load(.farshore02, from: .module)

    /// Sand that the sea does not get to, level enough to stand on and with nothing on it: that is where they stand. Nobody's home is.
    @Test func whereTheyCanStand() {
        // From the edge of the sea, which is at 150, it goes up by five centimetres in every metre.
        for (x, isSand) in [(145.0, false), (152, false), (156, true), (165, true), (176, true), (181, false), (260, false)] {
            #expect(Self.beach.isSand(SIMD2(x, 180)) == isSand, "\(x)")
        }
        func bank(_ steep: Double) -> Shore { Shore(terrain: Ground.drawn(seaLevel: 12) { x, _ in 12.8 + (x - 32) * steep }, obstacles: .none) }
        #expect(bank(0).isSand(SIMD2(32, 32)) && bank(0.2).isSand(SIMD2(32, 32)) && !bank(0.45).isSand(SIMD2(32, 32)))
        var shore = Self.beach
        shore.obstacles = Obstacles([Obstacle(x: 165, z: 180, radius: 0.4)])
        #expect(!shore.isSand(SIMD2(165.6, 180)) && shore.isSand(SIMD2(166.2, 180)))
        #expect(shore.isWild(SIMD2(165, 180)))
        shore.camps = [SIMD2(165, 100), SIMD2(165, 180)]
        #expect(!shore.isWild(SIMD2(165, 180 + GullRules.shy - 1)) && shore.isWild(SIMD2(165, 180 + GullRules.shy + 1)))
    }

    /// **Every place of theirs is a stretch of beach**, with room for all of them, and open sea in front of it for them to fly round over.
    @Test func everyPlaceIsABeach() throws {
        let shore = Self.island, flocks = IslandDefinition.farshore02.flocks, landing = try #require(IslandDefinition.farshore02.landing)
        #expect(flocks.count == 4 && flocks.allSatisfy { $0.places.count == 3 && (3...5).contains($0.many) })
        for (n, flock) in flocks.enumerated() {
            for (k, place) in flock.places.enumerated() {
                var sand = 0, wet = 0, all = 0
                for a in 0..<36 {
                    for r in [0.6, 1.2, 1.8, 2.4, 3.0, 3.6] {
                        let way = Double(a) * .pi / 18, off = SIMD2(sin(way), cos(way))
                        all += 1
                        if shore.isSand(place.sand + off * r) { sand += 1 }
                        if shore.ground(place.sea + off * (r * 22 / 3.6)) < shore.sea { wet += 1 }
                    }
                }
                #expect(Double(sand) > 0.9 * Double(all) && wet == all, "place \(k) of flock \(n): \(sand) and \(wet) of \(all)")
                let far = simd_distance(place.sand, place.sea)
                #expect((36...46).contains(far), "place \(k) of flock \(n): \(far) m out")
                let tree = Self.things.filter { [.tall, .windbent].contains($0.kind) }.map { hypot($0.x - place.sea.x, $0.z - place.sea.y) }.min() ?? 0
                #expect(tree > 40, "place \(k) of flock \(n): a tree \(tree) m from the middle")
                #expect(simd_distance(place.sand, landing) > 30, "somebody comes ashore among them")
            }
            // Wherever somebody is, at one of their places nobody is near enough to them to frighten them.
            for place in flock.places {
                #expect(flock.places.contains { simd_distance($0.sand, place.sand) > GullRules.reach(speed: 9).flies * 1.15 + 4 }, "flock \(n) has nowhere to go from \(place.sand)")
            }
        }
        #expect(simd_distance(flocks[0].places[0].sand, landing) < 50, "none of them is to be seen from there")
    }

    /// **All day long, with somebody who goes from one flock to the next**: none of them flies through a tree or into a hillside, and all of them stand on sand.
    @Test func nothingIsInTheirWay() {
        let shore = Self.island, trees = Self.things.filter { [.tall, .windbent].contains($0.kind) }
        for day in 1...3 {
            var gulls = Gulls(IslandDefinition.farshore02.flocks, day: day, hour: 0.05, on: shore), n = 0, next = 0
            var low = (over: 99.0, at: SIMD2(0.0, 0.0)), crowns = 0, isOnSand = true, ups = 0, was: Set<Int> = []
            live(&gulls, from: SIMD2(240, 262), seconds: 1_100, hour: 0.3, on: shore) { gulls, at in
                n += 1
                let up = Set(gulls.all.filter { $0.isAloft }.map(\.id))
                ups += up.subtracting(was).count
                was = up
                if n % 3 == 0 {
                    for one in gulls.all {
                        guard one.isAloft else {
                            if one.isStanding { isOnSand = isOnSand && shore.isSand(one.place) }
                            continue
                        }
                        let over = one.height - max(shore.ground(one.place), shore.sea)
                        if case .flies(let long) = one.doing, long > 4, over < low.over { low = (over, one.place) }
                        crowns += trees.filter { tree in
                            guard let leaves = tree.leaves, hypot(tree.x - one.place.x, tree.z - one.place.y) < leaves.wide + 0.8 else { return false }
                            let high = one.height - shore.ground(SIMD2(tree.x, tree.z))
                            return high > leaves.from - 0.5 && high < leaves.to + 0.5
                        }.count
                    }
                }
                // To wherever some of the next flock stand.
                let goal = gulls.all.first { $0.flock == next % 4 && $0.isStanding }?.place ?? at
                if simd_distance(goal, at) < 16 || n % 4_000 == 0 { next += 1 }
                return simd_distance(goal, at) < 1 ? .zero : simd_normalize(goal - at) * LocomotionRules.walkSpeed
            }
            #expect(crowns == 0 && isOnSand, "day \(day): \(crowns) times in a tree")
            #expect(low.over > 2.5, "day \(day): \(low.over) m over the ground at \(low.at)")
            #expect(ups > 25, "day \(day): only \(ups) times off the ground")
        }
    }

    // MARK: - From one picture to the next

    /// **Nothing about them ever jumps**, whatever happens to them: a quarter of an hour with somebody who walks up and down the beach.
    @Test func nothingJumps() {
        for day in 1...4 {
            var gulls = some([Self.flock, Flock(3, places: [Self.place(295), Self.place(338)])], day: day), was = gulls.all
            var worst = (gone: 0.0, up: 0.0, turned: 0.0, wheeled: 0.0, bank: 0.0, low: 99.0, cruising: (99.0, 0.0), near: 99.0)
            var random = SeededRandom(seed: UInt64(day)), goal = SIMD2(165.0, 200.0), rest = 0.0
            live(&gulls, from: goal, seconds: 900) { gulls, at in
                for (one, before) in zip(gulls.all, was) {
                    let gone = simd_distance(one.place, before.place) / Self.picture, up = abs(middle(one) - middle(before)) / Self.picture
                    let turned = abs((one.heading - before.heading).remainder(dividingBy: 2 * .pi)) / Self.picture
                    worst.gone = max(worst.gone, gone)
                    worst.up = max(worst.up, up)
                    if one.isAloft && before.isAloft { worst.turned = max(worst.turned, turned) } else { worst.wheeled = max(worst.wheeled, turned) }
                    worst.bank = max(worst.bank, abs(one.bank))
                    if one.isAloft { worst.low = min(worst.low, one.height - Self.beach.ground(one.place)) }
                    if case .flies(let long) = one.doing, long > 6 {
                        let high = one.height - Self.beach.sea
                        worst.cruising = (min(worst.cruising.0, high), max(worst.cruising.1, high))
                    }
                    if one.isAloft { for other in gulls.all where other.isAloft && other.id < one.id {
                        worst.near = min(worst.near, simd_distance(SIMD3(one.place.x, one.height, one.place.y), SIMD3(other.place.x, other.height, other.place.y)))
                    } }
                }
                was = gulls.all
                rest -= Self.picture
                if simd_distance(goal, at) < 1 { (goal, rest) = (SIMD2(152 + 20 * random.nextDouble(), 100 + 180 * random.nextDouble()), 12 * random.nextDouble()) }
                return rest > 0 ? .zero : simd_normalize(goal - at) * (random.nextDouble() < 0.5 ? Self.walk : 2.8)
            }
            #expect(worst.gone < GullRules.flight + 1.7, "day \(day): \(worst.gone) m/s")
            #expect(worst.up < 7, "day \(day): \(worst.up) m/s up or down")
            #expect(worst.turned < 2.4 && worst.wheeled < 9, "day \(day): \(worst.turned) and \(worst.wheeled) radians a second")
            #expect(worst.bank <= GullRules.steepest + 1e-9)
            #expect(worst.low > 0.2, "day \(day): \(worst.low) m over the ground")
            #expect(worst.cruising.0 > 4 && worst.cruising.1 < 18, "day \(day): \(worst.cruising)")
            #expect(worst.near > 0.6, "day \(day): \(worst.near) m from each other")
        }
    }
}
