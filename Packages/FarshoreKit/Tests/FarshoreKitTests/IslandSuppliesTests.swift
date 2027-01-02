import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// Carrying things off, what a fire costs and how long it burns, from the button to the store
/// and back.
///
/// How much can be carried, what a stick is good for and what is in reach have their own
/// suites. This one is about who is asked, and what is written down.
@MainActor
@Suite(.fewAtATime)
struct IslandSuppliesTests: DrivesAnIsland {
    private let renderer = SCNRenderer(device: nil, options: nil)

    /// One that lies there with nothing else in reach of it.
    private func lying(_ supply: Supply, on terrain: Terrain) throws -> ForagePoint {
        let all = forage(on: terrain)
        return try #require(all.first { point in
            point.supply == supply && !all.contains { $0.id != point.id && hypot($0.x - point.x, $0.z - point.z) <= ProximityRules.reachDistance }
        })
    }

    /// Stands there, lets a frame see them stand there, asks, and lets the next frame answer.
    private func ask(_ request: IslandEngine.Request, of engine: IslandEngine, atX x: Double, z: Double, on terrain: Terrain, frame: TimeInterval) {
        engine.player.place(x: x, z: z, on: terrain)
        engine.renderer(renderer, updateAtTime: frame)
        engine.ask(request)
        engine.renderer(renderer, updateAtTime: frame + 0.1)
    }

    /// So many seconds of the day, somewhere else.
    private func pass(_ seconds: Double, for engine: IslandEngine) {
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: seconds, isNight: false, now: Date())
    }

    private func die(_ engine: IslandEngine, frame: TimeInterval) {
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        engine.renderer(renderer, updateAtTime: frame)
    }

    // MARK: - Picking up

    @Test(arguments: [Supply.wood, .stone]) func whatIsPickedUpIsTheirsFromThenOn(_ supply: Supply) throws {
        let terrain = try island(), camp = try camp(with: .none), thing = try lying(supply, on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        ask(.take(thing), of: engine, atX: thing.x, z: thing.z, on: terrain, frame: 1)
        #expect(engine.driver.belongings.carried == .one(supply))
        // As soon as their hands are there. With nobody to be seen that is the next frame.
        engine.renderer(renderer, updateAtTime: 1.2)
        #expect(engine.forageNodes.isHidden(id: thing.id) == true)
        #expect(try camp.stock() == .one(supply))
        // The app is closed, and opened again tomorrow.
        #expect(makeEngine(terrain, camp: camp).driver.belongings.carried == .one(supply))
    }

    /// It is not in the store, so they do not have it, and it lies where it lay. They can try
    /// again. Twice, because the clean-ups that were tried first for a refused write worked
    /// once and then stopped.
    @Test func whatCannotBeWrittenDownStaysWhereItIs() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z), stick = try lying(.wood, on: terrain)
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false)
        let had = engine.driver.belongings.carried
        #expect(had == Stock(wood: 5, stone: 5))
        for attempt in 1...2 {
            ask(.take(stick), of: engine, atX: stick.x, z: stick.z, on: terrain, frame: Double(attempt * 10))
            #expect(engine.driver.belongings.carried == had)
            #expect(engine.forageNodes.isHidden(id: stick.id) == false && engine.driver.offer == stick)
            #expect(try camp.store.stock(worldID: camp.worldID) == had)
        }
    }

    /// The button has nothing to say about it, and the game is told why.
    @Test func whoeverHasTheirHandsFullLeavesItLying() async throws {
        let terrain = try island(), heard = Heard(), camp = try camp(with: Stock(wood: PackRules.most))
        let stick = try lying(.wood, on: terrain), stone = try lying(.stone, on: terrain)
        let engine = makeEngine(terrain, camp: camp, heard: heard)
        ask(.take(stick), of: engine, atX: stick.x, z: stick.z, on: terrain, frame: 1)
        await landed()
        #expect(heard.last.noRoomFor == .wood && heard.last.offer.tap == nil)
        #expect(try camp.stock() == Stock(wood: PackRules.most))
        #expect(engine.forageNodes.isHidden(id: stick.id) == false)

        ask(.take(stone), of: engine, atX: stone.x, z: stone.z, on: terrain, frame: 2)
        await landed()
        #expect(heard.last.noRoomFor == nil)
        #expect(heard.last.carried == Stock(wood: PackRules.most, stone: 1))
    }

    /// They went past it. That was not a question, and is not answered.
    @Test func whoeverWalksPastWithTheirHandsFullIsNotTold() async throws {
        let terrain = try island(), heard = Heard(), stick = try lying(.wood, on: terrain)
        let engine = makeEngine(terrain, camp: try camp(with: Stock(wood: PackRules.most)), heard: heard)
        engine.renderer(renderer, updateAtTime: 1)
        engine.player.place(x: stick.x, z: stick.z - 1.5, facing: 0, on: terrain)
        engine.write { $0.heading = 0; $0.input = SIMD2(0, 0.5) }
        // It is only told what has changed, so the last it has heard is how things are.
        for time in [1.05, 1.35, 1.65] {
            run(engine, for: 0.27, from: time, renderer: renderer)
            await landed()
            #expect(engine.driver.noRoomFor == .wood, "or this proves nothing")
            #expect(heard.last.noRoomFor == nil, "at \(time)")
        }
        engine.write { $0.input = .zero }
        run(engine, for: 1, from: 2.05, renderer: renderer)
        await landed()
        #expect(heard.last.noRoomFor == .wood, "and now it is one")
    }

    /// Two phones can use the last of it before they hear of each other. What is picked up then
    /// makes up for it first.
    @Test func whoeverHasUsedTooMuchHasNothing() throws {
        let terrain = try island(), camp = try camp(with: .none), stick = try lying(.wood, on: terrain)
        try camp.store.spend(Stock(wood: 1), worldID: camp.worldID, now: Date())
        let engine = makeEngine(terrain, camp: camp), home = try #require(engine.fires.first)
        #expect(engine.driver.belongings.carried == .none)
        pass(200, for: engine)
        ask(.feed(home.id), of: engine, atX: home.x + 1.5, z: home.z, on: terrain, frame: 1)
        #expect(try camp.stock() == Stock(wood: -1))
        ask(.take(stick), of: engine, atX: stick.x, z: stick.z, on: terrain, frame: 2)
        #expect(try camp.stock() == .none && engine.driver.belongings.carried == .none)
    }

    // MARK: - What a fire costs

    @Test func aFireTakesWhatItIsBuiltOf() throws {
        let terrain = try island(), camp = try camp(with: FireRules.price + .one(.wood)), spots = spots(on: terrain)
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spots[0], on: terrain, renderer: renderer, frame: 1)
        #expect(engine.fires.count == 2)
        #expect(try camp.stock() == .one(.wood) && engine.driver.belongings.carried == .one(.wood))
        // There is not enough left for another.
        tapBuild(engine, at: spots[1], on: terrain, renderer: renderer, frame: 10)
        #expect(engine.fires.count == 2)
        #expect(try camp.live().count == 2 && camp.stock() == .one(.wood))
    }

    /// **One stone too few is too few**, and the button is there all the same: with none they
    /// could not find out what is missing.
    @Test(arguments: [Supply.wood, .stone]) func nothingIsBuiltOfTooLittle(_ missing: Supply) async throws {
        let terrain = try island(), heard = Heard(), had = FireRules.price - .one(missing), camp = try camp(with: had)
        let engine = makeEngine(terrain, camp: camp, heard: heard)
        tapBuild(engine, at: spots(on: terrain)[0], on: terrain, renderer: renderer, frame: 1)
        await landed()
        #expect(engine.fires.count == 1 && engine.placementNodes.childNodes.count == 1)
        #expect(try camp.rows().count == 1 && camp.stock() == had)
        #expect(engine.driver.belongings.carried == had)
        #expect(heard.last.offer == Offer(hold: .buildFire))
    }

    @Test func aFireThatCannotBeSavedCostsNothing() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z), spot = spots(on: terrain)[0]
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false)
        for attempt in 1...2 {
            tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: Double(attempt * 10))
            #expect(engine.fires.count == 1 && engine.driver.belongings.carried == Stock(wood: 5, stone: 5))
            #expect(try camp.store.stock(worldID: camp.worldID) == Stock(wood: 5, stone: 5))
        }
    }

    /// The wood is burnt, and the stones are as good as they were: as many of them as there is
    /// room for.
    @Test(arguments: [(had: 0, back: 5), (6, 2), (8, 0)]) func theStonesOfAFireComeBack(had: Int, back: Int) throws {
        let terrain = try island(), camp = try camp(with: FireRules.price + Stock(wood: 1, stone: had)), spot = spots(on: terrain)[0]
        let engine = makeEngine(terrain, camp: camp)
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let built = try #require(engine.fires.last)
        #expect(engine.driver.belongings.carried == Stock(wood: 1, stone: had))
        tapPutOut(engine, fire: built.id, at: spot, on: terrain, renderer: renderer, frame: 10)
        #expect(engine.fires.count == 1)
        #expect(engine.driver.belongings.carried == Stock(wood: 1, stone: had + back))
        #expect(try camp.stock() == Stock(wood: 1, stone: had + back))
    }

    // MARK: - Keeping one going

    @Test func aStickKeepsAFireGoing() throws {
        let terrain = try island(), camp = try camp(with: Stock(wood: 2)), engine = makeEngine(terrain, camp: camp), home = try #require(engine.fires.first)
        // It is full to begin with, and nobody wastes a stick on it.
        ask(.feed(home.id), of: engine, atX: home.x + 1.5, z: home.z, on: terrain, frame: 1)
        #expect(try camp.stock().wood == 2)

        pass(500, for: engine)
        let left = try #require(engine.driver.hearths.first).left
        ask(.feed(home.id), of: engine, atX: home.x + 1.5, z: home.z, on: terrain, frame: 2)
        #expect(abs(try #require(engine.driver.hearths.first).left - left - FireRules.secondsPerStick) < 0.3)
        #expect(try camp.stock().wood == 1 && engine.driver.belongings.carried.wood == 1)
    }

    @Test func aStickThatCannotBeWrittenDownIsNotBurnt() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z)
        let engine = IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false), home = try #require(engine.fires.first)
        pass(500, for: engine)
        for attempt in 1...2 {
            let left = try #require(engine.driver.hearths.first).left
            ask(.feed(home.id), of: engine, atX: home.x + 1.5, z: home.z, on: terrain, frame: Double(attempt * 10))
            #expect(try #require(engine.driver.hearths.first).left <= left && engine.driver.belongings.carried.wood == 5)
        }
    }

    /// The button was labelled from the frame they saw. By the time the tap is dealt with they
    /// are at another fire, which would take a stick as well.
    @Test func theStickGoesOnTheFireThatWasTapped() throws {
        let terrain = try island(), camp = try camp(), engine = makeEngine(terrain, camp: camp), spot = spots(on: terrain)[0]
        tapBuild(engine, at: spot, on: terrain, renderer: renderer, frame: 1)
        let home = try #require(engine.fires.first), built = try #require(engine.fires.last), wood = try camp.stock().wood
        pass(200, for: engine)
        engine.player.place(x: built.x + 1.5, z: built.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 10)
        engine.ask(.feed(built.id))
        engine.player.place(x: home.x + 1.5, z: home.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 10.1)
        #expect(try camp.stock().wood == wood)
        #expect(PlacementRules.fireToFeed(atX: home.x + 1.5, z: home.z, hearths: engine.driver.hearths, carried: Stock(wood: 1))?.fire == home, "it would have taken it")
    }

    /// **Nothing that was built is ever lost.** One that has burnt out lies there cold and
    /// dark, and a stick is all it wants.
    @Test func aFireThatHasBurntOutIsLitAgainWithAStick() async throws {
        let terrain = try island(), heard = Heard(), camp = try camp(with: Stock(wood: 1)), engine = makeEngine(terrain, camp: camp, heard: heard)
        let home = try #require(engine.fires.first)
        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.placementNodes.lights.count == 1)
        pass(FireRules.full, for: engine)
        engine.player.place(x: home.x + 1.5, z: home.z, on: terrain)
        // The last flames take a moment to die.
        run(engine, for: 4, from: 2, renderer: renderer)
        await landed()
        #expect(engine.placementNodes.isPresent(id: home.id) && engine.placementNodes.lights.isEmpty)
        #expect(heard.last.offer == Offer(tap: .feed(home.id, isOut: true)))
        let cold = engine.driver.state.warmth
        engine.renderer(renderer, updateAtTime: 6.1)
        #expect(engine.driver.state.warmth < cold)

        engine.ask(.feed(home.id))
        run(engine, for: 3, from: 6.2, renderer: renderer)
        #expect(engine.placementNodes.lights.count == 1 && engine.driver.state.warmth > cold)
        #expect(try camp.stock() == .none)
    }

    /// F3: nothing on the island goes on without them. Not behind the title, and not while the
    /// phone is in a pocket.
    @Test func noFireBurnsDownWhileNobodyIsPlaying() throws {
        let terrain = try island(), engine = makeEngine(terrain, camp: try camp(), opening: .title)
        func left() throws -> Double { try #require(engine.driver.hearths.first).left }
        run(engine, for: 5, from: 1, renderer: renderer)
        #expect(try left() == FireRules.full)

        engine.write { $0.framing = .follow; $0.glide = 0 }
        run(engine, for: 2, from: 6.1, renderer: renderer)
        #expect(abs(try left() - (FireRules.full - 2)) < 0.3)
        engine.renderer(renderer, updateAtTime: 5_000)
        #expect(try left() > FireRules.full - 3)

        // It is their own fire that the title shows, and the title is another evening.
        pass(FireRules.full, for: engine)
        engine.write { $0.framing = .title; $0.glide = 0 }
        run(engine, for: 1, from: 5_001, renderer: renderer)
        #expect(try left() == FireRules.full && engine.placementNodes.lights.count == 1)
    }

    // MARK: - Going out

    /// **What they had lies where they fell**, and nothing is taken from them: the store has
    /// not heard of it. Until they have been back for it, it is not theirs to use.
    @Test func whoeverGoesOutLeavesTheirThingsThere() async throws {
        let terrain = try island(), heard = Heard(), had = Stock(wood: 5, stone: 6), camp = try camp(with: had), spots = spots(on: terrain)
        let engine = makeEngine(terrain, camp: camp, heard: heard)
        engine.player.place(x: spots[0].x, z: spots[0].z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        die(engine, frame: 1.1)
        #expect(engine.driver.belongings.dropped == Dropped(x: engine.player.worldX, z: engine.player.worldZ, stock: had))
        engine.ask(.wake)
        engine.renderer(renderer, updateAtTime: 2)
        await landed()
        #expect(isBeside(terrain.landing.x, terrain.landing.z, engine.player))
        #expect(engine.driver.belongings.carried == .none && heard.last.hasDropped)
        #expect(try camp.stock() == had)

        tapBuild(engine, at: spots[1], on: terrain, renderer: renderer, frame: 3)
        #expect(engine.fires.count == 1)
        // From here it is out of reach, whatever was on the button a moment ago.
        engine.ask(.takeBack)
        engine.renderer(renderer, updateAtTime: 4)
        #expect(engine.driver.belongings.carried == .none)

        engine.player.place(x: spots[0].x + 1, z: spots[0].z, on: terrain)
        engine.renderer(renderer, updateAtTime: 5)
        await landed()
        #expect(heard.last.offer.tap == .takeBack && heard.last.carried == .none)
        engine.ask(.takeBack)
        engine.renderer(renderer, updateAtTime: 6)
        await landed()
        #expect(heard.last.carried == had && heard.last.offer.tap != .takeBack && !heard.last.hasDropped)
        #expect(try camp.stock() == had && engine.driver.belongings.dropped == nil)
    }

    /// **It is on their back until they wake.** While the screen goes dark they lie there with
    /// it, and nobody sees it get from their back to the ground.
    @Test func itLiesThereOnceTheyAreSomewhereElse() throws {
        let terrain = try island(), had = Stock(wood: 5, stone: 6), engine = makeEngine(terrain, camp: try camp(with: had), isDressed: true)
        engine.player.place(x: terrain.landing.x + 30, z: terrain.landing.z, on: terrain)
        // The first pictures have all of it there can be in them, so that none of it is new later.
        engine.renderer(renderer, updateAtTime: 1)
        let harness = try #require(engine.player.person?.harness)
        #expect(harness.shown == Stock(wood: PackRules.most, stone: PackRules.most, meat: PackRules.most, fish: PackRules.most, root: PackRules.most))
        #expect(!harness.spit.isHidden && !harness.meat.isHidden, "what they roast is new the first time")
        for frame in 1...IslandEngine.framesUnseen + 1 { engine.renderer(renderer, updateAtTime: 1 + Double(frame) / 30) }
        #expect(harness.shown == had && engine.heap.lying == nil && harness.spit.isHidden && harness.meat.isHidden)
        die(engine, frame: 2)
        engine.renderer(renderer, updateAtTime: 2.1)
        #expect(harness.shown == had && engine.heap.lying == nil && engine.heap.isHidden)
        engine.ask(.wake)
        for frame in 0..<3 { engine.renderer(renderer, updateAtTime: 3 + Double(frame) / 30) }
        #expect(harness.shown == .none)
        #expect(engine.heap.lying == engine.driver.belongings.dropped && !engine.heap.isHidden)
        // On the title there is nobody it could belong to.
        engine.write { $0.framing = .title; $0.glide = 0 }
        engine.renderer(renderer, updateAtTime: 4)
        #expect(engine.heap.isHidden)
    }

    /// A session is all that going out ever costs (F3).
    @Test func theNextSessionBeginsWithAllOfItOnTheirBack() throws {
        let terrain = try island(), had = Stock(wood: 5, stone: 6), engine = makeEngine(terrain, camp: try camp(with: had))
        engine.player.place(x: terrain.landing.x + 30, z: terrain.landing.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        die(engine, frame: 1.1)
        #expect(engine.driver.belongings.carried == .none)
        engine.write { $0.framing = .title; $0.glide = 0 }
        engine.renderer(renderer, updateAtTime: 2)
        // Already on the title, or it would come onto their back when the camera gets to them.
        #expect(engine.driver.belongings.carried == had && engine.driver.belongings.dropped == nil)
        engine.write { $0.framing = .follow; $0.glide = 0 }
        engine.renderer(renderer, updateAtTime: 3)
        #expect(engine.driver.belongings.carried == had && engine.driver.belongings.dropped == nil)
    }

    /// It was dark, and they did not choose the place. Until they have been back for it there is a
    /// sign over it.
    @Test func aSignHangsOverWhatTheyLeft() throws {
        let terrain = try island(), had = Stock(wood: 5, stone: 6), engine = makeEngine(terrain, camp: try camp(with: had)), spot = spots(on: terrain)[0]
        let sign = try #require(engine.scene.rootNode.childNodes.lazy.compactMap { $0 as? Marks }.first).sign
        engine.player.place(x: spot.x, z: spot.z, on: terrain)
        run(engine, for: 1, from: 1, renderer: renderer)
        #expect(sign.opacity < 0.01)
        die(engine, frame: 2.1)
        engine.ask(.wake)
        run(engine, for: 1, from: 2.2, renderer: renderer)
        #expect(sign.opacity > 0.8)
        #expect(simd_distance(SIMD2(Double(sign.simdPosition.x), Double(sign.simdPosition.z)), SIMD2(spot.x, spot.z)) < 0.01)
        engine.player.place(x: spot.x + 1, z: spot.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 3.3)
        engine.ask(.takeBack)
        run(engine, for: 1.5, from: 3.4, renderer: renderer)
        #expect(sign.opacity < 0.01)
    }

    /// **A tap that was on its way as they went out comes too late.** With a mouthful of water in
    /// them the rules had them back, and nobody was told that they had been gone: they would have
    /// lain there for good.
    @Test func whoHasGoneOutTakesNothing() throws {
        let terrain = try island(), engine = makeEngine(terrain, camp: try camp()), spring = try #require(forage(on: terrain).first { $0.kind == .spring })
        engine.player.place(x: spring.x + 1.5, z: spring.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 1)
        #expect(engine.driver.offer == spring)
        // Of thirst, and of nothing else.
        pass(SessionClock.dayLength * 2 + 1, for: engine)
        #expect(engine.driver.state.isDead && engine.driver.state.food > 0.3 && engine.driver.state.warmth > 0.3)
        for frame in [1.1, 1.2, 1.3] {
            engine.ask(.take(spring))
            engine.renderer(renderer, updateAtTime: frame)
            #expect(engine.driver.state.isDead && engine.player.errands.isEmpty, "at \(frame)")
        }
    }

    // MARK: - What the game is told

    /// Of the fire they are at, and no other: it is about one they can do something for.
    @Test func theGameIsToldWhenTheirFireWantsWood() async throws {
        let terrain = try island(), heard = Heard(), engine = makeEngine(terrain, camp: try camp(with: Stock(wood: 1)), heard: heard)
        let home = try #require(engine.fires.first)
        var frame = 1.0
        func isLow(_ away: Double) async -> Bool {
            engine.player.place(x: home.x + away, z: home.z, on: terrain)
            engine.renderer(renderer, updateAtTime: frame)
            frame += 1
            await landed()
            return heard.last.isFireLow
        }
        #expect(await !isLow(2))
        #expect(heard.last.carried == Stock(wood: 1))
        pass(FireRules.full - FireRules.low + 1, for: engine)
        #expect(await isLow(2))
        #expect(await isLow(ProximityRules.fireWarmthRadius - 0.5))
        #expect(await !isLow(ProximityRules.fireWarmthRadius + 3))
        pass(FireRules.low, for: engine)
        #expect(await isLow(2), "and all the more when it is out")
    }

    /// **No store: nothing is kept, and nothing is refused that needs no keeping.** They can
    /// still carry wood to the one fire there is.
    @Test func withoutAStoreTheFireCanStillBeFed() async throws {
        let terrain = try island(), heard = Heard(), stick = try lying(.wood, on: terrain)
        let engine = IslandEngine(terrain: terrain, store: nil, worldID: nil, isDressed: false) { heard.hear($0) }
        let home = try #require(engine.fires.first)
        pass(500, for: engine)
        ask(.take(stick), of: engine, atX: stick.x, z: stick.z, on: terrain, frame: 1)
        #expect(engine.driver.belongings.carried == .one(.wood))
        let left = try #require(engine.driver.hearths.first).left
        engine.player.place(x: home.x + 1.5, z: home.z, on: terrain)
        engine.renderer(renderer, updateAtTime: 2)
        await landed()
        #expect(heard.last.offer == Offer(tap: .feed(home.id, isOut: false)))
        engine.ask(.feed(home.id))
        engine.renderer(renderer, updateAtTime: 2.1)
        #expect(try #require(engine.driver.hearths.first).left > left && engine.driver.belongings.carried == .none)
    }
}
