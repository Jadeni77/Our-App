import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// Somebody on the island, and the same island on the phone of somebody else.
@MainActor private final class Two {
    let isle: Isle, camp: Camp, other: Phone
    var engine: IslandEngine { isle.engine }
    var wood: Woodcutting { engine.woodcutting! }
    var logs: Logs { wood.nodes.logs }
    var shelters: Shelters { wood.nodes.shelters }
    var player: PlayerNode { engine.player }
    var world: UUID { camp.worldID }
    /// How the ground is now, for everybody here.
    var ground: Terrain { engine.heap.terrain }

    init(_ isle: Isle, _ camp: Camp) throws {
        (self.isle, self.camp, other) = (isle, camp, try Phone(world: camp.worldID))
        try tell(other)
    }

    /// What is written down here, for whoever opens the island now.
    var here: WorldStore { WorldStore(context: ModelContext(camp.container)) }
    /// They hear of everything that there is here.
    func tell(_ phone: Phone) throws { try phone.store.take(in: here.shared(worldID: world)) }
    /// Everything that they have done has got here.
    func hear(from phone: Phone? = nil) throws { try engine.hear(try (phone ?? other).again().shared(worldID: world)) }
    /// And is to be seen.
    func settle() throws {
        for _ in 0..<4_000 {
            isle.frame()
            guard engine.isBehind else { return isle.frame() }
            // Somebody else is working it out, and pictures are quick here.
            usleep(2_000)
        }
        throw Nowhere()
    }
    func listen() throws {
        try hear()
        try settle()
    }
    /// So many seconds go by, and whoever works something out in the meantime has the time for it.
    func wait(_ seconds: Double) {
        for _ in 0..<Int(seconds * 30) {
            isle.frame()
            usleep(2_000)
        }
    }

    func isOpen(_ spot: SIMD2<Double>) -> Bool { engine.obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.02) }
    func stand(at spot: SIMD2<Double>, facing: Double = 0) {
        player.place(x: spot.x, z: spot.y, facing: facing, on: ground)
        let finger = facing - engine.vantage.turned
        engine.write { ($0.heading, $0.input) = (finger, .zero) }
        for _ in 0..<10 { isle.frame() }
    }
    func fire(at spot: SIMD2<Double>) throws -> UUID { try other.store.place(kind: .campfire, x: spot.x, z: spot.y, worldID: world, now: Date()).id }
    func putOut(_ fire: UUID) throws { try other.store.remove(try #require(other.store.livePlacements(worldID: world).first { $0.id == fire }), now: Date()) }
    func fell(_ tree: Tree, now: Date = Date()) throws -> FelledTree {
        let at = SIMD2(tree.thing.x, tree.thing.z), felled = FelledTree(tree: tree.name, mark: at + SIMD2(1, 0), way: 0, logs: [.init(x: at.x, z: at.y + 2.4, yaw: 0), .init(x: at.x + 0.2, z: at.y + 5.2, yaw: 0.1)])
        try other.store.fell(felled, worldID: world, now: now)
        return felled
    }
}

/// What somebody else does on the same island, on a phone of their own, and when there is something of it to be seen here.
///
/// What is written down of it is in `SharingStoreTests`, and how it gets from one phone to the other in `ExchangeTests`. Here it has got here, and the island is open.
@MainActor @Suite(.fewAtATime) struct IslandNewsTests: DrivesAnIsland {
    private func two(_ before: (Camp, Terrain, [Tree]) throws -> Void = { _, _, _ in }, opening framing: Cinema.Framing = .follow) throws -> Two {
        let terrain = try island(), camp = try camp(), points = forage(on: terrain)
        try before(camp, terrain, trees(on: terrain, points))
        return try Two(Isle(makeEngine(terrain, camp: camp, opening: framing, isDressed: true), terrain, points), camp)
    }
    /// The slim ones that are not far from home, each of them with room round it.
    private func trees(on terrain: Terrain, _ points: [ForagePoint]) -> [Tree] {
        let all = FellingRules.trees(among: IslandThings.load(terrain.definition, from: .module), besides: points)
        return all.filter { tree in
            let away = hypot(tree.thing.x - terrain.landing.x, tree.thing.z - terrain.landing.z)
            return away > 12 && away < 60 && !all.contains { $0 != tree && hypot($0.thing.x - tree.thing.x, $0.thing.z - tree.thing.z) < 4 }
        }
    }
    private func trees(_ two: Two) -> [Tree] { trees(on: two.isle.terrain, two.isle.forage) }
    private func open(_ two: Two) throws -> SIMD2<Double> { try clearing(on: two.isle.terrain, IslandThings.load(two.isle.terrain.definition, from: .module), two.isle.forage) }
    private func again(_ two: Two) throws -> Isle {
        let isle = try Isle(makeEngine(two.isle.terrain, camp: two.camp, isDressed: true), two.isle.terrain, two.isle.forage)
        // What is far away comes a little later.
        for _ in 0..<2_000 where isle.engine.woodcutting?.isAtRest == false {
            isle.frame()
            usleep(2_000)
        }
        return isle
    }

    // MARK: - As if it had only been opened now

    /// What is not the same on an island and on the same one that has only been opened now.
    private func differences(_ two: Two, _ anew: Isle) throws -> [String] {
        let here = two.engine, there = anew.engine, wood = two.wood, other = try #require(there.woodcutting)
        var found: [String] = []
        func compare<What: Equatable>(_ name: String, _ a: What, _ b: What) { if a != b { found.append("\(name): \(String(describing: a).prefix(200)) and not \(String(describing: b).prefix(200))") } }
        compare("the fires", here.fires, there.fires)
        for fire in try two.camp.rows() where fire.kind == .campfire {
            compare("the fire at \(fire.x)", here.placementNodes.isPresent(id: fire.id), there.placementNodes.isPresent(id: fire.id))
            compare("the heat at \(fire.x)", here.driver.hearths.contains { $0.fire.id == fire.id }, there.driver.hearths.contains { $0.fire.id == fire.id })
        }
        compare("how many square metres of the ground are other ones", here.heap.terrain.earth.changed(from: there.heap.terrain.earth).count, 0)
        func inOrder(_ crops: [Crop]) -> [Crop] { crops.sorted { ($0.cell.x, $0.cell.z) < ($1.cell.x, $1.cell.z) } }
        compare("what is planted", inOrder(here.crops), inOrder(there.crops))
        for crop in there.crops { compare("the leaves at \(crop.cell)", here.forageNodes.isHidden(id: CropRules.name(of: crop.cell)), there.forageNodes.isHidden(id: CropRules.name(of: crop.cell))) }
        compare("what nobody gets at", here.driver.covered, there.driver.covered)
        compare("the racks", here.racks.sorted { $0.id.uuidString < $1.id.uuidString }, there.racks.sorted { $0.id.uuidString < $1.id.uuidString })
        compare("the traps", here.traps.sorted { $0.id.uuidString < $1.id.uuidString }, there.traps.sorted { $0.id.uuidString < $1.id.uuidString })
        /// Where each part of them is, to a centimetre, and how much there is to it.
        func parts(_ node: SCNNode) -> [String] {
            guard !node.isHidden else { return [] }
            let at = (node.simdWorldPosition * 100).rounded(.toNearestOrEven)
            return (node.geometry.map { ["\(at.x), \(at.y), \(at.z): \($0.sources(for: .vertex).first?.vectorCount ?? 0)"] } ?? []) + node.childNodes.flatMap(parts)
        }
        compare("what there is to be seen of them", parts(here.shelves).sorted(), parts(there.shelves).sorted())

        let standing = Set(other.trees.map(\.name)), gone = trees(two).filter { !standing.contains($0.name) }
        compare("the trees that stand", Set(wood.trees.map(\.name)), standing)
        /// How big something is. Where the notch was is a part of that.
        func size(_ shape: SCNGeometry) -> SIMD3<Float> { shape.sources(for: .vertex).first!.places.reduce(SIMD3(0, 0, 0)) { $0 + abs($1) } }
        func stumps(_ wood: Woodcutting, _ tree: Tree) -> [SIMD3<Float>] {
            wood.nodes.childNodes.filter { $0.geometry != nil && hypot(Double($0.simdPosition.x) - tree.thing.x, Double($0.simdPosition.z) - tree.thing.z) < 0.01 }.map { size($0.geometry!) }
        }
        for tree in gone {
            let at = SIMD2(tree.thing.x, tree.thing.z)
            compare("the stump of \(tree.name)", stumps(wood, tree), stumps(other, tree))
            compare("how many stumps \(tree.name) has", stumps(wood, tree).count, 1)
            compare("how many of them are in the way", here.obstacles.near(at, within: 0.1).filter { $0.x == at.x && $0.z == at.y }.count, 1)
        }
        for tree in wood.trees where trees(two).contains(tree) { compare("a stump of \(tree.name), which stands", stumps(wood, tree).count, 0) }
        func byName(_ logs: [LyingLog]) -> [LogName: LyingLog] { Dictionary(uniqueKeysWithValues: logs.map { ($0.name, $0) }) }
        compare("the logs that lie there", byName(two.logs.lying), byName(other.nodes.logs.lying))
        compare("how many of them are to be seen", two.logs.childNodes.count, other.nodes.logs.childNodes.count)
        compare("the shelters", two.shelters.all, other.nodes.shelters.all)
        compare("what they are made of", two.shelters.logs.map(\.name), other.nodes.shelters.logs.map(\.name))
        compare("how much of that is to be seen", two.shelters.childNodes.count, other.nodes.shelters.childNodes.count)
        /// Which side of a log is up is not written down, and it is a little bent.
        func isThere(_ a: simd_float4x4, _ b: simd_float4x4, within off: Float) -> Bool { simd_distance(a.columns.3, b.columns.3) < off && simd_dot(simd_normalize(a.columns.0), simd_normalize(b.columns.0)) > 0.998 }
        for log in two.logs.lying { if let a = two.logs[log.name], let b = other.nodes.logs[log.name], !isThere(a.lie, b.lie, within: 0.08) { found.append("\(log.name) lies otherwise: \(a.lie.columns.3), \(b.lie.columns.3)") } }
        for (a, b) in zip(two.shelters.logs, other.nodes.shelters.logs) where !isThere(a.lie, b.lie, within: 0.002) { found.append("\(a.name) is in its shelter otherwise") }
        for log in two.logs.lying { if let a = two.logs[log.name], let b = other.nodes.logs[log.name] { compare("the shape of \(log.name)", size(a.shape), size(b.shape)) } }
        for (a, b) in zip(two.shelters.logs, other.nodes.shelters.logs) { compare("the shape of \(a.name), which is in a shelter", size(a.shape), size(b.shape)) }

        /// Where somebody cannot walk in one of them and has room to spare in the other.
        func walls(_ spot: SIMD2<Double>) -> Int {
            (-10...10).reduce(0) { sum, i in
                sum + (-10...10).filter { j in
                    let x = spot.x + 0.2 * Double(i), z = spot.y + 0.2 * Double(j)
                    func isOther(_ a: Obstacles, _ b: Obstacles) -> Bool { a.isClear(x: x, z: z, radius: 0.12) && !b.isClear(x: x, z: z, radius: 0.02) }
                    return isOther(here.obstacles, there.obstacles) || isOther(there.obstacles, here.obstacles)
                }.count
            }
        }
        var spots = gone.map { ("the stump of \($0.name)", SIMD2($0.thing.x, $0.thing.z)) } + there.fires.map { ("the fire", SIMD2($0.x, $0.z)) }
        spots += other.nodes.logs.lying.map { ("\($0.name)", $0.middle) } + other.nodes.shelters.all.map { ("a shelter", $0.spot(0, -0.6)) }
        spots += there.racks.map { ("a rack", $0.spot(0, 0)) } + there.traps.map { ("a trap", $0.middle) }
        for (name, spot) in spots { compare("how much of the way is not free or is at \(name)", walls(spot), 0) }
        return found
    }

    /// **Whatever two others do while they do not hear of each other, the island comes to be as if it had only been opened now.**
    @Test(arguments: [3, 11]) func itIsAsIfItHadOnlyBeenOpenedNow(seed: Int) throws {
        let two = try two(), third = try Phone(world: two.world), all = trees(two), middle = try open(two), landing = two.isle.terrain.landing
        try two.tell(third)
        var chance = Chance(seed: seed), clock = Date(timeIntervalSinceNow: -7_200), done: Set<String> = []
        let cell = two.isle.terrain.cell(atX: middle.x, z: middle.y)
        let reach = Phone.Reach(trees: all.shuffled(using: &chance).prefix(5).map { ($0.name, SIMD2($0.thing.x, $0.thing.z)) }, middle: middle, far: 9, cells: [cell, CellIndex(x: cell.x + 1, z: cell.z), CellIndex(x: cell.x, z: cell.z + 2)])
        // Not where all of that comes to be.
        two.stand(at: SIMD2(landing.x + 2, landing.z))
        try two.other.begin(at: clock, within: reach)
        try third.store.take(in: two.other.store.shared(worldID: two.world))
        for round in 1...4 {
            for _ in 0..<12 {
                clock += Double.random(in: 1...20, using: &chance)
                done.insert(try [two.other, third].randomElement(using: &chance)!.doSomething(at: clock, within: reach, &chance))
            }
            for phone in [two.other, third] { try two.hear(from: phone) }
            // Sometimes they do hear of each other.
            if round == 2 { for phone in [two.other, third] { try two.tell(phone) } }
            try two.settle()
            // Whoever opens an island where nothing burns lights a fire.
            if two.engine.fires.isEmpty {
                try two.tell(third)
                try third.store.lightTheFirstFire(at: SIMD2(landing.x, landing.z), worldID: two.world, now: clock)
                try two.hear(from: third)
                try two.settle()
            }
            two.wait(1)
            let off = try autoreleasepool { try differences(two, again(two)) }
            #expect(off.isEmpty, "\(seed), the \(round). time: \(off.count), \(off.prefix(5))")
        }
        #expect(done.count > 8, "they have hardly done anything: \(done)")
    }

    // MARK: - One thing at a time

    /// **A fire that they have lit burns here as well,** and one that they have put out does not.
    @Test func theirFiresAreFiresHere() throws {
        let two = try two(), spot = try open(two), fire = try two.fire(at: spot)
        try two.listen()
        #expect(two.engine.fires.contains { $0.id == fire } && two.engine.placementNodes.isPresent(id: fire) && !two.isOpen(spot))
        #expect(two.engine.driver.hearths.contains { $0.fire.id == fire && !$0.isOut }, "there is no warmth in it")
        try two.putOut(fire)
        try two.listen()
        #expect(!two.engine.fires.contains { $0.id == fire } && !two.engine.placementNodes.isPresent(id: fire) && two.isOpen(spot))
        #expect(!two.engine.driver.hearths.contains { $0.fire.id == fire })
    }

    /// **A tree that they have cut down lies here,** and its logs can be carried off. It does not matter how far somebody here had got with it.
    @Test(arguments: [false, true]) func theirTreesAreDownHere(isBegun: Bool) throws {
        let two = try two(), tree = try #require(trees(two).first), foot = SIMD2(tree.thing.x, tree.thing.z)
        if isBegun {
            try two.isle.stand(1.5, from: foot, close: tree.thing.girth + Obstacles.body + 0.05)
            two.engine.ask(.cutDown(tree.name))
            try #require(two.isle.wait(12) { two.engine.strokes == 2 } != nil)
            two.engine.ask(.stop)
            try #require(two.isle.wait(6) { two.player.errands.isEmpty } != nil)
        }
        let felled = try two.fell(tree), log = LogName(tree: tree.name, n: 0), lies = try #require(felled.logs[0])
        try two.listen()
        #expect(!two.wood.trees.contains(tree) && two.logs.lying.contains { $0.name == log && $0.place == lies })
        #expect(!two.isOpen(foot) && !two.isOpen(SIMD2(lies.x, lies.z)))
        // It is no tree any more, for nobody.
        two.engine.ask(.cutDown(tree.name))
        two.wait(0.2)
        #expect(two.player.errands.isEmpty)
        let it = try #require(two.logs[log]).lying
        try two.isle.stand(1.0, from: it.middle, close: it.thick + Obstacles.body + 0.1)
        two.engine.ask(.lift(log))
        #expect(two.isle.wait(8) { two.player.carried == log } != nil, "they cannot lift it")
    }

    /// **Of two who have cut down the same tree one was first,** and it lies as that one has left it. A log that somebody has carried off since stays where that is.
    @Test func aTreeFallsOnce() throws {
        let two = try two({ camp, terrain, trees in
            let tree = trees[0], at = SIMD2(tree.thing.x, tree.thing.z)
            try camp.store.fell(FelledTree(tree: tree.name, mark: at + SIMD2(0, 1), way: 2, logs: [.init(x: at.x + 2.4, z: at.y, yaw: 2), .init(x: at.x + 5, z: at.y, yaw: 2)]), worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
        }), tree = trees(two)[0], third = try Phone(world: two.world), at = SIMD2(tree.thing.x, tree.thing.z)
        let felled = FelledTree(tree: tree.name, mark: at + SIMD2(1, 0), way: 0, logs: [.init(x: at.x, z: at.y + 2.4, yaw: 0), .init(x: at.x, z: at.y + 5, yaw: 0)]), away = FelledTree.Log(x: at.x - 3, z: at.y, yaw: 1)
        try third.store.fell(felled, worldID: two.world, now: Date(timeIntervalSinceNow: -90))
        try third.store.move(LogName(tree: tree.name, n: 1), to: away, worldID: two.world, now: Date(timeIntervalSinceNow: -30))
        #expect(two.logs.lying.count == 2 && two.logs.lying[0].place.yaw == 2)
        try two.hear(from: third)
        try two.settle()
        #expect(two.logs.lying.first { $0.name.n == 0 }?.place == felled.logs[0] && two.logs.lying.first { $0.name.n == 1 }?.place == away)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **What they carry off, burn or build with is here where it is there.** And a shelter that is done is one to sleep in.
    @Test func theirLogsGoWhereTheyTakeThem() throws {
        let site = try site(built: Site.whole - 1, lying: 3), two = try Two(site.isle, site.camp), id = try #require(two.shelters.all.first).id, names = site.names
        let spot = site.bare.spot(4.5, 2), place = FelledTree.Log(x: spot.x, z: spot.y, yaw: 1), whole = two.shelters.logs.count + 1, many = two.logs.lying.count
        try two.other.store.move(names[whole], to: place, worldID: two.world, now: Date())
        try two.other.store.burn(names[whole + 1], worldID: two.world, now: Date())
        try two.other.store.build(.init(name: names[whole - 1], isThinUp: true), into: id, worldID: two.world, now: Date())
        try two.listen()
        #expect(two.logs[names[whole]]?.place == place && !two.isOpen(spot))
        #expect(two.logs[names[whole + 1]] == nil && two.logs.lying.count == many - 2)
        #expect(two.shelters.logs.map(\.name) == Array(names.prefix(whole)))
        // And they take it apart again, from the last one on.
        for n in (2..<whole).reversed() { try two.other.store.move(names[n], to: FelledTree.Log(x: spot.x, z: spot.y + Double(n), yaw: 1), worldID: two.world, now: Date()) }
        try two.listen()
        #expect(two.shelters.logs.map(\.name) == Array(names.prefix(2)) && two.logs.lying.count == many - 2 + whole - 2)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **Where they have dug it is deep here,** and what they have planted grows until it is pulled up.
    @Test func theirHolesAndTheirPlantsAreHere() throws {
        let two = try two(), spot = try open(two), cell = two.isle.terrain.cell(atX: spot.x, z: spot.y), next = CellIndex(x: cell.x + 2, z: cell.z), was = two.ground.height(atX: spot.x, z: spot.y)
        two.stand(at: spot)
        try two.other.store.dig(two.other.hole(0.5, at: cell), at: [cell], worldID: two.world, now: Date())
        let crop = try two.other.store.plant(Crop(next, plantedAt: Date()), worldID: two.world, now: Date())
        try two.listen()
        #expect(two.ground.height(atX: Double(cell.x) + 0.5, z: Double(cell.z) + 0.5) < was - 0.3 && two.engine.crops == [crop] && two.engine.forageNodes.isHidden(id: CropRules.name(of: next)) == false)
        #expect(abs(Double(two.player.simdPosition.y) - two.ground.height(atX: two.player.worldX, z: two.player.worldZ)) < 0.02, "they do not stand on it")
        try two.other.store.pullUp(crop, for: Stock(root: 1), worldID: two.world, now: Date())
        try two.listen()
        #expect(two.engine.crops.isEmpty && two.engine.forageNodes.isHidden(id: CropRules.name(of: next)) != false)
        #expect(try two.camp.stock().root == 0, "what they have pulled up is in the sack of somebody else")
    }

    /// Two who do not hear of each other can each do what neither would if they knew: one puts a log down, and the other digs there. It lies in that then.
    @Test func aLogLiesOnTheGroundThatThereIs() throws {
        let two = try two({ camp, terrain, trees in
            let spot = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), forage(on: terrain)), at = SIMD2(trees[0].thing.x, trees[0].thing.z)
            try camp.store.fell(FelledTree(tree: trees[0].name, mark: at + SIMD2(0, 1), way: 2, logs: [.init(x: spot.x, z: spot.y, yaw: 0.4)]), worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
        }), spot = try open(two), log = LogName(tree: trees(two)[0].name, n: 0), middle = two.isle.terrain.cell(atX: spot.x, z: spot.y)
        var hole = Earthwork(), cells: Set<CellIndex> = []
        for x in -2...2 { for z in -2...2 { let cell = CellIndex(x: middle.x + x, z: middle.z + z); cells.insert(cell); for i in 0..<16 { hole[4 * cell.x + i % 4, 4 * cell.z + i / 4] = -0.6 } } }
        let was = try #require(two.logs[log]).lie.columns.3.y
        try two.other.store.dig(hole, at: cells, worldID: two.world, now: Date())
        try two.listen()
        let now = try #require(two.logs[log]).lie.columns.3.y
        #expect(abs(was - now - 0.6) < 0.03, "it hangs in the air: \(was - now)")
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// Or one of them builds there, and the other one digs.
    @Test func aShelterStandsOnTheGroundThatThereIs() throws {
        let site = try site(built: 3), two = try Two(site.isle, site.camp), middle = two.isle.terrain.cell(atX: site.place.x, z: site.place.z), was = two.shelters.logs.map(\.lie.columns.3.y)
        var hole = Earthwork(), cells: Set<CellIndex> = []
        for x in -3...3 { for z in -3...3 { let cell = CellIndex(x: middle.x + x, z: middle.z + z); cells.insert(cell); for i in 0..<16 { hole[4 * cell.x + i % 4, 4 * cell.z + i / 4] = -0.4 } } }
        try two.other.store.dig(hole, at: cells, worldID: two.world, now: Date())
        try two.listen()
        for (was, now) in zip(was, two.shelters.logs.map(\.lie.columns.3.y)) { #expect(abs(was - now - 0.4) < 0.1, "it hangs in the air: \(was - now)") }
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **A shelter is of the logs that there are.** If the other one was first with that tree they are as that one has cut them, also those that are in a shelter by now.
    @Test func aShelterIsOfTheLogsThatThereAre() throws {
        let site = try site(built: 3), two = try Two(site.isle, site.camp), third = try Phone(world: two.world)
        for name in Set(site.names.map(\.tree)) {
            let tree = try #require(two.wood.grown[name]), at = SIMD2(tree.thing.x, tree.thing.z), here = try #require(two.here.felled(among: [name], worldID: two.world).first)
            let logs = here.logs.indices.map { FelledTree.Log(x: at.x + 3, z: at.y + Double($0), yaw: 1) }
            try third.store.fell(FelledTree(tree: name, mark: 2 * at - here.mark, way: here.way + .pi, logs: logs), worldID: two.world, now: Date(timeIntervalSinceNow: -1_000_000))
        }
        let was = two.shelters.logs.map(\.name)
        try two.hear(from: third)
        try two.settle()
        #expect(two.shelters.logs.map(\.name) == was)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// An island can come in more than one piece, and a piece can end in the middle of a tree.
    @Test func whatComesInPiecesIsAllThereInTheEnd() throws {
        let two = try two(), tree = trees(two)[0], last = FarshorePlacement.logID(1, of: FarshorePlacement.treeID(tree.name, worldID: two.world))
        _ = try two.fell(tree)
        try two.engine.hear(try two.other.store.shared(worldID: two.world).filter { $0.id != last })
        try two.settle()
        #expect(two.logs.lying.map(\.name.n) == [0])
        try two.listen()
        #expect(Set(two.logs.lying.map(\.name.n)) == [0, 1])
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// How high up they strike depends on where they stand, and on that how many logs there are in a tree: two if it was from uphill, and three from below. **Whoever was
    /// first with it, what somebody has made of the third one stays.** And the others are as long as they are in a tree of three, also if that one has burnt.
    @Test(arguments: [true, false], [true, false]) func noLogIsLostBecauseSomebodyWasFirst(isHere: Bool, isBurnt: Bool) throws {
        let props = try #require(Handy.island), timber = try #require(Timber(props.pack)), now = Date(timeIntervalSinceNow: -600)
        func felled(_ tree: Tree, way: Double, high: Double) -> FelledTree {
            let at = SIMD2(tree.thing.x, tree.thing.z), to = SIMD2(sin(way), cos(way)), mark = at - to * high
            let many = timber.logs(above: Felling.notch(at: mark, in: tree.thing, timber), size: Float(tree.thing.scale))
            return FelledTree(tree: tree.name, mark: mark, way: way, logs: (0..<many).map { n in let spot = at + to * (2.4 + 2 * Double(n)); return .init(x: spot.x, z: spot.y, yaw: way) })
        }
        func two(_ tree: Tree) -> FelledTree { felled(tree, way: 0, high: 1.2) }
        func three(_ tree: Tree) -> FelledTree { felled(tree, way: 2, high: 0.42) }
        func isLikeThat(_ tree: Tree) -> Bool { two(tree).logs.count == 2 && three(tree).logs.count == 3 }
        func first(_ tree: Tree, _ store: WorldStore, _ world: UUID) throws { try store.fell(two(tree), worldID: world, now: now) }
        func second(_ tree: Tree, _ spot: SIMD2<Double>, _ store: WorldStore, _ world: UUID) throws {
            func log(_ n: Int) -> BuiltShelter.Log { .init(name: LogName(tree: tree.name, n: n), isThinUp: n == 2) }
            try store.fell(three(tree), worldID: world, now: now + 60)
            if isBurnt { return try store.burn(log(2).name, worldID: world, now: now + 90) }
            let shelter = try store.begin(.init(x: spot.x, z: spot.y, yaw: 0), with: log(2), worldID: world, now: now + 90)
            try store.build(log(0), into: shelter, worldID: world, now: now + 100)
        }
        let here = try self.two({ camp, terrain, trees in
            let tree = try #require(trees.first(where: isLikeThat)), spot = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), forage(on: terrain))
            if isHere { try first(tree, camp.store, camp.worldID) } else { try second(tree, spot, camp.store, camp.worldID) }
        }), other = try Phone(world: here.world), tree = try #require(trees(here).first(where: isLikeThat))
        if isHere { try second(tree, try open(here), other.store, here.world) } else { try first(tree, other.store, here.world) }
        try here.hear(from: other)
        try here.settle()
        #expect(here.shelters.logs.map(\.name.n) == (isBurnt ? [] : [2, 0]) && Set(here.logs.lying.map(\.name.n)) == (isBurnt ? [0, 1] : [1]))
        let off = try differences(here, again(here))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **Their rack is a rack here as well,** with everything that they have put into it. Whatever is taken out of it here is gone there, and the other way round, and what both
    /// of them do at the same time adds up.
    @Test func theirRackIsForBothOfThem() throws {
        let two = try two(), spot = try open(two), there = two.other, now = Date()
        let rack = try there.store.build(rackAt: Rack.Place(x: spot.x, z: spot.y, yaw: 0), worldID: two.world, now: now)
        try there.store.put(Stock(wood: 1, meat: 5), into: rack, by: there.name, worldID: two.world, now: now)
        two.stand(at: spot + SIMD2(0, 1.4), facing: .pi)
        try two.listen()
        #expect(two.engine.racks.map(\.holds) == [Stock(wood: 1, meat: 5)] && !two.isOpen(spot))

        two.engine.ask(.takeOut(rack, .meat, isAll: true))
        two.isle.frame()
        try there.store.put(Stock(meat: 2), into: rack, by: there.name, worldID: two.world, now: now + 1)
        try two.tell(there)
        #expect(try there.sees().racks.map(\.holds) == [Stock(wood: 1, meat: 2)])
        // They have their hands full of it here. What the other one has brought is there when they are done.
        try two.hear()
        two.wait(0.5)
        #expect(!two.player.errands.isEmpty && two.engine.racks.map(\.holds) == [Stock(wood: 1)], "\(two.engine.racks)")
        try #require(two.isle.wait(15) { two.player.errands.isEmpty } != nil)
        try two.settle()
        #expect(two.engine.racks.map(\.holds) == [Stock(wood: 1, meat: 2)] && two.engine.driver.belongings.carried.meat == 5)

        try there.store.take(Stock(wood: 1, meat: 2), outOf: rack, by: there.name, worldID: two.world, now: now + 2)
        _ = try there.store.takeDown(rack: rack, givingBack: .none, worldID: two.world, now: now + 3)
        try two.listen()
        #expect(two.engine.racks.isEmpty && two.isOpen(spot))
    }

    /// **A trap is there for both of them,** and so is the hare that is in it. If both of them take that before they have heard of each other, both of them have the meat.
    @Test func theirTrapIsForBothOfThem() throws {
        let two = try two(), there = two.other, homes = two.isle.terrain.definition.hares, now = Date(), engine = two.engine
        let place = try #require(TrapRules.place(from: homes[2], facing: 1, on: HaresTests.island, homes: homes, traps: []))
        let id = try there.store.set(trapAt: place, worldID: two.world, now: now - 50), middle = SIMD2(place.x, place.z)
        try two.listen()
        #expect(engine.traps.map(\.id) == [id] && engine.traps.allSatisfy { !$0.isShut } && !two.isOpen(middle))
        // There is a hare in it there, and so there is one here.
        try there.store.shut(trap: id, since: now - 1, worldID: two.world)
        try two.listen()
        #expect(engine.traps.map(\.isShut) == [true] && engine.fauna.hares.all[2].trap == id)
        // They kneel before it already when the other one has taken that.
        two.stand(at: try #require(engine.traps.first).spot(0, 1.3), facing: place.yaw + .pi)
        engine.ask(.takeFromTrap(id))
        two.isle.frame()
        try there.store.empty(trap: id, for: Stock(meat: 2), worldID: two.world, now: now + 1)
        try two.hear()
        two.wait(0.2)
        #expect(engine.traps.map(\.isShut) == [true] && !two.player.errands.isEmpty)
        try #require(two.isle.wait(12) { engine.driver.belongings.carried.meat == 2 } != nil)
        try two.settle()
        #expect(engine.traps.map(\.isShut) == [false] && engine.fauna.hares.all[2].isGone)
        #expect(try there.sees().traps.map(\.isShut) == [false])
        // And when it is taken down it is down.
        try two.tell(there)
        #expect(try there.store.takeDown(trap: id, givingBack: .none, worldID: two.world, now: now + 60))
        try two.listen()
        #expect(engine.traps.isEmpty && two.isOpen(middle))
    }

    /// A trap of the other one's that is here as well, set so many seconds ago, and somebody who stands 22 m away from it and looks.
    private func watched(set before: Double) throws -> (two: Two, trap: Trap) {
        let two = try two(), homes = two.isle.terrain.definition.hares, hare = two.engine.fauna.hares.all[2].place
        func far(_ place: Trap.Place) -> Double { simd_distance(SIMD2(place.x, place.z), hare) }
        // As far from where the hare is as there is room for one there.
        let places = (0..<12).compactMap { TrapRules.place(from: homes[2], facing: Double($0) / 2, on: HaresTests.island, homes: homes, traps: []) }
        let place = try #require(places.max { far($0) < far($1) }), middle = SIMD2(place.x, place.z)
        try #require(far(place) > 1.5)
        let spots = (0..<36).map { middle + SIMD2(sin(Double($0)), cos(Double($0))) * 22 }
        let spot = try #require(spots.first { ShelterRules.canBe($0, on: two.isle.terrain, among: two.engine.obstacles) }), way = middle - spot
        two.stand(at: spot, facing: atan2(way.x, way.y))
        _ = try two.other.store.set(trapAt: place, worldID: two.world, now: Date() - before)
        try two.listen()
        let trap = try #require(two.engine.traps.first)
        try #require(!trap.isShut)
        return (two, trap)
    }
    /// Until that one is shut here.
    /// - Returns: how far the hare that lives there has come from one picture to the next, at most. `nil` if it is never shut.
    private func far(_ two: Two, _ trap: Trap) -> Double? {
        var most = 0.0, was = two.engine.fauna.hares.all[2].place
        for _ in 0..<2_400 {
            two.isle.frame()
            let place = two.engine.fauna.hares.all[2].place
            (most, was) = (max(most, simd_distance(place, was)), place)
            if two.engine.isBehind { usleep(2_000) } else if two.engine.traps.contains(where: { $0.id == trap.id && $0.isShut }) { return most }
        }
        return nil
    }

    /// **Whoever is looking sees it go in,** also if it has done so on the other phone already, where nobody was near. Also if it was not time for that yet, and a night has gone by there.
    @Test(arguments: [1_000.0, 60]) func whoeverIsLookingSeesItGoIn(set before: Double) throws {
        let (two, trap) = try watched(set: before), engine = two.engine
        try two.other.store.shut(trap: trap.id, since: Date(), worldID: two.world)
        try two.hear()
        let most = try #require(far(two, trap), "it is never shut")
        #expect(most < 1.2 * HareRules.hop / 30, "from one picture to the next it is \(most) m farther on")
        #expect(engine.traps.map(\.id) == [trap.id] && engine.fauna.hares.all[2].trap == trap.id)
    }

    enum Why: CaseIterable { case itIsGone, itIsTakenOnItsWay, somebodyLivesThere }
    /// If there is none that would go in there, because somebody has just taken it or has lit a fire beside it, it is shut as soon as they hear of it. And so it is when they have taken
    /// that one while it was on its way.
    @Test(arguments: Why.allCases) func withoutOneThatWouldGoInItIsShut(_ why: Why) throws {
        let (two, trap) = try watched(set: 1_000), engine = two.engine
        if why == .itIsGone { engine.fauna.release(.hare(2), isTaken: true) }
        try two.other.store.shut(trap: trap.id, since: Date(), worldID: two.world)
        if why == .somebodyLivesThere {
            let spots = (0..<36).map { trap.middle + SIMD2(sin(Double($0)), cos(Double($0))) * 8 }
            _ = try two.fire(at: try #require(spots.first { engine.obstacles.isClear(x: $0.x, z: $0.y, radius: FireKit.radius + 0.1) }))
        }
        try two.listen()
        if why == .itIsTakenOnItsWay {
            #expect(engine.traps.map(\.isShut) == [false])
            engine.fauna.release(.hare(2), isTaken: true)
            two.isle.frame()
        }
        #expect(engine.traps.map(\.isShut) == [true] && engine.fauna.hares.all.contains { $0.trap == trap.id })
    }

    /// The other one has taken theirs out already, while it was still on its way here. So there is another one in it right after, **but not since a time that has not come yet.**
    @Test func itIsNotShutInTheFuture() throws {
        let (two, trap) = try watched(set: 1_000), engine = two.engine, there = two.other
        try #require(two.isle.wait(60) { if case .hops = engine.fauna.hares.all[2].doing { simd_distance(engine.fauna.hares.all[2].place, trap.middle) < 2 } else { false } } != nil)
        try there.store.shut(trap: trap.id, since: Date() - 5, worldID: two.world)
        try there.store.empty(trap: trap.id, for: Stock(meat: 2), worldID: two.world, now: Date() - 1)
        try two.hear()
        _ = try #require(far(two, trap), "it is never shut")
        let since = try #require(two.here.traps(worldID: two.world).first { $0.isShut }?.since)
        #expect(since.timeIntervalSinceNow < 60, "since \(since.timeIntervalSinceNow) s from now")
    }

    /// **Nobody takes out what is not there any more.** It was still to be seen, because they had their hands full, and they would have had it out of nowhere. They try it with what
    /// there is less of than they see, and with what has gone altogether, and each of them first: once they have tried, they see what there is.
    @Test(arguments: [[Supply.meat, .root], [.root, .meat]]) func whatTheOtherOneHasTakenIsNotTakenHere(kinds: [Supply]) throws {
        let two = try two(), spot = try open(two), there = two.other, now = Date()
        let rack = try there.store.build(rackAt: Rack.Place(x: spot.x, z: spot.y, yaw: 0), worldID: two.world, now: now)
        try there.store.put(Stock(meat: 6, root: 2), into: rack, by: there.name, worldID: two.world, now: now)
        two.stand(at: spot + SIMD2(0, 1.4), facing: .pi)
        try two.listen()
        two.engine.ask(.takeOut(rack, .meat, isAll: false))
        two.isle.frame()
        try two.tell(there)
        try there.store.take(Stock(meat: 3, root: 2), outOf: rack, by: there.name, worldID: two.world, now: now + 1)
        try two.hear()
        two.wait(0.3)
        try #require(two.engine.racks.map(\.holds) == [Stock(meat: 5, root: 2)] && !two.player.errands.isEmpty, "it is to be seen already")
        for supply in kinds {
            two.engine.ask(.takeOut(rack, supply, isAll: true))
            two.isle.frame()
        }
        #expect(two.engine.driver.belongings.carried == Stock(wood: 40, stone: 40, meat: 3) && two.player.errands.count <= 2, "\(two.engine.driver.belongings.carried)")
        try #require(two.isle.wait(15) { two.player.errands.isEmpty } != nil)
        try two.settle()
        let store = two.here, written = try store.stock(worldID: two.world)
        #expect(two.engine.racks.map(\.holds) == [.none] && written == two.engine.driver.belongings.carried)
    }

    /// **What the other one has left in the rack is told whoever comes to it, once.** Not from afar or with their back to it, not of what they have put in themselves, and not again
    /// tomorrow.
    @Test func whatTheOtherOneHasLeftIsToldOnce() throws {
        let two = try two(), spot = try open(two), there = two.other, now = Date(), place = Rack.Place(x: spot.x, z: spot.y, yaw: 0)
        let rack = try there.store.build(rackAt: place, worldID: two.world, now: now)
        try there.store.put(Stock(wood: 3, meat: 2), into: rack, by: there.name, worldID: two.world, now: now)
        two.stand(at: spot + SIMD2(0, 5), facing: .pi)
        try two.listen()
        two.stand(at: spot + SIMD2(0, 1.4))
        #expect(two.engine.racks.count == 1 && two.engine.gift == nil)
        two.stand(at: spot + SIMD2(0, 1.4), facing: .pi)
        let first = two.engine.gift
        #expect(first?.what == Stock(wood: 3, meat: 2))
        two.engine.ask(.putIn(rack))
        try #require(two.isle.wait(15) { two.player.errands.isEmpty } != nil)
        two.wait(0.3)
        #expect(two.engine.gift == first && two.engine.racks.allSatisfy { $0.holds.stone > 0 })
        // And while they stand there, something more, and the same once again.
        for n in 1...2 {
            try there.store.put(.one(.root), into: rack, by: there.name, worldID: two.world, now: now + Double(n))
            try two.listen()
            two.isle.frame()
            #expect(two.engine.gift?.what == .one(.root) && two.engine.gift?.n == (first?.n ?? 0) + n)
        }
        // They take out more than they have brought so far, which is nothing to be told, and come back with a little.
        for (n, isTaken) in [true, false].enumerated() {
            let what = isTaken ? Stock(stone: 3, root: 2) : Stock(stone: 1, root: 1), when = now + 10 + Double(n)
            try two.tell(there)
            if isTaken { try there.store.take(what, outOf: rack, by: there.name, worldID: two.world, now: when) } else { try there.store.put(what, into: rack, by: there.name, worldID: two.world, now: when) }
            try two.listen()
            two.isle.frame()
            #expect(two.engine.gift?.what == (isTaken ? .one(.root) : what) && two.engine.gift?.n == (first?.n ?? 0) + (isTaken ? 2 : 3))
        }
        let anew = try again(two)
        anew.engine.player.place(x: spot.x, z: spot.y + 1.4, facing: .pi, on: two.ground)
        for _ in 0..<10 { anew.frame() }
        #expect(anew.engine.racks == two.engine.racks && anew.engine.gift == nil)
    }

    /// **Nobody is told of it behind the title**, where it is not to be read, but once they play. By then it can have been there since yesterday.
    @Test func nobodyIsToldBeforeTheyPlay() throws {
        var spot = SIMD2<Double>.zero
        let two = try two({ camp, terrain, _ in
            spot = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), forage(on: terrain))
            let there = try Phone(world: camp.worldID), rack = try there.store.build(rackAt: Rack.Place(x: spot.x, z: spot.y, yaw: 0), worldID: camp.worldID, now: Date())
            try there.store.put(Stock(wood: 3), into: rack, by: there.name, worldID: camp.worldID, now: Date())
            try camp.store.take(in: there.store.shared(worldID: camp.worldID))
        }, opening: .title)
        two.stand(at: spot + SIMD2(0, 1.4), facing: .pi)
        #expect(two.engine.gift == nil)
        two.engine.ask(.wake)
        two.engine.write { ($0.framing, $0.glide) = (.follow, Cinema.arrival) }
        two.isle.frame()
        two.stand(at: spot + SIMD2(0, 1.4), facing: .pi)
        try #require(two.isle.wait(Cinema.arrival + 1) { two.engine.gift != nil } != nil, "nobody is told")
        #expect(two.engine.gift?.what == Stock(wood: 3))
    }

    // MARK: - When there is something of it to be seen

    /// **Under their hands nothing changes.** Whoever is at a tree is through with that first, or leaves it.
    @Test func nothingChangesWhileTheyAreAtATree() throws {
        let two = try two(), all = trees(two), foot = SIMD2(all[0].thing.x, all[0].thing.z), spot = try open(two)
        try two.isle.stand(1.5, from: foot, close: all[0].thing.girth + Obstacles.body + 0.05)
        two.engine.ask(.cutDown(all[0].name))
        try #require(two.isle.wait(12) { two.engine.strokes == 1 } != nil)
        let fire = try two.fire(at: spot), fires = two.engine.fires
        _ = try two.fell(all[1])
        try two.hear()
        two.wait(2)
        #expect(two.engine.isBehind && two.engine.fires == fires && two.wood.trees.contains(all[1]) && two.player.isFelling)
        two.engine.ask(.stop)
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire } && !two.wood.trees.contains(all[1]))
    }

    /// The same goes for whoever digs. And what they have dug themselves in the meantime is there as well afterwards.
    @Test func nothingChangesWhileTheyDig() throws {
        let two = try two(), spot = try open(two)
        two.stand(at: spot)
        two.engine.ask(.dig)
        try #require(two.isle.wait(12) { two.engine.spadework.isAtWork } != nil, "they do not dig")
        let cell = two.isle.terrain.cell(atX: spot.x + 6, z: spot.y), far = SIMD2(Double(cell.x) + 0.5, Double(cell.z) + 0.5), was = two.ground.height(atX: far.x, z: far.y)
        try two.other.store.dig(two.other.hole(0.5, at: cell), at: [cell], worldID: two.world, now: Date())
        try two.hear()
        for _ in 0..<30 where two.player.isDigging {
            two.isle.frame()
            usleep(5_000)
            #expect(two.engine.isBehind && two.ground.height(atX: far.x, z: far.y) == was)
        }
        try two.settle()
        #expect(two.player.errands.isEmpty && !two.engine.spadework.isAtWork, "they were not through")
        #expect(two.ground.height(atX: far.x, z: far.y) < was - 0.3)
        let earth = two.ground.earth, written = try two.here.earth(worldID: two.world, within: 512)
        #expect(earth == written && earth.plots.count > 1, "what they have dug themselves is gone")
    }

    /// So many seconds, or until all the wood lies still, and there is no news in any of those pictures.
    /// - Returns: whether they had their hands free for any of that.
    private func watch(_ two: Two, _ seconds: Double = 12) -> Bool {
        var isFree = false
        for _ in 0..<Int(seconds * 30) where !two.wood.isAtRest {
            isFree = isFree || two.player.errands.isEmpty
            two.isle.frame()
            usleep(2_000)
            #expect(two.wood.isAtRest || two.engine.isBehind)
        }
        return isFree
    }

    /// **A tree that falls comes down first,** and a log that was put down comes to rest. Where they will lie is written down already. They would be there twice.
    @Test func nothingChangesWhileATreeComesDown() throws {
        let two = try two(), tree = trees(two)[0], fire = try two.fire(at: try open(two))
        try two.isle.stand(1.5, from: SIMD2(tree.thing.x, tree.thing.z), close: tree.thing.girth + Obstacles.body + 0.05)
        two.engine.ask(.cutDown(tree.name))
        try #require(two.isle.wait(60) { !two.wood.trees.contains(tree) } != nil, "it does not fall")
        // They do not stay to see it come down.
        two.engine.write { $0.input = SIMD2(0, -1) }
        try two.hear()
        #expect(watch(two), "their hands are at it until it is down")
        two.engine.write { $0.input = .zero }
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire })
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }
    @Test func nothingChangesWhileALogComesToRest() throws {
        let site = try site(built: 0, lying: 2), two = try Two(site.isle, site.camp), spot = site.bare.spot(-5, 0), fire = try two.fire(at: spot)
        try site.lift(0)
        two.engine.ask(.putDown)
        try #require(two.isle.wait(12) { two.player.carried == nil } != nil, "they do not put it down")
        try two.hear()
        #expect(watch(two), "their hands are at it until it lies still")
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire })
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// When an island is opened what is far away comes after the rest. Until all of that is there nothing else is.
    @Test func nothingChangesBeforeAllOfItIsThere() throws {
        let two = try two({ camp, terrain, _ in
            let far = FellingRules.trees(among: IslandThings.load(terrain.definition, from: .module), besides: forage(on: terrain)).filter { hypot($0.thing.x - terrain.landing.x, $0.thing.z - terrain.landing.z) > 80 }
            for tree in far.prefix(40) {
                let at = SIMD2(tree.thing.x, tree.thing.z)
                try camp.store.fell(FelledTree(tree: tree.name, mark: at + SIMD2(0, 1), way: 2, logs: [.init(x: at.x + 2.4, z: at.y, yaw: 2)]), worldID: camp.worldID, now: Date(timeIntervalSinceNow: -60))
            }
        }), fire = try two.fire(at: try open(two))
        try two.hear()
        #expect(watch(two), "it is all there already")
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire } && two.logs.lying.count == 40)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// What was looked through before they began to dig says nothing of what they have dug. **It is not gone again, and not for one picture.**
    @Test func whatIsOlderIsNotLaidOverWhatTheyHaveDone() throws {
        let two = try two(), spot = try open(two), all = spots(on: two.isle.terrain), fire = try two.fire(at: SIMD2(all[0].x, all[0].z))
        two.stand(at: spot)
        try two.hear()
        two.engine.ask(.dig)
        two.isle.frame()
        usleep(200_000)
        try #require(two.engine.isBehind && two.player.isDigging, "they have not begun")
        try #require(two.isle.wait(20) { two.player.errands.isEmpty && !two.engine.spadework.isAtWork } != nil, "they are not through")
        let dug = two.ground.earth
        #expect(!dug.plots.isEmpty)
        for _ in 0..<2_000 where two.engine.isBehind {
            two.isle.frame()
            #expect(two.ground.earth == dug)
        }
        #expect(two.engine.fires.contains { $0.id == fire })
    }

    /// **Nor while the earth is still coming down.** Whoever passes out over it leaves it in the air, and where it comes down is worked out from how the ground was before.
    @Test func nothingChangesBeforeTheEarthIsDown() throws {
        let two = try two(), spot = try open(two)
        two.stand(at: spot)
        two.engine.ask(.dig)
        try #require(two.isle.wait(12) { two.engine.spadework.isAtWork } != nil, "they do not dig")
        two.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        for _ in 0..<2 { two.isle.frame() }
        try #require(two.player.errands.isEmpty && two.engine.spadework.isAtWork, "it is down already")
        let cell = two.isle.terrain.cell(atX: spot.x + 6, z: spot.y)
        try two.other.store.dig(two.other.hole(0.5, at: cell), at: [cell], worldID: two.world, now: Date())
        try two.listen()
        two.wait(1.5)
        #expect(two.ground.earth.plots[cell] != nil, "their hole is gone again")
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **And while they sleep.** What has come to be in the night is there in the morning. Nor is anybody told in their sleep, or on their way to bed, what is new on the rack behind
    /// their shelter, which they look at then.
    @Test func nothingChangesWhileTheySleep() throws {
        let site = try done(), two = try Two(site.isle, site.camp), behind = site.bare.spot(0, -2.2)
        let rack = try two.other.store.build(rackAt: Rack.Place(x: behind.x, z: behind.y, yaw: site.place.yaw), worldID: two.world, now: Date())
        try two.other.store.put(.one(.meat), into: rack, by: two.other.name, worldID: two.world, now: Date())
        try two.listen()
        let fire = try two.fire(at: site.bare.spot(0, 6))
        two.engine.ask(.sleep(try #require(two.shelters.all.first).id))
        try #require(two.isle.wait(12) { two.player.isAsleep } != nil, "they are not asleep")
        try two.hear()
        two.wait(1)
        #expect(two.engine.isBehind && !two.engine.fires.contains { $0.id == fire } && two.player.isAsleep)
        #expect(two.engine.racks.count == 1 && two.engine.gift == nil)
        try #require(two.isle.wait(40) { two.engine.night == nil } != nil, "they do not get up")
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire })
    }

    /// **Behind a page of the menu there are no pictures, and it gets here all the same.** It is written down at once, and there to be seen when they are back.
    @Test func itGetsHereWhileThereAreNoPictures() throws {
        let two = try two(), fire = try two.fire(at: try open(two))
        try two.hear()
        #expect(two.engine.isBehind && !two.engine.fires.contains { $0.id == fire })
        #expect(try two.here.livePlacements(worldID: two.world).contains { $0.id == fire }, "it is not written down")
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == fire })
    }

    /// Something that they do themselves between when the news were looked through and when those are to be seen is not lost.
    @Test func whatTheyDoInTheMeantimeStays() throws {
        let two = try two(), all = spots(on: two.isle.terrain), theirs = try two.fire(at: SIMD2(all[0].x, all[0].z))
        stand(two.engine, short: all[1], on: two.isle.terrain)
        two.isle.frame()
        two.engine.ask(.build)
        try two.hear()
        two.isle.frame()
        let own = try #require(try two.here.livePlacements(worldID: two.world).first { $0.x == two.engine.fires.last?.x }).id
        #expect(!two.player.errands.isEmpty, "they have built it already")
        two.wait(0.4)
        try two.settle()
        #expect(two.engine.fires.contains { $0.id == own } && two.engine.fires.contains { $0.id == theirs })
    }

    /// There is more news once the last has been looked through, and before the next picture. What was found is not all of it any more.
    @Test func whatComesRightAfterIsThereAsWell() throws {
        let two = try two(), fires = try spots(on: two.isle.terrain).prefix(2).map { try two.fire(at: SIMD2($0.x, $0.z)) }
        // With a whole field it takes longer than one picture to look through it.
        let field = Set((0..<400).map { CellIndex(x: 330 + $0 % 20, z: 260 + $0 / 20) })
        var earth = Earthwork()
        for cell in field { for i in 0..<16 { earth[4 * cell.x + i % 4, 4 * cell.z + i / 4] = -0.2 } }
        try two.other.store.dig(earth, at: field, worldID: two.world, now: Date())
        let news = try two.other.store.shared(worldID: two.world)
        try two.engine.hear(news.filter { $0.id != fires[1] })
        two.isle.frame()
        Thread.sleep(forTimeInterval: 0.5)
        try two.engine.hear(news)
        two.wait(0.1)
        try two.settle()
        #expect(fires.allSatisfy { id in two.engine.fires.contains { $0.id == id } })
    }

    /// Whoever stands where there is a fire now, or a rack or a trap, is not thrown out of it. They have to go on first.
    @Test(arguments: [PlacementKind.campfire, .rack, .trap]) func nobodyIsThrownOutOfWhatTheyHaveBuilt(what: PlacementKind) throws {
        let two = try two(), spot = try open(two)
        let place = Rack.Place(x: spot.x, z: spot.y, yaw: 0.6), there = two.other.store, now = Date()
        let new = switch what {
        case .rack: try there.build(rackAt: place, worldID: two.world, now: now)
        case .trap: try there.set(trapAt: place, worldID: two.world, now: now)
        default: try two.fire(at: spot)
        }
        func isHere() -> Bool { two.engine.fires.contains { $0.id == new } || two.engine.racks.contains { $0.id == new } || two.engine.traps.contains { $0.id == new } }
        two.stand(at: spot)
        try two.hear()
        two.wait(1)
        #expect(two.isle.place == spot && !isHere())
        two.engine.write { $0.input = SIMD2(0, 1) }
        var before = two.isle.place, most = 0.0
        two.isle.wait(2) {
            most = max(most, simd_distance(two.isle.place, before))
            before = two.isle.place
            usleep(3_000)
            return false
        }
        #expect(most < 0.11, "\(most) m from one picture to the next")
        #expect(isHere() && simd_distance(two.isle.place, spot) > 2)
    }

    /// What is known here already is no news, and nothing is worked out for it.
    @Test func whatIsKnownIsNoNews() throws {
        let two = try two()
        try two.hear()
        #expect(!two.engine.isBehind)
    }

    /// **What cannot be written down has not got here.** Whoever has brought it hears of that, and brings it again.
    @Test func whatCannotBeWrittenDownHasNotGotHere() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z), other = try Phone(world: camp.worldID), renderer = frames()
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false)
        for n in 1...8 { engine.draw(renderer, at: Double(n) / 30) }
        try other.store.place(kind: .campfire, x: 260, z: 250, worldID: camp.worldID, now: Date())
        let news = try other.again().shared(worldID: camp.worldID)
        #expect(throws: (any Error).self) { try engine.hear(news) }
        #expect(!engine.isBehind)
        for n in 9...20 { engine.draw(renderer, at: Double(n) / 30) }
        #expect(engine.fires.map(\.id) == [camp.seededID])
    }

    /// An island that nobody looks at is brought up to date as well: it has fires and a ground, and no trees.
    @Test func itIsTheSameWithNothingToBeSeen() throws {
        let terrain = try island(), camp = try camp(), engine = makeEngine(terrain, camp: camp), other = try Phone(world: camp.worldID), renderer = frames()
        try other.store.take(in: WorldStore(context: ModelContext(camp.container)).shared(worldID: camp.worldID))
        for n in 1...8 { engine.draw(renderer, at: Double(n) / 30) }
        try other.store.place(kind: .campfire, x: 260, z: 250, worldID: camp.worldID, now: Date())
        try engine.hear(try other.again().shared(worldID: camp.worldID))
        for n in 9...2_000 where engine.isBehind {
            engine.draw(renderer, at: Double(n) / 30)
            usleep(2_000)
        }
        #expect(!engine.isBehind && engine.fires.count == 2)
    }

    // MARK: - With a log on their shoulder

    /// Somebody in front of a shelter of three logs, with another one on their shoulder. Two more lie there.
    private func laden() throws -> (site: Site, two: Two, shelter: UUID, log: LogName) {
        let site = try site(built: 3, lying: 3)
        try site.lift(3)
        return (site, try Two(site.isle, site.camp), try #require(site.shelters.all.first).id, site.names[3])
    }
    /// They put it into the shelter.
    private func putItIn(_ site: Site, _ two: Two, _ shelter: UUID) throws {
        try site.walk(to: 0, 1.9)
        two.engine.ask(.placeLog(shelter))
        try #require(two.isle.wait(12) { !two.player.isHauling } != nil, "they do not put it there")
        two.wait(0.2)
    }

    /// Somebody stands there with a log and is shown where a shelter would be. The other one has put something right there. Then it is not to be had any more, although they have not moved.
    @Test func whereSomethingLiesNowNobodyBuilds() throws {
        let site = try site(built: 0, lying: 2), two = try Two(site.isle, site.camp), spot = site.bare.spot(0, -0.6)
        try site.lift(0)
        try site.walk(to: 0, 1.9)
        try two.other.store.move(site.names[1], to: .init(x: spot.x, z: spot.y, yaw: site.place.yaw), worldID: two.world, now: Date())
        try two.listen()
        two.engine.ask(.buildShelter)
        two.wait(0.3)
        #expect(two.player.errands.isEmpty && two.player.shouldered != nil && two.shelters.all.isEmpty, "they build it on top of that")
    }

    /// **The shelter grows while somebody is on their way to it,** and theirs is the next one then.
    @Test func theirLogIsTheNextOne() throws {
        let (site, two, shelter, log) = try laden()
        try two.other.store.build(.init(name: site.names[4], isThinUp: true), into: shelter, worldID: two.world, now: Date())
        try two.listen()
        #expect(two.player.carried == log && two.logs.carried?.name == log && two.shelters.logs.map(\.name) == Array(site.names[0..<3]) + [site.names[4]])
        try putItIn(site, two, shelter)
        #expect(two.shelters.logs.map(\.name) == Array(site.names[0..<3]) + [site.names[4], log])
        #expect(try site.written().first?.logs.map(\.name) == two.shelters.logs.map(\.name))
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// They stand in front of it already, and the other one puts another log where the last one was. Theirs lies on that one.
    @Test func theirsGoesOnWhatIsThereNow() throws {
        let (site, two, shelter, log) = try laden(), away = site.bare.spot(-5, 1)
        try site.walk(to: 0, 1.9)
        two.wait(0.3)
        try two.other.store.move(site.names[2], to: .init(x: away.x, z: away.y, yaw: 2), worldID: two.world, now: Date())
        try two.other.store.build(.init(name: site.names[4], isThinUp: false), into: shelter, worldID: two.world, now: Date())
        try two.listen()
        // And that is where they are shown that it goes.
        let outline = try #require(two.wood.outlines(.nothing, for: two.player, isHolding: false, at: nil).first { $0.of == .next(shelter) })
        try putItIn(site, two, shelter)
        #expect(two.shelters.logs.map(\.name) == [site.names[0], site.names[1], site.names[4], log])
        let apart = try #require(two.shelters.logs.last).lie - outline.lie, far = (0..<4).map { simd_length(apart[$0]) }.max()!
        #expect(far < 0.002, "it is somewhere else than they were shown, by \(far)")
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// Both have begun one while they did not hear of each other. Which of the two came first is the same for both of them.
    @Test func theShelterThatCameFirstIsTheFirst() throws {
        let site = try site(built: 3, lying: 3), two = try Two(site.isle, site.camp), spot = site.bare.spot(6, 0), own = two.shelters.all.map(\.id)
        let theirs = try two.other.store.begin(.init(x: spot.x, z: spot.y, yaw: site.place.yaw), with: .init(name: site.names[3], isThinUp: true), worldID: two.world, now: Date(timeIntervalSinceNow: -1_000_000))
        try two.listen()
        #expect(two.shelters.all.map(\.id) == [theirs] + own)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// Two can take the same log, each on their own phone. **Whoever has it on their shoulder keeps it as long as nothing lies on it,** and there are not two of it.
    @Test func ofTwoWhoTakeTheSameLogBothPutItThere() throws {
        let (site, two, shelter, log) = try laden()
        try two.other.store.build(.init(name: log, isThinUp: false), into: shelter, worldID: two.world, now: Date())
        try two.listen()
        #expect(two.player.carried == log && two.shelters.logs.map(\.name) == Array(site.names[0..<3]))
        try putItIn(site, two, shelter)
        #expect(two.shelters.logs.map(\.name) == Array(site.names[0..<4]))
        #expect(try site.written().first?.logs.map(\.name) == Array(site.names[0..<4]))
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// If they do not get there with it, it is where the other one has put it.
    @Test func itEndsUpWhereTheOtherOneHasPutIt() throws {
        let (site, two, shelter, log) = try laden()
        try two.other.store.build(.init(name: log, isThinUp: false), into: shelter, worldID: two.world, now: Date())
        try two.listen()
        two.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        two.wait(0.3)
        #expect(two.player.carried == nil && two.shelters.logs.map(\.name) == Array(site.names[0..<4]))
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }
    @Test func orLiesWhereTheOtherOneHasCarriedIt() throws {
        let (site, two, _, log) = try laden(), spot = site.bare.spot(-5, 1), place = FelledTree.Log(x: spot.x, z: spot.y, yaw: 2)
        try two.other.store.move(log, to: place, worldID: two.world, now: Date())
        try two.listen()
        #expect(two.player.carried == log && !two.logs.lying.contains { $0.name == log })
        two.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        two.wait(0.3)
        #expect(two.player.carried == nil && two.logs[log]?.place == place)
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// **One that has burnt meanwhile, or that others lie on, is gone from their shoulder.** They can go on without it.
    @Test(arguments: [false, true]) func whatIsNotToBeHadIsGone(isBurnt: Bool) throws {
        let (site, two, shelter, log) = try laden()
        if isBurnt { try two.other.store.burn(log, worldID: two.world, now: Date()) } else {
            for n in 3...4 { try two.other.store.build(.init(name: site.names[n], isThinUp: true), into: shelter, worldID: two.world, now: Date()) }
        }
        try two.hear()
        var before = two.isle.palms, most: Float = 0
        try #require(two.isle.wait(20) {
            usleep(2_000)
            most = max(most, zip(two.isle.palms, before).map { simd_distance($0, $1) }.max() ?? 0)
            before = two.isle.palms
            return two.player.carried == nil && !two.engine.isBehind
        } != nil, "it is on their shoulder still")
        two.isle.wait(0.5) {
            most = max(most, zip(two.isle.palms, before).map { simd_distance($0, $1) }.max() ?? 0)
            before = two.isle.palms
            return false
        }
        #expect(most < 0.2, "a hand was \(most) m away from one picture to the next")
        #expect(!two.player.isHauling && two.logs.carried == nil)
        #expect(two.shelters.logs.map(\.name) == Array(site.names[0..<(isBurnt ? 3 : 5)]))
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
        // The next one is right in front of it.
        try site.lift(isBurnt ? 4 : 5)
        try putItIn(site, two, shelter)
        #expect(two.shelters.logs.last?.name == site.names[isBurnt ? 4 : 5])
    }

    /// They have taken the last one out of a shelter, and the other one has put one on top of it in the meantime. Then it is in there still.
    @Test func whatOthersLieOnIsNotTakenOut() throws {
        let site = try site(built: 4, lying: 1), shelter = try #require(site.shelters.all.first).id
        try site.take()
        let two = try Two(site.isle, site.camp)
        try two.other.store.build(.init(name: site.names[4], isThinUp: true), into: shelter, worldID: two.world, now: Date())
        try two.listen()
        #expect(two.player.carried == nil && two.shelters.logs.map(\.name) == Array(site.names[0..<5]))
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }

    /// And what they put down after it was burnt is not there: nobody can write that down, and it does not come back to life by lying there.
    @Test func whatIsBurntStaysBurnt() throws {
        let (site, two, _, log) = try laden()
        try two.other.store.burn(log, worldID: two.world, now: Date())
        two.engine.ask(.putDown)
        two.isle.frame()
        try two.hear()
        try #require(two.isle.wait(6) { !two.player.isHauling } != nil)
        try two.settle()
        #expect(two.logs[log] == nil && two.logs.lying.count == 2, "\(two.logs.lying.map(\.name))")
        #expect(try site.lies(log) == nil)
    }

    // MARK: - On the title

    /// **The title shows where they wake up.** If that is gone it is somewhere else, and so are they.
    @Test func theTitleShowsWhereTheyWakeUp() throws {
        let site = try done(), two = try Two(site.isle, site.camp), landing = two.isle.terrain.landing
        two.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        two.wait(0.3)
        guard case .shelter = two.engine.home else { throw Nowhere() }
        for n in (0..<Site.whole).reversed() { try two.other.store.move(site.names[n], to: .init(x: site.place.x + 4, z: site.place.z + Double(n), yaw: 1), worldID: two.world, now: Date()) }
        try two.listen()
        guard case .fire(let fire) = two.engine.home else { throw Nowhere() }
        #expect(hypot(fire.x - landing.x, fire.z - landing.z) < 0.01 && isBeside(fire.x, fire.z, two.player))
        #expect(two.isOpen(two.isle.place))
        let eye = two.engine.camera.simdWorldPosition
        #expect(hypot(Double(eye.x) - landing.x, Double(eye.z) - landing.z) < 12, "it shows something else")
    }

    /// What the other one has put right where they stand is not in the middle of them.
    @Test func onTheTitleTheyStandBesideIt() throws {
        let two = try two(opening: .title), home = two.engine.home, spot = two.isle.place, fire = try two.fire(at: spot)
        try two.listen()
        #expect(two.engine.home == home && two.engine.fires.contains { $0.id == fire })
        #expect(two.isOpen(two.isle.place) && simd_distance(two.isle.place, spot) > 0.3)
    }

    /// **Once the camera is on its way to them they stay where they are.** There was still another fire to wake up at when it set off.
    @Test func nobodyIsElsewhereWhenTheCameraGetsThere() throws {
        let two = try two({ camp, terrain, _ in
            let all = spots(on: terrain)
            for (n, spot) in [all[0], all[2]].enumerated() { try camp.store.place(kind: .campfire, x: spot.x, z: spot.z, worldID: camp.worldID, now: Date(timeIntervalSinceNow: Double(n) - 60)) }
        }, opening: .title)
        two.engine.ask(.wake)
        two.engine.write { ($0.framing, $0.glide) = (.follow, Cinema.arrival) }
        two.wait(0.3)
        let spot = two.isle.place, first = two.engine.fires[0]
        #expect(two.engine.fires.count == 2 && isBeside(first.x, first.z, two.player))
        try two.putOut(first.id)
        try two.hear()
        two.wait(Cinema.arrival)
        try two.settle()
        #expect(two.engine.fires.count == 1 && two.isle.place == spot)
    }

    /// On an island where nothing burns nobody begins. When the other one has put out the last fire there is the next one at the landing.
    @Test func nobodyBeginsWithoutAFire() throws {
        let two = try two(opening: .title), first = try #require(two.engine.fires.first)
        try two.putOut(first.id)
        try two.listen()
        #expect(two.engine.fires.count == 1 && two.engine.fires[0].id == FarshorePlacement.spawnFireID(worldID: two.world, after: 1), "\(two.engine.fires)")
        let off = try differences(two, again(two))
        #expect(off.isEmpty, "\(off.count): \(off.prefix(5))")
    }
}
