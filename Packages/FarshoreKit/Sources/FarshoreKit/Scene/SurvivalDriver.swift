import Foundation

/// Where the survival rules meet the world.
///
/// `Rules/` is pure by construction: `SurvivalRules.step` never reads a wall
/// clock, `ProximityRules` never touches SceneKit, `ForageField.isAvailable`
/// is a function of a timestamp, not a stored counter. None of that is
/// tested by being wired up correctly — only by being correct in isolation.
/// This class is the seam where "correct in isolation" becomes "correct for
/// the player standing at this exact spot, right now": it is the one place
/// that has a real player position, a real clock, and the pure rules all at
/// once, and it is the one place in Tasks 1-5 with tests written against a
/// live instance rather than a bag of static functions. That is deliberate
/// — `CampfireNode` and `ForageNodes` next door render facts the rules
/// already pin and have no tests of their own for exactly that reason; this
/// file is where the wiring itself is the risk.
public final class SurvivalDriver {
    /// The fires there are, **as the world store last reported them**, in its order, and how
    /// much is left in each. Which fires there are is a copy of what is live, never the
    /// authority on it: `WorldStore` is the only thing that knows what "live" means (a put-out
    /// fire is tombstoned, not deleted), so the driver neither filters nor orders what it is
    /// handed. What is left in them is nobody else's business, and is written down nowhere.
    public private(set) var hearths: [Hearth]
    private let seaLevel: Double

    /// The full set the island can offer, fixed for the session. Nothing
    /// adds or removes a forage point while the island is being
    /// played — they are derived once from the island's own files (F2)
    /// and handed in at construction.
    private let points: [ForagePoint]

    public private(set) var state: SurvivalState = .rested

    /// What they have, on their back or where they left it.
    public private(set) var belongings: Belongings

    /// The single nearest reachable point right now that there is something to be had from,
    /// or `nil`. Written only
    /// by `step` — never by `take` — so there is exactly one moment per
    /// frame that decides what "currently offered" means, and it always
    /// reflects an actual position sample rather than something inferred
    /// from stale data.
    public private(set) var offer: ForagePoint?
    /// What they are standing at and cannot carry any more of.
    public private(set) var noRoomFor: Supply?

    /// What somebody has planted, as it is now: see `Crop`. All of it each time, as with the fires.
    var planted: [ForagePoint] = []
    /// The nearest of those in reach that is not ripe. It is not what they came for, and whoever wants it out all the same has to mean it.
    private(set) var young: ForagePoint?

    /// When each point was last taken, keyed by `ForagePoint.id`. A spring
    /// never gets an entry — see the comment in `take` — so a non-nil entry
    /// here always means "it was taken, and there may be nothing there yet."
    public private(set) var pickedAt: [Int: Date] = [:]

    /// What has something lying on it, by `ForagePoint.id`. It is still there, but there is no getting at it.
    var covered: Set<Int> = []

    /// - Parameter owned: everything that has been gathered and not used, by the store. All of
    ///   it is on their back when a session begins.
    /// - Parameter tools: by the store as well.
    public init(fires: [FirePosition], points: [ForagePoint], seaLevel: Double, owned: Stock = .none, tools: Set<Tool> = []) {
        hearths = fires.map { Hearth($0, left: FireRules.full) }
        self.points = points
        self.seaLevel = seaLevel
        belongings = Belongings(owned: owned, tools: tools)
    }

    /// Replaces the fires warmth is measured against — the whole set, not a
    /// delta. This is what makes warmth follow placement: a fire built
    /// mid-session warms you on the very next `step`, and one put out stops
    /// doing so on the very next `step`. **Replaces, never adds**: a set that
    /// only accumulated would keep every fire the player ever lit burning in
    /// the rules long after its placement was tombstoned.
    ///
    /// Those it knows keep what is left in them. One it has not seen before has just been
    /// built, and has in it what it was built of.
    ///
    /// Like everything else on this class it is **not thread-safe**. Call it
    /// from wherever `step` is called, so that one thread owns every mutation
    /// of the driver (see `IslandEngine.Inbox`).
    public func setFires(_ fires: [FirePosition]) {
        hearths = fires.map { fire in hearths.first { $0.fire.id == fire.id } ?? Hearth(fire, left: FireRules.laid) }
    }

    /// Called once per rendered frame. Asks `ProximityRules` the two
    /// questions the render loop is the only place able to answer (where is
    /// the player, how high are they), steps the pure survival maths with
    /// the answers, lets the fires burn down by as much, then recomputes `offer` from
    /// whatever is reachable, there at `now`, and not too much to carry.
    public func step(playerX: Double, playerZ: Double, playerHeight: Double,
                     dt: Double, isNight: Bool, now: Date, isAsleep: Bool = false) {
        let nearFire = ProximityRules.isNearAnyFire(playerX: playerX, playerZ: playerZ,
                                                    fires: hearths.filter { !$0.isOut }.map(\.fire))
        let inSea = ProximityRules.isInSea(playerHeight: playerHeight, seaLevel: seaLevel)
        state = SurvivalRules.step(state, dt: dt, isNight: isNight, nearFire: nearFire, inSea: inSea, isAsleep: isAsleep)

        for i in hearths.indices { hearths[i].left = max(hearths[i].left - dt, 0) }

        let place = (x: playerX, z: playerZ), fires = hearths.map(\.fire)
        func isThere(_ point: ForagePoint) -> Bool { !covered.contains(point.id) && ForageField.isThere(point, pickedAt: pickedAt[point.id], under: fires, now: now) }
        func isReady(_ point: ForagePoint) -> Bool { point.kind != .crop(isRipe: false) }
        let points = points + planted
        offer = ProximityRules.reachable(from: place, among: points) { isReady($0) && isThere($0) && hasRoom(for: $0) }
        young = ProximityRules.reachable(from: place, among: planted) { !isReady($0) && isThere($0) && hasRoom(for: $0) }
        noRoomFor = ProximityRules.reachable(from: place, among: points) { isReady($0) && isThere($0) && !hasRoom(for: $0) }?.supply
    }

    private func hasRoom(for point: ForagePoint) -> Bool {
        PackRules.hasRoom(for: point.stock, beside: belongings.carried)
    }

    /// Attempts to pick up `point`. Returns `false`, and changes nothing at
    /// all — not `state`, not `pickedAt` — for anything unavailable or out
    /// of reach.
    ///
    /// **A refusal is a legitimate outcome here, not an error.** The caller
    /// (`ActionButton`, by way of the engine) must not treat a tap as having
    /// worked just because it drew a button — this project already paid for
    /// that mistake once on game #1, where a silent no-op that looked
    /// exactly like success cost days. Moonshot M45's rule is the same one
    /// applied here: the store re-checks at the point of truth, the caller
    /// is never the authority.
    ///
    /// Reach is checked against `offer` rather than a fresh position sample,
    /// because `take` is not given a player position by design — "in reach"
    /// is answered exactly once per frame, in `step`, and this spends that
    /// answer rather than asking the question again with no position to ask
    /// it about. That also means two `take` calls between one `step` cannot
    /// both succeed: the first marks the point picked, and the availability
    /// check below — re-derived from the driver's own record, not from
    /// whatever the caller still believes — catches the second.
    ///
    /// - Parameter keep: writes down what has been picked up, and says whether it could. What
    ///   could not be written down is still lying there.
    @discardableResult
    public func take(_ point: ForagePoint, now: Date, keep: (Stock) -> Bool = { _ in true }) -> Bool {
        guard offer?.id == point.id || young?.id == point.id else { return false }

        // The driver's own record of the point, not the caller's copy —
        // same "do not trust what was handed in" reasoning as the reach
        // check above, aimed at what there is to be had from it instead of
        // its position.
        guard let known = (points + planted).first(where: { $0.id == point.id }) else { return false }
        guard ForageField.isAvailable(known.kind, pickedAt: pickedAt[known.id], now: now) else { return false }

        switch known.gain {
        case .relief(let need, let much):
            state = SurvivalRules.satisfy(state, need, by: much)
        case .supply:
            guard hasRoom(for: known), keep(known.stock) else { return false }
            gain(known.stock)
        }

        // A spring is not consumed — `ForageField.isAvailable` returns true
        // for one regardless of `pickedAt` — so recording a pick time for it
        // would be a timestamp nothing ever reads, and worse, a future
        // reader could reasonably take a non-nil `pickedAt` entry to mean
        // "this was exhausted," which is exactly backwards for a spring.
        switch known.kind {
        case .spring: break
        // Nothing comes up there again by itself.
        case .crop: planted.removeAll { $0.id == known.id }
        case .berries, .vine, .loose: pickedAt[known.id] = now
        }
        return true
    }

    /// One of those goes into the ground. `false`, and nothing at all has changed, if they have none, or if it could not be written down: `keep` does that.
    func plant(keep: () -> Bool = { true }) -> Bool {
        guard belongings.carried.covers(CropRules.price), keep() else { return false }
        use(CropRules.price)
        return true
    }

    /// A stick on that fire. `false`, and nothing at all has changed, if they have none, if it
    /// will hold no more, or if it could not be written down: `spend` does that.
    @discardableResult
    public func feed(_ fire: UUID, spend: (Stock) -> Bool = { _ in true }) -> Bool {
        guard let i = hearths.firstIndex(where: { $0.fire.id == fire }), FireRules.hasRoom(hearths[i].left),
              belongings.carried.covers(FireRules.helping), spend(FireRules.helping) else { return false }
        use(FireRules.helping)
        hearths[i].left += FireRules.secondsPerStick
        return true
    }

    /// The meat of a deer goes into their sack, or of something that has less, as much of it as there is room for. `false`, and nothing at
    /// all has changed, if that is none, or if it could not be written down: `keep` does that.
    @discardableResult
    public func takeMeat(_ pieces: Int = MeatRules.pieces, keep: (Stock) -> Bool = { _ in true }) -> Bool {
        let much = Stock(meat: min(pieces, PackRules.most - belongings.carried.meat))
        guard much.meat > 0, keep(much) else { return false }
        gain(much)
        return true
    }

    /// One of those goes into their sack. `false`, and nothing at all has changed, if there is no room for it, or if it could not be written down: `keep` does that.
    @discardableResult
    public func take(one supply: Supply, keep: (Stock) -> Bool = { _ in true }) -> Bool {
        guard PackRules.hasRoom(for: supply, beside: belongings.carried), keep(.one(supply)) else { return false }
        gain(.one(supply))
        return true
    }

    /// They roast one of those on that fire, and eat it. `false`, and nothing at all has changed, if it is no food, if they have none, if they are not hungry,
    /// if it does not burn, or if it could not be written down that there is one less: `spend` does that.
    @discardableResult
    public func roast(_ food: Supply, on fire: UUID, spend: (Stock) -> Bool = { _ in true }) -> Bool {
        guard RoastRules.foods.contains(food), let hearth = hearths.first(where: { $0.fire.id == fire }), !hearth.isOut, RoastRules.isHungry(state),
              belongings.carried[food] > 0, spend(.one(food)) else { return false }
        use(.one(food))
        state = SurvivalRules.satisfy(state, .food, by: RoastRules.fills(food))
        return true
    }

    /// A log on that fire. `false`, and nothing at all has changed, if not all of it goes on, or if it could
    /// not be written down that there is one less: `keep` does that.
    @discardableResult
    public func burnLog(on fire: UUID, keep: () -> Bool = { true }) -> Bool {
        guard let i = hearths.firstIndex(where: { $0.fire.id == fire }), LogRules.hasRoom(hearths[i].left), keep() else { return false }
        hearths[i].left += LogRules.seconds
        return true
    }

    /// They make themselves one of those. `false`, and nothing at all has changed, if they have one, if
    /// they have too little for it, or if it could not be written down: `spend` does that.
    ///
    /// Another spear can be made as soon as theirs has come down somewhere. It is instead of that one.
    @discardableResult
    public func make(_ tool: Tool, spend: (Stock) -> Bool = { _ in true }) -> Bool {
        var isAnother = false
        if tool == .spear, case .lies? = belongings.thrown { isAnother = true }
        guard isAnother || !belongings.tools.contains(tool), belongings.carried.covers(tool.price), spend(tool.price) else { return false }
        use(tool.price)
        belongings.tools.insert(tool)
        if isAnother { belongings.thrown = nil }
        return true
    }

    /// Their spear is in the air. `false` if they have none on them.
    public func throwSpear() -> Bool {
        guard belongings.atHand.contains(.spear) else { return false }
        belongings.thrown = .flies
        return true
    }

    #if DEBUG
    /// They have one, for a picture, or have had nothing to eat for a while.
    func own(_ tool: Tool) { belongings.tools.insert(tool) }
    func starve() { state.food = min(state.food, 0.4) }
    #endif

    /// And this is where it is to be found.
    public func spearCameDown(at spot: SIMD2<Double>) { belongings.thrown = .lies(spot) }

    /// It is on its way down once more, and nobody gets it before it is there.
    public func spearComesOff() { if belongings.thrown != nil { belongings.thrown = .flies } }

    /// It is on their back again.
    public func takeSpear() { belongings.thrown = nil }

    /// That much of what they had is gone, or has come to them. Whoever says so has written it
    /// down already.
    public func use(_ stock: Stock) { belongings.owned = belongings.owned - stock }
    public func gain(_ stock: Stock) { belongings.owned = belongings.owned + stock }

    /// So much more time has gone by on the island than on anybody's clock: somebody has slept. What was picked has grown for as long.
    public func skip(_ seconds: Double) { pickedAt = pickedAt.mapValues { $0.addingTimeInterval(-seconds) } }

    /// What can be used again of something that cost that much: the stones, as many as they
    /// have room for. The wood has burnt.
    public func comesBack(of price: Stock) -> Stock {
        Stock(stone: min(price.stone, max(PackRules.most - belongings.carried.stone, 0)))
    }

    /// They have gone out, there. What they had stays with them, and they will be somewhere else.
    public func goDown(atX x: Double, z: Double) { belongings.drop(atX: x, z: z) }

    /// All of it is on their back again.
    public func takeBack() { belongings.takeBack() }

    /// Brings a dead player back to `.rested` — the F3 rule that a blackout
    /// returns you to dawn, reused here for whatever kills you before dawn
    /// actually arrives. And every fire burns as it does on any other morning.
    ///
    /// **Deliberately does not touch `pickedAt`, `offer` or what they left behind.** Restocking the
    /// island on death would turn starving to death into a way to farm a
    /// stripped patch back to full, which is exactly backwards for a
    /// mechanic whose entire point is that death costs you something. The
    /// next `step` call recomputes `offer` from the still-unchanged
    /// `pickedAt` on its own; there is nothing for `revive` to do there.
    public func revive() {
        state = .rested
        rekindle()
    }

    /// Every fire as it burns on any morning.
    public func rekindle() {
        for i in hearths.indices { hearths[i].left = FireRules.full }
    }
}
