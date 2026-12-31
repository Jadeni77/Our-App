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
            engine.wallClock = { [unowned self] in isle.today + later }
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
        /// As whoever opens the island next will find it.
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
        // As large as what they make level at once, and a little lower than it was.
        var earth = Earthwork()
        let fine = Double(Earthwork.fine), middle = place * fine, far = Int(DiggingRules.round * fine)
        for i in -far...far {
            for j in -far...far where hypot(Double(i), Double(j)) <= DiggingRules.round * fine { earth[Int(middle.x.rounded()) + i, Int(middle.y.rounded()) + j] = -0.02 }
        }
        try camp.store.dig(earth, at: Set(earth.plots.keys), worldID: camp.worldID, now: Date())
        return try enter(camp, at: place, facing: 0.7)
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
        let noises = garden.sound.own.count, ground = garden.ground
        engine.ask(.plant)
        garden.isle.frame()
        let crop = try #require(engine.crops.first)
        #expect(try engine.driver.belongings.carried == Stock(root: 2) && garden.camp.stock() == Stock(root: 2) && garden.written().crops.map(\.cell) == [crop.cell])
        #expect(garden.isle.harness.shown.root == 3, "it is on their back until they take it out")
        var isLit = true
        var changes: [[Bool]] = [], hands: [(away: Double, above: Double)] = [], heights: [Double] = []
        try garden.work {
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
        #expect(garden.isle.harness.shown.root == 2)
        #expect(heights.first == 0 && zip(heights, heights.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 } && Self.heaped.contains(heights.last!), "\(heights.last!)")
        #expect(try garden.written().earth == garden.ground.earth)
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
        engine.ask(.take(ripe))
        garden.isle.frame()
        #expect(try engine.driver.belongings.carried == Stock(root: 3) && garden.camp.stock() == Stock(root: 3) && garden.written().crops.isEmpty && engine.crops.isEmpty)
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
        #expect(try garden.written().earth == garden.ground.earth)
    }

    /// One comes out and the next goes in, right after that and in the same place. Neither of them looks like the other, and the earth ends up as it should.
    @Test func theNextOneCanGoWhereThatWas() throws {
        let garden = try garden(with: .one(.root)), engine = garden.engine, crop = try garden.plant(), ground = garden.ground.earth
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
        #expect(try garden.written().earth == ground && garden.written().crops.map(\.cell) == [crop.cell])
        #expect(try garden.wide(next) < 0.35)
    }

    /// **It keeps its ground**: nobody digs there, lays a fire on it or puts anything over it, and no stick comes to lie in it.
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
        engine.driver.gain(FireRules.price)
        garden.stand(at: crop.spot - ahead * BuildSpot.ahead, facing: atan2(ahead.x, ahead.y))
        let fires = engine.fires.count
        engine.ask(.build)
        garden.isle.frame()
        #expect(engine.fires.count == fires)
    }
}
