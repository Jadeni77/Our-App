import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The hares as they live, without anything to be seen of them.
struct HaresTests {
    static let meadow = WildlifeTests.meadow.forAHare, island = WildlifeTests.island.forAHare
    private static let middle = SIMD2(150.0, 150.0)
    private static let picture = 1.0 / 30, fast = LocomotionRules.walkSpeed

    private func some(_ homes: [SIMD2<Double>] = [middle], day: Int = 1, on ground: DeerGround = meadow) -> Hares { Hares(homes, day: day, on: ground) }
    private func isOff(_ one: Hare) -> Bool { if case .flees = one.doing { true } else { false } }
    private func listens(_ one: Hare) -> Bool { if case .listens = one.doing { true } else { false } }
    private func hops(_ one: Hare) -> Bool { if case .hops = one.doing { true } else { false } }
    private func nibbles(_ one: Hare) -> Bool { if case .nibbles = one.doing { true } else { false } }

    /// Lets time go by, with somebody who goes where they are told to. `nil` ends it.
    @discardableResult
    private func live(_ hares: inout Hares, from start: SIMD2<Double>, seconds: Double, on ground: DeerGround = meadow,
                      steers: (Hares, SIMD2<Double>) -> SIMD2<Double>?) -> SIMD2<Double> {
        var at = start
        for _ in 0..<Int(seconds / Self.picture) {
            guard let velocity = steers(hares, at) else { break }
            at += velocity * Self.picture
            hares.step(Self.picture, near: .init(place: at, speed: simd_length(velocity)), on: ground)
        }
        return at
    }
    private func pass(_ hares: inout Hares, _ seconds: Double, on ground: DeerGround = meadow, each: (Hares) -> Void = { _ in }) {
        for _ in 0..<Int(seconds / Self.picture) {
            hares.step(Self.picture, near: nil, on: ground)
            each(hares)
        }
    }
    private func toward(_ goal: SIMD2<Double>, from at: SIMD2<Double>, _ pace: Double) -> SIMD2<Double> {
        let way = goal - at, far = simd_length(way)
        return far < 0.05 ? .zero : way / far * pace
    }

    /// How long one of them has been running without getting anywhere, whatever its speed says.
    private struct Standstill {
        private var since: [Int: (at: SIMD2<Double>, long: Double)] = [:]
        private(set) var longest = 0.0
        mutating func look(_ hares: Hares) {
            for one in hares.all {
                guard case .flees = one.doing, let last = since[one.id], simd_distance(last.at, one.place) < 0.7 else { since[one.id] = (one.place, 0); continue }
                since[one.id] = (last.at, last.long + HaresTests.picture)
                longest = max(longest, last.long + HaresTests.picture)
            }
        }
    }
    /// Stones all round it, so close that it cannot take a step.
    private func shutIn(_ place: SIMD2<Double>) -> Obstacles {
        Obstacles((0..<16).map { n in Obstacle(x: place.x + sin(Double(n) * .pi / 8) * 0.7, z: place.y + cos(Double(n) * .pi / 8) * 0.7, radius: 0.5) })
    }
    /// Stones side by side, from there to there.
    private func wall(_ from: SIMD2<Double>, _ to: SIMD2<Double>) -> [Obstacle] {
        let many = Int(simd_distance(from, to) / 0.4) + 1
        return (0...many).map { n in
            let at = from + (to - from) * (Double(n) / Double(many))
            return Obstacle(x: at.x, z: at.y, radius: 0.3)
        }
    }
    /// It has been driven off, and has just stopped. It is some thirty metres north of its place then.
    private func drivenOff() -> Hares {
        var hares = some(), hasRun = false
        live(&hares, from: Self.middle + SIMD2(0, 14), seconds: 40) { hares, at in
            hasRun = hasRun || isOff(hares.all[0])
            return hasRun && !isOff(hares.all[0]) ? nil : toward(hares.all[0].place, from: at, Self.fast)
        }
        return hares
    }

    // MARK: - Nobody about

    /// They are at home in the morning, each at its own place, and another day not quite where they were the day before.
    @Test func theyAreAtHomeInTheMorning() {
        var spots: Set<Int> = []
        for day in 0..<12 {
            let hares = some([Self.middle, Self.middle + SIMD2(40, 0)], day: day)
            #expect(hares.all.map(\.id) == [0, 1])
            for (one, home) in zip(hares.all, hares.homes) {
                #expect(simd_distance(one.place, home) <= HareRules.roams && one.speed == 0, "day \(day): \(one)")
                spots.insert(Int(one.place.y * 100))
            }
        }
        #expect(spots.count > 20)
    }

    /// Left alone they sit, nibble, go a few hops and listen now and then: each of these, and none of them all the time. They stay round their place.
    @Test func leftAloneTheyDoAllSortsOfThings() {
        var hares = some(), (sits, nibbled, hopped, listened) = (0, 0, 0, 0), all = 0, farthest = 0.0, fastest = 0.0, heading = hares.all[0].heading, quickest = 0.0
        pass(&hares, 1_200) { hares in
            let one = hares.all[0]
            all += 1
            (quickest, heading) = (max(quickest, abs((one.heading - heading).remainder(dividingBy: 2 * .pi)) / Self.picture), one.heading)
            switch one.doing {
            case .sits: sits += 1
            case .nibbles: nibbled += 1
            case .hops: hopped += 1
            case .listens: listened += 1
            default: Issue.record("\(one.doing)")
            }
            (farthest, fastest) = (max(farthest, simd_distance(one.place, Self.middle)), max(fastest, one.speed))
        }
        let shares = [sits, nibbled, hopped, listened].map { Double($0) / Double(all) }
        #expect((0.15...0.55).contains(shares[0]) && (0.25...0.65).contains(shares[1]) && (0.05...0.30).contains(shares[2]) && (0.02...0.20).contains(shares[3]), "\(shares)")
        #expect(farthest < HareRules.roams + 0.5 && farthest > 2.5, "\(farthest) m")
        #expect((0.7...0.9).contains(fastest), "\(fastest) m/s")
        // Half a turn takes it most of a second.
        #expect((2.5...4.5).contains(quickest), "\(quickest) radians a second")
    }

    /// **Those that live side by side do not sit in one another**, neither in the morning nor later. Here are six of them in one place.
    @Test func thoseThatLiveSideBySideKeepApart() {
        let homes = (0..<6).map { Self.middle + SIMD2(Double($0 % 3), Double($0 / 3)) }
        func nearest(_ hares: Hares) -> Double {
            var far = Double.infinity
            for one in hares.all { for other in hares.all where other.id < one.id { far = min(far, simd_distance(one.place, other.place)) } }
            return far
        }
        #expect((0..<100).map { nearest(some(homes, day: $0)) }.min()! > 0.55)
        var long = 0.0
        for day in 0..<3 {
            var hares = some(homes, day: day)
            // Ten pictures a second are enough for that.
            for _ in 0..<6_000 {
                hares.step(0.1, near: nil, on: Self.meadow)
                long += nearest(hares) < 0.3 ? 0.1 : 0
            }
        }
        // In half an hour. Two of them may brush past one another still.
        #expect(long < 3, "\(long) s")
    }

    /// There is nothing to eat where somebody has dug, for a deer no more than for them.
    @Test func bareEarthIsNoGrass() {
        for var ground in [Self.meadow, WildlifeTests.meadow] {
            ground.terrain.dig(Self.middle, deep: 0.3)
            #expect(!ground.isGrass(Self.middle) && ground.isGrass(Self.middle + SIMD2(1, 0)))
        }
    }

    /// Where the grass ends and the wood begins they stay on the grass.
    @Test func theyStayOnTheGrass() {
        let wood = DeerGround(terrain: Self.meadow.terrain, cover: GroundCover(width: 2, reach: 300, wood: [0, 255, 0, 255], rock: [0, 0, 0, 0]), obstacles: .none).forAHare
        #expect(wood.isGrass(Self.middle - SIMD2(1, 0)) && !wood.isGrass(Self.middle + SIMD2(1, 0)))
        var off = 0, places = 0
        for day in 0..<12 {
            var hares = some(day: day, on: wood)
            pass(&hares, 60, on: wood) { hares in
                let one = hares.all[0]
                if !hops(one) { (off, places) = (off + (wood.isGrass(one.place) ? 0 : 1), places + 1) }
            }
        }
        #expect(off == 0 && places > 10_000, "\(off) of \(places)")
    }

    /// Among bushes they sit where there is room, turn round before they go anywhere, and hop only where nothing is in between.
    @Test func amongBushesTheyKeepClearOfThem() {
        let bushes = (0..<6).map { n in Obstacle(x: 150 + sin(Double(n) * .pi / 3) * 1.9, z: 150 + cos(Double(n) * .pi / 3) * 1.9, radius: 0.7) }
        var ground = Self.meadow, room = (sits: Double.infinity, hops: Double.infinity), hopped = 0, sideways = 0
        ground.obstacles = Obstacles(bushes)
        for day in 0..<12 {
            var hares = some(day: day, on: ground)
            pass(&hares, 300, on: ground) { hares in
                let one = hares.all[0], free = bushes.map { hypot($0.x - one.place.x, $0.z - one.place.y) - $0.radius }.min() ?? 0
                guard case .hops(let goal) = one.doing else { return room.sits = min(room.sits, free) }
                (room.hops, hopped) = (min(room.hops, free), hopped + 1)
                let way = goal - one.place
                if simd_length(way) > 0.2, abs((atan2(way.x, way.y) - one.heading).remainder(dividingBy: 2 * .pi)) > 0.9, one.speed > 0.4 { sideways += 1 }
            }
        }
        #expect(room.sits > 0.25 && room.hops > 0.15, "\(room)")
        #expect(hopped > 5_000 && sideways == 0, "\(sideways) of \(hopped)")
    }

    // MARK: - Somebody comes

    /// **Its ears go up, then it lies flat, and then it is off**, and all three from nearer when somebody comes slowly.
    @Test(arguments: [(2.8, 15.0, 10.0, 5.0), (0.7, 9.75, 6.25, 3.125)])
    func whoComesNearSeesAllThree(speed: Double, ears: Double, flat: Double, off: Double) {
        var (unmoved, all) = (0, 0)
        for day in 0..<8 {
            var hares = some(day: day), heard = true, lay: Double?, left: Double?
            live(&hares, from: Self.middle + SIMD2(0, 40), seconds: 90) { hares, at in
                let one = hares.all[0], far = simd_distance(one.place, at)
                // A little farther off than that it goes on with what it is at. Now and then it listens for no reason at all.
                if far > ears + 0.2, far < ears + 4 { (unmoved, all) = (unmoved + (listens(one) ? 0 : 1), all + 1) }
                if far < ears - 0.2, far > flat + 0.2, !listens(one) { heard = false }
                if one.doing == .lies, lay == nil { lay = far }
                if isOff(one) { left = far }
                return left == nil ? toward(one.place, from: at, speed) : nil
            }
            #expect(heard, "day \(day)")
            #expect(abs((lay ?? 0) - flat) < 0.3, "day \(day): \(String(describing: lay))")
            #expect(abs((left ?? 0) - off) < 0.3, "day \(day): \(String(describing: left))")
        }
        #expect(Double(unmoved) > 0.7 * Double(all), "\(unmoved) of \(all)")
    }

    /// Whoever stops while it lies there has all the time in the world.
    @Test func itStaysFlatForAsLongAsSomebodyStandsThere() {
        var hares = some(), stood = 0
        live(&hares, from: Self.middle + SIMD2(0, 20), seconds: 120) { hares, at in
            let one = hares.all[0], far = simd_distance(one.place, at)
            guard one.doing == .lies || stood > 0 || far > 8 else { return toward(one.place, from: at, 0.7) }
            if far > 6 { return toward(one.place, from: at, 0.7) }
            if one.doing == .lies { stood += 1 }
            return .zero
        }
        #expect(hares.all[0].doing == .lies)
        // From when it lay down on.
        #expect(Double(stood) * Self.picture > 90)
    }

    /// And once they have gone it gets up, looks round and is at what it was at before.
    @Test func whenNobodyIsThereAnyMoreItGetsUp() {
        var hares = some(), hasLain = false, hasListened = false, rose = 0.0
        live(&hares, from: Self.middle + SIMD2(0, 20), seconds: 200) { hares, at in
            let one = hares.all[0], far = simd_distance(one.place, at)
            if one.doing == .lies { hasLain = true }
            if hasLain, listens(one), !hasListened { (hasListened, rose) = (true, far) }
            if hasLain, far > 30 { return nil }
            return hasLain ? SIMD2(0, 2) : toward(one.place, from: at, 0.7)
        }
        #expect(hasLain && hasListened)
        // It notices them for thirteen metres, and is not so sure for another four seconds.
        #expect((19.0...23.0).contains(rose), "\(rose) m")
        pass(&hares, 30)
        #expect(hares.all[0].doing != .lies && !isOff(hares.all[0]))
    }

    // MARK: - It runs

    /// **Off it goes in sharp turns this way and that**, faster than anybody, for some forty metres, and away from whoever is after it.
    @Test func itRunsInZigzags() {
        for day in 0..<10 {
            var hares = some(day: day), run: [(at: SIMD2<Double>, heading: Double, speed: Double)] = [], from = SIMD2<Double>.zero, stopped = 0.0
            live(&hares, from: Self.middle + SIMD2(0, 14), seconds: 40) { hares, at in
                let one = hares.all[0]
                if isOff(one) {
                    if run.isEmpty { from = at }
                    run.append((one.place, one.heading, one.speed))
                } else if !run.isEmpty {
                    stopped = simd_distance(one.place, at)
                    return nil
                }
                return toward(one.place, from: at, Self.fast)
            }
            guard let start = run.first, let end = run.last else { Issue.record("day \(day): it never ran"); continue }
            let gone = zip(run, run.dropFirst()).reduce(0) { $0 + simd_distance($1.0.at, $1.1.at) }
            #expect((30...52).contains(gone), "day \(day): \(gone) m")
            #expect(simd_distance(end.at, from) > simd_distance(start.at, from) + 20, "day \(day)")
            #expect((9.0...9.6).contains(run.map(\.speed).max()!), "day \(day)")
            #expect(stopped > 17.5, "day \(day): it stops \(stopped) m in front of them")
            // Every turn to one side and back again: how far its course swings, from one end to the other.
            var swings: [Double] = [], last = start.heading, side = 0.0
            for (one, next) in zip(run, run.dropFirst()) {
                let turned = (next.heading - one.heading).remainder(dividingBy: 2 * .pi)
                guard abs(turned) > 0.02 else { continue }
                if turned.sign != side.sign || side == 0 {
                    if side != 0 { swings.append(abs((one.heading - last).remainder(dividingBy: 2 * .pi))) }
                    (last, side) = (one.heading, turned)
                }
            }
            #expect(swings.count >= 3, "day \(day): \(swings.count) turns")
            #expect(swings.dropFirst().allSatisfy { (0.5...1.7).contains($0) }, "day \(day): \(swings)")
            // It never comes nearer to them than it was.
            #expect(run.map { simd_distance($0.at, from) }.min()! > simd_distance(start.at, from) - 0.5, "day \(day)")
        }
    }

    /// Trunks and bushes it runs round. None of them holds it up, and it does not go through them.
    @Test(arguments: [(3.5, 0.3), (5.0, 0.9)]) func itRunsRoundWhatIsInItsWay(apart: Double, thick: Double) {
        var held = 0, pictures = 0, nearest = Double.infinity
        for day in 0..<8 {
            var random = SeededRandom(seed: UInt64(day) + 77), ground = Self.meadow, things: [Obstacle] = []
            for x in stride(from: 60.0, to: 240, by: apart) {
                for z in stride(from: 60.0, to: 240, by: apart) {
                    let at = SIMD2(x + (random.nextDouble() - 0.5) * apart * 0.8, z + (random.nextDouble() - 0.5) * apart * 0.8), wide = thick * (0.7 + 0.6 * random.nextDouble())
                    if simd_distance(at, Self.middle) > 2 { things.append(Obstacle(x: at.x, z: at.y, radius: wide)) }
                }
            }
            ground.obstacles = Obstacles(things)
            var hares = some(day: day, on: ground), was = hares.all[0]
            live(&hares, from: Self.middle + SIMD2(0, 14), seconds: 45, on: ground) { hares, at in
                let one = hares.all[0]
                if isOff(one), isOff(was) {
                    pictures += 1
                    if one.speed > 3, simd_distance(one.place, was.place) < 0.5 * one.speed * Self.picture { held += 1 }
                    nearest = min(nearest, things.map { hypot($0.x - one.place.x, $0.z - one.place.y) - $0.radius }.min() ?? 0)
                }
                was = one
                return toward(one.place, from: at, Self.fast)
            }
        }
        #expect(pictures > 3_000 && held < 3, "\(held) of \(pictures)")
        // There is more of a hare than the middle of it.
        #expect(nearest > 0.12, "\(nearest) m")
    }

    /// **One that they have in a corner darts to and fro there, and then runs out past their feet**, instead of against the rock.
    @Test func inACornerItSlipsPastThem() {
        for day in 0..<12 {
            var ground = Self.meadow, hares = some(day: day), still = Standstill(), isOut = false
            let place = hares.all[0].place, back = place - SIMD2(0, 1.2), left = SIMD2(-1.2, 0), right = SIMD2(1.2, 0), front = SIMD2(0.0, 7)
            // A gap between rocks that ends behind it.
            ground.obstacles = Obstacles(wall(back + left, back + right) + wall(back + left, back + left + front) + wall(back + right, back + right + front))
            live(&hares, from: place + front, seconds: 12, on: ground) { hares, at in
                still.look(hares)
                isOut = isOut || hares.all[0].place.y > back.y + 7.5
                return isOut ? nil : toward(hares.all[0].place, from: at, 1.2)
            }
            #expect(isOut && still.longest < 2, "day \(day): \(still.longest) s, \(hares.all[0])")
        }
    }

    /// One that has something on all sides does not run on the spot for good.
    @Test func oneThatCannotGetAwayGivesUp() {
        var ground = Self.meadow, hares = some()
        let place = hares.all[0].place
        ground.obstacles = shutIn(place)
        live(&hares, from: place + SIMD2(0, 2.4), seconds: 1, on: ground) { _, _ in .zero }
        #expect(isOff(hares.all[0]))
        // They have gone away again.
        pass(&hares, 10, on: ground)
        #expect(!isOff(hares.all[0]) && simd_distance(hares.all[0].place, place) < 1, "\(hares.all[0])")
    }

    /// Then it stops and looks back, and later it hops home.
    @Test func laterItComesHome() {
        var hares = some(), hasRun = false, looked: Double?, at = Self.middle + SIMD2(0, 14)
        at = live(&hares, from: at, seconds: 40) { hares, at in
            let one = hares.all[0]
            if isOff(one) { hasRun = true }
            if hasRun, !isOff(one) {
                looked = listens(one) ? abs((atan2(at.x - one.place.x, at.y - one.place.y) - one.heading).remainder(dividingBy: 2 * .pi)) : nil
                return nil
            }
            return toward(one.place, from: at, hasRun ? 0.5 : Self.fast)
        }
        #expect(hasRun && looked != nil)
        #expect(simd_distance(hares.all[0].place, Self.middle) > 20)
        // It turns to where they were.
        pass(&hares, 1)
        let one = hares.all[0], way = at - one.place
        #expect(abs((atan2(way.x, way.y) - one.heading).remainder(dividingBy: 2 * .pi)) < 0.4)
        var hopped = 0, waited = 0.0
        pass(&hares, 300) { hares in
            if hops(hares.all[0]) { hopped += 1 }
            if hopped == 0 { waited += Self.picture }
        }
        #expect((12.0...31.0).contains(waited), "\(waited) s")
        #expect(simd_distance(hares.all[0].place, Self.middle) < HareRules.roams + 0.5)
        #expect(hopped > 900)
    }

    /// Whoever has driven it round and round for a while does not see it hop the same rounds once more.
    @Test func itGoesHomeWithoutAnyOfTheLoops() {
        var (ran, hopped) = (0.0, 0.0)
        for day in 0..<8 {
            var hares = some(day: day), was = hares.all[0].place, at = Self.middle + SIMD2(0, 14)
            for n in 0..<90 {
                // Again and again somebody is there on the side away from its home, so that it comes back.
                let out = was - Self.middle, far = simd_length(out)
                if far > 18 { at = was + out / far * 7 }
                at = live(&hares, from: at, seconds: 1) { hares, at in
                    ran += simd_distance(hares.all[0].place, was)
                    was = hares.all[0].place
                    return toward(was, from: at, Self.fast)
                }
                if n == 89 { was = hares.all[0].place }
            }
            pass(&hares, 900) { hares in
                hopped += simd_distance(hares.all[0].place, was)
                was = hares.all[0].place
            }
            #expect(simd_distance(was, Self.middle) < HareRules.roams + 0.5, "day \(day)")
        }
        #expect(ran > 2_500, "\(ran) m")
        #expect(hopped < 0.7 * ran, "\(hopped) m of \(ran) m")
    }

    /// Something may stand on its way home by then. It gets there all the same.
    @Test func whatHasComeToStandInItsWayDoesNotKeepItFromHome() {
        var ground = Self.meadow, hares = some(), hasRun = false, stones = 0, still = 0.0, longest = 0.0, was = hares.all[0].place
        live(&hares, from: Self.middle + SIMD2(0, 14), seconds: 40) { hares, at in
            hasRun = hasRun || isOff(hares.all[0])
            return hasRun && !isOff(hares.all[0]) ? nil : toward(hares.all[0].place, from: at, Self.fast)
        }
        for _ in 0..<Int(600 / Self.picture) {
            hares.step(Self.picture, near: nil, on: ground)
            guard case .hops(let goal) = hares.all[0].doing else { still = 0; continue }
            let place = hares.all[0].place
            // Right where it wants to go next, three times.
            if stones < 3, simd_distance(goal, place) > 2, simd_distance(goal, Self.middle) > 6 { ground.obstacles.add(Obstacle(x: goal.x, z: goal.y, radius: 1)); stones += 1 }
            still = simd_distance(place, was) < 0.002 ? still + Self.picture : 0
            (longest, was) = (max(longest, still), place)
        }
        #expect(stones == 3)
        #expect(simd_distance(hares.all[0].place, Self.middle) < HareRules.roams + 0.5, "\(hares.all[0])")
        // Half a turn on the spot takes about a second.
        #expect(longest < 2, "\(longest) s")
    }

    /// **What stands right in its way it goes round**, be it a trunk or a whole wall. It does not forget the way home because of that.
    @Test(arguments: [0.0, 1.0]) func onItsWayHomeItGoesRoundThings(wide: Double) {
        var ground = Self.meadow, hares = drivenOff(), was = hares.all[0].place, leap = 0.0, goals: [SIMD2<Double>] = []
        #expect(simd_distance(was, Self.middle) > 20)
        // Somebody stands there, too far away for it to mind. They would see it if it were at home all at once.
        let them = Wildlife.Somebody(place: Self.middle + SIMD2(0, 25), speed: 0)
        for _ in 0..<Int(600 / Self.picture) {
            hares.step(Self.picture, near: them, on: ground)
            let place = hares.all[0].place
            (leap, was) = (max(leap, simd_distance(place, was)), place)
            // One a metre in front of it, whenever it has set out for the next spot.
            guard case .hops(let goal) = hares.all[0].doing, simd_distance(goal, place) > 2, simd_distance(goal, Self.middle) > 6, !goals.contains(goal) else { continue }
            goals.append(goal)
            let ahead = simd_normalize(goal - place), aside = SIMD2(ahead.y, -ahead.x) * wide
            for one in wall(place + ahead - aside, place + ahead + aside) { ground.obstacles.add(one) }
        }
        #expect(goals.count > 5, "\(goals.count)")
        #expect(simd_distance(hares.all[0].place, Self.middle) < HareRules.roams + 0.5, "\(hares.all[0])")
        // It is still slowing down in the first pictures. It has never been anywhere all at once.
        #expect(leap < HareRules.run * Self.picture, "\(leap) m")
    }

    /// One that has no way to go sits there. It does not hop on the spot.
    @Test func oneThatCannotTakeAStepDoesNotHop() {
        var ground = Self.meadow, hares = drivenOff(), hopped = 0.0
        let place = hares.all[0].place
        ground.obstacles = shutIn(place)
        for _ in 0..<Int(120 / Self.picture) {
            hares.step(Self.picture, near: .init(place: Self.middle + SIMD2(0, 25), speed: 0), on: ground)
            hopped += hops(hares.all[0]) ? Self.picture : 0
        }
        // It wants to, whenever it thinks of the next spot, and finds out.
        #expect(hopped > 0.5 && hopped < 20, "\(hopped) s")
        #expect(simd_distance(hares.all[0].place, place) < 0.5)
    }

    /// If there is no way home any more it stays where it has got to, and is at home again when nobody can see that: neither where it was, nor there.
    @Test(arguments: [true, false]) func oneThatDoesNotFindHomeIsThereAgainUnseen(isSomebodyAtItsPlace: Bool) {
        var ground = Self.meadow, hares = drivenOff()
        let place = hares.all[0].place
        ground.obstacles = Obstacles((0..<48).map { n in Obstacle(x: place.x + sin(Double(n) * .pi / 24) * 3, z: place.y + cos(Double(n) * .pi / 24) * 3, radius: 0.3) })
        let them = isSomebodyAtItsPlace ? Self.middle + SIMD2(0, 25) : place - SIMD2(0, 30)
        #expect((simd_distance(them, Self.middle) < HareRules.unseen) == isSomebodyAtItsPlace && (simd_distance(them, place) < HareRules.unseen) != isSomebodyAtItsPlace)
        for _ in 0..<Int(300 / Self.picture) {
            hares.step(Self.picture, near: .init(place: them, speed: 0), on: ground)
            if simd_distance(hares.all[0].place, place) > 3 { break }
        }
        #expect(simd_distance(hares.all[0].place, place) < 3)
        pass(&hares, 60, on: ground)
        #expect(simd_distance(hares.all[0].place, Self.middle) <= HareRules.roams)
    }

    /// A spear that comes down on the far side of it sends it toward whoever has thrown it, but not into their arms.
    @Test(arguments: [9.0, 12.0, 16.0]) func whatComesDownBehindItDoesNotDriveItIntoTheirArms(away: Double) {
        for day in 0..<12 {
            var hares = some(day: day), nearest = Double.infinity, runs = false
            let place = hares.all[0].place, at = place + SIMD2(0, away)
            hares.hear(.spear, at: place - SIMD2(0, 2))
            live(&hares, from: at, seconds: 5) { hares, at in
                runs = runs || isOff(hares.all[0])
                nearest = min(nearest, simd_distance(hares.all[0].place, at))
                return .zero
            }
            #expect(runs && nearest > 5, "day \(day): \(nearest) m")
        }
    }

    /// A tree that comes down puts it to flight from far off, a spear only when it comes down beside it, and an axe not at all, nor a spade.
    @Test func whatFrightensIt() {
        for (racket, reach) in [(DeerRules.Racket.spear, 4.0), (.tree, 40.0)] {
            for (far, isGone) in [(reach - 0.3, true), (reach + 0.3, false)] {
                var hares = some()
                hares.hear(racket, at: hares.all[0].place + SIMD2(far, 0))
                #expect(isOff(hares.all[0]) == isGone, "\(racket) \(far)")
            }
        }
        var hares = some()
        for racket in [DeerRules.Racket.chopping, .digging] { hares.hear(racket, at: hares.all[0].place + SIMD2(1, 0)) }
        #expect(!isOff(hares.all[0]))
        // One that lies flat does not lie there for that.
        live(&hares, from: Self.middle + SIMD2(0, 20), seconds: 60) { hares, at in hares.all[0].doing == .lies ? nil : toward(hares.all[0].place, from: at, 0.7) }
        #expect(hares.all[0].doing == .lies)
        hares.hear(.spear, at: hares.all[0].place + SIMD2(3, 0))
        #expect(isOff(hares.all[0]))
    }

    // MARK: - A spear hits it

    /// It falls, and lies there until somebody takes it. Nothing gets it to its feet again.
    @Test func whichHasBeenHitLiesThere() {
        var hares = some()
        let place = hares.all[0].place
        hares.strike(0)
        #expect(!hares.all[0].isDown)
        live(&hares, from: place + SIMD2(3, 0), seconds: 60) { _, _ in .zero }
        hares.hear(.tree, at: place)
        #expect(hares.all[0].isDown && simd_distance(hares.all[0].place, place) < 0.01)
    }

    /// One that was on the run comes to a stop as it falls.
    @Test func itFallsOnTheWay() {
        var hares = some()
        live(&hares, from: Self.middle + SIMD2(0, 12), seconds: 20) { hares, at in
            isOff(hares.all[0]) && hares.all[0].speed > 8 ? nil : toward(hares.all[0].place, from: at, Self.fast)
        }
        let place = hares.all[0].place
        var slides = 0
        hares.strike(0)
        pass(&hares, 2) { if $0.all[0].isDown, $0.all[0].speed > 0 { slides += 1 } }
        #expect((0.8...3.5).contains(simd_distance(hares.all[0].place, place)) && hares.all[0].speed == 0)
        // Nobody takes one that is still on its way.
        #expect(hares.all[0].isDown && slides == 0, "\(slides)")
    }

    /// The nearest one that lies there, for whoever can reach it. One that is alive nobody gets hold of.
    @Test func whoStandsAtItCanTakeIt() {
        var hares = some([Self.middle, Self.middle + SIMD2(40, 0)])
        let place = hares.all[0].place
        #expect(hares.nearest(to: place) == nil)
        hares.strike(0)
        #expect(hares.nearest(to: place) == nil)
        pass(&hares, 2)
        #expect(hares.nearest(to: place + SIMD2(1, 0))?.id == 0)
        #expect(hares.nearest(to: place + SIMD2(ProximityRules.reachDistance + 0.1, 0)) == nil)
        // Of two that lie there side by side it is the one that they are nearer to.
        var both = some([Self.middle, Self.middle])
        both.strike(0)
        both.strike(1)
        pass(&both, 2)
        let (one, other) = (both.all[0].place, both.all[1].place), near = one + (other - one) * 0.3, far = one + (other - one) * 0.7
        #expect(simd_distance(one, other) > 0.5 && simd_distance(one, other) < 3)
        #expect(both.nearest(to: near)?.id == 0 && both.nearest(to: far)?.id == 1)
    }

    /// Whoever has it has it, and a day later there is one again, but not in front of anybody's eyes.
    @Test func oneThatHasBeenTakenComesAgain() {
        var hares = some()
        hares.strike(0)
        pass(&hares, 2)
        hares.take(0)
        #expect(hares.all[0].isGone && hares.nearest(to: hares.all[0].place) == nil)
        live(&hares, from: Self.middle + SIMD2(0, 10), seconds: SessionClock.dayLength + 60) { _, _ in .zero }
        #expect(hares.all[0].isGone)
        pass(&hares, 1)
        #expect(!hares.all[0].isGone && simd_distance(hares.all[0].place, Self.middle) <= HareRules.roams)
        // Nor any sooner if nobody is there to see it.
        hares.strike(0)
        pass(&hares, 2)
        hares.take(0)
        pass(&hares, SessionClock.dayLength - 10)
        #expect(hares.all[0].isGone)
        pass(&hares, 20)
        #expect(!hares.all[0].isGone)
        // And whoever sleeps finds all of them there in the morning.
        hares.strike(0)
        pass(&hares, 2)
        hares.take(0)
        hares.settle(day: 2, on: Self.meadow)
        #expect(!hares.all[0].isGone && !hares.all[0].isDown)
    }

    // MARK: - On the island

    /// **All of them have somewhere to live there**: grass, dry and nearly level, and clear of everything that stands there.
    @Test func theyLiveOnGrass() {
        let ground = Self.island
        for day in 0..<30 {
            for one in Hares(IslandDefinition.farshore02.hares, day: day, on: ground).all {
                #expect(ground.isGrass(one.place) && ground.isDry(one.place) && ground.canStand(one.place, steepest: 0.5) && ground.isClear(one.place, HareRules.body), "day \(day): \(one)")
            }
        }
    }

    /// **Somebody who comes there can see them.** They eat what grows low round their places, and nothing else that could hide one stands near the middle of any.
    @Test func nothingHidesThemThere() {
        let homes = IslandDefinition.farshore02.hares, things = IslandThings.load(.farshore02, from: .module)
        let food = ForageField.points(in: Self.island.terrain, clearOf: Obstacles(things.map(\.obstacle)))
        var hides: [String] = [], eaten: [IslandThing.Kind: Int] = [:], farthest = 0.0
        for thing in ForageField.dressed(things, for: food) {
            let away = homes.map { hypot($0.x - thing.x, $0.y - thing.z) }.min() ?? 0
            if thing.isEaten(byThoseAt: homes) {
                eaten[thing.kind, default: 0] += 1
                farthest = max(farthest, away)
                continue
            }
            // Leaves over their heads hide nobody.
            let low = thing.leaves.map { $0.from < 1 ? $0.wide : 0 } ?? 0
            if away < HareRules.roams + max(low, thing.girth) { hides.append("\(thing.kind) \(away) m") }
        }
        #expect(hides.isEmpty, "\(hides)")
        #expect(Set(eaten.keys) == [.shrub, .fern] && eaten.values.reduce(0, +) > 30, "\(eaten)")
        #expect(farthest > HareRules.wide && farthest < HareRules.wide + 2, "\(farthest) m")
        // Or berries would hang in the air where a bush was.
        #expect(food.allSatisfy { !ForageField.bush(for: $0).isEaten(byThoseAt: homes) })
    }

    /// **And there is no rise in between.** Somebody who has come so near that it lies flat sees it over the ground from nearly everywhere.
    @Test(arguments: IslandDefinition.farshore02.hares) func theGroundHidesNoneOfThem(home: SIMD2<Double>) {
        let ground = Self.island, terrain = ground.terrain
        var (seen, many) = (0, 0)
        for n in 0..<37 {
            // All over its place, and somebody on every side of it, with the camera behind their back.
            let round = Double(n) * 2.4, hare = home + SIMD2(sin(round), cos(round)) * (HareRules.roams * (Double(n) / 37).squareRoot())
            guard ground.isGrass(hare), ground.isClear(hare, 0.4) else { continue }
            for way in stride(from: 0.0, to: 2 * .pi, by: .pi / 12) {
                let off = SIMD2(sin(way), cos(way)), them = hare + off * 8.5, lens = hare + off * 12.7
                guard ground.isClear(them, 0.4), ground.isDry(them) else { continue }
                let low = terrain.height(atX: hare.x, z: hare.y) + 0.1, high = max(terrain.height(atX: them.x, z: them.y) + 1.95, terrain.height(atX: lens.x, z: lens.y) + 0.3)
                let isOpen = stride(from: 0.03, to: 1, by: 0.02).allSatisfy { (far: Double) -> Bool in
                    let at = hare + (lens - hare) * far
                    return terrain.height(atX: at.x, z: at.y) < low + (high - low) * far
                }
                (seen, many) = (seen + (isOpen ? 1 : 0), many + 1)
            }
        }
        #expect(many > 500 && Double(seen) > 0.95 * Double(many), "from \(seen) of \(many)")
    }

    /// Whoever chases them there for a long while never sees one in the water, in a tree, in a cliff or standing still in front of them.
    @Test func nothingIsInTheirWay() {
        let ground = Self.island, homes = IslandDefinition.farshore02.hares
        var worst = (water: -99.0, steep: 0.0), inTrees = 0, runs = 0, still = Standstill()
        for day in 0..<6 {
            var hares = Hares(homes, day: day, on: ground), random = SeededRandom(seed: UInt64(day) + 5), was = [Bool](repeating: false, count: homes.count)
            for (n, home) in homes.enumerated() {
                let way = random.nextDouble() * 2 * .pi
                live(&hares, from: home + SIMD2(sin(way), cos(way)) * 14, seconds: 45, on: ground) { hares, at in
                    for (i, one) in hares.all.enumerated() {
                        if isOff(one), !was[i] { runs += 1 }
                        was[i] = isOff(one)
                        guard isOff(one) else { continue }
                        worst.water = max(worst.water, 12 - ground.terrain.height(atX: one.place.x, z: one.place.y))
                        worst.steep = max(worst.steep, ground.terrain.steepness(atX: one.place.x, z: one.place.y, within: 0.6))
                        if !ground.isClear(one.place, HareRules.body - 0.01) { inTrees += 1 }
                    }
                    still.look(hares)
                    return toward(hares.all[n].place, from: at, Self.fast)
                }
            }
        }
        #expect(runs > 60, "\(runs)")
        #expect(worst.water < 0 && worst.steep < 1.4 && inTrees == 0, "\(worst), \(inTrees)")
        #expect(still.longest < 2, "\(still.longest) s")
    }

    /// **At the edge of a cliff it turns round.** From each of these spots one that somebody was after got to where it is nearly too steep, and ran on the spot there from then on.
    @Test func itGetsAwayFromACliff() {
        let flights: [(x: Double, z: Double, side: Double, day: Int)] = [
            (352, 154, 0, 11), (457, 193, 6, 47), (262, 106, 0, 25), (466, 295, 1, 2), (376, 139, 3, 26), (430, 94, 5, 18), (211, 118, 7, 46), (418, 97, 2, 29),
            (337, 142, 7, 0), (349, 178, 0, 44), (193, 121, 6, 12), (337, 97, 7, 22), (337, 97, 5, 20), (457, 193, 4, 45), (364, 106, 7, 34), (265, 112, 2, 19)]
        var held: [String] = [], ran = 0.0, keptAway = 0
        for flight in flights {
            var hares = some([SIMD2(flight.x, flight.z)], day: flight.day, on: Self.island), still = Standstill(), was = hares.all[0].place, nearest = Double.infinity
            live(&hares, from: was + SIMD2(sin(flight.side * .pi / 4), cos(flight.side * .pi / 4)) * 2, seconds: 6, on: Self.island) { hares, at in
                still.look(hares)
                if isOff(hares.all[0]) { nearest = min(nearest, simd_distance(hares.all[0].place, at)) }
                (ran, was) = (ran + simd_distance(hares.all[0].place, was), hares.all[0].place)
                return toward(was, from: at, Self.fast)
            }
            if still.longest > 1.2 { held.append("\(flight): \(still.longest) s") }
            keptAway += nearest > 1.3 ? 1 : 0
        }
        #expect(held.isEmpty, "\(held)")
        #expect(ran > 30 * Double(flights.count), "\(ran) m")
        // Mostly there is no way but past whoever is after it. Where there is another one, it does not run into their arms.
        #expect(keptAway >= 3, "\(keptAway)")
    }

    /// Where somebody has built a fire none of them lives any more: they are some way off, and go about there as they do everywhere.
    @Test func theyKeepAwayFromACamp() {
        var ground = Self.meadow, hopped = 0, all = 0
        ground.camps = [Self.middle]
        for day in 0..<10 {
            var hares = some(day: day, on: ground), range = (nearest: Double.infinity, farthest: 0.0)
            pass(&hares, 600, on: ground) { hares in
                let far = simd_distance(hares.all[0].place, Self.middle)
                range = (min(range.nearest, far), max(range.farthest, far))
                (hopped, all) = (hopped + (hops(hares.all[0]) ? 1 : 0), all + 1)
            }
            #expect(range.nearest > 13.5 && range.farthest < 25, "day \(day): \(range)")
        }
        #expect((0.05...0.30).contains(Double(hopped) / Double(all)), "\(hopped) of \(all)")
    }

    /// Whoever builds a fire on its lawn drives it off: it gets farther and farther away from there, and goes about as it does everywhere. Whether they stay and see that or not.
    @Test(arguments: [true, false]) func aFireOnItsLawnDrivesItOff(isSeen: Bool) {
        var hopped = 0, all = 0
        for day in 0..<4 {
            var ground = Self.meadow, hares = some(day: day), range = (nearest: Double.infinity, later: Double.infinity, farthest: 0.0)
            let fire = hares.all[0].place + SIMD2(3, 0)
            ground.camps = [fire]
            for second in stride(from: 0.0, to: 900, by: 0.1) {
                hares.step(0.1, near: isSeen ? .init(place: fire + SIMD2(9, 0), speed: 0) : nil, on: ground)
                let far = simd_distance(hares.all[0].place, fire)
                (range.nearest, range.farthest) = (min(range.nearest, far), max(range.farthest, far))
                guard second > 600 else { continue }
                range.later = min(range.later, far)
                (hopped, all) = (hopped + (hops(hares.all[0]) ? 1 : 0), all + 1)
            }
            #expect(range.nearest > 2.9 && range.later > 13.5 && range.farthest < 30, "day \(day): \(range)")
        }
        #expect((0.05...0.30).contains(Double(hopped) / Double(all)), "\(hopped) of \(all)")
    }

    /// One that comes home to a fire stays some way off.
    @Test func itDoesNotComeHomeToAFire() {
        var ground = Self.meadow, hares = drivenOff(), nearest = Double.infinity, hopped = 0, pictures = 0
        ground.camps = [Self.middle]
        for second in stride(from: 0.0, to: 900, by: Self.picture) {
            hares.step(Self.picture, near: .init(place: Self.middle, speed: 0), on: ground)
            nearest = min(nearest, simd_distance(hares.all[0].place, Self.middle))
            if second > 300 { (hopped, pictures) = (hopped + (hops(hares.all[0]) ? 1 : 0), pictures + 1) }
        }
        #expect(nearest > 13.5 && nearest < 20, "\(nearest) m")
        #expect((0.04...0.35).contains(Double(hopped) / Double(pictures)), "\(hopped) of \(pictures)")
    }

    /// Where people live on all sides there is none that day, instead of one in the middle of a fire. There is one again once they have gone.
    @Test func whereThereIsNoRoomForItThereIsNone() {
        var ground = Self.meadow
        ground.camps = [Self.middle]
        for n in 0..<8 {
            let way = Double(n) * .pi / 4
            ground.camps.append(Self.middle + SIMD2(sin(way), cos(way)) * 15)
        }
        for day in 0..<20 {
            var hares = some(day: day, on: ground)
            #expect(hares.all[0].isGone, "day \(day): \(hares.all[0])")
            hares.settle(day: day + 1, on: Self.meadow)
            #expect(!hares.all[0].isGone)
        }
    }
}
