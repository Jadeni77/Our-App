import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// A sweet potato goes into the open earth, and three come out of it. With everything on the island that has a part in it: from the tap to what is there tomorrow.
///
/// Where something can be planted is in `CropRulesTests`, what is written down in `CropStoreTests`, and what their hands do in `PlantingTests`.
@MainActor @Suite(.fewAtATime) struct IslandPlantingTests: DrivesAnIsland {
    /// Somebody who stands in the middle of ground that they have made level.
    @MainActor private final class Garden {
        let isle: Isle, camp: Camp, sound: Recorder, heard: Heard, place: SIMD2<Double>, facing: Double
        var engine: IslandEngine { isle.engine }
        /// How the ground is now, for everybody.
        var ground: Terrain { engine.heap.terrain }
        var later = 0.0

        init(_ isle: Isle, _ camp: Camp, _ sound: Recorder, _ heard: Heard, at place: SIMD2<Double>, facing: Double) {
            (self.isle, self.camp, self.sound, self.heard, self.place, self.facing) = (isle, camp, sound, heard, place, facing)
            // `isle` alone would be the one that came in here, and an island that holds itself is never let go of.
            engine.wallClock = { [unowned self] in self.isle.today + later }
            stand(at: place)
        }
        func stand(at spot: SIMD2<Double>, facing: Double? = nil) {
            engine.player.place(x: spot.x, z: spot.y, facing: facing ?? self.facing, on: ground)
            let finger = (facing ?? self.facing) - engine.vantage.turned
            engine.write { ($0.heading, $0.input) = (finger, .zero) }
            for _ in 0..<10 { isle.frame() }
        }
        /// Until they are done with all that they have been asked for.
        func work(_ look: () -> Void = {}) throws { try #require(isle.wait(12) { look(); return engine.player.errands.isEmpty } != nil, "they are still at it") }
        /// They plant one, and are done with it.
        /// - Returns: where that is.
        @discardableResult func plant() throws -> Crop {
            let before = engine.crops
            engine.ask(.plant)
            isle.frame()
            let crop = try #require(engine.crops.first { !before.contains($0) }, "nothing was planted")
            try work()
            isle.frame()
            return crop
        }
        /// What there is written down of it. The heaps are not in that: they are where the plants are.
        func written() throws -> (crops: [Crop], earth: Earthwork) {
            let store = WorldStore(context: ModelContext(camp.container)), far = Int(ground.extent)
            return (try store.crops(worldID: camp.worldID, within: far), try store.earth(worldID: camp.worldID, within: far))
        }
        func name(_ crop: Crop) -> Int { CropRules.name(of: crop.cell) }
        func isSeen(_ crop: Crop) -> Bool { engine.forageNodes.isHidden(id: name(crop)) == false }
        func height(_ crop: Crop) -> Double { ground.height(atX: crop.spot.x, z: crop.spot.y) }
        /// How far the leaves of one reach, as it is drawn.
        func wide(_ crop: Crop) throws -> Float {
            let node = try #require(engine.forageNodes.childNodes.first { hypot(Double($0.simdPosition.x) - crop.spot.x, Double($0.simdPosition.z) - crop.spot.y) < 0.001 })
            return try #require(node.geometry?.sources(for: .vertex).first).places.map { simd_length(SIMD2($0.x, $0.z)) }.max()!
        }
    }

    private func garden(with stock: Stock = Stock(root: 3)) throws -> Garden {
        let terrain = try island(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), camp = try camp(with: stock), place = try clearing(on: terrain, things, points)
        let earth = Self.dug(round: place)
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        return try enter(camp, at: place, facing: 0.7)
    }
    /// Somebody at the edge of a bed, with something right in front of them that is there already.
    private func garden(round thing: SIMD2<Double>) throws -> Garden {
        let camp = try camp(with: Stock(root: 3)), earth = Self.dug(round: thing), facing = 0.7
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        return try enter(camp, at: thing - SIMD2(sin(facing), cos(facing)) * 0.9, facing: facing)
    }
    /// One of those that has nothing near it, and is where the next root would go if it was not there.
    private func alone(_ isIt: (ForagePoint) -> Bool, within off: Double) throws -> ForagePoint {
        let terrain = try island(), points = forage(on: terrain), solid = Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle))
        return try #require(points.first { point in
            let at = SIMD2(point.x, point.z)
            return isIt(point) && simd_distance(CropRules.spot(in: terrain.cell(atX: at.x, z: at.y)), at) < off && solid.isClear(x: at.x, z: at.y, radius: 2.6)
                && terrain.height(atX: at.x, z: at.y) > terrain.definition.seaLevel + 0.6 && terrain.steepness(atX: at.x, z: at.y, within: 1) < 0.25
                && !points.contains { $0 != point && simd_distance(SIMD2($0.x, $0.z), at) < 4 }
        })
    }
    /// As large as what they make level at once, and a little lower than it was.
    private static func dug(round place: SIMD2<Double>, far wide: Double = DiggingRules.round) -> Earthwork {
        var earth = Earthwork()
        let fine = Double(Earthwork.fine), middle = place * fine, far = Int(wide * fine)
        for i in -far...far {
            for j in -far...far where hypot(Double(i), Double(j)) <= wide * fine { earth[Int(middle.x.rounded()) + i, Int(middle.y.rounded()) + j] = -0.02 }
        }
        return earth
    }
    /// The same island again, as it was left.
    private func enter(_ camp: Camp, at place: SIMD2<Double>, facing: Double) throws -> Garden {
        let terrain = try island(), sound = Recorder(), heard = Heard(), engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard)
        return Garden(try Isle(engine, terrain, forage(on: terrain)), camp, sound, heard, at: place, facing: facing)
    }

    /// How much higher the ground is where one stands. The top of a heap is hardly ever where it is measured.
    private static let heaped = 0.06...0.101

    /// **From the button to the plant.** What is in the sack is one less as soon as they have asked for it, and it is written down. What there is to see of that comes
    /// after it: they get down, the root is in their hand and then in the ground, there is something green there, and they heap up the earth round it.
    @Test func theyPlantOne() async throws {
        let garden = try garden(), engine = garden.engine
        await landed()
        #expect(garden.heard.last.offer.tap == .plant)
        for _ in 0..<20 { garden.isle.frame() }
        let mark = engine.marks.glint, marked = SIMD2(Double(mark.simdPosition.x), Double(mark.simdPosition.z)), isMarked = mark.opacity > 0.5
        let noises = garden.sound.own.count, ground = garden.ground
        engine.ask(.plant)
        garden.isle.frame()
        let crop = try #require(engine.crops.first)
        #expect(isMarked && simd_distance(marked, crop.spot) < 0.01, "they were shown another place for it")
        #expect(try engine.driver.belongings.carried == Stock(root: 2) && garden.camp.stock() == Stock(root: 2) && garden.written().crops.map(\.cell) == [crop.cell])
        #expect(garden.isle.harness.shown.root == 3, "it is on their back until they take it out")
        var isLit = true, isOffered = false
        var changes: [[Bool]] = [], hands: [(away: Double, above: Double)] = [], heights: [Double] = []
        try garden.work {
            isOffered = isOffered || !engine.player.errands.isEmpty && engine.driver.young != nil
            let look = [garden.isle.isHolding, garden.isSeen(crop)]
            if look != changes.last { changes.append(look) }
            if look[0] { isLit = isLit && engine.player.person?.hands?.thing?.geometry?.firstMaterial?.value(forKey: "fires") != nil }
            if look[1], hands.isEmpty { hands = garden.isle.hands(from: crop.spot) }
            heights.append(garden.height(crop) - ground.height(atX: crop.spot.x, z: crop.spot.y))
        }
        // It is in their hand, and then it is in the ground, and never both or none.
        #expect(changes == [[false, false], [true, false], [false, true]], "\(changes)")
        #expect(hands.count == 2 && hands[1].away < 0.12 && hands[1].above < 0.12, "\(hands)")
        #expect(isLit, "it is black")
        garden.isle.frame()
        #expect(!isOffered && engine.driver.young?.id == garden.name(crop), "they are asked to pull it up again while they plant it")
        #expect(garden.isle.harness.shown.root == 2)
        #expect(heights.first == 0 && zip(heights, heights.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 } && Self.heaped.contains(heights.last!), "\(heights.last!)")
        #expect(try garden.written().earth == ground.earth, "the heap is written down")
        let own = garden.sound.own.dropFirst(noises).filter { if case .step = $0 { false } else { true } }
        #expect(own.count == 3 && own.allSatisfy { if case .earth = $0 { true } else { false } }, "\(own)")
        await landed()
        #expect(garden.heard.last.offer.tap == .plant && garden.heard.last.carried == Stock(root: 2))
    }

    /// **It grows by the clock on the wall**, whether anybody is there or not. On the third day there are three under it, and after that there is nothing there but the
    /// earth as it was.
    @Test func afterADayAndAHalfTheyHaveThree() async throws {
        let garden = try garden(with: .one(.root)), engine = garden.engine, ground = garden.ground.earth, crop = try garden.plant()
        let small = try garden.wide(crop)
        garden.later = CropRules.ripe * 0.6
        for _ in 0..<3 { garden.isle.frame() }
        await landed()
        let half = try garden.wide(crop)
        #expect(garden.heard.last.offer == Offer(hold: .uproot(crop.point(at: crop.plantedAt))) && half > small * 2, "\(small), \(half)")
        garden.later = CropRules.ripe + 60
        for _ in 0..<3 { garden.isle.frame() }
        await landed()
        let ripe = crop.point(at: engine.wallClock())
        #expect(try garden.heard.last.offer.tap == .take(ripe) && ripe.kind == .crop(isRipe: true) && garden.wide(crop) > half)
        let heaped = garden.height(crop)
        engine.ask(.take(ripe))
        for _ in 0..<2 { garden.isle.frame() }
        #expect(try engine.driver.belongings.carried == Stock(root: 3) && garden.camp.stock() == Stock(root: 3) && garden.written().crops.isEmpty && engine.crops.isEmpty)
        #expect(garden.height(crop) == heaped, "nobody has their hands on it yet")
        var isRight = true
        try garden.work { isRight = isRight && garden.isSeen(crop) != (engine.pulled?.nodes.childNodes.contains { !$0.isHidden } == true) }
        #expect(isRight && garden.isle.harness.shown.root == 3)
        garden.isle.frame()
        #expect(try garden.ground.earth == ground && garden.written().earth == ground)
        // Nothing comes up there again by itself.
        garden.later = CropRules.ripe * 5
        for _ in 0..<3 { garden.isle.frame() }
        #expect(engine.forageNodes.isHidden(id: garden.name(crop)) == nil && engine.driver.offer?.id != garden.name(crop))
    }

    /// Whoever cannot wait has the one again that they have put in. That takes more than a tap.
    @Test func whoCannotWaitHasTheOneAgain() throws {
        let garden = try garden(with: .one(.root)), engine = garden.engine, crop = try garden.plant()
        garden.later = CropRules.ripe * 0.5
        for _ in 0..<3 { garden.isle.frame() }
        engine.ask(.take(crop.point(at: engine.wallClock())))
        try garden.work()
        #expect(try engine.driver.belongings.carried == .one(.root) && garden.camp.stock() == .one(.root) && engine.crops.isEmpty)
    }

    /// **There is room for as many as it takes to live on it**, from where they stand: they plant one after the other, and no two of them in each other's way.
    @Test func aLevelPlaceHoldsAWholeSack() throws {
        let garden = try garden(with: Stock(root: PackRules.most))
        for _ in 0..<7 { try garden.plant() }
        let crops = garden.engine.crops
        #expect(Set(crops.map(\.cell)).count == 7 && garden.engine.driver.belongings.carried == .one(.root))
        for (n, one) in crops.enumerated() { for other in crops[..<n] { #expect(simd_distance(one.spot, other.spot) > 0.7) } }
        #expect(crops.allSatisfy { garden.isSeen($0) && abs(garden.height($0) - garden.height(crops[0])) < 0.25 })
    }

    /// Where there is only room for one right under their boots they get off that first.
    @Test func nobodyStandsOnWhatTheyPlant() throws {
        let terrain = try island(), place = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), forage(on: terrain)), cell = terrain.cell(atX: place.x, z: place.y), spot = CropRules.spot(in: cell)
        let camp = try camp(with: .one(.root)), earth = Self.dug(round: spot, far: 0.5), facing = 0.7
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        let garden = try enter(camp, at: spot - SIMD2(sin(facing), cos(facing)) * 0.12, facing: facing), engine = garden.engine
        engine.ask(.plant)
        #expect(garden.isle.wait(6) { garden.isle.isHolding } != nil && engine.crops.map(\.cell) == [cell])
        let away = simd_distance(garden.isle.place, spot)
        #expect(away > 0.42, "\(away) m")
    }

    /// Tomorrow all of it is there again: what was planted, how far it has grown by then, and the earth round it.
    @Test func itIsThereTomorrow() throws {
        let garden = try garden(), crops = [try garden.plant(), try garden.plant()].sorted { ($0.cell.x, $0.cell.z) < ($1.cell.x, $1.cell.z) }, ground = garden.ground.earth, small = try garden.wide(crops[0])
        let next = try enter(garden.camp, at: garden.place, facing: garden.facing)
        next.later = CropRules.ripe * 0.6
        for _ in 0..<4 { next.isle.frame() }
        #expect(next.engine.crops.map(\.cell) == crops.map(\.cell) && next.ground.earth == ground && crops.allSatisfy(next.isSeen))
        #expect(try next.wide(crops[0]) > small * 2)
    }

    /// **They change their mind**, on their way or in the middle of it. It is planted all the same, with the earth over it.
    @Test(arguments: [0.2, 1.6]) func whoWalksOffHasPlantedIt(after seconds: Double) throws {
        let garden = try garden(), engine = garden.engine, before = garden.ground
        engine.ask(.plant)
        _ = garden.isle.wait(seconds) { false }
        let crop = try #require(engine.crops.first)
        engine.write { $0.input = SIMD2(0, -1) }
        for _ in 0..<3 { garden.isle.frame() }
        #expect(engine.player.errands.isEmpty && garden.isSeen(crop) && garden.isle.harness.shown.root == 2)
        #expect(Self.heaped.contains(garden.height(crop) - before.height(atX: crop.spot.x, z: crop.spot.y)))
        #expect(try garden.written().earth == before.earth)
    }

    /// **Whoever passes out over it has planted it as well.** They wake up somewhere else, and nobody has to go back for what was left to do.
    @Test func whoPassesOutOverItHasPlantedIt() throws {
        let garden = try garden(), engine = garden.engine, before = garden.ground
        engine.ask(.plant)
        _ = garden.isle.wait(1.2) { false }
        let crop = try #require(engine.crops.first)
        #expect(!garden.isSeen(crop), "or they are done with the most of it")
        engine.wake(now: engine.wallClock())
        for _ in 0..<3 { garden.isle.frame() }
        #expect(engine.player.errands.isEmpty && engine.crops == [crop] && garden.isSeen(crop) && garden.isle.harness.shown.root == 2)
        #expect(Self.heaped.contains(garden.height(crop) - before.height(atX: crop.spot.x, z: crop.spot.y)))
    }

    /// **The heap is there for as long as the plant is, whatever they dig.** They stop digging and plant something while the last of the earth is still in the air, or while the
    /// blade is on its way down once more. That stroke was planned, and is written down, for ground without a heap in it. Tomorrow it is all as they have left it.
    @Test(arguments: [0.1, 0.85]) func whatTheyWereDiggingDoesNotTakeItAway(_ part: Double) throws {
        let garden = try garden(), engine = garden.engine
        /// They dig, and have enough of it when so much of a stroke is over.
        func dig() throws {
            engine.ask(.dig)
            try #require(garden.isle.wait(20) {
                guard (engine.player.errands.first?.digs?.done ?? 0) >= 2, let beat = engine.player.person?.hands?.strokes?.beat else { return false }
                return beat - beat.rounded(.down) >= part
            } != nil, "they never dug")
            engine.ask(.stop)
            garden.isle.frame()
        }
        try dig()
        engine.ask(.plant)
        garden.isle.frame()
        let crop = try #require(engine.crops.first), before = try garden.written().earth
        #expect(engine.spadework.isAtWork || part > 0.5, "or nothing is in the air any more")
        try #require(garden.isle.wait(20) { engine.player.errands.isEmpty && !engine.spadework.isAtWork } != nil)
        for _ in 0..<2 { garden.isle.frame() }
        #expect(try (garden.written().earth != before) == (part > 0.5), "or it was no stroke more, or one")
        #expect(CropRules.heaped(try garden.written().earth, over: crop.cell) == garden.ground.earth)
        let next = try enter(garden.camp, at: garden.place, facing: garden.facing)
        #expect(next.engine.crops.map(\.cell) == [crop.cell] && next.ground.earth == garden.ground.earth)

        // And the other way round: they go on digging, stop again, and pull it up.
        let had = engine.driver.belongings.carried
        try dig()
        engine.ask(.take(crop.point(at: engine.wallClock())))
        garden.isle.frame()
        #expect(engine.crops.isEmpty && engine.driver.belongings.carried.root == had.root + 1 && (engine.spadework.isAtWork || part > 0.5))
        try #require(garden.isle.wait(20) { engine.player.errands.isEmpty && !engine.spadework.isAtWork } != nil)
        for _ in 0..<2 { garden.isle.frame() }
        #expect(try garden.written().earth == garden.ground.earth)
    }

    /// **It gives three, or it stays where it is.** With a sack too full for that nobody is offered it, and nobody loses one of them.
    @Test func aRipeOneWaitsForRoom() async throws {
        let garden = try garden(with: Stock(root: PackRules.most - CropRules.yield + 2)), engine = garden.engine, crop = try garden.plant()
        garden.later = CropRules.ripe + 60
        for _ in 0..<3 { garden.isle.frame() }
        await landed()
        let ripe = crop.point(at: engine.wallClock()), full = engine.driver.belongings.carried
        #expect(garden.heard.last.offer.tap == .plant)
        engine.ask(.take(ripe))
        garden.isle.frame()
        #expect(engine.crops == [crop] && engine.driver.belongings.carried == full && engine.player.errands.isEmpty)
        try garden.plant()
        for _ in 0..<3 { garden.isle.frame() }
        await landed()
        #expect(garden.heard.last.offer.tap == .take(ripe))
    }

    /// **What cannot be written down does not happen**: the root stays in the sack, and what grows stays in the ground.
    @Test func whatIsNotKeptIsNotPlanted() throws {
        let terrain = try island(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), place = try clearing(on: terrain, things, points)
        let old = Crop(terrain.cell(atX: place.x, z: place.y), plantedAt: Date(timeIntervalSinceNow: -2 * CropRules.ripe))
        let camp = try UnwritableStore(fireAtX: place.x - 8, z: place.y, with: Stock(root: 3), dug: Self.dug(round: place), crops: [old])
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID), isle = try Isle(engine, terrain, points)
        engine.player.place(x: place.x, z: place.y - 0.8, facing: 0, on: engine.heap.terrain)
        for _ in 0..<10 { isle.frame() }
        let ground = engine.heap.terrain.earth
        for request in [IslandEngine.Request.plant, .take(old.point(at: Date()))] {
            engine.ask(request)
            for _ in 0..<3 { isle.frame() }
            #expect(engine.crops == [old] && engine.driver.belongings.carried == Stock(root: 2) && engine.player.errands.isEmpty && engine.heap.terrain.earth == ground, "\(request)")
        }
    }

    /// **Also right beside a fire.** There is room for one closer to it than a fire could be laid to one, and what grew there was never to be had again.
    @Test func whatGrowsBesideAFireComesOut() async throws {
        var stock = FireRules.price
        stock.root = 1
        let garden = try garden(with: stock), engine = garden.engine, cell = garden.ground.cell(atX: garden.place.x, z: garden.place.y), spot = CropRules.spot(in: cell), ahead = SIMD2(0.0, 1.0)
        garden.stand(at: spot + ahead * (1.2 + BuildSpot.ahead), facing: .pi)
        let fires = engine.fires.count
        engine.ask(.build)
        try garden.work()
        let fire = try #require(engine.fires.last)
        #expect(engine.fires.count == fires + 1 && (1.1..<1.3).contains(simd_distance(SIMD2(fire.x, fire.z), spot)))
        garden.stand(at: spot - ahead * 0.9, facing: 0)
        let crop = try garden.plant()
        #expect(crop.cell == cell)
        garden.later = CropRules.ripe + 60
        for _ in 0..<3 { garden.isle.frame() }
        await landed()
        #expect(garden.heard.last.offer.tap == .take(crop.point(at: engine.wallClock())))
    }

    /// One comes out and the next goes in, right after that and in the same place. Neither of them looks like the other, and the earth ends up as it should.
    @Test func theNextOneCanGoWhereThatWas() throws {
        let garden = try garden(with: .one(.root)), engine = garden.engine, bare = garden.ground.earth, crop = try garden.plant(), ground = garden.ground.earth
        garden.later = CropRules.ripe + 60
        for _ in 0..<3 { garden.isle.frame() }
        engine.ask(.take(crop.point(at: engine.wallClock())))
        garden.isle.frame()
        engine.ask(.plant)
        garden.isle.frame()
        let next = try #require(engine.crops.first)
        #expect(next.cell == crop.cell && next.plantedAt > crop.plantedAt && engine.player.errands.count == 2)
        var looks: [Bool] = []
        try garden.work { if garden.isSeen(crop) != looks.last { looks.append(garden.isSeen(crop)) } }
        garden.isle.frame()
        #expect(looks == [true, false, true] && garden.ground.earth == ground, "\(looks)")
        #expect(try garden.written().earth == bare && garden.written().crops.map(\.cell) == [crop.cell])
        #expect(try garden.wide(next) < 0.35)
    }

    /// **The other one's clock may be ahead of this one,** and by that they have had one out of there an hour from now. What is planted there today comes out all the same,
    /// and once.
    @Test func itComesOutWhateverTheOtherClockSays() throws {
        let garden = try garden(with: .one(.root)), engine = garden.engine, crop = try garden.plant(), world = garden.camp.worldID
        func takeOut(_ one: Crop) throws {
            engine.ask(.take(one.point(at: engine.wallClock())))
            try garden.work()
        }
        try takeOut(crop)
        let ahead = engine.wallClock() + 3_600, theirs = SharedRecord.Plant(x: crop.cell.x, z: crop.cell.z, kind: Supply.root.rawValue, plantedAt: ahead, updatedAt: ahead + 9, pulledAt: ahead + 9)
        try garden.camp.store.take(in: [SharedRecord(id: FarshoreCrop.derivedID(of: crop.cell, worldID: world), worldID: world, content: .crop(theirs))])
        let next = try garden.plant()
        try #require(next.cell == crop.cell)
        #expect(try garden.written().crops == [next])
        try takeOut(next)
        #expect(try engine.crops.isEmpty && garden.written().crops.isEmpty)
        #expect(try garden.camp.stock() == .one(.root))
    }

    /// Whoever walks across a bed is not asked to plant anything. It would be somewhere else by the time that they had pushed the button.
    @Test func whoWalksPlantsNothing() async throws {
        let garden = try garden(), engine = garden.engine
        engine.write { $0.input = SIMD2(0, 0.3) }
        for _ in 0..<12 { garden.isle.frame() }
        await landed()
        #expect(garden.heard.last.offer.tap == nil)
        engine.ask(.plant)
        garden.isle.frame()
        #expect(engine.crops.isEmpty)
        engine.write { $0.input = .zero }
        for _ in 0..<45 { garden.isle.frame() }
        await landed()
        #expect(garden.heard.last.offer.tap == .plant, "or this proves nothing")
    }

    // MARK: - What else there is

    /// **A stick or a stone that lies there is picked up first.** Then there is room for one, and for as long as that is there no other stick comes to lie in it.
    @Test func whatLiesThereIsPickedUpFirst() throws {
        let stick = try alone({ $0.makesWay }, within: 0.25), at = SIMD2(stick.x, stick.z), garden = try garden(round: at), engine = garden.engine
        func isThere() -> Bool { engine.forageNodes.isHidden(id: stick.id) == false }
        let beside = try garden.plant()
        #expect(isThere() && simd_distance(beside.spot, at) > 0.39, "it is planted on top of it")
        garden.stand(at: garden.place)
        engine.ask(.take(stick))
        garden.isle.frame()
        try garden.work()
        garden.stand(at: garden.place)
        let there = try garden.plant()
        #expect(!isThere() && simd_distance(there.spot, at) < 0.25, "or this proves nothing")
        // By then there would be another one.
        garden.later = ForageField.regrowthSeconds + 60
        garden.stand(at: there.spot - SIMD2(sin(garden.facing), cos(garden.facing)) * 0.35)
        #expect(!isThere(), "it lies in the bed")
        engine.ask(.take(try #require(engine.driver.young)))
        garden.isle.frame()
        try garden.work()
        garden.isle.frame()
        #expect(engine.crops == [beside] && isThere())
    }

    /// **Nor does one go on top of what grows there by itself.**
    @Test(arguments: [ForagePoint.Kind.berries, .vine]) func itKeepsClearOfWhatGrowsThere(_ kind: ForagePoint.Kind) throws {
        let plant = try alone({ $0.kind == kind }, within: 0.6), at = SIMD2(plant.x, plant.z), garden = try garden(round: at)
        let bare = CropRules.place(from: garden.place, facing: garden.facing, on: garden.ground, beside: [], among: garden.engine.obstacles)
        #expect(bare.map { simd_distance(CropRules.spot(in: $0), at) < plant.ground } == true, "or this proves nothing")
        let crop = try garden.plant(), off = simd_distance(crop.spot, at)
        #expect(off > plant.ground + 0.29, "\(off) m from it")
    }

    /// **And nothing made of wood goes on top of it**: not the log that they put down, and no shelter either.
    @Test func noWoodIsPutOnTopOfIt() throws {
        let terrain = try island(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), home = terrain.landing, place = try clearing(on: terrain, things, points)
        let camp = try camp(with: Stock(root: 3)), earth = Self.dug(round: place), facing = 0.7, ahead = SIMD2(sin(facing), cos(facing))
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        // A log of a tree that was cut down on another day lies beside the bed.
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - home.x, $0.thing.z - home.z) < 50 && hypot($0.thing.x - place.x, $0.thing.z - place.y) > 8 }
        let tree = try #require(trees.min { $0.thing.scale < $1.thing.scale }), name = LogName(tree: tree.name, n: 0), foot = SIMD2(tree.thing.x, tree.thing.z), wood = place + SIMD2(ahead.y, -ahead.x) * 3.2
        try camp.store.place(kind: .campfire, x: home.x, z: home.z, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -100))
        try camp.store.fell(FelledTree(tree: tree.name, mark: foot + SIMD2(0, 1), way: 0, logs: [.init(x: wood.x, z: wood.y, yaw: facing), .init(x: foot.x, z: foot.y + 2.4, yaw: 0)]), worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
        let garden = try enter(camp, at: place, facing: facing), engine = garden.engine, crop = try garden.plant(), woodcutting = try #require(engine.woodcutting)
        func lying() throws -> LyingLog { try #require(woodcutting.nodes.logs.lying.first { $0.name == name }) }
        /// They have it on their shoulder, and go up to the plant until it would come down right on that.
        func bring(_ away: () -> Double?) throws {
            let log = try lying()
            try garden.isle.stand(1.1, from: log.middle, close: log.thick + Obstacles.body + 0.1)
            for _ in 0..<10 { garden.isle.frame() }
            engine.ask(.lift(name))
            try #require(garden.isle.wait(8) { engine.player.shouldered != nil } != nil, "it is not on their shoulder")
            func go(_ way: Double, _ fast: Double) { let finger = way - engine.vantage.turned; engine.write { ($0.heading, $0.input) = (finger, SIMD2(0, fast)) } }
            let start = crop.spot - ahead * 3.4
            try #require(garden.isle.wait(20) { let way = start - garden.isle.place; go(atan2(way.x, way.y), 1); return simd_length(way) < 0.3 } != nil, "they never get there")
            var all: [Double] = []
            while all.count < 30, all.last ?? 99 > 0.25 {
                go(facing, 0.3)
                for _ in 0..<12 { garden.isle.frame() }
                go(facing, 0)
                for _ in 0..<15 { garden.isle.frame() }
                all.append(away() ?? 99)
            }
            try #require(all.last! <= 0.25, "this proves nothing: \(all)")
        }
        let whole = try lying()
        try bring { woodcutting.room(for: engine.player, among: engine.obstacles, clearOf: points).map { simd_distance(LyingLog(name: name, place: $0, long: whole.long, thick: whole.thick).nearest(to: crop.spot), crop.spot) } }
        engine.ask(.putDown)
        try #require(garden.isle.wait(8) { !engine.player.isHauling } != nil)
        let off = simd_distance(try lying().nearest(to: crop.spot), crop.spot)
        #expect(off > 0.4, "a log lies \(off) m from it")

        try bring {
            ShelterRules.place(from: garden.isle.place, facing: engine.player.facing, on: garden.ground, among: engine.obstacles, fires: engine.fires, shelters: [], clearOf: points) { _ in true }
                .map { simd_distance(Shelter(id: UUID(), place: $0, logs: []).nearest(to: crop.spot), crop.spot) }
        }
        engine.ask(.buildShelter)
        try #require(garden.isle.wait(12) { !engine.player.isHauling } != nil)
        let shelter = try #require(woodcutting.nodes.shelters.all.first), away = simd_distance(shelter.nearest(to: crop.spot), crop.spot)
        #expect(away > 0.45, "a shelter is \(away) m from it")
    }

    /// **A tree that they cut down rather comes down beside it.**
    @Test func noTreeComesDownOnIt() throws {
        let terrain = try island(), points = forage(on: terrain), home = terrain.landing, trees = FellingRules.trees(among: IslandThings.load(terrain.definition, from: .module), besides: points)
        let tree = try #require(trees.filter { tree in
            let foot = SIMD2(tree.thing.x, tree.thing.z)
            return simd_distance(foot, SIMD2(home.x, home.z)) < 90 && !points.contains { simd_distance(SIMD2($0.x, $0.z), foot) < 6 } && !trees.contains { $0 != tree && simd_distance(SIMD2($0.thing.x, $0.thing.z), foot) < 7 }
        }.min { $0.thing.scale < $1.thing.scale })
        let foot = SIMD2(tree.thing.x, tree.thing.z), camp = try camp(with: Stock(root: 3), tools: [.axe]), earth = Self.dug(round: foot, far: 4)
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        let garden = try enter(camp, at: foot - SIMD2(0, 1.5), facing: 0), engine = garden.engine
        try garden.isle.stand(1.5, from: foot, close: tree.thing.girth + Obstacles.body + 0.05)
        let from = garden.isle.place, looking = engine.player.facing
        func way(_ crops: [SIMD2<Double>]) -> Double { FellingRules.way(of: tree.thing, from: from, looking: looking, on: garden.ground, among: engine.obstacles, rather: points.map { SIMD2($0.x, $0.z) } + crops) }
        func turned(_ a: Double, _ b: Double) -> Double { abs(atan2(sin(a - b), cos(a - b))) }
        // Right where it would come down.
        let first = way([])
        garden.stand(at: foot + SIMD2(sin(first), cos(first)) * 2.1, facing: first)
        let crop = try garden.plant(), second = way([crop.spot])
        #expect(turned(first, second) > 0.15, "or this proves nothing")
        garden.stand(at: from, facing: looking)
        engine.write { $0.isStill = true }
        engine.ask(.cutDown(tree.name))
        try #require(garden.isle.wait(60) { engine.falls == 1 } != nil, "it has not come down")
        let fell = try #require(try camp.store.felled(among: [tree.name], worldID: camp.worldID).first)
        #expect(turned(fell.way, second) < 0.1, "\(fell.way): \(first), \(second)")
    }

    /// **It keeps its ground**: nobody digs there, and nobody lays a fire on it.
    @Test func nothingElseGoesWhereItGrows() throws {
        let garden = try garden(), engine = garden.engine, crop = try garden.plant(), way = crop.spot - garden.place, ahead = simd_normalize(way)
        // From every side of it, and always toward it.
        let earth = garden.ground.earth, ground = crop.point(at: crop.plantedAt).ground
        for n in 0..<4 {
            let way = Double(n) * .pi / 2
            garden.stand(at: crop.spot - SIMD2(sin(way), cos(way)) * DiggingRules.ahead, facing: way)
            engine.ask(.dig)
            #expect(garden.isle.wait(30) { engine.player.errands.isEmpty && !engine.spadework.isAtWork } != nil)
        }
        let fine = Double(Earthwork.fine), changed = (-8...8).flatMap { i in (-8...8).map { (Int((crop.spot.x * fine).rounded()) + i, Int((crop.spot.y * fine).rounded()) + $0) } }.filter { garden.ground.earth[$0.0, $0.1] != earth[$0.0, $0.1] }
        #expect(!changed.isEmpty, "or nobody dug anything")
        #expect(changed.allSatisfy { simd_distance(SIMD2(Double($0.0), Double($0.1)) / fine, crop.spot) > ground }, "they dug it up")
        #expect(try enter(garden.camp, at: garden.place, facing: garden.facing).ground.earth == garden.ground.earth, "tomorrow the ground is another one")
        engine.driver.gain(FireRules.price)
        garden.stand(at: crop.spot - ahead * BuildSpot.ahead, facing: atan2(ahead.x, ahead.y))
        let fires = engine.fires.count
        engine.ask(.build)
        garden.isle.frame()
        #expect(engine.fires.count == fires)
    }
}
