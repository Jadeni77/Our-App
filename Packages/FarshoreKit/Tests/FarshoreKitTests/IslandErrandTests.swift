import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What there is to see of it when something is taken, or a fire is laid, fed or put out: on the
/// ground until their hands are there, on their back when they are done, and in one place in every
/// picture.
///
/// How they get to it is in `ErrandTests`.
@MainActor
struct IslandErrandTests: DrivesAnIsland {
    /// An island with somebody on it who has something on their back, run frame by frame.
    @MainActor private final class Isle {
        let engine: IslandEngine, terrain: Terrain, forage: [ForagePoint], harness: Harness
        private let renderer = SCNRenderer(device: nil, options: nil)
        private var time = 1.0
        var place: SIMD2<Double> { SIMD2(engine.player.worldX, engine.player.worldZ) }
        /// Whether there is something in their hand for everybody to see.
        var isHolding: Bool { engine.player.person?.hands?.thing.map { $0.parent != nil && !$0.isHidden && $0.geometry != nil } == true }
        /// How far each of their hands is from the middle of something, across the ground, and
        /// how high over it.
        func hands(from spot: SIMD2<Double>) -> [(away: Double, above: Double)] {
            guard let person = engine.player.person else { return [] }
            return ["R Finger1", "L Finger1"].compactMap { person.figure.bone($0) }.map { bone in
                let at = person.bones[bone].simdWorldPosition
                return (simd_distance(SIMD2(Double(at.x), Double(at.z)), spot), Double(at.y) - terrain.height(atX: Double(at.x), z: Double(at.z)))
            }
        }
        /// How much is left in the fire at home as far as anybody can see.
        var fuel: Double { engine.seen.first?.left ?? 0 }

        init(_ engine: IslandEngine, _ terrain: Terrain, _ forage: [ForagePoint]) throws {
            (self.engine, self.terrain, self.forage) = (engine, terrain, forage)
            harness = try #require(engine.player.person?.harness)
            for _ in 0...IslandEngine.framesUnseen { frame() }
        }

        func frame() {
            engine.renderer(renderer, updateAtTime: time)
            time += 1.0 / 30
        }

        /// Beside it, that far off, with nothing in between.
        func stand(_ away: Double, from spot: SIMD2<Double>) throws {
            func place(_ way: Double, _ off: Double) -> SIMD2<Double> { spot - SIMD2(sin(way), cos(way)) * off }
            func isOpen(_ way: Double) -> Bool {
                stride(from: FireKit.radius + 0.5, through: away + 0.2, by: 0.1).allSatisfy { (off: Double) -> Bool in
                    let at = place(way, off)
                    return engine.obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body)
                }
            }
            let ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1), way = try #require(ways.first(where: isOpen)), at = place(way, away)
            engine.player.place(x: at.x, z: at.y, facing: way, on: terrain)
            frame()
        }

        /// What there is to see, and what comes after it, for so long.
        func watch<What: Equatable>(_ seconds: Double, _ look: () -> What) -> [What] {
            var seen = [look()]
            for _ in 0..<Int(seconds * 30) {
                frame()
                if look() != seen.last { seen.append(look()) }
            }
            return seen
        }

        /// Frame by frame until that is so.
        /// - Returns: after how many seconds, or `nil` if it never was.
        func wait(_ seconds: Double = 5, until isSo: () -> Bool) -> Double? {
            for i in 1...Int(seconds * 30) {
                frame()
                if isSo() { return Double(i) / 30 }
            }
            return nil
        }
    }

    private func isle(with stock: Stock = Stock(wood: 2, stone: 3), heard: Heard? = nil) throws -> Isle {
        let terrain = try island()
        return try Isle(makeEngine(terrain, camp: try camp(with: stock), isDressed: true, heard: heard), terrain, forage(on: terrain))
    }

    /// One with nothing else in reach on the way to it.
    private func lone(_ kind: ForagePoint.Kind, on isle: Isle) throws -> ForagePoint {
        try #require(isle.forage.first { point in
            point.kind == kind && !isle.forage.contains { $0.id != point.id && hypot($0.x - point.x, $0.z - point.z) < 5 }
        })
    }

    /// **It never comes to them through the air.** From two steps off it lies where it lay
    /// until they have gone up to it and got down, and only when their hands are done with it is
    /// it on their back.
    @Test(arguments: Supply.allCases) func itLiesThereUntilTheirHandsAreThere(_ supply: Supply) throws {
        let isle = try isle(), had = isle.harness.shown, thing = try lone(.loose(supply), on: isle), spot = SIMD2(thing.x, thing.z)
        #expect(had == Stock(wood: 2, stone: 3))
        try isle.stand(2.3, from: spot)
        isle.engine.ask(.take(thing))
        isle.frame()
        #expect(isle.engine.driver.belongings.carried == had + .one(supply), "it is theirs all the same")
        #expect(isle.engine.forageNodes.isHidden(id: thing.id) == false && isle.harness.shown == had)
        let gone = try #require(isle.wait { isle.engine.forageNodes.isHidden(id: thing.id) == true })
        #expect(simd_distance(isle.place, spot) < 0.75 && (1.2...2.5).contains(gone), "gone after \(gone), from \(isle.place - spot)")
        #expect(isle.harness.shown == had, "it is in their hands")
        let kept = try #require(isle.wait { isle.harness.shown == had + .one(supply) })
        let act = supply == .wood ? Person.Act.stick : .stone, away = try #require(Hands.away(for: act))
        #expect(abs(kept - away) < 0.05, "on their back after \(kept), and it is meant to be \(away)")
    }

    /// **It is in one place in every picture**: on the ground, in their hand, on their back.
    /// Never in two of them, and never gone.
    @Test(arguments: Supply.allCases) func itIsInOnePlaceInEveryPicture(_ supply: Supply) throws {
        let isle = try isle(), had = isle.harness.shown, thing = try lone(.loose(supply), on: isle)
        try isle.stand(1.6, from: SIMD2(thing.x, thing.z))
        isle.engine.ask(.take(thing))
        let seen = isle.watch(5) { [isle.engine.forageNodes.isHidden(id: thing.id) == false, isle.isHolding, isle.harness.shown == had + .one(supply)] }
        #expect(seen == [[true, false, false], [false, true, false], [false, false, true]], "\(seen)")
    }

    /// And the other way about: a stick for the fire comes off their back into their hand, and
    /// the fire has it when the hand has it no more.
    @Test func aStickForTheFireIsInOnePlaceInEveryPicture() throws {
        let isle = try isle(), had = isle.harness.shown, home = try #require(isle.engine.fires.first)
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 300, isNight: false, now: Date())
        try isle.stand(2.4, from: SIMD2(home.x, home.z))
        let left = isle.fuel
        isle.engine.ask(.feed(home.id))
        let seen = isle.watch(5) { [isle.harness.shown == had, isle.isHolding, isle.fuel > left] }
        #expect(seen == [[true, false, false], [false, true, false], [false, false, true]], "\(seen)")
        #expect(isle.harness.shown == had - .one(.wood))
    }

    /// Off again before their hands were there: they have it, and it is not left lying.
    @Test func whatIsTakenInPassingIsOnTheirBackAtOnce() throws {
        let isle = try isle(), had = isle.harness.shown, stick = try lone(.loose(.wood), on: isle)
        try isle.stand(2.3, from: SIMD2(stick.x, stick.z))
        isle.engine.ask(.take(stick))
        for _ in 0..<8 { isle.frame() }
        #expect(isle.engine.forageNodes.isHidden(id: stick.id) == false)
        isle.engine.write { $0.input = SIMD2(0, -1) }
        isle.frame()
        #expect(isle.engine.forageNodes.isHidden(id: stick.id) == true && isle.harness.shown == had + .one(.wood))
    }

    /// Off with it in their hand. They put it where it belongs as they go, and nobody has to wait
    /// for that.
    @Test(arguments: Supply.allCases) func whoWalksOffWithItPutsItAwayAsTheyGo(_ supply: Supply) throws {
        let isle = try isle(), had = isle.harness.shown, thing = try lone(.loose(supply), on: isle)
        try isle.stand(0.6, from: SIMD2(thing.x, thing.z))
        isle.engine.ask(.take(thing))
        #expect(isle.wait { isle.isHolding } != nil)
        let was = isle.place
        isle.engine.write { $0.input = SIMD2(0, -1) }
        let seen = isle.watch(2) { [isle.isHolding, isle.harness.shown == had + .one(supply)] }
        #expect(seen == [[true, false], [false, true]], "\(seen)")
        #expect(simd_distance(isle.place, was) > 4)
    }

    /// Whoever passes out, wakes somewhere else or is somebody else has nothing in their hand.
    @Test(arguments: ["falls", "is put somewhere else", "is somebody else"]) func nothingStaysInAHandThatIsDone(who what: String) throws {
        let isle = try isle(), stick = try lone(.loose(.wood), on: isle)
        try isle.stand(0.6, from: SIMD2(stick.x, stick.z))
        isle.engine.ask(.take(stick))
        #expect(isle.wait { isle.isHolding } != nil)
        let hand = try #require(isle.engine.player.person?.hands?.thing), player = isle.engine.player
        switch what {
        case "falls": player.fall()
        case "is put somewhere else": player.place(x: isle.place.x + 3, z: isle.place.y, on: isle.terrain)
        default: player.wear(try #require(Person(.man, in: .module)))
        }
        for _ in 0..<3 { isle.frame() }
        #expect(!isle.isHolding)
        #expect(!sequence(first: hand, next: \.parent).contains { $0 === isle.engine.scene.rootNode }, "it is still somewhere on the island")
    }

    /// A stick and a stone that are both in reach, asked for faster than anybody bends down. Each
    /// goes when they are at it, and is on their back when they are done with it.
    @Test func twoAskedForAtOnceGoOneByOne() throws {
        let isle = try isle(), loose = isle.forage.filter { $0.supply != nil }
        let found = loose.lazy.compactMap { one -> SIMD2<Double>? in
            guard let other = loose.first(where: { $0.id > one.id && hypot($0.x - one.x, $0.z - one.z) < ProximityRules.reachDistance * 1.9 }) else { return nil }
            let middle = SIMD2(one.x + other.x, one.z + other.z) / 2
            return isle.engine.obstacles.isClear(x: middle.x, z: middle.y, radius: 1.6) ? middle : nil
        }.first
        let middle = try #require(found), had = isle.harness.shown
        isle.engine.player.place(x: middle.x, z: middle.y, on: isle.terrain)
        isle.frame()
        var asked: [Int] = []
        for _ in 0..<2 {
            let offer = try #require(isle.engine.driver.offer)
            asked.append(offer.id)
            isle.engine.ask(.take(offer))
            // It is taken in the one frame, and the button is about the other from the next on.
            for _ in 0..<2 { isle.frame() }
        }
        #expect(isle.engine.driver.belongings.carried == had + Stock(wood: 1, stone: 1))
        /// Which of them still lie there, and how many are on their back.
        func now() -> [Bool] { asked.map { isle.engine.forageNodes.isHidden(id: $0) == false } + (isle.harness.shown == had ? [] : [isle.harness.shown == isle.engine.driver.belongings.carried]) }
        var seen = [now()]
        _ = isle.wait(8) {
            if seen.last != now() { seen.append(now()) }
            return seen.last?.last == true && seen.last?.count == 3
        }
        #expect(seen == [[true, true], [false, true], [false, true, false], [false, false, false], [false, false, true]], "\(seen)")
    }

    /// What they had left behind is more than a hand can take. It lies there until they have it on
    /// their back.
    @Test func theirThingsLieThereUntilTheyHaveThem() throws {
        let isle = try isle(), had = isle.harness.shown, spot = try #require(spots(on: isle.terrain).first)
        isle.engine.player.place(x: spot.x, z: spot.z, on: isle.terrain)
        isle.frame()
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        isle.frame()
        isle.engine.ask(.wake)
        isle.frame()
        let dropped = try #require(isle.engine.driver.belongings.dropped)
        try isle.stand(2.3, from: SIMD2(dropped.x, dropped.z))
        #expect(isle.engine.heap.lying == dropped && isle.harness.shown == .none)
        isle.engine.ask(.takeBack)
        isle.frame()
        #expect(isle.engine.driver.belongings.carried == had)
        var hands: [(away: Double, above: Double)]?
        let seen = isle.watch(5) {
            if isle.engine.heap.isHidden, hands == nil { hands = isle.hands(from: SIMD2(dropped.x, dropped.z)) }
            return [!isle.engine.heap.isHidden, isle.harness.shown == had]
        }
        #expect(seen == [[true, false], [false, true]], "\(seen)")
        #expect(try #require(hands).allSatisfy { $0.away < 0.35 && $0.above < 0.3 }, "their hands are on it: \(hands ?? [])")
        #expect(simd_distance(isle.place, SIMD2(dropped.x, dropped.z)) < 0.8)
    }

    /// They pass out on the way to it. It is among what they leave behind, so it is not still
    /// lying where it was.
    @Test func whoeverGoesOutOnTheWayLeavesNothingTwice() throws {
        let isle = try isle(), stick = try lone(.loose(.wood), on: isle)
        try isle.stand(2.3, from: SIMD2(stick.x, stick.z))
        isle.engine.ask(.take(stick))
        for _ in 0..<5 { isle.frame() }
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        isle.frame()
        #expect(isle.engine.driver.belongings.dropped?.stock == Stock(wood: 3, stone: 3))
        #expect(isle.engine.forageNodes.isHidden(id: stick.id) == true && isle.engine.player.errands.isEmpty)
    }

    // MARK: - Where they stop

    /// Their feet stay out of it, and their hands are at the edge of it: of the leaves of a
    /// bush, of the water of a spring, and of the stones round a fire.
    @Test func theyStopAtTheEdgeOfIt() throws {
        let isle = try isle(with: Stock(wood: 5, stone: 5)), home = try #require(isle.engine.fires.first)
        let bush = try lone(.berries, on: isle), spring = try #require(isle.forage.first { $0.kind == .spring })
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 300, isNight: false, now: Date())
        let all: [(IslandEngine.Request, SIMD2<Double>, Double)] = [
            (.take(bush), SIMD2(bush.x, bush.z), ForageField.bush(for: bush).spread),
            (.take(spring), SIMD2(spring.x, spring.z), ForageField.pool),
            (.feed(home.id), SIMD2(home.x, home.z), FireKit.radius)]
        for (request, spot, edge) in all {
            try isle.stand(2.4, from: spot)
            isle.engine.ask(request)
            isle.frame()
            #expect(!isle.engine.player.errands.isEmpty, "\(request) was refused")
            #expect(isle.wait { isle.engine.player.errands.first?.isReached != false } != nil)
            let away = simd_distance(isle.place, spot)
            #expect(abs(away - edge - PlayerNode.arm) < 0.08, "\(request): \(away) from the middle of it, and \(edge) is the edge")
            #expect(isle.wait { isle.engine.player.person?.isBusy == false } != nil)
        }
    }

    // MARK: - Fires

    /// Somebody with enough for a fire, and an open spot in front of them.
    private func builder() throws -> Isle {
        let isle = try isle(with: FireRules.price)
        stand(isle.engine, short: spots(on: isle.terrain)[0], on: isle.terrain)
        isle.frame()
        return isle
    }

    /// Whether a hand is on the stones round a fire, and neither in the air before them nor in the
    /// fire.
    private func isAtTheStones(_ hand: (away: Double, above: Double)) -> Bool { (0.5...0.85).contains(hand.away) && (0...0.3).contains(hand.above) }

    /// Whether that one is burning as far as anybody can see.
    private func burns(_ fire: UUID, on isle: Isle) -> Bool { isle.engine.seen.contains { $0.fire.id == fire && !$0.isOut } }

    /// How many stones and pieces of wood there are to be seen of it. One that is whole is one of each.
    private func pieces(of fire: FirePosition, on isle: Isle) -> Int {
        let node = isle.engine.placementNodes.childNodes.first { hypot(Double($0.position.x) - fire.x, Double($0.position.z) - fire.z) < 0.01 }
        return node?.childNodes { part, _ in part.castsShadow && part.geometry != nil && !part.isHidden }.count ?? 0
    }

    /// **A fire is laid by hand**, from where they stand. What it takes is on their back until
    /// their hands are there, and then it goes from there to the ground, a stone and a stick at a
    /// time. It burns when they are done with it.
    @Test func aNewFireIsThereWhenTheirHandsHaveLaidIt() throws {
        let isle = try builder(), was = isle.place
        isle.engine.ask(.build)
        isle.frame()
        let new = try #require(isle.engine.fires.last), fire = new.id
        #expect(isle.engine.fires.count == 2 && isle.engine.driver.belongings.carried == .none, "as far as the rules go it is done")
        // Nobody takes a step for it, so it is no farther off than they would go up to one.
        #expect(simd_distance(was, SIMD2(new.x, new.z)) < FireKit.radius + PlayerNode.arm + 0.25)
        var hands: [(away: Double, above: Double)]?, load: [(left: Stock, laid: Int)] = [(FireRules.price, 0)]
        let seen = isle.watch(5) {
            let isThere = isle.engine.placementNodes.isPresent(id: fire)
            if isThere, hands == nil { hands = isle.hands(from: SIMD2(new.x, new.z)) }
            if isle.harness.shown != load.last?.left { load.append((isle.harness.shown, pieces(of: new, on: isle))) }
            return [isThere, burns(fire, on: isle)]
        }
        #expect(seen == [[false, false], [true, false], [true, true]], "\(seen)")
        let stones = (0...FireRules.price.stone).map { FireRules.price - Stock(stone: $0) }
        #expect(load.map(\.left) == stones + (1...FireRules.price.wood).map { Stock(wood: FireRules.price.wood - $0) }, "\(load)")
        #expect(zip(load, load.dropFirst()).allSatisfy { $0.laid < $1.laid }, "nothing comes of it: \(load)")
        #expect(isle.place == was)
        #expect(try #require(hands).allSatisfy(isAtTheStones), "\(hands ?? [])")
    }

    /// And taken apart by hand. It burns until they have gone up to it, and there is less and less of
    /// it for every stone that is on their back, until there is nothing.
    @Test func aFireGoesOutUnderTheirHands() throws {
        let isle = try builder(), stones = Stock(stone: FireRules.price.stone)
        isle.engine.ask(.build)
        #expect(isle.wait { isle.engine.player.errands.isEmpty && isle.engine.player.person?.isBusy == false } != nil)
        let fire = try #require(isle.engine.fires.last)
        try isle.stand(2.3, from: SIMD2(fire.x, fire.z))
        isle.engine.ask(.putOut(fire.id))
        isle.frame()
        #expect(isle.engine.fires.count == 1 && isle.engine.driver.belongings.carried == stones, "as far as the rules go it is done")
        var away = Double.infinity, hands = [[(away: Double, above: Double)]](), last: [Bool] = [], load: [(has: Stock, left: Int)] = [(.none, 100)]
        let seen = isle.watch(6) {
            let now = [burns(fire.id, on: isle), isle.engine.placementNodes.isPresent(id: fire.id)]
            if isle.harness.shown != load.last?.has { load.append((isle.harness.shown, pieces(of: fire, on: isle))) }
            if now[0] { away = simd_distance(isle.place, SIMD2(fire.x, fire.z)) }
            // When it goes out, and when the stones are gone.
            if !last.isEmpty, now != last { hands.append(isle.hands(from: SIMD2(fire.x, fire.z))) }
            last = now
            return now
        }
        #expect(seen == [[true, true], [false, true], [false, false]], "\(seen)")
        #expect(load.map(\.has) == (0...stones.stone).map { Stock(stone: $0) } && zip(load, load.dropFirst()).allSatisfy { $0.left > $1.left }, "\(load)")
        #expect(abs(away - FireKit.radius - PlayerNode.arm) < 0.08, "it went out from \(away) m off")
        #expect(hands.count == 2 && hands.joined().allSatisfy(isAtTheStones), "\(hands)")
    }

    /// Put out again before anybody could lay it. It is laid, and then taken apart: it does not
    /// burn there before it has been built.
    @Test func aFireThatIsPutOutBeforeItIsLaidIsLaidFirst() throws {
        let isle = try builder()
        isle.engine.ask(.build)
        isle.frame()
        let fire = try #require(isle.engine.fires.last).id
        isle.engine.ask(.putOut(fire))
        isle.frame()
        #expect(isle.engine.fires.count == 1 && isle.engine.player.errands.count == 2)
        let seen = isle.watch(11) { [isle.engine.placementNodes.isPresent(id: fire), burns(fire, on: isle)] }
        #expect(seen == [[false, false], [true, false], [true, true], [true, false], [false, false]], "\(seen)")
    }

    /// What a fire was laid over is there again when it is gone, and not before. Nobody is asked
    /// whether they want the stick from under a fire.
    @Test func whatLiesUnderAFireIsNotToBeHadBeforeItIsGone() async throws {
        let heard = Heard(), isle = try isle(with: FireRules.price, heard: heard), terrain = isle.terrain, engine = isle.engine
        func canBuild(over point: ForagePoint) -> Bool {
            let isOpen = terrain.steepness(atX: point.x, z: point.z, within: FireKit.radius) < BuildSpot.steepest && engine.obstacles.isClear(x: point.x, z: point.z, radius: FireKit.radius + 0.1)
            let spot = BuildSpot(x: point.x, z: point.z, height: terrain.height(atX: point.x, z: point.z), isOpen: isOpen)
            return PlacementRules.canBuild(at: spot, seaLevel: terrain.definition.seaLevel, fires: engine.fires) && engine.obstacles.isClear(x: point.x, z: point.z - BuildSpot.ahead, radius: Obstacles.body)
        }
        let stick = try #require(isle.forage.first { point in
            point.kind == .loose(.wood) && canBuild(over: point) && !isle.forage.contains { $0.id != point.id && hypot($0.x - point.x, $0.z - point.z) < 5 }
        })
        stand(engine, short: (x: stick.x, z: stick.z), on: terrain)
        isle.frame()
        engine.ask(.build)
        #expect(isle.wait { engine.player.errands.isEmpty && engine.player.person?.isBusy == false && engine.fires.count == 2 } != nil)
        let fire = try #require(engine.fires.last).id
        engine.ask(.putOut(fire))
        var pictures = 0
        repeat {
            isle.frame()
            await landed()
            pictures += 1
            if engine.placementNodes.isPresent(id: fire), pictures > 1 { #expect(heard.last.offer.tap != .take(stick), "picture \(pictures)") }
        } while engine.placementNodes.isPresent(id: fire) && pictures < 250
        #expect(pictures > 30 && engine.forageNodes.isHidden(id: stick.id) == false)
        isle.frame()
        await landed()
        #expect(heard.last.offer.tap == .take(stick))
    }

    // MARK: - And in the end

    /// **Whatever they were asked for, and whenever they walk off, what there is to see is what
    /// there is.** None of it is seen for good where it is not.
    @Test(arguments: [0.2, 0.7, 1.0, 2.2, 3.1]) func inTheEndThePictureIsWhatTheRulesSay(offAfter seconds: Double) throws {
        let isle = try isle(with: Stock(wood: 6, stone: 5)), home = try #require(isle.engine.fires.first), stick = try lone(.loose(.wood), on: isle)
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 300, isNight: false, now: Date())
        /// Asked for from two steps off, and off again after that long.
        func go(_ request: IslandEngine.Request, _ what: String) {
            let before = isle.engine.driver.belongings.carried
            isle.engine.ask(request)
            isle.frame()
            #expect(isle.engine.driver.belongings.carried != before, "\(what) was refused")
            for _ in 0..<Int(seconds * 30) { isle.frame() }
            isle.engine.write { $0.input = SIMD2(0, -1) }
            for _ in 0..<45 { isle.frame() }
            isle.engine.write { $0.input = .zero }
            isle.frame()
            let engine = isle.engine
            #expect(isle.harness.shown == engine.driver.belongings.carried, "\(what): on their back \(isle.harness.shown)")
            #expect(engine.placementNodes.lights.count == engine.driver.hearths.filter { !$0.isOut }.count, "\(what): \(engine.placementNodes.lights)")
            // Of one that they have taken apart there is only the smoke, and that casts no shadow.
            let fires = engine.placementNodes.childNodes.filter { !$0.childNodes { part, _ in part.castsShadow && part.geometry != nil && !part.isHidden }.isEmpty }
            #expect(fires.count == engine.fires.count && engine.fires.allSatisfy { engine.placementNodes.isPresent(id: $0.id) }, "\(what)")
            #expect(!isle.isHolding && engine.player.errands.isEmpty, "\(what)")
        }
        try isle.stand(2.3, from: SIMD2(stick.x, stick.z))
        go(.take(stick), "a stick")
        try isle.stand(2.4, from: SIMD2(home.x, home.z))
        go(.feed(home.id), "a stick on a fire")
        stand(isle.engine, short: spots(on: isle.terrain)[0], on: isle.terrain)
        isle.frame()
        go(.build, "a new fire")
        let fire = try #require(isle.engine.fires.last)
        try isle.stand(2.3, from: SIMD2(fire.x, fire.z))
        go(.putOut(fire.id), "a fire that is put out")
    }
}
