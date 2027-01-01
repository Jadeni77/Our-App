import Foundation
import SceneKit
import SwiftData
import Testing
@testable import FarshoreKit

/// A real, empty, in-memory world: what a first launch finds.
///
/// Carries the container as well as the store so a test can read past
/// `WorldStore`. The store will not show a tombstone — that is its whole
/// job — so "it was put out, not deleted" can only be asserted by a
/// context of its own.
struct Camp {
    let container: ModelContainer
    let store: WorldStore
    let worldID: UUID
    /// Which phone it is on.
    let phone = UUID()

    /// A row as the store holds it, as plain values: a fetched model is
    /// only good while the context that fetched it is alive.
    struct Row {
        let id: UUID
        let kind: PlacementKind
        let x: Double
        let z: Double
        let createdAt: Date
        let deletedAt: Date?
    }

    /// Every row, tombstones included, oldest first.
    func rows() throws -> [Row] {
        let audit = ModelContext(container)
        return try audit
            .fetch(FetchDescriptor<FarshorePlacement>(sortBy: [SortDescriptor(\.createdAt)]))
            .map { Row(id: $0.id, kind: $0.placementKind, x: $0.x, z: $0.z,
                       createdAt: $0.createdAt, deletedAt: $0.deletedAt) }
    }

    /// The live set as the store gives it: oldest first, tombstones left
    /// out.
    func live() throws -> [FarshorePlacement] {
        try store.livePlacements(worldID: worldID)
    }

    /// Everything gathered less everything used, as whoever opens it next will read it.
    func stock() throws -> Stock {
        try WorldStore(context: ModelContext(container)).stock(worldID: worldID)
    }
}

/// What the engine has told the game, held where a test can read it.
final class Heard {
    private(set) var reports: [IslandReport] = []
    var last: IslandReport { reports.last ?? IslandReport() }
    func hear(_ news: IslandReport) { reports.append(news) }
}

/// There is no such place on the island.
struct Nowhere: Error {}

/// What a suite can do that drives a whole island, frame by frame.
@MainActor protocol DrivesAnIsland {}

extension DrivesAnIsland {
    func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module),
                definition: .farshore02)
    }

    /// With enough to build whatever a test wants built. Only the tests that are about what
    /// a fire costs ask for less. And with every tool there is: whoever has not got one of them is asked
    /// to make it wherever they stand.
    func camp(with stock: Stock = Stock(wood: 40, stone: 40), tools: Set<Tool> = Set(Tool.allCases)) throws -> Camp {
        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        let store = WorldStore(context: ModelContext(container))
        let world = try store.world(islandAsset: IslandDefinition.farshore02.assetName)
        if stock != .none { try store.gather(stock, worldID: world.id, now: Date()) }
        for tool in tools { try store.make(tool, for: .none, worldID: world.id, now: Date()) }
        return Camp(container: container, store: store, worldID: world.id)
    }

    /// Most of these ask the engine itself, on the frame, and not what the game
    /// hears of it a run loop later. The few that are about the telling hand in
    /// somebody to listen.
    func makeEngine(_ terrain: Terrain, camp: Camp, opening framing: Cinema.Framing = .follow, isDressed: Bool = false, sound: Loudspeaker? = nil, heard: Heard? = nil) -> IslandEngine {
        IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, phone: camp.phone, isDressed: isDressed, opening: framing, sound: sound) { heard?.hear($0) }
    }

    /// Beside a fire, not in it: near enough to reach, and clear of the stones.
    func isBeside(_ x: Double, _ z: Double, _ player: PlayerNode) -> Bool {
        let away = hypot(player.worldX - x, player.worldZ - z)
        return away > FireKit.radius && away <= ProximityRules.reachDistance
    }

    /// Over a real world of its own, which is what almost every test wants —
    /// and what keeps them on the path the app takes: the spawn fire is a row.
    func makeEngine(_ terrain: Terrain) throws -> IslandEngine {
        makeEngine(terrain, camp: try camp())
    }

    func frames() -> SCNRenderer {
        SCNRenderer(device: nil, options: nil)
    }

    /// The island's own forage, derived by the same calls the engine
    /// makes — so these are the very points it holds. That this works at
    /// all is F2: the field is a pure function of the terrain, so a test
    /// can recompute it instead of being handed it.
    func forage(on terrain: Terrain) -> [ForagePoint] {
        let all = ForageField.everything(in: terrain, among: IslandThings.load(terrain.definition, from: .module))
        return all.food + all.loose.map(\.point) + all.wild
    }

    /// Dry, level and open, with nothing to be had and nothing in the way for five metres round it.
    func clearing(on terrain: Terrain, _ things: [IslandThing], _ points: [ForagePoint]) throws -> SIMD2<Double> {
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
        throw Nowhere()
    }

    /// A stick that is not far from home, with nothing else to be had near it and room round it.
    func aStick(on terrain: Terrain, _ points: [ForagePoint]) throws -> ForagePoint {
        let solid = Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle))
        return try #require(points.first { point in
            point.supply == .wood && solid.isClear(x: point.x, z: point.z, radius: 2.4) && hypot(point.x - terrain.landing.x, point.z - terrain.landing.z) < 45
                && !points.contains { $0 != point && hypot($0.x - point.x, $0.z - point.z) < ProximityRules.reachDistance + 1.4 }
        })
    }

    /// The telling is deliberately `async` — the render callback cannot afford
    /// to block on the main run loop — so it lands a hop after the frame that
    /// made it. This is queued behind everything such a frame queued, and
    /// resumes once it has all run.
    func landed() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    /// Four places a fire may go: dry, level, open, well clear of the spawn fire
    /// and of each other, with nothing to forage in reach — so a build here is
    /// refused for no reason but the one under test, and the button here offers
    /// a fire rather than a meal.
    ///
    /// Looked for rather than written down, going outward from the landing, so
    /// that redrawing the island moves them instead of breaking the tests.
    func spots(on terrain: Terrain) -> [(x: Double, z: Double)] {
        let middle = terrain.landing, points = forage(on: terrain), sea = terrain.definition.seaLevel
        let solid = Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle))
        var found: [(x: Double, z: Double)] = []
        for away in stride(from: 14.0, to: 60, by: 2) {
            for turn in stride(from: 0.0, to: 6.28, by: 0.35) where found.count < 4 {
                let spot = (x: middle.x + cos(turn) * away, z: middle.z + sin(turn) * away)
                let stance = (x: spot.x, z: spot.z - BuildSpot.ahead)
                func height(_ x: Double, _ z: Double) -> Double { terrain.height(atX: x, z: z) }
                guard min(height(spot.x, spot.z), height(stance.x, stance.z)) > sea + 0.5,
                      hypot(height(spot.x + 1, spot.z) - height(spot.x - 1, spot.z), height(spot.x, spot.z + 1) - height(spot.x, spot.z - 1)) < 0.4,
                      solid.isClear(x: spot.x, z: spot.z, radius: FireKit.radius + 1), solid.isClear(x: stance.x, z: stance.z, radius: Obstacles.body),
                      ProximityRules.reachable(from: spot, among: points) == nil, ProximityRules.reachable(from: stance, among: points) == nil,
                      found.allSatisfy({ hypot($0.x - spot.x, $0.z - spot.z) > PlacementRules.minimumFireSpacing * 2 }) else { continue }
                found.append(spot)
            }
        }
        #expect(found.count == 4, "nowhere on this island to build")
        return found
    }

    /// What a player does to put a fire down at a spot: stand a step short of
    /// it, let a frame see them standing there, tap the button, let the next
    /// frame handle the tap. It is there in the frame after that: with nobody to
    /// be seen there are no hands to wait for.
    func tapBuild(_ engine: IslandEngine,
                          at spot: (x: Double, z: Double), on terrain: Terrain,
                          renderer: SCNRenderer, frame: TimeInterval) {
        stand(engine, short: spot, on: terrain)
        engine.renderer(renderer, updateAtTime: frame)
        engine.ask(.build)
        for later in [0.1, 0.2] { engine.renderer(renderer, updateAtTime: frame + later) }
    }

    /// Where to stand so that a fire built now would go down on the spot.
    func stand(_ engine: IslandEngine, short spot: (x: Double, z: Double), on terrain: Terrain) {
        engine.player.place(x: spot.x, z: spot.z - BuildSpot.ahead, facing: 0, on: terrain)
    }

    /// The same, for putting a fire out: stand at it, tap, handle, and it is gone in the frame
    /// after.
    func tapPutOut(_ engine: IslandEngine,
                           fire: UUID,
                           at spot: (x: Double, z: Double), on terrain: Terrain,
                           renderer: SCNRenderer, frame: TimeInterval) {
        stand(engine, short: spot, on: terrain)
        engine.renderer(renderer, updateAtTime: frame)
        engine.ask(.putOut(fire))
        for later in [0.1, 0.2] { engine.renderer(renderer, updateAtTime: frame + later) }
    }

    /// Runs frames one after another, at the pace the screen asks for them.
    func run(_ engine: IslandEngine, for seconds: Double, from start: TimeInterval, renderer: SCNRenderer) {
        for frame in 0...Int(seconds * 30) { engine.draw(renderer, at: start + Double(frame) / 30) }
    }
}

extension IslandEngine {
    /// One picture, and nothing of it is left behind.
    ///
    /// On a phone whatever a picture has used is let go of after it. In a test that happens only once the
    /// test waits for something, and then for all that ran before it as well: two minutes of pictures are
    /// half a gigabyte. So whoever takes many of them in one go takes them with this.
    ///
    /// A picture works off what was changed for it as well. Until then every shape that the ground has had is still there, and four holes were
    /// 400 megabytes.
    func draw(_ renderer: SCNRenderer, at time: TimeInterval) {
        autoreleasepool {
            self.renderer(renderer, updateAtTime: time)
            SCNTransaction.flush()
        }
    }
}
