import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// An axe and the trees of the island, from the button to the store and back.
///
/// How a tree is struck, how it falls and what there is to see of that have their own suites. This one is
/// about who is asked, what is written down, and what the picture does meanwhile.
@MainActor
@Suite(.fewAtATime)
struct IslandTreesTests: DrivesAnIsland {
    /// Somebody at a tree, with an axe or without one.
    private struct Wood {
        let isle: Isle, tree: Tree, camp: Camp
        @MainActor var engine: IslandEngine { isle.engine }
        var foot: SIMD2<Double> { SIMD2(tree.thing.x, tree.thing.z) }
        var many: Int { FellingRules.strokes(for: tree.thing.scale) }
        /// Whether it is one of those that can be cut down.
        @MainActor var isStanding: Bool { engine.woodcutting?.trees.contains(tree) == true }
        /// The records of it as whoever opens the island next will find them.
        func records() throws -> [FelledTree] {
            try WorldStore(context: ModelContext(camp.container)).felled(among: [tree.name], worldID: camp.worldID)
        }
    }

    /// The slimmest of those that have nothing else in reach. It stands a while from home.
    private func alone(among trees: [Tree], on isle: Isle) throws -> Tree {
        try #require(trees.filter { tree in
            !isle.forage.contains { hypot($0.x - tree.thing.x, $0.z - tree.thing.z) < 6 } && !trees.contains { $0 != tree && hypot($0.thing.x - tree.thing.x, $0.thing.z - tree.thing.z) < 7 }
        }.min { $0.thing.scale < $1.thing.scale })
    }

    private func wood(tools: Set<Tool> = [.axe], with stock: Stock = .none, fires: [SIMD2<Double>] = [], rack: SIMD2<Double>? = nil, trap: SIMD2<Double>? = nil, sound: Loudspeaker? = nil, heard: Heard? = nil) throws -> Wood {
        let terrain = try island(), camp = try camp(with: stock, tools: tools)
        for (i, fire) in fires.enumerated() { try camp.store.place(kind: .campfire, x: fire.x, z: fire.y, worldID: camp.worldID, now: Date(timeIntervalSinceNow: Double(i) - 100)) }
        if let rack {
            try camp.store.gather(RackRules.price, worldID: camp.worldID, now: Date())
            _ = try camp.store.build(rackAt: Rack.Place(x: rack.x, z: rack.y, yaw: 0), worldID: camp.worldID, now: Date())
        }
        if let trap {
            try camp.store.gather(TrapRules.price, worldID: camp.worldID, now: Date())
            _ = try camp.store.set(trapAt: Trap.Place(x: trap.x, z: trap.y, yaw: 0), worldID: camp.worldID, now: Date())
        }
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard), terrain, forage(on: terrain))
        let tree = try alone(among: try #require(isle.engine.woodcutting).trees, on: isle)
        try isle.stand(1.5, from: SIMD2(tree.thing.x, tree.thing.z), close: tree.thing.girth + Obstacles.body + 0.05)
        // The view is where they look, as it is when they have walked there.
        let facing = isle.engine.player.facing
        isle.engine.write { $0.heading = facing }
        for _ in 0..<30 { isle.frame() }
        return Wood(isle: isle, tree: tree, camp: camp)
    }

    private func turned(_ a: Double, _ b: Double) -> Double { atan2(sin(a - b), cos(a - b)) }
    /// Whether somebody could stand there.
    private func isOpen(_ spot: SIMD2<Double>, on engine: IslandEngine) -> Bool { engine.obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.02) }

    // MARK: - An axe

    /// Out of what they have on their back, and theirs for good.
    @Test func anAxeIsMadeOnceAndKept() throws {
        let terrain = try island(), camp = try camp(with: Stock(wood: 5, stone: 4), tools: []), engine = makeEngine(terrain, camp: camp), renderer = frames()
        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.driver.belongings.tools.isEmpty)
        for n in 1...3 {
            engine.ask(.make(.axe))
            engine.renderer(renderer, updateAtTime: 1 + Double(n))
            #expect(engine.driver.belongings.tools == [.axe] && engine.driver.belongings.carried == Stock(wood: 3, stone: 3), "after asking \(n) times")
            #expect(try camp.stock() == Stock(wood: 3, stone: 3))
        }
        // The app is closed, and opened again tomorrow.
        let again = makeEngine(terrain, camp: camp)
        #expect(again.driver.belongings.tools == [.axe] && again.driver.belongings.carried == Stock(wood: 3, stone: 3))
        // And on another island there is none.
        #expect(try camp.store.tools(worldID: UUID()).isEmpty)
    }

    @Test func anAxeThatCannotBeWrittenDownIsNotMade() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z), renderer = frames()
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false)
        for n in 1...2 {
            engine.ask(.make(.axe))
            engine.renderer(renderer, updateAtTime: Double(n))
            #expect(engine.driver.belongings.tools.isEmpty && engine.driver.belongings.carried == Stock(wood: 5, stone: 5))
        }
    }

    /// **It is theirs at once, and on their back when they are done with it.** Until then there is as much of it to
    /// be seen as they have made.
    @Test func itIsOnTheirBackWhenItIsMade() async throws {
        let heard = Heard(), wood = try wood(tools: [], with: Stock(wood: 2, stone: 1), heard: heard), engine = wood.engine
        await landed()
        #expect(heard.last.offer.tap == .make(.axe) && heard.last.tools.isEmpty && wood.isle.harness.axe.isHidden)
        // And whoever has none cuts down nothing.
        engine.ask(.cutDown(wood.tree.name))
        wood.isle.frame()
        #expect(engine.player.errands.isEmpty)
        engine.ask(.make(.axe))
        wood.isle.frame()
        await landed()
        let harness = wood.isle.harness
        #expect(heard.last.tools == [.axe] && heard.last.carried == .none && harness.axe.isHidden && harness.shown == Stock(wood: 2, stone: 1))
        #expect(heard.last.offer.tap == .cutDown(wood.tree.name), "and there is a tree right here")
        // As they take the wood off their back it is gone from there, and the stone goes with it.
        #expect(wood.isle.wait(4) { harness.shown == .none } != nil)
        #expect(harness.axe.isHidden && wood.isle.isHolding)
        // From when they take the stick down until it has gone over their shoulder, and their hand has let go of it.
        let steps = wood.isle.watch(0.5 + Making.seconds + Chopping.times.draw + Strokes.back + 0.2) { harness.axe.isHidden ? -1 : harness.making?.parts ?? 99 }
        #expect(steps == [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 99], "\(steps)")
        #expect(engine.player.errands.isEmpty)
        wood.isle.wait(2) { false }
        #expect(!harness.axe.isHidden && simd_distance(harness.axe.simdTransform.columns.3, harness.hung.columns.3) < 1e-4, "it is on their back")
    }

    /// **They do it where they are**, down on one knee, and the view comes round to their hands and closer for as
    /// long as it takes. For whoever wants nothing to move of itself it stays where it is.
    @Test(arguments: [false, true]) func theViewComesToTheirHands(isStill: Bool) throws {
        let wood = try wood(tools: [], with: Stock(wood: 2, stone: 1)), engine = wood.engine, isle = wood.isle, before = looking(engine), place = isle.place
        // Something was in its way as they were put there, and it comes back out gently.
        isle.wait(3) { false }
        func away() -> Double { Double(simd_distance(engine.camera.simdPosition, engine.player.simdPosition + SIMD3(0, 1, 0))) }
        let far = away()
        engine.write { $0.isStill = isStill }
        engine.ask(.make(.axe))
        #expect(isle.wait(5) { engine.player.person?.harness?.making?.parts == 6 } != nil)
        let round = turned(looking(engine), before)
        #expect(isStill ? abs(round) < 0.02 : (0.8...1.3).contains(round), "\(round)")
        #expect(isStill ? abs(away() - far) < 0.02 : away() < far - 0.9, "\(away()) m, and \(far) m before")
        #expect(isle.wait(5) { engine.player.errands.isEmpty } != nil)
        isle.wait(3) { false }
        #expect(abs(away() - far) < 0.25 && abs(turned(looking(engine), before) - round) < 0.05, "\(away()) m, and \(far) m before")
        #expect(simd_distance(isle.place, place) < 0.05, "they went \(simd_distance(isle.place, place)) m for it")
    }

    // MARK: - A tree

    /// **From the button to the store and back.** It is offered, they strike it as often as it takes, it falls,
    /// it is written down, and whoever opens the island tomorrow finds it lying there.
    @Test func aTreeThatIsCutDownStaysDown() async throws {
        let heard = Heard(), wood = try wood(heard: heard), engine = wood.engine, isle = wood.isle, trees = engine.woodcutting?.trees.count ?? 0
        await landed()
        #expect(heard.last.offer.tap == .cutDown(wood.tree.name) && heard.last.strokes == 0)
        engine.ask(.cutDown(wood.tree.name))
        isle.frame()
        await landed()
        #expect(heard.last.offer == Offer(tap: .stop))
        #expect(isle.wait(30) { !wood.isStanding } != nil)
        let records = try wood.records(), record = try #require(records.first)
        #expect(records.count == 1 && !record.logs.isEmpty && engine.woodcutting?.trees.count == trees - 1)
        #expect(engine.strokes == wood.many && engine.falls == 0, "\(engine.strokes) of \(wood.many)")
        #expect(isle.wait(8) { engine.player.errands.isEmpty } != nil)
        isle.wait(4) { false }
        await landed()
        #expect(heard.last.falls == 1 && heard.last.strokes == wood.many)
        let logs = record.logs.indices.map { ContextualAction.lift(LogName(tree: wood.tree.name, n: $0)) }
        #expect(heard.last.offer.tap.map(logs.contains) ?? true, "\(heard.last.offer)")
        // It is over only once.
        #expect(try wood.records() == records)

        let again = try Isle(makeEngine(isle.terrain, camp: wood.camp, isDressed: true), isle.terrain, isle.forage), there = try #require(again.engine.woodcutting)
        there.yard.sync {}
        again.wait(1) { false }
        #expect(!there.trees.contains(wood.tree) && there.trees.count == trees - 1)
        #expect(!isOpen(wood.foot, on: again.engine), "there is a stump")
        for log in record.logs.compactMap({ $0 }) { #expect(!isOpen(SIMD2(log.x, log.z), on: again.engine) && !isOpen(SIMD2(log.x, log.z), on: engine)) }
        // The same of it to see, and in the same places.
        func lying(_ woodcutting: Woodcutting?) -> [SIMD3<Float>] {
            (woodcutting.map { $0.nodes.childNodes + $0.nodes.logs.childNodes } ?? []).filter { $0.geometry != nil && $0.simdPosition != .zero && simd_distance(SIMD2($0.simdPosition.x, $0.simdPosition.z), SIMD2<Float>(wood.foot)) < 9 }
                .map(\.simdPosition).sorted { $0.x < $1.x }
        }
        let (then, now) = (lying(engine.woodcutting), lying(there))
        #expect(then.count == record.logs.count + 1 && now.count == then.count)
        // Which side of a log was up is not written down, and none of them is quite round.
        for (a, b) in zip(then, now) { #expect(hypot(a.x - b.x, a.z - b.z) < 0.01 && abs(a.y - b.y) < 0.1, "\(a) and then \(b)") }
    }

    /// **It is heard as it is seen**: the axe whenever it goes into the wood, and then the wood giving way, the
    /// leaves in the air, the trunk on the ground, and the logs.
    @Test func aTreeIsHeardComingDown() throws {
        let sound = Recorder(), wood = try wood(sound: sound), engine = wood.engine
        sound.rewind()
        engine.ask(.cutDown(wood.tree.name))
        var strokes: [Int] = [], after: [Noise] = [], wasStanding = true
        wood.isle.wait(45) {
            for noise in sound.own {
                if case .step = noise { continue }
                if noise == .chop { strokes.append(engine.strokes) } else { after.append(noise) }
                // It breaks in the picture of the last stroke.
                #expect((noise == .chop) == wasStanding, "\(noise)")
                #expect(noise != .thud || engine.falls == 1)
            }
            sound.rewind()
            wasStanding = wood.isStanding
            return !wood.isStanding && engine.player.errands.isEmpty && after.contains(.wood)
        }
        #expect(strokes == Array(1...wood.many), "\(strokes)")
        let logs = try #require(try wood.records().first).logs.count
        #expect(after.filter { $0 != .wood } == [.crack, .crack, .crack, .crown, .thud], "\(after)")
        #expect(after.suffix(logs) == Array(repeating: .wood, count: logs)[...], "\(after)")
    }

    /// The one that was on the button, from where they are. Another one they are not asked about.
    @Test func whoeverIsNotAtItIsRefused() throws {
        let wood = try wood(), engine = wood.engine
        let other = try #require(engine.woodcutting?.trees.first { hypot($0.thing.x - wood.foot.x, $0.thing.z - wood.foot.y) > 20 })
        engine.ask(.cutDown(other.name))
        wood.isle.frame()
        #expect(engine.player.errands.isEmpty)
        // And whoever is at it already is not asked twice.
        engine.ask(.cutDown(wood.tree.name))
        wood.isle.frame()
        engine.ask(.stop)
        engine.ask(.cutDown(wood.tree.name))
        engine.ask(.cutDown(wood.tree.name))
        wood.isle.frame()
        #expect(engine.player.errands.filter { !$0.isEnding }.count == 1)
    }

    /// Told to stop they stop, and whoever goes on later goes on where they were.
    @Test func theyStopWhenTheyAreTold() async throws {
        let heard = Heard(), wood = try wood(heard: heard), engine = wood.engine, isle = wood.isle
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(12) { engine.strokes == 2 } != nil)
        engine.ask(.stop)
        #expect(isle.wait(4) { engine.player.errands.isEmpty } != nil)
        await landed()
        #expect((2...3).contains(engine.strokes) && wood.isStanding && heard.last.offer.tap == .cutDown(wood.tree.name))
        #expect(try wood.records().isEmpty)
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(20) { !wood.isStanding } != nil)
        #expect(engine.strokes == wood.many)
    }

    /// **What is not in the store has not happened**: it stands, however often they strike it.
    @Test func whatCannotBeWrittenDownDoesNotFall() async throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z, tools: [.axe]), heard = Heard()
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID) { heard.hear($0) }
        let isle = try Isle(engine, terrain, forage(on: terrain)), tree = try alone(among: try #require(engine.woodcutting).trees, on: isle)
        try isle.stand(1.2, from: SIMD2(tree.thing.x, tree.thing.z), close: tree.thing.girth + Obstacles.body + 0.05)
        engine.ask(.cutDown(tree.name))
        #expect(isle.wait(40) { engine.strokes == FellingRules.strokes(for: tree.thing.scale) + 2 } != nil)
        await landed()
        #expect(heard.last.strokes == engine.strokes && heard.last.falls == 0)
        #expect(engine.woodcutting?.trees.contains(tree) == true && heard.last.offer.tap == .stop)
        #expect(try camp.store.felled(among: [tree.name], worldID: camp.worldID).isEmpty)
    }

    /// **It does not come down on a fire, nor on what they left where they fell, nor on a rack or a trap.**
    @Test(arguments: [false, true]) func whatIsTheirsIsSpared(isATrap: Bool) throws {
        // Where it would fall, and where it would then. They step up to it first, and it falls as they look from there.
        let bare = try wood(), foot = bare.foot, looking = bare.engine.player.facing
        bare.engine.write { $0.isStill = true }
        bare.engine.ask(.cutDown(bare.tree.name))
        try #require(bare.isle.wait(10) { bare.engine.strokes > 0 } != nil)
        let player = bare.isle.place
        func way(_ spared: [SIMD2<Double>], among solid: Obstacles? = nil) -> Double {
            FellingRules.way(of: bare.tree.thing, from: player, looking: looking, on: bare.isle.terrain, among: solid ?? bare.engine.obstacles, sparing: spared, rather: bare.isle.forage.map { SIMD2($0.x, $0.z) })
        }
        func along(_ way: Double, _ far: Double = 3) -> SIMD2<Double> { foot + SIMD2(sin(way), cos(way)) * far }
        let first = way([]), fire = along(first), second = way([fire]), bundle = along(second), third = way([fire, bundle])
        #expect(abs(turned(first, second)) > 0.2 && abs(turned(second, third)) > 0.2)
        // So far out that only leaves get there. Nobody walks through the feet of a rack or through a trap and no trunk goes through them, but leaves would come down on it.
        func fall(with at: SIMD2<Double>, isSpared: Bool = true) -> Double {
            let rack = Rack(id: UUID(), place: Rack.Place(x: at.x, z: at.y, yaw: 0), holds: .none), trap = Trap(id: UUID(), place: Trap.Place(x: at.x, z: at.y, yaw: 0), since: .distantPast, isShut: false)
            let middles: [SIMD2<Double>] = isATrap ? [at] : [at + SIMD2(0.45, 0), at - SIMD2(0.45, 0)]
            var all = bare.engine.obstacles
            all.built += isATrap ? trap.obstacles : IslandEngine.feet(of: [rack])
            return way([fire, bundle] + (isSpared ? middles : []), among: all)
        }
        let last = try #require(stride(from: 3.0, through: 9, by: 0.25).map { along(third, $0) }.first { abs(turned(fall(with: $0), fall(with: $0, isSpared: false))) > 0.2 }, "there is no such place")
        let fourth = fall(with: last)

        let wood = try wood(with: Stock(wood: 3), fires: [bare.isle.terrain.landing].map { SIMD2($0.x, $0.z) } + [fire], rack: isATrap ? nil : last, trap: isATrap ? last : nil), engine = wood.engine
        engine.driver.goDown(atX: bundle.x, z: bundle.y)
        #expect(engine.driver.belongings.dropped != nil && engine.fires.count == 2 && engine.racks.count + engine.traps.count == 1)
        engine.write { $0.isStill = true }
        engine.ask(.cutDown(wood.tree.name))
        #expect(wood.isle.wait(30) { !wood.isStanding } != nil)
        let record = try #require(try wood.records().first)
        #expect(abs(turned(record.way, fourth)) < 0.05, "\(record.way): \(first), \(second), \(third), \(fourth)")
    }

    /// **And nobody lays a fire where one is coming down.** It is in the air for seconds after the last stroke, and
    /// they have their hands free by then.
    @Test func noFireIsLaidWhereATreeComesDown() async throws {
        let heard = Heard(), wood = try wood(with: Stock(wood: 8, stone: 8), heard: heard), engine = wood.engine, isle = wood.isle
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(30) { !wood.isStanding } != nil)
        let record = try #require(try wood.records().first), log = try #require(record.logs.last ?? nil)
        /// Beside that spot, with a fire going right there.
        func stand(before spot: SIMD2<Double>, facing way: Double) {
            engine.player.place(x: spot.x - sin(way) * BuildSpot.ahead, z: spot.y - cos(way) * BuildSpot.ahead, facing: way, on: isle.terrain)
            isle.frame()
        }
        stand(before: SIMD2(log.x, log.z), facing: log.yaw + .pi / 2)
        #expect(engine.obstacles.isClear(x: log.x, z: log.z, radius: FireKit.radius + 0.1), "something else is in the way there")
        await landed()
        #expect(heard.last.offer.hold == nil, "\(heard.last.offer) under a falling tree")
        engine.ask(.build)
        isle.frame()
        #expect(engine.fires.count == 1, "it comes down on their new fire")
        // On the other side of the stump there is room for one at the same time.
        let back = record.way + .pi
        stand(before: wood.foot + SIMD2(sin(back), cos(back)) * 3.5, facing: back)
        #expect(engine.falls == 0, "it is down already")
        engine.ask(.build)
        isle.frame()
        #expect(engine.fires.count == 2)
    }

    // MARK: - Meanwhile

    /// Where the camera looks, across the ground.
    private func looking(_ engine: IslandEngine) -> Double { atan2(Double(engine.camera.simdWorldFront.x), Double(engine.camera.simdWorldFront.z)) }

    /// **Both hands are at the axe**, so there is nothing to be dug until they are told to stop. Their view is free for anything beside it all along.
    @Test func atATreeThereIsNothingToDig() throws {
        let wood = try wood(tools: Set(Tool.allCases)), engine = wood.engine, isle = wood.isle
        let away = engine.player.facing + .pi - engine.vantage.turned
        engine.write { $0.heading = away }
        try #require(isle.wait(3) { engine.spade.offer.tap == .dig } != nil, "there is nothing to dig in any case")
        engine.ask(.cutDown(wood.tree.name))
        var offered = 0, n = 0
        try #require(isle.wait(12) {
            n += 1
            if engine.player.isFelling, engine.spade.offer != .nothing { offered += 1 }
            if n % 20 == 10 { engine.ask(.dig) }
            return engine.strokes == 2
        } != nil)
        #expect(offered == 0, "in \(offered) of \(n) pictures")
        #expect(engine.player.errands.allSatisfy { $0.digs == nil })
        engine.ask(.stop)
        #expect(isle.wait(3) { engine.spade.offer.tap == .dig } != nil)
    }

    /// **Nor is anything dug up there.** Where its logs will lie is settled when it is cut through, and with a heap in that place by then they would be stuck in it.
    @Test func nothingIsDugWhereATreeComesDown() throws {
        let wood = try wood(tools: Set(Tool.allCases)), engine = wood.engine, isle = wood.isle
        engine.ask(.cutDown(wood.tree.name))
        try #require(isle.wait(60) { !wood.isStanding } != nil)
        let logs = try #require(try wood.records().first).logs.compactMap { $0 }, log = try #require(logs.last), before = engine.heap.terrain
        // From here a hole would be right in the middle of it.
        let facing = engine.player.facing, way = facing + DiggingRules.aside, spot = SIMD2(log.x, log.z) - SIMD2(sin(way), cos(way)) * DiggingRules.ahead
        engine.player.place(x: spot.x, z: spot.y, facing: facing, on: before)
        let finger = facing - engine.vantage.turned
        engine.write { $0.heading = finger }
        for _ in 0..<3 { isle.frame() }
        #expect(try #require(engine.woodcutting).nodes.logs.lying.isEmpty, "it is down already")
        engine.ask(.dig)
        isle.wait(20) { false }
        let after = engine.heap.terrain, lying = try #require(engine.woodcutting).nodes.logs.lying
        #expect(lying.count == logs.count)
        var most = 0.0
        for log in lying {
            for part in stride(from: -0.5, through: 0.5, by: 0.05) {
                let at: SIMD2<Double> = log.middle + log.along * (part * log.long)
                most = max(most, abs(after.height(atX: at.x, z: at.y) - before.height(atX: at.x, z: at.y)))
            }
        }
        #expect(most < 0.01, "\(most) metres up or down under a log")
    }

    /// **The view comes round so far that there is something to be seen of it**, and the tree falls into the
    /// picture. It comes round once. From then on it is theirs, and the next session begins where they look.
    @Test func theViewComesRound() throws {
        let wood = try wood(), engine = wood.engine, isle = wood.isle, before = looking(engine)
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(4) { engine.player.errands.first?.isBegun == true } != nil)
        isle.wait(2.5) { false }
        let round = turned(looking(engine), before)
        #expect(round > 0.3 && round < 0.75, "\(round)")
        #expect(turned(looking(engine), engine.player.facing) > 0.3, "it looks past them to their left")
        // The finger turns it as before.
        engine.write { $0.heading += 0.6 }
        isle.wait(1.5) { false }
        #expect(abs(turned(looking(engine), before) - round - 0.6) < 0.05)
        // And they do what they do whichever way it looks: it stays there.
        engine.write { $0.heading -= 0.6 }
        #expect(isle.wait(30) { !wood.isStanding } != nil)
        isle.wait(2) { false }
        #expect(abs(turned(looking(engine), before) - round) < 0.05)
        let record = try #require(try wood.records().first)
        #expect(abs(turned(record.way, looking(engine))) < 0.6, "it falls out of the picture")

        for framing in [Cinema.Framing.title, .follow] {
            engine.write { $0.framing = framing }
            isle.wait(1.5) { false }
        }
        #expect(abs(turned(looking(engine), engine.outlook)) < 0.05)
    }

    /// **It comes round once they are at the tree**, and not while their hands are busy with what they were asked for
    /// before.
    @Test func theViewWaitsUntilTheyAreAtTheTree() throws {
        let wood = try wood(), engine = wood.engine, isle = wood.isle, before = looking(engine), feet = engine.player.ahead(0.5)
        engine.player.see(to: Errand(act: .gather, spot: SIMD2(feet.x, feet.z), edge: 0))
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(4) { engine.player.errands.first?.isReached == true } != nil)
        #expect(engine.player.errands.count == 2 && engine.player.errands.first?.tree == nil)
        #expect(abs(turned(looking(engine), before)) < 0.02, "it is at the tree already")
        #expect(isle.wait(6) { engine.player.errands.first?.tree != nil && engine.player.errands.first?.isBegun == true } != nil)
        isle.wait(2.5) { false }
        #expect(turned(looking(engine), before) > 0.3)
    }

    /// Whoever has asked for less motion sees them from where they are, and the ground keeps still.
    @Test(arguments: [false, true]) func theGroundShakesWhereItLands(isStill: Bool) throws {
        let wood = try wood(), engine = wood.engine, isle = wood.isle, before = looking(engine)
        engine.write { [isStill] in $0.isStill = isStill }
        func off() -> Double { Double(engine.camera.simdWorldPosition.y) - engine.camera.shot.eye.y }
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(30) { !wood.isStanding } != nil)
        #expect(abs(off()) < 0.0001)
        if isStill { #expect(abs(turned(looking(engine), before)) < 0.02) }
        var most = 0.0, rolled: Float = 0
        isle.wait(8) {
            most = max(most, abs(off()))
            rolled = max(rolled, abs(engine.camera.simdWorldRight.y))
            return false
        }
        #expect(isStill ? most < 0.0001 && rolled < 0.0001 : most > 0.008 && most < 0.05 && rolled > 0.001 && rolled < 0.01, "\(most) m, \(rolled)")
        #expect(abs(off()) < 0.0001 && abs(engine.camera.simdWorldRight.y) < 0.0001, "and then it is over")
    }

    /// **All that there can be of it has been drawn before anybody sees a picture**, and is gone by then.
    @Test func nothingIsDrawnForTheFirstTime() throws {
        let terrain = try island(), isle = try Isle(makeEngine(terrain, camp: try camp(with: .none, tools: []), isDressed: true), terrain, forage(on: terrain), isShown: false)
        let nodes = try #require(isle.engine.woodcutting).nodes, root = isle.engine.scene.rootNode
        /// What stands for a log on a fire. It lies beside the fires, and nothing else that lies there is a shape by itself.
        func burning() -> [SCNNode] { root.childNodes.filter { !$0.isHidden && $0.geometry?.sources(for: .texcoord).count == 3 } }
        func all(_ node: SCNNode) -> [SCNNode] { (node.geometry == nil ? [] : [node]) + node.childNodes.flatMap(all) }
        func shown(_ node: SCNNode) -> [SCNNode] { node.isHidden || node.opacity == 0 ? [] : (node.geometry == nil ? [] : [node]) + node.childNodes.flatMap(shown) }
        /// What it is made of, whatever it is.
        func paints(_ nodes: [SCNNode]) -> Set<ObjectIdentifier> { Set(nodes.compactMap { $0.geometry?.firstMaterial }.map(ObjectIdentifier.init)) }
        #expect(shown(nodes).isEmpty)
        for _ in 0..<IslandEngine.framesUnseen {
            isle.frame()
            // In the picture, or it would not be drawn.
            let eye = isle.engine.camera.simdWorldPosition, front = isle.engine.camera.simdWorldFront
            let there = shown(nodes).filter { simd_dot(simd_normalize($0.simdWorldPosition - eye), front) > 0.9 }
            #expect(paints(there) == paints(all(nodes)) && paints(there).count > 4 && !isle.harness.axe.isHidden)
            #expect(burning().count == 1 && burning().allSatisfy { simd_dot(simd_normalize($0.simdWorldPosition - eye), front) > 0.9 })
        }
        isle.frame()
        #expect(shown(nodes).isEmpty && isle.harness.axe.isHidden && burning().isEmpty)
    }

    /// Whoever goes down while it falls finds it lying there when they wake.
    @Test func onAnotherDayItLiesThere() throws {
        let wood = try wood(with: Stock(wood: 1)), engine = wood.engine, isle = wood.isle
        engine.ask(.cutDown(wood.tree.name))
        #expect(isle.wait(30) { !wood.isStanding } != nil)
        isle.wait(1) { false }
        let nodes = try #require(engine.woodcutting).nodes.logs, logs = try #require(try wood.records().first).logs.compactMap { $0 }
        func lies(_ log: FelledTree.Log) -> Bool {
            nodes.childNodes.contains { !$0.isHidden && $0.geometry != nil && hypot(Double($0.simdPosition.x) - log.x, Double($0.simdPosition.z) - log.z) < 0.01 }
        }
        #expect(!logs.contains(where: lies))
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        isle.frame()
        #expect(engine.driver.state.isDead)
        engine.ask(.wake)
        isle.frame()
        // They have woken a good way from here.
        engine.player.place(x: wood.foot.x + 1.5, z: wood.foot.y, on: isle.terrain)
        isle.frame()
        #expect(logs.allSatisfy(lies))
        #expect(logs.allSatisfy { !isOpen(SIMD2($0.x, $0.z), on: engine) })
        #expect(engine.driver.belongings.tools == [.axe] && !isle.harness.axe.isHidden, "an axe is theirs for good")
    }
}
