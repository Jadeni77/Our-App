import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// The sweet potatoes that grow wild on the island: finding one, pulling it up, and what becomes of it.
@MainActor @Suite(.fewAtATime) struct IslandRootsTests: DrivesAnIsland {
    /// Somebody a step before the first of them.
    private func beside(_ away: Double = 1.2, with stock: Stock = .none, sound: Recorder? = nil, heard: Heard? = nil) throws -> (isle: Isle, camp: Camp, vine: ForagePoint) {
        let terrain = try island(), points = forage(on: terrain), camp = try camp(with: stock), engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard), isle = try Isle(engine, terrain, points)
        let vine = try #require(points.first { $0.kind == .vine })
        isle.keepTime()
        stand(away, from: vine, isle)
        return (isle, camp, vine)
    }
    private func stand(_ away: Double, from vine: ForagePoint, _ isle: Isle) {
        isle.engine.player.place(x: vine.x, z: vine.z - away, facing: 0, on: isle.terrain)
        isle.engine.write { ($0.heading, $0.pitch) = (0, FollowCamera.restingPitch) }
        isle.frame()
    }

    /// It is lower than the grass. Where one grows that is short, or whoever goes past never knows.
    @Test func theGrassIsShortRoundThem() throws {
        let (isle, _, vine) = try beside()
        let grass = try #require(isle.engine.scene.rootNode.childNodes { node, _ in node.geometry?.firstMaterial?.shaderModifiers?[.geometry] == Shaders.bladeShape }.first?.geometry?.firstMaterial)
        let columns = simd_float4x4(try #require(grass.value(forKey: "meadowLawns") as? NSValue).scnMatrix4Value).columns
        let lawn = [columns.0, columns.1, columns.2, columns.3].first { hypot(Double($0.x) - vine.x, Double($0.y) - vine.z) < 0.01 }
        #expect(lawn.map { Double($0.z) } == ForageField.lawn)
    }

    /// What there is of it to be seen: whether it grows there, and whether somebody has pulled it up and it is still about.
    private func shown(_ vine: ForagePoint, _ isle: Isle) -> [Bool] {
        [isle.engine.forageNodes.isHidden(id: vine.id) == false, isle.engine.pulled?.nodes.childNodes.contains { !$0.isHidden } == true]
    }

    /// **From the button to the sack.** It is theirs as soon as they have asked for it, and written down. What there is to see of that comes after it: they
    /// go up to it, both of their hands are round it, and out it comes. From that very picture on it is that one and not the other, and never both or none.
    @Test func theyPullItUpAndHaveIt() async throws {
        let heard = Heard(), sound = Recorder(), (isle, camp, vine) = try beside(sound: sound, heard: heard), engine = isle.engine, spot = SIMD2(vine.x, vine.z)
        isle.frame()
        await landed()
        #expect(heard.last.offer.tap == .take(vine) && vine.action == .pullUp)
        let before = sound.own.count
        engine.ask(.take(vine))
        isle.frame()
        #expect(try engine.driver.belongings.carried == Stock(root: 1) && camp.stock() == Stock(root: 1))
        #expect(isle.harness.shown.root == 0, "it is in the ground until they have it")
        var changes: [[Bool]] = [], hands: [(away: Double, above: Double)] = [], most = 0.0, isRight = true, isLeft = true
        let took = isle.wait(9) {
            let shown = shown(vine, isle), look = shown + [isle.isHolding]
            if look != changes.last { changes.append(look) }
            if shown[1], hands.isEmpty { hands = isle.hands(from: spot) }
            if let stalks = engine.player.person?.hands?.stalks { most = max(most, Double(stalks.at.y) - isle.terrain.height(atX: Double(stalks.at.x), z: Double(stalks.at.z))) }
            isRight = isRight && shown[0] != shown[1]
            if isle.isHolding, let root = engine.player.person?.hands?.thing?.simdWorldPosition { isLeft = isLeft && simd_distance(isle.palms[1], root) < simd_distance(isle.palms[0], root) }
            return engine.player.errands.isEmpty
        }
        #expect(took != nil && isRight && isLeft)
        // It grows, it is out, its root is in their hand, and that is in the sack.
        #expect(changes == [[true, false, false], [false, true, false], [false, true, true], [false, true, false]], "\(changes)")
        #expect(hands.count == 2 && hands.allSatisfy { $0.away < 0.12 && abs($0.above - Double(Pulling.high)) < 0.06 }, "\(hands)")
        #expect(most > 0.7, "they have it up in front of them: \(most) m")
        #expect(isle.harness.shown.root == 1)
        // What they have thrown aside comes down a moment later.
        _ = isle.wait(1) { false }
        let own = sound.own.dropFirst(before).filter { if case .step = $0 { false } else { true } }
        #expect(own == [.pick, .pull, .earth(isSand: false), .pick], "\(own)")
        await landed()
        #expect(heard.last.offer.tap != .take(vine) && heard.last.carried == Stock(root: 1))
    }

    /// Whoever stands on it gets off it first: with their boots where it grows they would pull at themselves.
    @Test func nobodyStandsOnWhatTheyPullUp() throws {
        let (isle, _, vine) = try beside(0.12), engine = isle.engine
        engine.ask(.take(vine))
        #expect(isle.wait(6) { engine.player.person?.hands?.stalks != nil } != nil)
        let away = simd_distance(isle.place, SIMD2(vine.x, vine.z)), hands = isle.hands(from: SIMD2(vine.x, vine.z))
        #expect(away > 0.42, "\(away)")
        #expect(hands.allSatisfy { $0.away < 0.12 }, "\(hands)")
    }

    /// **They change their mind**, before their hands are at it or while it holds out. It is out of the ground all the same, and falls over there.
    @Test(arguments: [0.4, 2.0]) func whoWalksOffHasItAsWell(after seconds: Double) throws {
        let (isle, _, vine) = try beside(), engine = isle.engine
        engine.ask(.take(vine))
        _ = isle.wait(seconds) { false }
        #expect(shown(vine, isle) == [seconds < 1, seconds > 1])
        engine.write { $0.input = SIMD2(0, -1) }
        isle.frame()
        isle.frame()
        #expect(shown(vine, isle) == [false, true] && isle.harness.shown.root == 1)
        _ = isle.wait(1.5) { false }
        let plant = try #require(engine.pulled?.nodes.childNodes.first { !$0.isHidden }), places = try #require(plant.geometry?.sources(for: .vertex).first).places.map { plant.simdPosition + $0 }
        let high = places.map { Double($0.y) - isle.terrain.height(atX: Double($0.x), z: Double($0.z)) }.max()!
        #expect(high < 0.3 && simd_distance(places[0], SIMD3(Float(vine.x), places[0].y, Float(vine.z))) < 1, "\(high)")
    }

    /// **They roast one of theirs, and are less hungry.** It is a root that is on the stick then, and there is one less in the sack. The same with a fish.
    @Test(arguments: [Supply.root, .fish]) func theyRoastOne(_ food: Supply) async throws {
        var had = Stock(wood: 2)
        had[food] = 2
        let heard = Heard(), camp = try camp(with: had), terrain = try island(), isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true, heard: heard), terrain, forage(on: terrain))
        let engine = isle.engine, home = try #require(engine.driver.hearths.first).fire
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 1_100, isNight: false, now: Date())
        engine.driver.gain(Stock(wood: 5))
        for _ in 0..<5 { engine.driver.feed(home.id) }
        try isle.stand(2.3, from: SIMD2(home.x, home.z))
        isle.frame()
        await landed()
        #expect(heard.last.offer.tap == .roast(home.id, food))
        let full = engine.driver.state.food, meat = isle.harness.meat.geometry
        engine.ask(.roast(home.id, food))
        isle.frame()
        #expect(full < 0.8 && abs(engine.driver.state.food - min(full + RoastRules.fills(food), 1)) < 0.001)
        #expect(try engine.driver.belongings.carried[food] == 1 && camp.stock()[food] == 1)
        #expect(isle.wait(6) { !isle.harness.meat.isHidden } != nil && isle.harness.meat.geometry !== meat && isle.harness.shown[food] == 1)
        #expect(isle.harness.food == food)
        #expect(isle.harness.meat.geometry?.firstMaterial?.value(forKey: "fires") != nil, "it is black")
        #expect(isle.wait(14) { engine.player.errands.isEmpty } != nil)
    }

    /// **It grows again**, and then it is there as it was.
    @Test func afterMostOfADayThereIsAnotherOne() throws {
        let (isle, _, vine) = try beside(), engine = isle.engine
        engine.ask(.take(vine))
        #expect(isle.wait(9) { engine.player.errands.isEmpty } != nil)
        isle.frame()
        #expect(shown(vine, isle)[0] == false && engine.driver.offer != vine)
        engine.wallClock = { [now = isle.today] in now + ForageField.regrowthSeconds + 1 }
        isle.frame()
        isle.frame()
        #expect(shown(vine, isle)[0])
    }

    /// Before anybody looks each of them has been drawn once, or the first one that they pull up would hold up the picture. After that none is there.
    @Test func itIsRehearsed() throws {
        let terrain = try island(), camp = try camp(), engine = makeEngine(terrain, camp: camp, isDressed: true), isle = try Isle(engine, terrain, [], isShown: false)
        isle.frame()
        #expect(engine.pulled?.nodes.childNodes.count == 2)
        for _ in 0...IslandEngine.framesUnseen { isle.frame() }
        #expect(engine.pulled?.nodes.childNodes.isEmpty == true)
    }
}
