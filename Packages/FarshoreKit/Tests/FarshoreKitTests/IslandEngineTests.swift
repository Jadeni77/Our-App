import Foundation
import SceneKit
import SwiftData
import Testing
@testable import FarshoreKit

/// The render loop's own wiring, driven frame by frame.
///
/// Everything the engine *decides* is already pinned one layer down —
/// `SurvivalRules`, `ProximityRules`, `ForageField` and `SurvivalDriver` all
/// have their own suites. What lives only here is what the engine
/// *asks*: which values it hands the rules, and which frame's answer it
/// hands back. That gap is not academic. It is where this task's real bug
/// was, and it survived a full review of the driver — because the driver was
/// correct, and the caller was defeating it.
///
/// A real `SCNRenderer` is passed to `renderer(_:updateAtTime:)` only because
/// the signature demands an `SCNSceneRenderer`; nothing under test reads it,
/// and nothing is ever drawn.
///
/// `@MainActor` for the same reason `PlayerNodeStepFacingTests` is: the test
/// target builds in Swift 6 language mode, scene-graph objects are not
/// `Sendable`, and scene work belongs on the main actor anyway.
@MainActor
struct IslandEngineTests {
    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module),
                definition: .farshore02)
    }

    /// A real, empty, in-memory world: what a first launch finds.
    ///
    /// Carries the container as well as the store so a test can read past
    /// `WorldStore`. The store will not show a tombstone — that is its whole
    /// job — so "it was put out, not deleted" can only be asserted by a
    /// context of its own.
    private struct Camp {
        let container: ModelContainer
        let store: WorldStore
        let worldID: UUID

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
    }

    private func camp() throws -> Camp {
        let container = try oneAtATime { try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        let store = WorldStore(context: ModelContext(container))
        let world = try store.world(islandAsset: IslandDefinition.farshore02.assetName)
        return Camp(container: container, store: store, worldID: world.id)
    }

    /// What the engine has told the game, held where a test can read it.
    private final class Heard {
        private(set) var reports: [IslandReport] = []
        var last: IslandReport { reports.last ?? IslandReport() }
        func hear(_ news: IslandReport) { reports.append(news) }
    }

    /// Most of these ask the engine itself, on the frame, and not what the game
    /// hears of it a run loop later. The few that are about the telling hand in
    /// somebody to listen.
    private func makeEngine(_ terrain: Terrain, camp: Camp, opening framing: Cinema.Framing = .follow, isDressed: Bool = false, heard: Heard? = nil) -> IslandEngine {
        IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: isDressed, opening: framing) { heard?.hear($0) }
    }

    /// Beside a fire, not in it: near enough to reach, and clear of the stones.
    private func isBeside(_ x: Double, _ z: Double, _ player: PlayerNode) -> Bool {
        let away = hypot(player.worldX - x, player.worldZ - z)
        return away > FireKit.radius && away <= ProximityRules.reachDistance
    }

    /// Over a real world of its own, which is what almost every test wants —
    /// and what keeps them on the path the app takes: the spawn fire is a row.
    private func makeEngine(_ terrain: Terrain) throws -> IslandEngine {
        makeEngine(terrain, camp: try camp())
    }

    private func frames() -> SCNRenderer {
        SCNRenderer(device: nil, options: nil)
    }

    /// The island's own forage, derived by the same call the engine
    /// makes — so these are the very points it holds. That this works at
    /// all is F2: the field is a pure function of the terrain, so a test
    /// can recompute it instead of being handed it.
    private func forage(on terrain: Terrain) -> [ForagePoint] {
        ForageField.points(in: terrain, clearOf: Obstacles(IslandThings.load(terrain.definition, from: .module).map(\.obstacle)))
    }

    /// The telling is deliberately `async` — the render callback cannot afford
    /// to block on the main run loop — so it lands a hop after the frame that
    /// made it. This is queued behind everything such a frame queued, and
    /// resumes once it has all run.
    private func landed() async {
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
    private func spots(on terrain: Terrain) -> [(x: Double, z: Double)] {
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
    /// frame handle the tap.
    private func tapBuild(_ engine: IslandEngine,
                          at spot: (x: Double, z: Double), on terrain: Terrain,
                          renderer: SCNRenderer, frame: TimeInterval) {
        stand(engine, short: spot, on: terrain)
        engine.renderer(renderer, updateAtTime: frame)
        engine.ask(.build)
        engine.renderer(renderer, updateAtTime: frame + 0.1)
    }

    /// Where to stand so that a fire built now would go down on the spot.
    private func stand(_ engine: IslandEngine, short spot: (x: Double, z: Double), on terrain: Terrain) {
        engine.player.place(x: spot.x, z: spot.z - BuildSpot.ahead, facing: 0, on: terrain)
    }

    /// The same, for putting a fire out: stand at it, tap, handle.
    private func tapPutOut(_ engine: IslandEngine,
                           fire: UUID,
                           at spot: (x: Double, z: Double), on terrain: Terrain,
                           renderer: SCNRenderer, frame: TimeInterval) {
        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        engine.renderer(renderer, updateAtTime: frame)
        engine.ask(.putOut(fire))
        engine.renderer(renderer, updateAtTime: frame + 0.1)
    }

    /// What has been said to a material about the light of the fires: where each
    /// is and how brightly it burns, and whoever stands in the way. The only place
    /// "lit" exists.
    private func told(_ material: SCNMaterial) throws -> (fires: [SIMD4<Float>], body: SIMD4<Float>) {
        let columns = simd_float4x4(try #require(material.value(forKey: "fires") as? NSValue).scnMatrix4Value).columns
        return ([columns.0, columns.1, columns.2].filter { $0.w > 0 }, columns.3)
    }

    private func ground(_ engine: IslandEngine) throws -> SCNMaterial {
        try #require(engine.scene.rootNode.childNodes { node, stop in
            stop.pointee = ObjCBool(node.geometry?.firstMaterial?.name == "ground")
            return stop.pointee.boolValue
        }.first?.geometry?.firstMaterial)
    }

    /// **The bug this file was written for.**
    ///
    /// `ActionButton` is labelled from the offer of the frame the player
    /// SAW, and up to ~33 ms pass before the render loop acts on the tap —
    /// by which time `driver.step` has already recomputed `offer` from a
    /// fresher position. A take that reads `driver.offer` instead of the
    /// point that was tapped therefore substitutes whatever is in reach
    /// *now*: tap "Drink" at a spring, drift onto a bush, and you eat
    /// instead, and are told it worked. It also made
    /// `SurvivalDriver.take`'s `offer?.id == point.id` guard — the Moonshot
    /// M45 rule that the caller is never the authority — a tautology that
    /// could never fire, which is how it stayed invisible through a review
    /// of the driver itself.
    ///
    /// The assertion is `pickedAt`, not a need's value, deliberately: needs
    /// are clamped at 1 and dt is capped at 0.1 s per frame, so a wrongly
    /// granted drink or meal can be entirely absorbed by the clamp and
    /// prove nothing. A bush that was picked leaves a timestamp that
    /// nothing can absorb.
    @Test func tappingTakesTheTappedPointAndNotWhateverIsInReachNow() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        let points = forage(on: terrain)
        let spring = try #require(points.first { $0.kind == .spring })
        let bush = try #require(points.first { $0.kind == .berries })

        // Frame one: standing at the spring, so "Drink" is what the button
        // offers and what the player presses.
        engine.player.place(x: spring.x, z: spring.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.driver.offer?.id == spring.id)

        engine.ask(.take(spring))

        // …and then they drift onto a bush before the next frame is drawn.
        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 2)

        // The bush really was in reach, so the take had something to
        // wrongly substitute — without this the test could pass for the
        // uninteresting reason that nothing was reachable at all.
        #expect(engine.driver.offer?.id == bush.id)

        // And it was not picked. The player asked for the spring; the
        // spring is gone; nothing happens.
        #expect(engine.driver.pickedAt.isEmpty)
    }

    /// The other half of the same wiring: when the player has NOT moved,
    /// the tap must still go through. A "fix" that simply stopped taking
    /// anything would pass the test above and fail this one.
    @Test func tappingWhatIsStillInReachTakesIt() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })

        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.driver.offer?.id == bush.id)

        engine.ask(.take(bush))
        engine.renderer(renderer, updateAtTime: 2)

        #expect(engine.driver.pickedAt[bush.id] != nil)
    }

    /// **A picked bush has to actually vanish.**
    ///
    /// The node and its id map were built for this once and nothing ever
    /// called them, which no suite noticed because the scene layer
    /// deliberately had no tests of its own — the reasoning being that it
    /// only draws facts the rules already pin. That reasoning is sound for
    /// *what a bush looks like* and wrong for *whether it is drawn at all*:
    /// nothing in `Rules/` can tell you the picture went missing. On an
    /// island with no meters, a bush that sits there for fifteen minutes
    /// while the action button silently refuses to appear is not a cosmetic
    /// bug, it is unexplainable.
    @Test func aPickedBushDisappearsAndComesBackWhenItRegrows() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        #expect(engine.forageNodes.isHidden(id: bush.id) == false)

        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        engine.ask(.take(bush))
        engine.renderer(renderer, updateAtTime: 2)

        #expect(engine.driver.pickedAt[bush.id] != nil)
        #expect(engine.forageNodes.isHidden(id: bush.id) == true)

        // And it comes back on its own. Availability is derived from a
        // timestamp, not stored (F2/F5), so regrowth fires no event — which
        // is exactly why this is reconciled every frame rather than hung
        // off the take.
        engine.forageNodes.reconcile(
            pickedAt: engine.driver.pickedAt,
            now: Date().addingTimeInterval(ForageField.regrowthSeconds + 1))
        #expect(engine.forageNodes.isHidden(id: bush.id) == false)
    }

    /// **Everything the player is shown reaches them through one line.**
    ///
    /// The frost, the button, the card and the blackout are all drawn from what
    /// the engine reports. Delete the report and the game is silently a walking
    /// simulator that can never end — with everything else here still passing,
    /// because the tests above ask the driver directly.
    @Test func whatHappensOnTheIslandReachesTheGame() async throws {
        let terrain = try island()
        let renderer = frames(), heard = Heard()
        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        let engine = makeEngine(terrain, camp: try camp(), heard: heard)

        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        engine.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: 100,
                                dt: 1_800, isNight: false, now: Date())
        engine.renderer(renderer, updateAtTime: 2)
        await landed()

        #expect(heard.last.action == .take(bush))
        #expect(heard.last.needs == IslandReport.rounded(engine.driver.state))
        #expect(heard.last.needs.water < 0.5)
        #expect(heard.last.isPlaying)
    }

    /// **And only when there is something to say.** What it says is drawn from
    /// SwiftUI's side, thirty times a second if it is let: a report on every
    /// frame lays the whole interface out again on every frame.
    @Test func nothingIsReportedWhenNothingHasHappened() async throws {
        let terrain = try island()
        let renderer = frames(), heard = Heard()
        let engine = makeEngine(terrain, camp: try camp(), heard: heard)
        for frame in 1...60 { engine.renderer(renderer, updateAtTime: Double(frame) / 30) }
        await landed()

        #expect(!heard.reports.isEmpty)
        #expect(heard.reports.count < 8, "\(heard.reports.count) reports in two seconds of standing still")
        #expect(zip(heard.reports, heard.reports.dropFirst()).allSatisfy { $0 != $1 })
    }

    /// Rounded *up*: what is nearly nothing must not be reported as nothing,
    /// because nothing is dead.
    @Test func whatIsLeftOfANeedIsNeverReportedAsNoneWhileThereIsAny() {
        let nearly = IslandReport.rounded(SurvivalState(warmth: 0.0001, water: 0.4321, food: 1))
        #expect(nearly.warmth > 0)
        #expect(!nearly.isDead)
        #expect(abs(nearly.water - 0.44) < 0.000_001)
        #expect(nearly.food == 1)
        #expect(IslandReport.rounded(SurvivalState(warmth: 0, water: 1, food: 1)).isDead)
    }

    // MARK: - Before anybody is playing

    /// Runs frames one after another, at the pace the screen asks for them.
    private func run(_ engine: IslandEngine, for seconds: Double, from start: TimeInterval, renderer: SCNRenderer) {
        for frame in 0...Int(seconds * 30) { engine.renderer(renderer, updateAtTime: start + Double(frame) / 30) }
    }

    /// **The title is a picture of the island and not a game of it.** Left on the
    /// table for an hour, it must not have starved anybody; and a thumb resting
    /// on it must not have walked them into the sea.
    @Test func nobodyMovesOrGoesHungryBehindTheTitle() async throws {
        let terrain = try island()
        let renderer = frames(), heard = Heard()
        let engine = makeEngine(terrain, camp: try camp(), opening: .title, heard: heard)
        let stood = SIMD2(engine.player.worldX, engine.player.worldZ)

        engine.write { $0.input = SIMD2(0, 1) }
        engine.ask(.build)
        run(engine, for: 20, from: 1, renderer: renderer)
        await landed()

        #expect(engine.driver.state == .rested)
        #expect(SIMD2(engine.player.worldX, engine.player.worldZ) == stood)
        #expect(engine.fires.count == 1)
        #expect(!heard.last.isPlaying)
        #expect(heard.last.action == nil)
        // And it stays the hour it was drawn for.
        #expect(abs(heard.last.hour - Cinema.titleHour) < 0.01)
    }

    /// **Setting foot on the island is what starts the day.** It starts when the
    /// camera gets to the player and not when they pressed the button, or the
    /// first seconds of every morning would be spent on the way there.
    @Test func theDayBeginsAtDawnWhenTheCameraArrives() async throws {
        let terrain = try island()
        let renderer = frames(), heard = Heard()
        let engine = makeEngine(terrain, camp: try camp(), opening: .title, heard: heard)
        // A clock of its own, as fast as the frames are: this one spends a minute
        // looking at the title.
        var now = Date(), time: TimeInterval = 1
        engine.wallClock = { now }
        func go(_ seconds: Double) {
            for _ in 0..<Int(seconds * 30) {
                now += 1.0 / 30
                time += 1.0 / 30
                engine.renderer(renderer, updateAtTime: time)
            }
        }
        go(60)
        let before = engine.clock.startedAt
        #expect(engine.clock.timeOfDay(at: now) > 0.04)

        engine.write { $0.framing = .follow; $0.glide = 2 }
        go(1.5)
        await landed()
        #expect(!heard.last.isPlaying, "still on the way")
        #expect(heard.last.hour > Cinema.titleHour, "the night goes by on the way")
        #expect(engine.clock.startedAt == before)

        go(1)
        await landed()
        #expect(heard.last.isPlaying)
        #expect(engine.clock.timeOfDay(at: now) < 0.001, "it began when they got there")
        #expect(heard.last.hour < 0.01)
    }

    /// Going back to the title ends the session, wherever they had got to.
    @Test func leavingPutsWhoeverItWasBackAtTheirFire() throws {
        let terrain = try island()
        let renderer = frames(), camp = try camp()
        let engine = makeEngine(terrain, camp: camp)
        engine.renderer(renderer, updateAtTime: 1)
        engine.player.place(x: terrain.landing.x + 40, z: terrain.landing.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1.03)

        engine.write { $0.framing = .title; $0.glide = 0 }
        engine.renderer(renderer, updateAtTime: 1.06)
        #expect(!engine.cinema.isPlaying)
        #expect(isBeside(terrain.landing.x, terrain.landing.z, engine.player))
    }

    /// Whoever has gone down stays down: no walking, and nothing on the button.
    @Test func somebodyWhoHasGoneOutGoesNowhere() async throws {
        let terrain = try island()
        let renderer = frames(), heard = Heard()
        let engine = makeEngine(terrain, camp: try camp(), heard: heard)
        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(heard.last.action == .take(bush))

        engine.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        engine.write { $0.input = SIMD2(0, 1) }
        run(engine, for: 1, from: 1.1, renderer: renderer)
        await landed()

        #expect(heard.last.needs.isDead)
        #expect(heard.last.action == nil)
        #expect(hypot(engine.player.worldX - bush.x, engine.player.worldZ - bush.z) < 0.01)
    }

    /// **Time you spent away is not a night you lived through.**
    ///
    /// The needs already refuse to charge for a backgrounded gap, because
    /// they are stepped by a capped `dt`. The day has to refuse too, or F3
    /// — "night runs only while someone is playing" — holds for hunger and
    /// thirst and quietly fails for nightfall, which is the one that
    /// doubles your warmth drain.
    @Test func timeSpentAwayDoesNotAdvanceTheDay() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        var today = Date()
        engine.wallClock = { today }
        engine.renderer(renderer, updateAtTime: 1)
        let before = engine.clock.startedAt

        // A ninety-second gap: the phone rang.
        today += 90
        engine.renderer(renderer, updateAtTime: 91)

        // All of it was skipped except the one capped frame that was
        // actually simulated, so the day advanced by 0.1s of play rather
        // than by a minute and a half of not playing.
        let skipped = engine.clock.startedAt.timeIntervalSince(before)
        #expect(abs(skipped - (90 - IslandEngine.maxFrameSeconds)) < 0.0001)

        // And an hour in a pocket, which SceneKit knows nothing about: its clock
        // stands still while the phone is asleep.
        today += 3600
        engine.renderer(renderer, updateAtTime: 91.02)
        let slept = engine.clock.startedAt.timeIntervalSince(before) - skipped
        #expect(abs(slept - (3600 - 0.02)) < 0.0001)

        // Nor does putting the phone's clock back give any of the day back. Not
        // by an hour, which is three whole days here and would look the same.
        let hour = engine.clock.timeOfDay(at: today)
        today -= 1000
        engine.renderer(renderer, updateAtTime: 91.04)
        #expect(abs(engine.clock.timeOfDay(at: today) - hour) < 0.001)
    }

    /// The waves run on the seconds since the island was made. Run on SceneKit's
    /// own clock they start wherever the phone's has got to, and a big enough
    /// number has to be cut down now and then, which is a jump in the sea.
    @Test func theWavesStartWhenTheIslandDoes() throws {
        let engine = try makeEngine(try island()), renderer = frames()
        func clock() throws -> Float {
            let water = engine.scene.rootNode.childNodes { node, _ in node.geometry?.firstMaterial?.shaderModifiers?[.fragment] == Shaders.sea }
            let sea = try #require(water.first?.geometry?.firstMaterial)
            return Float(try #require(sea.value(forKey: "seaShape") as? NSValue).scnVector4Value.w)
        }
        engine.renderer(renderer, updateAtTime: 700_000)
        #expect(try clock() == 0)
        for frame in 1...30 { engine.renderer(renderer, updateAtTime: 700_000 + Double(frame) / 30) }
        #expect(abs(try clock() - 1) < 0.001)
    }

    /// Plants are pulled up where a spring comes out of the ground. What is not
    /// drawn must not be walked into.
    @Test func nothingIsLeftStandingInASpring() throws {
        let engine = try makeEngine(try island())
        let grown = IslandThings.load(.farshore02, from: .module).filter { $0.girth > 0 }
        let left = ForageField.cleared(grown, for: engine.forage)
        let pulled = grown.filter { thing in !left.contains(thing) }
        #expect(!pulled.isEmpty, "or there is nothing here to get wrong")
        for thing in pulled { #expect(engine.obstacles.isClear(x: thing.x, z: thing.z, radius: 0.01)) }
        let tree = try #require(left.first)
        #expect(!engine.obstacles.isClear(x: tree.x, z: tree.z, radius: 0.01), "and what is drawn still is in the way")
    }

    /// The other half: an ordinary frame must NOT push the clock. A "fix"
    /// that advanced the start on every frame would freeze the day at dawn
    /// forever and still pass the test above.
    @Test func ordinaryFramesLetTheDayRun() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        engine.renderer(renderer, updateAtTime: 1)
        let before = engine.clock.startedAt

        for frame in 2...30 {
            engine.renderer(renderer, updateAtTime: 1 + Double(frame) / 30.0)
        }
        #expect(engine.clock.startedAt == before)
    }

    /// **"You woke at the fire, at dawn" is a promise the copy makes, so
    /// it is pinned exactly rather than approximately.**
    ///
    /// `wake` takes the moment rather than reading a clock, which is what
    /// lets this assert `startedAt == woke` instead of "some time near
    /// now". That matters: an engine's clock starts at construction, so
    /// a test that only checked "the clock reads dawn" milliseconds later
    /// would pass just as happily against a `wake` that never touched the
    /// clock at all — the exact shape of the three tests slice 1 shipped
    /// that could not fail.
    @Test func wakingPutsYouAtTheFireAtDawn() throws {
        let terrain = try island()
        let camp = try camp()
        let engine = makeEngine(terrain, camp: camp)

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        let startedWith = engine.clock.startedAt

        // Walk off, strip a bush, and die of it.
        engine.player.place(x: bush.x, z: bush.z, on: terrain)
        engine.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: 100,
                                dt: 1, isNight: false, now: Date())
        #expect(engine.driver.take(bush, now: Date()))
        engine.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: -100,
                                dt: 1_000_000, isNight: true, now: Date())
        #expect(engine.driver.state.isDead)

        let woke = Date()
        engine.wake(now: woke)

        // Dawn, to the instant.
        #expect(engine.clock.startedAt == woke)
        #expect(engine.clock.timeOfDay(at: woke) == 0)
        #expect(engine.clock.isNight(at: woke) == false)
        #expect(engine.clock.startedAt > startedWith)

        // At the fire, rested. The fire is a row in the store now, and home
        // is the oldest one there is — so that is what is read, not a second
        // copy of where the middle of the island is.
        let home = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(isBeside(home.x, home.z, engine.player))
        #expect(engine.driver.state == .rested)
        #expect(engine.driver.state.isDead == false)

        // **And the island is untouched.** The bush stays picked: dying is
        // not a way to farm a stripped patch back to full, and nothing the
        // player built or spent is refunded by it. Death costs the session
        // — the clock above — and nothing else (F3).
        #expect(engine.driver.pickedAt[bush.id] != nil)
    }

    /// The tap has to reach the engine, not just the method. A wake
    /// wired to nothing would leave every assertion above passing.
    @Test func tappingThroughTheBlackoutWakesYou() throws {
        let terrain = try island()
        let camp = try camp()
        let engine = makeEngine(terrain, camp: camp)
        let renderer = frames()

        let startedWith = engine.clock.startedAt
        engine.driver.step(playerX: 0, playerZ: 0, playerHeight: -100,
                                dt: 1_000_000, isNight: true, now: Date())
        #expect(engine.driver.state.isDead)

        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.driver.state.isDead)
        #expect(engine.clock.startedAt == startedWith)

        engine.ask(.wake)
        engine.renderer(renderer, updateAtTime: 2)

        #expect(engine.driver.state.isDead == false)
        #expect(engine.clock.startedAt > startedWith)
        let home = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(isBeside(home.x, home.z, engine.player))
    }

    /// **The fire at spawn has to reach the driver.** `ProximityRules` and
    /// `SurvivalDriver` each have their own suite and both are correct in
    /// isolation; what only a real engine can get wrong is the list of
    /// fires it builds its driver from. Hand it none — or put the fire
    /// anywhere but where the campfire is drawn — and every other suite stays
    /// green while the player can never warm up at the one fire on the
    /// island.
    ///
    /// The player is placed at the fire's ROW, not at `terrain.landing`: the
    /// row is where the fire is now — it is what the node is drawn from and
    /// what the driver is built from — so this ties the rules' fire to the
    /// one on screen rather than to a second copy of where the middle is.
    /// The node is asserted present for the same reason. Cooled off first,
    /// through the driver's own `step`, so there is room to warm back up.
    /// Two frames, because the first has no previous timestamp and charges
    /// for no time.
    @Test func theFireAtSpawnWarmsYouThroughARealEngine() throws {
        let terrain = try island()
        let camp = try camp()
        let engine = makeEngine(terrain, camp: camp)
        let renderer = frames()

        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = engine.driver.state.warmth
        #expect(cooled < 1)

        let spawn = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(engine.placementNodes.isPresent(id: spawn.id))
        engine.player.place(x: spawn.x, z: spawn.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        engine.renderer(renderer, updateAtTime: 2)
        #expect(engine.driver.state.warmth > cooled)
    }

    /// One tap is one take, however many frames pass afterwards. A request
    /// left sitting in the inbox must not be re-handled every frame for
    /// the rest of the session — which, on a spring that is
    /// never exhausted, would be an endless free drink.
    @Test func aTapIsHandledOnceAndNotOnEveryFrameAfterIt() throws {
        let terrain = try island()
        let engine = try makeEngine(terrain)
        let renderer = frames()

        let spring = try #require(forage(on: terrain).first { $0.kind == .spring })

        engine.player.place(x: spring.x, z: spring.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)

        // Drain first, so a wrongly repeated drink has somewhere to show
        // up — at full water the clamp at 1 would absorb it completely and
        // the test would prove nothing. Done through the driver's own
        // public `step` rather than a test-only hook, and in one call
        // because the render loop caps dt at 0.1 s: draining this far
        // through frames would take twelve thousand of them.
        engine.driver.step(playerX: spring.x, playerZ: spring.z, playerHeight: 100,
                                dt: 1_800, isNight: false, now: Date())
        let thirsty = engine.driver.state.water
        #expect(thirsty < 0.5)

        engine.ask(.take(spring))

        engine.renderer(renderer, updateAtTime: 2)
        let afterTheTake = engine.driver.state.water
        #expect(afterTheTake > thirsty)

        // Many more frames, no new tap. Water may only fall from here.
        for frame in 3...20 {
            engine.renderer(renderer, updateAtTime: TimeInterval(frame))
        }
        #expect(engine.driver.state.water < afterTheTake)
    }

    // MARK: - Placement

    /// **The slice, in one test.** Put a fire down, throw the engine
    /// away, build a new one against the SAME store — as relaunching the app
    /// does — and the fire is still there: drawn, and burning.
    ///
    /// Two things have to survive, and they fail separately. The *picture* —
    /// the node — comes back because the new engine reconciles from the
    /// store. The *fire* comes back only if the new engine's driver is
    /// built from the store's live set rather than from the spawn fire alone,
    /// which is a different line of code, and the one place a rebuilt island
    /// could look right and be wrong.
    @Test func aPlacedFireSurvivesTheEngineBeingRebuilt() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]

        let first = makeEngine(terrain, camp: camp)
        tapBuild(first, at: spot, on: terrain, renderer: renderer, frame: 1)

        // The spawn fire and the one just built. The built one's id is read
        // back from the store — it is the newest row — rather than threaded
        // out of the engine.
        let live = try camp.live()
        #expect(live.count == 2)
        let built = try #require(live.last)
        let builtID = built.id
        #expect(built.x == spot.x)
        #expect(built.z == spot.z)
        // Drawn on the frame it was built, not on the next launch.
        #expect(first.placementNodes.isPresent(id: builtID))

        // A fresh engine over the same store is what a relaunch is.
        let second = makeEngine(terrain, camp: camp)
        second.renderer(renderer, updateAtTime: 1)
        #expect(second.placementNodes.isPresent(id: builtID))

        // And it is burning: cooled off, then standing at it.
        second.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                           dt: 600, isNight: false, now: Date())
        let cooled = second.driver.state.warmth
        #expect(cooled < 1)
        second.player.place(x: spot.x, z: spot.z, on: terrain)
        second.renderer(renderer, updateAtTime: 2)
        second.renderer(renderer, updateAtTime: 3)
        #expect(second.driver.state.warmth > cooled)
    }

    /// **The spawn fire is a row, and it is written once.** A first launch
    /// finds an empty world and writes it at the middle of the island; every
    /// launch after finds it. Written on every launch, a week of play would
    /// leave seven fires stacked in one spot — and the cap of three, spent
    /// before the player had built anything.
    @Test func theSpawnFireIsWrittenOnceAndNotAgainWhenTheEngineIsRebuilt() throws {
        let terrain = try island()
        let camp = try camp()
        // A first launch finds nothing.
        #expect(try camp.rows().isEmpty)

        _ = makeEngine(terrain, camp: camp)
        let afterFirst = try camp.rows()
        let spawn = try #require(afterFirst.first)
        #expect(afterFirst.count == 1)
        #expect(spawn.kind == .campfire)
        #expect(spawn.x == terrain.landing.x)
        #expect(spawn.z == terrain.landing.z)

        // Relaunched twice, because finding it once could be luck. `rows()`
        // includes tombstones, so this also rules out a fire that was put out
        // and then quietly written again.
        _ = makeEngine(terrain, camp: camp)
        _ = makeEngine(terrain, camp: camp)
        #expect(try camp.rows().map(\.id) == [spawn.id])
    }

    /// **Put out is a tombstone, and the node going is not proof of it.**
    /// The scene reads exactly the same whether a row was marked or deleted
    /// outright, so the node and the live set can both agree the fire is gone
    /// while the one thing P21 cares about — that the row is still there for
    /// slice 6 to tell "I tore this down" from "I never heard of this" — has
    /// been lost. Only the store, read past its own live filter, can say.
    @Test func puttingOutAFireTombstonesItAndItsNodeDisappears() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawnID = try #require(live.first).id
        let builtID = try #require(live.last).id
        #expect(engine.placementNodes.isPresent(id: builtID))

        // Stand at the new fire and tap "Put it out".
        tapPutOut(engine, fire: builtID,
                  at: spot, on: terrain, renderer: renderer, frame: 10)

        // The picture and the live set agree it is gone, and the spawn fire
        // is not.
        #expect(engine.placementNodes.isPresent(id: builtID) == false)
        #expect(engine.placementNodes.isPresent(id: spawnID))
        #expect(try camp.live().map(\.id) == [spawnID])

        // And the row is still there, marked.
        let rows = try camp.rows()
        #expect(rows.count == 2)
        #expect(rows.first { $0.id == builtID }?.deletedAt != nil)
        #expect(rows.first { $0.id == spawnID }?.deletedAt == nil)
    }

    /// **The cap is enforced where the row is written.** The button stops
    /// offering a fire at the cap, but it was labelled from the frame before
    /// and nothing stops a stale tap arriving — so the handler asks the rules
    /// itself, and a refusal must leave no trace: no row, and no node.
    ///
    /// The fourth is attempted on perfectly good ground (`spots` guarantees
    /// it), so the cap is the only thing that can have refused it.
    @Test func buildingIsRefusedAtTheCapAndNoRowIsWritten() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spots = spots(on: terrain)
        let engine = makeEngine(terrain, camp: camp)

        // The spawn fire is the first.
        tapBuild(engine, at: spots[0], on: terrain, renderer: renderer, frame: 1)
        tapBuild(engine, at: spots[1], on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.rows().count == PlacementRules.maxCampfires)

        tapBuild(engine, at: spots[2], on: terrain, renderer: renderer, frame: 20)

        #expect(try camp.rows().count == PlacementRules.maxCampfires)
        #expect(try camp.live().count == PlacementRules.maxCampfires)
        #expect(engine.placementNodes.childNodes.count == PlacementRules.maxCampfires)
    }

    /// One tap is one fire, however many frames pass afterwards. A request left
    /// in the inbox must not be re-handled every frame for the rest of the
    /// session.
    ///
    /// The player walks on to somewhere just as good before the frames run:
    /// at the spot where the fire was built a replay would be refused anyway
    /// (it is too close to the fire it just built), which would hide the very
    /// bug this guards.
    @Test func aBuildTapIsHandledOnceAndNotOnEveryFrameAfterIt() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spots = spots(on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spots[0], on: terrain, renderer: renderer, frame: 1)
        #expect(try camp.rows().count == 2)

        engine.player.place(x: spots[1].x, z: spots[1].z, on: terrain)
        for frame in 10...20 {
            engine.renderer(renderer, updateAtTime: TimeInterval(frame))
        }

        #expect(try camp.rows().count == 2)
    }

    /// **Put out what was on the button, not whatever is in reach now.** The
    /// same bug `tappingTakesTheTappedPointAndNotWhateverIsInReachNow` guards
    /// for the forage verbs: the button is labelled from the frame the player
    /// saw, and the frame that handles the tap sees a fresher position.
    ///
    /// The player taps at the new fire and is standing at the spawn fire by
    /// the time the frame runs. Putting out the spawn fire would have been
    /// *allowed* — it is not the last — which is what makes this
    /// discriminating: nothing refuses it but the id on the request.
    @Test func puttingOutTakesTheFireThatWasTappedAndNotWhateverIsInReachNow() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawn = try #require(live.first)
        let built = try #require(live.last)
        let (spawnID, builtID) = (spawn.id, built.id)

        // The rules really would let the spawn fire go from where the player
        // will be standing — otherwise this proves nothing.
        let fires = [FirePosition(id: spawnID, x: spawn.x, z: spawn.z),
                     FirePosition(id: builtID, x: built.x, z: built.z)]
        #expect(PlacementRules.fireToPutOut(atX: spawn.x, z: spawn.z, fires: fires) == spawnID)

        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 10)
        engine.ask(.putOut(builtID))
        // …and then they are at the other fire before the next frame is drawn.
        engine.player.place(x: terrain.landing.x, z: terrain.landing.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 11)

        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(engine.placementNodes.isPresent(id: spawnID))
        #expect(engine.placementNodes.isPresent(id: builtID))
    }

    /// **The last fire cannot be put out**, and the handler is where that has
    /// to hold. Death wakes you at a fire; with none left there is nowhere to
    /// wake, and on an island with no meters the player could not even find
    /// out why. A stale tap, or a button that has not caught up, must not be
    /// able to do it.
    @Test func theLastFireCannotBePutOut() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let engine = makeEngine(terrain, camp: camp)
        let spawnID = try #require(try camp.live().first).id

        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 1)

        #expect(try camp.live().map(\.id) == [spawnID])
        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(engine.placementNodes.isPresent(id: spawnID))
    }

    /// **Warmth follows placement the moment it changes.** The driver is
    /// handed the live set whole, so a fire built mid-session warms you from
    /// the next step and one put out stops, on the next step after that.
    /// Either half failing is silent: the picture and the button would both
    /// be right, and the player would stand beside a fire that does nothing —
    /// or freeze beside one they put out.
    @Test func warmthFollowsPlacementAndRemovalOnTheNextFrame() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let builtID = try #require(try camp.live().last).id

        // Cool off away from every fire, then stand at the new one.
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = engine.driver.state.warmth
        #expect(cooled < 1)
        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 2)
        engine.renderer(renderer, updateAtTime: 3)
        #expect(engine.driver.state.warmth > cooled)

        // Put it out. The frame that handles the tap has already stepped with
        // the fire in the set, so warmth is read after it, and must fall from
        // there.
        engine.ask(.putOut(builtID))
        engine.renderer(renderer, updateAtTime: 4)
        #expect(try camp.live().count == 1)
        let atPutOut = engine.driver.state.warmth
        engine.renderer(renderer, updateAtTime: 5)
        engine.renderer(renderer, updateAtTime: 6)
        #expect(engine.driver.state.warmth < atPutOut)
    }

    /// **The button offers what the rules say, for where the player stands.**
    /// `PlacementRules.offer` has its own suite and is correct in isolation;
    /// what only a real engine can get wrong is what it is asked about —
    /// which fires, which position, which height. Hand it no fires and the
    /// lone spawn fire offers a second one on top of itself.
    @Test func theButtonOffersWhatTheRulesSayForWhereYouStand() async throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let heard = Heard()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp, heard: heard)

        // At the only fire: nothing to put out (it is the last), nothing to
        // build (it is too close).
        engine.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(heard.last.action == nil)

        // On good ground well clear of it: a fire.
        stand(engine, short: spot, on: terrain)
        engine.renderer(renderer, updateAtTime: 2)
        await landed()
        #expect(heard.last.action == .buildFire)

        // Build it. You are standing over it, and it is not the last, so the
        // button turns into the other verb on the very frame it is built.
        engine.ask(.build)
        engine.renderer(renderer, updateAtTime: 3)
        await landed()
        let builtID = try #require(try camp.live().last).id
        #expect(heard.last.action == .putOut(builtID, isOut: false))
    }

    /// **A session begins at your own camp**: the oldest fire still burning.
    /// That is the spawn fire unless you moved it — and if you did, the
    /// middle of the island has no fire any more, and a player set down
    /// there on the next launch would be cold and in the dark.
    @Test func aSessionBeginsAtTheOldestFireStillBurning() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawnID = try #require(live.first).id
        let builtID = try #require(live.last).id

        // Move camp: put out the fire at the middle of the island.
        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.live().map(\.id) == [builtID])

        let relaunched = makeEngine(terrain, camp: camp)
        #expect(isBeside(spot.x, spot.z, relaunched.player))
    }

    /// **Death returns you to the oldest fire, not the newest.**
    /// `PlacementRules.homeFire` is `fires.first`, which is right only
    /// because the order the store gives survives all the way to the driver
    /// and the engine. `wakingPutsYouAtTheFireAtDawn` has one fire, so
    /// first, last and "the middle of the island" are all the same place and
    /// it could not tell them apart; this has two.
    @Test func wakingPutsYouAtTheOldestFireNotTheNewest() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let spawnID = try #require(try camp.live().first).id

        // You are standing at the fire you just built. Die there.
        engine.wake(now: Date())
        #expect(isBeside(terrain.landing.x, terrain.landing.z, engine.player))

        // Move camp: put out the spawn fire, and the oldest left is the new
        // one. Die at the middle of the island this time.
        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 10)
        engine.wake(now: Date())
        #expect(isBeside(spot.x, spot.z, engine.player))
    }

    /// **They wake where they can stand.** Beside a camp at the edge of a cliff, one of the
    /// spots round the fire is on the cliff. From there they slid down the wall, and now and
    /// then onto a ledge that nobody gets off again.
    @Test(arguments: [SIMD2(338.0, 143.5), SIMD2(289.5, 96), SIMD2(455.5, 171.5)])
    func theyWakeWhereTheyCanStand(_ spot: SIMD2<Double>) throws {
        let terrain = try island(), camp = try camp()
        try seedFire(in: camp, id: UUID(), at: (x: spot.x, z: spot.y), createdAt: Date())
        let engine = makeEngine(terrain, camp: camp)
        for turn in 0..<16 {
            engine.wake(now: Date(), heading: Double(turn) * .pi / 8)
            #expect(isBeside(spot.x, spot.y, engine.player))
            #expect(LocomotionRules.canStand(atX: engine.player.worldX, z: engine.player.worldZ, on: terrain), "\(turn)")
        }
    }

    /// **Nobody is shut in at their own camp.** People could once walk up the cliffs, and may
    /// have left a fire on a ledge that there is no way off now, with nothing on it to eat or to
    /// drink. They wake at the next fire they have, and with no other at the landing.
    @Test(arguments: [SIMD2(298.5, 108.5), SIMD2(300, 116), SIMD2(465, 297)])
    func nobodyWakesAtACampTheyCannotLeave(_ ledge: SIMD2<Double>) throws {
        let terrain = try island(), camp = try camp(), landing = terrain.landing, other = spots(on: terrain)[0]
        try seedFire(in: camp, id: UUID(), at: (x: ledge.x, z: ledge.y), createdAt: Date(timeIntervalSince1970: 1_000))
        let engine = makeEngine(terrain, camp: camp)
        #expect(engine.fires.count == 1, "it still burns there")
        #expect(isBeside(landing.x, landing.z, engine.player), "(\(engine.player.worldX), \(engine.player.worldZ))")

        // Another fire of their own, and that is where they go from then on.
        tapBuild(engine, at: other, on: terrain, renderer: frames(), frame: 1)
        engine.wake(now: Date())
        #expect(isBeside(other.x, other.z, engine.player), "(\(engine.player.worldX), \(engine.player.worldZ))")
        #expect(isBeside(other.x, other.z, makeEngine(terrain, camp: camp).player))
    }

    /// **A row this build cannot name is not a fire.** A later build may
    /// write kinds this one has never heard of; they stay in the store and
    /// draw nothing — and must not warm you, count against the cap, or stop a
    /// fire being built beside them. Nor may they be mistaken for the spawn
    /// fire: an island holding only such rows still has no fire, and gets one.
    @Test func aRowThisBuildCannotNameIsNotAFire() async throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let heard = Heard()
        let spot = spots(on: terrain)[0]
        let stranger = try camp.store.place(kind: .unknown, x: spot.x, z: spot.z,
                                            worldID: camp.worldID, now: Date())
        let strangerID = stranger.id

        let engine = makeEngine(terrain, camp: camp, heard: heard)

        #expect(engine.placementNodes.isPresent(id: strangerID) == false)
        let rows = try camp.rows()
        #expect(rows.count == 2)
        #expect(rows.filter { $0.kind == .campfire }.count == 1)

        // Standing on it, a fire may still be built — it is neither a fire to
        // put out nor one to build too close to.
        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(heard.last.action == .buildFire)
    }

    /// **No store: playable, not placeable** (spec §8). The island loads, the
    /// one fire at spawn is where it always was and still keeps you warm —
    /// nothing dead-ends — and the button never offers a fire, because there
    /// is nowhere to write one down. A tap that arrives anyway does nothing
    /// and crashes nothing.
    @Test func withoutAStoreTheIslandStillHasItsFireAndNeverOffersToBuild() async throws {
        let terrain = try island()
        let renderer = frames()
        let heard = Heard()
        let spot = spots(on: terrain)[0]
        let engine = IslandEngine(terrain: terrain, store: nil, worldID: nil, isDressed: false) { heard.hear($0) }

        // The fire is drawn…
        #expect(engine.placementNodes.childNodes.count == 1)
        // …and it warms you: cooled off, then the first frames of a session,
        // which begins at the middle of the island.
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = engine.driver.state.warmth
        engine.renderer(renderer, updateAtTime: 1)
        engine.renderer(renderer, updateAtTime: 2)
        #expect(engine.driver.state.warmth > cooled)

        // On good ground, nothing is offered…
        stand(engine, short: spot, on: terrain)
        engine.renderer(renderer, updateAtTime: 3)
        await landed()
        #expect(heard.last.action == nil)

        // …and a stale tap changes nothing.
        engine.ask(.build)
        engine.renderer(renderer, updateAtTime: 4)
        #expect(engine.placementNodes.childNodes.count == 1)
    }

    /// **A save that fails draws no fire, and the verb stays on the button.**
    /// Slice 2's hardest-won lesson: a picture that disagrees with the rules
    /// is worse than a visible failure, because on an island with no meters
    /// the player has no way to find out. A fire that never reached the disk
    /// must not be drawn — and, because the rules' answer has not changed, the
    /// button still offers it, so the player can try again.
    ///
    /// Twice, because the clean-ups that were tried first for a refused write
    /// worked once and then stopped.
    @Test func aSaveThatFailsDrawsNoFireAndTheVerbStaysOnTheButton() async throws {
        let terrain = try island()
        let renderer = frames()
        let heard = Heard()
        let spot = spots(on: terrain)[0]
        let camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z)
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false) { heard.hear($0) }
        // The spawn fire was already in the store, so building the engine
        // wrote nothing, and the failures below are the first.
        #expect(engine.placementNodes.childNodes.count == 1)

        for attempt in 1...2 {
            tapBuild(engine, at: spot, on: terrain,
                     renderer: renderer, frame: TimeInterval(attempt * 10))
            await landed()

            #expect(engine.placementNodes.childNodes.count == 1)
            #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
            #expect(heard.last.action == .buildFire)
        }
    }

    /// **Every fire brightens after dark, and one built after dark is lit.**
    /// The night is the whole reason a fire is worth building, and the light
    /// is applied from the render loop: drop the call and no fire changes
    /// between noon and midnight, with every rule still green. Built after
    /// the night call in the frame, a new fire would also sit at its daytime
    /// brightness until the next frame — so this builds one in the dark.
    @Test func everyFireBrightensAfterDarkIncludingOneBuiltAfterDark() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)

        // The middle of the night. Waking is how a session's clock is
        // restarted, from the moment it is given.
        engine.wake(now: Date().addingTimeInterval(-0.86 * SessionClock.dayLength))
        #expect(engine.clock.isNight(at: Date()))
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)

        // It has to catch first. The one that was there has been burning for hours.
        let home = try #require(engine.fires.first)
        func isHome(_ light: SIMD4<Float>) -> Bool { hypot(Double(light.x) - home.x, Double(light.z) - home.z) < 0.5 }
        let first = engine.placementNodes.lights
        #expect(try #require(first.first { !isHome($0) }).w < (try #require(first.first(where: isHome))).w * 0.4)
        run(engine, for: 3, from: 1.2, renderer: renderer)

        let atNight = engine.placementNodes.lights
        #expect(engine.fires.count == 2 && atNight.count == 2)
        // The flames are over the stones, whatever the wind does with them.
        for fire in engine.fires {
            #expect(atNight.contains { hypot(Double($0.x) - fire.x, Double($0.z) - fire.z) < 0.15
                && (0.5...1.1).contains(Double($0.y) - terrain.height(atX: fire.x, z: fire.z)) })
        }

        // And that is brighter than the same fire at noon.
        let byDay = try makeEngine(terrain)
        byDay.wake(now: Date().addingTimeInterval(-0.36 * SessionClock.dayLength))
        byDay.renderer(renderer, updateAtTime: 1)
        let dayLight = try #require(byDay.placementNodes.lights.first)
        // Twice as bright and more, both of them: a flicker is a few parts in a
        // hundred, and is not what this is about.
        #expect(atNight.allSatisfy { $0.w > dayLight.w * 2 })
    }

    /// With a menu open the island stands still, and so does a fire that has only just
    /// begun to burn. It goes on from there afterwards.
    @Test func aFireGoesOnCatchingWhereItWasLeft() throws {
        let terrain = try island(), renderer = frames(), engine = makeEngine(terrain, camp: try camp()), spot = spots(on: terrain)[0]
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let home = try #require(engine.fires.first)
        /// How much of a fire it is, beside the one that has been burning for hours.
        func share() throws -> Float {
            let lights = engine.placementNodes.lights, isHome = { (light: SIMD4<Float>) in hypot(Double(light.x) - home.x, Double(light.z) - home.z) < 0.5 }
            return try #require(lights.first { !isHome($0) }).w / (try #require(lights.first(where: isHome))).w
        }
        run(engine, for: 0.3, from: 1.1, renderer: renderer)
        #expect(try share() < 0.4)
        // Half a minute of looking at something else.
        engine.renderer(renderer, updateAtTime: 31.5)
        #expect(try share() < 0.4)
        run(engine, for: 3, from: 31.5, renderer: renderer)
        #expect(try share() > 0.7)
    }

    /// Everything that grows makes way for a fire except what they live on. A bush of
    /// which nothing is left but the berries in the air, or a fire with its feet in the
    /// water, is nothing that anybody asked for.
    @Test(arguments: [ForagePoint.Kind.berries, .spring]) func noFireIsLaidOnWhatTheyLiveOn(_ kind: ForagePoint.Kind) throws {
        let terrain = try island(), renderer = frames(), engine = makeEngine(terrain, camp: try camp()), home = try #require(engine.fires.first)
        engine.renderer(renderer, updateAtTime: 1)
        func height(_ x: Double, _ z: Double) -> Double { terrain.height(atX: x, z: z) }
        /// Whether nothing else is wrong with laying one there.
        func isOpen(_ x: Double, _ z: Double) -> Bool {
            height(x, z) > terrain.definition.seaLevel + 0.5 && hypot(height(x + 1, z) - height(x - 1, z), height(x, z + 1) - height(x, z - 1)) < 0.4
                && engine.obstacles.isClear(x: x, z: z, radius: FireKit.radius + 0.1) && hypot(x - home.x, z - home.z) > PlacementRules.minimumFireSpacing
        }
        var frame = 2.0, tried = 0
        /// Asks for a fire from there, looking that way. Whether there was one.
        func isLaid(x: Double, z: Double, facing: Double) -> Bool {
            engine.player.place(x: x, z: z, facing: facing, on: terrain)
            engine.renderer(renderer, updateAtTime: frame)
            engine.ask(.build)
            engine.renderer(renderer, updateAtTime: frame + 0.1)
            frame += 1
            return engine.fires.count > 1
        }
        // Just too far off to reach it, so that the button has a fire to offer.
        let away = ProximityRules.reachDistance + 0.1
        look: for point in engine.forage where point.kind == kind {
            for turn in stride(from: 0.0, to: 6.2, by: 0.4) {
                let x = point.x - sin(turn) * away, z = point.z - cos(turn) * away, aside = turn + .pi / 2
                guard engine.obstacles.isClear(x: x, z: z, radius: Obstacles.body), ProximityRules.reachable(from: (x: x, z: z), among: engine.forage) == nil,
                      isOpen(x + sin(turn) * BuildSpot.ahead, z + cos(turn) * BuildSpot.ahead),
                      isOpen(x + sin(aside) * BuildSpot.ahead, z + cos(aside) * BuildSpot.ahead) else { continue }
                tried += 1
                #expect(!isLaid(x: x, z: z, facing: turn), "\(kind) \(point.id), from \(turn)")
                guard engine.fires.count == 1 else { return }
                if tried == 6 {
                    #expect(isLaid(x: x, z: z, facing: aside), "with their back half turned to it, there is room")
                    break look
                }
            }
        }
        #expect(tried == 6, "or there was nowhere to try it")
    }

    /// On a hillside the logs would roll out of it.
    @Test func noFireIsLaidOnAHillside() throws {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * 0.5 }, renderer = frames(), engine = try makeEngine(terrain)
        /// Asks for one looking uphill, from where there is nothing to eat in reach. Whether there was one.
        func isLaid(atX x: Double, frame: Double) throws -> Bool {
            let z = try #require(stride(from: 8.0, through: 56, by: 1).first { z in
                [x, x + BuildSpot.ahead].allSatisfy { ProximityRules.reachable(from: (x: $0, z: z), among: engine.forage) == nil }
            })
            let before = engine.fires.count
            engine.player.place(x: x, z: z, facing: .pi / 2, on: terrain)
            engine.renderer(renderer, updateAtTime: frame)
            engine.ask(.build)
            engine.renderer(renderer, updateAtTime: frame + 0.1)
            return engine.fires.count > before
        }
        #expect(try !isLaid(atX: 50, frame: 1))
        #expect(try isLaid(atX: 10, frame: 2), "on the level there is room")
    }

    /// Put out, it lights nothing.
    @Test func aFireThatIsOutThrowsNoLight() throws {
        let terrain = try island(), renderer = frames(), engine = makeEngine(terrain, camp: try camp(), isDressed: true), spot = spots(on: terrain)[0]
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let built = try #require(engine.fires.last), lit = try told(ground(engine)).fires
        #expect(lit.count == 2 && Set(lit) == Set(engine.placementNodes.lights))
        #expect(hypot(Double(lit[0].x) - built.x, Double(lit[0].z) - built.z) < 0.15, "the one they are standing at, first")
        tapPutOut(engine, fire: built.id, at: spot, on: terrain, renderer: renderer, frame: 2)
        let left = try told(ground(engine)).fires, home = try #require(engine.fires.first)
        #expect(left.count == 1 && engine.fires.count == 1)
        #expect(hypot(Double(left[0].x) - home.x, Double(left[0].z) - home.z) < 0.15)
    }

    /// Whatever the sky lights, the fires light. One plant that is left out is a
    /// black hole in the grass beside them.
    @Test func nothingBesideAFireIsLeftInTheDark() throws {
        let engine = makeEngine(try island(), camp: try camp(), isDressed: true)
        engine.renderer(frames(), updateAtTime: 1)
        var materials: [ObjectIdentifier: SCNMaterial] = [:]
        engine.scene.rootNode.enumerateHierarchy { node, _ in
            let shapes = [node.geometry].compactMap { $0 }, all = shapes + shapes.flatMap { $0.levelsOfDetail ?? [] }.compactMap(\.geometry)
            let water = [Shaders.sea, Shaders.pool]
            for material in all.flatMap(\.materials) where material.lightingModel != .constant || water.contains(material.shaderModifiers?[.fragment] ?? "") {
                materials[ObjectIdentifier(material)] = material
            }
        }
        // Ground, grass, leaves, bark, stones, water, somebody: a dozen and more.
        #expect(materials.count > 14)
        for material in materials.values { #expect(try told(material).fires.count == 1, "\(material.name ?? "one without a name")") }
    }

    /// Nothing grows in a fire, from the frame it is there to the frame it is not.
    @Test func theGrassKnowsWhereTheFiresAre() throws {
        let terrain = try island(), renderer = frames(), engine = makeEngine(terrain, camp: try camp(), isDressed: true), spot = spots(on: terrain)[0]
        let grass = try #require(engine.scene.rootNode.childNodes { node, _ in node.geometry?.firstMaterial?.shaderModifiers?[.geometry] == Shaders.bladeShape }
            .first?.geometry?.firstMaterial)
        func isBare(_ fire: FirePosition) throws -> Bool {
            let columns = simd_float4x4(try #require(grass.value(forKey: "meadowBare") as? NSValue).scnMatrix4Value).columns
            return [columns.0, columns.1, columns.2, columns.3].contains { hypot(Double($0.x) - fire.x, Double($0.y) - fire.z) < 0.01 && Double($0.z) >= FireKit.radius }
        }
        engine.renderer(renderer, updateAtTime: 1)
        let home = try #require(engine.fires.first)
        #expect(try isBare(home))
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 2)
        let built = try #require(engine.fires.last)
        #expect(built != home)
        #expect(try isBare(built) && isBare(home))
        tapPutOut(engine, fire: built.id, at: spot, on: terrain, renderer: renderer, frame: 3)
        #expect(try !isBare(built) && isBare(home))
    }

    /// Whoever is playing keeps the light of the fire off what is behind them, as
    /// high up as their head is just now, and never off themselves.
    @Test func thePlayerStandsInTheLight() throws {
        let engine = makeEngine(try island(), camp: try camp(), isDressed: true), renderer = frames(), player = engine.player
        engine.renderer(renderer, updateAtTime: 1)
        let person = try #require(player.person), standing = try told(ground(engine)).body
        #expect(simd_distance(SIMD3(standing.x, standing.y, standing.z), player.simdWorldPosition) < 0.01)
        #expect((1.6...1.9).contains(standing.w))
        #expect(!person.materials.isEmpty)
        for material in person.materials {
            let own = try told(material)
            #expect(own.body == .zero && own.fires.count == 1)
        }
        person.perform(.tend)
        for frame in 1...45 { engine.renderer(renderer, updateAtTime: 1 + Double(frame) / 30) }
        #expect(try told(ground(engine)).body.w < standing.w - 0.4)
    }

    /// Whoever they were before is let go of, and not lit for the rest of the game.
    @Test func whoTheyWereBeforeIsForgotten() async throws {
        let engine = makeEngine(try island(), camp: try camp(), isDressed: true), renderer = frames()
        engine.renderer(renderer, updateAtTime: 1)
        weak var before = engine.player.person?.materials.first
        #expect(before != nil)
        engine.become(.man)
        var time = 1.0
        while engine.player.person?.who == .woman, time < 400 {
            try await Task.sleep(for: .milliseconds(20))
            time += 1
            autoreleasepool { engine.renderer(renderer, updateAtTime: time) }
        }
        #expect(engine.player.person?.who == .man)
        // SceneKit holds on to what it was last told to draw until it has drawn.
        SCNTransaction.flush()
        #expect(before == nil)
        #expect(try told(try #require(engine.player.person?.materials.first)).fires.count == 1)
    }

    // MARK: - Two devices, one fire

    // Why this section exists. These rows mirror to the player's own
    // CloudKit database, so one person's phone and iPad can both launch for
    // the first time before either has heard from the other. Each finds an
    // empty world and writes a spawn fire; CloudKit then merges the two rows
    // and, because `id` cannot be unique, keeps both. Everything below is
    // about that pair being *one fire* to every reader — and about a fire the
    // player builds *not* being treated the same way.

    /// Two devices: two stores that have never heard of each other, over the
    /// same world — which they are, because a world's id is derived from its
    /// island.
    private func twoDevices() throws -> (phone: Camp, tablet: Camp) {
        let phone = try camp()
        let tablet = try camp()
        #expect(phone.worldID == tablet.worldID)
        return (phone: phone, tablet: tablet)
    }

    /// A fire as some device wrote it, with an id and a moment of the test's
    /// choosing.
    private func seedFire(in camp: Camp, id: UUID, at spot: (x: Double, z: Double),
                          createdAt: Date) throws {
        try camp.store.place(kind: .campfire, x: spot.x, z: spot.z, worldID: camp.worldID,
                             id: id, now: createdAt)
    }

    /// What two first launches leave behind once sync has delivered each row to
    /// the other store: the spawn fire, twice. Same id, the middle of the
    /// island, written a few seconds apart.
    @discardableResult
    private func seedSpawnTwins(in camp: Camp, on terrain: Terrain) throws -> UUID {
        let id = FarshorePlacement.spawnFireID(worldID: camp.worldID)
        try seedFire(in: camp, id: id, at: terrain.landing,
                     createdAt: Date(timeIntervalSince1970: 1_000))
        try seedFire(in: camp, id: id, at: terrain.landing,
                     createdAt: Date(timeIntervalSince1970: 1_005))
        return id
    }

    /// **Two first launches converge on one spawn fire.** Mirrors
    /// `theWorldIdIsTheSameOnEveryDeviceThatCreatesIt`, one level down: that
    /// test is why both devices agree which world they are in; this is why
    /// they agree which fire is the spawn fire.
    ///
    /// Each device wrote a row of its own — asserted, because two engines
    /// over one store would also "agree", and prove nothing — and the rows
    /// carry one id, derived from the world.
    @Test func twoIndependentFirstLaunchesWriteTheSameSpawnFire() throws {
        let terrain = try island()
        let (phone, tablet) = try twoDevices()

        _ = makeEngine(terrain, camp: phone)
        _ = makeEngine(terrain, camp: tablet)

        let onPhone = try #require(try phone.rows().first)
        let onTablet = try #require(try tablet.rows().first)
        #expect(try phone.rows().count == 1)
        #expect(try tablet.rows().count == 1)
        #expect(onPhone.createdAt != onTablet.createdAt)

        #expect(onPhone.id == onTablet.id)
        #expect(onPhone.id == FarshorePlacement.spawnFireID(worldID: phone.worldID))
    }

    /// **The whole bug, end to end**, with no row seeded by hand: two first
    /// launches, then the merge as CloudKit does it — each device's row handed
    /// to a store that keeps both — and what a launch over the merged store
    /// finds. One fire, not two, and nothing was written to make it so.
    @Test func twoDevicesThatBothWroteTheSpawnFireShowOneFireOnceTheyMerge() throws {
        let terrain = try island()
        let (phone, tablet) = try twoDevices()
        _ = makeEngine(terrain, camp: phone)
        _ = makeEngine(terrain, camp: tablet)

        let merged = try camp()
        for row in try phone.rows() + tablet.rows() {
            try merged.store.place(kind: row.kind, x: row.x, z: row.z, worldID: merged.worldID,
                                   id: row.id, now: row.createdAt)
        }
        // The merge kept both: that is the premise, and what the rest answers.
        #expect(try merged.live().count == 2)

        let engine = makeEngine(terrain, camp: merged)

        let spawnID = FarshorePlacement.spawnFireID(worldID: merged.worldID)
        #expect(engine.fires.map(\.id) == [spawnID])
        #expect(engine.placementNodes.childNodes.count == 1)
        #expect(try merged.rows().count == 2)
    }

    /// **A fire the player builds does not converge.** Two people each build a
    /// fire at the same spot on their own device, and those are two fires: the
    /// spot, the world and the moment are all the same and the ids still
    /// differ.
    ///
    /// This is the test that stops the spawn fire's fix being "improved" by
    /// deriving *every* placement's id. A derived id for a built fire would
    /// fold the second into the first; and one derived from the spot would also
    /// hand a fire rebuilt where one was put out the id of its own tombstone —
    /// see `aFireRebuiltWhereOneWasPutOutIsANewRow`.
    @Test func aBuiltFireDoesNotConvergeAcrossDevices() throws {
        let terrain = try island()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let (phone, tablet) = try twoDevices()
        let onPhone = makeEngine(terrain, camp: phone)
        let onTablet = makeEngine(terrain, camp: tablet)

        tapBuild(onPhone, at: spot, on: terrain, renderer: renderer, frame: 1)
        tapBuild(onTablet, at: spot, on: terrain, renderer: renderer, frame: 1)

        // The built fire is the one standing at the spot. Found by where it
        // stands, not by "the row that is not the spawn fire", so that this
        // test says nothing about how the spawn fire is named.
        let builtOnPhone = try phone.rows().filter { $0.x == spot.x && $0.z == spot.z }
        let builtOnTablet = try tablet.rows().filter { $0.x == spot.x && $0.z == spot.z }
        // Each really built one, at the very same place…
        #expect(builtOnPhone.count == 1)
        #expect(builtOnTablet.count == 1)
        // …and they are two fires.
        #expect(builtOnPhone.first?.id != builtOnTablet.first?.id)
    }

    /// **A fire rebuilt where one was put out is a new row** (P21). What was
    /// torn down stays torn down, and rebuilding costs nothing because it is a
    /// new id. An id derived from where a fire stands would give the new fire
    /// the tombstone's own.
    @Test func aFireRebuiltWhereOneWasPutOutIsANewRow() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)

        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let firstID = try #require(try camp.live().last).id
        tapPutOut(engine, fire: firstID,
                  at: spot, on: terrain, renderer: renderer, frame: 10)
        #expect(engine.placementNodes.isPresent(id: firstID) == false)

        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 20)
        let secondID = try #require(try camp.live().last).id

        #expect(secondID != firstID)
        // The spawn fire, the one put out, and the one built after it.
        #expect(Set(try camp.rows().map(\.id)).count == 3)
        #expect(engine.placementNodes.isPresent(id: secondID))
    }

    /// **Rows that share an id collapse on read, to the oldest — on every
    /// device.** Each store holds both rows; each island has one fire, and it
    /// is the older copy. That is read off the list the rules are handed,
    /// because the nodes dedupe by id and home is only ever the first fire, so
    /// with two rows for one fire both of those look right with no collapse at
    /// all.
    ///
    /// The copies differ in position so the winner can be told apart. The phone
    /// received the older one first and the tablet the newer one, so neither
    /// insertion order nor fetch order is what picks the winner. Reading
    /// repairs nothing: both rows are still there afterwards.
    @Test func rowsSharingAnIdCollapseToTheOldestOnRead() throws {
        let terrain = try island()
        let middle = terrain.landing
        let (phone, tablet) = try twoDevices()
        let id = FarshorePlacement.spawnFireID(worldID: phone.worldID)
        let oldest = (x: middle.x + 4, z: middle.z)
        let newest = (x: middle.x - 4, z: middle.z)
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        try seedFire(in: phone, id: id, at: oldest, createdAt: earlier)
        try seedFire(in: phone, id: id, at: newest, createdAt: later)
        try seedFire(in: tablet, id: id, at: newest, createdAt: later)
        try seedFire(in: tablet, id: id, at: oldest, createdAt: earlier)
        #expect(try phone.live().count == 2)
        #expect(try tablet.live().count == 2)

        let onPhone = makeEngine(terrain, camp: phone)
        let onTablet = makeEngine(terrain, camp: tablet)

        let theOldest = [FirePosition(id: id, x: oldest.x, z: oldest.z)]
        #expect(onPhone.fires == theOldest)
        #expect(onTablet.fires == theOldest)
        #expect(onPhone.placementNodes.isPresent(id: id))
        #expect(onTablet.placementNodes.isPresent(id: id))
        for player in [onPhone.player, onTablet.player] {
            #expect(isBeside(oldest.x, oldest.z, player))
            #expect(!isBeside(newest.x, newest.z, player))
        }
        #expect(try phone.rows().count == 2)
        #expect(try tablet.rows().count == 2)
    }

    /// **Both devices keep the same copy.** Each collapses on its own, from
    /// the same two rows, handed over in whatever order its own store returns
    /// them — and when `createdAt` cannot choose (the same instant), only what
    /// the rows say may. The phone received the rows west-then-east and the
    /// tablet east-then-west; a rule that kept "whichever came first" would
    /// give each its own fire.
    @Test func bothDevicesKeepTheSameCopyWhateverOrderTheirStoresHoldThem() throws {
        let terrain = try island()
        let middle = terrain.landing
        let (phone, tablet) = try twoDevices()
        let id = FarshorePlacement.spawnFireID(worldID: phone.worldID)
        let west = (x: middle.x - 4, z: middle.z)
        let east = (x: middle.x + 4, z: middle.z)
        let instant = Date(timeIntervalSince1970: 1_000)
        try seedFire(in: phone, id: id, at: west, createdAt: instant)
        try seedFire(in: phone, id: id, at: east, createdAt: instant)
        try seedFire(in: tablet, id: id, at: east, createdAt: instant)
        try seedFire(in: tablet, id: id, at: west, createdAt: instant)

        let onPhone = makeEngine(terrain, camp: phone)
        let onTablet = makeEngine(terrain, camp: tablet)

        #expect(onPhone.fires.count == 1)
        #expect(onPhone.fires == onTablet.fires)
        // Which one is pinned, on purpose: devices on different builds must agree too.
        #expect(onPhone.fires == [FirePosition(id: id, x: west.x, z: west.z)])
    }

    /// **A fire stored twice counts once against the cap.** The spawn fire is
    /// the first of three, so two builds are what the cap allows — with the
    /// duplicate counted, the second would be refused on perfectly good ground
    /// and the player would be told "no" by a fire they cannot see twice.
    ///
    /// The third is refused too, by the real cap, and the spots are the ones
    /// `spots` guarantees are good ground.
    @Test func aDuplicatedSpawnRowCountsOnceAgainstTheCap() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spots = spots(on: terrain)
        let spawnID = try seedSpawnTwins(in: camp, on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        #expect(engine.fires.map(\.id) == [spawnID])

        tapBuild(engine, at: spots[0], on: terrain, renderer: renderer, frame: 1)
        tapBuild(engine, at: spots[1], on: terrain, renderer: renderer, frame: 10)

        // Three fires — the cap — in four rows.
        #expect(engine.fires.count == PlacementRules.maxCampfires)
        #expect(Set(engine.fires.map(\.id)).count == PlacementRules.maxCampfires)
        #expect(engine.placementNodes.childNodes.count == PlacementRules.maxCampfires)
        #expect(try camp.live().count == PlacementRules.maxCampfires + 1)

        tapBuild(engine, at: spots[2], on: terrain, renderer: renderer, frame: 20)

        #expect(try camp.live().count == PlacementRules.maxCampfires + 1)
        #expect(engine.fires.count == PlacementRules.maxCampfires)
    }

    /// **A fire stored twice goes out when it is put out.** Tombstone one copy
    /// and the other is still live, so the fire stays on the island, in the
    /// picture and in the rules, while the player is told it is out.
    ///
    /// There is a second fire to keep burning, because the last one cannot be
    /// put out. Both copies end up marked rather than deleted.
    @Test func puttingOutAFireStoredTwiceTombstonesEveryCopyAndTheNodeGoes() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let spawnID = try seedSpawnTwins(in: camp, on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let builtID = try #require(try camp.live().last).id
        #expect(builtID != spawnID)
        #expect(engine.placementNodes.isPresent(id: spawnID))

        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 10)

        #expect(engine.placementNodes.isPresent(id: spawnID) == false)
        #expect(try camp.live().contains { $0.id == spawnID } == false)
        #expect(try camp.live().map(\.id) == [builtID])
        #expect(engine.fires.map(\.id) == [builtID])
        #expect(engine.placementNodes.isPresent(id: builtID))
        // Marked, not deleted: both copies are still in the store.
        let copies = try camp.rows().filter { $0.id == spawnID }
        #expect(copies.count == 2)
        #expect(copies.allSatisfy { $0.deletedAt != nil })
    }

    /// **A fire stored twice is still the last fire.** `fireToPutOut` never
    /// offers the last one because death needs somewhere to wake; counted by
    /// row, a lone fire that two devices both wrote is "two", gets offered, and
    /// putting it out would leave an island with nothing burning at all.
    @Test func aFireStoredTwiceIsStillTheLastFireAndCannotBePutOut() async throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let heard = Heard()
        let spawnID = try seedSpawnTwins(in: camp, on: terrain)
        let engine = makeEngine(terrain, camp: camp, heard: heard)

        // At the fire, nothing is offered: nothing to put out, and too close to build.
        engine.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(heard.last.action == nil)

        // And a stale tap changes nothing.
        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(engine.placementNodes.isPresent(id: spawnID))
    }

    /// **A spawn fire written again is a fire like any other** — the edge
    /// `FarshorePlacement.spawnFireID` owns up to. Put the spawn fire out, then
    /// lose the second fire as well (from the other device, while this one was
    /// away: the store has no rule against it, only the button does). The next
    /// launch finds nothing burning and writes the spawn fire again, under the
    /// id it has always had, beside the row that is its own tombstone.
    ///
    /// That has to work: be drawn, be counted once, and — with a second fire
    /// beside it — go out when put out. Put out by looking up *one* row by id,
    /// it would find the tombstone first and leave the live one burning.
    @Test func aSpawnFireWrittenAgainAfterItWasPutOutIsAFireLikeAnyOther() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spots = spots(on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        let spawnID = FarshorePlacement.spawnFireID(worldID: camp.worldID)

        // Move camp: build a second fire, put the spawn fire out.
        tapBuild(engine, at: spots[0], on: terrain, renderer: renderer, frame: 1)
        let built = try #require(try camp.live().last)
        let builtID = built.id
        tapPutOut(engine, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.live().map(\.id) == [builtID])

        // The second fire goes too, and nothing is burning.
        try camp.store.remove(built, now: Date())
        #expect(try camp.live().isEmpty)

        let relaunched = makeEngine(terrain, camp: camp)
        #expect(relaunched.fires.map(\.id) == [spawnID])
        #expect(relaunched.placementNodes.isPresent(id: spawnID))
        #expect(try camp.rows().filter { $0.id == spawnID }.count == 2)

        tapBuild(relaunched, at: spots[1], on: terrain, renderer: renderer, frame: 20)
        tapPutOut(relaunched, fire: spawnID,
                  at: terrain.landing, on: terrain, renderer: renderer, frame: 30)

        #expect(relaunched.placementNodes.isPresent(id: spawnID) == false)
        #expect(try camp.live().contains { $0.id == spawnID } == false)
    }

    // MARK: - The render thread

    // Everything above drives frames from the main thread. SceneKit does not: it
    // calls `renderer(_:updateAtTime:)` on a thread of its own. And the island is
    // not built there either: `Game.load` opens the store and builds the engine on
    // a third, so that the loading screen can move. So the store is used by one
    // thread and then, for good, by another. That is serial, and it is not
    // confined to one thread, and SwiftData says of `ModelContext` only that it
    // "cannot be shared across concurrency contexts". These two tests are the
    // ones that hand the store over the way the app does.

    /// The container, store and engine the way the app builds them: the container
    /// on the main thread, on disk, with its own main context alive; the rest
    /// somewhere else, as `Game.load` does it — which reads the store and, on a
    /// first launch, writes the spawn fire.
    private func handedOver() async throws -> (camp: Camp, engine: IslandEngine) {
        let schema = Schema(FarshoreStore.models)
        let container = try oneAtATime { try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: try TemporaryStores.newStoreURL(),
                               cloudKitDatabase: .none)]) }
        _ = container.mainContext
        struct Built: @unchecked Sendable {
            let camp: Camp
            let engine: IslandEngine
        }
        let terrain = try island()
        let built = await Task.detached { () -> Built? in
            guard let opened = WorldStore.resolve(in: container, islandAsset: IslandDefinition.farshore02.assetName) else { return nil }
            return Built(camp: Camp(container: container, store: opened.store, worldID: opened.worldID),
                         engine: IslandEngine(terrain: terrain, store: opened.store, worldID: opened.worldID))
        }.value
        let ready = try #require(built)
        return (camp: ready.camp, engine: ready.engine)
    }

    /// **A store opened on one thread keeps working once only the render thread
    /// uses it.**
    ///
    /// A short session — walk, stand on good ground, build a fire, put it out —
    /// played entirely off the main thread. Then read back from the main thread
    /// through a context of its own, because the store will not show a tombstone.
    ///
    /// Run both ways `OffMainFrames` can be somewhere else: on one serial queue,
    /// and on a new thread for every frame, which is the worst a serial queue
    /// is allowed to do.
    ///
    /// **What passing establishes, and what it does not.** That the session works
    /// from another thread, one thread at a time. It cannot see a violation that
    /// corrupts rarely, and neither can the instruments: run against controls
    /// that deliberately broke the rule (Xcode 26.2, iOS 26.2 simulator, on the
    /// store as slice 3a had it, opened on the main thread),
    /// `-com.apple.CoreData.ConcurrencyDebug 1` and Thread Sanitizer each caught
    /// what they know about and said nothing about SwiftData's own contexts —
    /// not even while one context used by two queues at once was corrupting the
    /// heap. So the rule is a hard one: one thread at a time, and nothing else
    /// holds the store.
    ///
    /// **iOS 26.2 only**, while the floor is 17.0. SwiftData tolerating serial use
    /// from several threads is undocumented and may differ: treat these two as
    /// the tripwire on any other version.
    @Test(arguments: OffMainFrames.Kind.allCases)
    func aStoreOpenedElsewhereKeepsWorkingOnTheRenderThread(_ kind: OffMainFrames.Kind)
        async throws {
        let terrain = try island()
        let spot = spots(on: terrain)[0]
        let (camp, engine) = try await handedOver()
        let spawnID = FarshorePlacement.spawnFireID(worldID: camp.worldID)

        // Written while the engine was being built.
        #expect(try camp.rows().map(\.id) == [spawnID])

        let frames = OffMainFrames(kind)
        var clock: TimeInterval = 0
        /// One frame, on the render side. Reports the fires the engine
        /// holds afterwards, read there too: nothing is read from the main
        /// thread while a frame might be running.
        func frame(_ prepare: @escaping @Sendable () -> Void = {}) async -> [UUID] {
            clock += 0.1
            let now = clock
            return await frames.run {
                prepare()
                engine.renderer(SCNRenderer(device: nil, options: nil), updateAtTime: now)
                return engine.fires.map(\.id)
            }
        }

        // Ordinary frames first: nothing asked of the store.
        for _ in 0..<3 { _ = await frame { engine.write { $0.input = SIMD2(0, 1) } } }

        // Stand somewhere a fire may go — put there from the main thread, between
        // frames, because scene-graph methods are main-actor isolated and it is
        // the store that is under test, not the player — and ask for a fire. The
        // write, an insert and a save, happens on the render side, into a store
        // that thread did not open.
        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        _ = await frame()
        let built = await frame { engine.ask(.build) }
        #expect(built.count == 2)
        #expect(built.first == spawnID)
        let builtID = try #require(built.last)

        // Put it out: a fetch, a tombstone and a save, then the read-back that
        // `refresh()` does.
        let putOut = await frame { engine.ask(.putOut(builtID)) }
        #expect(putOut == [spawnID])

        // From the main thread, between frames: the scene agrees with the store,
        // and the store — read past its live filter, through a context of its
        // own — has the spawn fire burning and the built one marked, not
        // deleted.
        #expect(engine.placementNodes.isPresent(id: spawnID))
        #expect(engine.placementNodes.isPresent(id: builtID) == false)
        let rows = try camp.rows()
        #expect(rows.map(\.id) == [spawnID, builtID])
        #expect(rows[0].deletedAt == nil)
        #expect(rows[1].deletedAt != nil)

        // The frames really did run somewhere else — and for the second kind,
        // every one of them on a thread that had not touched the store before.
        let ran = frames.summary
        #expect(ran.onMain == false)
        switch kind {
        case .serialQueue: #expect(ran.threads >= 1)
        case .aNewThreadEveryFrame: #expect(ran.threads == ran.turns)
        }
    }

    /// **A save refused on the render thread leaves the store as it found it —
    /// and the context that replaces the one that failed is made there.**
    ///
    /// `WorldStore.commit` answers a failed save by replacing its context, and
    /// from the render loop that means a new `ModelContext` created on a thread
    /// that is not the one that opened the store, while the old one is dropped
    /// there. Twice, because the clean-ups
    /// tried first for a refused write worked once and then stopped.
    @Test(arguments: OffMainFrames.Kind.allCases)
    func aSaveRefusedOnTheRenderThreadLeavesTheStoreAsItFoundIt(_ kind: OffMainFrames.Kind)
        async throws {
        let terrain = try island()
        let spot = spots(on: terrain)[0]
        let camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z)
        nonisolated(unsafe) let store = camp.store
        let worldID = camp.worldID
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false)

        let frames = OffMainFrames(kind)
        var clock: TimeInterval = 0
        func frame(_ prepare: @escaping @Sendable () -> Void = {}) async
            -> (fires: [UUID], drawn: Int, stored: [UUID]) {
            clock += 0.1
            let now = clock
            return await frames.run {
                prepare()
                engine.renderer(SCNRenderer(device: nil, options: nil), updateAtTime: now)
                return (fires: engine.fires.map(\.id),
                        drawn: engine.placementNodes.childNodes.count,
                        stored: ((try? store.livePlacements(worldID: worldID)) ?? []).map(\.id))
            }
        }

        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        _ = await frame()
        for _ in 1...2 {
            let seen = await frame { engine.ask(.build) }
            // Nothing drawn, nothing counted, nothing waiting to be written:
            // the fire that was already there, and only that.
            #expect(seen.fires == [camp.seededID])
            #expect(seen.drawn == 1)
            #expect(seen.stored == [camp.seededID])
        }

        let ran = frames.summary
        #expect(ran.onMain == false)
        if kind == .aNewThreadEveryFrame { #expect(ran.threads == ran.turns) }
    }
}

/// A render loop that is not on the main thread — the thing every other test in
/// `IslandEngineTests` lacks.
///
/// **Two ways to be somewhere else, because a serial queue promises an order and
/// not a thread.** GCD may run successive blocks of one serial queue on
/// different threads, so "the render thread" is not necessarily one thread, and
/// a store shown to survive one other thread has not been shown to survive the
/// real thing. `.serialQueue` is what a delegate callback looks like;
/// `.aNewThreadEveryFrame` is the worst case that allows.
///
/// **Frames never overlap, here or in the app.** `run` is `async` and the main
/// thread is *free* while one is in flight, as it is in the app — it is not
/// parked in a wait, which would also hide a store that needed the main thread
/// to make progress. Anything a frame reads is read inside it and handed back
/// by value; the caller does not touch what the frame touches until `run`
/// returns, and the hand-offs in both directions are plain GCD, which Thread
/// Sanitizer models.
final class OffMainFrames: @unchecked Sendable {
    enum Kind: CaseIterable, CustomStringConvertible {
        case serialQueue
        case aNewThreadEveryFrame

        var description: String {
            switch self {
            case .serialQueue: "frames on one serial queue"
            case .aNewThreadEveryFrame: "frames on a new thread each"
            }
        }
    }

    private let kind: Kind
    private let queue = DispatchQueue(label: "farshore.test.render")
    private let lock = NSLock()
    private var turnCount = 0
    private var onMain = false
    /// Held, not just counted: a finished thread's identity can be reused, and
    /// a count of distinct threads is only honest while they are all alive.
    private var threads: [Thread] = []

    init(_ kind: Kind) { self.kind = kind }

    /// Runs `work` on the render side and returns what it returned, once it has
    /// finished.
    func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            let turn: @Sendable () -> Void = { [self] in
                note()
                let result = work()
                DispatchQueue.main.async { continuation.resume(returning: result) }
            }
            switch kind {
            case .serialQueue:
                queue.async(execute: turn)
            case .aNewThreadEveryFrame:
                let thread = Thread(block: turn)
                thread.stackSize = 4 << 20
                thread.start()
            }
        }
    }

    private func note() {
        lock.lock()
        defer { lock.unlock() }
        turnCount += 1
        if Thread.isMainThread { onMain = true }
        if !threads.contains(where: { $0 === Thread.current }) { threads.append(Thread.current) }
    }

    /// Where the frames ran: how many there were, whether any was on the main
    /// thread, and on how many distinct threads.
    var summary: (turns: Int, onMain: Bool, threads: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (turns: turnCount, onMain: onMain, threads: threads.count)
    }
}
