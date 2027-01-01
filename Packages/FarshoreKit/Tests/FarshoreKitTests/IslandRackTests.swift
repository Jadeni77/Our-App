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
        #expect(shelves.outdoors.allSatisfy { (($0.value(forKey: "outdoorLook") as? NSValue)?.scnVector4Value.x ?? 0) > 0 }, "nobody has told all of it how light it is, and it would be black")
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

    /// **Not over a hole that they have just dug there,** though they have not moved since.
    @Test func nobodyBuildsOneOverAHole() async throws {
        let home = try home(having: RackRules.price), player = home.player
        await landed()
        #expect(home.heard.last.offer.hold == .buildRack && home.engine.spade.offer.tap == .dig)
        home.ask(.dig)
        try #require(home.isle.wait(25) { player.errands.isEmpty && !home.engine.spadework.isAtWork } != nil, "they are still at it")
        let ground = home.engine.heap.terrain, room = RackRules.place(from: home.isle.place, facing: player.facing, on: ground, among: home.engine.obstacles, fires: home.engine.fires, shelters: [], racks: [], clearOf: home.isle.forage)
        #expect(ground.earth != home.isle.terrain.earth, "nobody has dug there")
        await landed()
        #expect((home.heard.last.offer.hold == .buildRack) == (room != nil), "\(home.heard.last.offer)")
        home.ask(.buildRack)
        #expect(home.engine.racks.first?.place == room)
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

    /// **Whoever is down on their knees gets up first.** They would be on their feet from one picture to the next.
    @Test func theyGetUpForIt() throws {
        let home = try home(having: Stock(wood: 3), in: Stock.none), player = home.player, person = try #require(player.person)
        // Where they would stand for it. Whoever has to walk there gets up anyway.
        try home.stand(0, Rack.front)
        let ahead = player.ahead(0.5)
        player.see(to: Errand(act: .gather, spot: SIMD2(ahead.x, ahead.z), edge: 0))
        home.ask(.putIn(try home.rack.id))
        #expect(player.errands.count == 2)
        var tall: [Float] = []
        try home.work { tall.append(person.tall) }
        let least = tall.min() ?? 0, most = tall.max() ?? 0, jump = zip(tall, tall.dropFirst()).map { abs($1 - $0) }.max() ?? 1
        #expect(least < most - 0.4 && jump < 0.08, "from \(least) m to \(most) m, and by \(jump) m in one picture")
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

    /// **What cannot be written down has not happened.** The phone is full, and they have what they had, and so has the rack.
    @Test(arguments: [nil, Stock(wood: 3), Stock.none]) func whatCannotBeWrittenDownHasNotHappened(_ holds: Stock?) async throws {
        let terrain = try island(), fire = SIMD2(terrain.landing.x, terrain.landing.z), heard = Heard()
        let camp = try UnwritableStore(fireAtX: fire.x, z: fire.y, with: Stock(wood: 8, stone: 5), rack: holds.map { (Rack.Place(x: fire.x + 2.3, z: fire.y, yaw: .pi / 2), $0) })
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false) { heard.hear($0) }, player = engine.player, renderer = frames()
        var time = 0.0
        func draw(_ n: Int = 1) {
            for _ in 0..<n {
                time += 1.0 / 30
                engine.draw(renderer, at: time)
            }
        }
        draw(8)
        let racks = engine.racks, carried = engine.driver.belongings.carried, at = racks.first?.spot(0.3, 1.5) ?? fire + SIMD2(sin(0.4), cos(0.4)) * 3.3
        player.place(x: at.x, z: at.y, facing: racks.first.map { atan2($0.place.x - at.x, $0.place.z - at.y) } ?? 1.97, on: terrain)
        draw(10)
        await landed()
        let offer = heard.last.offer, asked: [IslandEngine.Request]
        if let rack = racks.first {
            asked = rack.holds == .none ? [.takeDown(rack.id)] : [.putIn(rack.id), .takeOut(rack.id, .wood, isAll: false)]
            #expect(offer.tap == .putIn(rack.id, Stock(wood: 8, stone: 5)) && (offer.hold == .takeDown(rack.id)) == (rack.holds == .none), "\(offer)")
        } else {
            asked = [.buildRack]
            #expect(offer.hold == .buildRack, "\(offer)")
        }
        for what in asked {
            engine.ask(what)
            draw()
        }
        #expect(engine.racks == racks && engine.driver.belongings.carried == carried && player.errands.isEmpty)
    }

    /// **Nobody digs up what it stands on**, from wherever they do it, nor what somebody stands on who takes something out of it.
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
                let under = dig.points.filter { $0.heights.last != $0.heights.first && rack.away(from: $0.at) < 0.4 }.count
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

    /// **Nor with their hands at something else, or full**: at a tree, with the spade, and with a log on their shoulder.
    @Test func withTheirHandsFullNothingIsOffered() async throws {
        let terrain = try island(), points = forage(on: terrain), camp = try camp(with: .none), things = IslandThings.load(terrain.definition, from: .module), solid = Obstacles(things.map(\.obstacle)), now = Date()
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - terrain.landing.x, $0.thing.z - terrain.landing.z) < 90 }.sorted { $0.thing.scale < $1.thing.scale }
        func at(_ tree: Tree, _ x: Double, _ z: Double) -> SIMD2<Double> { SIMD2(tree.thing.x + x, tree.thing.z + z) }
        // To the left of whoever stands in front of that tree, which is where they look when they strike it, there is a rack, and behind that a log of another one.
        let tree = try #require(trees.first { tree in
            [(-1.6, 0.2), (0, 1.3), (-3.1, 1.2), (-3.1, -0.8), (-3.9, 0.2)].map { at(tree, $0.0, $0.1) }.allSatisfy { spot in
                solid.isClear(x: spot.x, z: spot.y, radius: 0.6) && !points.contains { hypot($0.x - spot.x, $0.z - spot.y) < 2 } && abs(terrain.height(atX: spot.x, z: spot.y) - terrain.height(atX: tree.thing.x, z: tree.thing.z)) < 0.6
            }
        })
        let other = try #require(trees.first { hypot($0.thing.x - tree.thing.x, $0.thing.z - tree.thing.z) > 9 }), lies = at(tree, -3.1, 0.2), log = LogName(tree: other.name, n: 0), stands = at(tree, -1.6, 0.2)
        try camp.store.lightTheFirstFire(at: SIMD2(terrain.landing.x, terrain.landing.z), worldID: camp.worldID, now: now)
        try camp.store.fell(FelledTree(tree: other.name, mark: SIMD2(other.thing.x, other.thing.z + 1), way: 0, logs: [.init(x: lies.x, z: lies.y, yaw: 0)]), worldID: camp.worldID, now: now)
        try camp.store.gather(RackRules.price + Stock(wood: 3), worldID: camp.worldID, now: now)
        try camp.store.put(Stock(wood: 3), into: try camp.store.build(rackAt: Rack.Place(x: stands.x, z: stands.y, yaw: .pi / 2), worldID: camp.worldID, now: now), by: UUID(), worldID: camp.worldID, now: now)
        let heard = Heard(), home = Home(try Isle(makeEngine(terrain, camp: camp, isDressed: true, heard: heard), terrain, points), camp, Recorder(), heard), player = home.player
        func isOffered() async -> Bool { await landed(); return !heard.last.shelf.isEmpty }

        home.stand(at: at(tree, 0, 1.3), facing: .pi)
        #expect(await isOffered())
        home.ask(.cutDown(tree.name))
        try #require(home.isle.wait(8) { home.engine.strokes > 0 } != nil, "nobody is at that tree")
        #expect(await !isOffered() && player.isFelling)
        home.ask(.stop)
        try #require(home.isle.wait(5) { !player.isFelling && player.errands.isEmpty } != nil)

        let open = try [(0.2, 1.3), (-0.5, 1.6), (0.5, 1.9), (0.2, -1.4), (-0.5, -1.7), (0.5, -1.9)].first { x, z in
            try home.stand(x, z)
            return home.engine.spade.offer != .nothing
        }
        #expect(await isOffered() && open != nil)
        home.ask(home.engine.spade.offer.tap == .dig ? .dig : .level)
        try #require(home.isle.wait(8) { player.isDigging } != nil, "nobody digs")
        #expect(await !isOffered())
        home.ask(.stop)
        try #require(home.isle.wait(8) { !player.isDigging && player.errands.isEmpty } != nil)

        home.stand(at: lies - SIMD2(0.7, 0), facing: .pi / 2)
        #expect(await isOffered())
        home.ask(.lift(log))
        try #require(home.isle.wait(8) { player.shouldered != nil } != nil, "it lies there still")
        #expect(await !isOffered())
    }

    /// **What only lies on the ground makes way for it**, a stick as well as a shell. And so it does for a trap.
    @Test(arguments: [PlacementKind.rack, .trap]) func whatLiesThereMakesWay(for what: PlacementKind) throws {
        let terrain = try island(), points = forage(on: terrain), camp = try camp(), middle = terrain.landing, stick = try aStick(on: terrain, points)
        let shells = IslandThings.load(terrain.definition, from: .module).filter { $0.kind == .shell && hypot($0.x - middle.x, $0.z - middle.z) < 80 }, shell = try #require(shells.first)
        for spot in [SIMD2(stick.x, stick.z), SIMD2(shell.x, shell.z)] {
            let place = Shelter.Place(x: spot.x, z: spot.y, yaw: 0)
            try camp.store.gather(what == .trap ? TrapRules.price : RackRules.price, worldID: camp.worldID, now: Date())
            _ = what == .trap ? try camp.store.set(trapAt: place, worldID: camp.worldID, now: Date()) : try camp.store.build(rackAt: place, worldID: camp.worldID, now: Date())
        }
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true), terrain, points), engine = isle.engine
        func isHidden(_ shell: IslandThing) -> Bool? {
            let foot = shell.stance(on: terrain).columns.3
            return engine.scene.rootNode.childNodes { node, _ in node.geometry != nil && simd_distance(node.simdWorldTransform.columns.3, foot) < 0.001 }.first?.isHidden
        }
        try isle.stand(1.5, from: SIMD2(stick.x, stick.z))
        isle.frame()
        #expect(engine.forageNodes.isHidden(id: stick.id) == true && engine.driver.offer == nil)
        #expect(isHidden(shell) == true && shells.contains { isHidden($0) == false })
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
        #expect(home.player.errands.count == 1, "nobody takes it apart")
        try home.work()
        for _ in 0..<20 { home.isle.frame() }
        #expect(home.isle.harness.shown == Stock(wood: 8, stone: 5) && home.engine.shelves.childNodes.allSatisfy(\.childNodes.isEmpty), "there is still something of it")
    }
}
