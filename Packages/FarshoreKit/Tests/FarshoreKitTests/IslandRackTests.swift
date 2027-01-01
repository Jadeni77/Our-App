import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// The racks of the island, from the button to the store and back.
///
/// Where one can stand and how much goes into it is in `RackRulesTests`, what their hands do there in `RackingTests`, and what is kept of it in `RackStoreTests`. This one is
/// about who is asked, what is written down when, and what else there is on an island.
@MainActor @Suite(.fewAtATime) struct IslandRackTests: DrivesAnIsland {
    /// Somebody beside the fire that they have from the beginning.
    @MainActor private final class Home {
        let isle: Isle, camp: Camp, sound: Recorder, heard: Heard
        var engine: IslandEngine { isle.engine }
        var player: PlayerNode { engine.player }
        /// The one that stands there.
        var rack: Rack { get throws { try #require(engine.racks.first) } }

        init(_ isle: Isle, _ camp: Camp, _ sound: Recorder, _ heard: Heard) { (self.isle, self.camp, self.sound, self.heard) = (isle, camp, sound, heard) }

        func stand(at spot: SIMD2<Double>, facing: Double) {
            player.place(x: spot.x, z: spot.y, facing: facing, on: isle.terrain)
            let finger = facing - engine.vantage.turned
            engine.write { ($0.heading, $0.input) = (finger, .zero) }
            for _ in 0..<10 { isle.frame() }
        }
        /// So far to the right of the middle of it and in front of it, or behind it, and looking at it.
        func stand(_ x: Double, _ z: Double) throws {
            let rack = try rack, at = rack.spot(x, z), way = SIMD2(rack.place.x, rack.place.z) - at
            stand(at: at, facing: atan2(way.x, way.y))
        }
        func ask(_ what: IslandEngine.Request) {
            engine.ask(what)
            isle.frame()
        }
        /// Until they are done with all that they have been asked for.
        func work(_ look: () -> Void = {}) throws { try #require(isle.wait(15) { look(); return player.errands.isEmpty } != nil, "they are still at it") }
        /// What there is written down, for whoever opens the island tomorrow.
        func written() throws -> (racks: [Rack], carried: Stock) {
            let store = WorldStore(context: ModelContext(camp.container))
            return (try store.racks(worldID: camp.worldID), try store.stock(worldID: camp.worldID))
        }
        func isOpen(_ spot: SIMD2<Double>) -> Bool { engine.obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.02) }
    }

    /// - Parameter holds: what is in the one that stands beside the fire. There is none without that.
    private func home(having carried: Stock, in holds: Stock? = nil, tools: Set<Tool> = Set(Tool.allCases)) throws -> Home {
        let terrain = try island(), points = forage(on: terrain), camp = try camp(with: carried, tools: tools), fire = SIMD2(terrain.landing.x, terrain.landing.z), now = Date()
        try camp.store.lightTheFirstFire(at: fire, worldID: camp.worldID, now: now)
        let turn = 0.4, begin = fire + SIMD2(sin(turn), cos(turn)) * 3.3, facing = turn + 1.57
        if let holds {
            let solid = Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle)), fires = [FirePosition(id: UUID(), x: fire.x, z: fire.y)]
            let place = try #require(RackRules.place(from: begin, facing: facing, on: terrain, among: solid, fires: fires, shelters: [], racks: [], clearOf: points))
            try camp.store.gather(RackRules.price + holds, worldID: camp.worldID, now: now)
            try camp.store.put(holds, into: try camp.store.build(rackAt: place, worldID: camp.worldID, now: now), by: UUID(), worldID: camp.worldID, now: now)
        }
        let sound = Recorder(), heard = Heard(), engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard)
        let home = Home(try Isle(engine, terrain, points), camp, sound, heard)
        if holds == nil { home.stand(at: begin, facing: facing) } else { try home.stand(0.3, 1.5) }
        return home
    }

    /// **All that it is made of has been drawn before anybody sees a picture**, and is gone by then: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingOfItIsNewWhenTheyBuildOne() throws {
        let terrain = try island(), isle = try Isle(makeEngine(terrain, camp: try camp(), isDressed: true), terrain, forage(on: terrain), isShown: false), shelves = isle.engine.shelves
        func shown(_ node: SCNNode) -> [SCNNode] { node.isHidden || node.opacity == 0 ? [] : (node.geometry == nil ? [] : [node]) + node.childNodes.flatMap(shown) }
        let paints = Set(shelves.outdoors.map(ObjectIdentifier.init))
        #expect(shown(shelves).isEmpty && paints.count == 5)
        for _ in 0..<IslandEngine.framesUnseen {
            isle.frame()
            // In the picture, or it would not be drawn.
            let eye = isle.engine.camera.simdWorldPosition, front = isle.engine.camera.simdWorldFront
            let there = shown(shelves).filter { simd_dot(simd_normalize($0.simdWorldPosition - eye), front) > 0.9 }
            #expect(Set(there.flatMap { $0.geometry?.materials ?? [] }.map(ObjectIdentifier.init)) == paints)
        }
        isle.frame()
        #expect(shown(shelves).isEmpty)
    }

    // MARK: - Building one

    /// **From the button to the store and back.** It is paid for and written down as soon as they have asked for it. What there is to see of that comes after it, and whoever
    /// opens the island tomorrow finds it as it was left.
    @Test func theyBuildOneBesideTheFire() async throws {
        let home = try home(having: Stock(wood: 8, stone: 5)), before = try home.written(), player = home.player
        await landed()
        #expect(home.heard.last.offer.hold == .buildRack && before.racks.isEmpty, "\(home.heard.last.offer)")
        home.ask(.buildRack)
        let rack = try home.rack, after = try home.written()
        #expect(after.racks == [rack] && after.carried == Stock(stone: 1) && rack.holds == .none)
        #expect(player.errands.count == 1 && !home.isOpen(SIMD2(rack.place.x, rack.place.z)))
        try home.work()
        #expect(simd_distance(home.isle.place, rack.stand(for: home.isle.place).at) < 0.12)
        #expect(home.sound.own.filter { $0 == .clack }.count == 4 && home.sound.own.contains(.cord), "\(home.sound.own)")
        await landed()
        #expect(home.heard.last.offer.hold == .takeDown(rack.id) && home.heard.last.offer.tap == .putIn(rack.id, Stock(stone: 1)), "\(home.heard.last.offer)")

        let again = makeEngine(home.isle.terrain, camp: home.camp)
        #expect(again.racks == [rack] && !again.obstacles.isClear(x: rack.place.x, z: rack.place.z, radius: 0.1))
    }

    // MARK: - Putting things into it, and taking them out

    /// Everything that they carry goes in with one tap, as far as there is room for it, and what there is no room for stays with them.
    @Test func everythingGoesInAtOnce() async throws {
        let home = try home(having: Stock(wood: 6, stone: 3, meat: 5, root: 2), in: Stock(wood: 4, meat: 14)), rack = try home.rack, load = Stock(wood: 6, stone: 3, meat: 2, root: 2)
        await landed()
        #expect(home.heard.last.offer == Offer(tap: .putIn(rack.id, load)), "\(home.heard.last.offer)")
        home.ask(.putIn(rack.id))
        let after = try home.written(), holds = Stock(wood: 10, stone: 3, meat: 16, root: 2)
        #expect(after.racks.map(\.holds) == [holds] && after.carried == Stock(meat: 3) && home.engine.racks == after.racks, "\(after)")
        #expect(home.player.errands.count == 1)
        try home.work()
        await landed()
        #expect(home.heard.last.offer == Offer(tap: .putIn(rack.id, .none)) && home.heard.last.carried == Stock(meat: 3), "\(home.heard.last.offer)")
        home.ask(.putIn(rack.id))
        #expect(home.player.errands.isEmpty && home.engine.racks == after.racks)
    }

    /// One of them with a tap, and as many as they can carry if it is held. What can be had is on the buttons, and nothing else.
    @Test func theyTakeOneOrAsManyAsTheyCanCarry() async throws {
        let home = try home(having: Stock(wood: 3, root: 8), in: Stock(wood: 9, stone: 2, root: 5)), rack = try home.rack
        func can(_ supply: Supply) -> Offer { home.heard.last.shelf[supply] ?? .nothing }
        await landed()
        #expect(can(.wood) == Offer(tap: .takeOut(rack.id, .wood), hold: .takeLots(rack.id, .wood)) && can(.stone).tap == .takeOut(rack.id, .stone))
        #expect(Set(home.heard.last.shelf.keys) == [.wood, .stone, .root], "there is no meat in it")
        home.ask(.takeOut(rack.id, .wood, isAll: false))
        #expect(try home.written().racks.map(\.holds) == [Stock(wood: 8, stone: 2, root: 5)] && home.written().carried == Stock(wood: 4, root: 8))
        try home.work()
        home.ask(.takeOut(rack.id, .wood, isAll: true))
        #expect(try home.written().racks.map(\.holds) == [Stock(wood: 4, stone: 2, root: 5)] && home.written().carried == Stock(wood: 8, root: 8))
        try home.work()
        for isAll in [false, true] { home.ask(.takeOut(rack.id, .root, isAll: isAll)) }
        #expect(try home.written().carried == Stock(wood: 8, root: 8) && home.player.errands.isEmpty, "they had no room for that")
    }

    /// Whoever taps three times gets three of them, and goes there once.
    @Test func whoTapsAgainTakesItWithTheRest() throws {
        let home = try home(having: .none, in: Stock(stone: 6)), rack = try home.rack
        home.ask(.takeOut(rack.id, .stone, isAll: false))
        try #require(home.isle.wait(5) { home.player.errands.first?.isReached == true } != nil)
        for _ in 0..<2 { home.ask(.takeOut(rack.id, .stone, isAll: false)) }
        #expect(home.player.errands.count == 1)
        #expect(try home.written().racks.map(\.holds) == [Stock(stone: 3)] && home.written().carried == Stock(stone: 3))
        try home.work()
        #expect(home.isle.harness.shown == Stock(stone: 3))
    }

    /// **Whoever walks off in the middle of it has all of it done**, as it is written down: what they have not let go of is where it was going, and nothing is there twice.
    @Test(arguments: [false, true]) func whoWalksOffLeavesNothingHalfDone(isPutIn: Bool) throws {
        let home = try home(having: isPutIn ? Stock(wood: 6, stone: 4) : .none, in: isPutIn ? Stock.none : Stock(wood: 6, stone: 4)), rack = try home.rack
        if isPutIn { home.ask(.putIn(rack.id)) } else { for kind in [Supply.wood, .stone] { home.ask(.takeOut(rack.id, kind, isAll: true)) } }
        let after = try home.written()
        try #require(home.isle.wait(5) { home.player.errands.first?.isReached == true } != nil)
        for _ in 0..<12 { home.isle.frame() }
        #expect(!home.player.errands.isEmpty, "they are done already")
        home.engine.write { $0.input = SIMD2(0, -1) }
        for _ in 0..<60 { home.isle.frame() }
        #expect(home.player.errands.isEmpty && simd_distance(home.isle.place, SIMD2(rack.place.x, rack.place.z)) > 2)
        let now = try home.written()
        #expect(now.racks == after.racks && now.carried == after.carried && home.engine.racks == after.racks)
        #expect(after.racks.map(\.holds) == [isPutIn ? Stock(wood: 6, stone: 4) : .none] && home.isle.harness.shown == after.carried, "\(home.isle.harness.shown)")
    }

    /// **Nobody digs up what it stands on**, from wherever they do it.
    @Test func whatItStandsOnIsNotDugUp() throws {
        let home = try home(having: .none, in: Stock.none), rack = try home.rack
        var asked = 0, worst = (under: 0, what: "")
        for (x, z) in [(0, 1.0), (0, 1.4), (0, -1.0), (0, -1.4), (1.5, 0), (-1.5, 0), (1.3, 0.9), (-1.3, -0.9)] {
            for what in [IslandEngine.Request.dig, .level] {
                try home.stand(x, z)
                home.ask(what)
                home.isle.frame()
                guard let dig = home.player.errands.first?.digs?.all else { continue }
                asked += 1
                let under = dig.points.filter { $0.heights.last != $0.heights.first && rack.away(from: $0.at) < 0.1 }.count
                if under > worst.under { worst = (under, "\(under) spots under it, as they \(what) at \(x), \(z)") }
            }
        }
        #expect(asked > 2 && worst.under == 0, "\(asked) times, \(worst.what)")
    }

    /// Whoever has it at their back does not mean it, and whoever has their spear over their shoulder means something else.
    @Test func withTheirBackToItNothingIsOffered() async throws {
        let home = try home(having: Stock(stone: 2), in: Stock(wood: 3)), rack = try home.rack
        home.stand(at: rack.spot(0, 1.2), facing: rack.place.yaw)
        await landed()
        #expect(home.heard.last.shelf.isEmpty && home.heard.last.offer.tap != .putIn(rack.id, Stock(stone: 2)), "\(home.heard.last.offer)")
        home.ask(.putIn(rack.id))
        home.ask(.takeOut(rack.id, .wood, isAll: true))
        #expect(try home.written().racks == [rack] && home.written().carried == Stock(stone: 2))
        try home.stand(0.3, 1.2)
        await landed()
        #expect(!home.heard.last.shelf.isEmpty)
        home.ask(.aim)
        try #require(home.isle.wait(3) { home.player.isReady } != nil)
        await landed()
        #expect(home.heard.last.shelf.isEmpty && home.heard.last.offer == .nothing)
    }

    // MARK: - Taking it down

    /// An empty one comes down again, and then there is nothing of it: what it was made of is theirs, one can walk where it stood, and another one can be built.
    @Test func anEmptyOneComesDown() async throws {
        let home = try home(having: .none, in: Stock(stone: 1)), rack = try home.rack, middle = SIMD2(rack.place.x, rack.place.z)
        await landed()
        #expect(home.heard.last.offer.hold == nil, "there is something in it")
        home.ask(.takeDown(rack.id))
        #expect(try home.written().racks == [rack])
        home.ask(.takeOut(rack.id, .stone, isAll: false))
        try home.work()
        await landed()
        #expect(home.heard.last.offer == Offer(tap: .putIn(rack.id, Stock(stone: 1)), hold: .takeDown(rack.id)), "\(home.heard.last.offer)")
        home.ask(.takeDown(rack.id))
        #expect(try home.written().racks.isEmpty && home.written().carried == Stock(wood: 8, stone: 5) && home.engine.racks.isEmpty && home.isOpen(middle))
        try home.work()
        for _ in 0..<20 { home.isle.frame() }
        #expect(home.isle.harness.shown == Stock(wood: 8, stone: 5) && home.engine.shelves.childNodes.allSatisfy(\.childNodes.isEmpty), "there is still something of it")
    }
}
