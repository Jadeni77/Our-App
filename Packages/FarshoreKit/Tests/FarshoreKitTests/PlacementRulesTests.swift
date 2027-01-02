import Foundation
import Testing
@testable import FarshoreKit

/// What the one button offers, and why it is allowed to.
///
/// All pure, so the balance is arguable in a test rather than felt for on a
/// phone this project is not allowed to automate.
struct PlacementRulesTests {
    private func fire(_ x: Double, _ z: Double, id: UUID = UUID()) -> FirePosition {
        FirePosition(id: id, x: x, z: z)
    }
    private let dryLand = (playerHeight: 10.0, seaLevel: 0.0)

    // MARK: - The cap

    /// **Unlimited fires would undo slice 2 entirely.** "Get back to the fire
    /// before dark" means nothing if you can carpet the island in them, and
    /// the cap is what keeps a camp a decision about *where* rather than a
    /// chore about *how many*.
    @Test func youMayNotExceedTheCap() {
        let spread = (0..<PlacementRules.maxCampfires).map { fire(Double($0) * 1_000, 0) }
        #expect(spread.count == PlacementRules.maxCampfires)
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 50_000, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: spread) == false)
    }

    @Test func belowTheCapYouMayBuild() {
        let spread = (0..<(PlacementRules.maxCampfires - 1)).map { fire(Double($0) * 1_000, 0) }
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 50_000, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: spread))
    }

    // MARK: - Spacing

    /// A fire closer than one warmth radius would sit INSIDE the area the
    /// first one already keeps warm, which makes the second one free real
    /// estate rather than a decision. (Note: their warm discs still overlap
    /// heavily at this spacing, 39% of each disc; they merely touch at TWO
    /// radii. The rule is "not inside", not "not overlapping".)
    @Test func youMayNotBuildInsideAnotherFiresWarmth() {
        let existing = [fire(0, 0)]
        let inside = ProximityRules.fireWarmthRadius - 0.01
        #expect(PlacementRules.canBuild(at: BuildSpot(x: inside, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing) == false)
    }

    /// **The boundary itself.** Probing only either side of it passes
    /// identically whether the code says `<` or `<=` — the exact blindness
    /// that let slice 2's warmth-radius test claim something it never checked.
    /// Inclusive: at exactly one radius apart, you may build.
    @Test func theSpacingBoundaryIsInclusive() {
        let existing = [fire(0, 0)]
        let r = ProximityRules.fireWarmthRadius
        #expect(PlacementRules.canBuild(at: BuildSpot(x: r, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing))
        #expect(PlacementRules.canBuild(at: BuildSpot(x: r + 0.01, z: 0, height: dryLand.playerHeight), seaLevel: dryLand.seaLevel, fires: existing))
    }

    // MARK: - Ground

    @Test func youMayNotBuildAFireInTheSea() {
        #expect(PlacementRules.canBuild(at: BuildSpot(x: 0, z: 0, height: -1), seaLevel: 0, fires: []) == false)
    }

    /// A tree in the way, or a hillside too steep to lay a fire on.
    @Test func youMayNotBuildWhereThereIsNoRoom() {
        let spot = BuildSpot(x: 0, z: 0, height: 1, isOpen: false)
        #expect(PlacementRules.canBuild(at: spot, seaLevel: 0, fires: []) == false)
    }

    // MARK: - Putting one out

    @Test func standingAtAFireOffersToPutItOut() {
        let id = UUID()
        let fires = [fire(0, 0, id: id), fire(500, 500)]
        #expect(PlacementRules.fireToPutOut(atX: 0.5, z: 0, fires: fires) == id)
    }

    /// **Two fires, because with one the answer is `nil` before distance is
    /// ever looked at** — the last fire can never be put out. Written with one
    /// fire this passed with the reach rule deleted, which would have offered
    /// "put it out" everywhere on the island.
    @Test func standingNowhereNearAFireOffersNothing() {
        #expect(PlacementRules.fireToPutOut(atX: 9_000, z: 9_000,
                                            fires: [fire(0, 0), fire(5_000, 0)]) == nil)
    }

    /// The boundary itself, not only either side of it: inclusive, the same as
    /// a bush or a spring, because it is the same rule.
    @Test func theReachForPuttingAFireOutIsInclusive() {
        let id = UUID()
        let fires = [fire(0, 0, id: id), fire(5_000, 0)]
        let reach = ProximityRules.reachDistance
        #expect(PlacementRules.fireToPutOut(atX: reach, z: 0, fires: fires) == id)
        #expect(PlacementRules.fireToPutOut(atX: reach + 0.01, z: 0, fires: fires) == nil)
    }

    /// Nearest, not first in the list.
    @Test func theNearerOfTwoFiresInReachIsTheOnePutOut() {
        let near = UUID()
        let fires = [fire(2, 0), fire(-1, 0, id: near)]
        #expect(PlacementRules.fireToPutOut(atX: 0, z: 0, fires: fires) == near)
    }

    /// **You cannot put out your last fire.** Death wakes you at a fire; with
    /// none left there is nowhere to wake, and a player who has just removed
    /// their only camp has no way to understand what went wrong.
    @Test func theLastFireCannotBePutOut() {
        #expect(PlacementRules.fireToPutOut(atX: 0, z: 0, fires: [fire(0, 0)]) == nil)
    }

    // MARK: - Home

    /// Oldest surviving fire, which is the spawn one unless the player
    /// deliberately moved camp — in which case moving camp *meant* something,
    /// for free.
    @Test func homeIsTheFirstFireInTheList() {
        let first = fire(1, 1)
        #expect(PlacementRules.homeFire(among: [first, fire(2, 2)]) == first)
        #expect(PlacementRules.homeFire(among: []) == nil)
    }

    // MARK: - Which verb

    /// What the button says to somebody standing at the origin with open ground ahead of
    /// them, unless told otherwise. They have an axe and a spear, and are not looking for either.
    private func offer(_ point: ForagePoint? = nil, bed: SIMD2<Double>? = nil, young: ForagePoint? = nil, dropped: SIMD2<Double>? = nil, prey: Prey? = nil, whole: (what: Catch, spot: SIMD2<Double>)? = nil, tree: Tree? = nil, log: LyingLog? = nil, hearths: [Hearth] = [], shelters: [Shelter] = [], racks: [Rack] = [], hasRoomForARack: Bool = false, traps: [Trap] = [], hasRoomForATrap: Bool = false, hasWater: Bool = false, carried: Stock = Stock(wood: 8, stone: 8),
                       tools: Set<Tool> = Set(Tool.allCases), thrown: Belongings.Thrown? = nil, height: Double = 10, standing: Double = 10, isStanding: Bool = true, isCutting: Bool = false, isHungry: Bool = false) -> Offer {
        PlacementRules.offer(point, bed: bed, young: young, dropped: dropped, prey: prey, whole: whole, tree: tree, log: log, playerX: 0, playerZ: 0, playerHeight: standing, spot: BuildSpot(x: 0, z: BuildSpot.ahead, height: height),
                             seaLevel: 0, hearths: hearths, shelters: shelters, racks: racks, hasRoomForARack: hasRoomForARack, traps: traps, hasRoomForATrap: hasRoomForATrap, hasWater: hasWater, carried: carried, tools: tools, thrown: thrown, isStanding: isStanding, isCutting: isCutting, isHungry: isHungry)
    }
    private func tree(_ x: Double, _ z: Double) -> Tree { Tree(name: 7, thing: IslandThing(kind: .tall, x: x, z: z, turn: 0, scale: 2, variant: 0)) }
    private func hearth(_ x: Double, _ z: Double, id: UUID = UUID(), left: Double = FireRules.full) -> Hearth { Hearth(fire(x, z, id: id), left: left) }
    private func berries(_ x: Double) -> ForagePoint { ForagePoint(id: 3, x: x, z: 0, kind: .berries) }
    private let elsewhere = FirePosition(id: UUID(), x: 5_000, z: 0)

    @Test func withNothingInReachYouAreOfferedTheFire() {
        #expect(offer() == Offer(hold: .buildFire))
    }

    /// The offer is about the place. What is missing is for the button to say, and it could
    /// not say it of something it did not offer.
    @Test func theFireIsOfferedToWhoeverHasNothingToBuildItWith() {
        #expect(offer(carried: .none) == Offer(hold: .buildFire))
    }

    @Test func inTheSeaWithNothingInReachThereIsNoVerbAtAll() {
        #expect(offer(height: -1) == .nothing)
    }

    /// **What can be taken comes before what can be changed.** Standing at a bush means you
    /// meant to eat, and neither building a fire nor putting one out gets to take that away.
    @Test func whatIsInReachBeatsBuildingAndPuttingOut() {
        #expect(offer(berries(1)) == Offer(tap: .take(berries(1))))
        #expect(offer(berries(2), hearths: [hearth(0, 1), Hearth(elsewhere, left: 100)]) == Offer(tap: .take(berries(2))))
    }

    /// **The nearer of the two**, when there is wood for the fire and something to eat
    /// beside it. Whoever wants the other takes a step toward it.
    @Test func ofAFireAndABushTheNearerIsMeant() {
        let id = UUID()
        let low = hearth(0, 1.5, id: id, left: 100)
        #expect(offer(berries(1), hearths: [low]).tap == .take(berries(1)))
        #expect(offer(berries(2), hearths: [low]).tap == .feed(id, isOut: false))
    }

    /// Where they fell is one more thing in reach, and the same goes for it.
    @Test func whatWasDroppedIsTakenBack() {
        #expect(offer(dropped: SIMD2(0, 1)) == Offer(tap: .takeBack))
        #expect(offer(dropped: SIMD2(0, ProximityRules.reachDistance)).tap == .takeBack)
        #expect(offer(dropped: SIMD2(0, ProximityRules.reachDistance + 0.01)) == Offer(hold: .buildFire))
        #expect(offer(berries(1), dropped: SIMD2(0, 2)).tap == .take(berries(1)))
        #expect(offer(berries(2), dropped: SIMD2(0, 1)).tap == .takeBack)
    }

    /// **A tap gives it wood and holding puts it out.** With wood on their back and no way
    /// to put a fire out, somebody who wants to move camp would have to burn it all first.
    @Test func atAFireATapAddsWoodAndHoldingPutsItOut() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id, left: 300), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(tap: .feed(id, isOut: false), hold: .putOut(id, isOut: false)))
        // The last one there is can be fed, and that is all.
        #expect(offer(hearths: [fires[0]]) == Offer(tap: .feed(id, isOut: false)))
    }

    @Test func aFireThatWillHoldNoMoreIsNotOfferedWood() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(hold: .putOut(id, isOut: false)))
        // And no fire is built on top of it.
        #expect(offer(hearths: [fires[0]]) == .nothing)
    }

    /// With nothing to give it, a fire that burns well says nothing. One that is going out
    /// says what it wants.
    @Test func onlyALowFireAsksForWoodYouHaveNot() {
        let id = UUID()
        let stones = Stock(stone: 8)
        #expect(offer(hearths: [hearth(0, 1, id: id, left: FireRules.low)], carried: stones) == .nothing)
        #expect(offer(hearths: [hearth(0, 1, id: id, left: FireRules.low - 1)], carried: stones).tap == .feed(id, isOut: false))
        #expect(offer(hearths: [hearth(0, 1, id: id, left: 0)], carried: stones).tap == .feed(id, isOut: true))
    }

    /// One that is out is lit, or cleared away.
    @Test func aFireThatIsOutIsLitAgain() {
        let id = UUID()
        let fires = [hearth(0, 1, id: id, left: 0), Hearth(elsewhere, left: 300)]
        #expect(offer(hearths: fires) == Offer(tap: .feed(id, isOut: true), hold: .putOut(id, isOut: true)))
    }

    // MARK: - A rack

    /// In front of somebody who stands at the origin and looks along z, so far off.
    private func rack(_ far: Double = 1.2, holds: Stock = .none) -> Rack { Rack(id: UUID(), place: Rack.Place(x: 0, z: far, yaw: .pi), holds: holds) }

    /// **Where there is a fire already, holding the button builds something else.** That goes for whoever puts wood on it as well, and never in place of putting it out.
    @Test func inTheWarmthOfAFireTheyBuildARack() {
        let fire = hearth(0, -4), near = hearth(0, -2), low = hearth(0, -2, left: 100)
        #expect(offer(hearths: [fire], hasRoomForARack: true) == Offer(hold: .buildRack))
        #expect(offer(hearths: [fire]) == .nothing && offer(hasRoomForARack: true) == Offer(hold: .buildFire))
        #expect(offer(hearths: [near], hasRoomForARack: true, carried: Stock(wood: 1)).hold == .buildRack)
        #expect(offer(hearths: [low], hasRoomForARack: true) == Offer(tap: .feed(low.fire.id, isOut: false), hold: .buildRack))
        #expect(offer(hearths: [near, Hearth(elsewhere, left: 100)], hasRoomForARack: true).hold == .putOut(near.fire.id, isOut: false))
    }

    /// Everything they carry, with a tap. Not if it is behind them.
    @Test func whatTheyCarryGoesIntoIt() {
        let empty = rack(), full = rack(holds: RackRules.room), all = Stock(wood: 8, stone: 8)
        #expect(offer(racks: [empty]) == Offer(tap: .putIn(empty.id, all), hold: .takeDown(empty.id)))
        #expect(offer(racks: [rack(-1.2)]) == Offer(hold: .buildFire), "with their back to it")
        #expect(offer(racks: [full], carried: .none) == .nothing)
        let some = rack(holds: Stock(wood: 24))
        #expect(offer(racks: [some]).tap == .putIn(some.id, Stock(stone: 8)), "there is room for the stones")
        #expect(offer(racks: [rack(ProximityRules.reachDistance + Rack.deep + 0.1)]).tap == nil)
        // Whoever has nothing that goes in there any more is told so, unless there is something else to be done.
        #expect(offer(racks: [full]) == Offer(tap: .putIn(full.id, .none)) && offer(racks: [some], carried: Stock(wood: 8)) == Offer(tap: .putIn(some.id, .none)))
        #expect(offer(hearths: [hearth(0, 2.4, left: 100)], racks: [full]).tap != .putIn(full.id, .none))
    }

    /// **Nobody takes down what somebody has put something into.**
    @Test func itIsTakenDownWhenThereIsNothingInIt() {
        let empty = rack(), some = rack(holds: Stock(root: 1))
        #expect(offer(racks: [empty], carried: .none) == Offer(hold: .takeDown(empty.id)))
        #expect(offer(racks: [some], carried: .none).hold == nil && offer(racks: [some]).hold == nil)
        #expect(ContextualAction.takeDown(empty.id).isHeld && ContextualAction.buildRack.isHeld && !ContextualAction.putIn(empty.id, .one(.wood)).isHeld)
        #expect(ContextualAction.buildRack.price == RackRules.price && ContextualAction.takeDown(empty.id).price == .none && ContextualAction.takeOut(empty.id, .wood).price == .none)
    }

    /// Between a fire and a rack it is the nearer of the two, and of two racks as well. A fire is not built right beside one.
    @Test func ofAFireAndARackTheNearerIsMeant() {
        let rack = rack(), low = hearth(0, 1.9, left: 100), far = hearth(0, 2.4, left: 100), other = self.rack(2.4)
        let all = Stock(wood: 8, stone: 8)
        #expect(offer(hearths: [far], racks: [rack]).tap == .putIn(rack.id, all))
        #expect(offer(hearths: [low], racks: [self.rack(2.9)]).tap == .feed(low.fire.id, isOut: false))
        #expect(offer(racks: [other, rack]).tap == .putIn(rack.id, all))
        #expect(offer(racks: [Rack(id: UUID(), place: Rack.Place(x: 2, z: 2.2, yaw: 0), holds: .none)], carried: .none).hold != .buildFire)
        let spot = BuildSpot(x: 0, z: 0, height: 10)
        #expect(!PlacementRules.canBuild(at: spot, seaLevel: 0, fires: [], racks: [self.rack(1.5)]) && PlacementRules.canBuild(at: spot, seaLevel: 0, fires: [], racks: [self.rack(4)]))
    }

    // MARK: - Fishing

    /// What is pulled up and what is pulled in is one button, and nothing else with a rod is the same one.
    @Test func theRodHasOneButtonForAFishOnTheHook() {
        #expect(ContextualAction.haul.button == ContextualAction.strike.button)
        #expect(ContextualAction.fish.button != ContextualAction.strike.button && ContextualAction.make(.rod).button != ContextualAction.fish.button)
    }

    /// **Where there is water ahead of them for it a tap swings their rod out,** also if they stand in it, and holding the button builds a fire as ever. What they have come up to comes before that.
    @Test func whereThereIsWaterTheyFish() {
        let here = berries(1)
        #expect(offer(hasWater: true) == Offer(tap: .fish, hold: .buildFire))
        #expect(offer(hasWater: true, height: -1, standing: -0.4) == Offer(tap: .fish), "up to their knees in it")
        #expect(offer(hasRoomForATrap: true, hasWater: true, carried: TrapRules.price).tap == .fish && offer(hasWater: true, tools: [.rod]).tap == .fish, "anything else can be made elsewhere")
        #expect(offer(hasWater: true, isStanding: false).tap != .fish, "they only walk past")
        #expect(offer(here, hasWater: true).tap == .take(here) && offer(tree: tree(1.5, 0), hasWater: true).tap == .cutDown(7))
        // Only the last of it goes on for as long as the finger is there.
        let all = [ContextualAction.fish, .strike, .haul]
        #expect(all.map(\.isHeld) == [false, false, true] && all.map(\.goesOn) == [false, false, true] && !ContextualAction.buildFire.goesOn)
        #expect(!all.contains { $0.price != .none || $0.waits })
    }

    // MARK: - A trap

    /// In front of somebody who stands at the origin and looks along z, so far off.
    private func trap(_ far: Double = 1.2, isShut: Bool = false) -> Trap { Trap(id: UUID(), place: Trap.Place(x: 0, z: far, yaw: .pi), since: .distantPast, isShut: isShut) }

    /// **Where hares live a tap sets up a trap,** and holding the button builds a fire there as anywhere else. What they could make for themselves they can make in any other place.
    @Test func whereHaresLiveTheySetUpATrap() {
        let price = TrapRules.price, here = berries(1)
        #expect(offer(hasRoomForATrap: true, carried: price) == Offer(tap: .buildTrap, hold: .buildFire))
        #expect(offer(hasRoomForATrap: true, carried: price + Stock(stone: 2), tools: []).tap == .buildTrap)
        #expect(offer(hasRoomForATrap: false, carried: price).tap == nil && offer(hasRoomForATrap: true, carried: Stock(wood: price.wood - 1)).tap == nil)
        #expect(offer(hasRoomForATrap: true, carried: price, isStanding: false).tap == nil, "they only walk past")
        // What lies or grows there comes first.
        #expect(offer(here, hasRoomForATrap: true, carried: price).tap == .take(here) && offer(tree: tree(1.5, 0), hasRoomForATrap: true, carried: price).tap == .cutDown(7))
        #expect(!ContextualAction.buildTrap.isHeld && !ContextualAction.buildTrap.waits && ContextualAction.buildTrap.price == price)
    }

    /// **The hare comes out of it with a tap.** It can be taken down when there is none in it.
    @Test func whatIsInATrapIsTakenOut() {
        let shut = trap(isShut: true), open = trap(), full = Stock(meat: PackRules.most)
        #expect(offer(traps: [shut]) == Offer(tap: .takeFromTrap(shut.id)) && offer(traps: [shut], isStanding: false) == Offer(tap: .takeFromTrap(shut.id)))
        #expect(offer(traps: [open]) == Offer(hold: .takeTrapDown(open.id)))
        #expect(offer(traps: [shut], carried: full).tap == nil && offer(traps: [shut], carried: full).hold != .takeTrapDown(shut.id), "there is no room for it, and it stays in there")
        #expect(offer(traps: [shut], carried: Stock(meat: PackRules.most - 1)).tap == .takeFromTrap(shut.id))
        // Not with their back to it, nor from farther off than they reach. Of two things the nearer one is meant.
        #expect(offer(traps: [trap(-1.2, isShut: true), trap(ProximityRules.reachDistance + Trap.half + 0.1, isShut: true)]) == Offer(hold: .buildFire))
        #expect(offer(berries(0.5), traps: [shut]).tap == .take(berries(0.5)) && offer(berries(1.2), traps: [shut]).tap == .takeFromTrap(shut.id))
        #expect(!ContextualAction.takeFromTrap(shut.id).isHeld && ContextualAction.takeTrapDown(open.id).isHeld && !ContextualAction.takeTrapDown(open.id).waits)
        #expect(ContextualAction.takeFromTrap(shut.id).price == .none && ContextualAction.takeTrapDown(open.id).price == .none)
    }

    // MARK: - What somebody has planted

    private func crop(_ x: Double, _ z: Double, isRipe: Bool = false) -> ForagePoint { ForagePoint(id: -9, x: x, z: z, kind: .crop(isRipe: isRipe)) }

    /// **Whoever looks at a fire is there for the fire.** Open earth is right at their feet, and nobody gets nearer to the middle of a fire than to its stones. So whoever has one
    /// thing to eat and has come to roast it would put it in the ground.
    @Test func atAFireNobodyPlants() {
        let id = UUID(), bed = SIMD2(0.3, 0.0), root = Stock(root: 1), sticks = Stock(wood: 3, root: 1)
        #expect(offer(bed: bed, hearths: [hearth(0, 1.2, id: id)], carried: root, isHungry: true).tap == .roast(id, .root))
        #expect(offer(bed: bed, hearths: [hearth(0, 2.4, id: id, left: 300)], carried: sticks).tap == .feed(id, isOut: false))
        #expect(offer(bed: bed, hearths: [hearth(0.6, 1.2, id: id, left: 0)], carried: root).tap == .feed(id, isOut: true))
        // One that wants for nothing does not keep anybody from it.
        #expect(offer(bed: bed, hearths: [hearth(0, 1.2, id: id)], carried: root).tap == .plant)
        // And whoever has it at their back is there for the bed.
        #expect(offer(bed: bed, hearths: [hearth(0, -1.2, id: id)], carried: root, isHungry: true).tap == .plant)
        #expect(offer(bed: bed, hearths: [hearth(-1.2, 0.1, id: id, left: 300)], carried: sticks).tap == .plant)
    }

    /// **A bed keeps nobody from anything that they lean on the button for.** Ground is made level for a fire as well.
    @Test func whoeverCanPlantCanStillHold() {
        let id = UUID(), bed = SIMD2(0.0, 0.9), root = Stock(root: 1)
        #expect(offer(bed: bed, carried: root) == Offer(tap: .plant, hold: .buildFire))
        #expect(offer(bed: bed, hearths: [hearth(0, 1.2, id: id), Hearth(elsewhere, left: 300)], carried: root) == Offer(tap: .plant, hold: .putOut(id, isOut: false)))
        #expect(offer(bed: bed, hearths: [hearth(0, 1.2, id: id)], carried: root) == Offer(tap: .plant))
        // One in the wrong place comes out again, whether they have another one in the sack or not.
        #expect(offer(bed: bed, young: crop(0.4, 1), carried: root, height: -1) == Offer(tap: .plant, hold: .uproot(crop(0.4, 1))))
        #expect(offer(young: crop(0.4, 1), height: -1) == Offer(hold: .uproot(crop(0.4, 1))))
    }

    /// **One that is not ripe comes after everything else.** It keeps nobody from making something or from a fire, and nobody who only walks past it hears of it.
    @Test func oneThatIsNotRipeKeepsNobodyFromAnything() {
        let young = crop(0, -1), axe = Tool.axe.price
        #expect(offer(young: young) == Offer(hold: .buildFire))
        #expect(offer(young: young, carried: axe, tools: []) == Offer(tap: .make(.axe), hold: .buildFire))
        #expect(offer(young: young, carried: axe, tools: [], height: -1) == Offer(tap: .make(.axe), hold: .uproot(young)))
        #expect(offer(young: young, tree: tree(0, 1), height: -1) == Offer(tap: .cutDown(7), hold: .uproot(young)))
        #expect(offer(young: young, height: -1, isStanding: false) == .nothing)
    }

    /// A ripe one that they have in front of them is pulled up before the next one is planted, however near there is room for that.
    @Test func whatIsRipeComesOutBeforeTheNextOneGoesIn() {
        let ripe = crop(0, 1.5, isRipe: true)
        #expect(offer(ripe, bed: SIMD2(0, 0.4), carried: Stock(root: 1)) == Offer(tap: .take(ripe)))
        #expect(offer(berries(1), bed: SIMD2(0, 0.4), carried: Stock(root: 1)).tap == .plant)
    }

    // MARK: - An axe, and trees

    /// Two sticks and a stone. It is not said of what is missing: nobody who has never had an axe is waiting
    /// for one.
    @Test func whoeverHasWhatItTakesCanMakeAnAxe() {
        let enough = Stock(wood: 2, stone: 1)
        #expect(offer(carried: enough, tools: []) == Offer(tap: .make(.axe), hold: .buildFire))
        #expect(offer(carried: enough) == Offer(hold: .buildFire), "one is enough")
        for supply in [Supply.wood, .stone] { #expect(offer(carried: enough - .one(supply), tools: []) == Offer(hold: .buildFire), "without a \(supply)") }
        #expect(offer(carried: enough, tools: [], standing: -1) == Offer(hold: .buildFire), "nobody gets down on one knee in the sea")
        #expect(offer(carried: enough, tools: [], height: -1) == Offer(tap: .make(.axe)), "they look out to sea from the beach")
    }

    /// Three sticks and a stone, and the axe comes first: it takes less, and it is what the pole is cut with.
    @Test func whoeverHasAnAxeCanMakeASpear() {
        let enough = Stock(wood: 3, stone: 1)
        #expect(offer(carried: enough, tools: [.axe]) == Offer(tap: .make(.spear), hold: .buildFire))
        #expect(offer(carried: enough, tools: []) == Offer(tap: .make(.axe), hold: .buildFire))
        #expect(offer(carried: enough) == Offer(hold: .buildFire), "one is enough")
        for supply in [Supply.wood, .stone] { #expect(offer(carried: enough - .one(supply), tools: [.axe]) == Offer(hold: .buildFire), "without a \(supply)") }
        #expect(offer(carried: enough, tools: [.axe], standing: -1) == Offer(hold: .buildFire), "nobody gets down on one knee in the sea")
        #expect(offer(carried: enough, tools: [.axe], isStanding: false) == Offer(hold: .buildFire), "whoever walks past is not asked")
    }

    /// **A spade is the last of them**, for two sticks and two stones: with an axe there is a roof over them, and with a spear there is something to eat.
    @Test func whoeverHasBothCanMakeASpade() {
        let enough = Stock(wood: 2, stone: 2)
        #expect(offer(carried: enough, tools: [.axe, .spear]) == Offer(tap: .make(.spade), hold: .buildFire))
        #expect(offer(carried: Stock(wood: 3, stone: 2), tools: [.axe]) == Offer(tap: .make(.spear), hold: .buildFire))
        #expect(offer(carried: enough, tools: [.axe]) == Offer(tap: .make(.spade), hold: .buildFire), "for a spear there is a stick missing")
        #expect(offer(carried: enough) == Offer(hold: .buildFire), "one is enough")
        for supply in [Supply.wood, .stone] { #expect(offer(carried: enough - .one(supply), tools: [.axe, .spear]) == Offer(hold: .buildFire), "without a \(supply)") }
        #expect(offer(carried: enough, tools: [.axe, .spear], isStanding: false) == Offer(hold: .buildFire), "whoever walks past is not asked")
    }

    /// It can be had in passing, like a berry, and is one of the things that the nearest of is meant.
    @Test func aSpearIsTakenFromWhereItCameDown() {
        let lies = Belongings.Thrown.lies(SIMD2(0, 2))
        for isStanding in [true, false] { #expect(offer(thrown: lies, isStanding: isStanding) == Offer(tap: .takeSpear)) }
        #expect(offer(thrown: .lies(SIMD2(0, ProximityRules.reachDistance + 0.1))) == Offer(hold: .buildFire))
        #expect(offer(thrown: .flies) == Offer(hold: .buildFire))
        #expect(offer(berries(1), thrown: lies).tap == .take(berries(1)))
        #expect(offer(berries(2.2), thrown: lies).tap == .takeSpear)
    }

    /// **Nobody is without one for good.** It can come down where there is no getting at it. But nobody is asked
    /// for another one while they are on their way to theirs.
    @Test func whoeverLeavesTheirsBehindCanMakeAnother() {
        func made(_ far: Double) -> ContextualAction? { offer(thrown: .lies(SIMD2(far, 0))).tap }
        #expect(made(SpearRules.reach + 1) == .make(.spear))
        #expect(made(SpearRules.reach - 1) == nil, "that is as far as they can throw it")
        #expect(offer(carried: .none, thrown: .lies(SIMD2(500, 0))) == Offer(hold: .buildFire))
    }

    /// **What they came for.** It can be had in passing like everything that is taken, and of all that there is the nearest is meant.
    @Test func theMeatOfADeerIsTaken() {
        func prey(_ far: Double) -> Prey { Prey(id: 4, spot: SIMD2(0, far), hasSpear: false) }
        for isStanding in [true, false] { #expect(offer(prey: prey(2), isStanding: isStanding) == Offer(tap: .takeMeat(4))) }
        #expect(offer(prey: prey(ProximityRules.reachDistance + 0.1)) == Offer(hold: .buildFire))
        #expect(offer(berries(1), prey: prey(2)).tap == .take(berries(1)) && offer(berries(2.2), prey: prey(2)).tap == .takeMeat(4))
        #expect(offer(prey: prey(2), carried: Stock(meat: 7)).tap == .takeMeat(4), "there is room for one more piece")
        #expect(offer(prey: prey(2), carried: Stock(meat: 8)).tap == nil, "there is none")
    }

    /// **A crab is taken in passing**, and so is a hare: whoever had to come to a stop for a crab first would never get one. There is meat on it, and that has to go somewhere.
    @Test(arguments: [Catch.crab(2), .hare(2)]) func whatIsCarriedOffWholeIsTaken(_ what: Catch) {
        func one(_ far: Double) -> (what: Catch, spot: SIMD2<Double>) { (what: what, spot: SIMD2(0, far)) }
        for isStanding in [true, false] { #expect(offer(whole: one(2), isStanding: isStanding) == Offer(tap: .takeWhole(what))) }
        #expect(offer(whole: one(ProximityRules.reachDistance + 0.1)) == Offer(hold: .buildFire))
        #expect(offer(berries(1), whole: one(2)).tap == .take(berries(1)))
        #expect(offer(berries(2.2), whole: one(2)).tap == .takeWhole(what))
        #expect(offer(whole: one(2), carried: Stock(meat: 7)).tap == .takeWhole(what), "there is room for a piece")
        #expect(offer(whole: one(2), carried: Stock(meat: 8)).tap == nil, "there is none")
        #expect(offer(whole: one(2), isCutting: true).tap == .stop)
    }

    /// A hare that a spear has hit has no spear in it: that went through, and stands in the ground beside it. Whichever of the two is nearer is had first.
    @Test func theSpearBesideAHareIsAnotherThing() {
        func offered(hare: Double, spear: Double) -> ContextualAction? { offer(whole: (what: .hare(1), spot: SIMD2(0, hare)), thrown: .lies(SIMD2(0, spear))).tap }
        #expect(offered(hare: 1.2, spear: 1.6) == .takeWhole(.hare(1)))
        #expect(offered(hare: 1.6, spear: 1.2) == .takeSpear)
    }

    /// Whoever takes the meat has the spear out of it as well, however near they are to that. Without room for any meat they can still have the spear.
    @Test func whoeverTakesTheMeatHasTheirSpearAgain() {
        let prey = Prey(id: 4, spot: SIMD2(0, 2), hasSpear: true), spear = Belongings.Thrown.lies(SIMD2(0, 1.5))
        #expect(offer(prey: prey, thrown: spear).tap == .takeMeat(4))
        #expect(offer(prey: prey, carried: Stock(meat: 8), thrown: spear).tap == .takeSpear)
        let other = Prey(id: 4, spot: SIMD2(0, 2), hasSpear: false)
        #expect(offer(prey: other, thrown: spear).tap == .takeSpear, "that is another place")
    }

    /// **At a fire whoever is hungry roasts a piece first**, as they eat first at a bush. It has to burn for that, and one that is about to go
    /// out gets its stick before it does.
    @Test func whoeverIsHungryRoastsAPiece() {
        let id = UUID(), burning = hearth(0, 1, id: id), low = hearth(0, 1, id: id, left: FireRules.low / 2), cold = hearth(0, 1, id: id, left: 0), both = Stock(wood: 3, meat: 2)
        #expect(offer(hearths: [burning], carried: both, isHungry: true).tap == .roast(id, .meat))
        #expect(offer(hearths: [burning], carried: Stock(meat: 1), isHungry: true).tap == .roast(id, .meat))
        #expect(offer(hearths: [low], carried: Stock(meat: 1), isHungry: true).tap == .roast(id, .meat), "there is nothing to put on it")
        #expect(offer(hearths: [low], carried: both, isHungry: true).tap == .feed(id, isOut: false))
        #expect(offer(hearths: [cold], carried: both, isHungry: true).tap == .feed(id, isOut: true))
        #expect(offer(hearths: [cold], carried: Stock(meat: 1), isHungry: true).tap == .feed(id, isOut: true), "that is what it wants")
        let half = hearth(0, 1, id: id, left: FireRules.full / 2)
        #expect(offer(hearths: [half], carried: both).tap == .feed(id, isOut: false), "they are not hungry")
        #expect(offer(hearths: [half], carried: Stock(wood: 3), isHungry: true).tap == .feed(id, isOut: false), "they have none")
        #expect(offer(hearths: [burning], carried: Stock(meat: 1)).tap == nil)
        let far = hearth(0, 60)
        #expect(offer(hearths: [burning, far], carried: both, isHungry: true).hold == .putOut(id, isOut: false))
        #expect(offer(hearths: [far], carried: both, isHungry: true).tap == nil, "it is out of reach")
    }

    /// **A sweet potato is roasted like meat, and after it.** What somebody had to run after comes first.
    @Test func aRootIsRoastedWhenThereIsNoMeat() {
        let id = UUID(), burning = hearth(0, 1, id: id)
        #expect(offer(hearths: [burning], carried: Stock(root: 1), isHungry: true).tap == .roast(id, .root))
        #expect(offer(hearths: [burning], carried: Stock(meat: 1, root: 5), isHungry: true).tap == .roast(id, .meat))
        #expect(offer(hearths: [burning], carried: Stock(root: 5)).tap == nil, "they are not hungry")
        #expect(ContextualAction.roast(id, .root).price == Stock(root: 1))
    }

    /// It takes no room, and nothing that there can only be three of.
    @Test func anAxeCanBeMadeWhereNoFireCanBeBuilt() {
        let id = UUID(), enough = Tool.axe.price
        let three = [900.0, 1_000, 1_100].map { hearth($0, 0) }
        #expect(offer(hearths: three, carried: enough, tools: []) == Offer(tap: .make(.axe)))
        // A fire that will hold no more wood wants nothing of their hands.
        #expect(offer(hearths: [hearth(0, 1, id: id), Hearth(elsewhere, left: 300)], carried: enough, tools: []) == Offer(tap: .make(.axe), hold: .putOut(id, isOut: false)))
    }

    @Test func whatIsInReachComesBeforeAnAxe() {
        let id = UUID(), enough = Tool.axe.price
        #expect(offer(berries(2), carried: enough, tools: []) == Offer(tap: .take(berries(2))))
        #expect(offer(hearths: [hearth(0, 1, id: id, left: 300)], carried: enough, tools: []) == Offer(tap: .feed(id, isOut: false)))
    }

    /// Without an axe it is a tree, and says nothing. With one there can still be a fire built beside it.
    @Test func withAnAxeATreeCanBeCutDown() {
        #expect(offer(tree: tree(0, 2)) == Offer(tap: .cutDown(7), hold: .buildFire))
        #expect(offer(tree: tree(0, 2), hearths: [900.0, 1_000, 1_100].map { hearth($0, 0) }) == Offer(tap: .cutDown(7)))
        #expect(offer(tree: tree(0, 2), carried: .none, tools: []) == Offer(hold: .buildFire))
        #expect(offer(tree: tree(0, 2), carried: Tool.axe.price, tools: []) == Offer(tap: .make(.axe), hold: .buildFire))
    }

    /// The same as for everything else that is in reach of them.
    @Test func ofATreeAndSomethingElseTheNearerIsMeant() {
        #expect(offer(berries(1), tree: tree(0, 2)).tap == .take(berries(1)))
        #expect(offer(berries(2), tree: tree(0, 1)).tap == .cutDown(7))
        #expect(offer(dropped: SIMD2(0, 1), tree: tree(0, 2)).tap == .takeBack)
    }

    /// **With every tree that they walk past, the button would come and go.** What takes them a while is
    /// offered to whoever has stopped. A berry can be had in passing.
    @Test func whoeverWalksPastIsNotAsked() {
        #expect(offer(tree: tree(0, 2), isStanding: false) == Offer(hold: .buildFire))
        #expect(offer(carried: Tool.axe.price, tools: [], isStanding: false) == Offer(hold: .buildFire))
        #expect(offer(berries(1), isStanding: false) == Offer(tap: .take(berries(1))))
    }

    /// And nothing else, whatever there is beside it: that is what the button did when they pressed it last.
    @Test func whoeverIsCuttingATreeDownCanStop() {
        #expect(offer(berries(1), tree: tree(0, 2), hearths: [hearth(0, 1, left: 100)], isCutting: true) == Offer(tap: .stop))
        #expect(offer(isStanding: false, isCutting: true) == Offer(tap: .stop), "they are on their way to it")
    }

    // MARK: - Logs

    /// One that lies across in front of them, with its middle there.
    private func log(_ x: Double, _ z: Double) -> LyingLog { LyingLog(name: LogName(tree: 7, n: 1), place: FelledTree.Log(x: x, z: z, yaw: .pi / 2), long: 1.6, thick: 0.13) }
    private let one = LogName(tree: 7, n: 1)

    /// **How far it is to the nearest of it, and not to the middle.** A bush that is nearer than that is what
    /// they came for.
    @Test func aLogIsPickedUpByWhoeverIsAtIt() {
        #expect(offer(log: log(0, 1)) == Offer(tap: .lift(one), hold: .buildFire))
        #expect(offer(log: log(0, 1), carried: .none, tools: []) == Offer(tap: .lift(one), hold: .buildFire), "it takes no axe to carry one")
        #expect(offer(berries(-1.2), log: log(1.5, 0.5)).tap == .lift(one), "the end of it is 0.9 m off")
        #expect(offer(berries(-0.8), log: log(1.5, 0.5)).tap == .take(berries(-0.8)))
        #expect(offer(tree: tree(0, 2), log: log(0, 1)).tap == .lift(one))
        #expect(offer(tree: tree(0, 1), log: log(0, 2)).tap == .cutDown(7))
        #expect(offer(log: log(0, 1), isStanding: false) == Offer(hold: .buildFire), "it takes them a while")
        #expect(offer(log: log(0, 1), isCutting: true) == Offer(tap: .stop))
    }

    /// **With one on their shoulder there is nothing to do but to put it somewhere**, whatever else there is.
    @Test func whoeverHasALogPutsItSomewhere() {
        let id = UUID(), room = FireRules.full - LogRules.seconds
        #expect(loaded() == Offer(tap: .putDown))
        #expect(loaded(hasRoom: false) == .nothing)
        #expect(loaded([hearth(0, 1, id: id, left: room)]) == Offer(tap: .burn(id, isOut: false)))
        #expect(loaded([hearth(0, 1, id: id, left: 0)], hasRoom: false) == Offer(tap: .burn(id, isOut: true)))
        #expect(loaded([hearth(0, 1, id: id, left: room + 1)]) == Offer(tap: .putDown), "all of it goes on or none of it")
        #expect(loaded([hearth(0, ProximityRules.reachDistance, id: id, left: 0)]) == Offer(tap: .burn(id, isOut: true)))
        #expect(loaded([hearth(0, ProximityRules.reachDistance + 0.01, id: id, left: 0)]) == Offer(tap: .putDown))
    }

    /// What there is to be done for somebody with one on their shoulder.
    private func loaded(_ hearths: [Hearth] = [], shelters: [Shelter] = [], hasRoom: Bool = true, hasRoomForAShelter: Bool = false) -> Offer {
        PlacementRules.offer(withLogAtX: 0, z: 0, hearths: hearths, shelters: shelters, hasRoom: hasRoom, hasRoomForAShelter: hasRoomForAShelter)
    }

    // MARK: - Shelters

    /// One whose nearest edge is that far away and right ahead, open toward them, out of so many logs. Ten of them are more than it takes.
    private func shelter(_ away: Double, id: UUID = UUID(), logs: Int = 4) -> Shelter {
        Shelter(id: id, place: Shelter.Place(x: 0, z: away, yaw: .pi), logs: Array(repeating: LogSize(long: 1.53, thick: 0.135), count: logs))
    }

    /// Whoever has a log on their shoulder can begin one with it. Nobody has to: a tap puts it down, or onto a fire, as ever.
    @Test func aLogCanBeTheFirstOfAShelter() {
        let id = UUID()
        #expect(loaded(hasRoomForAShelter: true) == Offer(tap: .putDown, hold: .buildShelter))
        #expect(loaded(hasRoom: false, hasRoomForAShelter: true) == Offer(hold: .buildShelter))
        #expect(loaded([hearth(0, 1, id: id, left: 0)], hasRoomForAShelter: true) == Offer(tap: .burn(id, isOut: true), hold: .buildShelter))
    }

    /// At one that is not done it goes into that, and they do not begin another one beside it.
    @Test func atAShelterThatIsNotDoneTheLogGoesIntoIt() {
        let id = UUID()
        for logs in 1...6 { #expect(loaded(shelters: [shelter(2, id: id, logs: logs)], hasRoomForAShelter: true) == Offer(tap: .placeLog(id))) }
        #expect(loaded(shelters: [shelter(2, id: id)], hasRoom: false) == Offer(tap: .placeLog(id)))
        #expect(shelter(2, logs: 10).isDone && loaded(shelters: [shelter(2, logs: 10)]) == Offer(tap: .putDown))
        #expect(loaded(shelters: [shelter(ProximityRules.reachDistance, id: id)]) == Offer(tap: .placeLog(id)))
        #expect(loaded(shelters: [shelter(ProximityRules.reachDistance + 0.01, id: id)], hasRoomForAShelter: true) == Offer(tap: .putDown, hold: .buildShelter))
        // One that nobody knows yet how far it is, there is nothing to be done with.
        #expect(loaded(shelters: [shelter(2, logs: 0)]) == Offer(tap: .putDown))
    }

    /// Of a fire and a shelter the nearer one is meant, and that is measured to where it begins.
    @Test func ofAFireAndAShelterTheNearerIsMeant() {
        let fire = UUID(), id = UUID()
        #expect(loaded([hearth(0, -1.5, id: fire, left: 0)], shelters: [shelter(1.2, id: id)]) == Offer(tap: .placeLog(id)))
        #expect(loaded([hearth(0, -1.1, id: fire, left: 0)], shelters: [shelter(1.2, id: id)]) == Offer(tap: .burn(fire, isOut: true)))
        // With no log on their shoulder they put out the one, or take the other apart.
        let fires = [hearth(0, -1.5, id: fire), Hearth(elsewhere, left: 0)]
        #expect(offer(hearths: fires, shelters: [shelter(1.2, id: id)], carried: .none) == Offer(hold: .takeLog(id)))
        #expect(offer(hearths: fires, shelters: [shelter(1.8, id: id)], carried: .none) == Offer(hold: .putOut(fire, isOut: false)))
    }

    /// **What was built can be taken apart again,** done or not, by whoever looks at it. Whoever turns their back on it wants a
    /// fire in front of it.
    @Test func aLogCanBeTakenOutOfAShelter() {
        let id = UUID(), behind = Shelter(id: id, place: Shelter.Place(x: 0, z: -0.6, yaw: 0), logs: shelter(1).logs)
        for logs in [1, 4] { #expect(offer(shelters: [shelter(2, id: id, logs: logs)]) == Offer(hold: .takeLog(id))) }
        // One that nobody knows yet what it is made of, there is nothing to be done with.
        #expect(offer(shelters: [shelter(2, id: id, logs: 0)]) == .nothing)
        #expect(offer(shelters: [shelter(ProximityRules.reachDistance + 0.01, id: id)]) == .nothing, "there is no room for a fire that near to it")
        #expect(offer(shelters: [behind]) == Offer(hold: .buildFire))
        // What can be taken comes first, as everywhere.
        #expect(offer(berries(1), shelters: [shelter(0.8, id: id)]).tap == .take(berries(1)))
        #expect(offer(tree: tree(1, 0), shelters: [shelter(2, id: id)]) == Offer(tap: .cutDown(7), hold: .takeLog(id)))
    }

    /// **One that is done is there to be slept in,** by whoever looks at it, at any hour: a button that was not there could not say why not.
    /// It is one of the things that can be had, and of those the nearest is meant.
    @Test func whatIsDoneCanBeSleptIn() {
        let id = UUID(), fire = UUID(), done = shelter(2, id: id, logs: 10), behind = Shelter(id: id, place: Shelter.Place(x: 0, z: -0.6, yaw: 0), logs: done.logs)
        #expect(done.isDone && offer(shelters: [done]) == Offer(tap: .sleep(id), hold: .takeLog(id)))
        #expect(offer(shelters: [behind]).tap == nil)
        #expect(offer(berries(1), shelters: [shelter(0.8, id: id, logs: 10)]) == Offer(tap: .sleep(id), hold: .takeLog(id)))
        #expect(offer(berries(1), shelters: [shelter(1.2, id: id, logs: 10)]).tap == .take(berries(1)))
        // The fire in front of it, and they between the two.
        func between(_ away: Double, left: Double) -> Offer { offer(hearths: [hearth(0, -1, id: fire, left: left)], shelters: [shelter(away, id: id, logs: 10)]) }
        #expect(between(0.9, left: 10) == Offer(tap: .sleep(id), hold: .takeLog(id)))
        #expect(between(1.1, left: 10).tap == .feed(fire, isOut: false))
        #expect(between(1.1, left: FireRules.full).tap == .sleep(id), "there is nothing to be done for one that will hold no more")
        // With a log on their shoulder they do not go to bed.
        #expect(loaded(shelters: [done]) == Offer(tap: .putDown))
    }

    /// A fire warms whoever is in it from in front of it, and not from under it.
    @Test func noFireIsBuiltInAShelter() {
        /// - Parameter edge: how far beyond the spot its open side is.
        func canBuild(before edge: Double, openTo yaw: Double) -> Bool {
            let spot = BuildSpot(x: 0, z: BuildSpot.ahead, height: 10)
            return PlacementRules.canBuild(at: spot, seaLevel: 0, fires: [], shelters: [Shelter(id: UUID(), place: Shelter.Place(x: 0, z: spot.z + edge, yaw: yaw), logs: [])])
        }
        let near = ShelterRules.toAFire
        #expect(canBuild(before: near + 0.01, openTo: .pi) && canBuild(before: -near - 0.01, openTo: 0))
        #expect(!canBuild(before: near - 0.01, openTo: .pi) && !canBuild(before: -near + 0.01, openTo: 0))
        #expect(!canBuild(before: Shelter.deep / 2, openTo: 0), "in the middle of it")
    }

    // MARK: - What each verb is

    /// **What is taken or given is a tap, what is changed is held.** Three fires are all
    /// there will ever be, and putting one out is the only thing here that takes something
    /// away.
    @Test func onlyWhatChangesTheIslandHasToBeHeld() {
        let id = UUID()
        #expect([ContextualAction.buildFire, .putOut(id, isOut: false), .putOut(id, isOut: true)].allSatisfy { $0.isHeld })
        #expect([ContextualAction.buildShelter, .takeLog(id), .level].allSatisfy { $0.isHeld })
        #expect(![ContextualAction.take(berries(0)), .takeBack, .feed(id, isOut: false), .feed(id, isOut: true), .make(.axe), .cutDown(7), .stop, .lift(one), .putDown, .burn(id, isOut: false), .placeLog(id), .sleep(id), .getUp].contains { $0.isHeld })
        #expect(![ContextualAction.make(.spear), .make(.spade), .takeSpear, .takeMeat(4), .takeWhole(.crab(2)), .roast(id, .meat)].contains { $0.isHeld || $0.waits })
        // Whoever leans on that button has something else in mind than a hole.
        #expect(!ContextualAction.dig.isHeld && ContextualAction.dig.waits)
    }

    /// Asked by the button, which shows it, and by the engine, which takes it.
    @Test func everyVerbKnowsWhatItTakes() {
        let id = UUID()
        #expect(ContextualAction.buildFire.price == FireRules.price)
        #expect(ContextualAction.feed(id, isOut: true).price == Stock(wood: 1))
        #expect(ContextualAction.make(.axe).price == Stock(wood: 2, stone: 1))
        #expect(ContextualAction.make(.spear).price == Stock(wood: 3, stone: 1) && ContextualAction.takeSpear.price == .none)
        #expect(ContextualAction.make(.spade).price == Stock(wood: 2, stone: 2))
        #expect(ContextualAction.roast(id, .meat).price == Stock(meat: 1) && ContextualAction.takeMeat(4).price == .none && ContextualAction.takeWhole(.crab(2)).price == .none)
        #expect([ContextualAction.take(berries(0)), .takeBack, .putOut(id, isOut: false), .cutDown(7), .stop, .lift(one), .putDown, .burn(id, isOut: false), .buildShelter, .placeLog(id), .takeLog(id), .sleep(id), .getUp].allSatisfy { $0.price == .none })
    }
}
