import SceneKit
import os

/// What the rest of the game is told about the island, whenever it changes.
///
/// Changes only: the island is drawn thirty times a second and next to none of
/// those frames has news in it. The needs are rounded to the hundredth and the
/// hour to the few seconds for the same reason — nobody can see less.
struct IslandReport: Equatable, Sendable {
    /// Everything the island has to be told apart by, to be worth looking at.
    var needs: SurvivalState = .rested
    /// What the one button does right now, decided by `PlacementRules.offer` from
    /// where the player stands and what is burning.
    var offer = Offer.nothing
    var action: ContextualAction? { offer.main }
    /// What they have on their back.
    var carried = Stock.none
    var tools: Set<Tool> = []
    /// What they are standing at and cannot carry any more of.
    var noRoomFor: Supply?
    /// Whether the fire they are at is burning down and wants wood, or has gone out for want
    /// of it.
    var isFireLow = false
    /// Whether what they were carrying lies where they fell.
    var hasDropped = false
    /// How many times they have struck a tree since the island was there, and pushed their spade into the ground, how many trees have hit
    /// that, and how many logs that they had on their shoulder: one more is something to be felt.
    var strokes = 0, digs = 0, falls = 0, thuds = 0
    /// What their spade is good for where they stand, on a button of its own. And why the ground is not made level there, if it is not.
    var spade = Offer.nothing, notLevelled: DiggingRules.NotLevelled?
    /// What can be had out of the rack that they stand at, on a button for each kind of it. Empty where there is none.
    var shelf: [Supply: Offer] = [:]
    /// What somebody else has left in it for them, and how many times there was something since the island was there.
    var gift: Gift?
    struct Gift: Equatable, Sendable { let n: Int, what: Stock }
    /// What there is to be done with their spear, and how many animals it has hit since the island was there.
    var aim = Aim.none, hits = 0
    enum Aim: Equatable, Sendable {
        /// They have none, or no hand for it.
        case none
        case atHand
        /// They stand there with it. It would go off if they let go of it now, or not yet. And whether there is an animal in the middle of the picture.
        case aims(isReady: Bool, isOnQuarry: Bool)
    }
    /// What there is to be done with their rod, as long as they have it in front of them. And how many times there was something of it to be felt since the island was there: the float
    /// came down, one tried it, one had it, went off to one side, got away, and was out of the water.
    var line = Line()
    struct Line: Equatable, Sendable { var state = Hooking.State.none, casts = 0, nibbles = 0, bites = 0, dashes = 0, losses = 0, catches = 0 }
    /// What would keep them awake if they lay down now, where there is a shelter to do that in.
    var awake: SleepRules.Awake?
    /// Whether they are asleep: from when it gets dark before their eyes until they are up again. And what has woken them, if it was
    /// something that they need.
    var isAsleep = false, wokenBy: Need?
    /// Whether it is getting dark before their eyes, or not light again yet. Nothing is to be read then.
    var isDim = false
    /// Whether they wake up at a shelter when they pass out, and not at a fire.
    var isHomeAShelter = false
    /// 0 at dawn, as `SessionClock` has it, and how many whole days before that.
    var hour = 0.0
    var day = 0
    /// Whether the island is the player's to walk about on, or still being
    /// shown to them.
    var isPlaying = false
    /// Whether there is a picture yet.
    var isDrawn = false
    /// How finely it can be drawn and still keep up — see `FrameGovernor`.
    var sharpness = 1.0
    /// How often something was written down since the island was there.
    var edition = 0

    /// What is on the button now that this is on. Their spade has one of its own, and so has each kind of thing in a rack.
    func offer(beside action: ContextualAction) -> Offer {
        switch action {
        case .dig, .level: return spade
        case .takeOut(_, let supply), .takeLots(_, let supply): return shelf[supply] ?? .nothing
        default: return offer
        }
    }

    static func rounded(_ needs: SurvivalState) -> SurvivalState {
        // Up, so that the last hundredth is not mistaken for nothing: nothing
        // is dead.
        func near(_ value: Double) -> Double { (value * 100).rounded(.up) / 100 }
        return SurvivalState(warmth: near(needs.warmth), water: near(needs.water), food: near(needs.food))
    }
}

/// The island, running: the scene, whoever is in it, and the loop that draws
/// them.
///
/// Built **once** and held for as long as the game is. A 3D scene is state, not
/// something derived from a view's body; rebuilding it on a view update is the
/// mistake that restarted Moonshot's replay from frame one on every unrelated
/// change (M51) and, in a worse form, froze the app outright (M42).
///
/// Building it takes the better part of a second, so it is built off the main
/// thread. From the first frame on, everything in here belongs to whatever
/// thread SceneKit draws on, and the rest of the game reaches it in two ways
/// only: `write` and `ask` going in, `report` coming out.
final class IslandEngine: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    /// Something the player asked for by pressing the button.
    ///
    /// **It carries what they were looking at when they asked.** The button is
    /// labelled from the frame the player *saw*; up to ~33 ms pass before the
    /// loop acts on the tap, and by then it has a fresher position. Acting on
    /// whatever is in reach *now* would mean a player who tapped "Eat" at a
    /// bush and drifted a step could find themselves drinking instead, or
    /// putting out a fire they never chose — reported back as success. With the
    /// thing named, the rules can check that it is still the one in reach, and
    /// refuse when it is not.
    ///
    /// Building carries nothing: a fire goes wherever the player is standing
    /// when the request is *handled*, and whether that is allowed is asked again
    /// at that moment.
    enum Request: Equatable, Sendable {
        case take(ForagePoint)
        /// A sweet potato into the open earth in front of them.
        case plant
        /// What they left where they fell.
        case takeBack
        /// Their spear, where it came down.
        case takeSpear
        /// The meat of that deer.
        case takeMeat(Int)
        /// That crab, or that hare.
        case takeWhole(Catch)
        /// They aim that. They let go of it, or do not throw it after all.
        case aim, letGo, lower
        /// A stick on that fire, and a piece of meat over it.
        case feed(UUID)
        case roast(UUID, Supply)
        case build
        case putOut(UUID)
        case make(Tool)
        /// A hole where they look, and all the ground round them as high as it is under their feet.
        case dig, level
        /// Their float out to where they look, and up with it.
        case fish, strike
        /// That tree (`Tree.name`), until it falls. And that is enough of it.
        case cutDown(Int)
        case stop
        /// A log onto their shoulder, off it again, and onto that fire.
        case lift(LogName)
        case putDown
        case burn(UUID)
        /// A shelter that begins with the one on their shoulder, that one into a shelter, and the last one out of it again.
        case buildShelter
        case placeLog(UUID)
        case takeLog(UUID)
        /// A rack in front of them, everything into that one that they carry, one of those out of it or as many as they can carry, and the rack down again.
        case buildRack
        case putIn(UUID)
        case takeOut(UUID, Supply, isAll: Bool)
        case takeDown(UUID)
        /// A trap ahead of them, the hare out of that one, and one without a hare down again.
        case buildTrap
        case takeFromTrap(UUID)
        case takeTrapDown(UUID)
        /// To sleep in that shelter, and enough of that.
        case sleep(UUID)
        case getUp
        /// They have come round from a blackout.
        case wake

        /// Whether it is for somebody with a log on their shoulder. All else they need their hands for.
        var isWithALog: Bool {
            switch self {
            case .putDown, .burn, .buildShelter, .placeLog: return true
            case .take, .plant, .takeBack, .takeSpear, .takeMeat, .takeWhole, .aim, .letGo, .lower, .feed, .roast, .build, .putOut, .make, .dig, .level, .cutDown, .stop, .lift, .takeLog, .buildRack, .putIn, .takeOut, .takeDown, .buildTrap, .takeFromTrap, .takeTrapDown, .sleep, .getUp, .wake, .fish, .strike: return false
            }
        }
    }

    /// Everything the game writes and the loop reads, behind one lock and read
    /// in one go. Read one at a time, the main thread could land a tap between
    /// two of them, and the player would walk on this frame's thumb toward last
    /// frame's offer. `input` could tear outright: a `SIMD2<Double>` is two
    /// stores, and half of an old one beside half of a new one is a step in a
    /// direction nobody pushed.
    struct Inbox: Sendable {
        /// `(x: strafe, y: forward)`, each −1…1.
        var input: SIMD2<Double> = .zero
        /// Where the player means to be looking.
        var heading: Double = 0
        var pitch: Double = FollowCamera.restingPitch
        /// Whether a finger is still turning the view, or has let it go.
        var isLooking = false
        /// What they are leaning on a button for, if that has to be held.
        var held: ContextualAction?
        /// What the camera is there to show, and how long to take getting there.
        var framing = Cinema.Framing.follow
        var glide = 0.0
        /// Whether the camera should keep from drifting about for the look of it.
        var isStill = false
        /// What the screen is asking for.
        var framesPerSecond = 30
        /// Pressed and not handled yet. Emptied by the loop, so nothing in it
        /// can be handled twice or missed.
        fileprivate(set) var asked: [Request] = []
    }

    let scene = SCNScene()
    let camera = FollowCamera()
    let player = PlayerNode()
    /// The sky, the sea and the light, and everything about them that changes
    /// with the hour.
    private let atmosphere: Atmosphere
    /// The woods and the stones. `nil` if their file is missing: a bare island
    /// can still be played.
    private let greenery: Greenery?
    private let props: Props?
    /// The trees that can be cut down, and what there is of those that were. There are none where there is
    /// nothing to be seen of them. Not `private`, for the same reason as the fires.
    let woodcutting: Woodcutting?
    /// Not `private`, for the same reason either.
    let fauna: Fauna
    let splashes = Splashes()
    let spearing: Spearing
    let hooking: Hooking
    let spadework: Spadework
    /// What cannot be walked through: the trunks and stones, which never
    /// change, and the fires, which do.
    private(set) var obstacles: Obstacles
    /// A `var`, because **replacing it is what dying costs you** — see
    /// `wake(now:)`.
    private(set) var clock = SessionClock()
    private var terrain: Terrain
    /// What grows or lies on it.
    private let cover: GroundCover?
    /// The ground, as it is drawn. `nil` in an engine that nobody looks at.
    private let ground: TerrainNode?
    /// Everything there is to be had: to eat and drink, and then to carry off.
    let forage: [ForagePoint]
    /// Where all of that is. A tree rather does not come down on it.
    private let yields: [SIMD2<Double>]
    private var lastFrame: TimeInterval = 0
    /// SceneKit's clock at the first frame. It counts from when the phone was
    /// switched on, which is a number too big to make waves with.
    private var began: TimeInterval = 0
    /// The time of day where the player is, which is what a day on the island is
    /// measured against. Only a test has another one.
    var wallClock: () -> Date = Date.init
    private var lastSeen: Date?
    /// The player has been moved rather than has moved: the camera goes with
    /// them at once, and does not sweep across the island to catch up.
    private var isCut = true
    private(set) var cinema: Cinema
    /// Whether they have gone down, so that they only do it once.
    private var isDown = false
    /// Where the camera is actually looking, which is a breath behind where the
    /// finger says.
    private var look = (heading: 0.0, pitch: FollowCamera.restingPitch)
    /// And what it does of itself.
    private(set) var vantage = Vantage()
    private var jolt = Jolt()
    /// What the clouds and the waves run on. Only ever goes up.
    private var weather = 0.0

    /// Every placed thing on the island, **the spawn fire included**: one node
    /// per live row in the store, and none for anything else. Not `private`:
    /// whether a fire is drawn at all is something no rule can tell you, and on
    /// an island with no meters a fire that is missing, or one that is drawn and
    /// was never saved, is not cosmetic: the player cannot find out.
    let placementNodes: PlacementNodes
    /// Not `private`, for the same reason.
    let forageNodes: ForageNodes
    /// What they pull out of the ground, and what they leave of it.
    let pulled: Pulled?
    /// Not `private`: the loop's own wiring is the one thing in this file that
    /// no pure-rule test can reach.
    let driver: SurvivalDriver

    let marks = Marks()
    private let breath = Breath()
    /// Not `private`, for the same reason as the fires. And what lies beside them while they sleep.
    let heap: Heap, beside: Heap
    /// What they keep their things in, as it is drawn.
    let shelves: Racks
    /// And what they catch hares with.
    let cages: Traps

    /// The one that they are sleeping through.
    private(set) var night: Night?
    /// What nobody sees of taking the meat of a deer.
    private(set) var blink: Blink?
    /// What grows on the island and is lower than a tree: it can be in the way of whoever looks at something.
    private let plants: [IslandThing]
    /// The trees that nobody cuts down.
    private let bent: [IslandThing]

    /// Whoever makes the sound, and what they are to be told. Both or neither:
    /// nobody works out what could be heard where nothing is listening.
    private let heard: (by: Loudspeaker, from: Listener)?

    /// **Everybody who keeps the ground.** They go by the one that they have been given, and see nothing of what somebody does to it until they are given another.
    private var grounded: [any Grounded] {
        let all: [(any Grounded)?] = [ground, greenery, woodcutting, fauna, spearing, heap, beside, shelves, cages, placementNodes, forageNodes, heard?.from]
        return all.compactMap { $0 }
    }
    /// The ground is like that from now on, for all of them. Only in the loop: they are all drawn from there.
    /// - Returns: where it was not before.
    @discardableResult func reshape(to earth: Earthwork) -> Set<CellIndex> {
        let cells = earth.changed(from: terrain.earth)
        guard !cells.isEmpty else { return [] }
        terrain.earth = earth
        // Where there was room for something there can be a hole now.
        (sited, racked, denned) = (nil, nil, nil)
        for one in grounded { one.terrain = terrain }
        for one in grounded { one.hasChanged(at: cells) }
        return cells
    }

    /// Where fires are kept — the store and the world they are kept under,
    /// **both or neither**. `nil` is "playable, not placeable" (spec §8). Used
    /// only from the loop once `init` is done: `WorldStore` is not thread-safe,
    /// which is why the store it is handed has a context of its own.
    private let kept: (store: WorldStore, worldID: UUID)?

    /// The fires burning right now, oldest first: the campfires among the
    /// store's live rows, **in the order the store gave them**.
    /// `PlacementRules.homeFire` is `fires.first`, and "you wake at your camp"
    /// holds only because `WorldStore.livePlacements` guarantees oldest-first —
    /// so nothing between the store and `driver` may sort, reverse, or pass them
    /// through a `Set`. (`Survey.fires` does drop the extra copies of a fire two devices
    /// both wrote, and only drops: what is left keeps the order it came in.)
    ///
    /// A copy of what the store last said, so the rules and the button can be
    /// asked every frame without a fetch every frame. It is replaced whole by
    /// `refresh()` whenever the answer can have changed, and handed to `driver`
    /// in the same breath, so warmth can never follow a different set of fires
    /// than the button does.
    private(set) var fires: [FirePosition]
    /// Where they are at home. It is found out again before anybody is put there: see `findHome`.
    private(set) var home: Home
    /// The shelter that they finished or slept in last themselves, and when somebody was at each of them last.
    private var sleepsIn: UUID?, used: [UUID: Date]

    /// The longest a single frame is allowed to charge for. Named because two
    /// separate decisions read it — how far the player moves and how much of a
    /// need drains, and how far the day advances — and they have to be the same
    /// number or the island would charge for time it refused to simulate.
    static let maxFrameSeconds: TimeInterval = 0.1
    /// Frames drawn before anybody is shown one, looking a different way in
    /// each, all the way round. The first time the graphics chip meets a thing
    /// is a stutter, and this is where nobody sees it.
    static let framesUnseen = 6

    private static let log = Logger(subsystem: "FarshoreKit", category: "Island")

    private let inbox: OSAllocatedUnfairLock<Inbox>
    private let report: @MainActor (IslandReport) -> Void
    /// Not `private`: a picture is over before whoever listens is told of it.
    private(set) var reported = IslandReport()
    private var framesDrawn = 0
    private var governor = FrameGovernor(target: 1 / 30)
    /// Which way the title looks, and the first thing a player sees: out over
    /// the water, if there is water to be seen from their fire.
    private(set) var outlook: Double

    func write(_ mutate: @Sendable (inout Inbox) -> Void) {
        inbox.withLock(mutate)
    }

    /// What it has been told and has not been told otherwise since.
    var told: Inbox { inbox.withLock { $0 } }

    /// Presses of the same thing inside one frame are one press: nobody has
    /// thumbs that fast, and a spring is never used up, so letting both through
    /// would be two drinks for what the player felt as one.
    func ask(_ request: Request) {
        inbox.withLock { if $0.asked.last != request { $0.asked.append(request) } }
    }

    /// `store` and `worldID` are both or neither. With neither there is one fire
    /// at the landing, held in memory, and nothing to build with.
    ///
    /// Reads the store and may write the spawn fire to it; from the first frame
    /// on, the loop is the store's only user. May be called on any thread.
    ///
    /// `isDressed: false` leaves out everything that is only there to be looked
    /// at — ground, woods, people — and all of the rules in. It is how a test
    /// can drive thirty of these in the time one takes to load.
    ///
    /// - Parameters:
    ///   - phone: which phone that is, the same every time: see `FarshoreTally`.
    ///   - dawn: when the day begins, for the animals. They are somewhere else every day, and some may be gone.
    init(terrain island: Terrain, store: WorldStore?, worldID: UUID?, phone: UUID = UUID(), isDressed: Bool = true,
         who: Person.Who = .woman, opening framing: Cinema.Framing = .follow, dawn: Date = Date(timeIntervalSinceReferenceDate: 0), sound: Loudspeaker? = nil,
         report: @escaping @MainActor (IslandReport) -> Void = { _ in }) {
        self.report = report
        let kept = store.flatMap { store in worldID.map { (store: store, worldID: $0) } }
        (self.kept, self.phone) = (kept, phone)
        cinema = Cinema(framing)

        let grown = IslandThings.load(island.definition, from: .module)
        let (food, lying, wild) = ForageField.everything(in: island, among: grown)
        var loose = lying
        let forage = food + loose.map(\.point) + wild, trees = FellingRules.trees(among: grown, besides: food)
        self.forage = forage
        yields = forage.map { SIMD2($0.x, $0.z) }
        let survey = Self.survey(kept, among: trees, on: island, for: phone)
        crops = survey?.crops ?? []
        // All of that is worked out from the island as it always was. From here on it is as somebody has left it.
        var changed = island.levelled(at: forage.filter { $0.kind == .spring }.map { SIMD2($0.x, $0.z) })
        // The earth over what they have planted is not in that: see `bare`.
        changed.earth = survey?.ground ?? Earthwork()
        let terrain = changed
        self.terrain = terrain
        let cover = isDressed || sound != nil ? GroundCover.load(for: terrain, from: .module) : nil
        self.cover = cover
        heard = sound.map { sound in
            let springs = forage.filter { $0.kind == .spring }.map { SIMD2($0.x, $0.z) }
            return (by: sound, from: Listener(on: terrain, springs: springs, cover: cover))
        }
        // **The driver is built from what the store says is alight, never from a
        // spawn fire that `setFires` corrects later.** Built that way, frame one
        // would run against a fire that may have been put out in an earlier
        // session — the player warm beside a fire the picture does not show, or
        // cold beside one it does.
        let fires = Self.openingFires(survey, terrain: terrain, kept: kept)
        self.fires = fires
        let paint = isDressed ? IslandLook.groundMaterial(for: terrain, in: .module) : SCNMaterial()
        atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: paint, in: .module)
        ground = isDressed ? TerrainNode(terrain: terrain, material: paint) : nil
        props = isDressed ? Props(terrain: terrain, in: .module) : nil
        let springs = forage.filter { $0.kind == .spring }.map { SIMD2(Float($0.x), Float($0.z)) }
        // Food and water are placed clear of everything that was drawn; from
        // here on, only what is still standing is in anybody's way.
        obstacles = Obstacles(ForageField.cleared(grown, for: food).map(\.obstacle))
        var growing = ForageField.dressed(grown, for: food).filter { !$0.isEaten(byThoseAt: terrain.definition.hares) }, ripe = food
        #if DEBUG
        // Nothing between the camera and the sun, for the picture on the icon, and no fruit
        // left hanging where a bush was.
        let bare = Stage.current?["clearing"] ?? 0
        func away(_ x: Double, _ z: Double) -> Double { hypot(x - terrain.landing.x, z - terrain.landing.z) }
        growing.removeAll { away($0.x, $0.z) < bare && $0.kind != .rock }
        ripe.removeAll { away($0.x, $0.z) < bare + 2 }
        loose.removeAll { away($0.point.x, $0.point.z) < bare }
        #endif
        plants = growing.filter { [.bush, .shrub, .fern].contains($0.kind) }
        bent = growing.filter { $0.kind == .windbent }
        let lawns = terrain.definition.hares.map { SIMD3($0, HareRules.wide) } + wild.map { SIMD3($0.x, $0.z, ForageField.lawn) }
        greenery = props.map { Greenery(things: growing, springs: springs, lawns: lawns.map(SIMD3<Float>.init), terrain: terrain, props: $0, in: .module) }
        if let props, let greenery { woodcutting = Woodcutting(trees, props, among: greenery, on: terrain) } else { woodcutting = nil }
        // What was cut down before. What there is to be had on the island was worked out as if every tree still
        // stood: a berry bush does not go somewhere else because of one.
        let used = survey?.used ?? [:], sleepsIn = survey?.bed
        var home = Home.among([], bed: sleepsIn, used: used, fires: fires, on: terrain)
        woodcutting?.lay(survey?.felled ?? [], survey?.built ?? [], near: { shelters in
            home = Home.among(shelters, bed: sleepsIn, used: used, fires: fires, on: terrain)
            return home.spot
        }, among: &obstacles)
        (self.home, self.sleepsIn, self.used) = (home, sleepsIn, used)
        let kit = props.map(FireKit.init)
        placementNodes = PlacementNodes(on: terrain, kit: kit)
        forageNodes = ForageNodes(points: ripe, loose: loose, wild: wild, on: terrain, props: props)
        pulled = props.flatMap { Pulled($0, in: .module) }
        let left = props.map { PackKit($0, in: .module) }, asleep = props.map { PackKit($0, in: .module) }
        (heap, beside) = (Heap(left, on: terrain), Heap(asleep, on: terrain))
        (racks, traps) = (survey?.racks ?? [], survey?.traps ?? [])
        shelves = Racks(props.map { RackKit($0, in: .module) }, on: terrain)
        cages = Traps(props.map { TrapKit($0, in: .module) }, on: terrain)
        spearing = Spearing(asleep?.whole(.spear), on: terrain, growing, props?.pack, cover: cover)
        hooking = Hooking(props?.float(), isDressed ? FishKit(in: .module) : nil, luck: UInt64(bitPattern: Int64(SessionClock.number(of: dawn))) &* 1_000)
        spadework = Spadework(isDressed ? paint : nil, cover: cover)
        obstacles.built = Self.solid(fires, racks, traps)
        driver = SurvivalDriver(fires: fires, points: forage, seaLevel: terrain.definition.seaLevel, owned: Self.owned(kept), tools: Self.tools(kept))
        fauna = Fauna(on: terrain, cover: cover, among: obstacles, camps: Self.camps(driver, woodcutting), dawn: dawn, hour: cinema.hour ?? 0, taken: Self.taken(kept), isDressed: isDressed, in: .module)
        outlook = terrain.definition.outlook
        inbox = OSAllocatedUnfairLock(initialState: Inbox(framing: framing))

        super.init()
        #if DEBUG
        if let stage = Stage.current, let logs = stage["shelter"] { raise(Int(logs), stage) }
        if let stage = Stage.current, let many = stage["crops"] { sow(Int(many), stage) }
        if let stage = Stage.current, let many = stage["rack"] { furnish(Int(many), stage) }
        #endif
        ground.map(scene.rootNode.addChildNode)
        if let greenery {
            greenery.materials.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(greenery.root)
        }
        if let woodcutting {
            woodcutting.nodes.outdoors.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(woodcutting.nodes)
        }
        if let deer = fauna.nodes {
            atmosphere.dress(deer.coat)
            scene.rootNode.addChildNode(deer.root)
        }
        if let gulls = fauna.birds {
            [gulls.plumage.stands, gulls.plumage.flies].forEach(atmosphere.dress)
            scene.rootNode.addChildNode(gulls.root)
        }
        if let crabs = fauna.shells {
            atmosphere.dress(crabs.shell)
            atmosphere.shade(crabs.shade)
            scene.rootNode.addChildNode(crabs.root)
        }
        if let hares = fauna.furs {
            [hares.fur.sits, hares.fur.runs].forEach(atmosphere.dress)
            scene.rootNode.addChildNode(hares.root)
        }
        if let fish = fauna.fins {
            fish.bodies.map(\.paint).forEach(atmosphere.dress)
            scene.rootNode.addChildNode(fish.root)
        }
        hooking.outdoors.forEach(atmosphere.dress)
        scene.rootNode.addChildNode(hooking.root)
        splashes.sprays.map(\.paint).forEach(atmosphere.lightPool)
        scene.rootNode.addChildNode(splashes)
        kit?.outdoors.forEach(atmosphere.dress)
        forageNodes.outdoors.forEach(atmosphere.dress)
        (heap.outdoors + beside.outdoors + shelves.outdoors + cages.outdoors).forEach(atmosphere.dress)
        forageNodes.water.map(atmosphere.lightPool)
        scene.rootNode.addChildNode(placementNodes)
        scene.rootNode.addChildNode(forageNodes)
        if let pulled {
            pulled.materials.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(pulled.nodes)
        }
        scene.rootNode.addChildNode(heap)
        scene.rootNode.addChildNode(beside)
        for node in [shelves, cages] { scene.rootNode.addChildNode(node) }
        scene.rootNode.addChildNode(spearing.thrown)
        for load in spadework.spadefuls {
            atmosphere.dress(load.paint)
            scene.rootNode.addChildNode(load.node)
        }
        if isDressed, let person = someone(who) { dress(as: person) }
        scene.rootNode.addChildNode(player)
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(marks)
        scene.rootNode.addChildNode(breath)

        raise(seen)

        outlook = lookOut()
        inbox.withLock { [outlook] in $0.heading = outlook }
        settleIn(heading: outlook)
        // Before there is a frame, because the shaders are made ready before
        // there is one, and a shader with a gap in it is an error in the log.
        light(cinema.hour ?? 0, seen, seconds: 0, dt: 0, spent: 0)
    }

    // MARK: - What somebody else has done

    /// News from the other phone. **They are written down at once, and to be seen as soon as nobody has their hands at anything**: see `catchUp`. If they cannot be written down it is as if they had not come.
    ///
    /// May be called on any thread. Behind a page of the menu there are no pictures, so whoever brings them does not wait for one: only for the one that is being made just then.
    func hear(_ news: [SharedRecord]) throws {
        picture.lock()
        defer { picture.unlock() }
        guard let kept, try kept.store.take(in: news) else { return }
        edition += 1
        isBehind = true
    }
    /// Held for as long as a picture takes: the store is for one at a time.
    private let picture = OSAllocatedUnfairLock()
    /// Whether there is a file for it.
    var isKept: Bool { kept != nil }
    /// All that both of them have, as it is written down now. On any thread.
    func shared() throws -> [SharedRecord] { try kept.map { try $0.store.beside().shared(worldID: $0.worldID) } ?? [] }

    /// Whether something is written down that is not to be seen yet.
    private(set) var isBehind = false
    /// How often something was written down since the island was opened, and how often it was when it was looked through last.
    private var edition = 0, looked = -1
    /// What was found then, and what is left of the trees that nobody here has cut down.
    private let found = OSAllocatedUnfairLock<(edition: Int, survey: Survey, fresh: [TimberNodes.Remains])?>(uncheckedState: nil)
    private let desk = DispatchQueue(label: "farshore.news", qos: .utility)

    /// Whether nobody has their hands at anything, and nothing is on its way that they have had them at. They may be walking, and with a log on their shoulder.
    private var isAtRest: Bool {
        cinema.isThere && night == nil && player.errands.isEmpty && !spadework.isAtWork && woodcutting?.isAtRest != false
    }

    /// The island as it is written down, if somebody else has changed anything about that. **Nothing changes under anybody's hands,** and all of it does from one picture to the next.
    ///
    /// To look all of that through takes longer than there is for a picture, so it is done beside the loop. If something has been written down in the meantime it is looked through once more.
    private func catchUp(_ now: Date) {
        guard isBehind, isAtRest, let kept else { return }
        guard looked == edition else { return look(through: kept, now) }
        guard let (_, survey, fresh) = found.withLockUnchecked({ $0?.edition == edition ? $0 : nil }) else { return }
        // Nobody begins on an island without a fire: see `openingFires`.
        if survey.fires.isEmpty, !cinema.isPlaying, written("the spawn fire", { try $0.lightTheFirstFire(at: SIMD2(terrain.landing.x, terrain.landing.z), worldID: $1, now: now) }) { return }
        // Whoever stands where there is a fire now, or a rack or a trap, has to go on first. They would be thrown out of it.
        let here = SIMD2(player.worldX, player.worldZ)
        guard !cinema.isPlaying || !survey.fires.contains(where: { fire in !fires.contains(fire) && hypot(fire.x - here.x, fire.z - here.y) < FireKit.radius + Obstacles.body })
                && !survey.racks.contains(where: { rack in !racks.contains { $0.id == rack.id } && rack.away(from: here) < Obstacles.body })
                && !survey.traps.contains(where: { trap in !traps.contains { $0.id == trap.id } && trap.away(from: here) < Obstacles.body }) else { return }
        found.withLockUnchecked { $0 = nil }
        isBehind = false
        // One that has come down on the other phone is still up here until somebody sees it come down, if there is anybody to see it: see `live`.
        let up = Dictionary(traps.filter { !$0.isShut }.map { ($0.id, $0) }) { first, _ in first }
        late = survey.traps.filter { $0.isShut && up[$0.id] != nil }
        (crops, racks, traps) = (survey.crops, survey.racks, survey.traps.map { $0.isShut ? up[$0.id] ?? $0 : $0 })
        let dug = reshape(to: survey.ground)
        woodcutting?.catchUp(survey.felled, survey.built, with: fresh, dug: dug, for: player, among: &obstacles)
        burn(survey.fires)
        (used, sleepsIn, sited, racked, denned) = (survey.used, survey.bed, nil, nil, nil)
        let was = home
        findHome()
        guard !cinema.isPlaying else { return }
        woodcutting?.settle(among: &obstacles)
        guard home != was || !obstacles.isClear(x: player.worldX, z: player.worldZ, radius: Obstacles.body - 0.02) else { return }
        outlook = lookOut()
        settleIn(heading: outlook)
    }

    private func look(through kept: (store: WorldStore, worldID: UUID), _ now: Date) {
        // What lies somewhere and could not be written down is written down now or not at all: from here on it is where the store says.
        unwritten.removeAll { log in written("where a log is") { try $0.move(log.name, to: log.place, worldID: $1, now: now) } }
        unwritten = []
        looked = edition
        let known = woodcutting?.known
        desk.async { [self, terrain, edition] in
            do {
                let survey = try Survey(kept.store.beside(), kept.worldID, among: woodcutting.map { Array($0.grown.keys) } ?? [], within: Int(terrain.extent), for: phone)
                var ground = terrain
                ground.earth = survey.ground
                let fresh = known.flatMap { woodcutting?.remains(of: survey.felled, survey.built, besides: $0, on: ground) } ?? []
                found.withLockUnchecked { $0 = (edition, survey, fresh) }
            } catch {
                Self.log.error("could not look through what somebody else has done: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Who you are

    /// Them, and what they carry things with.
    private func someone(_ who: Person.Who) -> Person? {
        guard let person = Person(who, in: .module) else { return nil }
        person.harness = props.flatMap { Harness($0, on: person, in: .module) }
        return person
    }

    private func dress(as person: Person) {
        player.wear(person)
        atmosphere.dress(player: person.node, load: person.harness?.load ?? [])
    }

    /// Somebody else, from the next frame on. Reading a whole person takes a
    /// few frames' worth of time, so it is not done on a frame.
    ///
    /// One after another, and only the last one asked for: read side by side, the
    /// first of two could be ready last, and the player would be somebody they
    /// had already changed their mind about.
    func become(_ who: Person.Who) {
        wanted.withLock { $0 = who }
        wardrobe.async { [self] in
            guard wanted.withLock({ $0 == who }), let person = SCNTransaction.workedOff({ someone(who) }) else { return }
            nonisolated(unsafe) let arrived = person
            waiting.withLock { $0 = arrived }
        }
    }
    private let waiting = OSAllocatedUnfairLock<Person?>(uncheckedState: nil)
    private let wanted = OSAllocatedUnfairLock<Person.Who?>(initialState: nil)
    private let wardrobe = DispatchQueue(label: "farshore.wardrobe", qos: .userInitiated)

    /// Puts the player down beside their fire or their shelter, facing the way
    /// the camera does, so that the first thing they see is that and what lies
    /// beyond it. Whatever is about to lie somewhere has to lie there by then.
    private func settleIn(heading: Double) {
        let camp = home.spot, spot = LocomotionRules.beside(camp, looking: heading, on: terrain, among: obstacles) ?? camp
        player.place(x: spot.x, z: spot.y, facing: heading, on: terrain)
        look = (heading, FollowCamera.restingPitch)
        camera.follow(player, heading: heading, over: terrain, around: obstacles)
        isCut = true
        // Whoever was asleep is not any more, and has their things back.
        (night, blink) = (nil, nil)
        beside.show(nil)
    }

    /// All that is in their way, the deer as well.
    private var solid: Obstacles {
        var solid = obstacles
        solid.others = fauna.life.bodies(round: SIMD2(player.worldX, player.worldZ))
        return solid
    }

    /// What is solid about the things that they have built.
    private func standUp() { obstacles.built = Self.solid(fires, racks, traps) }
    private static func solid(_ fires: [FirePosition], _ racks: [Rack], _ traps: [Trap]) -> [Obstacle] { stones(of: fires) + feet(of: racks) + traps.flatMap(\.obstacles) }
    private static func stones(of fires: [FirePosition]) -> [Obstacle] {
        fires.map { Obstacle(x: $0.x, z: $0.z, radius: FireKit.radius, top: 0.3, isStone: true) }
    }

    /// The first moment of a day: dawn, nothing wrong with you yet, and the fires burning.
    private func beginDay(now: Date) {
        driver.revive()
        settleFires()
        woodcutting?.settle(among: &obstacles)
        spadework.settle().map(reshape)
        isDown = false
        clock = SessionClock(startedAt: now)
    }

    /// Where they are at this hour, and none of them has seen anybody yet. That is for when nobody can see them go there.
    private func settleAnimals(_ now: Date, isMorning: Bool = true) {
        // What they were on their way to is theirs already.
        if driver.belongings.thrown == nil { spearing.take() } else { spearing.drop().map(driver.spearCameDown) }
        // One that only came by is not among those that are there again.
        hooking.leave(fauna)
        fauna.settle(dawn: now, hour: cinema.hour ?? clock.timeOfDay(at: now), isMorning: isMorning, among: obstacles, camps: camps)
    }
    /// Where somebody lives, as far as an animal can tell.
    private var camps: [SIMD2<Double>] { Self.camps(driver, woodcutting) }
    private static func camps(_ driver: SurvivalDriver, _ woodcutting: Woodcutting?) -> [SIMD2<Double>] {
        let shelters = woodcutting?.nodes.shelters.all ?? []
        return driver.hearths.filter { !$0.isOut }.map { SIMD2($0.fire.x, $0.fire.z) } + shelters.map { SIMD2($0.place.x, $0.place.z) }
    }

    /// You went out. You woke at your shelter, or at the fire, at dawn.
    ///
    /// **Death costs the session, not the island (F3), and the clock is where
    /// that cost is actually charged.** Filling the needs and putting the player
    /// somewhere safe both give something back, so without a new clock dying
    /// would be free, or better than free at the end of a bad night. Replacing
    /// it is what takes something: the island is exactly as you left it, every
    /// bush you picked is still picked, nothing built is lost, and the day you
    /// were most of the way through is gone.
    ///
    /// It is also the reason the clock could stay session-scoped in the first
    /// place. Persistent decay was rejected because a partner's busy week must
    /// not be damage to your island; the flip side is that a survival loop needs
    /// *something* real to lose, and a session is the only thing here that is
    /// yours alone to lose.
    ///
    /// Takes `now` rather than reading the clock itself so the promise — that
    /// the moment you wake reads as dawn — is exactly, not approximately,
    /// testable.
    func wake(now: Date, heading: Double = 0) {
        findHome()
        beginDay(now: now)
        fillTheTraps(now)
        settleAnimals(now)
        settleIn(heading: heading)
        // In a shelter it is a morning like any other: they have been asleep in there. If something in front of it lets nobody out, they are beside it already.
        if case .shelter(let shelter) = home {
            let front = shelter.fronts.first {
                obstacles.isClear(x: $0.x, z: $0.y, radius: Obstacles.body - 0.02) && LocomotionRules.leadsAnywhere(fromX: $0.x, z: $0.y, on: terrain, among: obstacles, trying: 0.25)
            }
            getUp(in: shelter, from: front ?? SIMD2(player.worldX, player.worldZ), seen: bedside(shelter).morning, told.heading, after: Self.coming)
        }
    }
    /// Seconds. That is how long it takes until there is something to be seen again of somebody who comes round: see `BlackoutView`.
    private static let coming = 1.5

    private func findHome() { home = Home.among(shelters, bed: sleepsIn, used: used, fires: fires, on: terrain) }
    /// Which way the title looks from there, and somebody who has just come.
    private func lookOut() -> Double {
        Outlook.best(from: home, on: terrain, among: obstacles, plants: plants + bent + (woodcutting?.trees.map(\.thing) ?? []))
    }

    /// Everything they have gathered and not used. Read once: from then on the driver counts
    /// along with what is written down. If it cannot be read they have nothing **for now**, and
    /// nothing is lost by that: it is still in the store, and nothing is ever written there but
    /// what is added and what is taken away.
    private static func owned(_ kept: (store: WorldStore, worldID: UUID)?) -> Stock {
        guard let kept else { return .none }
        do { return try kept.store.stock(worldID: kept.worldID) } catch {
            log.error("could not read what has been gathered: \(error.localizedDescription)")
            return .none
        }
    }

    /// What they have made. The same goes for that: if it cannot be read they have none of it for now.
    private static func tools(_ kept: (store: WorldStore, worldID: UUID)?) -> Set<Tool> {
        guard let kept else { return [] }
        do { return try kept.store.tools(worldID: kept.worldID) } catch {
            log.error("could not read what has been made: \(error.localizedDescription)")
            return []
        }
    }

    /// Which of the deer they have taken, and when. If that cannot be read there are all of them.
    private static func taken(_ kept: (store: WorldStore, worldID: UUID)?) -> [Int: Date] {
        guard let kept else { return [:] }
        do { return try kept.store.takenDeer(worldID: kept.worldID) } catch {
            log.error("could not read which deer were taken: \(error.localizedDescription)")
            return [:]
        }
    }

    /// All that somebody has changed, as it is written down. If it cannot be read it is as if nobody ever had, **for now**: nothing is lost by that.
    private static func survey(_ kept: (store: WorldStore, worldID: UUID)?, among trees: [Tree], on island: Terrain, for phone: UUID) -> Survey? {
        guard let kept else { return nil }
        do { return try Survey(kept.store, kept.worldID, among: trees.map(\.name), within: Int(island.extent), for: phone) } catch {
            log.error("could not read what there is on the island: \(error.localizedDescription)")
            return nil
        }
    }

    /// Writes something down.
    ///
    /// - Returns: whether it is safe. With no store there is nowhere for it to be safe, and
    ///   nothing that lasts longer than the session anyway.
    @discardableResult
    private func written(_ what: String, _ write: (WorldStore, UUID) throws -> Void) -> Bool {
        guard let kept else { return true }
        do { try write(kept.store, kept.worldID) } catch {
            Self.log.error("could not save \(what): \(error.localizedDescription)")
            return false
        }
        edition += 1
        return true
    }

    /// The fires there are when the engine is built, after writing the spawn
    /// fire if none is burning.
    ///
    /// **The spawn fire is a row like any other**: written here on a
    /// first launch, found and left alone on every launch after. The
    /// condition is "no fire is burning", read from the store — never
    /// "this is a new install", held somewhere else — so a second launch,
    /// or a second engine over the same store, writes nothing, and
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
    private static func openingFires(_ survey: Survey?, terrain: Terrain,
                                     kept: (store: WorldStore, worldID: UUID)?) -> [FirePosition] {
        let landing = terrain.landing
        guard let kept else {
            return [FirePosition(id: UUID(), x: landing.x, z: landing.z)]
        }
        guard let survey else { return [] }
        guard survey.fires.isEmpty else { return survey.fires }
        do {
            try kept.store.lightTheFirstFire(at: SIMD2(landing.x, landing.z), worldID: kept.worldID, now: Date())
            return try Survey.fires(kept.store, kept.worldID)
        } catch {
            log.error("could not save the spawn fire: \(error.localizedDescription)")
            return []
        }
    }

    /// Brings everything that follows the store back in line with it —
    /// the fires the rules and the button see, and the fires warmth is
    /// measured against — from **one read**, so they cannot disagree. What is
    /// drawn is worked out from those on every frame: see `seen`. A no-op when
    /// the store cannot be read, which leaves all of it as it was.
    ///
    /// Called from the render loop only: `driver.setFires` is a single
    /// array assignment and is not thread-safe, and this is where `step`
    /// already runs.
    private func refresh() {
        guard let kept else { return }
        do { burn(try Survey.fires(kept.store, kept.worldID)) } catch {
            Self.log.error("could not read which fires there are: \(error.localizedDescription)")
        }
    }
    private func burn(_ live: [FirePosition]) {
        fires = live
        standUp()
        driver.setFires(fires)
    }

    /// Where a fire would go if the player asked for one now.
    private var buildSpot: BuildSpot {
        let spot = player.ahead(BuildSpot.ahead)
        return BuildSpot(x: spot.x, z: spot.z, height: terrain.height(atX: spot.x, z: spot.z),
                         isOpen: terrain.steepness(atX: spot.x, z: spot.z, within: FireKit.radius) < BuildSpot.steepest
                             && obstacles.isClear(x: spot.x, z: spot.z, radius: FireKit.radius + 0.1)
                             && woodcutting?.comesDown(onX: spot.x, z: spot.z) != true
                             && !(forage + sown).contains { !$0.makesWay && $0.isUnder(fireAtX: spot.x, z: spot.z) })
    }

    /// The player asked for a fire in front of them.
    ///
    /// **Asks the rules again, here** (M45: the caller is never the
    /// authority). The button was labelled from last frame's answer; the
    /// cap, the spacing and the shoreline are decided by the one function
    /// that owns them, against where the player is standing now, and what it costs against
    /// what they carry now. A refusal
    /// is a legitimate outcome and does nothing at all — no row, no node.
    ///
    /// **A fire exists when the store says so, and not before.**
    /// `refresh()` reads the store back whether or not the write worked,
    /// so the picture is what was kept and never what was attempted: a
    /// save that fails draws nothing, and costs nothing. The verb stays on the button —
    /// nothing about the rules' answer changed — and the player can try
    /// again.
    private func build(now: Date) {
        let spot = buildSpot, price = FireRules.price
        guard kept != nil, driver.belongings.carried.covers(price),
              PlacementRules.canBuild(at: spot, seaLevel: terrain.definition.seaLevel, fires: fires, shelters: shelters, racks: racks) else { return }
        // No `id:` — on purpose. A built fire gets a fresh random id
        // because building is a choice, and two fires built by two
        // hands are two fires: deriving this id would make them one.
        // Only the spawn fire is derived (`openingFires`).
        var new: UUID?
        if written("a fire", { new = try $0.place(kind: .campfire, x: spot.x, z: spot.z, worldID: $1, for: price, now: now).id }), let new {
            driver.use(price)
            player.see(to: .laying(FirePosition(id: new, x: spot.x, z: spot.z), for: price))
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
        guard kept != nil,
              PlacementRules.fireToPutOut(atX: player.worldX, z: player.worldZ,
                                          fires: fires) == tapped,
              let hearth = hearths.first(where: { $0.fire.id == tapped }) else { return }
        let back = driver.comesBack(of: FireRules.price)
        written("that a fire was put out") { store, worldID in
            // Any copy will do as the handle: `remove` tombstones every row
            // that carries the id, which is what makes a fire that two
            // devices both wrote actually go out.
            guard let row = try store.livePlacements(worldID: worldID).first(where: { $0.id == tapped }) else { return }
            try store.remove(row, givingBack: back, now: now)
            driver.gain(back)
            player.see(to: .clearing(hearth, for: back))
        }
        refresh()
    }

    /// The player asked to put a stick on the fire that was on the button.
    ///
    /// Refused, like everything else, unless it is still what the rules would let them do from
    /// where they are now. One that was out is lit by it.
    private func feed(_ tapped: UUID, now: Date) {
        guard let hearth = PlacementRules.fireToFeed(atX: player.worldX, z: player.worldZ, hearths: driver.hearths, carried: driver.belongings.carried),
              hearth.fire.id == tapped,
              driver.feed(tapped, spend: { wood in written("wood on a fire") { try $0.spend(wood, worldID: $1, now: now) } }) else { return }
        player.see(to: Errand(act: .stoke, spot: SIMD2(hearth.fire.x, hearth.fire.z), edge: FireKit.radius, reach: FireKit.reach, noises: [(hearth.isOut ? .light : .feed, 0)],
                              fire: .feeds(tapped), uses: FireRules.helping))
    }

    /// The player asked for what they left where they fell. Nothing is written down: the store
    /// never heard that it was gone.
    private func takeBack() {
        guard let dropped = driver.belongings.dropped,
              hypot(dropped.x - player.worldX, dropped.z - player.worldZ) <= ProximityRules.reachDistance else { return }
        driver.takeBack()
        player.see(to: Errand(act: .gather, spot: SIMD2(dropped.x, dropped.z), edge: Heap.edge, reach: Heap.reach, noises: [(.wood, 0)], heap: dropped, brings: dropped.stock))
    }

    /// The player asked for their spear, which lies there.
    private func takeSpear() {
        guard case .lies(let spot)? = driver.belongings.thrown, simd_distance(spot, SIMD2(player.worldX, player.worldZ)) <= ProximityRules.reachDistance else { return }
        driver.takeSpear()
        player.see(to: .fetching(spearing.thrown, spearing.way(for: player, on: terrain, among: solid)))
    }

    /// The player asked for one of those. It is theirs once it is written down, and not before.
    private func make(_ tool: Tool, now: Date) {
        guard driver.make(tool, spend: { price in written(tool.rawValue) { try $0.make(tool, for: price, worldID: $1, now: now) } }) else { return }
        player.see(to: .making(tool))
    }

    /// The tree that they are at.
    private var tree: Tree? { woodcutting.flatMap { FellingRules.tree(atX: player.worldX, z: player.worldZ, among: $0.trees) } }

    /// The player asked to cut down the tree that was on the button. Refused, like everything else, unless it is
    /// still the one they are at.
    private func cutDown(_ tapped: Int) {
        guard tools.contains(.axe), !player.isFelling, tree?.name == tapped else { return }
        woodcutting?.begin(tapped, by: player)
    }

    // MARK: - Their spear

    /// What there is on their back, or in their hand. Their spear is not before they have got to it.
    private var atHand: Set<Tool> { driver.belongings.thrown == nil && !isFetching ? tools : tools.subtracting([.spear]) }
    private var isFetching: Bool { player.errands.contains { $0.fetches != nil && !$0.isReached } }

    /// Whether they could aim it now. That takes hands, and nothing in them that they need both for.
    private var canAim: Bool {
        atHand.contains(.spear) && player.person?.hands != nil && !player.isHauling && !player.isFelling && !player.isDigging && !player.isToFish && night == nil && player.errands.allSatisfy { $0.bed == nil }
    }

    /// Where it is to be looked for.
    private var lostSpear: SIMD3<Double>? { if case .lies? = driver.belongings.thrown { spearing.thrown.top } else { nil } }

    /// The player asked for it, with their thumb on the stick or off it.
    private func aim(stick: SIMD2<Double>) {
        guard canAim else { return }
        spearing.begin(player, stick: stick)
    }

    /// Out of their hand, and from then on it is where it flies and nowhere else.
    private func throwIt() {
        // A float leaves their hands as well.
        guard player.heard.hasThrown, player.person?.hands?.fisher == nil, driver.throwSpear() else { return }
        spearing.fly(from: player)
        fauna.seeThrow(from: SIMD2(player.worldX, player.worldZ))
    }

    /// The spear's share of a frame, once the animals are where they are in it.
    /// - Returns: which of them it has hit.
    private func hunt(_ dt: Double) -> Int? {
        var struck: Int?
        for event in spearing.step(dt, player, seen: camera.shot, among: fauna.quarry, obstacles) {
            switch event {
            case .hits(let into):
                fauna.hear(.spear, at: SIMD2(into.at.x, into.at.z))
                switch into.what {
                case .deer(let id):
                    fauna.strike(id, from: SIMD2(player.worldX, player.worldZ))
                    (struck, hits) = (id, hits + 1)
                case .hare(let id):
                    fauna.strike(hare: id)
                    hits += 1
                case .sea: splash(at: SIMD2(into.at.x, into.at.z), hard: 0.7)
                case .ground, .wood, .stone: break
                }
            case .comesOff: driver.spearComesOff()
            case .drops: break
            case .lies(let spot): driver.spearCameDown(at: spot)
            }
        }
        return struck
    }
    private var hits = 0

    /// What there is to be done with it, for whoever has a thumb to do it with.
    private var aim: IslandReport.Aim {
        if player.isAiming || player.isThrowing {
            return .aims(isReady: player.isReady || player.isThrowing, isOnQuarry: spearing.sight?.isQuarry == true)
        }
        return canAim ? .atHand : .none
    }

    // MARK: - Their rod

    /// Whether they have it, both hands for it and nothing else to do with them. A fish that they have in one of them they put away first.
    private var isFreeToFish: Bool {
        atHand.contains(.rod) && player.person?.hands.map { $0.fisher?.stage != .lands } == true && !player.isHauling && night == nil && player.errands.allSatisfy(\.isFishing) && !hooking.isAside
    }
    /// Where their float would come down if they swung it out now: where the middle of the picture is on the sea, or as near to that as it gets. `nil` if they cannot fish there.
    private var water: SIMD2<Double>? {
        guard isFreeToFish else { return nil }
        let here = SIMD2(player.worldX, player.worldZ), ahead = SIMD2(sin(look.heading), cos(look.heading)), shot = camera.shot, way = shot.aim - shot.eye
        let down = atan2(-way.y, simd_length(SIMD2(way.x, way.z))) + hooking.over
        // Whoever looks at the sky looks out to sea, and whoever looks at their feet as well. From what the view turns round, or the next one would not go to where the last one went:
        // see `FollowCamera.way`.
        let far = down > 0 ? min((shot.aim.y - terrain.definition.seaLevel) / tan(down), 1_000) : 1_000, seen = SIMD2(shot.aim.x, shot.aim.z) + ahead * far
        return fauna.angle { _, shore in AnglingRules.spot(from: here, toward: simd_dot(seen - here, ahead) > 0.5 ? seen : here + ahead, on: shore) }
    }
    private var hasRoomForAFish: Bool { PackRules.hasRoom(for: .fish, beside: carried) }

    /// What there is for them to do with it, once it is in front of them.
    private var haul: Offer {
        switch hooking.state {
        case .waits: return Offer(tap: .strike)
        case .fights: return Offer(hold: .haul)
        case .isIdle: return Offer(tap: water != nil && hasRoomForAFish ? .fish : nil)
        case .none, .isBusy: return .nothing
        }
    }

    /// The player asked for that.
    private func fish(_ inbox: Inbox) {
        guard offer.tap == .fish, let water else { return }
        hooking.begin(toward: water, player, looking: (inbox.heading + vantage.turned, inbox.pitch))
    }

    /// Their rod's share of a frame, once the fish are where they are in it.
    private func angle(_ dt: Double, _ inbox: Inbox, _ now: Date) {
        for news in hooking.step(dt, player, fauna, isPulling: inbox.held == .haul, isStill: inbox.isStill, eye: camera.simdWorldPosition, sea: sea) {
            switch news {
            case .isIn: line.casts += 1
            case .nibbles: line.nibbles += 1
            case .goesUnder: line.bites += 1
            case .dashes: line.dashes += 1
            case .isLate, .isOff: line.losses += 1
            case .isOut: line.catches += 1
            case .isTheirs: driver.take(one: .fish) { fish in written("a fish") { try $0.gather(fish, worldID: $1, now: now) } }
            }
        }
        line.state = hooking.state
        for each in hooking.splashes { splash(at: each.at, hard: each.hard) }
    }
    private var line = IslandReport.Line()

    // MARK: - Digging

    /// What nobody digs up although anybody can walk there: a berry bush, a spring, what somebody has planted, the floor of a shelter, also of one that is only
    /// begun, where a rack stands and they stand at it, where a trap is, and where a tree is coming down.
    private var rooted: [Obstacle] { sown.map { Obstacle(x: $0.x, z: $0.z, radius: $0.ground) } + fixed }
    /// The same without what somebody has planted.
    private var fixed: [Obstacle] {
        let food = forage.filter { !$0.makesWay }.map { Obstacle(x: $0.x, z: $0.z, radius: $0.kind == .spring ? ForageField.bank : $0.ground) }
        let floors = shelters.flatMap { shelter in [0.6, -0.6].map { shelter.spot($0, -0.6) }.map { Obstacle(x: $0.x, z: $0.y, radius: 0.9) } }
        let feet = racks.flatMap { rack in [-0.4, 0.4].map { rack.spot($0, 0) }.map { Obstacle(x: $0.x, z: $0.y, radius: 0.7) } }
        let cages = traps.map { Obstacle(x: $0.place.x, z: $0.place.z, radius: 0.8) }
        let falling = woodcutting?.coming ?? []
        return [food, floors, feet, cages, falling].flatMap { $0 }
    }
    private func kind(_ x: Double, _ z: Double) -> GroundCover.Kind { cover?.kind(atX: x, z: z, on: terrain) ?? .water }
    /// What there is for them to dig where they stand and look now, and to make level.
    private var hole: Dig? {
        DiggingRules.hole(from: SIMD2(player.worldX, player.worldZ), facing: look.heading, on: terrain, among: solid, besides: rooted, kind: kind)
    }
    private var level: Result<Dig, DiggingRules.NotLevelled> {
        DiggingRules.level(round: SIMD2(player.worldX, player.worldZ), facing: look.heading, on: terrain, among: solid, besides: rooted, kind: kind)
    }

    /// Whether they have the spade and their hands for it, and stand still. As long as they have it in their hands from the last time, one more stroke can
    /// be on its way in, also when they have been told to stop. The ground is another one after that. Once it is on their back all of the earth is down, too.
    private var isFreeToDig: Bool {
        atHand.contains(.spade) && player.person?.hands != nil && isStanding && !player.isHauling && !player.isFelling && !player.isToThrow && !player.isToFish && night == nil
            && player.errands.allSatisfy { $0.digs == nil && $0.bed == nil }
    }

    /// What there is to be done with it where they stand, for whoever has a thumb to do it with, and what keeps them from making it level there.
    private(set) var spade: (offer: Offer, notLevelled: DiggingRules.NotLevelled?) = (.nothing, nil)
    /// Where that was, and for how long it still holds. It takes some working out, and mostly they only stand there: so it is only asked again when they look
    /// somewhere else, and now and then for what may have changed round them.
    private var spaded: (at: SIMD2<Double>, heading: Double, left: Double)?
    private func seeToTheSpade(_ dt: Double) {
        guard isFreeToDig else { (spade, spaded) = ((.nothing, nil), nil); return }
        let here = SIMD2(player.worldX, player.worldZ)
        if let last = spaded, simd_distance(last.at, here) < 0.02, abs(last.heading - look.heading) < 0.05, last.left > dt { spaded?.left -= dt; return }
        spaded = (here, look.heading, 0.5)
        let isAHole = hole != nil
        switch level {
        case .success: spade = (Offer(tap: isAHole ? .dig : nil, hold: .level), nil)
        case .failure(let why): spade = isAHole ? (Offer(tap: .dig, hold: .level), why) : (.nothing, nil)
        }
    }

    /// The player asked for that.
    private func dig(_ what: Dig?) {
        guard isFreeToDig, let what else { return }
        player.see(to: .digging(what))
    }

    /// What has become of the ground since the last picture.
    private func dig(_ dt: Double, _ now: Date) {
        // Out of the way before anybody is shown one: see `framesUnseen`.
        if framesDrawn == Self.framesUnseen { spadework.spadefuls.forEach { $0.hide() } }
        let events = spadework.step(dt, player, on: terrain) { earth, cells in written("the ground") { try $0.dig(bare(earth), at: cells, worldID: $1, now: now) } }
        for event in events {
            switch event {
            case .strikes(let at, let isSand):
                digs += 1
                fauna.hear(.digging, at: at)
                heard?.by.play(.dig(isSand: isSand))
            case .lands(_, let isSand):
                heard?.by.play(.earth(isSand: isSand))
            }
        }
        spadework.earth.map(reshape)
    }
    private var digs = 0

    // MARK: - Planting

    /// What somebody has planted, all of it that stands. One is there from when they have asked for it, as with everything they do with their hands.
    private(set) var crops: [Crop]
    /// The same as what nobody digs up, and nobody puts anything on.
    private var sown: [ForagePoint] { crops.map { $0.point(at: $0.since) } }

    /// Where they would plant something now, if they have anything for that.
    private var bed: CellIndex? {
        guard isStanding, !terrain.earth.plots.isEmpty, carried.covers(CropRules.price) else { return nil }
        // A stick or a stone that lies there has to be picked up first.
        let here = SIMD2(player.worldX, player.worldZ), lying = forage.filter { $0.makesWay && hypot($0.x - here.x, $0.z - here.y) < CropRules.within + 1 && forageNodes.isHidden(id: $0.id) == false }
        return CropRules.place(from: here, facing: look.heading, on: terrain, beside: Set(crops.map(\.cell)), among: solid, besides: fixed + lying.map { Obstacle(x: $0.x, z: $0.z, radius: 0.1) })
    }

    /// The player asked for that.
    private func plant(now: Date) {
        guard let cell = bed else { return }
        // It is planted when the store says so. That can be later than now: see `WorldStore.plant`.
        var crop = Crop(cell, plantedAt: now)
        guard driver.plant(keep: { written("what was planted") { crop = try $0.plant(crop, worldID: $1, now: now) } }) else { return }
        mounds[cell] = mounds[cell] ?? 0
        crops.append(crop)
        player.see(to: .planting(crop, isSand: kind(crop.spot.x, crop.spot.y) == .sand))
    }

    /// Or for something that grows, lies or runs there. The point comes from the REQUEST, never from `driver.offer`: asking for what the player tapped is what lets
    /// `take` refuse when they have since walked off it, instead of silently substituting whatever is in reach now.
    private func take(_ point: ForagePoint, now: Date) {
        let crop = crops.first { CropRules.name(of: $0.cell) == point.id }
        var brings = Stock.none
        let isTheirs = driver.take(point, now: now) { stock in
            brings = stock
            return written("what was picked up") { store, world in
                if let crop { try store.pullUp(crop, for: stock, worldID: world, now: now) } else { try store.gather(stock, worldID: world, now: now) }
            }
        }
        guard isTheirs else { return }
        if let crop {
            mounds[crop.cell] = mounds[crop.cell] ?? 1
            crops.removeAll { $0.cell == crop.cell }
        }
        player.see(to: Errand(act: Self.act(for: point.action), spot: SIMD2(point.x, point.z), edge: point.edge, reach: point.reach,
                              noises: Self.noises(of: point.action), thing: point.id, grasp: forageNodes.grasp(of: point.id), brings: brings))
    }

    /// Where somebody has their hands at the earth over one of those, or is on their way to it, and how much of that is heaped up there so far, 0 to 1.
    private var mounds: [CellIndex: Double] = [:]
    /// How much of it has to have moved for the ground to be drawn again.
    private static let handful = 0.1

    /// The same ground without what is heaped up on it, and that is how it is written down. **Whether there is a heap follows from whether there is a plant.** Written
    /// down as well it could be there without one, or one without it, and then there would be a hole where that is pulled up.
    private func bare(_ earth: Earthwork) -> Earthwork {
        let heaps = crops.reduce(into: mounds) { $0[$1.cell] = $0[$1.cell] ?? 1 }
        return heaps.reduce(earth) { CropRules.heaped($0, over: $1.key, from: $1.value, to: 0) }
    }

    /// As much of it as they have got done by now.
    private func mound() {
        // What they have dug before that comes down first: see `Spadework.ground`.
        guard !mounds.isEmpty, !spadework.isAtWork else { return }
        var earth = terrain.earth
        for (cell, much) in mounds {
            let name = CropRules.name(of: cell), errand = player.errands.first { $0.plants == cell || $0.thing == name }
            let next = errand.map { $0.plants == cell ? Planting.heaped(by: $0.done ?? 0) : 1 - Pulling.broken(by: $0.done ?? 0) } ?? (crops.contains { $0.cell == cell } ? 1 : 0)
            if next != much, abs(next - much) >= Self.handful || next == 0 || next == 1 {
                earth = CropRules.heaped(earth, over: cell, from: much, to: next)
                mounds[cell] = next
            }
            if errand == nil { mounds[cell] = nil }
        }
        reshape(to: earth)
    }

    /// What there is to see of all of them.
    private func tend(_ now: Date) {
        let unset = player.errands.compactMap { errand in errand.plants.flatMap { Planting.isSet(by: errand.done ?? 0) ? nil : CropRules.name(of: $0) } }
        forageNodes.tend(crops, now: now, unset: Set(unset), unreached: Set(unreached.compactMap(\.thing)))
    }

    // MARK: - Meat

    /// The nearest deer that lies there.
    private var prey: Prey? { fauna.life.prey(from: SIMD2(player.worldX, player.worldZ), speared: spearing.prey) }
    /// And the nearest that they could carry off whole.
    private var whole: (what: Catch, spot: SIMD2<Double>)? { fauna.whole(near: SIMD2(player.worldX, player.worldZ), besides: player.errands.compactMap(\.whole)) }
    /// Whether they are at one of those and have no room for any of it.
    private var hasNoRoomForMeat: Bool {
        guard !PackRules.hasRoom(for: .meat, beside: carried) else { return false }
        if trap?.isShut == true { return true }
        return [whole?.spot, prey?.spot].contains { $0.map { simd_distance($0, SIMD2(player.worldX, player.worldZ)) <= ProximityRules.reachDistance } ?? false }
    }

    /// The player asked for the meat of the one that was on the button. They go up to it, and until they are there nothing is different: see `carve`.
    private func takeMeat(_ tapped: Int) {
        guard offer.tap == .takeMeat(tapped), let deer = fauna.life.deer.first(where: { $0.id == tapped }) else { return }
        player.see(to: .carving(deer, from: SIMD2(player.worldX, player.worldZ), on: terrain, among: solid))
    }

    /// Down at a deer or at a trap, for as long as that takes. If it cannot be written down that they have the meat, what it is from stays where it is.
    private func carve(_ dt: Double, _ now: Date) {
        if blink == nil { blink = player.prey.map(Blink.init) }
        guard var blink else { return }
        if player.prey == nil { blink.leave() }
        if blink.step(dt) {
            player.leavePrey()
            switch blink.kill {
            case .deer(let deer):
                guard driver.takeMeat(keep: { meat in written("the meat of a deer") { try $0.take(meat, ofDeer: deer, worldID: $1, now: now) } }) else { break }
                if spearing.prey == deer { driver.takeSpear() }
                fauna.take(deer, now)
            case .hare(let trap):
                // And it is set again by then.
                if driver.takeMeat(HareRules.pieces, keep: { meat in written("a hare out of a trap") { try $0.empty(trap: trap, for: meat, worldID: $1, now: now) } }) { lookAtTheTraps() }
            }
        }
        self.blink = blink.isOver ? nil : blink
    }

    /// The player asked for the crab or the hare that was on the button. It stays where it is from then on, and is theirs when they have put it away: see `land`.
    private func takeWhole(_ tapped: Catch) {
        guard offer.tap == .takeWhole(tapped), let spot = whole?.spot else { return }
        fauna.reach(for: tapped)
        player.see(to: .catching(tapped, at: spot, fauna.grasp(of: tapped)))
    }

    /// Whichever they reached for they have now, or have not after all. If it cannot be written down that they have it, it is where it was.
    private func land(_ now: Date) {
        let left = fauna.crabs.all.filter(\.isCaught).map { Catch.crab($0.id) }.filter { crab in !player.errands.contains { $0.whole == crab } }
        for whole in Set(player.caught + left) {
            let isTheirs = player.caught.contains(whole) && driver.takeMeat(whole.pieces) { meat in written(whole.name) { try $0.gather(meat, worldID: $1, now: now) } }
            fauna.release(whole, isTaken: isTheirs)
        }
    }

    /// The player asked to roast what was on the button, over the fire that was.
    private func roast(_ food: Supply, on tapped: UUID, now: Date) {
        guard offer.tap == .roast(tapped, food), let hearth = hearths.first(where: { $0.fire.id == tapped }),
              driver.roast(food, on: tapped, spend: { one in written("something to roast") { try $0.spend(one, worldID: $1, now: now) } }) else { return }
        player.see(to: .roasting(food, on: hearth.fire))
    }

    // MARK: - Logs

    /// The log that they are at.
    private var log: LyingLog? { woodcutting?.log(at: player, among: obstacles) }
    /// Where they would put down the one on their shoulder.
    private var room: FelledTree.Log? { woodcutting?.room(for: player, among: obstacles, clearOf: forage + sown) }

    /// The player asked for the log that was on the button. Refused, like everything else, unless it is still
    /// the one they are at.
    private func lift(_ tapped: LogName) {
        guard log?.name == tapped else { return }
        woodcutting?.lift(tapped, by: player, among: obstacles)
    }

    /// The player asked to put it down again, or onto the fire that was on the button. Nothing is written down
    /// before they stand where they do it: until then they can walk off with it.
    private func putDown() {
        guard player.shouldered != nil, let room else { return }
        player.see(to: .putting(down: room))
    }
    private func burn(_ tapped: UUID) {
        guard player.shouldered != nil, let fire = PlacementRules.fireToBurnALog(atX: player.worldX, z: player.worldZ, hearths: driver.hearths)?.fire, fire.id == tapped else { return }
        player.see(to: .burning(on: fire))
    }

    /// They stand there, and are about to let go of it.
    private func getRid(_ now: Date) {
        guard let woodcutting, let name = player.carried, let haul = player.getsRid else { return }
        switch haul {
        case .puts(let place):
            putDown(name, at: place, now)
            player.getRid(.down)
        case .burns(let id):
            guard let log = woodcutting.nodes.logs[name], let way = player.thinWay, let lie = placementNodes.lie(of: log, on: id, along: way),
                  driver.burnLog(on: id, keep: { noted("a log on a fire", now) { try $0.burn(name, worldID: $1, now: now) } }) else { return player.keepLog() }
            woodcutting.send(.fire(id, lie))
            player.getRid(.onFire)
        case .builds(let site): build(name, in: site, now)
        case .lifts, .takes: break
        }
    }

    // MARK: - Shelters

    /// All that there are, done or not.
    private var shelters: [Shelter] { woodcutting?.nodes.shelters.all ?? [] }

    /// Where one would be that begins with the log on their shoulder. That takes a moment to find out, so it is looked for once for as
    /// long as they stand still, and what is to be seen of it does not move about.
    private var site: Shelter.Place? {
        guard kept != nil, isStanding, player.shouldered != nil else { return nil }
        let here = SIMD3(player.worldX, player.worldZ, player.facing), others = standing
        if let sited, simd_distance(sited.from, here) < 0.005, sited.others == others { return sited.place }
        let place = ShelterRules.place(from: SIMD2(player.worldX, player.worldZ), facing: player.facing, on: terrain, among: obstacles, fires: fires, shelters: shelters, racks: racks, clearOf: forage + sown) { [woodcutting] at in
            woodcutting?.comesDown(onX: at.x, z: at.y) != true
        }
        sited = (here, others, place)
        return place
    }
    private var sited: (from: SIMD3<Double>, others: Int, place: Shelter.Place?)?
    /// How many things there are that somebody has built or planted.
    private var standing: Int { fires.count + shelters.count + racks.count + traps.count + crops.count }

    /// The player asked for a shelter ahead of them, or for the log on their shoulder to go into the one that was on the button. Nothing
    /// is written down before they stand where they do it, as with everything else that they do with a log.
    private func buildShelter() {
        guard let site else { return }
        woodcutting?.build(in: nil, at: site, by: player, among: obstacles)
    }
    private func placeLog(_ tapped: UUID) {
        guard player.shouldered != nil, case .placeLog(tapped)? = PlacementRules.offer(withLogAtX: player.worldX, z: player.worldZ, hearths: driver.hearths, shelters: shelters, hasRoom: false).tap,
              let shelter = shelters.first(where: { $0.id == tapped }) else { return }
        woodcutting?.build(in: tapped, at: shelter.place, by: player, among: obstacles)
    }

    /// The player asked for the last log of the shelter that was on the button. In the store that stays where it is until it is somewhere
    /// else, as one does that they pick up off the ground.
    private func takeLog(_ tapped: UUID) {
        guard offer.hold == .takeLog(tapped) else { return }
        woodcutting?.take(from: tapped, by: player, among: obstacles)
    }

    // MARK: - Racks

    /// Every one that stands there, and what is in it as it is written down.
    private(set) var racks: [Rack]
    /// Who writes down what goes into them from here: see `FarshoreTally`.
    private let phone: UUID

    /// Where one would be if they built one now: see `site`.
    private var stall: Rack.Place? {
        guard isStanding else { return nil }
        let here = SIMD3(player.worldX, player.worldZ, player.facing), others = standing
        if let racked, simd_distance(racked.from, here) < 0.005, racked.others == others { return racked.place }
        let place = RackRules.place(from: SIMD2(player.worldX, player.worldZ), facing: player.facing, on: terrain, among: obstacles, fires: fires, shelters: shelters, racks: racks, clearOf: forage + sown) { [woodcutting] at in
            woodcutting?.comesDown(onX: at.x, z: at.y) != true
        }
        racked = (here, others, place)
        return place
    }
    private var racked: (from: SIMD3<Double>, others: Int, place: Rack.Place?)?

    /// The one that they stand at and look at.
    private var rack: Rack? {
        let ahead = buildSpot
        return PlacementRules.seen(fromX: player.worldX, z: player.worldZ, ahead: SIMD2(ahead.x, ahead.z), among: racks)
    }
    /// What they can have out of that, and how much of it, each with a thumb of its own. Nothing with their hands full, or while somebody sleeps.
    private var shelf: [Supply: Offer] {
        guard night == nil, !player.isHauling, !player.isFelling, !player.isDigging, player.errands.allSatisfy({ $0.bed == nil && $0.prey == nil && !$0.isThrow }), let rack else { return [:] }
        return RackRules.offers(at: rack)
    }

    /// What somebody else has put into the one that they stand at, since anybody looked at it on this phone. They are told once, and when they can have it.
    private(set) var gift: IslandReport.Gift?
    private func lookIn() {
        guard let rack, rack.new != .none, !shelf.isEmpty, let i = racks.firstIndex(where: { $0.id == rack.id }) else { return }
        written("that they have looked into a rack") { try $0.look(into: rack.id, worldID: $1) }
        gift = IslandReport.Gift(n: (gift?.n ?? 0) + 1, what: rack.new)
        racks[i].new = .none
    }

    /// The feet of one, and what is in it: nobody walks through between its legs. A spear that comes in under the floor of it falls down there.
    static func feet(of racks: [Rack]) -> [Obstacle] {
        racks.flatMap { rack in
            let middle = [-0.45, -0.15, 0.15, 0.45].map { (rack.spot($0, 0), 0.30) }, legs = [(0.69, 0.39), (-0.69, 0.39), (0.69, -0.39), (-0.69, -0.39)].map { (rack.spot($0.0, $0.1), 0.10) }
            return (middle + legs).map { Obstacle(x: $0.0.x, z: $0.0.y, radius: $0.1, top: 0.74) }
        }
    }

    /// Those that there are now, and what is in them, from the store: see `refresh`.
    private func count() {
        guard let kept else { return }
        do { racks = try kept.store.racks(worldID: kept.worldID, for: phone) } catch { Self.log.error("could not read what is in the racks: \(error.localizedDescription)") }
        standUp()
    }

    /// The player asked for one beside the fire. It costs what it costs, and it is there when the store says so: see `build`.
    private func buildRack(now: Date) {
        let price = RackRules.price
        guard let place = stall, driver.belongings.carried.covers(price) else { return }
        var new: UUID?
        guard written("a rack", { new = try $0.build(rackAt: place, worldID: $1, now: now) }), let new else { return }
        driver.use(price)
        player.see(to: .raising(Rack(id: new, place: place, holds: .none), from: SIMD2(player.worldX, player.worldZ), for: price))
        count()
    }

    /// Or for all that they carry to go in there, as far as there is room for it.
    private func putIn(_ tapped: UUID, now: Date) {
        guard let rack, rack.id == tapped, case let load = RackRules.goesIn(driver.belongings.carried, beside: rack.holds), load != .none,
              written("what was put into a rack", { [phone] in try $0.put(load, into: tapped, by: phone, worldID: $1, now: now) }) else { return }
        driver.use(load)
        player.see(to: .stowing(load, isIn: true, at: rack, from: SIMD2(player.worldX, player.worldZ)))
        count()
    }

    /// Or for one of those out of it, or as many of them as they can carry. How many there are is for the store to say: somebody else can have taken some, and that is not to be
    /// seen while these have their hands full.
    private func takeOut(_ supply: Supply, of tapped: UUID, isAll: Bool, now: Date) {
        guard let rack, rack.id == tapped, case let most = RackRules.comesOut(supply, of: rack.holds, beside: driver.belongings.carried), most > 0 else { return }
        var stock = Stock.none, taken = Stock.none
        stock[supply] = isAll ? most : 1
        guard written("what was taken out of a rack", { [phone, stock] in taken = try $0.take(stock, outOf: tapped, by: phone, worldID: $1, now: now) }) else { return }
        if taken != .none {
            driver.gain(taken)
            player.see(to: .stowing(taken, isIn: false, at: rack, from: SIMD2(player.worldX, player.worldZ)))
        }
        count()
    }

    /// Or for the whole thing down again, once it is empty. That is for the store to say: somebody may have put something in.
    private func takeDown(_ tapped: UUID, now: Date) {
        guard let rack, rack.id == tapped, rack.holds == .none else { return }
        let back = RackRules.comesBack(beside: driver.belongings.carried)
        var isDown = false
        guard written("that a rack was taken down", { isDown = try $0.takeDown(rack: tapped, givingBack: back, worldID: $1, now: now) }) else { return }
        if isDown {
            driver.gain(back)
            player.see(to: .clearing(rack, from: SIMD2(player.worldX, player.worldZ), for: back))
        }
        count()
    }

    // MARK: - Traps

    /// Every one that they have set up, and whether there is a hare in it.
    private(set) var traps: [Trap]

    /// The island as a hare knows it.
    private var meadow: DeerGround { DeerGround(terrain: terrain, cover: cover, obstacles: obstacles, camps: camps).forAHare }
    /// Where one would be if they set one up now: see `site`.
    private var den: Trap.Place? {
        // Not while they are still taking one apart there, and not if it cannot be written down.
        guard isStanding, kept != nil, carried.covers(TrapRules.price), !player.errands.contains(where: { $0.trap?.what == .folds }) else { return nil }
        let here = SIMD3(player.worldX, player.worldZ, player.facing), others = standing
        if let denned, simd_distance(denned.from, here) < 0.005, denned.others == others { return denned.place }
        // A fire that is out does not keep a hare away. But it burns again tomorrow, and then nothing would ever come to a trap beside it.
        var meadow = meadow
        meadow.camps += driver.hearths.filter(\.isOut).map { SIMD2($0.fire.x, $0.fire.z) }
        let place = TrapRules.place(from: SIMD2(player.worldX, player.worldZ), facing: player.facing, on: meadow, homes: terrain.definition.hares, traps: traps, clearOf: forage + sown) { [woodcutting] at in
            woodcutting?.comesDown(onX: at.x, z: at.y) != true
        }
        denned = (here, others, place)
        return place
    }
    private var denned: (from: SIMD3<Double>, others: Int, place: Trap.Place?)?

    /// The one that they stand at and look at.
    private var trap: Trap? {
        let ahead = buildSpot
        return PlacementRules.seen(fromX: player.worldX, z: player.worldZ, ahead: SIMD2(ahead.x, ahead.z), among: traps)
    }

    /// Those that there are now, from the store: see `refresh`.
    private func lookAtTheTraps() {
        guard let kept else { return }
        do { traps = try kept.store.traps(worldID: kept.worldID) } catch { Self.log.error("could not read where the traps are: \(error.localizedDescription)") }
        standUp()
    }

    /// That one has come down over a hare, and has been down since then. It is so as well if it cannot be written down: then it happens again when the island is opened the next time.
    private func shut(_ trap: Trap, since: Date) {
        guard let i = traps.firstIndex(where: { $0.id == trap.id && !$0.isShut }) else { return }
        (traps[i].isShut, traps[i].since) = (true, since)
        written("that there is a hare in a trap") { try $0.shut(trap: trap.id, since: since, worldID: $1) }
    }
    /// A night has gone by, however short it was for them. There is a hare now in every one of them that hares come to.
    private func fillTheTraps(_ now: Date) {
        let meadow = meadow
        for trap in traps where TrapRules.isWild(trap, on: meadow) { shut(trap, since: max(now, trap.since + 0.001)) }
        cages.isUnseen = true
    }

    /// The player asked for one in front of them. It costs what it costs, and it is there when the store says so: see `build`.
    private func buildTrap(now: Date) {
        let price = TrapRules.price
        guard let place = den, driver.belongings.carried.covers(price) else { return }
        var new: UUID?
        guard written("a trap", { new = try $0.set(trapAt: place, worldID: $1, now: now) }), let new else { return }
        driver.use(price)
        player.see(to: .setting(Trap(id: new, place: place, since: now, isShut: false), from: SIMD2(player.worldX, player.worldZ), for: price))
        lookAtTheTraps()
    }

    /// Or for the hare that is in there. They go round to the front of it, and until they are there nothing is different: see `carve`.
    private func takeFromTrap(_ tapped: UUID) {
        guard offer.tap == .takeFromTrap(tapped), let trap else { return }
        player.see(to: .emptying(trap, from: SIMD2(player.worldX, player.worldZ), on: terrain, among: solid))
    }

    /// Or for one without a hare to come down again. Whether there is none is for the store to say: one can have gone in there on the other phone.
    private func takeTrapDown(_ tapped: UUID, now: Date) {
        guard let trap, trap.id == tapped, !trap.isShut else { return }
        let back = TrapRules.comesBack(beside: driver.belongings.carried)
        var isDown = false
        guard written("that a trap was taken down", { isDown = try $0.takeDown(trap: tapped, givingBack: back, worldID: $1, now: now) }) else { return }
        if isDown {
            driver.gain(back)
            player.see(to: .folding(trap, from: SIMD2(player.worldX, player.worldZ), for: back))
        }
        lookAtTheTraps()
    }

    // MARK: - Sleeping

    /// Where they lie in one, in its own space: as far back as the roof lets them.
    static let bed = SIMD2(0.04, -0.37)

    /// Whether a fire warms somebody who lies in there.
    private func isByAFire(in shelter: Shelter) -> Bool {
        let bed = shelter.spot(Self.bed.x, Self.bed.y)
        return ProximityRules.isNearAnyFire(playerX: bed.x, playerZ: bed.y, fires: driver.hearths.filter { !$0.isOut }.map(\.fire))
    }

    /// What would keep them awake in the shelter that is on the button.
    private func awake(_ offer: Offer, _ hour: Double) -> SleepRules.Awake? {
        guard case .sleep(let id)? = offer.tap, let shelter = shelters.first(where: { $0.id == id }) else { return nil }
        return SleepRules.awake(hour: hour, needs: needs, isByAFire: isByAFire(in: shelter))
    }

    /// The player asked to sleep in the shelter that was on the button. Refused, like everything else, unless that is still what the rules would
    /// let them do from where they are.
    private func sleep(in tapped: UUID, now: Date) {
        let offer = offer
        guard offer.tap == .sleep(tapped), awake(offer, clock.timeOfDay(at: now)) == nil else { return }
        bedtime = clock.day(at: now)
        woodcutting?.sleep(in: tapped, by: player, among: obstacles)
    }

    /// The day on which they last asked for that. It can be over before they lie there.
    private var bedtime = 0

    /// The night, for whoever sleeps through it. All of the island goes on as much faster as that: the hour, the needs, the fires and what grows.
    /// - Returns: how many seconds of it have gone by since the last picture.
    private func sleep(_ inbox: Inbox, _ dt: Double, _ now: Date) -> Double {
        if night == nil, let bed = player.isAtBed, let shelter = shelters.first(where: { $0.id == bed.shelter }) {
            night = Night(in: shelter, seen: bedside(shelter), from: SIMD2(player.worldX, player.worldZ), day: bedtime)
        }
        guard var night else { return dt }
        if player.isAtBed == nil { night.leave() }
        switch night.step(dt) {
        case .lies: lieDown(in: night.shelter, now)
        case .stands: getUp(in: night.shelter, from: night.knelt, seen: night.view.morning, inbox.heading)
        case nil: break
        }
        let left = (1 - clock.timeOfDay(at: now)) * SessionClock.dayLength, spent = dt * night.haste(left: left)
        clock = clock.advancingStart(by: dt - spent)
        driver.skip(spent - dt)
        if clock.day(at: now) > night.day { night.wake() }
        if let need = SleepRules.wakes(driver.state, isByAFire: isByAFire(in: night.shelter)) { night.wake(by: need) }
        self.night = night.isOver ? nil : night
        return spent
    }

    private func bedside(_ shelter: Shelter) -> Bedside { Bedside(of: shelter, on: terrain, among: obstacles, plants: plants) }

    /// In the dark. What they carried lies beside them. If it cannot be written down that this is their home now, it is that until they leave.
    private func lieDown(in shelter: Shelter, _ now: Date) {
        sleepsIn = shelter.id
        written("where they sleep") { try $0.sleep(in: shelter.id, worldID: $1, now: now) }
        let bed = shelter.spot(Self.bed.x, Self.bed.y), spots = [SIMD2(-1.45, 0.15), SIMD2(1.45, 0.15), SIMD2(-0.7, 0.85), SIMD2(0.7, 0.85)].map { shelter.spot($0.x, $0.y) }
        player.lie(at: bed, facing: shelter.place.yaw, on: terrain)
        let spot = spots.first { obstacles.isClear(x: $0.x, z: $0.y, radius: 0.35) } ?? spots[2]
        let leaning = atHand.reduce(into: [:]) { $0[$1] = woodcutting?.nodes.shelters.place(of: $1, in: shelter.id) }
        beside.show(carried == .none && leaning.isEmpty ? nil : Dropped(x: spot.x, z: spot.y, stock: carried), tools: leaning)
    }

    /// In the dark as well: in front of it, on one knee, and with their back to it.
    /// - Parameters:
    ///   - knelt: from where they would have got into it.
    ///   - heading: which way whoever looks at them looks, wherever the finger says.
    ///   - seconds: how long they stay down before that.
    private func getUp(in shelter: Shelter, from knelt: SIMD2<Double>, seen heading: Double, _ finger: Double, after seconds: Double = 0) {
        let (at, facing) = shelter.rising(from: knelt) { obstacles.isClear(x: $0.x, z: $0.y, radius: $1) }
        player.wakeUp(at: at, facing: facing, on: terrain, after: seconds)
        beside.show(nil)
        vantage.face(heading, looking: finger)
        isCut = true
    }

    /// They stand there with it. If it cannot be written down they keep it.
    private func build(_ name: LogName, in site: Errand.Site, _ now: Date) {
        guard let woodcutting, let joint = woodcutting.joint(for: player, in: site.shelter, at: site.place) else { return player.keepLog() }
        let log = BuiltShelter.Log(name: name, isThinUp: joint.isThinUp)
        // With the last one that it takes they are at home there.
        var id = site.shelter, whole = shelters.first { $0.id == id }
        woodcutting.nodes.logs.carried.map { whole?.logs.append($0.length) }
        let isDone = whole?.isDone == true
        let isKept = noted("a log of a shelter", now) { store, world in
            if let id { try store.build(log, into: id, isDone: isDone, worldID: world, now: now) } else { id = try store.begin(site.place, with: log, worldID: world, now: now) }
        }
        guard isKept, let id else { return player.keepLog() }
        if isDone { sleepsIn = id }
        woodcutting.put(joint, into: Logs.Built(shelter: id, place: site.place, isThinUp: joint.isThinUp), by: player)
    }

    /// If it cannot be written down it lies there all the same, for as long as anybody is here to see it.
    private func putDown(_ name: LogName, at place: FelledTree.Log, _ now: Date) {
        if !noted("where a log is", now, { try $0.move(name, to: place, worldID: $1, now: now) }) {
            if let i = unwritten.firstIndex(where: { $0.name == name }) { unwritten[i].place = place } else { unwritten.append((name, place)) }
        }
        woodcutting?.send(.ground(place))
    }
    /// Where logs lie that could not be written down so far. The one that came out of a shelter first is the first of them: in the store it is on top of
    /// the others.
    private var unwritten: [(name: LogName, place: FelledTree.Log)] = []

    /// Writes down what has become of a log, and before that whatever could not be written down of the others: in the store one of them may be
    /// part of a shelter still, and the next one that goes into that would be something else tomorrow.
    private func noted(_ what: String, _ now: Date, _ write: (WorldStore, UUID) throws -> Void) -> Bool {
        unwritten.removeAll { log in written("where a log is") { try $0.move(log.name, to: log.place, worldID: $1, now: now) } }
        return written(what, write)
    }

    /// Going down, they let go of what they have on their shoulder. It comes down beside them.
    private func loseLog(_ now: Date) {
        guard let woodcutting, let name = player.carried, !woodcutting.nodes.logs.isSent,
              let place = woodcutting.room(for: player, turned: .pi / 2, among: obstacles, clearOf: forage + sown) else { return }
        putDown(name, at: place, now)
    }

    /// What has come of all that since the last picture.
    private func cut(_ dt: Double, _ now: Date) {
        guard let woodcutting else { return }
        getRid(now)
        // There, and out of the way before anybody is shown one: see `framesUnseen`.
        if framesDrawn == Self.framesUnseen {
            woodcutting.settle(among: &obstacles)
            placementNodes.settle()
            shelves.forget()
        }
        // No tree comes down on what is theirs. A shelter is too big to be one spot, and so is a rack.
        var theirs: [SIMD2<Double>] = fires.map { SIMD2($0.x, $0.z) }
        if let dropped = driver.belongings.dropped { theirs.append(SIMD2(dropped.x, dropped.z)) }
        for x in [0.6, -0.6] { theirs += shelters.map { $0.spot(x, -0.6) } }
        for x in [0.45, -0.45] { theirs += racks.map { $0.spot(x, 0) } }
        theirs += traps.map(\.middle)
        let events = woodcutting.step(player, looking: look.heading, dt: dt, eye: camera.simdWorldPosition, sky: atmosphere.state, sparing: theirs, rather: yields + crops.map(\.spot), among: &obstacles) { tree in
            written("a tree that was cut down") { try $0.fell(tree, worldID: $1, now: now) }
        }
        for event in events {
            switch event {
            case .strikes:
                strokes += 1
                fauna.hear(.chopping, at: SIMD2(player.worldX, player.worldZ))
                heard?.by.play(.chop)
            case .falls(let what):
                if what == .lands {
                    falls += 1
                    fauna.hear(.tree, at: SIMD2(player.worldX, player.worldZ))
                    jolt.hit()
                }
                if let noise = Self.noise(of: what) { heard?.by.play(noise) }
            case .lands:
                thuds += 1
                heard?.by.play(.log)
            case .hits(let what):
                thuds += 1
                heard?.by.play(what == .ground ? .ram : .knock)
            case .burns(let fire, let log):
                thuds += 1
                let isOut = driver.hearths.contains { $0.fire.id == fire && $0.left <= LogRules.seconds }
                for noise in [.log, isOut ? .light : .feed] as [Noise] { heard?.by.play(noise) }
                placementNodes.burn(log, on: fire)
            }
        }
    }

    /// Everything that plants make way for, and what lies about.
    private var built: [any Built] { (shelters as [any Built]) + (racks as [any Built]) + (traps as [any Built]) }
    /// Works out what nobody gets at any more, whenever there is a log or one of those somewhere else, or something else is planted.
    private func uncover() {
        let lying = woodcutting?.nodes.logs.lying ?? [], built = built, sites = built.map(\.place), beds = crops.map(\.spot)
        guard lying != covering.logs || sites != covering.sites || beds != covering.beds else { return }
        covering = (lying, sites, beds)
        func found(_ isIt: (ForagePoint) -> Bool) -> Set<Int> { Set((forage + sown).filter(isIt).map(\.id)) }
        // Nothing comes to lie where something is planted, either.
        cleared = found { point in built.contains { $0.covers(point) } || point.makesWay && beds.contains { simd_distance($0, SIMD2(point.x, point.z)) < 0.4 } }
        driver.covered = cleared.union(found { point in lying.contains { $0.covers(point) } })
    }
    /// The logs that lay there, where everything stood that they have built and where something was planted when that was last worked out.
    private var covering: (logs: [LyingLog], sites: [Shelter.Place], beds: [SIMD2<Double>]) = ([], [], [])
    /// What has made way for one of those, by `ForagePoint.id`: it is not to be seen as long as that stands. What lies under a log is.
    private var cleared: Set<Int> = []
    private(set) var strokes = 0, falls = 0, thuds = 0

    /// What a tree sounds of on its way down. That its leaves are there and that it is in pieces is heard with
    /// what comes right before.
    private static func noise(of event: Fall.Event) -> Noise? {
        switch event {
        case .cracks: return .crack
        case .rushes: return .crown
        case .lands: return .thud
        case .thuds: return .wood
        case .touches, .breaks, .settles: return nil
        }
    }

    /// The view comes round to what they have in front of them.
    private func attend(_ inbox: Inbox) {
        var sight: Vantage.Sight?
        if let first = player.errands.first, first.isBegun { sight = first.tool.map { .hands($0) } ?? (first.act == .roast ? .fire : first.tree != nil && player.isFelling ? .tree : nil) }
        guard sight != attended else { return }
        attended = sight
        if let sight, !inbox.isStill { vantage.attend(sight, facing: player.facing, looking: inbox.heading + vantage.turned) } else { vantage.leave() }
    }
    private var attended: Vantage.Sight?

    /// What it takes of them to do that.
    private static func act(for action: ForageAction) -> Person.Act {
        switch action {
        case .drink, .eat: return .eat
        case .pickUp(.wood): return .stick
        case .pickUp: return .stone
        case .pullUp: return .pull
        }
    }

    /// What it sounds of to do that, and when: how much of it is done by then, 0 to 1.
    private static func noises(of action: ForageAction) -> [(what: Noise, at: Double)] {
        switch action {
        case .drink: return [(.drink, 0)]
        case .eat: return [(.pick, 0)]
        case .pickUp(.wood): return [(.stick, 0)]
        case .pickUp: return [(.stone, 0)]
        // Their hands in its leaves, then all of it out of the ground, and the earth that falls off it.
        case .pullUp: return [(.pick, 0), (.pull, Pulling.gives / Pulling.seconds), (.earth(isSand: false), Pulling.up / Pulling.seconds)]
        }
    }

    /// Whatever they pull up comes along with their hands from the very picture on in which it is not in the ground any more: see `ForageNodes.reconcile`.
    private func pull(_ dt: Double) {
        // Out of the way before anybody is shown one: see `framesUnseen`.
        if framesDrawn == Self.framesUnseen { pulled?.forget() }
        // All those leaves, thrown aside.
        if pulled?.step(dt, player, on: terrain, forageNodes.plant) == true { heard?.by.play(.pick) }
    }

    /// What the one button offers this frame: the rules' answer, minus what lies under a fire that
    /// they have not taken apart yet, and minus anything that needs somewhere to write when there
    /// is nowhere.
    private var offer: Offer {
        if let night, night.isAsleep { return Offer(tap: night.isSound ? .getUp : nil) }
        // On their way to bed there is nothing else to be done either, but to walk off, and on their way to a deer. Nor is there with their spear over
        // their shoulder.
        guard player.errands.allSatisfy({ $0.bed == nil && $0.prey == nil && !$0.isThrow }) else { return .nothing }
        // With one of those on their shoulder there is nothing else to be done, and nothing at all while they lift it or
        // let go of it.
        guard !player.isHauling else {
            return player.shouldered == nil ? .nothing : PlacementRules.offer(withLogAtX: player.worldX, z: player.worldZ, hearths: hearths, shelters: shelters, hasRoom: room != nil, hasRoomForAShelter: site != nil)
        }
        // And with their rod in front of them only what that is good for.
        guard !player.isToFish else { return haul }
        let point = driver.offer.flatMap { point in point.makesWay && seen.contains { point.isUnder(fireAtX: $0.fire.x, z: $0.fire.z) } ? nil : point }
        var offer = PlacementRules.offer(point, bed: bed.map(CropRules.spot), young: driver.young, dropped: dropped.map { SIMD2($0.x, $0.z) }, prey: prey, whole: whole, tree: tree, log: log, playerX: player.worldX, playerZ: player.worldZ,
                                         playerHeight: terrain.height(atX: player.worldX, z: player.worldZ), spot: buildSpot,
                                         seaLevel: terrain.definition.seaLevel, hearths: hearths, shelters: shelters, racks: racks, hasRoomForARack: stall != nil, traps: traps, hasRoomForATrap: den != nil, hasWater: water != nil && hasRoomForAFish, carried: carried, tools: tools, thrown: driver.belongings.thrown, isStanding: isStanding, isCutting: player.isFelling || player.isDigging,
                                         isHungry: RoastRules.isHungry(needs))
        if kept == nil { offer.hold = nil }
        return offer
    }

    /// What they left behind, what is left in each fire, and what they carry — or what a
    /// script says.
    private var dropped: Dropped? {
        #if DEBUG
        if let far = Stage.current?["dropped"] { return Dropped(x: player.ahead(far).x, z: player.ahead(far).z, stock: Stock(wood: 5, stone: 4)) }
        #endif
        return driver.belongings.dropped
    }
    private var hearths: [Hearth] {
        var hearths = driver.hearths
        #if DEBUG
        if let fuel = Stage.current?["fuel"] { hearths = hearths.map { Hearth($0.fire, left: fuel) } }
        if Stage.current?["spare"] == 1 { hearths.append(Hearth(FirePosition(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, x: -900, z: -900), left: FireRules.full)) }
        #endif
        return hearths
    }
    private var carried: Stock {
        let carried = driver.belongings.carried
        #if DEBUG
        if let stage = Stage.current { return Supply.allCases.reduce(into: carried) { $0[$1] = stage[$1.rawValue].map(Int.init) ?? $0[$1] } }
        #endif
        return carried
    }

    private var tools: Set<Tool> {
        var tools = driver.belongings.tools
        #if DEBUG
        for tool in Tool.allCases { Stage.current?[tool.rawValue].map { if $0 == 1 { tools.insert(tool) } else { tools.remove(tool) } } }
        #endif
        return tools
    }

    /// What they have been asked to do and their hands have not got to yet.
    private var unreached: some Sequence<Errand> { player.errands.lazy.filter { !$0.isReached } }

    /// Every fire there is as far as anybody can see, and how much is left in it. None is there
    /// before their hands are at it, and none burns before they have laid it; none has a stick before
    /// they have put it there; and one that they put out is there until they have taken it apart.
    var seen: [Hearth] {
        var seen = hearths
        for errand in player.errands {
            if case .clears(let hearth)? = errand.fire { seen.append(Hearth(hearth.fire, left: errand.isReached ? 0 : hearth.left)) }
        }
        for errand in player.errands {
            switch errand.fire {
            case .feeds(let id)? where !errand.isReached:
                for i in seen.indices where seen[i].fire.id == id { seen[i].left = max(seen[i].left - FireRules.secondsPerStick, 0) }
            case .lays(let id)?:
                if !errand.isReached { seen.removeAll { $0.fire.id == id } }
                for i in seen.indices where seen[i].fire.id == id { seen[i].left = 0 }
            case .feeds?, .clears?, nil: continue
            }
        }
        // And none has a log before that is there.
        if let id = woodcutting?.nodes.logs.bound {
            for i in seen.indices where seen[i].fire.id == id { seen[i].left = max(seen[i].left - LogRules.seconds, 0) }
        }
        return seen
    }

    /// The fire that their hands are at just now, laying it or taking it apart.
    private var underway: PlacementNodes.Work? {
        guard let errand = player.errands.first, let done = errand.done else { return nil }
        let place = SIMD2(player.worldX, player.worldZ), palms = player.person?.hands?.palms ?? []
        switch errand.fire {
        case .lays(let fire)?: return PlacementNodes.Work(fire: fire, share: done, from: place, palms: palms)
        case .clears(let hearth)?: return PlacementNodes.Work(fire: hearth.fire.id, share: 1 - done, from: place, palms: palms)
        case .feeds?, nil: return nil
        }
    }

    /// Puts those there, and takes away whatever else there was.
    private func raise(_ seen: [Hearth]) {
        placementNodes.reconcile(seen.map { (id: $0.fire.id, kind: .campfire, x: $0.fire.x, z: $0.fire.z) })
    }

    /// Another day, or none. Every fire burns as if it had for hours, and what they had begun to take
    /// apart is gone.
    private func settleFires() {
        raise(seen)
        placementNodes.settle()
    }

    /// What they have on their back, and what lies where they left it. Whoever goes down does it
    /// with everything on their back, and it is only when they have woken somewhere else that it
    /// lies there.
    private func carry() {
        guard !driver.state.isDead else { return }
        // Before anybody is looking, all there can be: see `framesUnseen`.
        let isSeen = framesDrawn >= Self.framesUnseen, missing = player.errands.reduce(Stock.none) { $0 + $1.missing }
        guard !player.isAsleep else { player.person?.harness?.show(.none); return }
        player.person?.harness?.show(isSeen ? carried - missing : Supply.allCases.reduce(into: .none) { $0[$1] = PackRules.most }, tools: isSeen ? atHand : Set(Tool.allCases), making: player.errands.lazy.compactMap(\.tool).first,
                                     isRehearsal: !isSeen)
        // What they have again is not over there.
        if isSeen, driver.belongings.thrown == nil, !isFetching { spearing.take() }
        heap.show(cinema.isPlaying ? dropped ?? player.errands.lazy.compactMap(\.heap).first : nil)
    }

    /// Whoever walks past a stick with their hands full has not asked about it.
    private var isStanding: Bool { simd_length(player.velocity) < 0.4 }

    /// Whether they are where a fire would warm them that wants wood.
    private var isFireLow: Bool {
        hearths.contains { hearth in
            FireRules.isLow(hearth.left) && ProximityRules.isNearAnyFire(playerX: player.worldX, playerZ: player.worldZ, fires: [hearth.fire])
        }
    }

    // MARK: - The camera

    /// Points the camera at whatever it is there to show, and starts the
    /// session when it gets to the player's shoulder.
    private func direct(_ inbox: inout Inbox, _ dt: Double, _ now: Date) {
        let wasPlaying = cinema.isPlaying
        if inbox.framing != cinema.framing {
            // Leaving the game for the title is another hour and maybe another
            // place, so there is no way of getting there but a cut.
            let isCut = wasPlaying || inbox.glide == 0
            if wasPlaying {
                // They may be at home somewhere else by now, and there is
                // another way to look from there.
                woodcutting?.settle(among: &obstacles)
                findHome()
                outlook = lookOut()
                settleIn(heading: outlook)
                driver.rekindle()
                driver.takeBack()
                driver.takeSpear()
                spearing.take()
                settleFires()
            }
            cinema.go(to: inbox.framing, from: isCut ? nil : shown, over: inbox.glide)
            // Where they are on the title is where the day begins for them, so on the way from there into the game there is nothing to put right.
            if wasPlaying { settleAnimals(now) }
        }
        cinema.advance(by: dt)
        guard cinema.isPlaying, !wasPlaying else { return }
        beginDay(now: now)
        // The way the camera came in. What the inbox still has is the way the
        // last session was looking when it ended.
        (inbox.heading, inbox.pitch) = (outlook, FollowCamera.restingPitch)
        self.inbox.withLock { [inbox] in ($0.heading, $0.pitch) = (inbox.heading, inbox.pitch) }
        vantage = Vantage()
    }
    private var shown: Shot?

    /// Frames the picture, once everything in it has moved.
    private func frame(_ inbox: Inbox, _ dt: Double) {
        if let night, night.isAsleep { return camera.show(night.view.shot(creep: inbox.isStill ? 0 : night.creep, over: terrain)) }
        let rate = isCut ? .infinity : dt * (inbox.isLooking ? 45 : 8)
        vantage.step(dt)
        (camera.near, camera.views) = (vantage.near, hooking.views + [(FollowCamera.mark, spearing.closeness)])
        jolt.step(dt)
        // Going to the title or away from it, the player's view is waiting
        // where the session will begin.
        let wanted = cinema.isPlaying ? hooking.look(inbox.heading + vantage.turned, inbox.pitch, past: player, sea: terrain.definition.seaLevel) : (outlook, FollowCamera.restingPitch)
        look.heading += (wanted.0 - look.heading) * (1 - exp(-rate))
        look.pitch += (wanted.1 - look.pitch) * (1 - exp(-rate))
        camera.follow(player, heading: look.heading, pitch: look.pitch, dt: isCut ? nil : dt, over: terrain, around: obstacles)
        isCut = false

        var target = camera.shot
        switch cinema.framing {
        case .follow: break
        case .title: target = staged(.title, drifting: inbox.isStill ? 0 : weather)
        case .portrait: target = staged(.portrait, drifting: inbox.isStill ? 0 : weather)
        }
        var shot = cinema.shot(toward: target)
        shown = shot
        if framesDrawn < Self.framesUnseen {
            let turn = Double(framesDrawn) / Double(Self.framesUnseen) * 2 * .pi, eye = camera.shot.aim, aim = eye + SIMD3(sin(turn), -0.05, cos(turn))
            let place = SIMD3<Float>(eye + (aim - eye) * 3)
            woodcutting?.nodes.rehearse(at: place)
            placementNodes.rehearse(at: place)
            shelves.rehearse(at: place)
            fauna.nodes?.rehearse(at: place)
            fauna.birds?.rehearse(at: place)
            fauna.shells?.rehearse(at: place)
            fauna.furs?.rehearse(at: place)
            fauna.fins?.rehearse(at: place)
            splashes.rehearse(at: place)
            hooking.rehearse(at: place)
            spearing.thrown.rehearse(at: place)
            spadework.spadefuls.forEach { $0.rehearse(at: place) }
            pulled?.rehearse(at: place, on: terrain)
            return camera.show(Shot(eye: eye, aim: aim, fov: 75))
        }
        guard cinema.isPlaying else { return camera.show(shot.clear(of: terrain)) }
        guard !inbox.isStill else { return }
        // About to go out, and the ground will not keep still. Nor does it when a tree hits it.
        let swimming = NeedSignalRules.sight(needs).swimming, roll = 0.035 * swimming * sin(weather * 0.9) * (0.7 + 0.3 * sin(weather * 0.37)) + jolt.roll
        guard roll != 0 || jolt.up != 0 else { return }
        shot.roll = roll
        shot.eye.y += jolt.up
        camera.show(shot)
    }

    private func staged(_ framing: Staging, drifting seconds: Double) -> Shot {
        var staging = framing
        #if DEBUG
        staging = staging.restaged(by: Stage.current)
        #endif
        let spot = home.spot
        return staging.shot(of: SIMD3(spot.x, terrain.height(atX: spot.x, z: spot.y), spot.y), looking: outlook, drifting: seconds)
    }

    // MARK: - One frame

    #if DEBUG
    /// Stands the scene the way `Stage` asks, for a screenshot.
    private func pose(_ inbox: inout Inbox) {
        guard let stage = Stage.current else { return }
        if stage.number != posed {
            posed = stage.number
            isCut = true
            if let who = stage["who"], let person = someone(who == 0 ? .woman : .man) { dress(as: person) }
            if stage["stay"] != 1, stage["x"] != nil || stage["forage"] != nil || stage["facing"] != nil || stage["heading"] != nil {
                let thing = stage["forage"].map { forage[Int($0)] }, turned = stage["heading"] ?? 0
                player.place(x: stage["x"] ?? thing.map { $0.x - sin(turned) * 1.7 } ?? player.worldX,
                             z: stage["z"] ?? thing.map { $0.z - cos(turned) * 1.7 } ?? player.worldZ,
                             facing: stage["facing"] ?? turned, on: terrain)
            }
            if let away = stage["gulls"] { visit(fauna.gulls.all.filter(\.isStanding).map(\.place), away, stage) }
            if let away = stage["crabs"] { visit(fauna.crabs.all.filter { $0.sunk == 0 }.map(\.place), away, stage) }
            if let away = stage["hares"] { visit(fauna.hares.all.filter { !$0.isGone }.map(\.place), away, stage) }
            if let away = stage["shoal"] { visit(fauna.shoals.homes, away, stage) }
            if let many = stage["deer"] { herd(Int(many), stage) }
            if stage["aim"] != nil { driver.own(.spear) }
            if stage["make"] == 1 { driver.gain(Stock(wood: PackRules.most, stone: PackRules.most)) }
        }
        if stage["aim"] != nil, driver.belongings.thrown == nil, !player.isToThrow, !player.isThrowing { ask(.aim) }
        if stage["aim"] == 2, player.isReady { ask(.letGo) }
        // Over and over, because nobody can say when the shutter will go.
        if let act = stage["act"], let person = player.person, !person.isBusy { person.perform(act == 1 ? .gather : .lay) }
        if let down = stage["trap"] { snare(down == 1, stage) }
        if stage["log"] == 1, player.errands.isEmpty, case .lift(let log)? = offer.tap { ask(.lift(log)) }
        if stage["sleep"] == 1, player.errands.isEmpty, case .sleep(let shelter)? = offer.tap { ask(.sleep(shelter)) }
        if stage["make"] == 1, player.errands.isEmpty, case .make(let tool)? = offer.tap { ask(.make(tool)) }
        if let what = stage["roast"], player.errands.isEmpty {
            let food: Supply = what == 2 ? .fish : .meat
            if carried[food] == 0 { driver.gain(.one(food)) }
            driver.starve()
            if case .roast(let fire, let food)? = offer.tap { ask(.roast(fire, food)) }
        }
        if stage["carve"] == 1, player.errands.isEmpty, case .takeMeat(let id)? = offer.tap { ask(.takeMeat(id)) }
        if stage["catch"] == 1, player.errands.isEmpty, case .takeWhole(let one)? = offer.tap { ask(.takeWhole(one)) }
        if stage["dig"] == 1, spade.offer.tap == .dig { ask(.dig) }
        if stage["level"] == 1, spade.offer.hold == .level, spade.notLevelled == nil { ask(.level) }
        camera.distance = stage["near"] ?? FollowCamera.distance
        if let time = stage["time"] {
            clock = SessionClock(startedAt: Date().addingTimeInterval(-time * SessionClock.dayLength))
        }
        inbox.heading = stage["heading"] ?? inbox.heading
        inbox.pitch = stage["pitch"] ?? inbox.pitch
        if let walk = stage["walk"] { inbox.input = SIMD2(0, walk) }
        if let hold = stage["hold"] { inbox.held = hold == 2 ? spade.offer.hold : offer.hold }
    }
    /// They stand so many metres from the nearest of those places, and look at it, or past it.
    private func visit(_ places: [SIMD2<Double>], _ away: Double, _ stage: Stage) {
        let here = SIMD2(player.worldX, player.worldZ), way = stage["heading"] ?? player.facing, ahead = SIMD2(sin(way), cos(way))
        guard let place = places.min(by: { simd_distance($0, here) < simd_distance($1, here) }) else { return }
        let spot = place - ahead * away - SIMD2(-ahead.y, ahead.x) * (stage["beside"] ?? 0)
        player.place(x: spot.x, z: spot.y, facing: way, on: terrain)
    }

    /// So many deer ahead of them, side by side and no two of them turned the same way.
    private func herd(_ many: Int, _ stage: Stage) {
        let way = stage["heading"] ?? player.facing, ahead = SIMD2(sin(way), cos(way)), right = SIMD2(-ahead.y, ahead.x)
        let here = SIMD2(player.worldX, player.worldZ), away = stage["away"] ?? 8, middle = Double(many - 1) / 2
        var deer = Array(fauna.life.deer.prefix(many))
        for n in deer.indices {
            deer[n].place = here + ahead * (away + 1.3 * Double(n % 2))
            deer[n].place += right * ((Double(n) - middle) * 2.3)
            deer[n].heading = way + [1.35, -0.6, 2.5][n % 3]
            switch stage.word("does") {
            case "look": (deer[n].doing, deer[n].minds) = (.looks(0), here)
            case "walk": deer[n].doing = .walks(deer[n].place + ahead * 20)
            case "run": (deer[n].doing, deer[n].minds) = (.flees(0), here)
            case "lie": (deer[n].doing, deer[n].minds) = (.falls(DeerRules.falling), here)
            default: deer[n].doing = .grazes(1e6)
            }
        }
        fauna.pose(deer)
    }

    /// Level ground in front of them with so many of those in it, and how much of each has grown.
    private func sow(_ many: Int, _ stage: Stage) {
        let here = SIMD2(stage["x"] ?? player.worldX, stage["z"] ?? player.worldZ), way = stage["heading"] ?? stage["facing"] ?? 0, spot = here + SIMD2(sin(way), cos(way)) * (stage["away"] ?? 2.6)
        guard case .success(let dig) = DiggingRules.level(round: spot, facing: way, on: terrain, among: obstacles, besides: rooted, kind: kind) else { return }
        var earth = dig.earth(terrain.earth, after: dig.strokes.count)
        reshape(to: earth)
        for _ in 0..<many {
            guard let cell = CropRules.place(from: spot, facing: way, on: terrain, beside: Set(crops.map(\.cell)), among: obstacles, besides: fixed) else { break }
            crops.append(Crop(cell, plantedAt: Date().addingTimeInterval(-CropRules.ripe * (stage["grown"] ?? 1))))
            earth = CropRules.heaped(earth, over: cell)
        }
        reshape(to: earth)
    }

    /// A rack in front of them with so many of each in it. It is only there to be looked at: the store knows nothing of it.
    private func furnish(_ many: Int, _ stage: Stage) {
        let here = SIMD2(stage["x"] ?? player.worldX, stage["z"] ?? player.worldZ), way = stage["facing"] ?? stage["heading"] ?? 0, spot = here + SIMD2(sin(way), cos(way)) * (stage["away"] ?? 1.5)
        racks = [Rack(id: UUID(), place: Rack.Place(x: spot.x, z: spot.y, yaw: way + .pi + (stage["slant"] ?? 0)), holds: Supply.allCases.reduce(into: .none) { $0[$1] = min(many, RackRules.room[$1]) })]
        standUp()
    }

    /// A trap in front of them, up or with a hare in it. It is only there to be looked at as well, and stays as it is also where a hare would go in overnight.
    private func snare(_ isShut: Bool, _ stage: Stage) {
        let here = SIMD2(stage["x"] ?? player.worldX, stage["z"] ?? player.worldZ), way = stage["heading"] ?? player.facing, spot = here + SIMD2(sin(way), cos(way)) * (stage["away"] ?? 1.5)
        let place = Trap.Place(x: spot.x, z: spot.y, yaw: way + .pi + (stage["slant"] ?? 0))
        guard traps.map(\.place) != [place] || traps.map(\.isShut) != [isShut] else { return }
        traps = [Trap(id: UUID(), place: place, since: Date(), isShut: isShut)]
        standUp()
    }

    /// A shelter in front of them that so many logs are in already, and one more beside them if it is for them. They are from the trees
    /// that are the farthest from there.
    private func raise(_ many: Int, _ stage: Stage) {
        guard let woodcutting else { return }
        let here = SIMD2(stage["x"] ?? player.worldX, stage["z"] ?? player.worldZ), way = stage["facing"] ?? stage["heading"] ?? 0, ahead = SIMD2(sin(way), cos(way))
        let spot = here + ahead * (stage["away"] ?? 2.6), beside = here + SIMD2(ahead.y, -ahead.x) * 0.75
        func away(_ tree: Tree) -> Double { simd_distance(SIMD2(tree.thing.x, tree.thing.z), here) }
        let trees = woodcutting.trees.sorted { away($0) > away($1) }.prefix(many / 2 + 1), names = trees.flatMap { tree in [0, 1].map { LogName(tree: tree.name, n: $0) } }
        let felled = trees.map { tree in
            FelledTree(tree: tree.name, mark: SIMD2(tree.thing.x, tree.thing.z), way: 0, logs: [0, 1].map { stage["log"] == 1 && names[many] == LogName(tree: tree.name, n: $0) ? FelledTree.Log(x: beside.x, z: beside.y, yaw: way) : nil })
        }
        let built = BuiltShelter(id: UUID(), place: Shelter.Place(x: spot.x, z: spot.y, yaw: way + .pi + (stage["slant"] ?? 0)), logs: names.prefix(many).enumerated().map { BuiltShelter.Log(name: $1, isThinUp: $0 % 3 != 1) })
        woodcutting.lay(felled, many > 0 ? [built] : [], near: here, among: &obstacles)
    }
    private var posed = 0
    #endif

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        picture.lock()
        defer { picture.unlock() }
        var inbox = self.inbox.withLock { waiting -> Inbox in
            let taken = waiting
            waiting.asked.removeAll()
            return taken
        }
        if let person = waiting.withLockUnchecked({ next in defer { next = nil }; return next }) { dress(as: person) }
        #if DEBUG
        pose(&inbox)
        #endif

        // First frame has no previous timestamp; a dt of `time` itself would
        // teleport the player across the island on frame one.
        if lastFrame == 0 { began = time }
        let elapsed = lastFrame == 0 ? 0 : time - lastFrame
        let dt = min(elapsed, Self.maxFrameSeconds)
        lastFrame = time

        // Whatever the cap threw away was time nobody was playing — the app was
        // backgrounded, or the game was paused. The needs already refuse to
        // charge for it, because they are stepped by `dt`; the DAY has to refuse
        // too, or F3's promise holds for hunger and thirst and quietly fails for
        // nightfall. Without this, a twelve-minute phone call in the middle of a
        // twenty-minute day is a night you did not live through.
        //
        // Measured on the clock the day runs on. SceneKit's stands still while
        // the phone is asleep, and would call an hour in a pocket no time at all.
        let now = wallClock(), passed = lastSeen.map { now.timeIntervalSince($0) } ?? 0
        if passed > Self.maxFrameSeconds || passed < 0 { clock = clock.advancingStart(by: passed - dt) }
        (lastSeen, isBack) = (now, passed > Self.pocket)
        catchUp(now)

        // Before anything else this frame. Both move the player and replace the
        // clock, and every line below wants to run against where they actually
        // are and what time it actually is.
        if inbox.asked.contains(.wake) { wake(now: now, heading: inbox.heading + vantage.turned) }
        direct(&inbox, dt, now)
        let spent = cinema.isPlaying ? sleep(inbox, dt, now) : dt

        let isPlaying = cinema.isPlaying && !driver.state.isDead
        // Whoever lets go of their spear and pushes the stick in one and the same picture throws it first.
        let stick = isPlaying && !inbox.asked.contains(.letGo) ? inbox.input : .zero
        player.step(input: spearing.feet(stick, of: player), heading: look.heading, dt: dt, spent: spent, terrain: terrain, obstacles: solid)
        frame(inbox, dt)

        let wasDown = isDown
        if cinema.isPlaying { survive(inbox, spent, now) }
        cut(dt, now)
        uncover()
        // They are told where they will wake up. A log that they have let go of may have made a shelter of it only now.
        if isDown, !wasDown { findHome() }
        dig(dt, now)
        mound()
        attend(inbox)
        carve(dt, now)
        throwIt()
        land(now)
        carry()
        if isPlaying { lookIn() }

        // After what was asked for, so that whatever has been picked waits for their hands from
        // this very frame on, and is not gone for one.
        let seen = seen
        raise(seen)
        forageNodes.reconcile(pickedAt: driver.pickedAt, under: seen.map(\.fire), besides: cleared, now: now, unreached: Set(unreached.compactMap(\.thing)))
        tend(now)
        shelves.show(racks, with: player.errands, grips: player.person?.hands?.grips ?? [], dt)
        pull(dt)

        var hour = cinema.hour ?? clock.timeOfDay(at: now)
        #if DEBUG
        hour = Stage.current?["hour"] ?? hour
        #endif
        // With the picture standing still for whoever wants that, the stars go by, and the clouds do not race.
        weather += inbox.isStill ? dt : max(dt * cinema.haste, spent)
        light(hour, seen, seconds: time - began, dt: dt, spent: spent)
        live(hour, inbox, dt)
        // After the animals, so that one comes down in the very picture in which there is something in it.
        cages.show(traps, with: player.errands, grips: player.person?.hands?.grips ?? [], dt)
        sound(hour, seen)
        let offer = isPlaying ? offer : .nothing, isHolding = inbox.held != nil && inbox.held == offer.hold
        marks.show(offer, at: buildSpot, fires: fires, tree: tree?.thing, log: log.map { (at: $0.nearest(to: SIMD2(player.worldX, player.worldZ)), thick: $0.thick) }, dropped: isPlaying ? dropped.map { SIMD2($0.x, $0.z) } : nil,
                   prey: prey, whole: whole?.spot, bed: offer.tap == .plant ? bed.map(CropRules.spot) : nil, spear: lostSpear, isHolding: isHolding,
                   rack: (offer.hold == .buildRack ? stall : rack?.place).map { SIMD2($0.x, $0.z) }, trap: (offer.tap == .buildTrap ? den : trap?.place).map { SIMD2($0.x, $0.z) }, water: offer.tap == .fish ? water : nil, level: isPlaying && inbox.held == .level ? SIMD2(player.worldX, player.worldZ) : nil,
                   eye: camera.simdWorldPosition, seconds: time, dt: dt, ground: terrain.surface)
        if let woodcutting {
            let outlines = isPlaying ? woodcutting.outlines(offer, for: player, isHolding: isHolding, at: site) : []
            woodcutting.nodes.outlines.show(outlines, light: atmosphere.state.onTheGround, dt)
        }
        if let mouth = player.person?.mouth {
            let ahead = SIMD3(Float(sin(player.facing)), 0, Float(cos(player.facing)))
            breath.breathe(from: mouth, ahead: ahead, bite: Breath.bite(at: hour), chill: NeedSignalRules.intensity(needs.warmth),
                           isHard: simd_length(player.velocity) > LocomotionRules.walkSpeed * 0.75, sky: atmosphere.state, dt: dt)
        }

        framesDrawn += 1
        governor.expect(1 / Double(inbox.framesPerSecond))
        if framesDrawn > 60 { governor.note(frame: elapsed) }
        seeToTheSpade(dt)
        tell(IslandReport(needs: IslandReport.rounded(needs),
                          offer: offer,
                          carried: carried, tools: tools, noRoomFor: isPlaying && isStanding && !player.isHauling && night == nil ? driver.noRoomFor ?? (hasNoRoomForMeat ? .meat : !hasRoomForAFish && water != nil ? .fish : nil) : nil, isFireLow: isPlaying && isFireLow,
                          hasDropped: dropped != nil, strokes: strokes, digs: digs, falls: falls, thuds: thuds,
                          spade: isPlaying ? spade.offer : .nothing, notLevelled: isPlaying ? spade.notLevelled : nil, shelf: isPlaying ? shelf : [:], gift: gift, aim: isPlaying ? aim : .none, hits: hits,
                          line: line,
                          awake: awake(offer, hour), isAsleep: night?.isAsleep ?? false, wokenBy: night?.wokenBy, isDim: dark > 0,
                          isHomeAShelter: { if case .shelter = home { true } else { false } }(),
                          hour: (hour * 400).rounded(.down) / 400,
                          day: cinema.isPlaying ? clock.day(at: now) : 0,
                          isPlaying: cinema.isPlaying, isDrawn: framesDrawn > Self.framesUnseen,
                          sharpness: governor.sharpness, edition: edition))
    }

    /// Tells everything that is drawn what time it is and where it is seen from.
    private func light(_ hour: Double, _ seen: [Hearth], seconds: Double, dt: Double, spent: Double) {
        let eye = camera.simdWorldPosition, feet = player.simdWorldPosition
        atmosphere.apply(timeOfDay: hour, seconds: seconds, clouds: weather, camera: camera)
        props?.apply(eye: eye, player: feet, seconds: seconds, sky: atmosphere.state)
        placementNodes.burn(seen, work: underway, seconds: seconds, dt: dt, spent: spent, eye: eye, sky: atmosphere.state)
        let floors = woodcutting?.nodes.shelters.floors ?? []
        greenery?.apply(eye: eye, player: feet, fires: seen.map(\.fire), bare: placementNodes.bare, built: built, floors: floors, dt: dt)
        atmosphere.lay(floors, seenFrom: eye)
        forageNodes.shade(around: SIMD2(player.worldX, player.worldZ))
        atmosphere.light(by: Firelight(fires: placementNodes.lights, seenFrom: eye, body: SIMD4(feet, player.person?.tall ?? 0), facing: player.facing))
        if let lens = camera.camera { IslandLook.see(cinema.isPlaying ? NeedSignalRules.sight(needs) : .init(), dark: dark, through: lens) }
    }

    /// How little of it all there is to be seen, 0 to 1.
    private var dark: Double { max(night?.dark ?? 0, blink?.dark ?? 0) }

    /// Something comes down in the sea there, or out of it.
    private func splash(at place: SIMD2<Double>, hard: Double) { splashes.rise(from: place, hard: hard, sea: sea(at: place).high) }

    /// How high the sea stands there in this picture, and how deep it is.
    func sea(at place: SIMD2<Double>) -> (high: Double, deep: Double) {
        let level = terrain.definition.seaLevel, ground = terrain.height(atX: place.x, z: place.y), high = level + Swell.height(at: place, over: level - ground, clock: Double(atmosphere.clock))
        return (high, max(high - ground, 0))
    }

    /// The animals' share of a frame. Nobody sees any of them asleep, and that night goes by in a few seconds: they are somewhere else when it is
    /// over.
    private func live(_ hour: Double, _ inbox: Inbox, _ dt: Double) {
        guard framesDrawn >= Self.framesUnseen else { return }
        let isAsleep = night?.isAsleep ?? false, isThere = cinema.isPlaying && !driver.state.isDead
        let now = lastSeen ?? wallClock()
        if let evening, !isAsleep {
            // Whoever gets up in the middle of the night has not had one.
            let isMorning = clock.day(at: now) > evening
            if isMorning { fillTheTraps(now) }
            settleAnimals(now, isMorning: isMorning)
        }
        evening = isAsleep ? night?.day : nil
        if !isAsleep {
            let somebody = isThere && !isBack ? Wildlife.Somebody(place: SIMD2(player.worldX, player.worldZ), speed: player.pace) : nil
            if somebody == nil { cages.isUnseen = true }
            bringDown(near: somebody?.place)
            for id in fauna.step(dt, hour: hour, near: somebody, among: obstacles, camps: camps, traps: traps, late: Set(late.map(\.id)), now: now) {
                // **Since when it was time for that,** and not since somebody has seen it: the other phone comes to the same by itself. If the other one has emptied it while this one was
                // on its way, it is not time for it again yet.
                if let trap = traps.first(where: { $0.id == id }) { shut(trap, since: min(TrapRules.due(trap), now)) }
            }
        }
        let struck = hunt(dt)
        angle(dt, inbox, now)
        if !isAsleep { for each in fauna.splashes { splash(at: each.at, hard: each.hard) } }
        splashes.step(dt)
        atmosphere.spread(splashes.ripples)
        fauna.show(seconds: dt, eye: camera.simdWorldPosition, held: player.held, isSeen: !isAsleep, sea: sea)
        struck.flatMap { fauna.nodes?.body(of: $0) }.map(spearing.stay)
        spearing.thrown.follow()
        // One that was on the run when it was hit goes on for a bit, and the spear with it.
        if spearing.prey != nil, case .lies(let spot)? = driver.belongings.thrown {
            let point = SIMD2(spearing.thrown.point.x, spearing.thrown.point.z)
            if simd_distance(point, spot) > 0.1 { driver.spearCameDown(at: point) }
        }
    }
    /// Those that have come down on the other phone, as they are there, and that are still up here. **Whoever is looking sees a hare go in there first.**
    private var late: [Trap] = []
    /// Nobody is looking any more, or there is no hare that would go in there. So they are down here as well.
    private func bringDown(near somebody: SIMD2<Double>?) {
        late.removeAll { trap in
            guard let i = traps.firstIndex(where: { $0.id == trap.id && !$0.isShut }) else { return true }
            guard !TrapRules.isWild(trap, on: meadow) || !fauna.hares.isToBeSeen(goingInto: trap, by: somebody) else { return false }
            traps[i] = trap
            return true
        }
    }
    /// The day on which they lay down, as long as they are asleep.
    private var evening: Int?
    /// Whether this is the first picture after so many seconds without any. What the animals have been about in the meantime nobody has seen, wherever they stand.
    private var isBack = false
    private static let pocket = 20.0

    /// Tells whoever makes the sound what there is to hear now, and what has just
    /// been done to hear.
    private func sound(_ hour: Double, _ seen: [Hearth]) {
        guard let heard else { return }
        let place = SIMD2(player.worldX, player.worldZ), body = player.heard, heading = night.flatMap { $0.isAsleep ? $0.view.heading : nil } ?? look.heading
        for _ in 0..<body.feet { heard.by.play(.step(heard.from.underfoot(at: place), hurry: body.hurry)) }
        for noise in Set(player.noises) { heard.by.play(noise) }
        for noise in fauna.noises + spearing.noises + cages.noises + hooking.noises { heard.by.play(noise.what, from: heard.from.source(noise.at, at: place, looking: heading)) }
        heard.by.hear(heard.from.ear(at: place, looking: heading, hour: hour, hearths: seen,
                                     swimming: cinema.isPlaying ? NeedSignalRules.sight(needs).swimming : 0))
    }

    /// The rules' share of a frame.
    /// - Parameter dt: how many seconds of the island have gone by since the last one.
    private func survive(_ inbox: Inbox, _ dt: Double, _ now: Date) {
        let height = terrain.height(atX: player.worldX, z: player.worldZ)
        // What they are still planting nobody has out again.
        driver.planted = crops.filter { crop in !player.errands.contains { $0.plants == crop.cell } }.map { $0.point(at: now) }
        driver.step(playerX: player.worldX, playerZ: player.worldZ, playerHeight: height,
                    dt: dt, isNight: clock.isNight(at: now), now: now, isAsleep: player.isAsleep)
        // Shows on the next frame, on a body that takes seconds to change.
        player.person?.isWeary = NeedSignalRules.isFailing(needs)
        player.person?.chill = NeedSignalRules.intensity(needs.warmth)

        // After `driver.step`, so the rules see where the player stands THIS
        // frame, and before the nodes and the report, so what is done on this
        // frame is seen and offered on this frame rather than one late. Warmth
        // follows from the next `step`.
        if driver.state.isDead, !isDown {
            isDown = true
            // With all that is theirs on their back, whatever their hands were at.
            player.person?.harness?.show(carried, tools: atHand)
            driver.goDown(atX: player.worldX, z: player.worldZ)
            loseLog(now)
            player.fall()
            (night, blink) = (nil, nil)
        }
        // What was tapped just before that comes too late: a mouthful of water would have them back.
        guard !driver.state.isDead else { return }
        // Whoever is asleep can be asked for one thing.
        if let night, night.isAsleep {
            if inbox.asked.contains(.getUp) { self.night?.wake() }
            return
        }
        for request in inbox.asked where request.isWithALog == player.isHauling {
            switch request {
            case .take(let point): take(point, now: now)
            case .plant: plant(now: now)
            case .takeBack: takeBack()
            case .takeSpear: takeSpear()
            case .takeMeat(let deer): takeMeat(deer)
            case .takeWhole(let whole): takeWhole(whole)
            case .aim: aim(stick: inbox.input)
            case .letGo: player.letGo()
            case .lower: player.lower()
            case .feed(let fire): feed(fire, now: now)
            case .roast(let fire, let food): roast(food, on: fire, now: now)
            case .build: build(now: now)
            case .putOut(let fire): putOut(fire, now: now)
            case .make(let tool): make(tool, now: now)
            case .dig: dig(hole)
            case .level: dig(try? level.get())
            case .fish: fish(inbox)
            case .strike: hooking.strike(player, fauna)
            case .cutDown(let tree): cutDown(tree)
            case .stop: player.stop()
            case .lift(let log): lift(log)
            case .putDown: putDown()
            case .burn(let fire): burn(fire)
            case .buildShelter: buildShelter()
            case .placeLog(let shelter): placeLog(shelter)
            case .takeLog(let shelter): takeLog(shelter)
            case .sleep(let shelter): sleep(in: shelter, now: now)
            case .buildRack: buildRack(now: now)
            case .putIn(let rack): putIn(rack, now: now)
            case .takeOut(let rack, let supply, let isAll): takeOut(supply, of: rack, isAll: isAll, now: now)
            case .takeDown(let rack): takeDown(rack, now: now)
            case .buildTrap: buildTrap(now: now)
            case .takeFromTrap(let trap): takeFromTrap(trap)
            case .takeTrapDown(let trap): takeTrapDown(trap, now: now)
            case .getUp, .wake: break
            }
        }
    }

    /// What is left of each need — or what a script says is.
    private var needs: SurvivalState {
        #if DEBUG
        if let stage = Stage.current {
            let left = driver.state
            return SurvivalState(warmth: stage["warmth"] ?? left.warmth, water: stage["water"] ?? left.water, food: stage["food"] ?? left.food)
        }
        #endif
        return driver.state
    }

    /// Out on the main thread, and only when there is news. `async` because this
    /// callback cannot afford to wait for the main run loop: the next frame is
    /// due in 1/30 s regardless.
    private func tell(_ news: IslandReport) {
        guard news != reported else { return }
        reported = news
        DispatchQueue.main.async { [report] in MainActor.assumeIsolated { report(news) } }
    }
}
