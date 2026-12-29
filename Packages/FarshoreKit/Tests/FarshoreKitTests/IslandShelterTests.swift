import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// The shelters of the island, from the button to the store and back.
///
/// How the logs lie in one is in `CarpentryTests`, how somebody puts them there and takes them out again in `RaisingTests`, and what is
/// kept of it in `ShelterStoreTests`. This one is about who is asked, what is written down when, and what else there is on an island.
@MainActor
@Suite(.fewAtATime)
struct IslandShelterTests: DrivesAnIsland {
    // MARK: - Building one

    /// **From the button to the store and back.** With a log on their shoulder they can begin one, and with the next they go on with it. Whoever
    /// opens the island tomorrow finds it as it was left.
    @Test func aShelterIsBuiltLogByLog() async throws {
        let heard = Heard(), sound = Recorder(), site = try site(built: 0, lying: 2, sound: sound, heard: heard), engine = site.engine, isle = site.isle
        try site.lift(0)
        try site.walk(to: 0, 1.9)
        await landed()
        #expect(heard.last.offer == Offer(tap: .putDown, hold: .buildShelter), "\(heard.last.offer)")
        sound.rewind()
        engine.ask(.buildShelter)
        #expect(isle.wait(12) { !engine.player.isHauling } != nil)
        let first = try #require(try site.written().first)
        #expect(try site.written().count == 1 && first.logs.map(\.name) == [site.names[0]] && site.counts == [1])
        #expect(try site.lies(site.names[0]) == nil && !site.logs.lying.contains { $0.name == site.names[0] })
        #expect(sound.noises.filter { [.ram, .knock, .log].contains($0) } == [.ram, .ram, .ram], "\(sound.noises)")

        try site.lift(1)
        try site.walk(to: 0, 1.9)
        await landed()
        #expect(heard.last.offer == Offer(tap: .placeLog(first.id)), "\(heard.last.offer)")
        engine.ask(.placeLog(first.id))
        #expect(isle.wait(12) { !engine.player.isHauling } != nil)
        #expect(try site.written().map { $0.logs.map(\.name) } == [Array(site.names.prefix(2))] && site.written()[0].id == first.id && site.counts == [2])

        let other = try again(site), there = try #require(other.engine.woodcutting).nodes.shelters
        #expect(there.all.map(\.logs.count) == [2] && there.all.map(\.place) == site.shelters.all.map(\.place))
        for (was, now) in zip(site.shelters.logs, there.logs) {
            #expect(was.name == now.name && simd_distance(was.lie.columns.3, now.lie.columns.3) < 1e-4 && simd_distance(was.lie.columns.0, now.lie.columns.0) < 1e-4)
            #expect(!other.engine.obstacles.isClear(x: Double(now.lie.columns.3.x), z: Double(now.lie.columns.3.z), radius: 0.1), "one can walk through it")
        }
    }

    /// The beam comes down on two posts, and it sounds like that.
    @Test func woodOnWoodKnocks() throws {
        let sound = Recorder(), site = try site(built: 2, sound: sound), engine = site.engine
        try site.lift(2)
        try site.walk(to: 0, 1.9)
        sound.rewind()
        engine.ask(.placeLog(try #require(site.shelters.all.first).id))
        #expect(site.isle.wait(12) { !engine.player.isHauling } != nil && site.counts == [3])
        #expect(sound.noises.filter { [.ram, .knock, .log].contains($0) } == [.knock], "\(sound.noises)")
    }

    /// Whoever walks is not offered a place for one: it would be somewhere else by the time that they had pushed the button.
    @Test func whoWalksIsNotOfferedAPlace() async throws {
        let heard = Heard(), site = try site(built: 0, heard: heard), engine = site.engine
        try site.lift(0)
        try site.walk(to: 0, 1.9)
        await landed()
        #expect(heard.last.offer.hold == .buildShelter, "\(heard.last.offer)")
        let out = site.place.yaw
        engine.write { ($0.heading, $0.input) = (out, SIMD2(0, 1)) }
        site.isle.wait(2) { false }
        await landed()
        #expect(simd_length(engine.player.velocity) > 1 && heard.last.offer == Offer(tap: .putDown), "\(heard.last.offer)")
    }

    /// Nobody lays a fire right in front of it, or in it.
    @Test func noFireIsLaidInFrontOfIt() throws {
        let site = try site(built: 4, with: FireRules.price), engine = site.engine
        engine.ask(.build)
        site.isle.wait(0.5) { false }
        #expect(engine.player.errands.isEmpty && engine.fires.count == 1)
        try site.stand(at: 0, 5.5)
        engine.ask(.build)
        site.isle.wait(0.5) { false }
        #expect(!engine.player.errands.isEmpty && engine.fires.count == 2, "there is room for one here")
    }

    /// **Nothing grows in it, and there are leaves on the ground.** Whoever draws the ground and the grass is told where that is.
    @Test func theGroundInItIsItsOwn() throws {
        let site = try site(built: Site.whole)
        func floors(_ key: String) -> [SCNMatrix4] {
            let all = site.engine.scene.rootNode.childNodes { node, _ in node.geometry != nil }.flatMap { $0.geometry?.materials ?? [] }
            return all.compactMap { ($0.value(forKey: key) as? NSValue)?.scnMatrix4Value }
        }
        for key in ["gFloors", "meadowFloors"] {
            let there = floors(key), middle = there.map { site.bare.own(SIMD2(Double($0.m11), Double($0.m12))) }
            #expect(!there.isEmpty && there.allSatisfy { $0.m44 == 1 } && middle.allSatisfy { abs($0.x) < 0.25 && $0.y < 0 && $0.y > -Shelter.deep }, "\(key): \(there.map(\.m44)), \(middle)")
        }
    }

    /// The outlines are as bright as the hour is.
    @Test func atNightItsOutlinesAreDim() throws {
        let site = try site(built: 0), outlines = site.engine.woodcutting!.nodes.outlines
        func bright(at hour: Double) throws -> Float {
            try site.turn(to: hour)
            try site.lift(0)
            try site.walk(to: 0, 1.9)
            site.engine.write { $0.isHolding = true }
            site.isle.wait(1) { false }
            site.engine.write { $0.isHolding = false }
            return try #require(outlines.childNodes.first { !$0.isHidden }?.geometry?.firstMaterial?.value(forKey: "outlineLight") as? NSValue).scnVector4Value.w
        }
        let day = try bright(at: 0.3), night = try bright(at: 0.85)
        #expect(day > 0.8 && night < 0.5, "\(day) by day, and \(night) at night")
    }

    /// **As long as the button is held, all of it is to be seen.** When they let go of it, nothing is.
    @Test func holdingTheButtonShowsIt() throws {
        let site = try site(built: 0), outlines = site.engine.woodcutting!.nodes.outlines
        func seen() -> Int { outlines.childNodes.filter { !$0.isHidden && $0.opacity > 0.2 }.count }
        try site.lift(0)
        try site.walk(to: 0, 1.9)
        #expect(seen() == 0)
        site.engine.write { $0.isHolding = true }
        site.isle.wait(1) { false }
        #expect(seen() > 6, "\(seen()) logs of it")
        site.engine.write { $0.isHolding = false }
        site.isle.wait(1) { false }
        #expect(seen() == 0)
    }

    /// **It is there or it is not.** What cannot be written down is not built, and they still have the log.
    @Test func whatCannotBeWrittenDownIsNotBuilt() throws {
        let terrain = try island(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), open = try clearing(on: terrain, things, points)
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - open.x, $0.thing.z - open.y) < 40 }, tree = try #require(trees.min { $0.thing.scale < $1.thing.scale })
        let felled = FelledTree(tree: tree.name, mark: SIMD2(tree.thing.x, tree.thing.z + 1), way: 0, logs: [.init(x: open.x, z: open.y, yaw: 0.3)]), name = LogName(tree: tree.name, n: 0)
        let camp = try UnwritableStore(fireAtX: open.x - 8, z: open.y, felled: felled), isle = try Isle(IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID), terrain, points), engine = isle.engine
        engine.woodcutting?.yard.sync {}
        isle.wait(1) { false }
        try isle.stand(1.1, from: open, close: 0.6)
        engine.ask(.lift(name))
        try #require(isle.wait(8) { engine.player.shouldered != nil } != nil)
        isle.wait(1) { false }
        engine.ask(.buildShelter)
        isle.frame()
        #expect(!engine.player.errands.isEmpty, "they are not even on their way")
        isle.wait(8) { false }
        #expect(engine.player.carried == name && engine.player.errands.isEmpty && engine.woodcutting?.nodes.shelters.all.isEmpty == true)
    }

    /// The one that they are at, with a log for it or without one, and nothing else.
    @Test func whoeverIsNotAtItIsRefused() throws {
        let site = try site(built: 4), engine = site.engine, id = try #require(site.shelters.all.first).id
        func isRefused(_ requests: [IslandEngine.Request]) {
            for request in requests {
                engine.ask(request)
                site.isle.frame()
                #expect(engine.player.errands.isEmpty, "\(request)")
            }
        }
        isRefused([.buildShelter, .placeLog(id), .takeLog(UUID())])
        engine.player.place(x: site.bare.spot(0, 5).x, z: site.bare.spot(0, 5).y, facing: site.place.yaw + .pi, on: site.isle.terrain)
        isRefused([.takeLog(id)])
        try site.lift(4)
        try site.walk(to: 0, 1.9)
        isRefused([.takeLog(id), .placeLog(UUID()), .buildShelter])
        try site.walk(to: 0, 5.5)
        isRefused([.placeLog(id)])
    }

    // MARK: - Taking one apart

    /// **The last log of it comes out again, and until it is somewhere else it is still part of it**: closed in between, the island is opened again
    /// with all of it there. And whoever goes back to the title has put it back.
    @Test(arguments: [false, true]) func whoLeavesWithALogOfItFindsAllOfItThere(isTitle: Bool) async throws {
        let heard = Heard(), site = try site(built: 4, lying: 0, heard: heard), was = try site.written()
        await landed()
        #expect(heard.last.offer == Offer(hold: .takeLog(was[0].id)), "\(heard.last.offer)")
        try site.take()
        #expect(site.engine.player.carried == site.names[3] && site.counts == [3])
        #expect(try site.written() == was)
        if isTitle {
            site.engine.write { ($0.framing, $0.glide) = (.title, 0) }
            site.isle.wait(0.5) { false }
            #expect(site.counts == [4] && site.engine.player.carried == nil && !site.engine.player.isHauling)
            #expect(try site.written() == was)
        } else {
            #expect(try again(site).engine.woodcutting?.nodes.shelters.all.map(\.logs.count) == [4])
        }
    }

    /// Put down, it is a log like any other. The shelter is one short.
    @Test func whatTheyTakeOutLiesWhereTheyPutIt() throws {
        let site = try site(built: 4, lying: 0)
        try site.take()
        try site.walk(to: 0, 3)
        site.engine.ask(.putDown)
        #expect(site.isle.wait(8) { !site.engine.player.isHauling } != nil)
        let place = try #require(try site.lies(site.names[3]))
        #expect(try site.written().map(\.logs.count) == [3] && site.logs[site.names[3]]?.place == place && site.counts == [3])
    }

    /// **What could not be written down is tried again before the next thing is.** A log that they had out of it, and that is in there still as far as the
    /// store knows, would be part of it again tomorrow, and none of the others the same.
    @Test func whatCouldNotBeWrittenDownIsTriedAgain() throws {
        let site = try site(built: 3, lying: 2), engine = site.engine, store = site.camp.store, world = site.camp.worldID, id = try #require(site.shelters.all.first).id
        try site.take()
        // Far from the next one.
        try site.walk(to: 3.4, 1.2)
        // As long as there is another one on top of it the store does not let go of it.
        try store.build(BuiltShelter.Log(name: site.names[4], isThinUp: true), into: id, worldID: world, now: Date())
        engine.ask(.putDown)
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        // And one more, which cannot be out of it before that one is.
        try site.walk(to: 0, 1.9)
        try site.take()
        try site.walk(to: -3.4, 1.2)
        engine.ask(.putDown)
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        let there = try [1, 2].map { try #require(site.logs[site.names[$0]]).place }
        #expect(try site.written().map(\.logs.count) == [4] && site.counts == [1], "it has been written down")
        try store.move(site.names[4], to: .init(x: 20, z: 20, yaw: 0), worldID: world, now: Date())

        try site.lift(3)
        try site.walk(to: 0, 1.9)
        engine.ask(.placeLog(id))
        try #require(site.isle.wait(10) { !engine.player.isHauling } != nil)
        #expect(site.counts == [2])
        #expect(try site.written().first?.logs.map(\.name) == [0, 3].map { site.names[$0] })
        #expect(try [1, 2].map { try site.lies(site.names[$0]) } == there)
    }

    /// One that could not be written down where it lay, and is on a fire since, lies nowhere any more. It does not keep the others from being written down.
    @Test func whatHasBurntSinceIsNotTriedAgain() throws {
        let site = try site(built: 3, lying: 2, fire: SIMD2(3.6, 1.4)), engine = site.engine, store = site.camp.store, world = site.camp.worldID
        let id = try #require(site.shelters.all.first).id, fire = try #require(engine.fires.last)
        engine.driver.step(playerX: fire.x, playerZ: fire.z, playerHeight: 100, dt: FireRules.full - 200, isNight: false, now: Date())
        try site.take()
        try site.walk(to: -3.4, 1.2)
        try store.build(BuiltShelter.Log(name: site.names[4], isThinUp: true), into: id, worldID: world, now: Date())
        engine.ask(.putDown)
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        #expect(try site.lies(site.names[2]) == nil, "it has been written down")
        try store.move(site.names[4], to: .init(x: 20, z: 20, yaw: 0), worldID: world, now: Date())

        try site.lift(2)
        try site.walk(to: 2.4, 1.6)
        engine.ask(.burn(fire.id))
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        #expect(site.logs[site.names[2]] == nil, "it is not on the fire")
        try site.lift(3)
        try site.walk(to: 0, 3)
        engine.ask(.putDown)
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        let there = try #require(site.logs[site.names[3]]).place
        #expect(try site.lies(site.names[3]) == there && site.lies(site.names[2]) == nil && site.written().map(\.logs.count) == [2])
    }

    /// **On a cold night a roof is firewood.**
    @Test func aLogOfTheRoofBurns() async throws {
        let heard = Heard(), site = try site(built: 5, lying: 0, fire: SIMD2(3.6, 1.4), heard: heard), engine = site.engine, fire = try #require(engine.fires.last)
        // It has been burning for a while.
        engine.driver.step(playerX: fire.x, playerZ: fire.z, playerHeight: 100, dt: FireRules.full - 200, isNight: false, now: Date())
        try site.take()
        try site.walk(to: 2.4, 1.6)
        await landed()
        #expect(heard.last.offer.tap == .burn(fire.id, isOut: false), "\(heard.last.offer)")
        engine.ask(.burn(fire.id))
        #expect(site.isle.wait(8) { !engine.player.isHauling } != nil)
        #expect(try site.written().map(\.logs.count) == [4] && site.lies(site.names[4]) == nil && site.logs[site.names[4]] == nil && site.counts == [4])
        #expect(try #require(engine.driver.hearths.last).left > 400)
    }

    // MARK: - Going down

    /// **A log is in one place, and in one only.** Going down with one of its logs they let go of that, and it lies there from then on.
    @Test func whoPassesOutWithALogOfItLosesThat() throws {
        let site = try site(built: 4, lying: 0), engine = site.engine
        try site.take()
        try site.walk(to: 0, 2.6)
        site.passOut()
        #expect(engine.driver.state.isDead && engine.player.carried == nil)
        let place = try #require(try site.lies(site.names[3]))
        #expect(try site.written().map(\.logs.count) == [3])
        engine.ask(.wake)
        site.isle.wait(1) { false }
        #expect(site.counts == [3] && site.logs[site.names[3]]?.place == place)
    }

    /// And going down in the middle of putting one there, they have put it there: it is part of it from when it is written down.
    @Test func whoPassesOutBuildingHasBuiltIt() throws {
        let site = try site(built: 4), engine = site.engine, id = try #require(site.shelters.all.first).id
        try site.lift(4)
        try site.walk(to: 0, 1.9)
        engine.ask(.placeLog(id))
        try #require(site.isle.wait(8) { (try? site.written().map(\.logs.count)) == [5] } != nil)
        #expect(engine.player.carried == site.names[4] && site.counts == [4], "it is there before they have put it there")
        site.passOut()
        #expect(engine.driver.state.isDead && engine.player.carried == nil && site.counts == [5], "\(site.counts)")
        engine.ask(.wake)
        site.isle.wait(1) { false }
        #expect(site.counts == [5] && site.logs[site.names[4]] == nil && !engine.player.isHauling)
        #expect(try site.written().map(\.logs.count) == [5])
    }

    // MARK: - What else there is

    /// **What only lies on the ground makes way for it**, and is there again when it is gone.
    @Test func whatLiesThereMakesWay() async throws {
        let heard = Heard(), site = try site(built: 1, lying: 0, at: { let stick = try aStick(on: $0, $1); return SIMD2(stick.x, stick.z) }, heard: heard), engine = site.engine, stick = try aStick(on: site.isle.terrain, site.isle.forage)
        await landed()
        #expect(engine.forageNodes.isHidden(id: stick.id) == true && engine.driver.offer == nil && heard.last.offer.tap == nil, "\(heard.last.offer)")
        try site.take()
        site.isle.frame()
        #expect(site.shelters.all.isEmpty && engine.forageNodes.isHidden(id: stick.id) == false)
        try site.walk(to: 0, 2.9)
        engine.ask(.putDown)
        #expect(site.isle.wait(8) { !engine.player.isHauling } != nil)
        let at = site.bare.spot(0, 1.4)
        engine.player.place(x: at.x, z: at.y, facing: site.place.yaw + .pi, on: site.isle.terrain)
        site.isle.frame()
        #expect(engine.driver.offer == stick)
    }

    /// **No tree comes down on it**, however they look when they cut it down.
    @Test func noTreeComesDownOnIt() throws {
        let terrain = try island(), camp = try camp(), things = IslandThings.load(terrain.definition, from: .module), points = forage(on: terrain), solid = Obstacles(things.map(\.obstacle)), home = terrain.landing
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - home.x, $0.thing.z - home.z) < 100 }
        // With nothing else round it for as far as it is high, and more or less level there.
        let tree = try #require(trees.first { tree in
            let x = tree.thing.x, z = tree.thing.z, here = terrain.height(atX: x, z: z)
            return hypot(x - home.x, z - home.z) > 14 && stride(from: 0.0, to: 6.28, by: 0.3).allSatisfy { way in
                [1.6, 3, 4.5].allSatisfy { far in
                    let at = SIMD2(x + sin(way) * far, z + cos(way) * far)
                    return solid.isClear(x: at.x, z: at.y, radius: 0.5) && abs(terrain.height(atX: at.x, z: at.y) - here) < 1.2
                }
            }
        })
        let foot = SIMD2(tree.thing.x, tree.thing.z), other = try #require(trees.first { hypot($0.thing.x - foot.x, $0.thing.z - foot.y) > 12 })
        // Which way it goes with nothing there.
        let player = foot + SIMD2(0, -1), way = FellingRules.way(of: tree.thing, from: player, looking: 0, on: terrain, among: solid)
        // Where one of its posts is still missing: whatever stands there already is in the way of a tree in any case.
        let ahead = SIMD2(sin(way), cos(way)) * 3.2, aside = SIMD2(cos(way), -sin(way)) * (Shelter.apart / 2), middle = foot + ahead + aside
        try camp.store.place(kind: .campfire, x: home.x, z: home.z, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -100))
        try camp.store.fell(FelledTree(tree: other.name, mark: SIMD2(other.thing.x, other.thing.z + 1), way: 0, logs: [.init(x: other.thing.x, z: other.thing.z + 2, yaw: 0)]), worldID: camp.worldID, now: Date())
        try camp.store.begin(Shelter.Place(x: middle.x, z: middle.y, yaw: way), with: BuiltShelter.Log(name: LogName(tree: other.name, n: 0), isThinUp: true), worldID: camp.worldID, now: Date())
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true), terrain, points), engine = isle.engine
        engine.woodcutting?.yard.sync {}
        isle.wait(1) { false }
        let shelter = try #require(engine.woodcutting?.nodes.shelters.all.first)
        engine.player.place(x: player.x, z: player.y, facing: 0, on: terrain)
        engine.write { $0.heading = 0 }
        for _ in 0..<20 { isle.frame() }
        engine.ask(.cutDown(tree.name))
        try #require(isle.wait(60) { engine.falls == 1 } != nil, "it has not come down")
        let fell = try #require(try camp.store.felled(among: [tree.name], worldID: camp.worldID).first), along = SIMD2(sin(fell.way), cos(fell.way))
        let off = stride(from: 0.5, through: FellingRules.trunk * tree.thing.scale, by: 0.1).map { far -> Double in let at = foot + along * far; return simd_distance(shelter.nearest(to: at), at) }.min()!
        #expect(off > 0.3, "it lies \(off) m from it")
    }

    /// Nobody begins a day in one, and nobody is shut in by one that is beside their fire.
    @Test func nobodyWakesInOne() throws {
        let terrain = try island(), home = SIMD2(terrain.landing.x, terrain.landing.z), begins = makeEngine(terrain, camp: try camp()).player
        // Right where they would begin otherwise, as near to the fire as it can be.
        let way = simd_normalize(SIMD2(begins.worldX, begins.worldZ) - home), yaw = atan2(-way.x, -way.y), spot = home + way * (ShelterRules.toAFire + 0.02)
        let site = try site(built: 7, at: { _, _ in spot }), engine = site.engine
        try #require(ShelterRules.hasRoom(fireAt: home, beside: [Shelter(id: UUID(), place: Shelter.Place(x: spot.x, z: spot.y, yaw: yaw), logs: [])]))
        engine.wake(now: Date(), heading: 2)
        site.isle.wait(0.5) { false }
        let place = site.isle.place, shelter = try #require(site.shelters.all.first)
        #expect(simd_distance(shelter.nearest(to: place), place) > 0.2, "they wake in it")
        #expect(LocomotionRules.leadsAnywhere(fromX: place.x, z: place.y, on: terrain, among: engine.obstacles, trying: 0.25), "they are shut in")
    }
}
