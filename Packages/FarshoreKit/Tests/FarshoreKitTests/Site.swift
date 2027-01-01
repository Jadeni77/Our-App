import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// Somebody in the open, in front of a shelter that was begun there on another day, with some more logs lying behind them.
struct Site {
    let isle: Isle, camp: Camp, place: Shelter.Place
    /// All of those logs: the ones that are in it, and then the ones that lie there.
    let names: [LogName]
    @MainActor var engine: IslandEngine { isle.engine }
    @MainActor var shelters: Shelters { engine.woodcutting!.nodes.shelters }
    @MainActor var logs: Logs { engine.woodcutting!.nodes.logs }
    @MainActor var counts: [Int] { shelters.all.map(\.logs.count) }
    /// Where it is, without any logs.
    var bare: Shelter { Shelter(id: UUID(), place: place, logs: []) }

    /// All that there are, and where a log lies, as whoever opens the island next will find them.
    func written() throws -> [BuiltShelter] { try WorldStore(context: ModelContext(camp.container)).shelters(among: names.map(\.tree), worldID: camp.worldID) }
    func lies(_ name: LogName) throws -> FelledTree.Log? {
        let logs = try #require(try WorldStore(context: ModelContext(camp.container)).felled(among: [name.tree], worldID: camp.worldID).first).logs
        return logs.indices.contains(name.n) ? logs[name.n] : nil
    }

    /// That one is on their shoulder.
    @MainActor func lift(_ n: Int) throws {
        let log = try #require(logs[names[n]])
        try isle.stand(1.0, from: log.lying.middle, close: log.lying.thick + Obstacles.body + 0.1)
        engine.ask(.lift(names[n]))
        try #require(isle.wait(8) { engine.player.shouldered != nil } != nil, "it is not on their shoulder")
    }
    /// They go there, in its own space, and look at it then.
    @MainActor func walk(to x: Double, _ z: Double) throws {
        for (spot, near) in [(bare.spot(x, z), 0.15), (bare.spot(x, 0), z - 0.2)] {
            try #require(isle.wait(20) {
                let way = spot - isle.place
                look(atan2(way.x, way.y))
                engine.write { $0.input = SIMD2(0, 1) }
                return simd_length(way) < near
            } != nil, "they never get there")
            engine.write { $0.input = .zero }
        }
        for _ in 0..<20 { isle.frame() }
    }
    /// The last log of it is on their shoulder.
    @MainActor func take() throws {
        engine.ask(.takeLog(try #require(shelters.all.first).id))
        try #require(isle.wait(10) { engine.player.shouldered != nil } != nil, "it is not on their shoulder")
    }
    /// It is that hour of a day that has only begun, and they are where they were before.
    @MainActor func turn(to hour: Double) throws {
        engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
        try stand(at: 0, 1.9)
    }
    /// They are there, in its own space, and look at it.
    @MainActor func stand(at x: Double, _ z: Double) throws {
        let at = bare.spot(x, z), way = bare.spot(0, 0) - at, facing = atan2(way.x, way.y)
        engine.player.place(x: at.x, z: at.y, facing: facing, on: isle.terrain)
        look(facing)
        for _ in 0..<20 { isle.frame() }
    }
    /// The view goes that way from now on, wherever it has turned by itself.
    @MainActor func look(_ way: Double) {
        let finger = way - engine.vantage.turned
        engine.write { $0.heading = finger }
    }
    /// How many logs it takes until one of those that stand at the edge of that meadow is done. It is found out once.
    @MainActor static var whole = 8

    @MainActor func passOut() {
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        isle.wait(3) { false }
    }
}

extension DrivesAnIsland {
    /// - Parameters:
    ///   - built: how many logs are in it already.
    ///   - lying: how many there are besides.
    ///   - lies: where each of those lies, in its own space, and how much it is turned there.
    ///   - fire: where another fire is, in its own space.
    ///   - spot: where it is. Otherwise it is out in the open.
    func site(built: Int, lying: Int = 1, lies: (Int) -> SIMD3<Double> = { SIMD3(0, 3 + 0.8 * Double($0), .pi / 2) }, fire: SIMD2<Double>? = nil, at spot: ((Terrain, [ForagePoint]) throws -> SIMD2<Double>)? = nil, with stock: Stock = .none, tools: Set<Tool> = [.axe, .spear], sound: Loudspeaker? = nil, heard: Heard? = nil) throws -> Site {
        let terrain = try island(), camp = try camp(with: stock, tools: tools), things = IslandThings.load(terrain.definition, from: .module), points = forage(on: terrain)
        let open = try spot?(terrain, points) ?? clearing(on: terrain, things, points), place = Shelter.Place(x: open.x, z: open.y, yaw: 0.6), bare = Shelter(id: UUID(), place: place, logs: [])
        try camp.store.place(kind: .campfire, x: terrain.landing.x, z: terrain.landing.z, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -100))
        if let fire { let at = bare.spot(fire.x, fire.y); try camp.store.place(kind: .campfire, x: at.x, z: at.y, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -50)) }
        // Trees that can be seen from home, so that nobody has to wait for them.
        let trees = FellingRules.trees(among: things, besides: points).filter { hypot($0.thing.x - terrain.landing.x, $0.thing.z - terrain.landing.z) < 50 && hypot($0.thing.x - open.x, $0.thing.z - open.y) > 9 }
        var names: [LogName] = []
        for tree in trees.sorted(by: { $0.thing.scale < $1.thing.scale }).prefix((built + lying + 1) / 2) {
            let logs = (0..<2).map { n -> FelledTree.Log in
                let next = names.count + n - built
                guard (0..<lying).contains(next) else { return .init(x: tree.thing.x, z: tree.thing.z + 2.4 + Double(n), yaw: .pi / 2) }
                let there = lies(next), at = bare.spot(there.x, there.y)
                return .init(x: at.x, z: at.y, yaw: place.yaw + there.z)
            }
            try camp.store.fell(FelledTree(tree: tree.name, mark: SIMD2(tree.thing.x, tree.thing.z + 1), way: 0, logs: logs), worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
            names += (0..<2).map { LogName(tree: tree.name, n: $0) }
        }
        var id: UUID?
        for n in 0..<built {
            let log = BuiltShelter.Log(name: names[n], isThinUp: n % 2 == 0), now = Date(timeIntervalSinceNow: -40 + Double(n))
            if let id { try camp.store.build(log, into: id, worldID: camp.worldID, now: now) } else { id = try camp.store.begin(place, with: log, worldID: camp.worldID, now: now) }
        }
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard), terrain, points), at = bare.spot(0, 1.9)
        isle.engine.player.place(x: at.x, z: at.y, facing: place.yaw + .pi, on: terrain)
        isle.engine.write { $0.heading = place.yaw + .pi }
        for _ in 0..<20 { isle.frame() }
        return Site(isle: isle, camp: camp, place: place, names: names)
    }
    func again(_ site: Site) throws -> Isle { try Isle(makeEngine(site.isle.terrain, camp: site.camp, isDressed: true), site.isle.terrain, site.isle.forage) }
    /// The same with one that is done, of as many logs as that takes. It is evening, with nothing else to be done but to sleep in it.
    func done(lying: Int = 0, lies: (Int) -> SIMD3<Double> = { SIMD3(0, 3 + 0.8 * Double($0), .pi / 2) }, fire: SIMD2<Double>? = nil, at spot: ((Terrain, [ForagePoint]) throws -> SIMD2<Double>)? = nil, hour: Double = SessionClock.duskFraction + 0.001, with stock: Stock = .none, tools: Set<Tool> = [.axe, .spear], sound: Loudspeaker? = nil, heard: Heard? = nil) throws -> Site {
        for built in Site.whole..<12 {
            let site = try site(built: built, lying: lying, lies: lies, fire: fire, at: spot, with: stock, tools: tools, sound: sound, heard: heard)
            guard site.shelters.all.first?.isDone == true else { continue }
            Site.whole = built
            site.isle.keepTime()
            site.isle.frame()
            try site.turn(to: hour)
            return site
        }
        throw Nowhere()
    }
}
