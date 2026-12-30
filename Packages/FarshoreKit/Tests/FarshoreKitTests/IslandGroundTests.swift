import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What somebody does to the ground is so for all of the island.
///
/// How the ground is kept is in `EarthworkTests`, and how it is drawn in `DugGroundTests` and `DugLookTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandGroundTests: DrivesAnIsland {
    /// Every ground that is kept anywhere in something, by the way that leads there from it. What a closure has caught nobody sees from outside.
    private func grounds(in whole: AnyObject) -> [(where: String, terrain: Terrain)] {
        var found: [(where: String, terrain: Terrain)] = [], seen: Set<ObjectIdentifier> = [], next: [(way: String, thing: Any)] = [("", whole)]
        while let (way, thing) = next.popLast() {
            if let terrain = thing as? Terrain { found.append((way, terrain)); continue }
            // Long lists of numbers, which is what shapes and pictures are.
            if thing is String || thing is Data || thing is any Numeric || thing is any SIMD { continue }
            let mirror = Mirror(reflecting: thing)
            if mirror.displayStyle == .class {
                guard seen.insert(ObjectIdentifier(thing as AnyObject)).inserted else { continue }
            }
            if mirror.displayStyle == .collection, let first = mirror.children.first?.value, first is any Numeric || first is any SIMD { continue }
            var kind: Mirror? = mirror
            while let known = kind {
                for (n, child) in known.children.enumerated() { next.append(("\(way).\(child.label ?? "\(n)")", child.value)) }
                kind = known.superclassMirror
            }
            if let node = thing as? SCNNode { next += node.childNodes.map { ("\(way)/\(type(of: $0))", $0) } }
        }
        return found
    }

    /// **Nobody keeps the ground as it was.** Whoever is forgotten puts a log onto ground that is not there any more, or lets an animal walk over a hole.
    @Test func everybodyIsGivenTheNewGround() throws {
        let site = try site(built: 4, lying: 2, sound: Recorder()), engine = site.engine
        try site.lift(4)
        try site.walk(to: 5, 3)
        site.isle.wait(1) { false }
        let before = grounds(in: engine)
        #expect(before.count > 12, "\(before.map(\.where))")
        #expect(before.allSatisfy { $0.terrain.earth == Earthwork() })

        var earth = Earthwork()
        earth[Int(site.place.x * 4) + 24, Int(site.place.z * 4) + 24] = -0.3
        engine.reshape(to: earth)
        let after = grounds(in: engine), forgotten = after.filter { $0.terrain.earth != earth }.map(\.where)
        #expect(forgotten.isEmpty, "\(forgotten)")
        #expect(after.count >= before.count - 1)
    }

    /// And what there is to be seen goes by it at once: the ground itself, and a stone that lay there.
    @Test func whatIsThereIsDrawnOnTheNewGround() throws {
        let terrain = try island(), points = forage(on: terrain), engine = makeEngine(terrain, camp: try camp(), isDressed: true)
        let stone = try #require(points.first { $0.supply == .stone && hypot($0.x - terrain.landing.x, $0.z - terrain.landing.z) < 60 })
        /// The ground there, as far as its nearest point says, and the stone.
        func high() throws -> [Float] {
            let ground = try #require(engine.scene.rootNode.childNodes.first { $0 is TerrainNode }), size = Double(ChunkGrid.cellsPerChunk)
            let middle = SIMD2(Float((stone.x / size).rounded(.down) + 0.5), Float((stone.z / size).rounded(.down) + 0.5)) * Float(size)
            let chunk = try #require(ground.childNodes.first { simd_distance(SIMD2($0.simdPosition.x, $0.simdPosition.z), middle) < 1 })
            let points = try #require(chunk.geometry?.sources(for: .vertex).first).places.map { $0 + chunk.simdPosition }
            func off(_ at: SIMD3<Float>) -> Float { hypot(at.x - Float(stone.x), at.z - Float(stone.z)) }
            let nearest = try #require(points.min { (off($0), -$0.y) < (off($1), -$1.y) }), node = try #require(engine.forageNodes.childNodes.first { off($0.simdPosition) < 0.01 })
            return [nearest.y, node.simdPosition.y]
        }
        let before = try high()
        var dug = terrain
        dug.dig(SIMD2(stone.x, stone.z), deep: 0.5, flat: 0.4)
        engine.reshape(to: dug.earth)
        let down = try zip(before, high()).map { $0 - $1 }
        #expect(down.allSatisfy { abs($0 - 0.5) < 0.1 }, "\(down)")
    }

    /// **And so is all that lies about there**: their spear, what they left where they went down, and the leaves of a tree.
    @Test(arguments: [0.6, -0.6]) func whatLiesAboutIsOnTheNewGround(deep: Double) throws {
        let terrain = try island(), engine = makeEngine(terrain, camp: try camp(), isDressed: true), spot = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), forage(on: terrain))
        let bits = try #require(engine.woodcutting?.nodes.childNodes.lazy.compactMap { $0 as? Bits }.first), spear = engine.spearing.thrown, eye = SIMD3(Float(spot.x), Float(terrain.height(atX: spot.x, z: spot.y)) + 2, Float(spot.y))
        bits.burst(from: (0..<60).map { eye + SIMD3(Float($0 % 8) * 0.2 - 0.7, -1, Float($0 / 8) * 0.2 - 0.7) }, size: 2)
        for _ in 0..<300 { bits.step(1.0 / 30, eye: eye) }
        spear.rehearse(at: eye)
        _ = spear.lie(on: SpearRules.Ground(terrain: terrain, obstacles: .none))
        engine.heap.show(Dropped(x: spot.x + 0.4, z: spot.y, stock: Stock(wood: 4, stone: 3)))
        /// How far each of them is over the ground, by the middle of it, or by where it lies.
        func overs(_ terrain: Terrain) -> [String: Double] {
            func over(_ at: SIMD3<Float>) -> Double { Double(at.y) - terrain.height(atX: Double(at.x), z: Double(at.z)) }
            let leaves = bits.childNodes.filter { !$0.isHidden }.map { over($0.simdPosition) }
            return ["leaves": leaves.max { abs($0) < abs($1) } ?? .infinity, "spear": over(SIMD3<Float>(spear.top)), "bundle": over(engine.heap.loads[.bundle]!.simdPosition), "sack": over(engine.heap.loads[.sack]!.simdPosition)]
        }
        #expect(overs(terrain).values.allSatisfy { abs($0) < 0.1 }, "\(overs(terrain))")
        var dug = terrain
        dug.dig(spot, deep: deep, flat: 1.4)
        engine.reshape(to: dug.earth)
        for _ in 0..<3 { bits.step(1.0 / 30, eye: eye) }
        let now = overs(dug)
        #expect(now.values.allSatisfy { abs($0) < 0.1 }, "\(now)")
    }

    /// **The hole is there tomorrow**, for everybody. And what there is on the island is where it was all along: none of that is worked out from what somebody has
    /// done to the ground, or a bush would go somewhere else because of a hole.
    @Test func aHoleFromAnotherDayIsThere() throws {
        let terrain = try island(), camp = try camp(), points = forage(on: terrain), open = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), points)
        var dug = terrain
        dug.dig(open, deep: 0.8, flat: 0.4)
        for point in points.filter({ $0.kind != .spring }).prefix(3) { dug.dig(SIMD2(point.x, point.z), deep: 1.1) }
        try camp.store.dig(dug.earth, at: Set(dug.earth.plots.keys), worldID: camp.worldID, now: Date())

        let engine = makeEngine(terrain, camp: camp, isDressed: true, sound: Recorder()), isle = try Isle(engine, terrain, points)
        let grounds = grounds(in: engine), forgotten = grounds.filter { $0.terrain.earth != dug.earth }.map(\.where)
        #expect(grounds.count > 12 && forgotten.isEmpty, "\(forgotten)")
        #expect(engine.forage == points)
        engine.player.place(x: open.x, z: open.y, facing: 0, on: terrain)
        isle.frame()
        let deep = terrain.height(atX: open.x, z: open.y) - Double(engine.player.position.y)
        #expect(abs(deep - 0.8) < 0.02, "they stand \(deep) m deep in it")
    }
}
