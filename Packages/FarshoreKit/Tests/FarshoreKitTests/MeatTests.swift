import Foundation
import SceneKit
import SwiftData
import simd
import Testing
@testable import FarshoreKit

/// From a deer that lies there to the meat on their back, on the real island.
///
/// What there is to be had from one, and what that is good for, is tested in `SuppliesTests` and `PlacementRulesTests`.
@MainActor
@Suite(.fewAtATime)
struct MeatTests: DrivesAnIsland {
    /// How far a hand is from the middle of its trunk, across the ground, and how high over that.
    private func hands(_ hunt: Hunt, on trunk: Deer.Trunk) -> [(off: Double, high: Double)] {
        hunt.isle.palms.map { palm in
            let at = SIMD2(Double(palm.x), Double(palm.z)), off = at - trunk.middle, along = min(max(simd_dot(off, trunk.along), -Deer.Trunk.half), Deer.Trunk.half)
            return (simd_length(off - trunk.along * along), Double(palm.y) - hunt.isle.terrain.height(atX: at.x, z: at.y))
        }
    }

    /// **They get down beside it with their hands on its side, it gets dark, and when there is something to be seen again it is gone.** What there is of
    /// it is in their sack then, and their spear is on their back. As long as anybody can see something nothing changes.
    @Test(arguments: 0..<4) func theyTakeTheMeat(side: Int) async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill(from: side), body = try #require(engine.fauna.nodes?.body(of: deer.id)).node
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeMeat(deer.id) && !body.isHidden)
        let light = engine.marks.glint, over = SIMD2(Double(light.simdPosition.x), Double(light.simdPosition.z))
        #expect(light.opacity > 0.5 && simd_distance(over, deer.trunk.nearest(to: over)) < 0.25, "nothing shows which one is meant")
        engine.ask(.takeMeat(deer.id))
        isle.frame()
        await landed()
        #expect(hunt.deer.count == 1 && engine.driver.belongings.carried == .none && hunt.lies != nil && hunt.heard.last.offer == .nothing, "it is theirs before they are there")
        func look() -> [Bool] { [body.isHidden, hunt.spear.isHidden, !isle.harness.spear.isHidden, engine.driver.belongings.carried == Stock(meat: MeatRules.pieces)] }
        let before = look(), near = isle.wait(5) { engine.blink != nil }
        #expect(near != nil && before == [false, false, false, false])
        for hand in hands(hunt, on: deer.trunk) { #expect(hand.off < 0.2 && (0.15...0.4).contains(hand.high), "\(hand)") }
        var last = before, changes: [(what: [Bool], dark: Double)] = [], darkest = 0.0
        #expect(isle.wait(3) {
            let now = look()
            if now != last { changes.append((now, engine.blink?.dark ?? 0)) }
            (last, darkest) = (now, max(darkest, engine.blink?.dark ?? 0))
            return engine.blink == nil
        } != nil)
        #expect(darkest == 1 && changes.map(\.what) == [[true, true, true, true]] && changes.first?.dark == 1, "\(changes)")
        #expect(isle.wait(2) { hunt.player.errands.isEmpty && hunt.player.person?.isBusy != true } != nil, "they stay down there")
        await landed()
        #expect(hunt.deer.isEmpty && hunt.thrown == nil && hunt.heard.last.offer.tap == nil && hunt.heard.last.carried.meat == MeatRules.pieces && hunt.heard.last.aim == .atHand)
        let kept = try #require(hunt.camp)
        #expect(try kept.stock().meat == MeatRules.pieces)
        #expect(try Array(kept.store.takenDeer(worldID: kept.worldID).keys) == [deer.id])
    }

    /// The player chooses who they are while somebody gets down beside it, or has their hands on it already: whoever comes instead takes it.
    @Test(arguments: [false, true]) func whoComesInsteadOfThemTakesIt(isAtIt: Bool) async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill()
        await landed()
        engine.ask(.takeMeat(deer.id))
        try #require(isle.wait(5) { isAtIt ? engine.blink != nil : hunt.player.errands.first?.isBegun == true } != nil)
        try #require(hunt.player.errands.first?.isReached == isAtIt, "or this proves nothing")
        hunt.player.wear(try #require(Person(.man, in: .module)))
        #expect(isle.wait(8) { engine.driver.belongings.carried.meat == MeatRules.pieces && hunt.player.errands.isEmpty } != nil, "they never get it")
        await landed()
        #expect(hunt.deer.isEmpty && hunt.thrown == nil && hunt.heard.last.aim == .atHand)
    }

    /// Their spear is in another one: that stays there, and the spear with it.
    @Test func whoTakesOneLeavesTheirSpearInTheOther() async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(9, from: 2)
        try hunt.aim { SpearRules.middle(of: hunt.deer[0], on: isle.terrain) }
        engine.ask(.letGo)
        try #require(isle.wait(5) { hunt.lies != nil } != nil)
        engine.fauna.strike(hunt.deer[1].id, from: isle.place)
        try #require(isle.wait(3) { hunt.deer[0].isDown && hunt.deer[1].isDown } != nil)
        let first = hunt.deer[0], other = hunt.deer[1], beside = other.trunk.middle + simd_normalize(other.trunk.middle - first.trunk.middle) * 1.4
        hunt.player.place(x: beside.x, z: beside.y, facing: 0, on: isle.terrain)
        isle.wait(0.3) { false }
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeMeat(other.id))
        engine.ask(.takeMeat(other.id))
        try #require(isle.wait(8) { hunt.deer.count == 1 && hunt.player.errands.isEmpty } != nil, "they never got it")
        #expect(hunt.deer.map(\.id) == [first.id] && hunt.lies != nil && !hunt.spear.isHidden && isle.harness.spear.isHidden)
    }

    /// Whoever leaves for the title in the middle of it finds it as it was. Nothing is dark there any more, all at once.
    @Test func whoLeavesInTheMiddleOfItIsNotInTheDark() throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill()
        engine.ask(.takeMeat(deer.id))
        try #require(isle.wait(5) { (engine.blink?.dark ?? 0) > 0.5 } != nil)
        engine.write { ($0.framing, $0.glide) = (.title, 0) }
        isle.wait(0.1) { false }
        #expect(engine.blink == nil && engine.driver.belongings.carried == .none)
    }

    /// Whoever is told that it is dark for a moment does not get a card to read just then.
    @Test func thatItIsDarkIsSaid() async throws {
        let hunt = try hunt(with: .none), deer = try hunt.kill()
        await landed()
        #expect(!hunt.heard.last.isDim)
        hunt.engine.ask(.takeMeat(deer.id))
        try #require(hunt.isle.wait(5) { hunt.engine.blink != nil } != nil)
        await landed()
        #expect(hunt.heard.last.isDim)
        try #require(hunt.isle.wait(3) { hunt.engine.blink == nil } != nil)
        await landed()
        #expect(!hunt.heard.last.isDim)
    }

    /// **Whoever walks off has not taken it**, on the way there as little as when it begins to get dark: it lies there with the spear in it as before.
    @Test(arguments: [false, true]) func whoWalksOffHasNotTakenIt(isAtIt: Bool) async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill(from: 1), noises = hunt.sound.own.count
        engine.ask(.takeMeat(deer.id))
        if isAtIt { try #require(isle.wait(5) { (engine.blink?.dark ?? 0) > 0.4 } != nil) } else { isle.wait(0.3) { false } }
        engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.15) { false }
        engine.write { $0.input = .zero }
        var darkest = 0.0
        isle.wait(2) {
            darkest = max(darkest, engine.blink?.dark ?? 0)
            return false
        }
        await landed()
        #expect(darkest < 1 && engine.blink == nil && hunt.player.errands.isEmpty)
        #expect(hunt.sound.own.dropFirst(noises).contains(.cord) == isAtIt, "it is heard, and nobody was at it")
        #expect(hunt.deer.count == 1 && engine.driver.belongings.carried == .none && hunt.lies != nil && !hunt.spear.isHidden && isle.harness.spear.isHidden)
        #expect(hunt.heard.last.offer.tap == .takeMeat(deer.id), "\(hunt.heard.last.offer)")
    }

    /// Whoever passes out over it has not taken it either.
    @Test func whoGoesDownOverItHasNotTakenIt() throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill()
        engine.ask(.takeMeat(deer.id))
        try #require(isle.wait(5) { (engine.blink?.dark ?? 0) > 0.4 } != nil)
        engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(0.1) { false }
        #expect(engine.driver.state.isDead && engine.blink == nil, "there are two kinds of darkness now")
        isle.wait(2) { false }
        #expect(engine.driver.state.isDead && engine.blink == nil && hunt.deer.count == 1 && engine.driver.belongings.carried == .none)
    }

    /// As long as it falls there is nothing to be had from it.
    @Test func whileItFallsItIsNotOffered() async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle
        try hunt.stand(9, from: 1)
        try hunt.aim { SpearRules.middle(of: hunt.deer[0], on: isle.terrain) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(5) { hunt.lies != nil } != nil)
        try hunt.come(side: 0)
        await landed()
        #expect(!hunt.deer[0].isDown && hunt.heard.last.offer.tap == .takeSpear, "\(hunt.heard.last.offer)")
        // Asked for all the same, it is not there.
        hunt.engine.ask(.takeMeat(hunt.deer[0].id))
        isle.frame()
        #expect(hunt.player.errands.isEmpty)
    }

    /// With no room for more of it their spear can be had by itself, and they see that they have no room.
    @Test(arguments: 0..<4) func withNoRoomForItTheyTakeTheSpear(side: Int) async throws {
        let hunt = try hunt(with: Stock(meat: PackRules.most)), isle = hunt.isle, deer = try hunt.kill(from: side)
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeSpear && hunt.heard.last.noRoomFor == .meat)
        hunt.engine.ask(.takeSpear)
        // They have their hand on it, over the deer.
        #expect(isle.wait(6) { hunt.player.errands.first?.isReached != false } != nil && !hunt.player.errands.isEmpty, "they never got to it")
        let (jump, after) = try hunt.watch()
        #expect(after != nil && jump < 0.35, "after \(after ?? 0) s, and one end of it goes \(jump) m in one picture")
        isle.wait(1) { false }
        await landed()
        #expect(hunt.deer.map(\.id) == [deer.id] && hunt.heard.last.offer.tap == nil && hunt.heard.last.noRoomFor == .meat)
        // Four metres from it that is nothing to them.
        let place = isle.place, off = place + simd_normalize(place - deer.trunk.middle) * 4
        hunt.player.place(x: off.x, z: off.y, facing: 0, on: isle.terrain)
        isle.wait(0.5) { false }
        await landed()
        #expect(hunt.heard.last.noRoomFor == nil)
        // It is theirs from then on, whatever becomes of the deer.
        hunt.engine.wake(now: isle.today)
        isle.wait(0.5) { false }
        #expect(hunt.thrown == nil && hunt.spear.isHidden && !isle.harness.spear.isHidden)
    }

    // MARK: - Over a fire

    /// Somebody with three pieces of it who has not eaten for a while, two steps from the fire at home, and that burns.
    private func supper(meat: Int = 3, sound: Recorder = Recorder(), heard: Heard, camp: Camp? = nil) throws -> (isle: Isle, fire: FirePosition) {
        let terrain = try island(), camp = try camp ?? self.camp(with: Stock(wood: 2, stone: 1, meat: meat))
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard), terrain, forage(on: terrain)), home = try #require(isle.engine.driver.hearths.first).fire
        starve(isle.engine)
        try isle.stand(2.3, from: SIMD2(home.x, home.z))
        return (isle, home)
    }
    /// A good quarter of an hour somewhere else, and then the fire at home is what it was.
    private func starve(_ engine: IslandEngine) {
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: 1_100, isNight: false, now: Date())
        engine.driver.gain(Stock(wood: 5))
        for hearth in engine.driver.hearths { for _ in 0..<5 { engine.driver.feed(hearth.fire.id) } }
    }

    /// The stick and the meat have been in the pictures that nobody sees, like all that there can be: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func whatTheyRoastIsNotNewWhenTheyDo() throws {
        let terrain = try island(), isle = try Isle(makeEngine(terrain, camp: try camp(), isDressed: true), terrain, forage(on: terrain), isShown: false)
        var seen = 0
        for _ in 0..<IslandEngine.framesUnseen {
            isle.frame()
            if [isle.harness.spit, isle.harness.meat].allSatisfy({ !$0.isHidden && $0.geometry != nil }) { seen += 1 }
        }
        #expect(seen > 0)
        isle.frame()
        #expect(isle.harness.spit.isHidden && isle.harness.meat.isHidden)
    }

    /// **They roast a piece of it, and are not hungry any more.** That is so as soon as they have asked for it. What there is to see of it comes after
    /// that: the stick and the meat are on their back until they take them from there, the meat is over the flames of that fire, and then there is
    /// one piece less in their sack.
    @Test func theyRoastAPieceOfIt() async throws {
        let heard = Heard(), sound = Recorder(), camp = try camp(with: Stock(wood: 2, stone: 1, meat: 3)), (isle, home) = try supper(sound: sound, heard: heard, camp: camp), engine = isle.engine, harness = isle.harness
        isle.frame()
        await landed()
        #expect(heard.last.offer.tap == .roast(home.id, .meat))
        let food = engine.driver.state.food, before = sound.own.count
        engine.ask(.roast(home.id, .meat))
        isle.frame()
        #expect(food < 0.8 && abs(engine.driver.state.food - min(food + RoastRules.fills(.meat), 1)) < 0.001)
        #expect(try engine.driver.belongings.carried == Stock(wood: 2, stone: 1, meat: 2) && camp.stock().meat == 2)
        #expect(harness.shown.meat == 3 && harness.spit.isHidden && harness.meat.isHidden, "it is in their sack until they get it out")
        var changes: [[Bool]] = [], highest = 0.0, farthest = 0.0, close = 0.0
        let took = isle.wait(14) {
            let look: [Bool] = [!harness.spit.isHidden, !harness.meat.isHidden, harness.shown.meat == 2]
            if look != changes.last { changes.append(look) }
            if !harness.meat.isHidden, let brown = harness.roast?.brown, brown > 0, brown < 1 {
                let at = harness.meat.simdWorldPosition
                farthest = max(farthest, simd_distance(SIMD2(Double(at.x), Double(at.z)), SIMD2(home.x, home.z)))
                highest = max(highest, Double(at.y) - isle.terrain.height(atX: Double(at.x), z: Double(at.z)))
            }
            close = max(close, engine.vantage.near)
            return engine.player.errands.isEmpty
        }
        #expect(took != nil)
        #expect(changes == [[false, false, false], [true, false, true], [true, true, true], [true, false, true], [false, false, true]], "\(changes)")
        #expect(farthest < 0.35 && (0.45...0.8).contains(highest), "it is \(farthest) m from the middle of the fire, and \(highest) m over the ground")
        #expect(close == 1 && isle.wait(3) { engine.vantage.near == 0 } != nil, "the view comes closer for as long as that takes")
        var wanted: [Noise] = [.wood]
        for _ in Roasting.drips { wanted.append(.sizzle) }
        wanted += [.bite, .bite, .bite, .wood]
        let own = sound.own.dropFirst(before).filter { if case .step = $0 { false } else { true } }
        #expect(own == wanted, "\(own)")
        await landed()
        #expect(heard.last.offer.tap != .roast(home.id, .meat) && heard.last.carried.meat == 2, "they have had enough")
    }

    /// **From three sticks and a stone to a meal**, one after the other, as somebody plays it. And whoever comes back the next day has what they had then.
    @Test func fromTheSticksToTheMeal() async throws {
        let hunt = try hunt(tools: [.axe], with: Tool.spear.price), isle = hunt.isle, engine = hunt.engine, kept = try #require(hunt.camp)
        func ask(_ tap: ContextualAction, _ request: IslandEngine.Request, _ seconds: Double) async throws {
            await landed()
            try #require(hunt.heard.last.offer.tap == tap)
            engine.ask(request)
            isle.frame()
            try #require(isle.wait(seconds) { hunt.player.errands.isEmpty && hunt.player.person?.isBusy != true } != nil, "they never got done with it")
        }
        let home = try #require(engine.driver.hearths.first).fire
        try isle.stand(8, from: SIMD2(home.x, home.z))
        try await ask(.make(.spear), .make(.spear), 9)
        let deer = try hunt.kill()
        try await ask(.takeMeat(deer.id), .takeMeat(deer.id), 9)
        starve(engine)
        let food = engine.driver.state.food
        try isle.stand(2.3, from: SIMD2(home.x, home.z))
        try await ask(.roast(home.id, .meat), .roast(home.id, .meat), 14)
        #expect(food < 0.8 && engine.driver.state.food > 0.95)
        let later = makeEngine(isle.terrain, camp: kept)
        #expect(later.driver.belongings.tools == [.axe, .spear] && later.driver.belongings.carried.meat == MeatRules.pieces - 1)
        #expect(try kept.store.takenDeer(worldID: kept.worldID).keys.sorted() == [deer.id])
    }

    /// What cannot be written down they have not eaten, and nobody gets down for it.
    @Test func whatCannotBeWrittenDownIsNotEaten() async throws {
        let terrain = try island(), heard = Heard(), kept = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z, with: Stock(wood: 2, meat: 1), tools: [.axe, .spear])
        let isle = try Isle(IslandEngine(terrain: terrain, store: kept.store, worldID: kept.worldID) { heard.hear($0) }, terrain, forage(on: terrain)), home = try #require(isle.engine.driver.hearths.first).fire
        starve(isle.engine)
        try isle.stand(2.3, from: SIMD2(home.x, home.z))
        await landed()
        #expect(heard.last.offer.tap == .roast(home.id, .meat))
        let food = isle.engine.driver.state.food
        isle.engine.ask(.roast(home.id, .meat))
        isle.frame()
        #expect(isle.engine.driver.state.food <= food && isle.engine.driver.belongings.carried.meat == 1 && isle.engine.player.errands.isEmpty)
    }

    /// By the time that they ask for it they may not be there any more, or the fire may be out.
    @Test(arguments: [false, true]) func whatIsNotOfferedAnyMoreIsNotEaten(isOut: Bool) throws {
        let (isle, home) = try supper(heard: Heard()), engine = isle.engine
        if isOut {
            engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: FireRules.full, isNight: false, now: Date())
        } else {
            engine.player.place(x: home.x + 9, z: home.z, on: isle.terrain)
        }
        isle.frame()
        let food = engine.driver.state.food
        engine.ask(.roast(home.id, .meat))
        isle.frame()
        #expect(engine.driver.state.food <= food && engine.driver.belongings.carried.meat == 3 && engine.player.errands.isEmpty)
    }

    // MARK: - What is kept

    /// **What cannot be written down has not happened**: it lies there still, and can be asked for again.
    @Test func whatCannotBeWrittenDownIsNotTaken() async throws {
        let terrain = try island(), kept = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z, with: .none, tools: [.axe, .spear]), heard = Heard()
        let engine = IslandEngine(terrain: terrain, store: kept.store, worldID: kept.worldID) { heard.hear($0) }
        let hunt = Hunt(try Isle(engine, terrain, forage(on: terrain)), heard, Recorder()), deer = try hunt.kill()
        engine.ask(.takeMeat(deer.id))
        var darkest = 0.0
        hunt.isle.wait(6) {
            darkest = max(darkest, engine.blink?.dark ?? 0)
            return false
        }
        await landed()
        #expect(darkest == 1 && hunt.deer.count == 1 && engine.driver.belongings.carried == .none && hunt.lies != nil && !hunt.spear.isHidden)
        #expect(hunt.heard.last.offer.tap == .takeMeat(deer.id))
    }

    /// **It is gone for whoever comes back**, and an hour later there is another one in its place. The others are who they are without that, and where they
    /// are. In its own group one may stand where it would have been in the way.
    @Test(arguments: [(600.0, true), (3_500, true), (3_700, false), (90_000, false)]) func forAnHourItIsGone(ago: Double, isGone: Bool) throws {
        let terrain = try island(), camp = try camp(), dawn = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func open() -> IslandEngine { IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: false, opening: .title, dawn: dawn) }
        let all = open().fauna.life.deer
        try camp.store.take(Stock(meat: 4), ofDeer: 4, worldID: camp.worldID, now: dawn - ago)
        let engine = open(), deer = engine.fauna.life.deer
        #expect(deer.map(\.id) == all.map(\.id).filter { $0 != 4 || !isGone })
        for one in deer where one.id != 4 { #expect(one.kind == all[one.id].kind && (one.place == all[one.id].place || one.herd == all[4].herd)) }
        // And so it is the next morning, if that is soon enough.
        engine.wake(now: dawn + 60)
        #expect(engine.fauna.life.deer.contains { $0.id == 4 } == !isGone)
    }

    /// The one that they have taken just now is not there in the morning.
    @Test func inTheMorningItIsNotThere() throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, deer = try hunt.kill()
        engine.ask(.takeMeat(deer.id))
        try #require(isle.wait(8) { hunt.deer.isEmpty } != nil)
        engine.wake(now: isle.today)
        #expect(!hunt.deer.contains { $0.id == deer.id } && hunt.deer.count == 8, "\(hunt.deer.map(\.id))")
        isle.wait(0.5) { false }
        #expect(engine.fauna.nodes?.body(of: deer.id)?.node.isHidden == true)
    }

    /// **One that nobody has taken is on its feet again in the morning**, and somewhere else. The spear that was in it lies where it was, flat on the
    /// ground, and can be had from there.
    @Test func whatNobodyTookIsBackInTheMorning() async throws {
        let hunt = try hunt(with: .none), isle = hunt.isle, engine = hunt.engine, terrain = isle.terrain, deer = try hunt.kill(), was = try #require(hunt.lies)
        engine.wake(now: isle.today)
        isle.wait(0.5) { false }
        #expect(hunt.deer.count == 9 && !hunt.deer.contains { $0.isDown } && hunt.deer.contains { $0.id == deer.id })
        let lies = try #require(hunt.lies), ends = [hunt.spear.blunt, hunt.spear.point].map { $0.y - terrain.height(atX: $0.x, z: $0.z) }
        #expect(!hunt.spear.isHidden && simd_distance(lies, was) < 1 && ends.allSatisfy { $0 < 0.25 }, "\(simd_distance(lies, was)) m, \(ends)")
        let place = hunt.spear.lie
        isle.wait(3) { false }
        #expect(hunt.spear.lie == place, "it goes along with the deer")
        try hunt.come(side: 2)
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeSpear)
        engine.ask(.takeSpear)
        #expect(isle.wait(8) { hunt.player.errands.isEmpty && hunt.spear.isHidden && !isle.harness.spear.isHidden } != nil)
    }
}
