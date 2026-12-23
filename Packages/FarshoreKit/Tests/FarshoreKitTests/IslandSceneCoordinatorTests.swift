import Foundation
import SceneKit
import SwiftData
import SwiftUI
import Testing
@testable import FarshoreKit

/// The render loop's own wiring, driven frame by frame.
///
/// Everything the coordinator *decides* is already pinned one layer down —
/// `SurvivalRules`, `ProximityRules`, `ForageField` and `SurvivalDriver` all
/// have their own suites. What lives only here is what the coordinator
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
struct IslandSceneCoordinatorTests {
    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore01, from: .module),
                definition: .farshore01)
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
        let container = try ModelContainer(
            for: Schema(FarshoreStore.models),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let store = WorldStore(context: ModelContext(container))
        let world = try store.world(islandAsset: IslandDefinition.farshore01.assetName)
        return Camp(container: container, store: store, worldID: world.id)
    }

    /// The bindings exist for SwiftUI's benefit and are written from a
    /// `DispatchQueue.main.async` the coordinator schedules. Most of these
    /// tests assert against the driver directly rather than against what
    /// lands in SwiftUI a run loop later, so constant bindings that swallow
    /// the writes are exactly right for them — the push-out path is not what
    /// is under test. The few that ARE about it pass their own.
    private func makeCoordinator(_ terrain: Terrain, camp: Camp,
                                 survivalState: Binding<SurvivalState> = .constant(.rested),
                                 action: Binding<ContextualAction?> = .constant(nil))
        -> IslandSceneView.Coordinator {
        IslandSceneView.Coordinator(terrain: terrain, survivalState: survivalState,
                                    action: action, store: camp.store, worldID: camp.worldID)
    }

    /// Over a real world of its own, which is what almost every test wants —
    /// and what keeps them on the path the app takes: the spawn fire is a row.
    private func makeCoordinator(_ terrain: Terrain) throws -> IslandSceneView.Coordinator {
        makeCoordinator(terrain, camp: try camp())
    }

    private func frames() -> SCNRenderer {
        SCNRenderer(device: nil, options: nil)
    }

    /// A request as `ActionButton` would build one. Returned as a value
    /// rather than mutated in place at the call site because
    /// `Coordinator.write` takes a `@Sendable` closure, which cannot
    /// capture a `var`.
    private func tap(_ point: ForagePoint) -> IslandSceneView.TakeRequest {
        var request = IslandSceneView.TakeRequest()
        request.tap(point)
        return request
    }

    /// The island's own forage, derived by the same call the coordinator
    /// makes — so these are the very points it holds. That this works at
    /// all is F2: the field is a pure function of the terrain, so a test
    /// can recompute it instead of being handed it.
    private func forage(on terrain: Terrain) -> [ForagePoint] {
        ForageField.points(in: terrain,
                           berries: ForageField.berriesPerIsland,
                           springs: ForageField.springsPerIsland)
    }

    /// What the coordinator pushes out to SwiftUI, held where a test can read
    /// it.
    private final class Pushed: @unchecked Sendable {
        var state = SurvivalState.rested
        var action: ContextualAction?

        var stateBinding: Binding<SurvivalState> {
            Binding(get: { self.state }, set: { self.state = $0 })
        }
        var actionBinding: Binding<ContextualAction?> {
            Binding(get: { self.action }, set: { self.action = $0 })
        }
    }

    /// The push is deliberately `async` — the render callback cannot afford
    /// to block on the main run loop — so it lands a hop after the frame that
    /// made it. This is queued behind everything such a frame queued, and
    /// resumes once it has all run.
    private func landed() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    /// Somewhere a fire may go: dry, well clear of the spawn fire and of each
    /// other, and out of reach of anything to forage — so a build here is
    /// refused for no reason but the one under test, and the button here
    /// offers a fire rather than a meal. Offsets from the middle of the
    /// island, which is where the spawn fire is.
    ///
    /// The preconditions are asserted rather than assumed. The island is a
    /// fixed asset today, but a retuned forage field or a second island should
    /// break these tests loudly, not leave them passing for the wrong reason.
    private func spots(on terrain: Terrain) -> [(x: Double, z: Double)] {
        let middle = terrain.centre
        let points = forage(on: terrain)
        let spots = [(30.0, 0.0), (0.0, 30.0), (-30.0, 0.0), (0.0, -30.0)]
            .map { (x: middle.x + $0.0, z: middle.z + $0.1) }
        for spot in spots {
            #expect(PlacementRules.canBuild(atX: spot.x, z: spot.z,
                                            playerHeight: terrain.height(atX: spot.x, z: spot.z),
                                            seaLevel: terrain.definition.seaLevel, fires: []))
            #expect(ProximityRules.reachable(from: spot, among: points) == nil)
        }
        return spots
    }

    /// What a player does to put a fire down: walk there, let a frame see
    /// them standing there, tap the button, let the next frame handle the tap.
    /// `request` is the button's count and has to rise with every tap,
    /// because the coordinator compares it with what it last handled.
    private func tapBuild(_ coordinator: IslandSceneView.Coordinator,
                          at spot: (x: Double, z: Double), on terrain: Terrain,
                          request: Int, renderer: SCNRenderer, frame: TimeInterval) {
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: frame)
        coordinator.write { $0.build = request }
        coordinator.renderer(renderer, updateAtTime: frame + 0.1)
    }

    /// The same, for putting a fire out: stand at it, tap, handle.
    private func tapPutOut(_ coordinator: IslandSceneView.Coordinator,
                           request: IslandSceneView.PutOutRequest,
                           at spot: (x: Double, z: Double), on terrain: Terrain,
                           renderer: SCNRenderer, frame: TimeInterval) {
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: frame)
        coordinator.write { $0.putOut = request }
        coordinator.renderer(renderer, updateAtTime: frame + 0.1)
    }

    /// A put-out request as the button builds one: a count, and the fire that
    /// was on the button. One tap per fire given, so the count rises.
    private func putOutRequest(_ fires: UUID...) -> IslandSceneView.PutOutRequest {
        var request = IslandSceneView.PutOutRequest()
        for fire in fires { request.tap(fire) }
        return request
    }

    /// How bright a fire's light is, read off the scene graph — the only
    /// place "lit" exists.
    private func lightIntensity(of fire: CampfireNode) -> CGFloat? {
        fire.childNodes.compactMap(\.light).first?.intensity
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
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        let points = forage(on: terrain)
        let spring = try #require(points.first { $0.kind == .spring })
        let bush = try #require(points.first { $0.kind == .berries })

        // Frame one: standing at the spring, so "Drink" is what the button
        // offers and what the player presses.
        coordinator.player.place(x: spring.x, z: spring.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        #expect(coordinator.driver.offer?.id == spring.id)

        let request = tap(spring)
        coordinator.write { $0.take = request }

        // …and then they drift onto a bush before the next frame is drawn.
        coordinator.player.place(x: bush.x, z: bush.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 2)

        // The bush really was in reach, so the take had something to
        // wrongly substitute — without this the test could pass for the
        // uninteresting reason that nothing was reachable at all.
        #expect(coordinator.driver.offer?.id == bush.id)

        // And it was not picked. The player asked for the spring; the
        // spring is gone; nothing happens.
        #expect(coordinator.driver.pickedAt.isEmpty)
    }

    /// The other half of the same wiring: when the player has NOT moved,
    /// the tap must still go through. A "fix" that simply stopped taking
    /// anything would pass the test above and fail this one.
    @Test func tappingWhatIsStillInReachTakesIt() throws {
        let terrain = try island()
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })

        coordinator.player.place(x: bush.x, z: bush.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        #expect(coordinator.driver.offer?.id == bush.id)

        let request = tap(bush)
        coordinator.write { $0.take = request }
        coordinator.renderer(renderer, updateAtTime: 2)

        #expect(coordinator.driver.pickedAt[bush.id] != nil)
    }

    /// **A picked bush has to actually vanish.**
    ///
    /// The node and its id map were built for this in Task 4 and nothing
    /// ever called them, which no suite noticed because the scene layer
    /// deliberately has no tests of its own — the reasoning being that it
    /// only draws facts the rules already pin. That reasoning is sound for
    /// *what a bush looks like* and wrong for *whether it is drawn at all*:
    /// nothing in `Rules/` can tell you the picture went missing. On an
    /// island with no meters, a bush that sits there for fifteen minutes
    /// while the action button silently refuses to appear is not a cosmetic
    /// bug, it is unexplainable.
    @Test func aPickedBushDisappearsAndComesBackWhenItRegrows() throws {
        let terrain = try island()
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        #expect(coordinator.forageNodes.isHidden(id: bush.id) == false)

        coordinator.player.place(x: bush.x, z: bush.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        let request = tap(bush)
        coordinator.write { $0.take = request }
        coordinator.renderer(renderer, updateAtTime: 2)

        #expect(coordinator.driver.pickedAt[bush.id] != nil)
        #expect(coordinator.forageNodes.isHidden(id: bush.id) == true)

        // And it comes back on its own. Availability is derived from a
        // timestamp, not stored (F2/F5), so regrowth fires no event — which
        // is exactly why this is reconciled every frame rather than hung
        // off the take.
        coordinator.forageNodes.reconcile(
            pickedAt: coordinator.driver.pickedAt,
            now: Date().addingTimeInterval(ForageField.regrowthSeconds + 1))
        #expect(coordinator.forageNodes.isHidden(id: bush.id) == false)
    }

    /// **Everything the player can see reaches them through two lines.**
    ///
    /// The vignettes, the action button, the first-time card and the
    /// blackout are all driven by `survivalState`/`action` being pushed out
    /// of the render loop. Delete that push and the game is silently a
    /// walking simulator that can never die — with a completely green
    /// suite, because the tests above read the driver directly and every
    /// view in the package is untested by design.
    ///
    /// One main-queue turnaround is awaited because the push is
    /// deliberately `async`: the render callback cannot afford to block on
    /// the main run loop, so the value lands a hop later.
    @Test func theDriversAnswersReachSwiftUI() async throws {
        let terrain = try island()
        let renderer = frames()

        final class Box: @unchecked Sendable {
            var state = SurvivalState.rested
            var action: ContextualAction?
        }
        let box = Box()
        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })

        let coordinator = makeCoordinator(
            terrain, camp: try camp(),
            survivalState: Binding(get: { box.state }, set: { box.state = $0 }),
            action: Binding(get: { box.action }, set: { box.action = $0 }))

        coordinator.player.place(x: bush.x, z: bush.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        coordinator.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: 100,
                                dt: 1_800, isNight: false, now: Date())
        coordinator.renderer(renderer, updateAtTime: 2)

        // Let the pushed-out values land.
        await Task.yield()
        try await Task.sleep(for: .milliseconds(50))

        #expect(box.action == .take(bush))
        #expect(box.state == coordinator.driver.state)
        #expect(box.state.water < 1)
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
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        coordinator.renderer(renderer, updateAtTime: 1)
        let before = coordinator.clock.startedAt

        // A ninety-second gap: the phone rang.
        coordinator.renderer(renderer, updateAtTime: 91)

        // All of it was skipped except the one capped frame that was
        // actually simulated, so the day advanced by 0.1s of play rather
        // than by a minute and a half of not playing.
        let skipped = coordinator.clock.startedAt.timeIntervalSince(before)
        #expect(abs(skipped - (90 - IslandSceneView.Coordinator.maxFrameSeconds)) < 0.0001)
    }

    /// The other half: an ordinary frame must NOT push the clock. A "fix"
    /// that advanced the start on every frame would freeze the day at dawn
    /// forever and still pass the test above.
    @Test func ordinaryFramesLetTheDayRun() throws {
        let terrain = try island()
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        coordinator.renderer(renderer, updateAtTime: 1)
        let before = coordinator.clock.startedAt

        for frame in 2...30 {
            coordinator.renderer(renderer, updateAtTime: 1 + Double(frame) / 30.0)
        }
        #expect(coordinator.clock.startedAt == before)
    }

    /// **"You woke at the fire, at dawn" is a promise the copy makes, so
    /// it is pinned exactly rather than approximately.**
    ///
    /// `wake` takes the moment rather than reading a clock, which is what
    /// lets this assert `startedAt == woke` instead of "some time near
    /// now". That matters: a coordinator's clock starts at construction, so
    /// a test that only checked "the clock reads dawn" milliseconds later
    /// would pass just as happily against a `wake` that never touched the
    /// clock at all — the exact shape of the three tests slice 1 shipped
    /// that could not fail.
    @Test func wakingPutsYouAtTheFireAtDawn() throws {
        let terrain = try island()
        let camp = try camp()
        let coordinator = makeCoordinator(terrain, camp: camp)

        let bush = try #require(forage(on: terrain).first { $0.kind == .berries })
        let startedWith = coordinator.clock.startedAt

        // Walk off, strip a bush, and die of it.
        coordinator.player.place(x: bush.x, z: bush.z, on: terrain)
        coordinator.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: 100,
                                dt: 1, isNight: false, now: Date())
        #expect(coordinator.driver.take(bush, now: Date()))
        coordinator.driver.step(playerX: bush.x, playerZ: bush.z, playerHeight: -100,
                                dt: 1_000_000, isNight: true, now: Date())
        #expect(coordinator.driver.state.isDead)

        let woke = Date()
        coordinator.wake(now: woke)

        // Dawn, to the instant.
        #expect(coordinator.clock.startedAt == woke)
        #expect(coordinator.clock.timeOfDay(at: woke) == 0)
        #expect(coordinator.clock.isNight(at: woke) == false)
        #expect(coordinator.clock.startedAt > startedWith)

        // At the fire, rested. The fire is a row in the store now, and home
        // is the oldest one there is — so that is what is read, not a second
        // copy of where the middle of the island is.
        let home = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(coordinator.player.worldX == home.x)
        #expect(coordinator.player.worldZ == home.z)
        #expect(coordinator.driver.state == .rested)
        #expect(coordinator.driver.state.isDead == false)

        // **And the island is untouched.** The bush stays picked: dying is
        // not a way to farm a stripped patch back to full, and nothing the
        // player built or spent is refunded by it. Death costs the session
        // — the clock above — and nothing else (F3).
        #expect(coordinator.driver.pickedAt[bush.id] != nil)
    }

    /// The tap has to reach the coordinator, not just the method. A wake
    /// wired to nothing would leave every assertion above passing.
    @Test func tappingThroughTheBlackoutWakesYou() throws {
        let terrain = try island()
        let camp = try camp()
        let coordinator = makeCoordinator(terrain, camp: camp)
        let renderer = frames()

        let startedWith = coordinator.clock.startedAt
        coordinator.driver.step(playerX: 0, playerZ: 0, playerHeight: -100,
                                dt: 1_000_000, isNight: true, now: Date())
        #expect(coordinator.driver.state.isDead)

        coordinator.renderer(renderer, updateAtTime: 1)
        #expect(coordinator.driver.state.isDead)
        #expect(coordinator.clock.startedAt == startedWith)

        coordinator.write { $0.wake = 1 }
        coordinator.renderer(renderer, updateAtTime: 2)

        #expect(coordinator.driver.state.isDead == false)
        #expect(coordinator.clock.startedAt > startedWith)
        let home = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(coordinator.player.worldX == home.x)
    }

    /// **The fire at spawn has to reach the driver.** `ProximityRules` and
    /// `SurvivalDriver` each have their own suite and both are correct in
    /// isolation; what only a real coordinator can get wrong is the list of
    /// fires it builds its driver from. Hand it none — or put the fire
    /// anywhere but where the campfire is drawn — and every other suite stays
    /// green while the player can never warm up at the one fire on the
    /// island.
    ///
    /// The player is placed at the fire's ROW, not at `terrain.centre`: the
    /// row is where the fire is now — it is what the node is drawn from and
    /// what the driver is built from — so this ties the rules' fire to the
    /// one on screen rather than to a second copy of where the middle is.
    /// The node is asserted present for the same reason. Cooled off first,
    /// through the driver's own `step`, so there is room to warm back up.
    /// Two frames, because the first has no previous timestamp and charges
    /// for no time.
    @Test func theFireAtSpawnWarmsYouThroughARealCoordinator() throws {
        let terrain = try island()
        let camp = try camp()
        let coordinator = makeCoordinator(terrain, camp: camp)
        let renderer = frames()

        coordinator.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = coordinator.driver.state.warmth
        #expect(cooled < 1)

        let spawn = try #require(try camp.store.livePlacements(worldID: camp.worldID).first)
        #expect(coordinator.placementNodes.isPresent(id: spawn.id))
        coordinator.player.place(x: spawn.x, z: spawn.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        coordinator.renderer(renderer, updateAtTime: 2)
        #expect(coordinator.driver.state.warmth > cooled)
    }

    /// One tap is one take, however many frames pass afterwards. The
    /// counter is compared rather than watched for a rising edge, and a
    /// request left sitting in the inbox must not be re-handled every
    /// frame for the rest of the session — which, on a spring that is
    /// never exhausted, would be an endless free drink.
    @Test func aTapIsHandledOnceAndNotOnEveryFrameAfterIt() throws {
        let terrain = try island()
        let coordinator = try makeCoordinator(terrain)
        let renderer = frames()

        let spring = try #require(forage(on: terrain).first { $0.kind == .spring })

        coordinator.player.place(x: spring.x, z: spring.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)

        // Drain first, so a wrongly repeated drink has somewhere to show
        // up — at full water the clamp at 1 would absorb it completely and
        // the test would prove nothing. Done through the driver's own
        // public `step` rather than a test-only hook, and in one call
        // because the render loop caps dt at 0.1 s: draining this far
        // through frames would take twelve thousand of them.
        coordinator.driver.step(playerX: spring.x, playerZ: spring.z, playerHeight: 100,
                                dt: 1_800, isNight: false, now: Date())
        let thirsty = coordinator.driver.state.water
        #expect(thirsty < 0.5)

        let request = tap(spring)
        coordinator.write { $0.take = request }

        coordinator.renderer(renderer, updateAtTime: 2)
        let afterTheTake = coordinator.driver.state.water
        #expect(afterTheTake > thirsty)

        // Many more frames, no new tap. Water may only fall from here.
        for frame in 3...20 {
            coordinator.renderer(renderer, updateAtTime: TimeInterval(frame))
        }
        #expect(coordinator.driver.state.water < afterTheTake)
    }

    // MARK: - Placement

    /// **The slice, in one test.** Put a fire down, throw the coordinator
    /// away, build a new one against the SAME store — as relaunching the app
    /// does — and the fire is still there: drawn, and burning.
    ///
    /// Two things have to survive, and they fail separately. The *picture* —
    /// the node — comes back because the new coordinator reconciles from the
    /// store. The *fire* comes back only if the new coordinator's driver is
    /// built from the store's live set rather than from the spawn fire alone,
    /// which is a different line of code, and the one place a rebuilt island
    /// could look right and be wrong.
    @Test func aPlacedFireSurvivesTheCoordinatorBeingRebuilt() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]

        let first = makeCoordinator(terrain, camp: camp)
        tapBuild(first, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)

        // The spawn fire and the one just built. The built one's id is read
        // back from the store — it is the newest row — rather than threaded
        // out of the coordinator.
        let live = try camp.live()
        #expect(live.count == 2)
        let built = try #require(live.last)
        let builtID = built.id
        #expect(built.x == spot.x)
        #expect(built.z == spot.z)
        // Drawn on the frame it was built, not on the next launch.
        #expect(first.placementNodes.isPresent(id: builtID))

        // A fresh coordinator over the same store is what a relaunch is.
        let second = makeCoordinator(terrain, camp: camp)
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
    @Test func theSpawnFireIsWrittenOnceAndNotAgainWhenTheCoordinatorIsRebuilt() throws {
        let terrain = try island()
        let camp = try camp()
        // A first launch finds nothing.
        #expect(try camp.rows().isEmpty)

        _ = makeCoordinator(terrain, camp: camp)
        let afterFirst = try camp.rows()
        let spawn = try #require(afterFirst.first)
        #expect(afterFirst.count == 1)
        #expect(spawn.kind == .campfire)
        #expect(spawn.x == terrain.centre.x)
        #expect(spawn.z == terrain.centre.z)

        // Relaunched twice, because finding it once could be luck. `rows()`
        // includes tombstones, so this also rules out a fire that was put out
        // and then quietly written again.
        _ = makeCoordinator(terrain, camp: camp)
        _ = makeCoordinator(terrain, camp: camp)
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawnID = try #require(live.first).id
        let builtID = try #require(live.last).id
        #expect(coordinator.placementNodes.isPresent(id: builtID))

        // Stand at the new fire and tap "Put it out".
        tapPutOut(coordinator, request: putOutRequest(builtID),
                  at: spot, on: terrain, renderer: renderer, frame: 10)

        // The picture and the live set agree it is gone, and the spawn fire
        // is not.
        #expect(coordinator.placementNodes.isPresent(id: builtID) == false)
        #expect(coordinator.placementNodes.isPresent(id: spawnID))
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
        let coordinator = makeCoordinator(terrain, camp: camp)

        // The spawn fire is the first.
        tapBuild(coordinator, at: spots[0], on: terrain, request: 1, renderer: renderer, frame: 1)
        tapBuild(coordinator, at: spots[1], on: terrain, request: 2, renderer: renderer, frame: 10)
        #expect(try camp.rows().count == PlacementRules.maxCampfires)

        tapBuild(coordinator, at: spots[2], on: terrain, request: 3, renderer: renderer, frame: 20)

        #expect(try camp.rows().count == PlacementRules.maxCampfires)
        #expect(try camp.live().count == PlacementRules.maxCampfires)
        #expect(coordinator.placementNodes.childNodes.count == PlacementRules.maxCampfires)
    }

    /// One tap is one fire, however many frames pass afterwards. The counter
    /// is compared rather than watched for a rising edge, and a request left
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spots[0], on: terrain, request: 1, renderer: renderer, frame: 1)
        #expect(try camp.rows().count == 2)

        coordinator.player.place(x: spots[1].x, z: spots[1].z, on: terrain)
        for frame in 10...20 {
            coordinator.renderer(renderer, updateAtTime: TimeInterval(frame))
        }

        #expect(try camp.rows().count == 2)
    }

    /// **A tap already waiting when the coordinator is built is not a new
    /// tap.** The view is rebuilt from time to time, and its counters outlive
    /// the coordinator: seeded from zero, a coordinator made after the player
    /// had tapped would read the count as a fresh request and put a fire down
    /// on its first frame, wherever they happened to be standing.
    @Test func aBuildTapAlreadyWaitingWhenTheCoordinatorIsBuiltIsNotReplayed() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]

        let coordinator = IslandSceneView.Coordinator(
            terrain: terrain, survivalState: .constant(.rested), action: .constant(nil),
            store: camp.store, worldID: camp.worldID, buildRequest: 1)
        // Standing where a fire could go, so a replay would succeed.
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        coordinator.renderer(renderer, updateAtTime: 2)

        #expect(try camp.rows().count == 1)
    }

    /// The same, for a put-out waiting at a fire the player is standing at —
    /// which a replay would put out.
    @Test func aPutOutTapAlreadyWaitingWhenTheCoordinatorIsBuiltIsNotReplayed() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let first = makeCoordinator(terrain, camp: camp)
        tapBuild(first, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let builtID = try #require(try camp.live().last).id

        let second = IslandSceneView.Coordinator(
            terrain: terrain, survivalState: .constant(.rested), action: .constant(nil),
            store: camp.store, worldID: camp.worldID, putOutRequest: putOutRequest(builtID))
        second.player.place(x: spot.x, z: spot.z, on: terrain)
        second.renderer(renderer, updateAtTime: 1)
        second.renderer(renderer, updateAtTime: 2)

        #expect(try camp.live().count == 2)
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawn = try #require(live.first)
        let built = try #require(live.last)
        let (spawnID, builtID) = (spawn.id, built.id)

        // The rules really would let the spawn fire go from where the player
        // will be standing — otherwise this proves nothing.
        let fires = [FirePosition(id: spawnID, x: spawn.x, z: spawn.z),
                     FirePosition(id: builtID, x: built.x, z: built.z)]
        #expect(PlacementRules.fireToPutOut(atX: spawn.x, z: spawn.z, fires: fires) == spawnID)

        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 10)
        let request = putOutRequest(builtID)
        coordinator.write { $0.putOut = request }
        // …and then they are at the other fire before the next frame is drawn.
        coordinator.player.place(x: terrain.centre.x, z: terrain.centre.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 11)

        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(coordinator.placementNodes.isPresent(id: spawnID))
        #expect(coordinator.placementNodes.isPresent(id: builtID))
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        let spawnID = try #require(try camp.live().first).id

        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 1)

        #expect(try camp.live().map(\.id) == [spawnID])
        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(coordinator.placementNodes.isPresent(id: spawnID))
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let builtID = try #require(try camp.live().last).id

        // Cool off away from every fire, then stand at the new one.
        coordinator.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = coordinator.driver.state.warmth
        #expect(cooled < 1)
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 2)
        coordinator.renderer(renderer, updateAtTime: 3)
        #expect(coordinator.driver.state.warmth > cooled)

        // Put it out. The frame that handles the tap has already stepped with
        // the fire in the set, so warmth is read after it, and must fall from
        // there.
        let request = putOutRequest(builtID)
        coordinator.write { $0.putOut = request }
        coordinator.renderer(renderer, updateAtTime: 4)
        #expect(try camp.live().count == 1)
        let atPutOut = coordinator.driver.state.warmth
        coordinator.renderer(renderer, updateAtTime: 5)
        coordinator.renderer(renderer, updateAtTime: 6)
        #expect(coordinator.driver.state.warmth < atPutOut)
    }

    /// **The button offers what the rules say, for where the player stands.**
    /// `PlacementRules.action` has its own suite and is correct in isolation;
    /// what only a real coordinator can get wrong is what it is asked about —
    /// which fires, which position, which height. Hand it no fires and the
    /// lone spawn fire offers a second one on top of itself.
    @Test func theButtonOffersWhatTheRulesSayForWhereYouStand() async throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let pushed = Pushed()
        let spot = spots(on: terrain)[0]
        let coordinator = makeCoordinator(terrain, camp: camp,
                                          survivalState: pushed.stateBinding,
                                          action: pushed.actionBinding)

        // At the only fire: nothing to put out (it is the last), nothing to
        // build (it is too close).
        coordinator.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(pushed.action == nil)

        // On good ground well clear of it: a fire.
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 2)
        await landed()
        #expect(pushed.action == .buildFire)

        // Build it. You are standing on it, and it is not the last, so the
        // button turns into the other verb on the very frame it is built.
        coordinator.write { $0.build = 1 }
        coordinator.renderer(renderer, updateAtTime: 3)
        await landed()
        let builtID = try #require(try camp.live().last).id
        #expect(pushed.action == .putOut(builtID))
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let live = try camp.live()
        let spawnID = try #require(live.first).id
        let builtID = try #require(live.last).id

        // Move camp: put out the fire at the middle of the island.
        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.live().map(\.id) == [builtID])

        let relaunched = makeCoordinator(terrain, camp: camp)
        #expect(relaunched.player.worldX == spot.x)
        #expect(relaunched.player.worldZ == spot.z)
    }

    /// **Death returns you to the oldest fire, not the newest.**
    /// `PlacementRules.homeFire` is `fires.first`, which is right only
    /// because the order the store gives survives all the way to the driver
    /// and the coordinator. `wakingPutsYouAtTheFireAtDawn` has one fire, so
    /// first, last and "the middle of the island" are all the same place and
    /// it could not tell them apart; this has two.
    @Test func wakingPutsYouAtTheOldestFireNotTheNewest() throws {
        let terrain = try island()
        let camp = try camp()
        let renderer = frames()
        let spot = spots(on: terrain)[0]
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let spawnID = try #require(try camp.live().first).id

        // You are standing at the fire you just built. Die there.
        coordinator.wake(now: Date())
        #expect(coordinator.player.worldX == terrain.centre.x)
        #expect(coordinator.player.worldZ == terrain.centre.z)

        // Move camp: put out the spawn fire, and the oldest left is the new
        // one. Die at the middle of the island this time.
        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 10)
        coordinator.wake(now: Date())
        #expect(coordinator.player.worldX == spot.x)
        #expect(coordinator.player.worldZ == spot.z)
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
        let pushed = Pushed()
        let spot = spots(on: terrain)[0]
        let stranger = try camp.store.place(kind: .unknown, x: spot.x, z: spot.z,
                                            worldID: camp.worldID, now: Date())
        let strangerID = stranger.id

        let coordinator = makeCoordinator(terrain, camp: camp,
                                          survivalState: pushed.stateBinding,
                                          action: pushed.actionBinding)

        #expect(coordinator.placementNodes.isPresent(id: strangerID) == false)
        let rows = try camp.rows()
        #expect(rows.count == 2)
        #expect(rows.filter { $0.kind == .campfire }.count == 1)

        // Standing on it, a fire may still be built — it is neither a fire to
        // put out nor one to build too close to.
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(pushed.action == .buildFire)
    }

    /// **No store: playable, not placeable** (spec §8). The island loads, the
    /// one fire at spawn is where it always was and still keeps you warm —
    /// nothing dead-ends — and the button never offers a fire, because there
    /// is nowhere to write one down. A tap that arrives anyway does nothing
    /// and crashes nothing.
    @Test func withoutAStoreTheIslandStillHasItsFireAndNeverOffersToBuild() async throws {
        let terrain = try island()
        let renderer = frames()
        let pushed = Pushed()
        let spot = spots(on: terrain)[0]
        let coordinator = IslandSceneView.Coordinator(
            terrain: terrain, survivalState: pushed.stateBinding, action: pushed.actionBinding,
            store: nil, worldID: nil)

        // The fire is drawn…
        #expect(coordinator.placementNodes.childNodes.count == 1)
        // …and it warms you: cooled off, then the first frames of a session,
        // which begins at the middle of the island.
        coordinator.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100,
                                dt: 600, isNight: false, now: Date())
        let cooled = coordinator.driver.state.warmth
        coordinator.renderer(renderer, updateAtTime: 1)
        coordinator.renderer(renderer, updateAtTime: 2)
        #expect(coordinator.driver.state.warmth > cooled)

        // On good ground, nothing is offered…
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        coordinator.renderer(renderer, updateAtTime: 3)
        await landed()
        #expect(pushed.action == nil)

        // …and a stale tap changes nothing.
        coordinator.write { $0.build = 1 }
        coordinator.renderer(renderer, updateAtTime: 4)
        #expect(coordinator.placementNodes.childNodes.count == 1)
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
        let pushed = Pushed()
        let spot = spots(on: terrain)[0]
        let camp = try UnwritableStore(fireAtX: terrain.centre.x, z: terrain.centre.z)
        let coordinator = IslandSceneView.Coordinator(
            terrain: terrain, survivalState: pushed.stateBinding, action: pushed.actionBinding,
            store: camp.store, worldID: camp.worldID)
        // The spawn fire was already in the store, so building the coordinator
        // wrote nothing, and the failures below are the first.
        #expect(coordinator.placementNodes.childNodes.count == 1)

        for attempt in 1...2 {
            tapBuild(coordinator, at: spot, on: terrain, request: attempt,
                     renderer: renderer, frame: TimeInterval(attempt * 10))
            await landed()

            #expect(coordinator.placementNodes.childNodes.count == 1)
            #expect(try camp.store.livePlacements(worldID: camp.worldID).map(\.id) == [camp.seededID])
            #expect(pushed.action == .buildFire)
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
        let coordinator = makeCoordinator(terrain, camp: camp)

        // Fifteen minutes into a twenty-minute day: after dusk. Waking is how
        // a session's clock is restarted, from the moment it is given.
        coordinator.wake(now: Date().addingTimeInterval(-0.75 * SessionClock.dayLength))
        #expect(coordinator.clock.isNight(at: Date()))
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)

        let fires = coordinator.placementNodes.childNodes.compactMap { $0 as? CampfireNode }
        #expect(fires.count == 2)
        let atNight = fires.map(lightIntensity)
        #expect(Set(atNight).count == 1)

        // And that is brighter than the same fire by day.
        let byDay = try makeCoordinator(terrain)
        byDay.renderer(renderer, updateAtTime: 1)
        let dayFire = try #require(byDay.placementNodes.childNodes.compactMap { $0 as? CampfireNode }.first)
        let nightLight = try #require(atNight.first ?? nil)
        let dayLight = try #require(lightIntensity(of: dayFire))
        #expect(nightLight > dayLight)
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
        try seedFire(in: camp, id: id, at: terrain.centre,
                     createdAt: Date(timeIntervalSince1970: 1_000))
        try seedFire(in: camp, id: id, at: terrain.centre,
                     createdAt: Date(timeIntervalSince1970: 1_005))
        return id
    }

    /// **Two first launches converge on one spawn fire.** Mirrors
    /// `theWorldIdIsTheSameOnEveryDeviceThatCreatesIt`, one level down: that
    /// test is why both devices agree which world they are in; this is why
    /// they agree which fire is the spawn fire.
    ///
    /// Each device wrote a row of its own — asserted, because two coordinators
    /// over one store would also "agree", and prove nothing — and the rows
    /// carry one id, derived from the world.
    @Test func twoIndependentFirstLaunchesWriteTheSameSpawnFire() throws {
        let terrain = try island()
        let (phone, tablet) = try twoDevices()

        _ = makeCoordinator(terrain, camp: phone)
        _ = makeCoordinator(terrain, camp: tablet)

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
        _ = makeCoordinator(terrain, camp: phone)
        _ = makeCoordinator(terrain, camp: tablet)

        let merged = try camp()
        for row in try phone.rows() + tablet.rows() {
            try merged.store.place(kind: row.kind, x: row.x, z: row.z, worldID: merged.worldID,
                                   id: row.id, now: row.createdAt)
        }
        // The merge kept both: that is the premise, and what the rest answers.
        #expect(try merged.live().count == 2)

        let coordinator = makeCoordinator(terrain, camp: merged)

        let spawnID = FarshorePlacement.spawnFireID(worldID: merged.worldID)
        #expect(coordinator.fires.map(\.id) == [spawnID])
        #expect(coordinator.placementNodes.childNodes.count == 1)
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
        let onPhone = makeCoordinator(terrain, camp: phone)
        let onTablet = makeCoordinator(terrain, camp: tablet)

        tapBuild(onPhone, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        tapBuild(onTablet, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)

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
        let coordinator = makeCoordinator(terrain, camp: camp)

        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let firstID = try #require(try camp.live().last).id
        tapPutOut(coordinator, request: putOutRequest(firstID),
                  at: spot, on: terrain, renderer: renderer, frame: 10)
        #expect(coordinator.placementNodes.isPresent(id: firstID) == false)

        tapBuild(coordinator, at: spot, on: terrain, request: 2, renderer: renderer, frame: 20)
        let secondID = try #require(try camp.live().last).id

        #expect(secondID != firstID)
        // The spawn fire, the one put out, and the one built after it.
        #expect(Set(try camp.rows().map(\.id)).count == 3)
        #expect(coordinator.placementNodes.isPresent(id: secondID))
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
        let middle = terrain.centre
        let (phone, tablet) = try twoDevices()
        let id = FarshorePlacement.spawnFireID(worldID: phone.worldID)
        let oldest = (x: middle.x + 4, z: middle.z)
        let newest = (x: middle.x + 8, z: middle.z)
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        try seedFire(in: phone, id: id, at: oldest, createdAt: earlier)
        try seedFire(in: phone, id: id, at: newest, createdAt: later)
        try seedFire(in: tablet, id: id, at: newest, createdAt: later)
        try seedFire(in: tablet, id: id, at: oldest, createdAt: earlier)
        #expect(try phone.live().count == 2)
        #expect(try tablet.live().count == 2)

        let onPhone = makeCoordinator(terrain, camp: phone)
        let onTablet = makeCoordinator(terrain, camp: tablet)

        let theOldest = [FirePosition(id: id, x: oldest.x, z: oldest.z)]
        #expect(onPhone.fires == theOldest)
        #expect(onTablet.fires == theOldest)
        #expect(onPhone.placementNodes.isPresent(id: id))
        #expect(onTablet.placementNodes.isPresent(id: id))
        #expect(onPhone.player.worldX == oldest.x)
        #expect(onTablet.player.worldX == oldest.x)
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
        let middle = terrain.centre
        let (phone, tablet) = try twoDevices()
        let id = FarshorePlacement.spawnFireID(worldID: phone.worldID)
        let west = (x: middle.x - 4, z: middle.z)
        let east = (x: middle.x + 4, z: middle.z)
        let instant = Date(timeIntervalSince1970: 1_000)
        try seedFire(in: phone, id: id, at: west, createdAt: instant)
        try seedFire(in: phone, id: id, at: east, createdAt: instant)
        try seedFire(in: tablet, id: id, at: east, createdAt: instant)
        try seedFire(in: tablet, id: id, at: west, createdAt: instant)

        let onPhone = makeCoordinator(terrain, camp: phone)
        let onTablet = makeCoordinator(terrain, camp: tablet)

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
        let coordinator = makeCoordinator(terrain, camp: camp)
        #expect(coordinator.fires.map(\.id) == [spawnID])

        tapBuild(coordinator, at: spots[0], on: terrain, request: 1, renderer: renderer, frame: 1)
        tapBuild(coordinator, at: spots[1], on: terrain, request: 2, renderer: renderer, frame: 10)

        // Three fires — the cap — in four rows.
        #expect(coordinator.fires.count == PlacementRules.maxCampfires)
        #expect(Set(coordinator.fires.map(\.id)).count == PlacementRules.maxCampfires)
        #expect(coordinator.placementNodes.childNodes.count == PlacementRules.maxCampfires)
        #expect(try camp.live().count == PlacementRules.maxCampfires + 1)

        tapBuild(coordinator, at: spots[2], on: terrain, request: 3, renderer: renderer, frame: 20)

        #expect(try camp.live().count == PlacementRules.maxCampfires + 1)
        #expect(coordinator.fires.count == PlacementRules.maxCampfires)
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        tapBuild(coordinator, at: spot, on: terrain, request: 1, renderer: renderer, frame: 1)
        let builtID = try #require(try camp.live().last).id
        #expect(builtID != spawnID)
        #expect(coordinator.placementNodes.isPresent(id: spawnID))

        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 10)

        #expect(coordinator.placementNodes.isPresent(id: spawnID) == false)
        #expect(try camp.live().contains { $0.id == spawnID } == false)
        #expect(try camp.live().map(\.id) == [builtID])
        #expect(coordinator.fires.map(\.id) == [builtID])
        #expect(coordinator.placementNodes.isPresent(id: builtID))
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
        let pushed = Pushed()
        let spawnID = try seedSpawnTwins(in: camp, on: terrain)
        let coordinator = makeCoordinator(terrain, camp: camp,
                                          survivalState: pushed.stateBinding,
                                          action: pushed.actionBinding)

        // At the fire, nothing is offered: nothing to put out, and too close to build.
        coordinator.renderer(renderer, updateAtTime: 1)
        await landed()
        #expect(pushed.action == nil)

        // And a stale tap changes nothing.
        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.rows().allSatisfy { $0.deletedAt == nil })
        #expect(coordinator.placementNodes.isPresent(id: spawnID))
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
        let coordinator = makeCoordinator(terrain, camp: camp)
        let spawnID = FarshorePlacement.spawnFireID(worldID: camp.worldID)

        // Move camp: build a second fire, put the spawn fire out.
        tapBuild(coordinator, at: spots[0], on: terrain, request: 1, renderer: renderer, frame: 1)
        let built = try #require(try camp.live().last)
        let builtID = built.id
        tapPutOut(coordinator, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 10)
        #expect(try camp.live().map(\.id) == [builtID])

        // The second fire goes too, and nothing is burning.
        try camp.store.remove(built, now: Date())
        #expect(try camp.live().isEmpty)

        let relaunched = makeCoordinator(terrain, camp: camp)
        #expect(relaunched.fires.map(\.id) == [spawnID])
        #expect(relaunched.placementNodes.isPresent(id: spawnID))
        #expect(try camp.rows().filter { $0.id == spawnID }.count == 2)

        tapBuild(relaunched, at: spots[1], on: terrain, request: 1, renderer: renderer, frame: 20)
        tapPutOut(relaunched, request: putOutRequest(spawnID),
                  at: terrain.centre, on: terrain, renderer: renderer, frame: 30)

        #expect(relaunched.placementNodes.isPresent(id: spawnID) == false)
        #expect(try camp.live().contains { $0.id == spawnID } == false)
    }

    // MARK: - The render thread

    // Everything above drives frames from the main thread. SceneKit does not: it
    // calls `renderer(_:updateAtTime:)` on a thread of its own, so the store the
    // coordinator was handed — opened and first used on the main thread — is used
    // from there on by a thread that did not open it. That is serial, and it is
    // not confined to one thread, and SwiftData says of `ModelContext` only that
    // it "cannot be shared across concurrency contexts". These two tests are the
    // ones that hand the store over the way the app does.

    /// The container, store and coordinator the way the app builds them, all on
    /// the main thread: the container on disk with its own main context alive,
    /// `WorldStore.resolve` as `FarshoreRootView`'s `.task` calls it, and the
    /// coordinator as `makeCoordinator()` builds it — which reads the store and,
    /// on a first launch, writes the spawn fire.
    ///
    /// On disk because that is the store the app has.
    private func handedOver() throws -> (camp: Camp, coordinator: IslandSceneView.Coordinator) {
        let schema = Schema(FarshoreStore.models)
        let container = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: try TemporaryStores.newStoreURL(),
                               cloudKitDatabase: .none)])
        _ = container.mainContext
        let opened = try #require(
            WorldStore.resolve(in: container, islandAsset: IslandDefinition.farshore01.assetName))
        let coordinator = IslandSceneView.Coordinator(
            terrain: try island(), survivalState: .constant(.rested), action: .constant(nil),
            store: opened.store, worldID: opened.worldID)
        return (camp: Camp(container: container, store: opened.store, worldID: opened.worldID),
                coordinator: coordinator)
    }

    /// **A store the main thread opened keeps working once only the render
    /// thread uses it.**
    ///
    /// A short session — walk, stand on good ground, build a fire, put it out —
    /// played entirely off the main thread, over a store whose spawn fire the
    /// main thread wrote. Then read back from the main thread through a context
    /// of its own, because the store will not show a tombstone.
    ///
    /// Run both ways `OffMainFrames` can be somewhere else: on one serial queue,
    /// and on a new thread for every frame, which is the worst a serial queue
    /// is allowed to do.
    ///
    /// **What passing establishes, and what it does not.** On an ordinary run:
    /// that the session works from another thread, one thread at a time. It
    /// cannot see a violation that corrupts rarely, so it was also run under the
    /// instruments — Core Data's `-com.apple.CoreData.ConcurrencyDebug 1`, which
    /// has to be a *launch argument* (it is read before the first container
    /// exists; set as a default from inside a test it arrives too late and
    /// proves nothing), and Thread Sanitizer. Both stayed silent, and **neither
    /// silence says the hand-off is safe**, because neither can see inside
    /// SwiftData. Measured (Xcode 26.2, iOS 26.2 simulator), each against a
    /// control that deliberately broke the rule:
    ///
    /// - Both were armed, and both spoke for what they know: ConcurrencyDebug
    ///   trapped a private-queue `NSManagedObjectContext` fetched off its queue
    ///   (the same control passes unarmed), and TSan reported races on this
    ///   package's own state.
    /// - Neither spoke for SwiftData. A `mainContext` fetched from a background
    ///   queue, and a model read on another thread, did not trap. One context
    ///   used by two queues at once, the violation that matters, killed the
    ///   process (heap corruption, or SwiftData's own "Duplicate registration
    ///   attempt" check) with both instruments silent.
    /// - TSan's catch rate on a read racing a few writes was one run in five
    ///   (`Coordinator.fires`, one write); amplified to a 120-cycle session it
    ///   was five in five. A single clean run is weak evidence.
    ///
    /// What does notice the hand-off is SwiftData. The first time the render
    /// thread uses a context the main thread made, it logs `Unbinding from the
    /// main queue. This context was instantiated on the main queue but is being
    /// used off it. ModelContexts are not Sendable, consider using a ModelActor.`
    /// Every run of this test prints it, once per store. It is handled: the
    /// context is unbound (its autosave is switched off) and carries on. So the
    /// rule is a hard one — one thread at a time, and nothing else holds the
    /// store. These tests never use it from two threads at once, and say nothing
    /// about what happens if something does.
    ///
    /// **Measured on iOS 26.2 only**, the one simulator runtime installed where
    /// this was measured, while the deployment floor is iOS 17.0 (the app project
    /// and `Package.swift` alike). The case for the hand-off leans on SwiftData
    /// tolerating serial use from several threads once it has unbound the
    /// context, which is undocumented and may differ by OS: re-measure on other
    /// versions, and treat these tests as the tripwire.
    @Test(arguments: OffMainFrames.Kind.allCases)
    func aStoreTheMainThreadOpenedKeepsWorkingOnTheRenderThread(_ kind: OffMainFrames.Kind)
        async throws {
        let terrain = try island()
        let spot = spots(on: terrain)[0]
        let (camp, handed) = try handedOver()
        nonisolated(unsafe) let coordinator = handed
        let spawnID = FarshorePlacement.spawnFireID(worldID: camp.worldID)

        // Written by the main thread, in `Coordinator.init`.
        #expect(try camp.rows().map(\.id) == [spawnID])

        let frames = OffMainFrames(kind)
        var clock: TimeInterval = 0
        /// One frame, on the render side. Reports the fires the coordinator
        /// holds afterwards, read there too: nothing is read from the main
        /// thread while a frame might be running.
        func frame(_ prepare: @escaping @Sendable () -> Void = {}) async -> [UUID] {
            clock += 0.1
            let now = clock
            return await frames.run {
                prepare()
                coordinator.renderer(SCNRenderer(device: nil, options: nil), updateAtTime: now)
                return coordinator.fires.map(\.id)
            }
        }

        // Ordinary frames first: nothing asked of the store.
        for _ in 0..<3 { _ = await frame { coordinator.write { $0.input = SIMD2(0, 1) } } }

        // Stand somewhere a fire may go — put there from the main thread, between
        // frames, because scene-graph methods are main-actor isolated and it is
        // the store that is under test, not the player — and ask for a fire. The
        // write, an insert and a save, happens on the render side, into a store
        // that thread did not open.
        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        _ = await frame()
        let built = await frame { coordinator.write { $0.build = 1 } }
        #expect(built.count == 2)
        #expect(built.first == spawnID)
        let builtID = try #require(built.last)

        // Put it out: a fetch, a tombstone and a save, then the read-back that
        // `refresh()` does.
        var request = IslandSceneView.PutOutRequest()
        request.tap(builtID)
        let tap = request
        let putOut = await frame { coordinator.write { $0.putOut = tap } }
        #expect(putOut == [spawnID])

        // From the main thread, between frames: the scene agrees with the store,
        // and the store — read past its live filter, through a context of its
        // own — has the spawn fire burning and the built one marked, not
        // deleted.
        #expect(coordinator.placementNodes.isPresent(id: spawnID))
        #expect(coordinator.placementNodes.isPresent(id: builtID) == false)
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
    /// that is not the one that opened the store, while the old one — made on
    /// the main thread — is dropped on that thread. Twice, because the clean-ups
    /// tried first for a refused write worked once and then stopped.
    @Test(arguments: OffMainFrames.Kind.allCases)
    func aSaveRefusedOnTheRenderThreadLeavesTheStoreAsItFoundIt(_ kind: OffMainFrames.Kind)
        async throws {
        let terrain = try island()
        let spot = spots(on: terrain)[0]
        let camp = try UnwritableStore(fireAtX: terrain.centre.x, z: terrain.centre.z)
        nonisolated(unsafe) let store = camp.store
        let worldID = camp.worldID
        nonisolated(unsafe) let coordinator = IslandSceneView.Coordinator(
            terrain: terrain, survivalState: .constant(.rested), action: .constant(nil),
            store: camp.store, worldID: camp.worldID)

        let frames = OffMainFrames(kind)
        var clock: TimeInterval = 0
        func frame(_ prepare: @escaping @Sendable () -> Void = {}) async
            -> (fires: [UUID], drawn: Int, stored: [UUID]) {
            clock += 0.1
            let now = clock
            return await frames.run {
                prepare()
                coordinator.renderer(SCNRenderer(device: nil, options: nil), updateAtTime: now)
                return (fires: coordinator.fires.map(\.id),
                        drawn: coordinator.placementNodes.childNodes.count,
                        stored: ((try? store.livePlacements(worldID: worldID)) ?? []).map(\.id))
            }
        }

        coordinator.player.place(x: spot.x, z: spot.z, on: terrain)
        _ = await frame()
        for attempt in 1...2 {
            let seen = await frame { coordinator.write { $0.build = attempt } }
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
/// `IslandSceneCoordinatorTests` lacks.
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
