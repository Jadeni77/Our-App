import SwiftUI
import SceneKit
import os

/// Owns the `SCNView` and the render loop.
///
/// The scene is built **once** and held. Rebuilding it on a view update is the
/// mistake that restarted Moonshot's replay from frame one on every unrelated
/// change (M51) and, in a worse form, froze the app outright (M42). A 3D scene
/// is state, not something derived from a view's body.
struct IslandSceneView: UIViewRepresentable {
    /// What the player asked to pick up, and **which thing they were
    /// looking at when they asked**.
    ///
    /// The point travels with the request rather than being looked up when
    /// the request is handled, and that is the whole reason this is a
    /// struct instead of the bare counter it started as. `ActionButton` is
    /// labelled from the offer of the frame the player *saw*; up to ~33 ms
    /// pass before the renderer acts on the tap, and `driver.step` has
    /// already recomputed `offer` from a fresher position by then. Handing
    /// the driver whatever is in reach *now* would mean a player who tapped
    /// "Eat" at a bush and drifted a step could find themselves drinking
    /// instead — an action they never chose, reported back as success. It
    /// also made `SurvivalDriver.take`'s own `offer?.id == point.id` guard
    /// (Moonshot M45: the caller is never the authority) a tautology that
    /// could not fire, which is how the bug stayed invisible.
    struct TakeRequest: Equatable, Sendable {
        /// Bumped per tap, and compared rather than watched for a rising
        /// edge, so a request is never handled twice.
        var count = 0
        /// What was in reach when the player tapped. `nil` only before the
        /// first tap of the session.
        var point: ForagePoint?

        mutating func tap(_ point: ForagePoint) {
            count += 1
            self.point = point
        }
    }

    /// What the player asked to put out, and **which fire they were looking
    /// at when they asked**.
    ///
    /// `TakeRequest`'s reasoning, for the other verb that names a thing.
    /// `ActionButton` is labelled from the action of the frame the player
    /// *saw*, and the render loop acts on the tap up to ~33 ms later, from a
    /// fresher position. A bare count would put out whatever is in reach by
    /// then: tap "Put it out" at one fire, be standing at another when the
    /// frame runs, and the other one goes out — a fire nobody chose,
    /// reported back as success. Carried with the request, the fire is
    /// something the handler can check is still the one in reach, and refuse
    /// when it is not.
    struct PutOutRequest: Equatable, Sendable {
        /// Bumped per tap, and compared rather than watched for a rising
        /// edge, so a request is never handled twice.
        var count = 0
        /// The fire that was on the button. `nil` only before the first tap
        /// of the session.
        var fireID: UUID?

        mutating func tap(_ fireID: UUID) {
            count += 1
            self.fireID = fireID
        }
    }

    let terrain: Terrain
    /// Where fires are kept, and the world they are kept under. **Both `nil`
    /// is a supported state, not an error** — no container in the
    /// environment, a container that does not know this package's models, a
    /// world that could not be created. The island still loads and you still
    /// walk it; it just cannot be built on, and has the one fire at spawn it
    /// always had. `WorldStore.resolve(in:islandAsset:)` is where "cannot" is
    /// decided.
    ///
    /// Handed to the coordinator, which is the only thing that may touch the
    /// store from then on: the render loop is where it is used, and the store
    /// is not thread-safe.
    let store: WorldStore?
    let worldID: UUID?
    @Binding var input: SIMD2<Double>
    @Binding var heading: Double
    /// Pushed OUT of the coordinator every frame, the opposite direction
    /// from `input`/`heading` — see `Coordinator.renderer(_:updateAtTime:)`.
    /// Task 6's `NeedsFeedback` and `ActionButton` are the reason these
    /// exist: both are driven by what the survival driver decided this
    /// frame, and neither lives inside this view's own hierarchy.
    @Binding var survivalState: SurvivalState
    /// The one button's verb right now, decided by `PlacementRules.action`
    /// from where the player stands and what is burning. It replaced the raw
    /// forage `offer` because only the coordinator has all of that to hand —
    /// the fires, the player, the terrain — and a verb chosen anywhere else
    /// would be a second opinion about the same question.
    @Binding var action: ContextualAction?
    /// Flows IN like `input`/`heading` rather than as a `Binding` — nothing
    /// outside this view needs to observe it change, only to cause a change.
    ///
    /// **Taps landing inside one frame deliberately coalesce into a single
    /// take.** Only the newest request is on the value the renderer reads,
    /// and it is handled once. That is the behaviour worth having: a spring
    /// is never exhausted, so letting two taps through in one frame would
    /// grant two drinks for what the player saw as one press. The counter
    /// exists to make "asked again" distinguishable from "never asked",
    /// not to queue.
    var takeRequest = TakeRequest()
    /// Ticks up when the player taps "Build a fire". Flows in like
    /// `wakeRequest`, and carries no payload for a different reason than
    /// waking has none: where the fire goes is wherever the player is
    /// standing when the request is *handled*, and whether that is allowed is
    /// the rules' call, asked again at that moment — not the button's.
    var buildRequest = 0
    /// Flows in like `takeRequest`, and carries its target for the same
    /// reason — see `PutOutRequest`.
    var putOutRequest = PutOutRequest()
    /// Ticks up when the player taps through `BlackoutView`. Flows in the
    /// same way and for the same reason as `takeRequest`, and carries no
    /// payload because there is only one thing waking can mean.
    var wakeRequest = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(terrain: terrain, survivalState: $survivalState, action: $action,
                    store: store, worldID: worldID,
                    takeRequest: takeRequest, buildRequest: buildRequest,
                    putOutRequest: putOutRequest, wakeRequest: wakeRequest)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        view.delegate = context.coordinator
        view.rendersContinuously = true
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 30      // F8 — a stable 30 beats an unstable 60
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        // Only the values that change per frame cross here, and they cross
        // together under one lock — see `Coordinator.Inbox`. The scene
        // itself is never rebuilt.
        //
        // Copied to locals first because the closure below is `@Sendable`
        // and `self` is a view value holding `Binding`s.
        let input = self.input
        let heading = self.heading
        let takeRequest = self.takeRequest
        let buildRequest = self.buildRequest
        let putOutRequest = self.putOutRequest
        let wakeRequest = self.wakeRequest
        context.coordinator.write {
            $0.input = input
            $0.heading = heading
            $0.take = takeRequest
            $0.build = buildRequest
            $0.putOut = putOutRequest
            $0.wake = wakeRequest
        }
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        let scene = SCNScene()
        let camera = FollowCamera()
        let player = PlayerNode()
        private let sun = IslandLook.makeSun()
        /// A `var`, and the only mutable piece of the world here, because
        /// **replacing it is what dying costs you** — see `wake(now:)`.
        private(set) var clock = SessionClock()
        private let terrain: Terrain
        private var lastFrame: TimeInterval = 0

        /// Every placed thing on the island, **the spawn fire included**: one
        /// node per live row in the store, and none for anything else. Not
        /// `private`, for the same reason `forageNodes` is not — whether a
        /// fire is drawn at all is something no rule can tell you, and on an
        /// island with no meters a fire that is missing, or one that is drawn
        /// and was never saved, is not cosmetic: the player cannot find out.
        let placementNodes: PlacementNodes
        /// Not `private`, for the same reason `driver` is not: the frame
        /// that reconciles what the player can see with what the rules say
        /// is there had no test until one could reach this.
        let forageNodes: ForageNodes
        /// Not `private`: the render loop's own wiring is the one thing in
        /// this file that no pure-rule test can reach, and it is where
        /// this task's real bug lived. `IslandSceneCoordinatorTests` drives
        /// frames through this coordinator and reads the driver's answers.
        let driver: SurvivalDriver

        /// The bindings `survivalState`/`action` are pushed into. Stored as
        /// `Binding`, not as a reference back to the `IslandSceneView`
        /// value itself: `IslandSceneView` is a struct, so holding one
        /// would only capture whatever `input`/`heading` were at
        /// `makeCoordinator` time, never a later one. A `Binding` reads and
        /// writes through to the SwiftUI storage that is actually live.
        private let survivalState: Binding<SurvivalState>
        private let action: Binding<ContextualAction?>

        /// Where fires are kept — the store and the world they are kept
        /// under, **both or neither**. `nil` is "playable, not placeable"
        /// (spec §8). Used only from the render loop once `init` is done:
        /// `WorldStore` is not thread-safe, which is why the store it is
        /// handed has a context of its own.
        private let kept: (store: WorldStore, worldID: UUID)?

        /// The fires burning right now, oldest first: the campfires among the
        /// store's live rows, **in the order the store gave them**.
        /// `PlacementRules.homeFire` is `fires.first`, and "you wake at your
        /// camp" holds only because `WorldStore.livePlacements` guarantees
        /// oldest-first — so nothing between the store and `driver` may sort,
        /// reverse, or pass them through a `Set`. (`read` does drop the extra
        /// copies of a fire two devices both wrote, and only drops: what is
        /// left keeps the order it came in.)
        ///
        /// A copy of what the store last said, so the rules and the button
        /// can be asked every frame without a fetch every frame. It is
        /// replaced whole by `refresh()` whenever the answer can have changed,
        /// and handed to `driver` in the same breath, so warmth can never
        /// follow a different set of fires than the button does.
        ///
        /// Readable from outside, for the reason `driver` is: `placementNodes`
        /// dedupes by id and `homeFire` is only ever the first, so on an island
        /// holding two rows for one fire both look right — only this list can
        /// say how many fires the rules were handed.
        private(set) var fires: [FirePosition]

        /// Resolved once and held for the session. `SkyController.apply` needs
        /// the daylight sky to put back at dawn, and it runs every frame — a
        /// bundle lookup per frame for a value that cannot change is the kind
        /// of cost that never shows up as a bug, only as a worse frame time.
        private let daySky = IslandLook.daySkyBackground(in: .module)

        /// Everything SwiftUI writes and the render loop reads.
        ///
        /// One struct behind one lock rather than three bare properties.
        /// `updateUIView` runs on the main thread; `SCNSceneRendererDelegate`
        /// callbacks are documented **not** to necessarily run on it — so
        /// every one of these crossed threads unsynchronised. `input` is
        /// the one that can genuinely tear rather than merely arrive late:
        /// a `SIMD2<Double>` is 16 bytes and two stores, and half of an old
        /// vector beside half of a new one is a step in a direction the
        /// player never pushed. Swift 6's concurrency checking rejects all
        /// three outright, and a standalone extraction (P39) is the most
        /// likely thing to want that mode.
        struct Inbox: Sendable {
            var input: SIMD2<Double> = .zero
            var heading: Double = 0
            /// Consumed on the renderer thread rather than acted on the
            /// moment SwiftUI notices the tap, which keeps every mutation
            /// of `driver` on the one thread that already owns it —
            /// `driver.step` runs in that same callback, so taking from
            /// `updateUIView` would race the `step` call a few lines above
            /// it in this file.
            var take = TakeRequest()
            /// Bumped when the player taps "Build a fire". A count, read once
            /// per frame and compared against what was last handled, exactly
            /// like `wake` and for the same reason: it can be neither acted
            /// on twice nor missed once.
            var build = 0
            /// Which fire to put out, and the tap that asked — see
            /// `PutOutRequest`.
            var putOut = PutOutRequest()
            /// Bumped when the player taps through the blackout. A count
            /// rather than a flag for the same reason `TakeRequest` carries
            /// one: compared against what was last handled, so it can never
            /// be acted on twice or missed once.
            var wake = 0
        }

        /// The longest a single frame is allowed to charge for. Named
        /// because two separate decisions now read it — how far the player
        /// moves and how much of a need drains, and how far the day
        /// advances — and they have to be the same number or the island
        /// would charge for time it refused to simulate.
        static let maxFrameSeconds: TimeInterval = 0.1

        private static let log = Logger(subsystem: "FarshoreKit", category: "IslandScene")

        private let inbox: OSAllocatedUnfairLock<Inbox>
        /// Seeded from the request the view already held at construction,
        /// not from zero: a coordinator built after the player had already
        /// tapped would otherwise read a nonzero count as a fresh request
        /// and take something on its very first frame.
        private var lastHandledTakeRequest: Int
        /// Seeded for the same reason, and the stakes are higher: an
        /// unseeded counter would wake a player who is not dead, which on
        /// the very first frame means resetting the clock of a session
        /// nobody has died in yet.
        private var lastHandledWake: Int
        /// Seeded for the same reason as the others, and what an unseeded
        /// count costs is a fire nobody asked for: a coordinator built after
        /// the player had already tapped would read a nonzero count as a fresh
        /// request and put one down on its first frame, wherever the player
        /// happened to be standing — or put out the one they were standing at.
        private var lastHandledBuild: Int
        private var lastHandledPutOut: Int

        func write(_ mutate: @Sendable (inout Inbox) -> Void) {
            inbox.withLock(mutate)
        }

        /// `store` and `worldID` are both or neither. With neither, the island
        /// is what slice 2 shipped: one fire at spawn, held in memory, and
        /// nothing to build with.
        ///
        /// Run on the main thread, before the render loop exists. It reads
        /// the store and may write the spawn fire to it; from the first frame
        /// on, the render loop is the store's only user.
        init(terrain: Terrain, survivalState: Binding<SurvivalState>,
             action: Binding<ContextualAction?>,
             store: WorldStore?, worldID: UUID?,
             takeRequest: TakeRequest = TakeRequest(), buildRequest: Int = 0,
             putOutRequest: PutOutRequest = PutOutRequest(), wakeRequest: Int = 0) {
            self.terrain = terrain
            self.survivalState = survivalState
            self.action = action
            let kept = store.flatMap { store in worldID.map { (store: store, worldID: $0) } }
            self.kept = kept
            inbox = OSAllocatedUnfairLock(initialState: Inbox(take: takeRequest, build: buildRequest,
                                                              putOut: putOutRequest, wake: wakeRequest))
            lastHandledTakeRequest = takeRequest.count
            lastHandledBuild = buildRequest
            lastHandledPutOut = putOutRequest.count
            lastHandledWake = wakeRequest

            // Built once, here, and held for the session — same reasoning as
            // `player`/`camera` above: a scene is state, not something
            // derived from a view's body (task brief).
            let forage = ForageField.points(in: terrain,
                                            berries: ForageField.berriesPerIsland,
                                            springs: ForageField.springsPerIsland)
            // **The driver is built from what the store says is alight, never
            // from a spawn fire that `setFires` corrects later.** Built that
            // way, frame one would run against a fire that may have been put
            // out in an earlier session — the player warm beside a fire the
            // picture does not show, or cold beside one it does.
            let placed = Self.openingPlacements(terrain: terrain, kept: kept)
            let fires = Self.campfires(in: placed)
            self.fires = fires
            placementNodes = PlacementNodes(on: terrain)
            forageNodes = ForageNodes(points: forage, on: terrain)
            driver = SurvivalDriver(fires: fires,
                                    points: forage,
                                    seaLevel: terrain.definition.seaLevel)

            super.init()
            IslandLook.configure(scene: scene, bundle: .module)
            scene.rootNode.addChildNode(TerrainNode(terrain: terrain,
                                                    material: IslandLook.groundMaterial(in: .module)))
            scene.rootNode.addChildNode(sun)
            scene.rootNode.addChildNode(placementNodes)
            scene.rootNode.addChildNode(forageNodes)
            player.attach(CharacterLoader.make(in: .module))
            scene.rootNode.addChildNode(player)
            scene.rootNode.addChildNode(camera)

            placementNodes.reconcile(Self.drawn(placed))

            // You start the session at your own camp (task brief): the oldest
            // fire still burning, which is the one at the island centre
            // unless you moved it.
            let home = homePosition
            player.place(x: home.x, z: home.z, on: terrain)
            camera.follow(player, heading: 0)
        }

        /// You went out. You woke at the fire, at dawn.
        ///
        /// **Death costs the session, not the island (F3), and the clock is
        /// where that cost is actually charged.** The other two lines here
        /// give something back — `revive` fills the needs, and the player
        /// is put somewhere safe — so without the third, dying would be
        /// free, or better than free at the end of a bad night. Replacing
        /// the clock is what takes something: the island is exactly as you
        /// left it, every bush you picked is still picked, nothing built is
        /// lost, and the day you were most of the way through is gone.
        ///
        /// It is also the reason the clock could stay session-scoped in the
        /// first place. Persistent decay was rejected because a partner's
        /// busy week must not be damage to your island; the flip side is
        /// that a survival loop needs *something* real to lose, and a
        /// session is the only thing here that is yours alone to lose.
        ///
        /// Takes `now` rather than reading the clock itself so the promise
        /// — that the moment you wake reads as dawn — is exactly, not
        /// approximately, testable.
        func wake(now: Date) {
            driver.revive()
            let home = homePosition
            player.place(x: home.x, z: home.z, on: terrain)
            clock = SessionClock(startedAt: now)
        }

        /// Where you wake, and where each session begins: at the oldest fire
        /// still burning (`PlacementRules.homeFire`) — your own camp, which is
        /// the spawn fire unless you deliberately moved it. The middle of the
        /// island when no fire is burning at all, which only happens when the
        /// store would not save the spawn fire: a player has to be put
        /// somewhere.
        private var homePosition: (x: Double, z: Double) {
            if let home = PlacementRules.homeFire(among: fires) {
                return (x: home.x, z: home.z)
            }
            return terrain.centre
        }

        /// A live placement as plain values. A fetched model is only good
        /// while its context is, and the context behind this store is the
        /// render loop's alone; the rules and the scene need four numbers
        /// from it anyway.
        private struct Placed {
            let id: UUID
            let kind: PlacementKind
            let x: Double
            let z: Double
        }

        /// What the store says is live, oldest first — or `nil` when there is
        /// no store or it cannot be read, which callers must not mistake for
        /// "nothing is live".
        ///
        /// **One placement per id, because the store may hold two rows for
        /// one.** Two devices that each wrote the spawn fire before syncing
        /// leave both rows behind, and CloudKit cannot be told they are the
        /// same. This is the one read the cap, the button, the warmth, the
        /// nodes and the "is a fire burning?" question all go through, so
        /// collapsing here is what makes them agree on how many fires there
        /// are — see `WorldStore.collapsingDuplicates` for which copy is kept.
        private static func read(_ kept: (store: WorldStore, worldID: UUID)?) -> [Placed]? {
            guard let kept else { return nil }
            do {
                let rows = try kept.store.livePlacements(worldID: kept.worldID)
                return WorldStore.collapsingDuplicates(rows)
                    .map { Placed(id: $0.id, kind: $0.placementKind, x: $0.x, z: $0.z) }
            } catch {
                log.error("could not read the world's placements: \(error.localizedDescription)")
                return nil
            }
        }

        /// The fires among them, in the order given: `filter` and `map` and
        /// nothing else, because position zero is home. A row this build
        /// cannot name (`.unknown`, written by a later one) is not a fire — it
        /// does not warm you, does not count against the cap, and does not
        /// stop a fire being built beside it.
        private static func campfires(in placed: [Placed]) -> [FirePosition] {
            placed.filter { $0.kind == .campfire }
                .map { FirePosition(id: $0.id, x: $0.x, z: $0.z) }
        }

        private static func drawn(_ placed: [Placed])
            -> [(id: UUID, kind: PlacementKind, x: Double, z: Double)] {
            placed.map { (id: $0.id, kind: $0.kind, x: $0.x, z: $0.z) }
        }

        /// What is live when the coordinator is built, after writing the spawn
        /// fire if no fire is burning.
        ///
        /// **The spawn fire is a row like any other**: written here on a
        /// first launch, found and left alone on every launch after. The
        /// condition is "no fire is burning", read from the store — never
        /// "this is a new install", held somewhere else — so a second launch,
        /// or a second coordinator over the same store, writes nothing, and
        /// there is one code path for every fire.
        ///
        /// **Its id is derived from the world; every other fire's is random.**
        /// This is the one placement that every device writes for itself, and a
        /// second device that launches before sync arrives finds the same empty
        /// world and writes it again — so the two must come out as the same
        /// fire. See `FarshorePlacement.spawnFireID` for why a fire the player
        /// *builds* must not be treated the same way.
        ///
        /// Three ways it falls short, and none is a crash:
        /// - **No store.** The fire is a plain value with no row, because
        ///   there is nowhere to keep one. The island is slice 2's island,
        ///   and a player who cannot build can still get warm.
        /// - **The store will not read.** Nothing is written: failing to read
        ///   is not the same as there being nothing there, and a spawn fire
        ///   written on a guess is a second spawn fire.
        /// - **The store will not save the spawn fire.** No fire, and so no
        ///   node for one — a picture of a fire that is not in the store is
        ///   worse than a visible gap. The next launch tries again.
        private static func openingPlacements(terrain: Terrain,
                                              kept: (store: WorldStore, worldID: UUID)?) -> [Placed] {
            let middle = terrain.centre
            guard let kept else {
                return [Placed(id: UUID(), kind: .campfire, x: middle.x, z: middle.z)]
            }
            guard let live = read(kept) else { return [] }
            guard campfires(in: live).isEmpty else { return live }
            do {
                try kept.store.place(kind: .campfire, x: middle.x, z: middle.z,
                                     worldID: kept.worldID,
                                     id: FarshorePlacement.spawnFireID(worldID: kept.worldID),
                                     now: Date())
            } catch {
                log.error("could not save the spawn fire: \(error.localizedDescription)")
                return live
            }
            return read(kept) ?? live
        }

        /// Brings everything that follows the store back in line with it —
        /// the fires the rules and the button see, the fires warmth is
        /// measured against, and the nodes that are drawn — from **one read**,
        /// so the three cannot disagree. A no-op when the store cannot be
        /// read, which leaves all three as they were.
        ///
        /// Called from the render loop only: `driver.setFires` is a single
        /// array assignment and is not thread-safe, and this is where `step`
        /// already runs.
        private func refresh() {
            guard let placed = Self.read(kept) else { return }
            fires = Self.campfires(in: placed)
            driver.setFires(fires)
            placementNodes.reconcile(Self.drawn(placed))
        }

        /// The player asked for a fire where they are standing.
        ///
        /// **Asks the rules again, here** (M45: the caller is never the
        /// authority). The button was labelled from last frame's answer; the
        /// cap, the spacing and the shoreline are decided by the one function
        /// that owns them, against where the player is standing now. A refusal
        /// is a legitimate outcome and does nothing at all — no row, no node.
        ///
        /// **A fire exists when the store says so, and not before.**
        /// `refresh()` reads the store back whether or not the write worked,
        /// so the picture is what was kept and never what was attempted: a
        /// save that fails draws nothing. The verb stays on the button —
        /// nothing about the rules' answer changed — and the player can try
        /// again.
        private func build(playerHeight: Double, now: Date) {
            guard let kept,
                  PlacementRules.canBuild(atX: player.worldX, z: player.worldZ,
                                          playerHeight: playerHeight,
                                          seaLevel: terrain.definition.seaLevel,
                                          fires: fires) else { return }
            do {
                // No `id:` — on purpose. A built fire gets a fresh random id
                // because building is a choice, and two fires built by two
                // hands are two fires: deriving this id would make them one.
                // Only the spawn fire is derived (`openingPlacements`).
                try kept.store.place(kind: .campfire, x: player.worldX, z: player.worldZ,
                                     worldID: kept.worldID, now: now)
            } catch {
                Self.log.error("could not save a fire: \(error.localizedDescription)")
            }
            refresh()
        }

        /// The player asked to put out the fire that was on the button.
        ///
        /// Refused unless that fire is **still the one the rules would let
        /// them put out from where they stand now** — which is also what keeps
        /// the last fire alight, because `fireToPutOut` never offers it.
        /// Death wakes you at a fire; with none left there is nowhere to wake.
        private func putOut(_ tapped: UUID, now: Date) {
            guard let kept,
                  PlacementRules.fireToPutOut(atX: player.worldX, z: player.worldZ,
                                              fires: fires) == tapped else { return }
            do {
                // Any copy will do as the handle: `remove` tombstones every row
                // that carries the id, which is what makes a fire that two
                // devices both wrote actually go out.
                if let row = try kept.store.livePlacements(worldID: kept.worldID)
                    .first(where: { $0.id == tapped }) {
                    try kept.store.remove(row, now: now)
                }
            } catch {
                Self.log.error("could not put out a fire: \(error.localizedDescription)")
            }
            refresh()
        }

        /// What the one button offers this frame: the rules' answer, minus
        /// anything that needs somewhere to write when there is nowhere.
        private func contextualAction(playerHeight: Double) -> ContextualAction? {
            let offered = PlacementRules.action(offer: driver.offer,
                                                playerX: player.worldX, playerZ: player.worldZ,
                                                playerHeight: playerHeight,
                                                seaLevel: terrain.definition.seaLevel,
                                                fires: fires)
            switch offered {
            case .some(.take), .none: return offered
            case .some(.buildFire), .some(.putOut): return kept == nil ? nil : offered
            }
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            // One read, one lock acquisition, one snapshot for the whole
            // frame. Reading the properties one at a time would let the
            // main thread land a tap between two of them, so the player
            // could walk on this frame's input toward last frame's offer.
            let inbox = self.inbox.withLock { $0 }

            // Before anything else this frame. Waking moves the player and
            // replaces the clock, and every line below wants to run against
            // where they actually are and what time it actually is.
            if inbox.wake != lastHandledWake {
                lastHandledWake = inbox.wake
                wake(now: Date())
            }

            // First frame has no previous timestamp; a dt of `time` itself
            // would teleport the player across the island on frame one.
            let elapsed = lastFrame == 0 ? 0 : time - lastFrame
            let dt = min(elapsed, Self.maxFrameSeconds)
            // Whatever the cap threw away was time nobody was playing —
            // the app was backgrounded, or the phone was busy. The needs
            // already refuse to charge for it, because they are stepped by
            // `dt`; the DAY has to refuse too, or F3's promise holds for
            // hunger and thirst and quietly fails for nightfall. Without
            // this, a twelve-minute phone call in the middle of a
            // twenty-minute day is a night you did not live through.
            if elapsed > dt {
                clock = clock.advancingStart(by: elapsed - dt)
            }
            lastFrame = time

            player.step(input: inbox.input, heading: inbox.heading, dt: dt, terrain: terrain)
            camera.follow(player, heading: inbox.heading)

            let now = Date()
            let isNight = clock.isNight(at: now)
            // Sampled once: whether the player is in the sea and whether a
            // fire may be built here are the same question about the same
            // spot, and should not be answered from two samples.
            let height = terrain.height(atX: player.worldX, z: player.worldZ)
            driver.step(playerX: player.worldX, playerZ: player.worldZ, playerHeight: height,
                       dt: dt, isNight: isNight, now: now)

            // `!=`, not "became true": a counter that ticked twice between
            // two frames must still only be handled once here, and `take`
            // itself is what decides whether it succeeds — this only asks.
            //
            // The point comes from the REQUEST, never from `driver.offer`,
            // which `step` above has already recomputed from this frame's
            // position. Asking for what the player tapped is what lets
            // `take` refuse when they have since walked off it, instead of
            // silently substituting whatever is in reach now.
            if inbox.take.count != lastHandledTakeRequest {
                lastHandledTakeRequest = inbox.take.count
                if let tapped = inbox.take.point {
                    driver.take(tapped, now: now)
                }
            }

            // Changes to what is built are handled exactly as take and wake
            // are: read once from the snapshot above, compared against what
            // was last handled, and seeded at construction so a request
            // already waiting is never replayed.
            //
            // After `driver.step`, so the rules see where the player stands
            // THIS frame, and before the nodes, night and action below, so a
            // fire built or put out on this frame is drawn, lit and offered
            // on this frame rather than one late. Warmth follows from the
            // next `step`.
            if inbox.build != lastHandledBuild {
                lastHandledBuild = inbox.build
                build(playerHeight: height, now: now)
            }
            if inbox.putOut.count != lastHandledPutOut {
                lastHandledPutOut = inbox.putOut.count
                if let tapped = inbox.putOut.fireID {
                    putOut(tapped, now: now)
                }
            }

            // After the take, so a bush picked on this very frame is gone
            // on this very frame rather than one late.
            forageNodes.reconcile(pickedAt: driver.pickedAt, now: now)

            // Every fire, not one: a fire built anywhere on the island
            // brightens after dark like the one at spawn.
            placementNodes.setNight(isNight)
            SkyController.apply(timeOfDay: clock.timeOfDay(at: now),
                                sun: sun, scene: scene, daySky: daySky)

            // Pushed out on the main thread, deliberately: `updateAtTime` is
            // documented to run on SceneKit's own rendering thread, not
            // necessarily the main thread, and mutating SwiftUI-owned state
            // off the main thread is undefined behaviour there even when it
            // happens not to crash. `async` rather than `sync` because this
            // callback cannot afford to block on the main run loop scheduling
            // it back in — the next frame is due in 1/30 s regardless.
            let state = driver.state
            // After the requests above, so a fire built or put out this frame
            // is already reflected. (A bush taken this frame stays offered
            // for one more: `driver.offer` is only recomputed by `step`, and
            // a second tap on it is refused.)
            let currentAction = contextualAction(playerHeight: height)
            DispatchQueue.main.async { [survivalState, action] in
                survivalState.wrappedValue = state
                action.wrappedValue = currentAction
            }
        }
    }
}
