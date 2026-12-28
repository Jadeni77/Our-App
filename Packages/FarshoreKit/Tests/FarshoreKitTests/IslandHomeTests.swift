import Foundation
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// **Whoever has built a shelter is at home there.** They wake up there when they have passed out, a day begins there, and that is what the
/// title shows.
///
/// Which of them it is, is in `HomeTests`, and how the title looks at one in `CinemaTests`.
@MainActor
struct IslandHomeTests: DrivesAnIsland {
    private func id(_ site: Site) throws -> UUID { try #require(site.shelters.all.first { $0.place == site.place }).id }
    private func home(_ engine: IslandEngine) -> UUID? { if case .shelter(let shelter) = engine.home { shelter.id } else { nil } }
    private func leave(_ site: Site) {
        site.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        site.isle.wait(0.3) { false }
    }
    private func comeBack(_ site: Site) {
        site.engine.write { ($0.framing, $0.glide) = (.follow, 0) }
        site.isle.wait(0.3) { false }
    }
    private func isAtTheLanding(_ isle: Isle) -> Bool { isBeside(isle.terrain.landing.x, isle.terrain.landing.z, isle.engine.player) }

    /// They stand near it, on their feet and in nothing, and can go anywhere from there.
    private func isAtIt(_ site: Site, _ isle: Isle) throws {
        let shelter = try #require(isle.engine.woodcutting?.nodes.shelters.all.first { $0.place == site.place }), off = simd_distance(shelter.nearest(to: isle.place), isle.place)
        #expect(off > 0.3 && off < 3, "\(off) m from it, at \(shelter.own(isle.place))")
        #expect(LocomotionRules.leadsAnywhere(fromX: isle.place.x, z: isle.place.y, on: isle.terrain, among: isle.engine.obstacles, trying: 0.25), "they are shut in")
    }
    /// The camera is so far out of its open side, and looks at it.
    private func isShown(_ site: Site, _ engine: IslandEngine) {
        let eye = engine.camera.simdWorldPosition, front = engine.camera.simdWorldFront, own = site.bare.own(SIMD2(Double(eye.x), Double(eye.z)))
        let way = simd_normalize(SIMD2(site.place.x, site.place.z) - SIMD2(Double(eye.x), Double(eye.z))), look = simd_normalize(SIMD2(Double(front.x), Double(front.z)))
        #expect(own.y > 3 && simd_length(own) < 8, "seen from \(own)")
        #expect(simd_dot(way, look) > 0.9, "it is not in the picture")
    }

    /// **Whoever opens the island is at their shelter,** and the title looks into it.
    @Test func theIslandOpensAtIt() throws {
        let site = try done(), engine = makeEngine(site.isle.terrain, camp: site.camp, opening: .title, isDressed: true), isle = try Isle(engine, site.isle.terrain, site.isle.forage)
        #expect(try home(engine) == id(site))
        try isAtIt(site, isle)
        isShown(site, engine)
        // And from there it goes on to where they are.
        engine.write { ($0.framing, $0.glide) = (.follow, 0) }
        isle.wait(0.5) { false }
        try isAtIt(site, isle)
        #expect(engine.cinema.isPlaying && engine.clock.timeOfDay(at: Date()) < 0.01)
    }

    /// One that has no roof yet is no home, neither then nor when they pass out.
    @Test func oneThatIsNotDoneIsNoHome() async throws {
        let heard = Heard(), site = try site(built: 4, heard: heard), again = try again(site)
        #expect(home(again.engine) == nil && isAtTheLanding(again))
        site.passOut()
        await landed()
        #expect(site.engine.driver.state.isDead && !heard.last.isHomeAShelter)
        site.engine.ask(.wake)
        site.isle.wait(0.3) { false }
        #expect(isAtTheLanding(site.isle) && site.engine.player.person?.isBusy == false)
    }

    /// **They pass out somewhere on the island and wake up in front of their shelter,** at dawn and like after any other night: on one knee, with their back
    /// to it, and seen from the side.
    @Test func whoPassesOutWakesUpAtIt() async throws {
        let heard = Heard(), site = try done(heard: heard), engine = site.engine, isle = site.isle
        engine.player.place(x: isle.terrain.landing.x + 3, z: isle.terrain.landing.z, facing: 1, on: isle.terrain)
        isle.wait(0.5) { false }
        site.passOut()
        await landed()
        #expect(engine.driver.state.isDead && heard.last.isHomeAShelter)
        engine.ask(.wake)
        isle.frame()
        #expect(simd_distance(site.bare.own(isle.place), SIMD2(0, Shelter.front)) < 0.5 && engine.player.facing == site.place.yaw, "at \(site.bare.own(isle.place))")
        #expect(engine.player.person?.isBusy == true && !engine.driver.state.isDead && engine.clock.timeOfDay(at: isle.today) < 0.01)
        let front = engine.camera.simdWorldFront, out = SIMD2(sin(site.place.yaw), cos(site.place.yaw))
        #expect(abs(simd_dot(simd_normalize(SIMD2(Double(front.x), Double(front.z))), out)) < 0.6, "not seen from the side")
        // They are still down there when the lids come up for the second time, and get up then. And they can go on from there.
        let after = try #require(isle.wait(6) { engine.player.person?.isBusy == false }, "they do not get up")
        #expect((2.7...4).contains(after), "up after \(after) s")
        site.look(site.place.yaw)
        engine.write { $0.input = SIMD2(0, 1) }
        isle.wait(1.5) { false }
        #expect(site.bare.own(isle.place).y > 2)
        await landed()
        #expect(!heard.last.isAsleep && heard.last.wokenBy == nil)
    }

    /// What lies in front of it: nothing that is near it, a log so close that there is no room for them, or three of them all round where they would come out.
    enum InFront: CaseIterable {
        case nothing, log, fence
        var logs: [SIMD3<Double>] {
            switch self {
            case .nothing: return [SIMD3(0, 3, .pi / 2)]
            case .log: return [SIMD3(0, 0.78, .pi / 2)]
            case .fence: return [SIMD3(0, 1.05, .pi / 2), SIMD3(-1.25, 0.6, 0), SIMD3(1.25, 0.6, 0)]
            }
        }
    }

    /// Wherever one looked before that, they come out in front of it. If they cannot, they wake up beside it, as at a fire, and never with no way out.
    @Test(arguments: InFront.allCases, [0.6, 2.2, 3.7, 5.3]) func whoWakesUpAtItCanGoOnFromThere(lies: InFront, heading: Double) throws {
        let logs = lies.logs, site = try done(lying: logs.count, lies: { logs[$0] }), engine = site.engine, isle = site.isle
        site.passOut()
        engine.write { $0.heading = heading }
        engine.ask(.wake)
        isle.frame()
        try #require(isle.wait(6) { engine.player.person?.isBusy == false } != nil, "they do not get up")
        let place = isle.place, own = site.bare.own(place)
        #expect(engine.obstacles.isClear(x: place.x, z: place.y, radius: Obstacles.body - 0.02), "there is no room for them at \(own)")
        try isAtIt(site, isle)
        #expect((simd_distance(own, SIMD2(0, Shelter.front)) < 0.5) == (lies == .nothing), "they are at \(own)")
    }

    /// **Of two, it is the one that they slept in last,** from when they come back to the title, and for whoever opens the island next.
    @Test func itIsWhereTheySleptLast() throws {
        let first = try done(), one = try id(first), two = try another(first), isle = try again(first), site = Site(isle: isle, camp: first.camp, place: first.place, names: first.names)
        try #require(site.shelters.all.filter(\.isDone).count == 2)
        #expect(home(site.engine) == two, "it is the one that was built last")
        isle.keepTime()
        try site.turn(to: SessionClock.duskFraction + 0.001)
        site.engine.ask(.sleep(one))
        try #require(isle.wait(12) { site.engine.player.isAsleep } != nil, "they are not asleep")
        #expect(home(try again(site).engine) == one)
        try #require(isle.wait(25) { site.engine.night == nil } != nil)
        leave(site)
        #expect(home(site.engine) == one)
        try isAtIt(site, isle)
        isShown(site, site.engine)
        comeBack(site)
        try isAtIt(site, isle)
    }

    /// And it is the one that they built at last, for whoever stays on the island as well.
    @Test func itIsWhereTheyBuiltLast() throws {
        let first = try done(), one = try id(first), two = try another(first), isle = try again(first), site = Site(isle: isle, camp: first.camp, place: first.place, names: first.names)
        #expect(home(site.engine) == two)
        isle.keepTime()
        try site.turn(to: 0.1)
        site.engine.ask(.takeLog(one))
        try #require(isle.wait(10) { site.engine.player.shouldered != nil } != nil, "it is not on their shoulder")
        site.engine.ask(.placeLog(one))
        try #require(isle.wait(12) { !site.engine.player.isHauling } != nil, "it is not in there again")
        leave(site)
        #expect(home(site.engine) == one)
        let next = try again(site).engine
        #expect(home(next) == one)
    }

    /// Without its last log it is not done any more, and their fire is home again. With that log back in it, so is this, and whoever passes out then is told
    /// where they will wake up.
    @Test func itIsHomeForAsLongAsItIsDone() async throws {
        let heard = Heard(), site = try done(heard: heard), engine = site.engine, whole = try id(site)
        try site.stand(at: 0, 1.9)
        try site.take()
        try site.walk(to: 0, 3)
        engine.ask(.putDown)
        try #require(site.isle.wait(8) { !engine.player.isHauling } != nil)
        leave(site)
        #expect(home(engine) == nil && isAtTheLanding(site.isle))
        #expect(home(try again(site).engine) == nil)

        comeBack(site)
        try site.stand(at: 0, 4.4)
        try site.lift(try #require(site.names.firstIndex { site.logs[$0] != nil }))
        try site.walk(to: 0, 1.9)
        engine.ask(.placeLog(whole))
        try #require(site.isle.wait(12) { !engine.player.isHauling } != nil)
        site.passOut()
        await landed()
        #expect(home(engine) == whole && heard.last.isHomeAShelter)
        engine.ask(.wake)
        site.isle.frame()
        try isAtIt(site, site.isle)
    }

    /// A shelter is there from the first picture on, however far from their fire it is: it could be home.
    @Test func oneFarAwayIsThereAtOnce() throws {
        let terrain = try island(), camp = try camp(), points = forage(on: terrain), things = IslandThings.load(terrain.definition, from: .module), trees = FellingRules.trees(among: things, besides: points)
        let landing = SIMD2(terrain.landing.x, terrain.landing.z)
        // Out of the way of whoever lives at the landing, and with a way to anywhere.
        let far = try #require(trees.map { SIMD2($0.thing.x + 3, $0.thing.z) }.first { simd_distance($0, landing) > 150 && LocomotionRules.leadsAnywhere(fromX: $0.x, z: $0.y, on: terrain, trying: 0.5) })
        let near = trees.filter { simd_distance(SIMD2($0.thing.x, $0.thing.z), far) < 60 }
        let id = try build(out: near, at: Shelter.Place(x: far.x, z: far.y, yaw: 0), in: camp)
        let engine = makeEngine(terrain, camp: camp, isDressed: true), shelter = try #require(engine.woodcutting?.nodes.shelters.all.first)
        #expect(shelter.isDone && home(engine) == id && simd_distance(SIMD2(engine.player.worldX, engine.player.worldZ), far) < 4)
    }

    // MARK: -

    /// Another one that is done, some way off, out of trees that nobody has cut down yet. It was built after the first.
    private func another(_ site: Site) throws -> UUID {
        let terrain = site.isle.terrain, things = IslandThings.load(terrain.definition, from: .module), used = Set(site.names.map(\.tree)), at = site.bare.spot(0, 14)
        let trees = FellingRules.trees(among: things, besides: site.isle.forage).filter { !used.contains($0.name) && simd_distance(SIMD2($0.thing.x, $0.thing.z), at) < 60 }
        return try build(out: trees, at: Shelter.Place(x: at.x, z: at.y, yaw: 0), in: site.camp)
    }
    /// One out of more logs than any takes.
    private func build(out trees: [Tree], at place: Shelter.Place, in camp: Camp) throws -> UUID {
        var id: UUID?, n = 0
        for tree in trees.prefix(7) {
            let logs = (0..<2).map { (i: Int) -> FelledTree.Log in FelledTree.Log(x: tree.thing.x, z: tree.thing.z + 2.4 + Double(i), yaw: .pi / 2) }
            try camp.store.fell(FelledTree(tree: tree.name, mark: SIMD2(tree.thing.x, tree.thing.z + 1), way: 0, logs: logs), worldID: camp.worldID, now: Date())
            for i in 0..<2 {
                let log = BuiltShelter.Log(name: LogName(tree: tree.name, n: i), isThinUp: n % 2 == 0)
                if let id { try camp.store.build(log, into: id, worldID: camp.worldID, now: Date()) } else { id = try camp.store.begin(place, with: log, worldID: camp.worldID, now: Date()) }
                n += 1
            }
        }
        return try #require(id)
    }
}
