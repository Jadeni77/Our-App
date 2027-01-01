import Foundation
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// The traps of the island, from the button to the sack and back.
///
/// Where one can stand and when it is time for a hare to come is in `TrapRulesTests`, how it goes in there in `HareTrapTests`, and what is kept of all that in `TrapStoreTests`. This one
/// is about who is asked, what is written down when, and what else there is on an island.
@MainActor @Suite(.fewAtATime) struct IslandTrapTests: DrivesAnIsland {
    /// Somebody, and the place where one of the hares lives.
    @MainActor private final class Lawn {
        let isle: Isle, camp: Camp, sound: Recorder, heard: Heard, home: SIMD2<Double>
        /// So many seconds have gone by without a picture.
        var later = 0.0
        var engine: IslandEngine { isle.engine }
        var player: PlayerNode { engine.player }
        var now: Date { engine.wallClock() }
        /// The one that stands there.
        var trap: Trap { get throws { try #require(engine.traps.first) } }
        func hare(in trap: Trap) -> Hare? { engine.fauna.hares.all.first { $0.trap == trap.id } }

        init(_ isle: Isle, _ camp: Camp, _ sound: Recorder, _ heard: Heard, _ home: SIMD2<Double>) {
            (self.isle, self.camp, self.sound, self.heard, self.home) = (isle, camp, sound, heard, home)
            isle.engine.wallClock = { [unowned self] in self.isle.today + later }
        }

        func stand(at spot: SIMD2<Double>, facing: Double) {
            player.place(x: spot.x, z: spot.y, facing: facing, on: isle.terrain)
            let finger = facing - engine.vantage.turned
            engine.write { ($0.heading, $0.input) = (finger, .zero) }
            for _ in 0..<10 { isle.frame() }
        }
        /// So far from the middle of it, and looking at it: in front of its mouth, or that much farther round.
        func stand(_ away: Double = 1.5, round: Double = 0) throws {
            let trap = try trap, at = trap.spot(sin(round) * away, cos(round) * away), way = trap.middle - at
            stand(at: at, facing: atan2(way.x, way.y))
        }
        func ask(_ what: IslandEngine.Request) {
            engine.ask(what)
            isle.frame()
        }
        func work() throws { try #require(isle.wait(15) { player.errands.isEmpty } != nil, "they are still at it") }
        /// What there is written down, for whoever opens the island tomorrow.
        func written() throws -> (traps: [Trap], carried: Stock) {
            let store = WorldStore(context: ModelContext(camp.container))
            return (try store.traps(worldID: camp.worldID), try store.stock(worldID: camp.worldID))
        }
        /// Until they are through with what they do to it: how far a hand is from where it has to be by that clock, at worst, and how often that was looked at.
        func off(_ trap: Trap, goesUp: Bool) throws -> (most: Float, times: Int) {
            let lie = Traps.lie(of: trap, on: isle.terrain)
            var off = (most: Float(0), times: 0)
            let isOver = isle.wait(15) {
                guard let errand = player.errands.first, errand.isReached, let at = errand.trap, let grips = player.person?.hands?.grips else { return player.errands.isEmpty }
                let now = at.now(errand.done), by = goesUp ? now : Trapping.seconds - now
                for hand in 0...1 {
                    for way in Trapping.ways[hand] where way.from <= by && by <= way.to {
                        let there = lie * SIMD4(Trapping.palm(way.place, hand, at: by), 1)
                        off = (max(off.most, simd_distance(simd_make_float3(grips[hand].columns.3), simd_make_float3(there))), off.times + 1)
                    }
                }
                return false
            }
            try #require(isOver != nil, "they are still at it")
            return off
        }
        func isOpen(_ spot: SIMD2<Double>) -> Bool { engine.obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.02) }
        /// How far the front of the one that stands there is up, as it is to be seen.
        var front: Float { get throws { -asin(try #require(engine.cages.childNodes.first?.childNodes.first).simdTransform.columns.1.z) } }
        /// From where they have heard one of them come down, each time.
        var falls: [SoundMix.Source?] { sound.sources(of: .pole) }
    }

    /// Where one goes at the place of that hare.
    private static func place(at home: SIMD2<Double>, _ facing: Double = 0.8) throws -> Trap.Place {
        let island = HaresTests.island, homes = island.terrain.definition.hares
        return try #require(TrapRules.place(from: home, facing: facing, on: island, homes: homes, traps: []))
    }

    /// - Parameters:
    ///   - before: how many seconds ago somebody has set one up there. There is none without that.
    ///   - due: in how many seconds, about, it is time for a hare to go in there.
    ///   - place: where it is, if not at the home of the so many-eth hare.
    ///   - fire: somebody has lit one there since, as the trap sees it.
    ///   - old: or one before that, so far from where hares live.
    private func lawn(_ n: Int = 0, having carried: Stock = .none, set before: Double? = nil, due soon: Double? = nil, at place: Trap.Place? = nil, fire: SIMD2<Double>? = nil, old: SIMD2<Double>? = nil) throws -> Lawn {
        let terrain = try island(), points = forage(on: terrain), camp = try camp(with: carried), home = terrain.definition.hares[n], now = Date()
        try camp.store.lightTheFirstFire(at: SIMD2(terrain.landing.x, terrain.landing.z), worldID: camp.worldID, now: now - 2_000)
        if let old { try camp.store.place(kind: .campfire, x: home.x + old.x, z: home.y + old.y, worldID: camp.worldID, now: now - 1_950) }
        if before != nil || soon != nil {
            try camp.store.gather(TrapRules.price, worldID: camp.worldID, now: now - 2_000)
            let place = try place ?? Self.place(at: home), id = try camp.store.set(trapAt: place, worldID: camp.worldID, now: now - (before ?? 1_900))
            if let fire {
                let spot = Trap(id: id, place: place, since: now, isShut: false).spot(fire.x, fire.y)
                try camp.store.place(kind: .campfire, x: spot.x, z: spot.y, worldID: camp.worldID, now: now - 50)
            }
            if let soon {
                func due(_ before: Double) -> Double { TrapRules.due(Trap(id: id, place: place, since: now - before, isShut: false)).timeIntervalSince(now) }
                let best = try #require((420...780).map(Double.init).min { abs(due($0) - soon) < abs(due($1) - soon) })
                try camp.store.empty(trap: id, for: .none, worldID: camp.worldID, now: now - best)
            }
        }
        let sound = Recorder(), heard = Heard(), engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard)
        return Lawn(try Isle(engine, terrain, points), camp, sound, heard, home)
    }

    // MARK: - Setting one up

    /// **From the button to the store and back.** It is paid for and written down as soon as they have asked for it, and stands in front of them, open toward them.
    @Test func theySetOneUpWhereHaresLive() async throws {
        let lawn = try lawn(having: Stock(wood: 7, stone: 2)), player = lawn.player
        lawn.stand(at: lawn.home, facing: 0.8)
        await landed()
        #expect(lawn.heard.last.offer == Offer(tap: .buildTrap, hold: .buildFire), "\(lawn.heard.last.offer)")
        lawn.ask(.buildTrap)
        let trap = try lawn.trap, after = try lawn.written()
        #expect(after.traps == [trap] && after.carried == Stock(wood: 1, stone: 2) && !trap.isShut && abs(trap.since.timeIntervalSince(lawn.now)) < 1)
        #expect(lawn.engine.driver.belongings.carried == after.carried, "they have \(lawn.engine.driver.belongings.carried)")
        #expect(simd_distance(trap.middle, lawn.home) < 2.2 && player.errands.count == 1 && !lawn.isOpen(trap.middle))
        // It comes out of their hands, stick by stick.
        let cage = try #require(lawn.engine.cages.childNodes.first)
        #expect(!cage.childNodes.contains { !$0.isHidden }, "nobody has touched it")
        try #require(lawn.isle.wait(8) { player.errands.first?.isReached == true } != nil)
        lawn.isle.wait(0.5) { false }
        let some = cage.childNodes.filter { !$0.isHidden }
        #expect(some.count >= 4 && cage.childNodes[0].isHidden, "\(some.count) of them are there")
        #expect(player.errands.reduce(Stock.none) { $0 + $1.missing }.wood > -TrapRules.price.wood, "and they are not on their back any more")
        let off = try lawn.off(trap, goesUp: true)
        #expect(off.most < 0.06 && off.times > 50, "a hand is \(off.most) m from where it has to be")
        let built = try lawn.front
        #expect(!cage.childNodes[0].isHidden && abs(built - TrapKit.open) < 0.01, "then it stands")
        let own = trap.own(lawn.isle.place)
        #expect(abs(own.x) < 0.3 && own.y > Trap.half && own.y < 1.5, "they are at \(own)")
        await landed()
        #expect(lawn.heard.last.offer == Offer(hold: .takeTrapDown(trap.id)), "\(lawn.heard.last.offer)")

        let again = makeEngine(lawn.isle.terrain, camp: lawn.camp)
        #expect(again.traps.map(\.id) == [trap.id] && !again.obstacles.isClear(x: trap.middle.x, z: trap.middle.y, radius: 0.1))
    }

    /// Not at home, not with too little, and not where there is one. Whoever asks for it there gets none.
    @Test func elsewhereTheyDoNot() async throws {
        let lawn = try lawn(having: TrapRules.price), landing = lawn.isle.terrain.landing
        func isOffered() async -> Bool {
            await landed()
            return lawn.heard.last.offer.tap == .buildTrap
        }
        lawn.stand(at: SIMD2(landing.x, landing.z + 2.5), facing: 0)
        var offered = await isOffered()
        lawn.ask(.buildTrap)
        #expect(!offered && lawn.engine.traps.isEmpty && lawn.player.errands.isEmpty)
        lawn.stand(at: lawn.home, facing: 0.8)
        offered = await isOffered()
        #expect(offered)
        // They go on, and are offered nothing in passing.
        lawn.engine.write { $0.input = SIMD2(0, 1) }
        for _ in 0..<6 { lawn.isle.frame() }
        offered = await isOffered()
        #expect(!offered)
        lawn.stand(at: lawn.home, facing: 0.8)
        lawn.ask(.buildTrap)
        try lawn.work()
        lawn.engine.driver.gain(TrapRules.price)
        lawn.stand(at: lawn.home, facing: 0.8 + .pi)
        offered = await isOffered()
        lawn.ask(.buildTrap)
        #expect(!offered && lawn.engine.traps.count == 1)
    }

    /// **Nor beside a fire, also if that is out:** it burns again tomorrow, and nothing would ever come to a trap there. One that is farther off does not matter.
    @Test(arguments: [true, false], [true, false]) func besideAFireTheyDoNot(isNear: Bool, isOut: Bool) async throws {
        let lawn = try lawn(having: TrapRules.price, old: SIMD2(0, -(isNear ? 9 : HareRules.shy + 4))), driver = lawn.engine.driver
        if isOut { driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: FireRules.full, isNight: false, now: lawn.now) }
        #expect(driver.hearths.count == 2 && driver.hearths.allSatisfy { $0.isOut == isOut })
        lawn.stand(at: lawn.home, facing: 0.8)
        await landed()
        let offered = lawn.heard.last.offer.tap == .buildTrap
        lawn.ask(.buildTrap)
        #expect(offered == !isNear && lawn.engine.traps.count == (isNear ? 0 : 1))
    }

    /// Nor where nothing can be written down: nobody is offered what they cannot have.
    @Test func withoutAStoreThereIsNone() async throws {
        let terrain = try island(), heard = Heard(), engine = IslandEngine(terrain: terrain, store: nil, worldID: nil) { heard.hear($0) }, isle = try Isle(engine, terrain, forage(on: terrain)), home = terrain.definition.hares[0]
        engine.driver.gain(TrapRules.price)
        engine.player.place(x: home.x, z: home.y, facing: 0.8, on: terrain)
        engine.write { $0.heading = 0.8 }
        for _ in 0..<15 { isle.frame() }
        await landed()
        #expect(engine.driver.belongings.carried == TrapRules.price && heard.last.offer == .nothing, "\(heard.last.offer)")
    }

    /// **Nothing else of theirs goes where it stands,** neither a fire nor a rack. A few steps farther back they can have either. And of the three only a fire is of stone: one can hear
    /// that when a spear gets there.
    @Test(arguments: [false, true]) func nothingElseGoesWhereItStands(isARack: Bool) async throws {
        // A rack is for where there is a fire already.
        let price = isARack ? RackRules.price : FireRules.price, lawn = try lawn(having: price, set: 60, fire: isARack ? SIMD2(3.6, 2.4) : nil), trap = try lawn.trap, what: ContextualAction = isARack ? .buildRack : .buildFire
        var back: Double?, refused = 0
        for away in stride(from: 2.2, through: 5, by: 0.2) where back == nil {
            try lawn.stand(away)
            await landed()
            if lawn.heard.last.offer.hold == what { back = away } else { refused += 1 }
        }
        #expect(back != nil && refused > 1, "from \(back ?? -1) m on")
        lawn.ask(isARack ? .buildRack : .build)
        try lawn.work()
        let fires = lawn.engine.fires, racks = lawn.engine.racks
        #expect(fires.count == 2 && racks.count == (isARack ? 1 : 0))
        for rack in racks {
            let corners: [SIMD2<Double>] = [SIMD2(0.9, 0.3), SIMD2(-0.9, 0.3), SIMD2(0.9, -0.3), SIMD2(-0.9, -0.3), SIMD2(0, 0)].map { rack.spot($0.x, $0.y) }
            let nearest = corners.map { trap.away(from: $0) }.min()
            #expect((nearest ?? 0) > 0.2, "\(nearest ?? -1) m")
        }
        if let fire = fires.last { #expect(trap.away(from: SIMD2(fire.x, fire.z)) > FireKit.radius) }
        #expect(lawn.engine.obstacles.built.filter { $0.isStone }.count == fires.count)
    }

    /// **They are shown what the button is about:** where one would stand, which one they would take something out of, and round which one they would have to begin to take it down.
    @Test(arguments: [nil, true, false]) func whatTheButtonIsAboutIsShown(_ isShut: Bool?) async throws {
        let lawn = switch isShut {
        case nil: try lawn(having: TrapRules.price)
        case true?: try lawn(set: 800)
        case false?: try lawn(set: 60)
        }
        if isShut == nil { lawn.stand(at: lawn.home, facing: 0.8) } else { try lawn.stand() }
        lawn.isle.wait(1) { false }
        let glint = lawn.engine.marks.glint, ring = lawn.engine.marks.ring, place = SIMD2(Double(glint.simdPosition.x), Double(glint.simdPosition.z)), isLit = glint.opacity > 0.5
        #expect(ring.opacity < 0.01)
        if isShut == nil { lawn.ask(.buildTrap) }
        let trap = try lawn.trap
        #expect(isShut == false ? !isLit : isLit && simd_distance(place, trap.middle) < 0.02, "the light is at \(place), and the trap at \(trap.middle)")
        guard isShut == false else { return }
        lawn.engine.write { $0.held = .takeTrapDown(trap.id) }
        lawn.isle.wait(1) { false }
        let box = try #require(ring.geometry).boundingBox, middle = SIMD2(Double(box.min.x + box.max.x) / 2, Double(box.min.z + box.max.z) / 2)
        #expect(ring.opacity > 0.9 && simd_distance(middle, trap.middle) < 0.02)
    }

    // MARK: - A hare goes in

    /// **Whoever comes back finds one in it,** and it is written down since when.
    @Test func itIsInThereWhenTheyComeBack() throws {
        let lawn = try lawn(set: 800), trap = try lawn.trap, hare = try #require(lawn.hare(in: trap)), written = try lawn.written()
        #expect(trap.isShut && hare.place == trap.middle && written.traps == [trap])
        #expect(trap.since < lawn.now && trap.since > lawn.now - 400, "it has been \(lawn.now.timeIntervalSince(trap.since)) s")
        #expect(lawn.engine.fauna.hares.all.filter { $0.trap != nil }.count == 1)
        // That was too far away to be seen. What there was to hear of it came from there.
        lawn.isle.wait(1) { false }
        let front = try lawn.front, far = simd_distance(trap.middle, lawn.isle.place), falls = lawn.falls.map { $0?.away ?? 0 }
        #expect(abs(front) < 1e-4 && falls.count == 1 && falls.allSatisfy { abs($0 - far) < 2 && $0 > 20 }, "\(front), \(falls) m away, and it stands \(far) m from them")
        // Whoever opens the island later finds the same.
        let again = try Isle(makeEngine(lawn.isle.terrain, camp: lawn.camp, isDressed: true), lawn.isle.terrain, lawn.isle.forage)
        #expect(again.engine.traps == [trap] && again.engine.fauna.hares.all.first { $0.trap == trap.id }?.id == hare.id)
    }

    /// **Whoever is there and keeps away sees it go in,** and it is since when it was time for that, and not since somebody has seen it.
    @Test func whoKeepsAwaySeesIt() throws {
        let lawn = try lawn(due: 4), before = try lawn.trap, due = TrapRules.due(before)
        #expect(!before.isShut && due > lawn.now)
        try Wilds(isle: lawn.isle, sound: lawn.sound, heard: lawn.heard, camp: lawn.camp).stand(23, from: lawn.home)
        var most = 0.0, was = lawn.engine.fauna.hares.all[0].place
        let after = lawn.isle.wait(90) {
            let place = lawn.engine.fauna.hares.all[0].place
            (most, was) = (max(most, simd_distance(place, was)), place)
            return lawn.engine.traps.first?.isShut == true
        }
        let trap = try lawn.trap, written = try lawn.written()
        #expect(after != nil && lawn.now > due + 2 && trap.since == due && written.traps == [trap], "after \(after ?? -1) s, since \(trap.since.timeIntervalSince(due))")
        #expect(lawn.hare(in: trap)?.id == 0 && most < 0.06, "\(most) m from one picture to the next")
        // It comes down before their eyes, and they hear it from there.
        let front = try lawn.front
        #expect(front > TrapKit.open * 0.9 && front < TrapKit.open && lawn.falls.isEmpty)
        lawn.isle.wait(5) { false }
        let falls = lawn.falls, down = try lawn.front
        #expect(abs(down) < 1e-4 && falls.count == 1 && falls.allSatisfy { $0 != nil }, "\(falls)")
        #expect(lawn.engine.traps == [trap] && lawn.hare(in: trap)?.place == trap.middle)
    }

    /// Whoever has had the game in their pocket finds one in it as well, also right in front of them. Nobody knows what has gone on there in the meantime.
    @Test func whileTheGameWasInTheirPocket() throws {
        let lawn = try lawn(set: 60)
        try lawn.stand(4)
        let day = lawn.engine.clock.timeOfDay(at: lawn.now)
        lawn.isle.wait(2) { false }
        #expect(try !lawn.trap.isShut)
        lawn.later = 900
        lawn.isle.frame()
        let trap = try lawn.trap
        #expect(trap.isShut && lawn.hare(in: trap) != nil && lawn.engine.clock.timeOfDay(at: lawn.now) < day + 0.01)
        let front = try lawn.front
        #expect(abs(front) < 1e-4)
        lawn.isle.wait(1) { false }
        #expect(lawn.falls.isEmpty)
    }

    /// **And so does the next one,** as often as they take one out of there, also where only one of them lives.
    @Test(arguments: [0, 2, 5]) func theNextOneGoesInAsWell(n: Int) throws {
        let lawn = try lawn(n, set: 800), id = try lawn.trap.id
        for _ in 0..<2 {
            try #require(lawn.trap.isShut)
            try lawn.stand()
            lawn.ask(.takeFromTrap(id))
            try lawn.work()
            lawn.isle.wait(3) { false }
            let heard = lawn.falls.count
            #expect(try !lawn.trap.isShut)
            lawn.later += 30 * 60
            lawn.isle.wait(0.5) { false }
            #expect(try lawn.trap.isShut && lawn.falls.count == heard && abs(lawn.front) < 1e-4, "at \(n)")
        }
    }

    /// **In the morning there is one in each of them,** however short the night was. Only where people live none has come.
    @Test func inTheMorningThereIsOneInEach() throws {
        let island = HaresTests.island, homes = island.terrain.definition.hares, other = try #require(homes.firstIndex { simd_distance($0, homes[0]) > 40 }), far = try Self.place(at: homes[other])
        // They sleep so near to the first of them that no hare comes there.
        func beside(_ terrain: Terrain, _ points: [ForagePoint]) throws -> SIMD2<Double> {
            let feet: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(3, 0), SIMD2(-3, 0), SIMD2(0, 3), SIMD2(0, -3)]
            for n in 0..<24 {
                let way = Double(n) * .pi / 12, spot: SIMD2<Double> = homes[0] + SIMD2(sin(way), cos(way)) * 11.5
                let high: [Double] = feet.map { terrain.height(atX: spot.x + $0.x, z: spot.y + $0.y) }
                let isBare = !points.contains { hypot($0.x - spot.x, $0.z - spot.y) < 4 }
                if high.max()! - high.min()! < 1.2, isBare, island.obstacles.isClear(x: spot.x, z: spot.y, radius: 3.5) { return spot }
            }
            throw Nowhere()
        }
        let site = try done(at: beside)
        let engine = site.engine, phone = try Phone(world: site.camp.worldID)
        try phone.store.take(in: site.camp.store.shared(worldID: site.camp.worldID))
        let near = try phone.store.set(trapAt: Trap.Place(x: homes[0].x, z: homes[0].y, yaw: 0), worldID: phone.world, now: site.isle.today)
        let there = try phone.store.set(trapAt: far, worldID: phone.world, now: site.isle.today)
        try engine.hear(try phone.again().shared(worldID: phone.world))
        try #require(site.isle.wait(20) { usleep(1_000); return engine.traps.count == 2 } != nil)
        #expect(engine.traps.allSatisfy { !$0.isShut })
        let evening = site.isle.today
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        try #require(site.isle.wait(12) { engine.player.isAsleep } != nil, "they are not asleep")
        #expect(engine.traps.allSatisfy { !$0.isShut })
        try #require(site.isle.wait(25) { !engine.player.isAsleep } != nil, "they are asleep still")
        let cages = engine.cages.childNodes.map { -asin($0.childNodes[0].simdTransform.columns.1.z) }.sorted()
        #expect(cages.count == 2 && abs(cages[0]) < 1e-4 && abs(cages[1] - TrapKit.open) < 1e-3, "one of them has been down for a while: \(cages)")
        let trap = try #require(engine.traps.first { $0.id == there }), store = WorldStore(context: ModelContext(site.camp.container))
        let caught: [Hare] = engine.fauna.hares.all.filter { $0.trap != nil }
        #expect(trap.isShut && trap.since > evening && caught.count == 1)
        // It is one of those that live there, and it is in there.
        #expect(caught.allSatisfy { $0.trap == there && simd_distance(homes[$0.id], homes[other]) < TrapRules.range && trap.covers($0.place) })
        #expect(engine.traps.first { $0.id == near }?.isShut == false)
        let shut: [UUID] = try store.traps(worldID: phone.world).filter { $0.isShut }.map { $0.id }
        #expect(shut == [there])
    }

    /// **Whoever gets up in the middle of the night has not had one.** The trap is as it was, and whoever has been taken today is not there again. Or there would be no end of meat
    /// for somebody who lies down and gets up, and lies down.
    @Test func whoGetsUpAtNightHasNotHadOne() throws {
        let site = try done(), engine = site.engine, isle = site.isle, phone = try Phone(world: site.camp.worldID), bed = try #require(site.shelters.all.first).id
        try phone.store.take(in: site.camp.store.shared(worldID: site.camp.worldID))
        _ = try phone.store.set(trapAt: try Self.place(at: HaresTests.island.terrain.definition.hares[2]), worldID: phone.world, now: isle.today)
        try engine.hear(try phone.again().shared(worldID: phone.world))
        try #require(isle.wait(20) { usleep(1_000); return engine.traps.count == 1 } != nil)
        for what in [Catch.hare(0), .crab(0)] { engine.fauna.release(what, isTaken: true) }
        func isHidden(_ crab: Crab) -> Bool { if case .hides = crab.doing { true } else { false } }
        func sleep(until isEnough: () -> Bool) throws {
            try site.stand(at: 0, 1.9)
            engine.ask(.sleep(bed))
            try #require(isle.wait(12) { engine.player.isAsleep } != nil, "they are not asleep")
            try #require(isle.wait(25) { if isEnough() { engine.ask(.getUp) }; return !engine.player.isAsleep } != nil, "they are asleep still")
            isle.wait(0.5) { false }
        }
        for _ in 0..<2 {
            try sleep { true }
            #expect(engine.clock.day(at: isle.today) == 0 && engine.traps.map(\.isShut) == [false])
            #expect(engine.fauna.hares.all[0].isGone && isHidden(engine.fauna.crabs.all[0]))
        }
        try sleep { false }
        #expect(engine.clock.day(at: isle.today) == 1 && engine.traps.map(\.isShut) == [true])
        #expect(!engine.fauna.hares.all[0].isGone && !isHidden(engine.fauna.crabs.all[0]))
    }

    /// And so it is for somebody who has gone down, and comes round at dawn.
    @Test func whoComesRoundFindsOneAsWell() throws {
        let lawn = try lawn(set: 60)
        #expect(try !lawn.trap.isShut)
        lawn.engine.wake(now: lawn.now)
        lawn.isle.frame()
        let trap = try lawn.trap, written = try lawn.written()
        #expect(trap.isShut && lawn.hare(in: trap) != nil && written.traps == [trap])
        let front = try lawn.front
        #expect(abs(front) < 1e-4)
        lawn.isle.wait(1) { false }
        #expect(lawn.falls.isEmpty)
    }

    // MARK: - Taking it

    /// **They kneel down before it, and when there is something to be seen again the meat is theirs and the trap is set.** From wherever they come.
    @Test(arguments: [0.0, 1.7, 3.14, -1.4]) func theyTakeItOut(round: Double) async throws {
        let lawn = try lawn(set: 800), before = try lawn.trap, hare = try #require(lawn.hare(in: before)), engine = lawn.engine
        try lawn.stand(round: round)
        await landed()
        #expect(lawn.heard.last.offer == Offer(tap: .takeFromTrap(before.id)), "\(lawn.heard.last.offer)")
        lawn.ask(.takeFromTrap(before.id))
        // Nothing is different before it is dark.
        let after = lawn.isle.wait(12) { engine.driver.belongings.carried.meat > 0 }
        let trap = try lawn.trap, written = try lawn.written()
        #expect(after != nil && engine.driver.belongings.carried == Stock(meat: HareRules.pieces) && written.carried == Stock(meat: HareRules.pieces))
        #expect(!trap.isShut && trap.id == before.id && trap.place == before.place && abs(trap.since.timeIntervalSince(lawn.now)) < 1 && written.traps == [trap])
        await landed()
        #expect(lawn.heard.last.isDim && lawn.heard.reports.allSatisfy { $0.isDim || $0.carried == .none }, "they would see it done")
        let front = try lawn.front
        #expect(abs(front - TrapKit.open) < 1e-3, "and it stands again before they see anything")
        let own = trap.own(lawn.isle.place)
        #expect(abs(own.x) < 0.3 && own.y > Trap.half && own.y < 1.5, "they are at \(own), and not at its mouth")
        lawn.isle.frame()
        #expect(engine.fauna.hares.all[hare.id].isGone)
        try #require(lawn.isle.wait(5) { engine.player.person?.isBusy == false } != nil)
        await landed()
        #expect(lawn.heard.last.offer == Offer(hold: .takeTrapDown(trap.id)) && !lawn.heard.last.isDim, "\(lawn.heard.last.offer)")
        // And it is not time for the next one yet.
        lawn.isle.wait(5) { false }
        #expect(engine.traps == [trap])
    }

    /// **And where something stands in their way to the mouth of it.** They go past the other side, or kneel down where they are.
    @Test(arguments: [true, false]) func whateverStandsThereTheyGetIt(isShutOff: Bool) throws {
        let ground = HaresTests.island
        func isOne(_ place: Trap.Place, _ round: Double) -> Bool {
            let trap = Trap(id: UUID(), place: place, since: .distantPast, isShut: true), at = trap.spot(sin(round) * 1.3, cos(round) * 1.3)
            var solid = ground.obstacles
            solid.built = trap.obstacles
            guard ShelterRules.canBe(at, on: ground.terrain, among: solid) else { return false }
            guard let way = Errand.emptying(trap, from: at, on: ground.terrain, among: solid).trap?.way?.way else { return isShutOff }
            return !isShutOff && trap.own(way[0]).x * trap.own(at).x < 0
        }
        let rounds: [Double] = (2...10).map { Double($0) * .pi / 6 }, all = TrappingTests.places().flatMap { place in rounds.map { (place: place, round: $0) } }
        // The last ones are so far from where they begin that there is one in it already.
        let one = try #require(all.last { isOne($0.place, $0.round) }, "there is no such place on the island")
        let lawn = try lawn(set: 800, at: one.place), trap = try lawn.trap
        try #require(trap.isShut)
        try lawn.stand(1.3, round: one.round)
        lawn.ask(.takeFromTrap(trap.id))
        #expect(lawn.isle.wait(12) { lawn.engine.driver.belongings.carried.meat > 0 } != nil)
        let own = trap.own(lawn.isle.place)
        #expect(isShutOff ? simd_length(own) < 1.6 : abs(own.x) < 0.35 && own.y > Trap.half, "they are at \(own)")
        #expect(try lawn.engine.driver.belongings.carried == Stock(meat: HareRules.pieces) && !lawn.trap.isShut)
    }

    /// Whoever walks off before it is dark has not got it.
    @Test func whoWalksOffHasNotGotIt() throws {
        let lawn = try lawn(set: 800), before = try lawn.trap
        try lawn.stand(2.2)
        lawn.ask(.takeFromTrap(before.id))
        lawn.isle.wait(0.4) { false }
        #expect(lawn.player.errands.count == 1)
        lawn.engine.write { $0.input = SIMD2(0, -1) }
        lawn.isle.wait(6) { false }
        #expect(lawn.engine.traps == [before] && lawn.hare(in: before) != nil && lawn.engine.driver.belongings.carried == .none && lawn.player.errands.isEmpty)
    }

    /// With no room for meat it stays in there, and they are told why. With room for one piece they get one.
    @Test func thereHasToBeRoomForIt() async throws {
        let lawn = try lawn(having: Stock(meat: PackRules.most), set: 800), trap = try lawn.trap
        try lawn.stand()
        await landed()
        #expect(lawn.heard.last.offer.tap == nil && lawn.heard.last.noRoomFor == .meat, "\(lawn.heard.last.offer)")
        lawn.ask(.takeFromTrap(trap.id))
        lawn.ask(.takeTrapDown(trap.id))
        #expect(lawn.player.errands.isEmpty && lawn.engine.traps == [trap])
        // With their back to it they do not ask themselves that.
        try lawn.stand(1.5, round: .pi)
        lawn.stand(at: lawn.isle.place, facing: lawn.player.facing + .pi)
        await landed()
        #expect(lawn.heard.last.noRoomFor == nil)
        lawn.engine.driver.use(.one(.meat))
        try lawn.stand()
        lawn.ask(.takeFromTrap(trap.id))
        try #require(lawn.isle.wait(12) { lawn.engine.driver.belongings.carried.meat == PackRules.most } != nil)
        #expect(try !lawn.trap.isShut)
    }

    // MARK: - Taking it down

    /// One without a hare comes down again. What it was made of is theirs, as far as they can carry it, and then there is nothing of it. They can set one up there again
    /// at once, also if they have had the sticks for that before, and have not moved since.
    @Test(arguments: [(5, 1.5), (PackRules.most, Trap.front)]) func anEmptyOneComesDown(wood: Int, away: Double) async throws {
        let lawn = try lawn(having: Stock(wood: wood), set: 60), trap = try lawn.trap
        try lawn.stand(away)
        await landed()
        #expect(lawn.heard.last.offer == Offer(hold: .takeTrapDown(trap.id)), "\(lawn.heard.last.offer)")
        lawn.ask(.takeTrapDown(trap.id))
        let written = try lawn.written()
        #expect(lawn.engine.traps.isEmpty && written.traps.isEmpty && written.carried == Stock(wood: PackRules.most) && lawn.engine.driver.belongings.carried == written.carried)
        #expect(lawn.player.errands.count == 1)
        #expect(lawn.engine.cages.childNodes.count == 1, "until they have got to it")
        // Where it still is to be seen there is no light for the next one.
        try #require(lawn.isle.wait(8) { lawn.player.errands.first?.isReached == true } != nil)
        lawn.isle.wait(1) { false }
        await landed()
        #expect(lawn.heard.last.offer.tap == nil && lawn.engine.marks.glint.opacity < 0.1, "\(lawn.heard.last.offer)")
        let off = try lawn.off(trap, goesUp: false)
        #expect(off.most < 0.06 && off.times > 50, "a hand is \(off.most) m from where it has to be")
        lawn.isle.wait(0.5) { false }
        #expect(lawn.isOpen(trap.middle) && lawn.engine.cages.childNodes.isEmpty)
        await landed()
        #expect(lawn.heard.last.offer.tap == .buildTrap, "there can be another one: \(lawn.heard.last.offer)")
    }

    // MARK: - What can go wrong

    /// **Whatever cannot be written down has not happened.**
    @Test(arguments: [nil, false, true]) func whatCannotBeWrittenDownHasNotHappened(_ isShut: Bool?) async throws {
        let terrain = try island(), home = terrain.definition.hares[0], heard = Heard(), place = try Self.place(at: home)
        let camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z, with: TrapRules.price, tools: Set(Tool.allCases), trap: isShut.map { (place, $0) })
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false) { heard.hear($0) }, player = engine.player, renderer = frames()
        var time = 0.0
        func draw(_ n: Int = 1) {
            for _ in 0..<n {
                time += 1.0 / 30
                engine.draw(renderer, at: time)
            }
        }
        draw(8)
        let traps = engine.traps, at = traps.first?.spot(0, 1.5) ?? home
        player.place(x: at.x, z: at.y, facing: traps.first.map { atan2($0.middle.x - at.x, $0.middle.y - at.y) } ?? 0.8, on: terrain)
        draw(10)
        await landed()
        let trap = traps.first?.id ?? UUID(), (asked, offer): (IslandEngine.Request, Offer) = switch isShut {
        case nil: (.buildTrap, Offer(tap: .buildTrap, hold: .buildFire))
        case false?: (.takeTrapDown(trap), Offer(hold: .takeTrapDown(trap)))
        case true?: (.takeFromTrap(trap), Offer(tap: .takeFromTrap(trap)))
        }
        #expect(traps.map(\.isShut) == (isShut.map { [$0] } ?? []) && heard.last.offer == offer, "\(heard.last.offer)")
        engine.ask(asked)
        draw(90)
        #expect(engine.traps == traps && engine.driver.belongings.carried == TrapRules.price && player.errands.isEmpty && !(player.person?.isBusy ?? false))
        // They see it again.
        await landed()
        #expect(!heard.last.isDim)
    }

    /// **Nobody digs up what it stands on,** nor where a hare has to come along and somebody is on their knee, and nobody builds a fire right over it.
    @Test func whatItStandsOnIsTaken() async throws {
        let lawn = try lawn(having: Stock(wood: 8, stone: 8), set: 60), trap = try lawn.trap
        var worst = (under: 0, what: ""), near = Double.infinity, dug = 0
        for round in stride(from: 0.0, to: 6.2, by: 0.7) {
            for away in [0.95, 1.5, 2.2, 2.8] {
                for what in [IslandEngine.Request.dig, .level] {
                    try lawn.stand(away, round: round)
                    lawn.ask(what)
                    lawn.isle.frame()
                    guard let dig = lawn.player.errands.first?.digs?.all else { continue }
                    dug += 1
                    let under = dig.points.filter { $0.heights.last != $0.heights.first && trap.away(from: $0.at) < 0.5 }.count
                    if under > worst.under { worst = (under, "\(under) spots that it needs, as they \(what) \(away) m away at \(round)") }
                }
                try lawn.stand(away, round: round)
                await landed()
                let ahead = lawn.player.ahead(BuildSpot.ahead)
                if lawn.heard.last.offer.hold == .buildFire { near = min(near, trap.away(from: SIMD2(ahead.x, ahead.z)) - FireKit.radius) }
            }
        }
        #expect(dug > 10 && worst.under == 0, "\(dug) times, \(worst.what)")
        #expect(near > 0.1, "a fire would be \(near) m from it")
    }
}
