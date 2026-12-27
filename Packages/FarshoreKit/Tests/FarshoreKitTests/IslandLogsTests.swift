import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// The logs of the island, from the button to the store and back.
///
/// How somebody carries one is in `CarryingTests` and `HaulingTests`, how it comes down in `LogsTests`, and what becomes
/// of it on a fire in `BurningLogTests`. This one is about who is asked, what is written down, and what there is to see
/// and hear of it meanwhile.
@MainActor
struct IslandLogsTests: DrivesAnIsland {
    /// Somebody at one of the logs of a tree that was cut down on another day. There may be a fire three steps away.
    private struct Woodpile {
        let isle: Isle, camp: Camp, tree: Tree, spot: SIMD2<Double>, fire: UUID?
        @MainActor var engine: IslandEngine { isle.engine }
        @MainActor var logs: Logs { engine.woodcutting!.nodes.logs }
        var name: LogName { LogName(tree: tree.name, n: 0) }

        /// Where it is as whoever opens the island next will find it. `nil` if there is no such log.
        func written() throws -> FelledTree.Log? {
            try #require(try WorldStore(context: ModelContext(camp.container)).felled(among: [tree.name], worldID: camp.worldID).first).logs[0]
        }
        /// Seconds until that fire is out.
        @MainActor var left: Double { engine.driver.hearths.first { $0.fire.id == fire }?.left ?? -1 }
        @MainActor func isOpen(_ spot: SIMD2<Double>) -> Bool { engine.obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.02) }

        /// It is on their shoulder.
        @MainActor func lift() throws {
            engine.ask(.lift(name))
            try #require(isle.wait(8) { engine.player.shouldered != nil } != nil, "it is not on their shoulder")
        }

        /// They go there, as far as that is from it.
        @MainActor func walk(to spot: SIMD2<Double>, within off: Double) throws {
            defer { engine.write { $0.input = .zero } }
            try #require(isle.wait(20) {
                let way = spot - isle.place
                engine.write { ($0.heading, $0.input) = (atan2(way.x, way.y), SIMD2(0, 1)) }
                return simd_length(way) < off
            } != nil, "they never get there")
        }
    }

    /// Dry, level and open, with nothing to be had and nothing in the way for five metres round it.
    private func clearing(on terrain: Terrain, _ things: [IslandThing], _ points: [ForagePoint]) throws -> SIMD2<Double> {
        let solid = Obstacles(things.map(\.obstacle)), middle = terrain.landing
        for away in stride(from: 12.0, to: 58, by: 1.5) {
            for turn in stride(from: 0.0, to: 6.28, by: 0.15) {
                let spot = SIMD2(middle.x + cos(turn) * away, middle.z + sin(turn) * away)
                let heights = [SIMD2(0.0, 0), SIMD2(4, 0), SIMD2(-4, 0), SIMD2(0, 4), SIMD2(0, -4)].map { terrain.height(atX: spot.x + $0.x, z: spot.y + $0.y) }
                guard heights.min()! > terrain.definition.seaLevel + 0.4, heights.max()! - heights.min()! < 1.2, solid.isClear(x: spot.x, z: spot.y, radius: 5),
                      !points.contains(where: { hypot($0.x - spot.x, $0.z - spot.y) < 5 }) else { continue }
                return spot
            }
        }
        throw NowhereToGo()
    }
    private struct NowhereToGo: Error {}

    /// A stick that is not far from home, with nothing else to be had near it and room round it.
    private func aStick(on terrain: Terrain, _ points: [ForagePoint]) throws -> ForagePoint {
        let solid = Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle))
        return try #require(points.first { point in
            point.supply == .wood && solid.isClear(x: point.x, z: point.z, radius: 2.4) && hypot(point.x - terrain.landing.x, point.z - terrain.landing.z) < 45
                && !points.contains { $0 != point && hypot($0.x - point.x, $0.z - point.z) < ProximityRules.reachDistance + 1.4 }
        })
    }

    /// - Parameters:
    ///   - left: how much is left in the fire beside it, if there is one.
    ///   - onto: where the log lies. Otherwise it is out in the open.
    private func woodpile(left: Double? = nil, onto: ((Terrain, [ForagePoint]) throws -> SIMD2<Double>)? = nil, with stock: Stock = .none, sound: Loudspeaker? = nil, heard: Heard? = nil) throws -> Woodpile {
        let terrain = try island(), camp = try camp(with: stock), things = IslandThings.load(terrain.definition, from: .module), points = forage(on: terrain)
        let open = try clearing(on: terrain, things, points), spot = try onto?(terrain, points) ?? open
        // One that can be seen from home, so that nobody has to wait for it.
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - terrain.landing.x, $0.thing.z - terrain.landing.z) < 50 && hypot($0.thing.x - spot.x, $0.thing.z - spot.y) > 8 }
        let tree = try #require(trees.min { $0.thing.scale < $1.thing.scale })
        try camp.store.place(kind: .campfire, x: terrain.landing.x, z: terrain.landing.z, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -100))
        let hearth = open + SIMD2(-3.4, 0), fire = left == nil ? nil : try camp.store.place(kind: .campfire, x: hearth.x, z: hearth.y, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -50)).id
        // The other one lies where it came down.
        let foot = SIMD2(tree.thing.x, tree.thing.z), felled = FelledTree(tree: tree.name, mark: foot + SIMD2(0, 1), way: 0, logs: [.init(x: spot.x, z: spot.y, yaw: 0.3), .init(x: foot.x, z: foot.y + 2.4, yaw: 0)])
        try camp.store.fell(felled, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard), terrain, points)
        if let left {
            // On a mild day, for as long as it takes.
            isle.engine.driver.step(playerX: hearth.x, playerZ: hearth.y, playerHeight: 100, dt: FireRules.full - left, isNight: false, now: Date())
        }
        let log = try #require(isle.engine.woodcutting?.nodes.logs[LogName(tree: tree.name, n: 0)])
        try isle.stand(1.1, from: spot, close: Double(log.wood.thick * log.size) + Obstacles.body + 0.1)
        let facing = isle.engine.player.facing
        isle.engine.write { $0.heading = facing }
        for _ in 0..<30 { isle.frame() }
        return Woodpile(isle: isle, camp: camp, tree: tree, spot: spot, fire: fire)
    }

    // MARK: - From one place to another

    /// **From the button to the store and back.** It is offered, they take it on their shoulder, carry it off, and put it down
    /// again. There it lies, and there whoever opens the island tomorrow finds it.
    @Test func aLogIsCarriedOffAndStaysThere() async throws {
        let heard = Heard(), pile = try woodpile(heard: heard), engine = pile.engine, isle = pile.isle
        await landed()
        #expect(heard.last.offer.tap == .lift(pile.name), "\(heard.last.offer)")
        #expect(!pile.isOpen(pile.spot) && pile.logs.lying.contains { $0.name == pile.name })
        let was = try #require(try pile.written())
        try pile.lift()
        isle.frame()
        await landed()
        #expect(heard.last.offer == Offer(tap: .putDown))
        #expect(pile.isOpen(pile.spot) && !pile.logs.lying.contains { $0.name == pile.name })
        #expect(try pile.written() == was, "it is written down somewhere that it does not lie yet")

        try pile.walk(to: pile.spot + SIMD2(0, 4), within: 0.6)
        engine.ask(.putDown)
        #expect(isle.wait(6) { !engine.player.isHauling } != nil)
        isle.wait(2) { false }
        await landed()
        let place = try #require(try pile.written()), lies = try #require(pile.logs[pile.name])
        #expect(hypot(place.x - was.x, place.z - was.z) > 2 && lies.place == place)
        #expect(!pile.isOpen(SIMD2(place.x, place.z)) && pile.isOpen(pile.spot))
        #expect(heard.last.thuds == 1 && heard.last.offer.tap == .lift(pile.name), "\(heard.last.offer)")

        let again = try Isle(makeEngine(isle.terrain, camp: pile.camp, isDressed: true), isle.terrain, isle.forage), there = try #require(again.engine.woodcutting).nodes.logs
        #expect(there[pile.name]?.place == place && there.lying.count == 2)
    }

    /// **Closed with a log on their shoulder, the island is opened again with it lying where they took it from.** And whoever goes
    /// back to the title has put it there themselves.
    @Test func whoLeavesWithOneFindsItWhereItWas() throws {
        let pile = try woodpile(), isle = pile.isle, was = try #require(try pile.written())
        try pile.lift()
        try pile.walk(to: pile.spot + SIMD2(0, 3), within: 0.6)
        #expect(try pile.written() == was)
        let again = try Isle(makeEngine(isle.terrain, camp: pile.camp, isDressed: true), isle.terrain, isle.forage)
        #expect(again.engine.woodcutting?.nodes.logs[pile.name]?.place == was && again.engine.player.carried == nil)
    }

    /// **With one of those on their shoulder there is nothing else to be done.** They have both hands on it.
    @Test func theyDoNothingElseWithOne() async throws {
        // Beside something that could be picked up, and they have no room for it either.
        let heard = Heard(), pile = try woodpile(onto: { let stick = try aStick(on: $0, $1); return SIMD2(stick.x + 0.9, stick.z) }, with: Stock(wood: 8, stone: 8), heard: heard)
        let engine = pile.engine, isle = pile.isle, stick = try aStick(on: isle.terrain, isle.forage)
        try pile.lift()
        for _ in 0..<3 { isle.frame() }
        await landed()
        #expect(engine.driver.noRoomFor == .wood && heard.last.noRoomFor == nil, "they are told that they have no room for it")
        #expect(heard.last.offer.hold == nil && [.putDown, nil].contains(heard.last.offer.tap), "\(heard.last.offer)")
        let fires = engine.fires.count, stock = engine.driver.belongings.carried
        for request in [.take(stick), .build, .cutDown(pile.tree.name), .lift(LogName(tree: pile.tree.name, n: 1)), .stop] as [IslandEngine.Request] {
            engine.ask(request)
            isle.frame()
            #expect(engine.player.carried == pile.name && engine.player.errands.isEmpty, "\(request)")
        }
        #expect(engine.fires.count == fires && engine.driver.belongings.carried == stock)
    }

    /// The one that was on the button, from where they are, and only once.
    @Test func whoeverIsNotAtItIsRefused() throws {
        let pile = try woodpile(), engine = pile.engine
        for request in [.lift(LogName(tree: pile.tree.name, n: 1)), .lift(LogName(tree: 1, n: 0)), .putDown, .burn(UUID())] as [IslandEngine.Request] {
            engine.ask(request)
            pile.isle.frame()
            #expect(engine.player.errands.isEmpty && !engine.player.isHauling, "\(request)")
        }
        engine.ask(.lift(pile.name))
        engine.ask(.lift(pile.name))
        pile.isle.frame()
        #expect(engine.player.errands.count == 1)
    }

    /// What cannot be written down lies there all the same, for as long as anybody is here to see it. On a fire it would be gone
    /// for good, and so they keep it.
    @Test func whatCannotBeWrittenDownIsNotBurnt() throws {
        let terrain = try island(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), open = try clearing(on: terrain, things, points)
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - open.x, $0.thing.z - open.y) < 40 }, tree = try #require(trees.min { $0.thing.scale < $1.thing.scale })
        let felled = FelledTree(tree: tree.name, mark: SIMD2(tree.thing.x, tree.thing.z + 1), way: 0, logs: [.init(x: open.x, z: open.y, yaw: 0.3)]), name = LogName(tree: tree.name, n: 0)
        let camp = try UnwritableStore(fireAtX: open.x - 3.4, z: open.y, felled: felled), engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID)
        let isle = try Isle(engine, terrain, points), logs = try #require(engine.woodcutting).nodes.logs
        engine.woodcutting?.yard.sync {}
        isle.wait(1) { false }
        engine.driver.step(playerX: open.x, playerZ: open.y, playerHeight: 100, dt: 500, isNight: false, now: Date())
        try isle.stand(1.1, from: open, close: 0.6)
        engine.ask(.lift(name))
        try #require(isle.wait(8) { engine.player.shouldered != nil } != nil)
        let pile = Woodpile(isle: isle, camp: try self.camp(), tree: tree, spot: open, fire: camp.seededID)
        try pile.walk(to: open - SIMD2(3.4, 0), within: 1.9)
        engine.ask(.burn(camp.seededID))
        isle.wait(5) { false }
        #expect(engine.player.carried == name && engine.player.errands.isEmpty && pile.left < 400, "\(pile.left)")
        try pile.walk(to: open + SIMD2(0, 3.5), within: 0.6)
        engine.ask(.putDown)
        isle.wait(5) { false }
        #expect(!engine.player.isHauling && logs[name].map { hypot($0.place.x - open.x, $0.place.z - open.y) > 1.5 } == true)
    }

    /// **Going down, they let go of it**: it comes down beside them, and lies there when they wake a good way off.
    @Test func whoPassesOutLosesIt() throws {
        let pile = try woodpile(), engine = pile.engine, isle = pile.isle
        try pile.lift()
        try pile.walk(to: pile.spot + SIMD2(0, 3), within: 0.6)
        let place = isle.place
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        isle.wait(3) { false }
        #expect(engine.driver.state.isDead && engine.player.carried == nil)
        let written = try #require(try pile.written()), lies = try #require(pile.logs[pile.name])
        #expect(lies.place == written && hypot(written.x - place.x, written.z - place.y) < 2, "\(written), and they fell at \(place)")
        #expect(engine.thuds == 1 && pile.logs.lying.count == 2)
        engine.ask(.wake)
        isle.wait(1) { false }
        #expect(!engine.player.isHauling && pile.logs[pile.name]?.place == written && !pile.isOpen(SIMD2(written.x, written.z)))
    }

    // MARK: - On a fire

    /// **It burns as long as five sticks, and is gone for good.** What the fire has of it, it has from when it lands there.
    @Test func aLogOnAFireBurns() async throws {
        let heard = Heard(), sound = Recorder(), pile = try woodpile(left: 300, sound: sound, heard: heard), engine = pile.engine, isle = pile.isle, fire = try #require(pile.fire)
        try pile.lift()
        let hearth = pile.spot + SIMD2(-3.4, 0)
        try pile.walk(to: hearth, within: 2.2)
        isle.frame()
        await landed()
        #expect(heard.last.offer == Offer(tap: .burn(fire, isOut: false)), "\(heard.last.offer)")
        sound.rewind()
        let before = pile.left
        func seen() -> Double { engine.seen.first { $0.fire.id == fire }?.left ?? -1 }
        engine.ask(.burn(fire))
        // It is written down as they let go of it. Until it lands nobody sees more of a fire than there is.
        #expect(isle.wait(6) { pile.left > before + 100 } != nil)
        #expect(abs(pile.left - before - LogRules.seconds) < 6 && seen() < before && engine.thuds == 0)
        #expect(try pile.written() == nil)
        #expect(isle.wait(2) { engine.thuds == 1 } != nil)
        isle.frame()
        #expect(abs(seen() - pile.left) < 1 && pile.logs[pile.name] == nil)
        #expect(sound.noises.filter { $0 == .log || $0 == .feed || $0 == .light } == [.log, .feed], "\(sound.noises)")
        // It is there to be seen, on that fire and on no other.
        let node = try #require(nodes(of: engine).childNodes.compactMap { $0 as? CampfireNode }.first { abs($0.worldX - hearth.x) < 0.01 })
        func burning(_ node: SCNNode) -> Int { node.childNodes { node, _ in node.geometry?.sources(for: .texcoord).count == 3 }.count }
        #expect(burning(node) == 2 && burning(nodes(of: engine)) == 2)
        #expect(isle.wait(2) { !engine.player.isHauling } != nil)
        let again = try Isle(makeEngine(isle.terrain, camp: pile.camp, isDressed: true), isle.terrain, isle.forage)
        #expect(again.engine.woodcutting?.nodes.logs.lying.map(\.name) == [LogName(tree: pile.tree.name, n: 1)])
    }

    private func nodes(of engine: IslandEngine) -> SCNNode { engine.scene.rootNode.childNodes(passingTest: { node, _ in node is PlacementNodes }).first ?? SCNNode() }

    /// One that has gone out is lit by it.
    @Test func aLogLightsAFireThatIsOut() async throws {
        let heard = Heard(), sound = Recorder(), pile = try woodpile(left: 0, sound: sound, heard: heard), engine = pile.engine, isle = pile.isle, fire = try #require(pile.fire)
        try pile.lift()
        try pile.walk(to: pile.spot + SIMD2(-3.4, 0), within: 2.2)
        isle.frame()
        await landed()
        #expect(heard.last.offer == Offer(tap: .burn(fire, isOut: true)), "\(heard.last.offer)")
        sound.rewind()
        engine.ask(.burn(fire))
        #expect(isle.wait(8) { engine.thuds == 1 } != nil)
        #expect(sound.noises.filter { $0 == .log || $0 == .feed || $0 == .light } == [.log, .light], "\(sound.noises)")
        #expect(abs(pile.left - LogRules.seconds) < 6)
    }

    /// **All of it goes on, or none of it.** At a fire that burns high they can only put it down, and whoever asks is refused.
    @Test func noneGoesOnAFireThatIsFull() async throws {
        let heard = Heard(), pile = try woodpile(left: 700, heard: heard), engine = pile.engine, isle = pile.isle, fire = try #require(pile.fire)
        try pile.lift()
        try pile.walk(to: pile.spot + SIMD2(-3.4, 0), within: 2.2)
        isle.frame()
        await landed()
        #expect(heard.last.offer == Offer(tap: .putDown), "\(heard.last.offer)")
        engine.ask(.burn(fire))
        isle.frame()
        #expect(engine.player.errands.isEmpty && engine.player.carried == pile.name)
    }

    // MARK: - Meanwhile

    /// **What lies under a log is not there to be picked up**: their hand would go into the wood for it. Once that is carried off
    /// it is there again.
    @Test func whatLiesUnderOneIsNotOffered() async throws {
        let heard = Heard(), pile = try woodpile(onto: { let stick = try aStick(on: $0, $1); return SIMD2(stick.x, stick.z) }, heard: heard)
        let engine = pile.engine, stick = try aStick(on: pile.isle.terrain, pile.isle.forage)
        await landed()
        #expect(heard.last.offer.tap == .lift(pile.name) && engine.driver.offer == nil, "\(String(describing: engine.driver.offer)) under a log")
        try pile.lift()
        pile.isle.frame()
        #expect(engine.driver.offer == stick)
    }

    /// A light is over the one that they are at, and goes out as they bend down for it.
    @Test func theLogTheyAreAtIsMarked() throws {
        let pile = try woodpile(), engine = pile.engine, isle = pile.isle, log = try #require(pile.logs[pile.name])
        isle.wait(1) { false }
        let marks = try #require(engine.scene.rootNode.childNodes(passingTest: { node, _ in node is Marks }).first as? Marks)
        let at = marks.glint.simdWorldPosition, near = log.lying.nearest(to: isle.place)
        #expect(marks.glint.opacity > 0.5 && hypot(Double(at.x) - near.x, Double(at.z) - near.y) < 0.05, "it is at \(at), and the log at \(near)")
        engine.ask(.lift(pile.name))
        isle.wait(1.5) { false }
        #expect(marks.glint.opacity < 0.01)
    }
}
