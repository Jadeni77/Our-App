import Foundation
import Testing
@testable import FarshoreKit

/// The seam between the pure rules and the world: a real player position, a
/// real clock, and `SurvivalState`/`ProximityRules`/`ForageField` all in one
/// place. Everything those three answer in isolation is already pinned by
/// their own test files; what is only pinned here is whether the driver asks
/// them the right questions and honours what they say back — in particular
/// that `take` can genuinely say no, and that no does not mean "did it
/// anyway."
struct SurvivalDriverTests {
    private let farAway = (x: 5_000.0, z: 5_000.0)

    /// A second fire genuinely extends where you can survive — the entire
    /// reason placing one is worth doing.
    @Test func aSecondFireWarmsYouWhereTheFirstCannot() {
        let home = FirePosition(id: UUID(), x: 0, z: 0)
        let outpost = FirePosition(id: UUID(), x: 400, z: 0)
        let driver = SurvivalDriver(fires: [home, outpost], points: [], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 10_000,
                    isNight: true, now: now)
        let atTheOutpost = driver.state.warmth

        let without = SurvivalDriver(fires: [home], points: [], seaLevel: 0)
        without.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 10_000,
                     isNight: true, now: now)

        #expect(atTheOutpost > without.state.warmth)
    }

    /// **`setFires` is the whole of "warmth follows placement".** A fire built
    /// mid-session has to warm you on the very next `step`, not on the next
    /// launch — otherwise a player builds a camp, stands in it, and freezes
    /// beside a fire the rules have never heard of. Cooled off first, at the
    /// site, so there is room to warm back up and the assertion is not
    /// testing a value already pinned at 1.
    @Test func aFireBuiltMidSessionWarmsYouOnTheNextStep() {
        let home = FirePosition(id: UUID(), x: 0, z: 0)
        let outpost = FirePosition(id: UUID(), x: 400, z: 0)
        let driver = SurvivalDriver(fires: [home], points: [], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 600,
                    isNight: true, now: now)
        let cooled = driver.state.warmth
        #expect(cooled < 1)

        driver.setFires([home, outpost])
        driver.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 30,
                    isNight: true, now: now)
        #expect(driver.state.warmth > cooled)
    }

    /// The other half, and the one an accumulating `setFires` would fail: it
    /// REPLACES what the driver holds. A fire put out has to stop warming you
    /// on the very next `step`; a driver that only ever added to its set
    /// would keep every fire the player ever lit burning in the rules long
    /// after its placement was tombstoned.
    ///
    /// The outpost is proven to be warming BEFORE it is removed. Without
    /// that, "warmth fell after the removal" is equally true of a driver that
    /// never heard of the outpost at all, and the test could not fail.
    @Test func aFirePutOutStopsWarmingYouOnTheNextStep() {
        let home = FirePosition(id: UUID(), x: 0, z: 0)
        let outpost = FirePosition(id: UUID(), x: 400, z: 0)
        let driver = SurvivalDriver(fires: [home, outpost], points: [], seaLevel: 0)
        let now = Date()

        driver.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 10,
                    dt: 600, isNight: true, now: now)
        let cooled = driver.state.warmth
        driver.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 30,
                    isNight: true, now: now)
        let whileLit = driver.state.warmth
        #expect(whileLit > cooled)

        driver.setFires([home])
        driver.step(playerX: 400, playerZ: 0, playerHeight: 10, dt: 30,
                    isNight: true, now: now)
        #expect(driver.state.warmth < whileLit)
    }

    @Test func steppingDrainsAllThreeNeeds() {
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [], seaLevel: 0)
        driver.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 10,
                   dt: 60, isNight: false, now: Date())
        #expect(driver.state.water < 1)
        #expect(driver.state.food < 1)
        #expect(driver.state.warmth < 1)
    }

    /// `nearFire` has to actually reach `SurvivalRules.step` as `true` when
    /// the player is inside `ProximityRules.fireWarmthRadius` — this is the
    /// one fact `SurvivalRulesTests.theFireRestoresWarmth` cannot check on
    /// its own, since it calls `SurvivalRules.step` directly with `nearFire`
    /// already decided.
    @Test func standingAtTheFireWarmsYouBackUp() {
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [], seaLevel: 0)
        let now = Date()
        // Cool off first, well away from the fire, so there is room to warm
        // back up and the assertion below is not testing a value already
        // pinned at 1.
        driver.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 10,
                   dt: 600, isNight: false, now: now)
        let cooled = driver.state.warmth
        #expect(cooled < 1)

        driver.step(playerX: 0, playerZ: 0, playerHeight: 10, dt: 30, isNight: false, now: now)
        #expect(driver.state.warmth > cooled)
    }

    /// `inSea` has to reach `SurvivalRules.step` too, and specifically from
    /// `ProximityRules.isInSea` comparing the player's height to the
    /// driver's own `seaLevel` — not from `isNight`, which this test holds
    /// equal on both sides so a driver that ignored height entirely, or that
    /// mixed the two flags up, cannot pass by accident.
    @Test func enteringTheSeaDrainsWarmthFasterThanDryLand() {
        let onLand = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [], seaLevel: 3)
        onLand.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 10,
                   dt: 60, isNight: false, now: Date())

        let inSea = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [], seaLevel: 3)
        inSea.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 1,
                  dt: 60, isNight: false, now: Date())

        #expect(inSea.state.warmth < onLand.state.warmth)
    }

    @Test func theOfferAppearsInReachAndClearsWhenYouWalkAway() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.offer?.id == berries.id)

        driver.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: 10,
                   dt: 1, isNight: false, now: now)
        #expect(driver.offer == nil)
    }

    @Test func aPickedBushStopsBeingOffered() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.offer?.id == berries.id)
        #expect(driver.take(berries, now: now))

        // Still standing in the same spot — the bush itself has to be the
        // reason it is no longer offered, not distance.
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.offer == nil)
    }

    /// A bush that is not available must refuse, and refusing must be inert.
    /// Two `take` calls with no `step` in between, which is exactly what a fast
    /// double-tap on `ActionButton` would produce before the next frame runs.
    @Test func takingAnUnavailableBushFailsAndChangesNothing() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.take(berries, now: now))
        let stateAfterFirstTake = driver.state
        let pickedAtAfterFirstTake = driver.pickedAt

        #expect(driver.take(berries, now: now) == false)
        #expect(driver.state == stateAfterFirstTake)
        #expect(driver.pickedAt == pickedAtAfterFirstTake)
    }

    /// The other way `take` must refuse: nothing was ever offered, because
    /// the player was never in reach. Distinct from the test above — a
    /// driver that checked only `ForageField.isAvailable` and forgot the
    /// reach check would pass the unavailable-bush test above by refusing
    /// for the wrong reason, but would wrongly ACCEPT this one, since a
    /// never-picked bush is available by `ForageField`'s own rule.
    @Test func takingSomethingNeverOfferedFailsAndChangesNothing() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()
        let before = driver.state

        #expect(driver.take(berries, now: now) == false)
        #expect(driver.state == before)
        #expect(driver.pickedAt[berries.id] == nil)
    }

    @Test func takingBerriesRaisesFoodOnly() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        let before = driver.state

        #expect(driver.take(berries, now: now))
        #expect(driver.state.food > before.food)
        #expect(driver.state.water == before.water)
        #expect(driver.state.warmth == before.warmth)
    }

    /// A spring is never exhausted — `ForageField.isAvailable` says yes for
    /// one regardless of `pickedAt`, and `take` deliberately never records a
    /// pick time for one (see the comment in `take`). Proven here by taking
    /// the same spring twice in a row, with a `step` in between so the offer
    /// is genuinely recomputed rather than merely stale.
    @Test func takingASpringNeverExhaustsIt() {
        let spring = ForagePoint(id: 0, x: 10, z: 0, kind: .spring)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [spring], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.take(spring, now: now))
        #expect(driver.pickedAt[spring.id] == nil)

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.offer?.id == spring.id)
        #expect(driver.take(spring, now: now))
    }

    /// **Dying must not restock the island.** `revive` returns the state to
    /// `.rested` and nothing else — the picked bush stays picked, or
    /// starving to death becomes a way to farm a stripped patch back to
    /// full, which is exactly backwards for a mechanic whose entire point is
    /// that death costs you something.
    @Test func reviveResetsStateButLeavesPickedBushesPicked() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [berries], seaLevel: 0)
        let now = Date()

        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
        #expect(driver.take(berries, now: now))
        #expect(driver.pickedAt[berries.id] != nil)

        // Starve to death: far from the fire, in the sea, at night, for a
        // very long time.
        driver.step(playerX: farAway.x, playerZ: farAway.z, playerHeight: -100,
                   dt: 1_000_000, isNight: true, now: now)
        #expect(driver.state.isDead)

        driver.revive()
        #expect(driver.state == .rested)
        // Stated separately from `== .rested` rather than left to follow
        // from it: `isDead` is what the blackout is driven by, and a
        // revive that restored the values without clearing death would
        // leave the player looking at a black screen they can never tap
        // their way out of.
        #expect(driver.state.isDead == false)
        #expect(driver.pickedAt[berries.id] != nil)
    }

    /// While somebody sleeps more time goes by on the island than on anybody's clock, and what they picked grows for as long as that.
    @Test func whatWasPickedGrowsWhileSomebodySleeps() {
        let berries = ForagePoint(id: 0, x: 10, z: 0, kind: .berries), driver = SurvivalDriver(fires: [], points: [berries], seaLevel: 0), now = Date()
        func isThere() -> Bool {
            driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 1, isNight: false, now: now)
            return driver.offer == berries
        }
        #expect(isThere() && driver.take(berries, now: now) && !isThere())
        driver.skip(ForageField.regrowthSeconds - 20)
        #expect(!isThere())
        driver.skip(20)
        #expect(isThere())
    }

    /// Asleep in a shelter they lose half as much to a night.
    @Test func whoeverSleepsLosesHalfAsMuchToTheNight() {
        func lost(isAsleep: Bool) -> Double {
            let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0)
            driver.step(playerX: 0, playerZ: 0, playerHeight: 10, dt: 100, isNight: true, now: Date(), isAsleep: isAsleep)
            return 1 - driver.state.warmth
        }
        #expect(abs(lost(isAsleep: true) - lost(isAsleep: false) / 2) < 1e-9)
    }

    // MARK: - Fires that burn down

    private let night = SessionClock.dayLength * (1 - SessionClock.duskFraction)

    /// So many seconds beside or away from a fire, in frames as long as a frame can be.
    private func pass(_ seconds: Double, _ driver: SurvivalDriver, x: Double = 5_000, isNight: Bool = false, now: Date = Date()) {
        for _ in 0..<Int((seconds / 0.1).rounded()) { driver.step(playerX: x, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: isNight, now: now) }
    }

    /// All of them burn well when somebody sits down to play, however long they were away. And
    /// they go down with every second that is played, whoever is standing at them.
    @Test func everyFireBurnsDownWhileSomebodyPlays() {
        let two = [FirePosition(id: UUID(), x: 0, z: 0), FirePosition(id: UUID(), x: 400, z: 0)]
        let driver = SurvivalDriver(fires: two, points: [], seaLevel: 0)
        #expect(driver.hearths == two.map { Hearth($0, left: FireRules.full) })
        pass(100, driver, x: 400)
        #expect(driver.hearths.map(\.fire) == two)
        for hearth in driver.hearths { #expect(abs(hearth.left - (FireRules.full - 100)) < 0.01) }
    }

    /// **A fire that has gone out warms nobody**, and one with a minute left in it warms like
    /// any other.
    @Test func onlyAFireThatIsBurningWarms() {
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0)], points: [], seaLevel: 0)
        pass(FireRules.full - 60, driver)
        let cooled = driver.state.warmth
        #expect(cooled < 0.9)
        pass(20, driver, x: 1)
        let warmed = driver.state.warmth
        #expect(warmed > cooled)
        pass(60, driver, x: 1)
        #expect(driver.hearths.first.map { $0.isOut && $0.left == 0 } == true)
        let out = driver.state.warmth
        pass(20, driver, x: 1)
        #expect(driver.state.warmth < out)
    }

    /// One that has just been built has in it what it was built of. Those that were there keep
    /// what they have, whatever else is built or put out.
    @Test func aNewFireBeginsWithItsOwnWoodAndTheOthersKeepTheirs() {
        let home = FirePosition(id: UUID(), x: 0, z: 0), camp = FirePosition(id: UUID(), x: 50, z: 0)
        let driver = SurvivalDriver(fires: [home], points: [], seaLevel: 0)
        pass(200, driver)
        let left = driver.hearths[0].left
        #expect(left < FireRules.full - 199)
        driver.setFires([home, camp])
        #expect(driver.hearths == [Hearth(home, left: left), Hearth(camp, left: FireRules.laid)])
        driver.setFires([camp])
        #expect(driver.hearths == [Hearth(camp, left: FireRules.laid)])
    }

    /// Coming round is another morning, and it begins like every other: with all of them
    /// burning. Waking beside a cold one with nothing to light it would be no way to go on.
    @Test func everyFireBurnsWellAgainAfterABlackout() {
        let driver = SurvivalDriver(fires: [FirePosition(id: UUID(), x: 0, z: 0), FirePosition(id: UUID(), x: 50, z: 0)], points: [], seaLevel: 0)
        pass(FireRules.full + 10, driver)
        #expect(driver.hearths.allSatisfy { $0.isOut })
        driver.revive()
        #expect(driver.hearths.allSatisfy { $0.left == FireRules.full })
    }

    // MARK: - Wood and stone

    private static let stick = ForagePoint(id: 0, x: 10, z: 0, kind: .loose(.wood)), stone = ForagePoint(id: 1, x: 100, z: 0, kind: .loose(.stone))

    private func gatherer(owned: Stock = .none, fires: [FirePosition] = []) -> SurvivalDriver {
        SurvivalDriver(fires: fires, points: [Self.stick, Self.stone], seaLevel: 0, owned: owned)
    }

    /// A stick is one more stick and nothing to eat, and is not there afterwards.
    @Test func whatIsPickedUpIsCarried() {
        let driver = gatherer(owned: Stock(wood: 2, stone: 1)), now = Date()
        var kept: [Stock] = []
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == Self.stick)
        let before = driver.state
        #expect(driver.take(Self.stick, now: now) { kept.append($0); return true })
        #expect(kept == [Stock(wood: 1)])
        #expect(driver.belongings.carried == Stock(wood: 3, stone: 1))
        #expect(driver.state == before)
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == nil && driver.noRoomFor == nil)
        driver.step(playerX: 100, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.take(Self.stone, now: now) { kept.append($0); return true })
        #expect(kept == [Stock(wood: 1), Stock(stone: 1)])
        #expect(driver.belongings.carried == Stock(wood: 3, stone: 2))
    }

    /// **What could not be written down has not been picked up.** It lies there still, and they
    /// have what they had.
    @Test func whatCannotBeKeptIsNotPickedUp() {
        let driver = gatherer(), now = Date()
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(!driver.take(Self.stick, now: now) { _ in false })
        #expect(driver.belongings.carried == .none && driver.pickedAt.isEmpty)
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == Self.stick)
    }

    /// With a full load of sticks there is no picking up another, and the reason is said. A
    /// stone still goes on top.
    @Test func nobodyCarriesMoreThanTheyCan() {
        let driver = gatherer(owned: Stock(wood: PackRules.most)), now = Date()
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == nil && driver.noRoomFor == .wood)
        #expect(!driver.take(Self.stick, now: now))
        #expect(driver.belongings.carried == Stock(wood: PackRules.most))
        driver.step(playerX: 100, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == Self.stone && driver.noRoomFor == nil)
        driver.step(playerX: farAway.x, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == nil && driver.noRoomFor == nil)
    }

    /// A stick there is no room for does not hide the bush behind it.
    @Test func whatThereIsNoRoomForIsNotInTheWay() {
        let bush = ForagePoint(id: 5, x: 11.5, z: 0, kind: .berries)
        let driver = SurvivalDriver(fires: [], points: [Self.stick, bush], seaLevel: 0, owned: Stock(wood: PackRules.most))
        driver.step(playerX: 10, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: Date())
        #expect(driver.offer == bush)
    }

    /// What lies under a fire cannot be taken out from under it.
    @Test func nothingIsTakenFromUnderAFire() {
        let driver = gatherer(fires: [FirePosition(id: UUID(), x: 10.5, z: 0)]), now = Date()
        driver.step(playerX: 9, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == nil && !driver.take(Self.stick, now: now))
        driver.setFires([])
        driver.step(playerX: 9, playerZ: 0, playerHeight: 10, dt: 0.1, isNight: false, now: now)
        #expect(driver.offer == Self.stick)
    }

    /// A stick on a fire is a stick less and so much longer.
    @Test func aStickKeepsAFireGoing() {
        let fire = FirePosition(id: UUID(), x: 0, z: 0), driver = gatherer(owned: Stock(wood: 2, stone: 3), fires: [fire])
        var used: [Stock] = []
        func feed() -> Bool { driver.feed(fire.id) { used.append($0); return true } }
        #expect(!feed(), "it is full")
        pass(400, driver)
        let left = driver.hearths[0].left
        #expect(feed())
        #expect(driver.hearths[0].left == left + FireRules.secondsPerStick)
        #expect(driver.belongings.carried == Stock(wood: 1, stone: 3) && used == [FireRules.helping])
        #expect(feed())
        #expect(!feed(), "there is no more to put on it")
        #expect(used.count == 2 && driver.belongings.carried == Stock(stone: 3))
        #expect(!driver.feed(UUID()) { _ in true }, "there is no such fire")
    }

    /// One that has gone out is lit again with it.
    @Test func aStickLightsAColdFire() {
        let fire = FirePosition(id: UUID(), x: 0, z: 0), driver = gatherer(owned: Stock(wood: 1), fires: [fire])
        pass(FireRules.full + 5, driver)
        #expect(driver.hearths[0].isOut)
        #expect(!driver.feed(fire.id) { _ in false }, "it could not be written down")
        #expect(driver.hearths[0].isOut && driver.belongings.carried == Stock(wood: 1))
        #expect(driver.feed(fire.id))
        #expect(driver.hearths[0].left == FireRules.secondsPerStick)
    }

    /// A log is five sticks at once, and costs them none. What could not be written down is still on their
    /// shoulder.
    @Test func aLogKeepsAFireGoingForANight() {
        let fire = FirePosition(id: UUID(), x: 0, z: 0), driver = gatherer(owned: Stock(wood: 1), fires: [fire])
        #expect(!driver.burnLog(on: fire.id), "not all of it goes on")
        pass(LogRules.seconds + 1, driver)
        let left = driver.hearths[0].left
        #expect(!driver.burnLog(on: fire.id) { false })
        #expect(driver.hearths[0].left == left)
        #expect(driver.burnLog(on: fire.id))
        #expect(driver.hearths[0].left == left + LogRules.seconds && driver.belongings.carried == Stock(wood: 1))
        #expect(!driver.burnLog(on: fire.id), "and a second one does not")
        #expect(!driver.burnLog(on: UUID()), "there is no such fire")
        pass(FireRules.full + 5, driver)
        #expect(driver.hearths[0].isOut && driver.burnLog(on: fire.id) && driver.hearths[0].left == LogRules.seconds)
    }

    /// Once, and only of what they have on their back, and only if it is written down.
    @Test func anAxeIsMadeOfTwoSticksAndAStone() {
        let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 3, stone: 1))
        var used: [Stock] = []
        func make(_ isKept: Bool = true) -> Bool { driver.make(.axe) { used.append($0); return isKept } }
        #expect(!make(false))
        #expect(driver.belongings.tools.isEmpty && driver.belongings.carried == Stock(wood: 3, stone: 1))
        #expect(make())
        #expect(driver.belongings.tools == [.axe] && driver.belongings.carried == Stock(wood: 1))
        driver.gain(Stock(wood: 5, stone: 5))
        #expect(!make(), "they have one")
        #expect(used == [Stock(wood: 2, stone: 1), Stock(wood: 2, stone: 1)])

        let poor = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 1, stone: 8))
        #expect(!poor.make(.axe) && poor.belongings.tools.isEmpty && poor.belongings.carried == Stock(wood: 1, stone: 8))
        #expect(SurvivalDriver(fires: [], points: [], seaLevel: 0, tools: [.axe]).belongings.tools == [.axe])
    }

    /// Whoever has none throws none, and there is only the one.
    @Test func aSpearGoesOutOfTheirHandAndComesBack() {
        let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, tools: [.axe, .spear])
        for _ in 0..<2 {
            #expect(driver.throwSpear() && driver.belongings.thrown == .flies)
            #expect(!driver.throwSpear())
            driver.spearCameDown(at: SIMD2(5, 6))
            #expect(!driver.throwSpear() && driver.belongings.thrown == .lies(SIMD2(5, 6)))
            driver.takeSpear()
            #expect(driver.belongings.thrown == nil)
        }
        let other = SurvivalDriver(fires: [], points: [], seaLevel: 0, tools: [.axe])
        #expect(!other.throwSpear() && other.belongings.thrown == nil)
    }

    /// **As many pieces as there is room for**, and none at all if that could not be written down.
    @Test func theMeatOfADeerGoesIntoTheirSack() {
        func driver(_ much: Int) -> SurvivalDriver { SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 2, meat: much)) }
        for (before, after) in [(0, 4), (4, 8), (6, 8), (7, 8)] {
            let driver = driver(before)
            var written: Stock?
            #expect(!driver.takeMeat { _ in false } && driver.belongings.carried.meat == before)
            #expect(driver.takeMeat { written = $0; return true })
            #expect(driver.belongings.carried == Stock(wood: 2, meat: after) && written == Stock(meat: after - before))
        }
        let full = driver(8)
        #expect(!full.takeMeat { _ in true } && full.belongings.carried.meat == 8)
    }

    /// **One at a time**, as long as there is room for it. What could not be written down they do not have.
    @Test func aFishGoesIntoTheirSack() {
        let most = PackRules.most, driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 2, fish: most - 1))
        var written: [Stock] = []
        #expect(!driver.take(one: .fish) { _ in false } && driver.belongings.carried.fish == most - 1)
        #expect(driver.take(one: .fish) { written.append($0); return true } && driver.belongings.carried == Stock(wood: 2, fish: most))
        #expect(!driver.take(one: .fish) { written.append($0); return true } && driver.belongings.carried == Stock(wood: 2, fish: most) && written == [.one(.fish)])
    }

    /// **One root at a time goes into the ground.** Whoever has none plants nothing, and nothing is written down.
    @Test func whatTheyPlantTheyHadBefore() {
        let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 1, root: 1))
        var written = 0
        #expect(!driver.plant { false } && driver.belongings.carried.root == 1, "that could not be written down")
        #expect(driver.plant { written += 1; return true } && driver.belongings.carried == Stock(wood: 1) && written == 1)
        #expect(!driver.plant { written += 1; return true } && driver.belongings.carried == Stock(wood: 1) && written == 1)
    }

    /// Somebody stands in front of what they have planted. **That there is no room for it they are only told of a ripe one**: the other one stays where it is anyway.
    @Test func aRipeOneIsMoreThanTheyPutIn() throws {
        func before(isRipe: Bool, _ roots: Int) -> SurvivalDriver {
            let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(root: roots))
            driver.planted = [ForagePoint(id: -5, x: 0, z: 1, kind: .crop(isRipe: isRipe))]
            driver.step(playerX: 0, playerZ: 0, playerHeight: 10, dt: 0, isNight: false, now: Date())
            return driver
        }
        let ripe = before(isRipe: true, 5), full = before(isRipe: true, 6), young = before(isRipe: false, 7), crammed = before(isRipe: false, 8)
        #expect(ripe.offer?.id == -5 && ripe.young == nil && ripe.noRoomFor == nil)
        #expect(full.offer == nil && full.young == nil && full.noRoomFor == .root)
        #expect(young.offer == nil && young.young?.id == -5 && young.noRoomFor == nil)
        #expect(crammed.offer == nil && crammed.young == nil && crammed.noRoomFor == nil)
        for (driver, all) in [(ripe, 8), (young, 8)] {
            let point = try #require(driver.offer ?? driver.young)
            #expect(driver.take(point, now: Date()) && driver.belongings.carried.root == all && driver.planted.isEmpty)
        }
    }

    /// **A piece of it at a time, and at a fire that burns.** It is a good deal more than a handful of berries.
    @Test func aPieceIsRoastedAndEaten() throws {
        let fire = FirePosition(id: UUID(), x: 0, z: 0)
        func driver(meat: Int = 2, root: Int = 0, hungry: Double = 0.5, burning: Bool = true) -> SurvivalDriver {
            let driver = SurvivalDriver(fires: [fire], points: [], seaLevel: 0, owned: Stock(wood: 1, meat: meat, root: root))
            // So long that they are as hungry as that, and beside the fire they do not get cold. Water does not matter here.
            let days = SurvivalRules.dayLengthsToEmpty[.food] ?? 1
            driver.step(playerX: 0, playerZ: 0, playerHeight: 10, dt: (1 - hungry) * days * SessionClock.dayLength, isNight: false, now: Date())
            if burning { driver.rekindle() }
            return driver
        }
        let one = driver(), before = one.state.food
        var written: Stock?
        #expect(abs(before - 0.5) < 0.001 && RoastRules.isHungry(one.state))
        #expect(!one.roast(.meat, on: fire.id) { _ in false } && one.state.food == before && one.belongings.carried.meat == 2)
        #expect(one.roast(.meat, on: fire.id) { written = $0; return true })
        #expect(abs(one.state.food - before - RoastRules.fills(.meat)) < 0.001 && one.belongings.carried == Stock(wood: 1, meat: 1) && written == Stock(meat: 1))
        #expect(!one.roast(.meat, on: fire.id), "they are not hungry any more")
        #expect(!driver(meat: 0).roast(.meat, on: fire.id) && !driver(burning: false).roast(.meat, on: fire.id) && !driver().roast(.meat, on: UUID()))
        // A root instead of it: less of that, and none of the meat is gone.
        let other = driver(root: 3), was = other.state.food
        #expect(other.roast(.root, on: fire.id) { written = $0; return true })
        #expect(abs(other.state.food - was - RoastRules.fills(.root)) < 0.001 && other.belongings.carried == Stock(wood: 1, meat: 2, root: 2) && written == Stock(root: 1))
        #expect(!driver().roast(.root, on: fire.id) && !driver().roast(.wood, on: fire.id), "a stick is not to be eaten")
    }

    /// Nobody is offered a piece that would be wasted on them, and one is worth more than two handfuls of berries.
    @Test func aPieceOfMeatIsWorthRoasting() throws {
        guard case .relief(.food, let berries) = ForagePoint(id: 0, x: 0, z: 0, kind: .berries).gain else { Issue.record("berries fill nobody"); return }
        #expect(RoastRules.fills(.meat) > 2 * berries && RoastRules.fills(.meat) < 0.6)
        #expect(!RoastRules.isHungry(.rested) && !RoastRules.isHungry(SurvivalState(warmth: 1, water: 1, food: 1 - RoastRules.fills(.meat) / 3)))
        // Nor for a root, though that is less.
        #expect(!RoastRules.isHungry(SurvivalState(warmth: 1, water: 1, food: 0.82)))
        #expect(RoastRules.isHungry(SurvivalState(warmth: 0.1, water: 0.1, food: 1 - RoastRules.fills(.meat))))
        #expect(!RoastRules.isHungry(SurvivalState(warmth: 0.1, water: 0.1, food: 1)), "that is something else")
        #expect(PackRules.most % MeatRules.pieces == 0, "nobody leaves half a deer there")
        // One that only had to be pulled up is worth less than one that ran away from them, and more than a handful of berries.
        #expect(RoastRules.fills(.root) < RoastRules.fills(.meat) && RoastRules.fills(.root) > 1.5 * berries)
        // A fish has to be waited for and pulled in: worth a little less than meat, and more than a root.
        #expect(RoastRules.fills(.fish) < RoastRules.fills(.meat) && RoastRules.fills(.fish) > RoastRules.fills(.root))
        #expect(RoastRules.foods == [.meat, .fish, .root] && Supply.allCases.filter { RoastRules.fills($0) > 0 } == RoastRules.foods)
    }

    /// Another one takes as much as the first did, and then the first is not to be found any more. While that
    /// can still be had there is no other one, and one that could not be written down was not made.
    @Test func anotherSpearIsInsteadOfTheFirst() {
        let driver = SurvivalDriver(fires: [], points: [], seaLevel: 0, owned: Stock(wood: 7, stone: 2), tools: [.axe, .spear])
        #expect(!driver.make(.spear), "it is on their back")
        #expect(driver.throwSpear() && !driver.make(.spear), "it is in the air")
        driver.spearCameDown(at: SIMD2(5, 6))
        #expect(!driver.make(.spear) { _ in false } && driver.belongings.thrown == .lies(SIMD2(5, 6)))
        #expect(driver.make(.spear) && driver.belongings.thrown == nil && driver.belongings.carried == Stock(wood: 4, stone: 1))
        #expect(!driver.make(.spear) && driver.belongings.carried == Stock(wood: 4, stone: 1))
    }

    /// Where they go down, what they had stays: it cannot be used until they have been back for
    /// it. A blackout does not bring it back, and another session does.
    @Test func whatTheyHadLiesWhereTheyWentDown() {
        let fire = FirePosition(id: UUID(), x: 0, z: 0), driver = gatherer(owned: Stock(wood: 3, stone: 2), fires: [fire])
        pass(400, driver)
        driver.goDown(atX: 70, z: 8)
        #expect(driver.belongings.dropped == Dropped(x: 70, z: 8, stock: Stock(wood: 3, stone: 2)))
        #expect(driver.belongings.carried == .none)
        #expect(!driver.feed(fire.id))
        driver.revive()
        #expect(driver.belongings.dropped != nil && driver.belongings.carried == .none)
        driver.takeBack()
        #expect(driver.belongings.dropped == nil && driver.belongings.carried == Stock(wood: 3, stone: 2))
    }

    /// What is built is paid for, and what comes back of one that is put out is theirs again,
    /// as much of it as they can carry.
    @Test func buildingTakesAndPuttingOutGivesBack() {
        let driver = gatherer(owned: Stock(wood: 6, stone: 8))
        driver.use(FireRules.price)
        #expect(driver.belongings.carried == Stock(wood: 2, stone: 3))
        #expect(driver.comesBack(of: FireRules.price) == Stock(stone: 5))
        driver.gain(Stock(stone: 4))
        #expect(driver.belongings.carried == Stock(wood: 2, stone: 7))
        #expect(driver.comesBack(of: FireRules.price) == Stock(stone: 1))
        driver.gain(Stock(stone: 3))
        #expect(driver.comesBack(of: FireRules.price) == .none)
    }
}
