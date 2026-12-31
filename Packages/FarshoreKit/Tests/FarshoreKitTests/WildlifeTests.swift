import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The deer as they live, without anything to be seen of them.
struct WildlifeTests {
    /// Three hundred metres of level grass with a wood in the north of it, and nothing in anybody's way.
    static let meadow: DeerGround = {
        let n = 301
        let field = HeightField(width: n, depth: n, samples: [UInt16](repeating: 20_000, count: n * n))
        return DeerGround(terrain: Terrain(field: field, definition: IslandDefinition(assetName: "meadow", cellSize: 1, heightScale: 64, seaLevel: 12)), cover: nil, obstacles: .none)
    }()
    static let island: DeerGround = {
        let definition = IslandDefinition.farshore02
        let field = (try? HeightFieldLoader.load(definition, from: .module)) ?? HeightField(width: 1, depth: 1, samples: [UInt16(0)])
        let terrain = Terrain(field: field, definition: definition)
        return DeerGround(terrain: terrain, cover: GroundCover.load(for: terrain, from: .module), obstacles: Obstacles(IslandThings.load(definition, from: .module).map(\.obstacle)))
    }()
    private static let middle = SIMD2(150.0, 150.0)
    private func some(_ members: [Deer.Kind], day: Int = 1) -> Wildlife {
        Wildlife([Herd(members, open: [Self.middle], shade: [SIMD2(150, 100)])], day: day, hour: 0, on: Self.meadow)
    }
    private static let picture = 1.0 / 30

    /// Lets time go by, with somebody who goes where they are told to.
    /// - Parameter steers: how fast they go from there, and which way, picture by picture. `nil` ends it.
    @discardableResult
    private func live(_ wildlife: inout Wildlife, from start: SIMD2<Double>, seconds: Double, on ground: DeerGround = meadow, hour: Double = 0,
                      steers: (Wildlife, SIMD2<Double>) -> SIMD2<Double>?) -> SIMD2<Double> {
        var at = start
        for _ in 0..<Int(seconds / Self.picture) {
            guard let velocity = steers(wildlife, at) else { break }
            at += velocity * Self.picture
            wildlife.step(Self.picture, hour: hour, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground)
        }
        return at
    }
    private func toward(_ goal: SIMD2<Double>, from at: SIMD2<Double>, _ speed: Double) -> SIMD2<Double> { simd_normalize(goal - at) * speed }
    private func flees(_ deer: Deer) -> Bool { if case .flees = deer.doing { true } else { false } }
    private func looks(_ deer: Deer) -> Bool { if case .looks = deer.doing { true } else { false } }
    private func lies(_ deer: Deer) -> Bool { if case .falls = deer.doing { true } else { false } }
    private func hasItsHeadUp(_ deer: Deer) -> Bool { if case .grazes = deer.doing { false } else { true } }

    // MARK: - Somebody comes

    /// Whoever runs at them sees them go, and from not so far off that they would not.
    @Test func whoRunsAtThemPutsThemToFlight() throws {
        for day in 1...6 {
            var wildlife = some([.doe, .doe], day: day), away: Double?
            live(&wildlife, from: Self.middle + SIMD2(0, 70), seconds: 40) { wildlife, at in
                if let gone = wildlife.deer.first(where: flees) {
                    away = simd_distance(gone.place, at)
                    return nil
                }
                return toward(Self.middle, from: at, LocomotionRules.walkSpeed)
            }
            let far = try #require(away)
            #expect((16.0...36).contains(far), "\(far) m on day \(day)")
        }
    }

    /// **How one gets near to a deer**: slowly while it eats, and not at all while it has its head up.
    @Test func whoCreepsAndWaitsGetsNear() throws {
        var nearest: [Double] = []
        for day in 1...8 {
            var wildlife = some([.doe], day: day), near = Double.infinity
            live(&wildlife, from: Self.middle + SIMD2(0, 40), seconds: 240) { wildlife, at in
                let deer = wildlife.deer[0], far = simd_distance(deer.place, at)
                if flees(deer) || far < 7 { return nil }
                near = min(near, far)
                return hasItsHeadUp(deer) || deer.fear > 0.15 ? .zero : toward(deer.place, from: at, 0.8)
            }
            nearest.append(near)
        }
        // Not every time. But most of the time it is near enough to throw something.
        #expect(nearest.filter { $0 < 9.5 }.count >= 6, "\(nearest)")
    }

    /// Whoever walks straight up to them at an ordinary pace does not.
    @Test func whoJustWalksUpToThemDoesNot() {
        for day in 1...6 {
            var wildlife = some([.doe], day: day), near = Double.infinity
            live(&wildlife, from: Self.middle + SIMD2(30, 30), seconds: 60) { wildlife, at in
                let deer = wildlife.deer[0]
                if flees(deer) { return nil }
                near = min(near, simd_distance(deer.place, at))
                return toward(deer.place, from: at, 1.6)
            }
            #expect(near > 9.5, "\(near) m on day \(day)")
        }
    }

    /// However still somebody stands, and be it right behind it: so near nobody gets who is on their feet.
    @Test func nobodyStandsRightBehindOne() {
        var wildlife = some([.doe])
        let deer = wildlife.deer[0], behind = deer.place - SIMD2(sin(deer.heading), cos(deer.heading)) * 3
        live(&wildlife, from: behind, seconds: 0.5) { _, _ in .zero }
        #expect(flees(wildlife.deer[0]), "\(wildlife.deer[0].doing)")
    }

    /// In the dark somebody gets nearer before one of them notices.
    @Test func inTheDarkTheyNoticeLater() {
        /// How far away they are by then, on so many days together.
        func away(at hour: Double) -> Double {
            (1...10).reduce(0) { sum, day in
                var wildlife = some([.doe], day: day), away = 0.0
                live(&wildlife, from: Self.middle + SIMD2(0, 60), seconds: 60, hour: hour) { wildlife, at in
                    away = simd_distance(wildlife.deer[0].place, at)
                    return wildlife.deer[0].fear > 0 ? nil : toward(wildlife.deer[0].place, from: at, 1.4)
                }
                return sum + away
            }
        }
        let day = away(at: 0.9 * SessionClock.duskFraction), night = away(at: 0.9)
        #expect(night < day * 0.9 && night > day * 0.6, "\(night / 10) m at night and \(day / 10) m by day")
    }

    /// It looks at whoever it has noticed, and if they do not move it goes back to its grass.
    @Test func whoStandsStillIsForgotten() throws {
        var wildlife = some([.doe]), lookedAt: SIMD2<Double>?
        let at = live(&wildlife, from: Self.middle + SIMD2(0, 35), seconds: 60) { wildlife, at in
            if looks(wildlife.deer[0]) { return nil }
            return toward(wildlife.deer[0].place, from: at, 1.4)
        }
        #expect(looks(wildlife.deer[0]))
        lookedAt = wildlife.deer[0].minds
        #expect(simd_distance(try #require(lookedAt), at) < 1)
        var hasEaten = false
        live(&wildlife, from: at, seconds: 14) { wildlife, _ in
            #expect(!flees(wildlife.deer[0]))
            if case .grazes = wildlife.deer[0].doing { hasEaten = true }
            return .zero
        }
        #expect(hasEaten)
    }

    /// Once it has looked up it has a proper look, whether there is anything left to be seen or not.
    @Test func itTakesItsTimeLooking() {
        var wildlife = some([.doe]), pictures = 0
        live(&wildlife, from: Self.middle + SIMD2(0, 35), seconds: 60) { wildlife, at in
            looks(wildlife.deer[0]) ? nil : toward(wildlife.deer[0].place, from: at, 1.4)
        }
        #expect(looks(wildlife.deer[0]))
        while looks(wildlife.deer[0]), pictures < 300 {
            wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
            pictures += 1
        }
        #expect((60...150).contains(pictures), "\(pictures) pictures")
    }

    @Test func whoIsAsleepFrightensNobody() {
        var wildlife = some([.doe, .buck])
        for _ in 0..<600 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(wildlife.deer.allSatisfy { $0.fear == 0 && !flees($0) })
    }

    // MARK: - And they go

    /// One is frightened, and a moment later they all are. The first one says so.
    @Test func ifOneGoesTheyAllGo() throws {
        var wildlife = some([.doe, .doe, .buck]), snorts = 0, times: [Double] = []
        var at = Self.middle + SIMD2(0, 60), clock = 0.0, first: Double?
        for _ in 0..<1200 {
            at += toward(Self.middle, from: at, 2.8) * Self.picture
            clock += Self.picture
            snorts += wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: at, speed: 2.8), on: Self.meadow).count
            let gone = wildlife.deer.filter(flees).count
            if gone > 0, first == nil { first = clock }
            while times.count < gone { times.append(clock) }
            if times.count == 3 { break }
        }
        #expect(times.count == 3 && snorts == 1, "\(times), \(snorts) snorts")
        let last = try #require(times.last), start = try #require(first)
        #expect(last - start < 0.8 && last > start, "\(times)")
    }

    @Test func theyGoFarAndComeToRest() {
        var wildlife = some([.doe, .doe, .buck])
        let at = live(&wildlife, from: Self.middle + SIMD2(0, 60), seconds: 60) { wildlife, at in
            wildlife.deer.contains(where: flees) ? nil : toward(Self.middle, from: at, 2.8)
        }
        live(&wildlife, from: at, seconds: 5) { _, _ in .zero }
        #expect(wildlife.deer.allSatisfy { simd_distance($0.place, at) > 40 }, "\(wildlife.deer.map { simd_distance($0.place, at) })")
        live(&wildlife, from: at, seconds: 35) { _, _ in .zero }
        #expect(wildlife.deer.allSatisfy { !flees($0) && $0.speed < 2 && simd_distance($0.place, at) > 50 })
        // They have not lost each other.
        let places = wildlife.deer.map(\.place), apart = places.flatMap { one in places.map { simd_distance(one, $0) } }.max() ?? 0
        #expect(apart < 35, "\(apart) m")
    }

    /// A fright stays with them. A minute later none of them is on its way back yet.
    @Test func aFrightStaysWithThem() {
        var wildlife = some([.doe, .doe])
        let at = live(&wildlife, from: Self.middle + SIMD2(0, 60), seconds: 60) { wildlife, at in
            wildlife.deer.contains(where: flees) ? nil : toward(Self.middle, from: at, 2.8)
        }
        live(&wildlife, from: at, seconds: 20) { _, _ in .zero }
        let rest = wildlife.deer.map(\.place)
        for _ in 0..<Int(40 / Self.picture) { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        let went = zip(rest, wildlife.deer).map { simd_distance($0, $1.place) }
        #expect(went.allSatisfy { $0 < 12 }, "\(went) m")
    }

    /// Left alone they are back in a few minutes.
    @Test func theyComeBack() {
        var wildlife = some([.doe, .doe])
        let at = live(&wildlife, from: Self.middle + SIMD2(0, 60), seconds: 60) { wildlife, at in
            wildlife.deer.contains(where: flees) ? nil : toward(Self.middle, from: at, 2.8)
        }
        _ = at
        for _ in 0..<Int(330 / Self.picture) { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(wildlife.deer.allSatisfy { simd_distance($0.place, Self.middle) < 20 }, "\(wildlife.deer.map(\.place))")
    }

    /// Somebody chops wood: they listen. A tree comes down: they are gone.
    @Test func theyHearWhatIsGoingOn() {
        var wildlife = some([.doe, .doe])
        wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
        wildlife.hear(.chopping, at: Self.middle + SIMD2(0, 40))
        wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
        #expect(wildlife.deer.allSatisfy(looks))
        for _ in 0..<600 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(!wildlife.deer.contains(where: looks))
        wildlife.hear(.chopping, at: Self.middle + SIMD2(0, 90))
        wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
        #expect(!wildlife.deer.contains(where: looks), "nobody hears an axe that far")
        wildlife.hear(.spear, at: Self.middle + SIMD2(0, 30))
        for _ in 0..<30 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(!wildlife.deer.contains(where: flees), "a spear that comes down that far off")
        wildlife.hear(.tree, at: Self.middle + SIMD2(0, 30))
        for _ in 0..<30 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(wildlife.deer.allSatisfy(flees))
    }

    /// Somebody digs: they listen to that as well, only not from as far off.
    @Test(arguments: [(18.0, true), (32, false)]) func theyHearASpade(_ away: Double, _ isHeard: Bool) {
        var wildlife = some([.doe, .doe])
        wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
        wildlife.hear(.digging, at: Self.middle + SIMD2(0, away))
        wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
        #expect(wildlife.deer.allSatisfy { looks($0) == isHeard })
        for _ in 0..<30 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(!wildlife.deer.contains(where: flees))
    }

    // MARK: - On the island

    /// **Wherever they are, a deer can be there**: never in a tree or a rock, in the sea or on a cliff. And their feet go where they look.
    @Test(arguments: 1...4) func theyAreNeverWhereNoDeerCanBe(day: Int) {
        let ground = Self.island, landing = SIMD2(240.0, 262), terrain = ground.terrain
        /// By the ground itself, and not by what they make of it.
        func isGround(_ at: SIMD2<Double>) -> Bool {
            terrain.height(atX: at.x, z: at.y) > terrain.definition.seaLevel - 0.2 && terrain.steepness(atX: at.x, z: at.y, within: 0.6) < LocomotionRules.steepest
        }
        var wildlife = Wildlife(IslandDefinition.farshore02.herds, day: day, hour: 0, on: ground), random = SeededRandom(seed: UInt64(day) &* 77)
        // Somebody who runs from one group to the next, and at them.
        var steps = [SIMD2<Double>.zero]
        for i in 0..<16 { let way = Double(i) * .pi / 8; steps.append(SIMD2(sin(way), cos(way)) * 0.7) }
        var at = landing, prey = 0, left = 0.0, wrong: [String] = [], slid = Set<Int>()
        for step in 0..<Int(150 / Self.picture) {
            let before = wildlife.deer
            left -= Self.picture
            if left < 0 { (prey, left) = (Int(random.nextDouble() * Double(before.count)), 12) }
            let way = before[prey].place - at, far = simd_length(way)
            // They come up to it from somewhere near it, or most of this would be them on their way.
            if far > 60 { at = before[prey].place - way / far * 45 }
            if far > 1 { at += way / far * 2.8 * Self.picture }
            wildlife.step(Self.picture, hour: 0.1, near: Wildlife.Somebody(place: at, speed: 2.8), on: ground)
            for (was, deer) in zip(before, wildlife.deer) {
                // It gets over a strip that is narrower than its stride.
                let isGood = steps.contains { isGround(deer.place + $0) }
                if !isGood { wrong.append("\(deer.id) is in the sea or on a cliff at \(deer.place), picture \(step)") }
                if !ground.isClear(deer.place, 0.25) { wrong.append("\(deer.id) is in something at \(deer.place), picture \(step)") }
                let went = deer.place - was.place, far = simd_length(went)
                guard far > 0.02 else { continue }
                if far > 9.5 * Self.picture { wrong.append("\(deer.id) went \(far) m in one picture") }
                // Along a trunk it slides, and turns that way at once: in one picture, but not in two.
                let isSliding = simd_dot(went / far, SIMD2(sin(deer.heading), cos(deer.heading))) < 0.7
                if isSliding, slid.contains(deer.id) { wrong.append("\(deer.id) goes sideways, picture \(step)") }
                if isSliding { slid.insert(deer.id) } else { slid.remove(deer.id) }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count): \(wrong.prefix(4))")
    }

    /// Whoever comes from one side sees them go to the other, and not past themselves.
    @Test(arguments: 1...4) func theyDoNotRunPastWhomTheyRunFrom(day: Int) {
        let ground = Self.island, landing = SIMD2(240.0, 262)
        var wildlife = Wildlife(IslandDefinition.farshore02.herds, day: day, hour: 0, on: ground), at = landing, nearest = Double.infinity, hasGone = false
        for _ in 0..<Int(45 / Self.picture) {
            let group = wildlife.deer.filter { $0.herd == 0 }
            hasGone = hasGone || group.contains(where: flees)
            let goal = group.map(\.place).reduce(.zero, +) / Double(group.count), velocity = hasGone ? .zero : toward(goal, from: at, 2.8)
            at += velocity * Self.picture
            wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: ground)
            for deer in wildlife.deer where flees(deer) { nearest = min(nearest, simd_distance(deer.place, at)) }
        }
        #expect(hasGone && nearest > 13, "\(nearest) m")
    }

    /// Whichever side somebody comes from, they go to the other one.
    @Test(arguments: 0..<8) func theyRunAwayFromWhoeverComes(side: Int) {
        var wildlife = some([.doe, .doe], day: side + 1)
        let way = Double(side) * .pi / 4
        let at = live(&wildlife, from: Self.middle + SIMD2(sin(way), cos(way)) * 50, seconds: 40) { wildlife, at in
            wildlife.deer.contains(where: flees) ? nil : toward(Self.middle, from: at, 2.8)
        }
        let before = wildlife.deer.map { simd_distance($0.place, at) }
        live(&wildlife, from: at, seconds: 3) { _, _ in .zero }
        for (was, deer) in zip(before, wildlife.deer) {
            let far = simd_distance(deer.place, at)
            #expect(far > was + 8, "\(was) m, and then \(far) m")
        }
    }

    /// And they go together, wherever the one who comes at them comes from.
    @Test(arguments: [SIMD2(240, 262), SIMD2(300, 330), SIMD2(225, 330), SIMD2(290, 300)] as [SIMD2<Double>]) func theyStayTogether(from: SIMD2<Double>) {
        for day in 1...5 {
            var wildlife = Wildlife(IslandDefinition.farshore02.herds, day: day, hour: 0, on: Self.island), at = from, hasGone = false
            for _ in 0..<Int(40 / Self.picture) {
                let group = wildlife.deer.filter { $0.herd == 0 }
                hasGone = hasGone || group.contains(where: flees)
                let velocity = hasGone ? .zero : toward(group.map(\.place).reduce(.zero, +) / 3, from: at, 2.8)
                at += velocity * Self.picture
                wildlife.step(Self.picture, hour: 0, near: Wildlife.Somebody(place: at, speed: simd_length(velocity)), on: Self.island)
            }
            let places = wildlife.deer.filter { $0.herd == 0 }.map(\.place), apart = places.flatMap { one in places.map { simd_distance(one, $0) } }.max() ?? 0
            #expect(hasGone && apart < 45, "\(apart) m apart on day \(day)")
        }
    }

    /// Whoever opens the game at noon finds them in the wood, and not where they were in the morning.
    @Test(arguments: [0.0, 0.3, 0.6, 0.8]) func theyBeginWhereTheyAreByThen(hour: Double) {
        let herds = IslandDefinition.farshore02.herds, wildlife = Wildlife(herds, day: 2, hour: hour, on: Self.island)
        for deer in wildlife.deer {
            let far = simd_distance(deer.place, herds[deer.herd].place(at: hour))
            #expect(far < 14, "\(deer.id) of herd \(deer.herd) is \(far) m away")
        }
    }

    /// A meadow may go down to the sea. They graze on it, and not in the water.
    @Test func whoGrazesHasDryFeet() {
        // Half of it is under water, and the middle of it is six metres from there.
        let shore = Ground.drawn(seaLevel: 10) { x, _ in 10 + (x - 26) * 0.06 }, ground = DeerGround(terrain: shore, cover: nil, obstacles: .none)
        var lowest = Double.infinity, nearest = Double.infinity
        for day in 1...4 {
            var wildlife = Wildlife([Herd([.doe, .doe, .doe], open: [SIMD2(35, 32)], shade: [SIMD2(35, 32)])], day: day, hour: 0, on: ground)
            for _ in 0..<Int(300 / 0.1) {
                wildlife.step(0.1, hour: 0, near: nil, on: ground)
                for deer in wildlife.deer {
                    guard case .grazes = deer.doing else { continue }
                    (lowest, nearest) = (min(lowest, shore.height(atX: deer.place.x, z: deer.place.y) - 10), min(nearest, deer.place.x - 26))
                }
            }
        }
        // They do go down to the water.
        #expect(lowest > 0.3 && nearest < 9, "\(lowest) m over the sea, \(nearest) m from it")
    }

    /// One that cannot get to where it wants to go does not push on for good. It eats what is there, and tries again later.
    @Test func whoCannotGetThereEatsWhereItIs() {
        // A ring of trunks without a gap in it, and the shade is outside.
        let fence = (0..<60).map { n in
            let way = Double(n) * .pi / 30
            return Obstacle(x: Self.middle.x + sin(way) * 9, z: Self.middle.y + cos(way) * 9, radius: 0.35)
        }
        let ground = DeerGround(terrain: Self.meadow.terrain, cover: nil, obstacles: Obstacles(fence)), noon = 0.4
        var wildlife = some([.doe]), walked = 0, longest = 0, ate = 0, pictures = 0
        for _ in 0..<Int(150 / Self.picture) {
            wildlife.step(Self.picture, hour: noon, near: nil, on: ground)
            if case .walks = wildlife.deer[0].doing { walked += 1 } else { walked = 0 }
            if case .grazes = wildlife.deer[0].doing { ate += 1 }
            (longest, pictures) = (max(longest, walked), pictures + 1)
        }
        #expect(longest < Int(25 / Self.picture), "it walked for \(Double(longest) * Self.picture) s")
        #expect(Double(ate) > Double(pictures) * 0.3, "\(ate) of \(pictures)")
    }

    // MARK: - One of them is hit

    /// Three together, and another one a good way off.
    private func four() -> Wildlife {
        Wildlife([Herd([.doe, .doe, .doe], open: [Self.middle], shade: [Self.middle]), Herd([.buck], open: [SIMD2(60, 60)], shade: [SIMD2(60, 60)])], day: 1, hour: 0, on: Self.meadow)
    }

    /// It falls there and then, and the others are away. One that is far off has heard nothing of it.
    @Test func whoIsHitFallsAndTheOthersGo() {
        var wildlife = four()
        let hunter = Self.middle + SIMD2(0, 14), was = wildlife.deer[1].place
        wildlife.strike(1, from: hunter)
        #expect(lies(wildlife.deer[1]))
        live(&wildlife, from: hunter, seconds: 0.8) { _, _ in .zero }
        #expect(flees(wildlife.deer[0]) && flees(wildlife.deer[2]) && !flees(wildlife.deer[3]))
        live(&wildlife, from: hunter, seconds: 12) { _, _ in .zero }
        #expect(lies(wildlife.deer[1]) && wildlife.deer[1].place == was)
        for n in [0, 2] { #expect(simd_distance(wildlife.deer[n].place, hunter) > 40, "\(n)") }
    }

    /// It is the others of its own group that run: another one that grazes close by goes on with that.
    @Test func anotherGroupCloseByStaysCalm() {
        var wildlife = Wildlife([Herd([.doe, .doe], open: [Self.middle], shade: [Self.middle]),
                                 Herd([.doe], open: [Self.middle + SIMD2(24, 0)], shade: [Self.middle])], day: 1, hour: 0, on: Self.meadow)
        let apart = simd_distance(wildlife.deer[0].place, wildlife.deer[2].place)
        #expect(apart < 40, "one of its own group would not run from \(apart) m either")
        wildlife.strike(0, from: Self.middle + SIMD2(0, 12))
        for _ in 0..<60 { wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow) }
        #expect(flees(wildlife.deer[1]))
        #expect(!flees(wildlife.deer[2]))
    }

    /// And there it lies, whoever comes and whatever there is to hear, and on the side that it fell on.
    @Test func whoLiesThereMindsNothing() {
        var wildlife = some([.doe])
        wildlife.strike(0, from: Self.middle + SIMD2(0, 12))
        let trunk = wildlife.deer[0].trunk
        for n in 0..<8 {
            wildlife.hear(.tree, at: Self.middle + SIMD2(sin(Double(n) * .pi / 4), cos(Double(n) * .pi / 4)) * 9)
            #expect(wildlife.deer[0].trunk == trunk, "it turns over at a noise from side \(n)")
        }
        live(&wildlife, from: Self.middle + SIMD2(0, 12), seconds: 10) { wildlife, at in
            let goal = wildlife.deer[0].place
            return simd_distance(goal, at) < 1 ? .zero : toward(goal, from: at, LocomotionRules.walkSpeed)
        }
        #expect(lies(wildlife.deer[0]))
    }

    /// One that runs goes on for a few metres while it falls, and not for ever.
    @Test func outOfARunItComesToRest() throws {
        var wildlife = some([.doe])
        live(&wildlife, from: Self.middle + SIMD2(0, 40), seconds: 40) { wildlife, at in
            wildlife.deer[0].speed > 7 ? nil : toward(wildlife.deer[0].place, from: at, LocomotionRules.walkSpeed)
        }
        try #require(wildlife.deer[0].speed > 7)
        let hit = wildlife.deer[0].place
        wildlife.strike(0, from: hit)
        live(&wildlife, from: hit, seconds: 1.5) { _, _ in .zero }
        let rest = wildlife.deer[0].place, far = simd_distance(hit, rest)
        #expect((1.0...4.5).contains(far), "\(far) m")
        live(&wildlife, from: hit, seconds: 5) { _, _ in .zero }
        #expect(wildlife.deer[0].place == rest)
    }

    /// **Where it lies it is in the way, and that is beside where it stood**: its trunk is, and its legs are not. Until it is down it is where its feet are.
    @Test(arguments: [0.0, 1.3, 2.9, 4.4]) func itIsInTheWayWhereItLies(way: Double) throws {
        var wildlife = some([.doe])
        let hunter = Self.middle + SIMD2(sin(way), cos(way)) * 12, place = wildlife.deer[0].place
        func isIn(_ at: SIMD2<Double>, _ body: Double = Obstacles.body) -> Bool {
            var solid = Obstacles.none
            solid.others = wildlife.bodies(round: hunter)
            return !solid.isClear(x: at.x, z: at.y, radius: body)
        }
        wildlife.strike(0, from: hunter)
        #expect(!wildlife.deer[0].isDown && isIn(place))
        live(&wildlife, from: hunter, seconds: DeerRules.falling - 0.1) { _, _ in .zero }
        #expect(!wildlife.deer[0].isDown && isIn(place))
        live(&wildlife, from: hunter, seconds: 0.2) { _, _ in .zero }
        try #require(wildlife.deer[0].isDown)
        let trunk = wildlife.deer[0].trunk, legs = place - (trunk.middle - place)
        for along in [-0.35, 0, 0.35] { #expect(isIn(trunk.middle + trunk.along * along), "\(along) m along it") }
        #expect(!isIn(legs) && simd_distance(trunk.middle, hunter) > simd_distance(legs, hunter), "it lies on the side that it was hit in")
        // Their boots are at its side then, and not in it: from there a hand gets to what is in it.
        let out = SIMD2(trunk.along.y, -trunk.along.x), near = stride(from: 0.0, to: 1, by: 0.01).first { !isIn(trunk.middle + out * $0) }!
        #expect((0.33...0.40).contains(near), "\(near) m from the middle of it")
        // Whoever is in the middle of that by then is not thrown aside.
        #expect(wildlife.bodies(round: trunk.middle).allSatisfy { $0.radius == 0 })
    }

    /// And it goes on lying there as it lies: one that was hit on the run does not turn over when another one of its group is hit from the other side of it.
    @Test func whoLiesThereDoesNotTurnOver() throws {
        var wildlife = four()
        let from = Self.middle + SIMD2(9, 9)
        wildlife.strike(0, from: from)
        live(&wildlife, from: from, seconds: 2) { _, _ in .zero }
        try #require(flees(wildlife.deer[1]) && flees(wildlife.deer[2]))
        wildlife.strike(1, from: from)
        live(&wildlife, from: from, seconds: DeerRules.falling + 0.1) { _, _ in .zero }
        let lies = wildlife.deer[1]
        wildlife.strike(2, from: lies.place * 2 - from)
        #expect(wildlife.deer[1].fallsLeft == lies.fallsLeft && wildlife.deer[1].trunk == lies.trunk)
    }

    /// Whoever stands between two of them is at the nearer one, and knows which of them has their spear in it. While it falls nobody is at it yet.
    @Test func theyAreAtTheNearestOne() throws {
        var wildlife = four()
        for n in [0, 2] { wildlife.strike(n, from: Self.middle + SIMD2(0, 12)) }
        #expect(wildlife.prey(from: Self.middle, speared: 2) == nil)
        live(&wildlife, from: Self.middle + SIMD2(0, 12), seconds: DeerRules.falling + 0.1) { _, _ in .zero }
        for n in [0, 2] {
            let there = wildlife.deer[n].trunk.middle, prey = try #require(wildlife.prey(from: there + SIMD2(0.3, 0), speared: 2))
            #expect(prey.id == n && prey.hasSpear == (n == 2) && simd_distance(prey.spot, there) < 1)
        }
    }

    /// Whoever takes one with them leaves the others as they are: each goes on with what it has in mind.
    @Test func theOthersGoOnAsBefore() {
        func after(_ isTaken: Bool) -> [Deer] {
            var wildlife = some([.doe, .doe, .doe])
            wildlife.strike(1, from: Self.middle + SIMD2(0, 9))
            for n in 0..<360 {
                if n == 45, isTaken { wildlife.take(1) }
                wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
            }
            return wildlife.deer.filter { $0.id != 1 }
        }
        let left = after(false), taken = after(true)
        #expect(left.count == 2 && taken.map(\.id) == left.map(\.id))
        #expect(zip(left, taken).allSatisfy { simd_distance($0.place, $1.place) < 1e-6 }, "\(left.map(\.place)) and \(taken.map(\.place))")
    }

    /// Once it has been taken there is none, and the others are who they were.
    @Test func whoIsTakenIsGone() {
        var wildlife = four()
        wildlife.strike(1, from: Self.middle)
        wildlife.take(1)
        #expect(wildlife.deer.map(\.id) == [0, 2, 3])
        live(&wildlife, from: Self.middle, seconds: 30) { _, _ in SIMD2(1, 0) }
        #expect(wildlife.deer.map(\.id) == [0, 2, 3] && wildlife.deer.map(\.herd) == [0, 0, 1])
    }

    /// **Each of the others still knows what it was about**: the two that have run come home, and the one that has heard nothing of it stays where it is.
    @Test func whoIsLeftKnowsWhereItWasGoing() {
        var wildlife = four()
        wildlife.strike(1, from: Self.middle + SIMD2(0, 14))
        live(&wildlife, from: Self.middle + SIMD2(0, 14), seconds: 12) { _, _ in .zero }
        wildlife.take(1)
        #expect([0, 1].allSatisfy { simd_distance(wildlife.deer[$0].place, Self.middle) > 40 })
        var away = 0.0
        live(&wildlife, from: SIMD2(280, 20), seconds: 200) { wildlife, _ in away = max(away, simd_distance(wildlife.deer[2].place, SIMD2(60, 60))); return .zero }
        #expect(away < 12, "the buck goes \(away) m away from its meadow")
        #expect([0, 1].allSatisfy { simd_distance(wildlife.deer[$0].place, Self.middle) < 12 })
    }

    /// The next day it is still missing. The others are where they would have been with it.
    @Test func withOneMissingTheOthersAreTheSame() {
        var all = four(), three = four()
        all.settle(day: 5, hour: 0, on: Self.meadow)
        three.settle(day: 5, hour: 0, without: [1], on: Self.meadow)
        #expect(three.deer.map(\.id) == [0, 2, 3])
        #expect(three.deer.map(\.heading) == [0, 2, 3].map { all.deer[$0].heading })
        #expect(three.deer.map(\.kind) == [.doe, .doe, .buck])
    }

    // MARK: - All day long

    /// A whole day with nobody about: they are where they are said to be, and nobody is left behind anywhere.
    @Test func leftAloneTheyKeepToTheirDay() {
        let herds = IslandDefinition.farshore02.herds
        var wildlife = Wildlife(herds, day: 3, hour: 0, on: Self.island)
        for step in 0..<Int(SessionClock.dayLength / 0.1) {
            let hour = Double(step) * 0.1 / SessionClock.dayLength
            wildlife.step(0.1, hour: hour, near: nil, on: Self.island)
            // A while after they have set out for somewhere else they are there.
            guard step % 200 == 0, herds.allSatisfy({ $0.place(at: hour) == $0.place(at: max(hour - 0.09, 0)) }) else { continue }
            for deer in wildlife.deer {
                let far = simd_distance(deer.place, herds[deer.herd].place(at: hour))
                #expect(far < 22, "\(deer.id) of herd \(deer.herd) is \(far) m away at \(hour)")
            }
        }
    }

    /// **Where somebody lives they do not come of themselves**, and nobody wakes up with one of them at the end of their bed. They are not far
    /// from there all the same.
    @Test func theyKeepAwayFromWhereSomebodyLives() {
        let herds = IslandDefinition.farshore02.herds, picture = 0.1
        for (n, herd) in herds.enumerated() {
            let home = herd.place(at: 0)
            var ground = Self.island, wildlife = Wildlife(herds, day: 1, hour: 0, on: ground)
            ground.camps = [home]
            for day in 1...6 {
                wildlife.settle(day: day, hour: 0, on: ground)
                let far = wildlife.deer.filter { $0.herd == n }.map { simd_distance($0.place, home) }
                #expect(far.allSatisfy { (DeerGround.shy...72).contains($0) }, "herd \(n) on day \(day): \(far)")
            }
            // Nor do they come there later on, or stand about for good.
            let began = wildlife.deer.map(\.place)
            var nearest = Double.infinity
            for step in 0..<Int(120 / picture) {
                wildlife.step(picture, hour: 0, near: nil, on: ground)
                guard step % 10 == 0 else { continue }
                for deer in wildlife.deer where deer.herd == n {
                    if case .walks(let goal) = deer.doing { nearest = min(nearest, simd_distance(goal, home)) } else { nearest = min(nearest, simd_distance(deer.place, home)) }
                }
            }
            #expect(nearest >= DeerGround.shy - 0.6, "herd \(n) comes as near as \(nearest) m")
            let went = zip(began, wildlife.deer).filter { $1.herd == n }.map { simd_distance($0, $1.place) }
            #expect(went.contains { $0 > 1 } && went.allSatisfy { $0 < 30 }, "herd \(n) went \(went) m")
        }
    }

    /// Somebody has built twice on the headland where a group lives, and nothing round there is far enough from both. Then it is as far off as it can be.
    @Test func betweenTwoCampsTheyKeepAsFarOffAsTheyCan() {
        let herds = IslandDefinition.farshore02.herds
        var ground = Self.island, nearest = Double.infinity
        ground.camps = [IslandDefinition.farshore02.landing!, SIMD2(184, 426), SIMD2(184, 390)]
        for day in 1...6 {
            for deer in Wildlife(herds, day: day, hour: 0, on: ground).deer { for camp in ground.camps { nearest = min(nearest, simd_distance(deer.place, camp)) } }
        }
        #expect(nearest > 24, "one of them begins its day \(nearest) m from where somebody lives")
    }

    @Test func theSameDayTwiceIsTheSame() {
        func places(_ day: Int) -> [SIMD2<Double>] {
            var wildlife = Wildlife(IslandDefinition.farshore02.herds, day: day, hour: 0, on: Self.island)
            for _ in 0..<600 { wildlife.step(0.05, hour: 0, near: nil, on: Self.island) }
            return wildlife.deer.map(\.place)
        }
        #expect(places(2) == places(2))
        #expect(places(2) != places(3))
    }

    /// They are not all doing the same thing at the same time, and each of them has its head up now and then.
    @Test func eachOfThemHasItsOwnTime() {
        var wildlife = some([.doe, .doe, .doe]), up = [0, 0, 0], different = 0, pictures = 0
        for _ in 0..<Int(120 / Self.picture) {
            wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
            let ups = wildlife.deer.map(hasItsHeadUp)
            for (i, isUp) in ups.enumerated() where isUp { up[i] += 1 }
            if Set(ups).count > 1 { different += 1 }
            pictures += 1
        }
        for one in up { #expect((0.12...0.65).contains(Double(one) / Double(pictures)), "\(one) of \(pictures)") }
        #expect(Double(different) > Double(pictures) * 0.25)
    }

    /// Nobody stands inside anybody else.
    @Test func theyKeepApart() {
        for day in 1...12 {
            var wildlife = some([.doe, .doe, .buck, .doe], day: day), nearest = Double.infinity
            for _ in 0..<Int(150 / Self.picture) {
                wildlife.step(Self.picture, hour: 0, near: nil, on: Self.meadow)
                for one in wildlife.deer { for other in wildlife.deer where other.id > one.id { nearest = min(nearest, simd_distance(one.place, other.place)) } }
            }
            #expect(nearest > 0.9, "\(nearest) m on day \(day)")
        }
    }
}
