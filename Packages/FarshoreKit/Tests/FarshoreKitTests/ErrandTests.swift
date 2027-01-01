import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How they go about what they have been asked to do with their hands: up to it, down on one
/// knee, and on to the next.
///
/// What there is to see of it on the island, on the ground and on their back, is in
/// `IslandErrandTests`.
@MainActor
struct ErrandTests {
    /// Somebody standing in a meadow, looking along +z.
    @MainActor private final class Someone {
        static let start = SIMD2(32.0, 32.0)
        static let frame = 1.0 / 30
        let player = PlayerNode(), terrain: Terrain
        var obstacles = Obstacles.none
        /// How near they came to the spot asked about, at any time.
        private(set) var nearest = Double.infinity
        /// What there was to hear of what they did, and when.
        private(set) var heard: [(what: Noise, at: Double)] = []
        var place: SIMD2<Double> { SIMD2(player.worldX, player.worldZ) }
        /// Every point of the soles of their boots, and the middle of their knees, seen from above.
        var legs: [SIMD2<Double>] {
            guard let person = player.person else { return [] }
            let joints = (turns: person.bones.map(\.simdWorldOrientation), places: person.bones.map(\.simdWorldPosition))
            let soles = person.figure.points.indices.filter { person.figure.points[$0].y < 0.02 }.map { person.figure.skin($0, joints) }
            return (soles + ["L Calf", "R Calf"].compactMap(person.figure.bone).map { joints.places[$0] }).map { SIMD2(Double($0.x), Double($0.z)) }
        }

        init(_ who: Person.Who? = .woman, on terrain: Terrain = Ground.flat()) throws {
            self.terrain = terrain
            if let who { player.wear(try #require(Person(who, in: .module))) }
            player.place(x: Self.start.x, z: Self.start.y, facing: 0, on: terrain)
        }

        /// - Returns: what their hands got to, after how many seconds, and where they were then.
        @discardableResult
        func go(_ seconds: Double, input: SIMD2<Double> = .zero, past spot: SIMD2<Double>? = nil) -> [(what: Errand, after: Double, from: SIMD2<Double>)] {
            var got: [(what: Errand, after: Double, from: SIMD2<Double>)] = []
            for i in 1...max(Int((seconds / Self.frame).rounded()), 1) {
                let before = player.errands.filter { !$0.isReached }
                player.step(input: input, heading: 0, dt: Self.frame, terrain: terrain, obstacles: obstacles)
                // One after the other, so it is the first of them that they have got to.
                got += before.prefix(before.count - player.errands.filter { !$0.isReached }.count).map { ($0, Double(i) * Self.frame, place) }
                heard += player.noises.map { ($0, Double(i) * Self.frame) }
                if let spot { nearest = min(nearest, simd_distance(place, spot)) }
            }
            return got
        }

        /// Until their hands have got to it.
        /// - Returns: how low their hips were on the way, above their feet, and the middle of their
        ///   right palm in that picture.
        func reach() throws -> (hips: Double, palm: SIMD3<Double>) {
            let person = try #require(player.person), hand = try #require(person.figure.bone("R Hand")), pelvis = try #require(person.figure.bone("Pelvis"))
            var hips = Double.infinity
            for _ in 0..<150 {
                let isThere = !go(Self.frame).isEmpty
                hips = min(hips, Double(person.bones[pelvis].simdWorldPosition.y - player.position.y))
                if isThere { return (hips, SIMD3<Double>(person.bones[hand].simdConvertPosition(SIMD3(0.095, 0.02, 0), to: nil))) }
            }
            Issue.record("they never got to it")
            return (hips, .zero)
        }
    }

    /// Something small, that far from where they stand and that way.
    private func stick(_ away: Double, _ way: Double = 0, thing: Int = 1) -> Errand {
        Errand(act: .stick, spot: Someone.start + SIMD2(sin(way), cos(way)) * away, edge: 0.15, thing: thing)
    }

    // MARK: - Up to it

    /// **Nothing comes to anybody's hands from two metres off.** They go up to it, wherever it
    /// is from them, stop where their hands reach it, and only then get down.
    @Test(arguments: Person.Who.allCases, [0.0, 1.3, -2.2, .pi]) func theyGoUpToIt(who: Person.Who, way: Double) throws {
        let someone = try Someone(who), stick = stick(2.4, way)
        someone.player.see(to: stick)
        let got = someone.go(4.5, past: stick.spot)
        #expect(got.map(\.what.thing) == [1])
        let there = try #require(got.first), away = simd_distance(there.from, stick.spot)
        #expect(abs(away - 0.15 - PlayerNode.arm) < 0.06, "\(away) from it")
        #expect(someone.nearest > 0.15 + PlayerNode.arm - 0.06, "and not over it and back: \(someone.nearest)")
        #expect((1.2...2.4).contains(there.after), "after \(there.after)")
        let looking = SIMD2(sin(someone.player.facing), cos(someone.player.facing))
        #expect(simd_dot(looking, simd_normalize(stick.spot - someone.place)) > 0.99)
        #expect(someone.player.errands.isEmpty && someone.player.person?.isBusy == false, "and up again")
    }

    /// To what is behind them, too: they turn round first, and nobody walks backwards.
    @Test(arguments: [-2.2, .pi]) func theyTurnRoundBeforeTheyGo(way: Double) throws {
        let someone = try Someone()
        someone.player.see(to: stick(2.4, way))
        var back = 0.0
        for _ in 0..<45 {
            let was = someone.place
            someone.go(Someone.frame)
            back = max(back, -simd_dot(someone.place - was, SIMD2(sin(someone.player.facing), cos(someone.player.facing))) / Someone.frame)
        }
        #expect(back < 0.05, "\(back) m/s backwards")
        #expect(simd_distance(someone.place, Someone.start) > 1, "or they have not gone anywhere")
    }

    /// **Nobody kneels among the stones of a fire**, with a boot or with a knee. A thumb takes them as
    /// near to one as they can go. From there they take a step back first, and keep looking at it.
    @Test(arguments: Person.Who.allCases, [FireKit.radius + Obstacles.body, 1.3, 2.4]) func theirLegsStayOutOfAFire(who: Person.Who, away: Double) throws {
        // Nor does anybody who roasts something over it.
        for roasts in [false, true] { try theirLegsStayOut(who, away, roasts) }
    }
    private func theirLegsStayOut(_ who: Person.Who, _ away: Double, _ roasts: Bool) throws {
        let someone = try Someone(who), fire = Someone.start + SIMD2(0, away)
        someone.obstacles = Obstacles([Obstacle(x: fire.x, z: fire.y, radius: FireKit.radius)])
        someone.player.see(to: roasts ? .roasting(.meat, on: FirePosition(id: UUID(), x: fire.x, z: fire.y)) : Errand(act: .stoke, spot: fire, edge: FireKit.radius, reach: FireKit.reach, fire: .feeds(UUID())))
        var nearest = Double.infinity, aside = 0.0, got: [Double] = [], back = 0.0, slid = 0.0, steps = 0
        for i in 1...120 {
            let was = (place: someone.place, legs: someone.legs)
            got += someone.go(Someone.frame).map { _ in Double(i) * Someone.frame }
            nearest = min(nearest, someone.legs.map { simd_distance($0, fire) }.min() ?? 0)
            aside = max(aside, abs(someone.player.facing))
            steps += someone.player.heard.feet
            guard someone.place.y < was.place.y else { continue }
            back += simd_distance(was.place, someone.place)
            slid += zip(was.legs, someone.legs).map { simd_distance($0, $1) }.min() ?? 0
        }
        #expect(nearest > FireKit.radius - 0.025, "\(FireKit.radius - nearest) m into the stones")
        #expect(got.count == 1 && (got.first ?? 9) < 2.2, "after \(got) s")
        #expect(aside < 0.02, "and they looked \(aside) away from it")
        #expect(slid <= back * 0.1, "\(back) m back, and \(slid) m of that both of their feet slid")
        // From there one of them may go down on a knee with another step.
        #expect(away > 2 || (back > 0 ? 2...3 : 0...0).contains(steps), "\(steps) feet were heard, \(back) m back")
    }

    /// For less than a step nobody gets going.
    @Test(arguments: [0.05, 0.4, 0.8]) func whatIsAtTheirFeetIsNotWalkedTo(away: Double) throws {
        let someone = try Someone(), stick = stick(away)
        someone.player.see(to: stick)
        let got = someone.go(3)
        #expect(got.count == 1 && (0.7...1.0).contains(got.first?.after ?? 0), "\(got)")
        #expect(someone.place == Someone.start)
    }

    /// And for a step they do. From where they were they reached so far that they lay on their knees.
    @Test(arguments: Person.Who.allCases, [0.82, 0.9, 1.0]) func whatIsAStepAwayTakesAStep(who: Person.Who, away: Double) throws {
        let someone = try Someone(who)
        someone.player.see(to: stick(away))
        let done = try #require(someone.go(4).first)
        let left = simd_distance(done.from, Someone.start + SIMD2(0, away))
        #expect(left < 0.8, "they reached for it over \(left) m")
    }

    /// Which way each of their boots points, from how they stand.
    private func boots(of someone: Someone) throws -> [Double] {
        let person = try #require(someone.player.person)
        return try ["L", "R"].map { side in
            let (foot, toes) = (try #require(person.figure.bone("\(side) Foot")), try #require(person.figure.bone("\(side) Toe0")))
            let way = person.bones[toes].simdWorldPosition - person.bones[foot].simdWorldPosition
            return FacingRules.left(from: someone.player.facing, to: atan2(Double(way.x), Double(way.z)))
        }
    }

    /// **They turn to it before they get down**, whichever side of them it is on, also from one thing to the next. Their boots stay where they are while they
    /// kneel, and with the rest of them turned round over those their legs were wrung.
    @Test(arguments: Person.Who.allCases, [false, true]) func theirLegsAreNotWrung(who: Person.Who, isTheNext: Bool) throws {
        func boots(_ way: Double) throws -> (at: [Double], after: Double) {
            let someone = try Someone(who)
            someone.go(0.5)
            if isTheNext { someone.player.see(to: stick(0.7, thing: 7)) }
            someone.player.see(to: stick(0.7, way))
            for i in 1...150 where someone.go(Someone.frame).contains(where: { $0.what.thing == 1 }) { return (try self.boots(of: someone), Double(i) * Someone.frame) }
            Issue.record("they never got to it")
            return ([0, 0], 0)
        }
        let ahead = try boots(0)
        for way in [0.4, 0.8, 1.6, 2.4, .pi, -0.4, -0.8, -1.6, -2.4] {
            let (at, after) = try boots(way), off = zip(at, ahead.at).map { abs(FacingRules.left(from: $1, to: $0)) }.max()!
            #expect(off < 0.55, "\(off) with something \(way) to the side")
            #expect(after < ahead.after + 1.9, "\(after) s for that")
        }
    }

    /// Whoever goes down does not go on turning to where they wanted to go.
    @Test func whoGoesDownDoesNotGoOnTurning() throws {
        let someone = try Someone()
        someone.go(1)
        someone.go(0.1, input: SIMD2(0, -1))
        let was = someone.player.facing
        someone.player.fall()
        someone.go(1.5)
        let on = abs(FacingRules.left(from: was, to: someone.player.facing))
        #expect(on > 0.05 && on < 0.8, "they went on turning by \(on)")
    }

    /// Whatever is in the way, they do not lean on it for ever: they get down where they have
    /// got to. And nobody goes into a rock for a stick, or over a cliff.
    @Test func whoCannotGetThereGetsDownWhereTheyAre() throws {
        let behind = try Someone(), stick = stick(2.4)
        behind.obstacles = Obstacles([Obstacle(x: stick.spot.x, z: stick.spot.y, radius: 1.3)])
        behind.player.see(to: stick)
        let got = behind.go(4, past: stick.spot)
        #expect(got.count == 1 && (got.first?.after ?? 9) < 2.6, "\(got)")
        #expect(behind.nearest >= 1.3 + Obstacles.body - 1e-9)

        // With a tree at their back they do not step back from a fire, either.
        let between = try Someone(), fire = Someone.start + SIMD2(0, FireKit.radius + Obstacles.body)
        between.obstacles = Obstacles([Obstacle(x: fire.x, z: fire.y, radius: FireKit.radius), Obstacle(x: 32, z: 32 - 0.31 - 0.4, radius: 0.4)])
        between.player.see(to: Errand(act: .stoke, spot: fire, edge: FireKit.radius, reach: FireKit.reach, fire: .feeds(UUID())))
        let fed = between.go(3)
        #expect(fed.count == 1 && (fed.first?.after ?? 9) < 1.7, "\(fed)")

        // And from the very middle of one there is no way back.
        let amid = try Someone()
        amid.player.see(to: Errand(act: .stoke, spot: Someone.start, edge: FireKit.radius, reach: FireKit.reach, fire: .feeds(UUID())))
        #expect(amid.go(4).count == 1 && amid.place == Someone.start)

        let above = try Someone(on: Ground.drawn { _, z in z < 33.6 ? 50 : 30 })
        above.player.see(to: stick)
        #expect(above.go(4).count == 1)
        #expect(above.player.position.y > 49.9)
    }

    /// **Whoever stands in the spring drinks from the water in front of them**, and not from the edge
    /// of it, which is behind them. A bush can be stood in as well, and is not on the level.
    @Test(arguments: Person.Who.allCases, [0.01, 0.4, 0.8, 1.3]) func whoStandsInItHasItInFrontOfThem(who: Person.Who, away: Double) throws {
        let someone = try Someone(who, on: Ground.drawn { _, z in 50 + (z - 32) * 0.3 }), spot = Someone.start + SIMD2(0, away)
        someone.player.see(to: Errand(act: .eat, spot: spot, edge: ForageField.pool, reach: Errand.Reach(into: 0.22, above: 0.05)))
        let palm = try someone.reach().palm, above = palm.y - someone.terrain.height(atX: palm.x, z: palm.z)
        #expect((0.1...0.7).contains(palm.z - Someone.start.y), "\(palm.z - Someone.start.y) m in front of them")
        #expect(simd_distance(SIMD2(palm.x, palm.z), spot) < ForageField.pool && (0...0.1).contains(above), "\(above) m above the ground, \(palm - SIMD3(spot.x, 0, spot.y))")
    }

    /// **What they left in the sea floats**, and that is where they take it. In shallow water they
    /// get down for it, and in deep water they do not: nobody kneels with their head under.
    @Test(arguments: Person.Who.allCases, [0.2, 0.6, 1.1]) func whatFloatsIsTakenOffTheWater(who: Person.Who, deep: Double) throws {
        let someone = try Someone(who, on: Ground.drawn(seaLevel: 50 + deep) { _, _ in 50 })
        someone.player.see(to: Errand(act: .gather, spot: Someone.start + SIMD2(0, 1.4), edge: Heap.edge, reach: Heap.reach))
        let (hips, palm) = try someone.reach()
        #expect(abs(palm.y - 50 - deep - Heap.reach.above) < 0.04, "\(palm.y - 50 - deep) m above the water")
        #expect(deep < 0.3 ? hips < 0.5 : hips > 0.7, "their hips were at \(hips) m, in \(deep) m of water")
        #expect(someone.go(3).isEmpty && someone.player.errands.isEmpty, "and that is it")
    }

    // MARK: - More than one thing

    /// They are asked faster than anybody can bend down. They go from one to the other, and are
    /// at each of them when they take it.
    @Test func oneThingAfterTheOther() throws {
        let someone = try Someone(), all = [stick(2.2, 0.2, thing: 1), stick(2.0, 1.8, thing: 2), stick(1.0, -1.5, thing: 3)]
        for stick in all { someone.player.see(to: stick) }
        let got = someone.go(12)
        #expect(got.map(\.what.thing) == [1, 2, 3])
        for (there, stick) in zip(got, all) { #expect(simd_distance(there.from, stick.spot) < 0.15 + PlayerNode.arm + 0.26) }
        #expect((got.last?.after ?? 99) < 8, "\(got.map(\.after))")
        #expect(someone.player.errands.isEmpty)
    }

    /// Another stick on the same fire, another mouthful from the same spring: they are down
    /// there already, and it only takes as long as their hands do.
    @Test(arguments: Person.Who.allCases) func theSameAgainIsDoneThereAndThen(who: Person.Who) throws {
        let someone = try Someone(who), fire = Errand(act: .stoke, spot: Someone.start + SIMD2(0, 1.3), edge: 0.8)
        someone.player.see(to: fire)
        #expect(someone.go(1.1).count == 1)
        for _ in 0..<2 {
            someone.player.see(to: fire)
            let again = someone.go(Hands.least(for: .stoke) + 0.1)
            #expect(again.count == 1, "\(again.map(\.after))")
        }
        #expect(someone.place == Someone.start)
        #expect(someone.go(3).isEmpty && someone.player.errands.isEmpty)
    }

    /// Whoever taps twenty times has drunk twenty times as far as the rules go. They are not seen
    /// to go down to the water for each of those, or they would be at it for a quarter of a minute.
    @Test func whatTheyAreOnTheirWayToTheyDoNotGoToTwice() throws {
        let someone = try Someone(), spring = Errand(act: .eat, spot: Someone.start + SIMD2(0, 1.5), edge: ForageField.pool, thing: 9)
        for _ in 0..<20 { someone.player.see(to: spring) }
        #expect(someone.player.errands.count == 1)
        #expect(someone.go(1).count == 1)
        // They have had that one, so this is another.
        for _ in 0..<20 { someone.player.see(to: spring) }
        #expect(someone.player.errands.count == 2)
        #expect(someone.go(4).count == 1 && someone.player.errands.isEmpty)
    }

    // MARK: - One stone after the other

    private static let place = FirePosition(id: UUID(), x: Someone.start.x, z: Someone.start.y + 1.3)

    /// What is on their back of what they had, or are getting, each time that it changes.
    private func load(of errand: Errand, had carried: Stock) -> [Stock] {
        var errand = errand, load = [carried - errand.missing]
        for i in 0...200 {
            _ = errand.go(on: Double(i) / 200)
            if load.last != carried - errand.missing { load.append(carried - errand.missing) }
        }
        return load
    }

    /// **What a fire takes goes off their back one after the other**, the stones and then the sticks.
    /// All of it is there until their hands are at it.
    @Test func whatAFireTakesGoesOneByOne() {
        let price = FireRules.price, laying = Errand.laying(Self.place, for: price), all = load(of: laying, had: Stock(wood: 1, stone: 2))
        let stones = (0...price.stone).map { Stock(wood: 1 + price.wood, stone: 2 + price.stone - $0) }
        #expect(all == stones + (1...price.wood).map { Stock(wood: 1 + price.wood - $0, stone: 2) }, "\(all)")
        // The first stone is down as soon as their hand is.
        var there = laying
        _ = there.go(on: 0)
        #expect(there.missing == Stock(stone: 1) - price)
    }

    /// And what comes back of one comes the same way, as far as they have room for it.
    @Test(arguments: [5, 2, 0]) func whatComesOfAFireComesOneByOne(stones: Int) {
        let clearing = Errand.clearing(Hearth(Self.place, left: 100), for: Stock(stone: stones)), all = load(of: clearing, had: Stock(wood: 3, stone: 1 + stones))
        #expect(all == (0...stones).map { Stock(wood: 3, stone: 1 + $0) }, "\(all)")
    }

    /// **Each of them is heard once**, however long a picture is: every stone, the wood, and then the
    /// flames. One that is put out hisses first, unless it was cold.
    @Test(arguments: [1.0 / 60, 1.0 / 30, 0.1, 9]) func eachOfThemIsHeardOnce(every seconds: Double) {
        func heard(_ errand: Errand) -> [Noise] {
            var errand = errand, heard: [Noise] = []
            for time in stride(from: 0, to: Laying.seconds, by: seconds) { heard += errand.go(on: time / Laying.seconds) }
            heard += errand.go(on: 1)
            #expect(errand.go(on: 1).isEmpty)
            return heard
        }
        let stones = Array(repeating: Noise.clack, count: Laying.stones.count)
        let laid = heard(.laying(Self.place, for: FireRules.price)), cleared = heard(.clearing(Hearth(Self.place, left: 100), for: .none)), cold = heard(.clearing(Hearth(Self.place, left: 0), for: .none))
        #expect(Set(laid) == [.clack, .wood, .light] && laid.filter { $0 == .clack } == stones && laid.count == stones.count + 2 && laid.last == .light, "\(laid)")
        #expect(Set(cleared) == [.hiss, .wood, .clack] && cleared.count == stones.count + 2 && cleared.first == .hiss, "\(cleared)")
        #expect(cold == cleared.filter { $0 != .hiss }, "\(cold)")
    }

    /// **They are heard as their hands do it**: the first stone when it has come down, the wood when
    /// the first of that has, and the flames when they are done.
    @Test func itIsHeardAsTheirHandsDoIt() throws {
        let someone = try Someone(), laying = Errand.laying(Self.place, for: FireRules.price)
        someone.player.see(to: laying)
        let start = try #require(someone.go(5).first).after, down = (Laying.stones + [Laying.wood[0]]).map { $0 + Laying.fall } + [Laying.seconds]
        #expect(someone.heard.count == down.count)
        for ((what, at), wanted) in zip(someone.heard, down.sorted()) { #expect(abs(at - start - wanted) < 0.04, "\(what) after \(at - start), and it is there after \(wanted)") }
        #expect(someone.player.errands.isEmpty)
    }

    /// Whoever walks off while they are at it has the rest of it all the same, and hears it there and
    /// then. What there was already is not heard again.
    @Test(arguments: [0.4, 1.9, 3.0]) func whoWalksOffHearsTheRestOfItAtOnce(after seconds: Double) throws {
        let someone = try Someone(), laying = Errand.laying(Self.place, for: FireRules.price)
        someone.player.see(to: laying)
        someone.go(seconds)
        let before = someone.heard.count
        someone.go(Someone.frame, input: SIMD2(0, -1))
        #expect(someone.heard.count == Laying.stones.count + 2 && (seconds < 1) == (before == 0), "\(before) of \(someone.heard)")
        #expect(someone.player.errands.isEmpty)
        someone.go(1, input: SIMD2(0, -1))
        #expect(someone.heard.count == Laying.stones.count + 2)
    }

    // MARK: - An axe

    /// **An axe is made right where they are**, whichever way they look: nobody takes a step for it, or turns
    /// round. What it takes is on their back until they take it down. Then there is the stick to be heard, the
    /// stone, and the cord every time that it goes round, as their hands do it.
    @Test(arguments: Person.Who.allCases) func anAxeIsMadeRightHere(who: Person.Who) throws {
        let someone = try Someone(who), player = someone.player, place = SIMD2(30.0, 35.0)
        player.place(x: place.x, z: place.y, facing: 1.1, on: someone.terrain)
        player.see(to: .making(.axe))
        #expect(someone.go(0.3).isEmpty && player.errands.first?.missing == .none - Tool.axe.price, "it is on their back still")
        #expect(someone.go(0.3).isEmpty && player.errands.first?.missing == Stock.none, "they have taken it down")
        let start = try #require(someone.go(5).first).after
        var wanted: [(what: Noise, at: Double)] = [(.wood, 0), (.clack, Making.stone)]
        for pull in Making.pulls { wanted.append((.cord, pull)) }
        #expect(someone.heard.map(\.what) == wanted.map(\.what))
        for (heard, wanted) in zip(someone.heard, wanted) { #expect(abs(heard.at - start - wanted.at) < 0.04, "\(heard.what) after \(heard.at - start) s") }
        #expect(someone.place == place && abs(player.facing - 1.1) < 1e-6 && player.errands.isEmpty)
    }

    /// Whoever walks off in the middle of it has it all the same: the rest of it is heard there and then, and it is
    /// on their back before they have gone far.
    @Test(arguments: [0.4, 1.9, 3.0]) func whoWalksOffIsDoneWithTheirAxeOnTheWay(after seconds: Double) throws {
        let someone = try Someone(), all = 2 + Making.pulls.count
        someone.player.see(to: .making(.axe))
        someone.go(seconds)
        let before = someone.heard.count
        someone.go(Someone.frame * 2, input: SIMD2(0, -1))
        #expect(someone.heard.count == all && (seconds < 1) == (before == 0), "\(before) of \(someone.heard)")
        someone.go(1.2, input: SIMD2(0, -1))
        #expect(someone.heard.count == all && someone.player.errands.isEmpty && someone.player.person?.hands?.isAtWork == false)
        #expect(simd_distance(someone.place, Someone.start) > 2, "they go where they are pushed")
    }

    // MARK: - A deer

    /// One that lies there, with its belly to the west: its legs are at its place, and the rest of it beside that.
    private static let deer: Deer = {
        var deer = Deer(id: 7, kind: .doe, herd: 0, place: SIMD2(32, 36), heading: 0, doing: .falls(9))
        deer.minds = SIMD2(40, 36)
        return deer
    }()

    /// They kneel beside it on the side of it that they come from, as near to its middle as they are, and with none of them in it.
    @Test(arguments: [-1.0, 1], [-0.9, -0.05, 0, 0.9]) func besideADeer(side: Double, ahead: Double) throws {
        let trunk = Self.deer.trunk, out = SIMD2(trunk.along.y, -trunk.along.x) * side
        let errand = Errand.carving(Self.deer, from: trunk.middle + out * 1.6 + trunk.along * ahead, on: Ground.flat(), among: .none), stand = try #require(errand.stand)
        #expect(abs(simd_dot(stand - trunk.middle, out) - Deer.Trunk.thick - PlayerNode.arm) < 0.01, "\(stand)")
        for spot in [stand, errand.spot] { #expect(abs(simd_dot(spot - trunk.middle, trunk.along) - min(max(ahead, -0.08), 0.08)) < 0.01, "\(spot)") }
        #expect(abs(simd_dot(errand.spot - trunk.middle, out)) < 0.01)
    }

    /// If there is no room there, because of a tree or because it is too steep, they do it from where they get to, and not from its other side: it is in their way.
    @Test(arguments: [false, true]) func besideADeerWithNoRoom(isSteep: Bool) throws {
        let trunk = Self.deer.trunk, out = SIMD2(trunk.along.y, -trunk.along.x), there = trunk.middle + out * (Deer.Trunk.thick + PlayerNode.arm)
        let terrain = isSteep ? Ground.drawn(seaLevel: 2) { x, _ in 50 + max((x - trunk.middle.x) * out.x - 0.6, 0) * 4 } : Ground.flat(), tree = Obstacles(isSteep ? [] : [Obstacle(x: there.x, z: there.y, radius: 0.1, top: 9)])
        #expect(Errand.carving(Self.deer, from: trunk.middle + out * 1.6, on: terrain, among: tree).stand == nil)
        #expect(Errand.carving(Self.deer, from: trunk.middle - out * 1.6, on: terrain, among: tree).stand != nil)
    }

    /// **Whoever was offered it gets it**: with no room beside it, and with something on the way there that they do not get past, they do it from where they get to.
    @Test(arguments: [false, true]) func whateverIsInTheWayTheyGetToADeer(isOnTheWay: Bool) throws {
        let someone = try Someone(), trunk = Self.deer.trunk, out = SIMD2(trunk.along.y, -trunk.along.x), from = trunk.middle + out * 1.95
        let body = [-0.22, 0, 0.22].map { Obstacle(x: trunk.middle.x + trunk.along.x * $0, z: trunk.middle.y + trunk.along.y * $0, radius: 0.12, top: 0.3) }
        let wall = (isOnTheWay ? [-0.5, 0, 0.5] : [0]).map { (along: Double) -> Obstacle in
            let at = trunk.middle + out * (isOnTheWay ? 1.36 : 0.9) + trunk.along * along
            return Obstacle(x: at.x, z: at.y, radius: 0.3, top: 9)
        }
        someone.obstacles = Obstacles(body + wall)
        someone.player.place(x: from.x, z: from.y, facing: 0, on: someone.terrain)
        let errand = Errand.carving(Self.deer, from: from, on: someone.terrain, among: someone.obstacles)
        #expect((errand.stand != nil) == isOnTheWay)
        someone.player.see(to: errand)
        for _ in 0..<200 where someone.player.prey == nil { someone.go(Someone.frame) }
        #expect(someone.player.prey == .deer(7), "they never have their hands on it")
        #expect(simd_distance(someone.place, trunk.middle) < 2, "\(someone.place)")
    }

    // MARK: - A piece of meat

    /// **Roasting is heard as it is seen**: a stick out of the bundle, fat in the flames for as long as the meat is over them, every
    /// bite, and the stick going back to the others. There is no fat in a root, and hardly anything drips out of it.
    @Test(arguments: Person.Who.allCases, [Supply.meat, .root]) func roastingIsHeardAsItIsSeen(who: Person.Who, food: Supply) throws {
        let someone = try Someone(who)
        someone.player.see(to: .roasting(food, on: Self.place))
        let start = try #require(someone.go(14).first).after
        var wanted: [(what: Noise, at: ClosedRange<Double>)] = [(.wood, -0.04...0.04)]
        for _ in 0..<(food == .root ? 2 : 5) { wanted.append((.sizzle, Roasting.over)) }
        for bite in Roasting.bites { wanted.append((.bite, (bite - 0.14)...bite)) }
        wanted.append((.wood, (Roasting.seconds - 0.04)...(Roasting.seconds + 0.04)))
        #expect(someone.heard.map(\.what) == wanted.map(\.what))
        for (heard, wanted) in zip(someone.heard, wanted) { #expect(wanted.at.contains(heard.at - start), "\(heard.what) after \(heard.at - start) s") }
        #expect(someone.player.errands.isEmpty)
    }

    /// **Whoever walks off takes it out of the flames**, and there is nothing more of that to be heard. The stick goes back to the others all the same.
    @Test(arguments: [2.9, 4.0, 6.0]) func whoWalksOffTakesItOutOfTheFlames(after seconds: Double) throws {
        let someone = try Someone()
        someone.player.see(to: .roasting(.meat, on: Self.place))
        #expect(someone.go(seconds).count == 1)
        let before = someone.heard.count
        #expect(before > 0 && before < Roasting.drips.count + 2)
        someone.go(2, input: SIMD2(0, -1))
        #expect(someone.heard.dropFirst(before).map(\.what) == [.wood] && someone.player.errands.isEmpty, "\(someone.heard)")
    }

    /// Whoever had not got to it yet has eaten it as well. That is all there is to be heard of it.
    @Test func inPassingItIsOnlyEaten() throws {
        let someone = try Someone()
        someone.player.see(to: .roasting(.meat, on: Self.place))
        #expect(someone.go(0.3).isEmpty)
        someone.go(2, input: SIMD2(0, -1))
        #expect(Set(someone.heard.map(\.what)) == [.bite] && Set(someone.heard.map(\.at)).count == 1 && someone.player.errands.isEmpty, "\(someone.heard)")
    }

    // MARK: - Off again

    /// Nobody is ever kept from walking off. What they had not got to yet they take in passing.
    @Test(arguments: [0.1, 0.5, 1.4]) func aPushTakesTheRestInPassing(after seconds: Double) throws {
        let someone = try Someone()
        for stick in [stick(2.2, thing: 1), stick(2.0, 1.8, thing: 2)] { someone.player.see(to: stick) }
        #expect(someone.go(seconds).isEmpty, "or this is about something else")
        let was = someone.place, got = someone.go(1, input: SIMD2(1, 0))
        #expect(got.map(\.what.thing) == [1, 2] && got.allSatisfy { $0.after == Someone.frame })
        #expect(someone.player.errands.isEmpty && someone.player.person?.isBusy == false)
        #expect(someone.place.x < was.x - 2, "they go where they are pushed")
    }

    /// What their hands have been at is not taken twice.
    @Test func aPushDoesNotTakeItAgain() throws {
        let someone = try Someone()
        someone.player.see(to: stick(0.6))
        #expect(someone.go(1.1).count == 1)
        #expect(someone.go(1, input: SIMD2(1, 0)).isEmpty)
    }

    // MARK: - Digging

    /// Somebody with a spade who has been asked for two strokes, one from where they stand and then one from so far off there. They face
    /// both of them as they do on the island, and the earth goes on beyond.
    private func digger(_ who: Person.Who = .woman, then off: SIMD2<Double> = SIMD2(0, 3), on terrain: Terrain = Ground.flat()) throws -> (someone: Someone, dig: Dig) {
        let someone = try Someone(who, on: terrain), person = try #require(someone.player.person), island = try #require(Handy.island)
        let harness = try #require(Harness(island, on: person, in: .module)), way = SIMD2(sin(DiggingRules.aside), cos(DiggingRules.aside))
        harness.show(.none, tools: [.spade])
        person.harness = harness
        let dig = Dig(strokes: [SIMD2.zero, off].map { Someone.start + $0 }.map {
            Dig.Stroke(stand: $0, into: $0 + way * DiggingRules.ahead, onto: $0 + way * (DiggingRules.ahead + DiggingRules.beyond))
        }, points: [])
        someone.player.see(to: .digging(dig))
        return (someone, dig)
    }

    /// **At the next place they begin anew.** Wherever it was that they have dug before, they do not reach back for it.
    @Test(arguments: Person.Who.allCases) func atTheNextPlaceTheyBeginAnew(who: Person.Who) throws {
        /// Where the blade is in their own space, as it goes in there and in every picture before that, the last one first.
        func blades(_ off: SIMD2<Double>) throws -> [SIMD3<Float>] {
            let (someone, dig) = try digger(who, then: off), player = someone.player, person = try #require(player.person), spade = try #require(person.harness).spade
            var blades: [SIMD3<Float>] = [], hits = 0
            for _ in 0..<600 where hits < 2 {
                someone.go(Someone.frame)
                blades.append(person.node.simdConvertPosition(simd_make_float3(spade.simdWorldTransform * SIMD4(Spade.load, 1)), from: nil))
                if player.heard.hasStruck { hits += 1 }
            }
            try #require(hits == 2 && simd_distance(someone.place, dig.strokes[1].stand) < 0.2, "\(hits) strokes, the last one from \(someone.place)")
            return blades.reversed()
        }
        let (ahead, aside) = (try blades(SIMD2(0, 3)), try blades(SIMD2(2.2, 0)))
        // Half a second and a bit: the blade is up in front of them by then, and comes down.
        let apart = (0..<18).map { simd_distance(ahead[$0], aside[$0]) }
        #expect(apart.max() ?? 9 < 0.12, "\(who): \(apart)")
    }

    /// **Whoever cannot get to the next place for it leaves it at that.** From where they are the blade would go in somewhere else.
    @Test func whoCannotGetToTheNextPlaceDigsNoMore() throws {
        let (someone, dig) = try digger(), player = someone.player, there = dig.strokes[1].stand
        for _ in 0..<300 where player.errands.first?.digs?.isOnTheWay != true { someone.go(Someone.frame) }
        try #require(player.errands.first?.digs?.isOnTheWay == true, "they do not go there")
        someone.obstacles = Obstacles([Obstacle(x: there.x, z: there.y, radius: 1)])
        var strokes = 0
        for _ in 0..<240 {
            someone.go(Someone.frame)
            if player.heard.hasStruck { strokes += 1 }
        }
        #expect(strokes == 0 && player.errands.isEmpty, "\(strokes) more from \(someone.place)")
        #expect(simd_distance(someone.place, there) > 1)
    }

    /// As they throw they look at where the earth goes, **however high the ground is there**.
    @Test(arguments: Person.Who.allCases) func theyLookUpAndDownASlopeAsTheyThrow(who: Person.Who) throws {
        /// How far up they look as the earth leaves the blade, when the ground where it goes is so much higher than where they stand.
        func up(_ rise: Double) throws -> Float {
            let (someone, _) = try digger(who, on: Ground.drawn { x, z in 50 + rise * min(max(hypot(x - 32, z - 32) - 1.5, 0), 1) })
            let person = try #require(someone.player.person), head = person.bones[try #require(person.figure.bone("Head"))]
            let ease = head.simdWorldOrientation.inverse * person.node.simdWorldOrientation
            for _ in 0..<120 where !someone.player.heard.hasStruck { someone.go(Someone.frame) }
            someone.go(0.8)
            return asin((head.simdWorldOrientation * ease).act(SIMD3(0, 0, 1)).y)
        }
        let (down, level, high) = (try up(-1), try up(0), try up(1))
        #expect(down < level - 0.1 && level < high - 0.1, "\(who): \(down), \(level), \(high)")
    }

    // MARK: - The end of it

    /// Whoever goes down, or is put somewhere else, has nothing left to do there.
    @Test(arguments: [true, false]) func thatIsTheEndOfIt(byFalling isFalling: Bool) throws {
        let someone = try Someone()
        for stick in [stick(2.2, thing: 1), stick(2.0, 1.8, thing: 2)] { someone.player.see(to: stick) }
        someone.go(0.4)
        if isFalling { someone.player.fall() } else { someone.player.place(x: 20, z: 20, on: someone.terrain) }
        let was = someone.place
        #expect(someone.player.errands.isEmpty)
        #expect(someone.go(3).isEmpty)
        #expect(simd_distance(someone.place, was) < 0.25)
    }

    /// Nobody to be seen is nobody to wait for.
    @Test func withoutAFigureItIsDoneAllTheSame() throws {
        let someone = try Someone(nil)
        var stick = stick(2.4)
        stick.noises = [(.wood, 0), (.light, 1)]
        someone.player.see(to: stick)
        let got = someone.go(3)
        #expect(got.map(\.what.thing) == [1] && someone.player.errands.isEmpty)
        #expect(someone.heard.map(\.what) == [.wood, .light])
        // It is over as soon as it begins, and they come to a stop the sooner.
        #expect(abs(simd_distance(someone.place, stick.spot) - 0.15 - PlayerNode.arm) < 0.1)

        let maker = try Someone(nil)
        maker.player.see(to: .making(.axe))
        maker.go(0.1)
        #expect(maker.player.errands.isEmpty && Set(maker.heard.map(\.what)) == [.wood, .clack, .cord] && maker.place == Someone.start)
    }
}
