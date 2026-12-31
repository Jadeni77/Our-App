import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A night that somebody sleeps through in the shelter that they have built, from the button in the evening to the next morning.
///
/// When somebody can is in `SleepRulesTests`, how it gets dark before their eyes in `NightTests`, how they lie there in `SleepingTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandSleepTests: DrivesAnIsland {
    private func hour(_ site: Site) -> Double { site.engine.clock.timeOfDay(at: site.isle.today) }
    private func day(_ site: Site) -> Int { site.engine.clock.day(at: site.isle.today) }
    private func id(_ site: Site) throws -> UUID { try #require(site.shelters.all.first).id }

    /// They are asleep in it when this is over.
    private func fallAsleep(_ site: Site) throws {
        site.engine.ask(.sleep(try id(site)))
        try #require(site.isle.wait(12) { site.engine.player.isAsleep } != nil, "they are not asleep")
    }
    /// They are up in front of it.
    @discardableResult private func getUp(_ site: Site, within seconds: Double = 25) throws -> Double {
        let after = try #require(site.isle.wait(seconds) { !site.engine.player.isAsleep }, "they are asleep still")
        try #require(site.isle.wait(6) { site.engine.night == nil && site.engine.player.person?.isBusy == false } != nil, "they do not get up")
        return after
    }
    /// So many seconds of it are behind them, somewhere far from any fire.
    private func weaken(_ site: Site, by seconds: Double, isNight: Bool) {
        site.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 50, dt: seconds, isNight: isNight, now: site.isle.today)
        site.isle.frame()
    }

    // MARK: - All of it

    /// **The sun is low, they lie down in it, the hours go by, and when it gets light they get up in front of it.**
    @Test func aNightGoesByInAMoment() async throws {
        let heard = Heard(), site = try done(tools: Set(Tool.allCases), heard: heard), engine = site.engine, isle = site.isle
        await landed()
        #expect(heard.last.offer.tap == .sleep(try id(site)) && heard.last.awake == nil && !heard.last.isAsleep, "\(heard.last.offer), \(String(describing: heard.last.awake))")
        try fallAsleep(site)
        #expect(simd_distance(site.bare.own(isle.place), IslandEngine.bed) < 1e-6 && engine.player.facing == site.place.yaw)
        let after = try getUp(site)
        #expect((6...16).contains(after), "it takes \(after) s")
        #expect(day(site) == 1 && hour(site) < 0.02, "day \(day(site)), \(hour(site))")
        #expect(simd_distance(site.bare.own(isle.place), SIMD2(0, Shelter.front)) < 0.5 && engine.player.facing == site.place.yaw, "at \(site.bare.own(isle.place))")

        await landed()
        let nights = heard.reports.filter(\.isAsleep), hours = nights.map { Double($0.day) + $0.hour }
        // Dark before their eyes until some time after they are up, and light again in the end.
        let last = heard.reports.lastIndex { $0.isAsleep }, up = try #require(last) + 1
        #expect(heard.reports[up].isDim && heard.reports[up...].contains { !$0.isDim } && !heard.last.isDim)
        #expect(nights.contains { !$0.isDim } && heard.reports[..<up].contains { !$0.isAsleep && $0.isDim }, "it gets dark before they sleep, and light while they do")
        #expect(!heard.last.isAsleep && heard.last.wokenBy == nil && heard.last.day == 1)
        let steps = zip(hours, hours.dropFirst()).map { (one: Double, next: Double) -> Double in next - one }
        #expect(hours.count > 60 && steps.allSatisfy { $0 >= 0 && $0 < 0.006 }, "nothing of the night is left out")
        // They go on from there like anybody, and what is ahead of the camera is not the shelter.
        let there = isle.place
        engine.write { $0.input = SIMD2(0, 1) }
        isle.wait(1.5) { false }
        let own = site.bare.own(isle.place)
        #expect(simd_distance(isle.place, there) > 2.5 && abs(own.x) > 2.5 && own.y > 0.2, "they are at \(own)")
    }

    /// From their bed nobody digs, whatever there is to be levelled in front of it.
    @Test func inBedThereIsNothingToDig() throws {
        let site = try done(tools: Set(Tool.allCases)), engine = site.engine
        var ground = engine.heap.terrain
        ground.dig(site.bare.spot(0, 1.7), deep: 0.35, flat: 0.4)
        engine.reshape(to: ground.earth)
        try #require(site.isle.wait(1) { engine.spade.offer != .nothing } != nil, "there is nothing to be levelled")
        var offered = 0
        func watch(_ seconds: Double, until isSo: @MainActor () -> Bool) throws {
            let after = site.isle.wait(seconds) {
                if isSo() { return true }
                if engine.spade.offer != .nothing { offered += 1 }
                return false
            }
            try #require(after != nil)
        }
        engine.ask(.sleep(try id(site)))
        try watch(12) { engine.player.isAsleep }
        try watch(25) { !engine.player.isAsleep }
        try watch(6) { engine.night == nil }
        #expect(offered == 0, "in \(offered) pictures")
    }

    /// The next night is as long as the first one was.
    @Test func theySleepThroughEveryNight() throws {
        let site = try done(hour: 1 + SessionClock.duskFraction + 0.001)
        try #require(day(site) == 1)
        try fallAsleep(site)
        let after = try getUp(site)
        #expect(after > 6 && day(site) == 2 && hour(site) < 0.02, "after \(after) s it is day \(day(site)), \(hour(site))")
    }

    /// **Nobody sees them be somewhere else at once, and the view does not jump.** Whenever either of that happens there is nothing to be seen.
    @Test func whatJumpsDoesSoInTheDark() throws {
        let site = try done(), engine = site.engine, isle = site.isle, lens = try #require(engine.camera.camera), usual = lens.exposureOffset
        func look() -> (feet: SIMD2<Double>, eye: SIMD3<Float>, light: CGFloat) { (isle.place, engine.camera.simdWorldPosition, lens.exposureOffset - usual) }
        var last = look(), jumps: [(before: CGFloat, now: CGFloat)] = [], brightest: CGFloat = -100
        engine.ask(.sleep(try id(site)))
        isle.wait(40) {
            let now = look()
            if simd_distance(now.feet, last.feet) > 0.25 || simd_distance(now.eye, last.eye) > 0.5 { jumps.append((last.light, now.light)) }
            if engine.player.isAsleep { brightest = max(brightest, now.light) }
            last = now
            return engine.night == nil && day(site) == 1
        }
        #expect(jumps.count == 2 && jumps.allSatisfy { $0.now < -20 && $0.before < -6 }, "\(jumps)")
        #expect(brightest > -2, "there is nothing to be seen of the night")
        #expect(day(site) == 1 && last.light > -3)
    }

    /// They are seen lying there, from in front of it, and the camera is not inside of anything.
    @Test func theyAreSeenInIt() throws {
        let site = try done(), engine = site.engine
        try fallAsleep(site)
        site.isle.wait(2) { false }
        let eye = engine.camera.simdWorldPosition, front = engine.camera.simdWorldFront, own = site.bare.own(SIMD2(Double(eye.x), Double(eye.z)))
        #expect(own.x > 1.5 && own.y > 1.5 && (3.0...4.5).contains(simd_length(own)), "seen from \(own)")
        #expect(eye.y > Float(site.isle.terrain.height(atX: Double(eye.x), z: Double(eye.z))) + 0.25)
        let hips = try #require(engine.player.person).bones[0].simdWorldPosition
        #expect(simd_dot(simd_normalize(hips - eye), front) > cos(12 * .pi / 180), "they are not in the middle of it")
        #expect(engine.obstacles.isClear(x: Double(eye.x), z: Double(eye.z), radius: 0.2))
    }

    /// Whoever wants the picture to stand still has it stand still, and sees the night go by all the same.
    @Test func thePictureCanStandStill() throws {
        let site = try done(), engine = site.engine
        engine.write { $0.isStill = true }
        try fallAsleep(site)
        site.isle.frame()
        let eye = engine.camera.simdWorldPosition, began = hour(site)
        site.isle.wait(4) { false }
        #expect(engine.camera.simdWorldPosition == eye && hour(site) > began + 0.05)
    }

    // MARK: - Who can

    /// It is on the button of whoever stands in front of one that is done, at any hour. But before the sun is low they would only lie awake, and the button says so.
    @Test func notBeforeTheSunIsLow() async throws {
        let heard = Heard(), site = try done(hour: 0.4, heard: heard), engine = site.engine
        await landed()
        #expect(heard.last.offer.tap == .sleep(try id(site)) && heard.last.awake == .early)
        engine.ask(.sleep(try id(site)))
        site.isle.wait(1) { false }
        #expect(engine.player.errands.isEmpty && engine.night == nil)

        try site.turn(to: SleepRules.earliest + 0.002)
        site.isle.frame()
        await landed()
        #expect(heard.last.offer.tap == .sleep(try id(site)) && heard.last.awake == nil)
        try fallAsleep(site)
    }

    /// Nor does whoever is about to go out for the want of something.
    @Test(arguments: [(1950.0, false, SleepRules.Awake.thirsty), (370, true, .cold)]) func whoeverLacksSomethingLiesAwake(seconds: Double, isNight: Bool, why: SleepRules.Awake) async throws {
        let heard = Heard(), site = try done(heard: heard)
        weaken(site, by: seconds, isNight: isNight)
        await landed()
        #expect(heard.last.awake == why, "\(site.engine.driver.state)")
        site.engine.ask(.sleep(try id(site)))
        site.isle.wait(1) { false }
        #expect(site.engine.player.errands.isEmpty && site.engine.night == nil)
    }

    /// Too cold to sleep they are only where nothing warms them. Next to a fire they fall asleep, and are warm in the morning.
    @Test func nextToAFireTheyAreWarmEnough() async throws {
        let heard = Heard(), site = try done(fire: SIMD2(-2.9, 2.2), heard: heard)
        weaken(site, by: 370, isNight: true)
        await landed()
        #expect(site.engine.driver.state.warmth < 0.25 && heard.last.awake == nil, "\(site.engine.driver.state)")
        try fallAsleep(site)
        try getUp(site)
        #expect(day(site) == 1 && site.engine.driver.state.warmth > 0.9)
    }

    /// The one that they stand at, and nothing that is not there or not done.
    @Test func onlyTheOneTheyAreAt() throws {
        let site = try done(), engine = site.engine, id = try id(site)
        func isRefused(_ request: IslandEngine.Request) {
            engine.ask(request)
            site.isle.frame()
            #expect(engine.player.errands.isEmpty, "\(request)")
        }
        isRefused(.sleep(UUID()))
        isRefused(.getUp)
        try site.stand(at: 0, 5)
        isRefused(.sleep(id))
    }

    // MARK: - What a night costs

    /// **It is not a night left out.** The fire burns down by as much, and they get as hungry and as thirsty as anybody who sat through it, but only half as cold.
    @Test func aNightCostsWhatANightCosts() throws {
        // Too far off to warm them.
        let site = try done(fire: SIMD2(-1, 7.5)), engine = site.engine
        func left() throws -> Double { try #require(engine.seen.last).left }
        try fallAsleep(site)
        let before = engine.driver.state, fire = try left(), began = site.isle.today, at = hour(site)
        try #require(site.isle.wait(25) { !engine.player.isAsleep } != nil)
        let after = engine.driver.state, seconds = (Double(day(site)) + hour(site) - at) * SessionClock.dayLength, burnt = try fire - left()
        #expect(seconds > 300 && site.isle.today.timeIntervalSince(began) < 20, "\(seconds) s of it in \(site.isle.today.timeIntervalSince(began))")
        #expect(abs(burnt - seconds) < 1, "the fire burns down by \(burnt) s in \(seconds)")
        #expect(abs(before.water - after.water - seconds / SessionClock.dayLength / 2) < 0.005)
        #expect(abs(before.food - after.food - seconds / SessionClock.dayLength / 4) < 0.005)
        #expect((0.3...0.42).contains(before.warmth - after.warmth), "\(before.warmth - after.warmth) colder")
    }

    /// **A log on the fire burns through the night**, and not only in the rules: there is no more of it to be seen in the morning than is left of it, and the wood
    /// under it is still there.
    @Test func theLogOnTheFireBurnsThroughTheNight() throws {
        let site = try done(lying: 1, fire: SIMD2(3.6, 1.4), hour: 0.7), engine = site.engine, isle = site.isle, fire = try #require(engine.fires.last)
        // It has been burning for a while.
        engine.driver.step(playerX: fire.x, playerZ: fire.z, playerHeight: 100, dt: FireRules.full - 200, isNight: false, now: isle.today)
        try site.lift(Site.whole)
        try site.walk(to: 2.4, 1.6)
        engine.ask(.burn(fire.id))
        try #require(isle.wait(8) { !engine.player.isHauling } != nil, "it is not on the fire")
        let node = try #require(engine.placementNodes.childNodes.compactMap { $0 as? CampfireNode }.first { abs($0.worldX - fire.x) < 0.01 })
        /// Seconds for which the log is there still, by what is to be seen of it, and how many there are in the wood under it.
        func rest() throws -> (log: Double, wood: Double) {
            let halves = node.childNodes { node, _ in node.geometry?.sources(for: .texcoord).count == 3 }, left = try #require(engine.seen.last).left
            let gone = halves.map { half -> Double in
                let sides = half.simdWorldTransform.columns, stretched: Float = simd_length(sides.2) / simd_length(sides.0)
                return Double(stretched - 1) * 50
            }.max() ?? 1
            return ((1 - gone) * LogRules.seconds, left - (1 - gone) * LogRules.seconds)
        }
        try site.stand(at: 0, 1.9)
        let before = try rest(), at = hour(site)
        try fallAsleep(site)
        try getUp(site)
        let after = try rest(), seconds = (Double(day(site)) + hour(site) - at) * SessionClock.dayLength
        #expect(seconds > 300 && abs(before.log - after.log - seconds) < 8, "\(before) before a night of \(seconds) s, and \(after) after it")
        #expect(abs(before.wood - after.wood) < 8)
    }

    /// Whoever goes to bed wet is dry when they get up.
    @Test func theirClothesDryAtNight() throws {
        let site = try done(), engine = site.engine, terrain = site.isle.terrain, sea = terrain.definition.seaLevel, person = try #require(engine.player.person)
        func wet() throws -> Float { try #require(person.materials.first { $0.name != Person.hair }?.value(forKey: "personLook") as? NSValue).scnVector4Value.z }
        // Knee-deep in it, as near to the landing as that is.
        var found: SIMD2<Double>?
        for n in 0..<2400 where found == nil {
            let way = Double(n % 16) * .pi / 8, far = 4 + Double(n / 16), at = SIMD2(terrain.landing.x + sin(way) * far, terrain.landing.z + cos(way) * far)
            if sea - terrain.height(atX: at.x, z: at.y) > 0.3 { found = at }
        }
        let deep = try #require(found, "there is no sea anywhere near")
        engine.player.place(x: deep.x, z: deep.y, facing: 0, on: terrain)
        site.isle.frame()
        try site.stand(at: 0, 1.9)
        #expect(try wet() > 0.9)
        try fallAsleep(site)
        try getUp(site)
        #expect(try wet() == 0)
    }

    /// What they have picked grows back for as long as they sleep.
    @Test func whatWasPickedGrowsOn() throws {
        let site = try done(), engine = site.engine, berries = try #require(site.isle.forage.first { $0.kind != .spring && $0.supply == nil })
        engine.driver.step(playerX: berries.x, playerZ: berries.z, playerHeight: 50, dt: 0.01, isNight: false, now: site.isle.today)
        try #require(engine.driver.take(berries, now: site.isle.today))
        func since() throws -> Double { site.isle.today.timeIntervalSince(try #require(engine.driver.pickedAt[berries.id])) }
        #expect(try since() < 1)
        let at = Double(day(site)) + hour(site)
        try fallAsleep(site)
        try getUp(site)
        #expect(abs(try since() - (Double(day(site)) + hour(site) - at) * SessionClock.dayLength) < 1)
    }

    /// **Nobody sleeps through a day.** It gets light while they are on their way to bed: they shut their eyes for a moment, and it is morning.
    @Test func whoGoesToBedAtDawnGetsUpAtOnce() throws {
        let site = try done(hour: 1 - 1.2 / SessionClock.dayLength), engine = site.engine
        try #require(day(site) == 0)
        engine.ask(.sleep(try id(site)))
        try #require(site.isle.wait(6) { engine.night != nil } != nil && day(site) == 1)
        try #require(site.isle.wait(4) { engine.player.isAsleep } != nil)
        try getUp(site, within: 5)
        #expect(day(site) == 1 && hour(site) < 0.04, "day \(day(site)), \(hour(site))")
    }

    /// What is to be heard at night comes from where one sees it, and not from where it was for whoever stood in front of the shelter.
    @Test func theNightIsHeardFromWhereItIsSeen() throws {
        let sound = Recorder(), site = try done(fire: SIMD2(-1, 5), sound: sound), engine = site.engine, fire = try #require(engine.fires.last)
        func side() throws -> (heard: Double, seen: Double) {
            let right = engine.camera.simdWorldRight, off = SIMD2(fire.x, fire.z) - site.isle.place
            return (try #require(sound.ears.last?.fire).side, simd_dot(simd_normalize(off), simd_normalize(SIMD2(Double(right.x), Double(right.z)))))
        }
        let before = try side()
        try fallAsleep(site)
        site.isle.wait(1) { false }
        let asleep = try side()
        #expect(abs(asleep.heard - asleep.seen) < 0.05 && abs(asleep.seen - before.heard) > 0.3, "\(before) in the evening, and \(asleep) at night")
        try getUp(site)
        let after = try side()
        #expect(abs(after.heard - after.seen) < 0.2, "\(after)")
    }

    /// **What they lack wakes them**, and it is said what that was. It is night then, and they can do something about it.
    @Test func theColdWakesThem() async throws {
        let heard = Heard(), site = try done(heard: heard), engine = site.engine
        weaken(site, by: 320, isNight: true)
        #expect((0.25...0.35).contains(engine.driver.state.warmth))
        try fallAsleep(site)
        try getUp(site)
        await landed()
        #expect(day(site) == 0 && (0.75...0.97).contains(hour(site)), "\(hour(site))")
        #expect((0.1...0.16).contains(engine.driver.state.warmth) && !engine.driver.state.isDead)
        #expect(heard.reports.contains { $0.wokenBy == .warmth } && heard.reports.allSatisfy { $0.wokenBy == nil || $0.wokenBy == .warmth })
        #expect(heard.last.wokenBy == nil, "or the next time would not be news")
    }

    // MARK: - Enough of it

    /// There is one thing on the button of somebody who sleeps, and not from the first moment on: whoever tapped twice would be up again.
    @Test func theyCanGetUpInTheMiddleOfTheNight() async throws {
        let heard = Heard(), site = try done(with: Tool.axe.price, tools: [], heard: heard), engine = site.engine, isle = site.isle
        try fallAsleep(site)
        await landed()
        #expect(heard.last.isAsleep && heard.last.offer == .nothing)
        engine.ask(.getUp)
        isle.wait(0.5) { false }
        #expect(engine.player.isAsleep)
        isle.wait(1.5) { false }
        await landed()
        #expect(heard.last.offer == Offer(tap: .getUp), "\(heard.last.offer)")
        let shelter = try id(site)
        for request in [IslandEngine.Request.make(.axe), .takeLog(shelter), .sleep(shelter), .buildShelter] {
            engine.ask(request)
            isle.frame()
            #expect(engine.player.isAsleep && engine.player.errands.isEmpty, "\(request)")
        }
        #expect(engine.driver.belongings == Belongings(owned: Tool.axe.price), "\(engine.driver.belongings)")
        engine.ask(.getUp)
        #expect(try getUp(site, within: 2) < 1)
        await landed()
        #expect(day(site) == 0 && hour(site) < 0.99 && heard.last.offer.tap != .sleep(shelter), "\(heard.last.offer)")
        // It is night still, and they can lie down again.
        try site.stand(at: 0, 1.9)
        await landed()
        #expect(heard.last.offer.tap == .sleep(shelter))
    }

    /// **A log that lies in front of it keeps nobody up, and nobody in.** They get down as near as they can, are up again where there is room for them, and go on
    /// from there.
    @Test(arguments: [(SIMD3(-0.4, 1.4, 2.9), SIMD2(-1.7, 0.7)), (SIMD3(0.5, 0.9, .pi / 2), SIMD2(-1.7, 0.7)), (SIMD3(0, 0.78, .pi / 2), SIMD2(1.7, -0.5))])
    func aLogInFrontOfItIsNotInTheirWay(lies: SIMD3<Double>, from: SIMD2<Double>) throws {
        let site = try done(lying: 1, lies: { _ in lies }), engine = site.engine, isle = site.isle
        try site.stand(at: from.x, from.y)
        try fallAsleep(site)
        try getUp(site)
        let up = isle.place, own = site.bare.own(up)
        #expect(engine.obstacles.isClear(x: up.x, z: up.y, radius: Obstacles.body - 0.02), "there is no room for them at \(own)")
        var far = 0.0
        for n in 0..<8 where far < 2 {
            let way = Double(n) * .pi / 4
            engine.write { ($0.heading, $0.input) = (way, SIMD2(0, 1)) }
            isle.wait(1) { false }
            far = max(far, simd_distance(isle.place, up))
        }
        #expect(far >= 2, "they get \(far) m away from \(own)")
    }

    /// Whoever pushes the stick on the way there walks off, and sees again what there is to be seen.
    @Test(arguments: [0.0, 0.7]) func whoWalksOffIsAwake(after seconds: Double) throws {
        let site = try done(), engine = site.engine, isle = site.isle, lens = try #require(engine.camera.camera), usual = lens.exposureOffset, out = site.place.yaw
        engine.ask(.sleep(try id(site)))
        try #require(isle.wait(12) { engine.player.isAtBed != nil } != nil)
        if seconds > 0 { isle.wait(seconds) { false } }
        site.look(out)
        engine.write { $0.input = SIMD2(0, 1) }
        #expect(isle.wait(3) { engine.player.isAsleep } == nil)
        #expect(engine.night == nil && engine.player.errands.isEmpty && abs(lens.exposureOffset - usual) < 0.5 && day(site) == 0)
        #expect(site.bare.own(isle.place).y > 2)
    }

    /// Whoever goes back to the title in the middle of it is at home there, on their feet, and so they are when they come back.
    @Test func theTitleIsTheEndOfIt() async throws {
        let heard = Heard(), site = try done(with: Stock(wood: 3, stone: 1), heard: heard), engine = site.engine, isle = site.isle, lens = try #require(engine.camera.camera)
        try fallAsleep(site)
        isle.wait(1) { false }
        engine.write { ($0.framing, $0.glide) = (.title, 0) }
        isle.wait(0.5) { false }
        #expect(!engine.player.isAsleep && engine.night == nil && engine.beside.lying == nil && lens.exposureOffset > -3)
        let shelter = try #require(site.shelters.all.first), off = simd_distance(shelter.nearest(to: isle.place), isle.place)
        #expect(off > 0.3 && off < 3 && engine.player.person?.isBusy == false, "\(off) m from it")
        engine.write { ($0.framing, $0.glide) = (.follow, 0) }
        isle.wait(0.5) { false }
        await landed()
        #expect(!heard.last.isAsleep && heard.last.day == 0 && isle.harness.shown == Stock(wood: 3, stone: 1))
    }

    // MARK: - What they carry

    /// **Nobody lies on their pack.** What was on their back lies next to them while they sleep, within reach and not in anything. Their axe leans on
    /// the post next to their head and their spear out in front, and their spade stands in the ground beside that.
    @Test func theirThingsLieBesideThem() throws {
        let things = Stock(wood: 3, stone: 2), site = try done(with: things, tools: Set(Tool.allCases)), engine = site.engine
        try #require(site.isle.harness.shown == things && engine.beside.lying == nil)
        try fallAsleep(site)
        let there = try #require(engine.beside.lying), own = site.bare.own(SIMD2(there.x, there.z))
        #expect(there.stock == things && !engine.beside.isHidden && site.isle.harness.shown == .none)
        func at(_ tool: Tool) throws -> SIMD2<Double> { let at = try #require(engine.beside.tools[tool]).simdWorldTransform.columns.3; return site.bare.own(SIMD2(Double(at.x), Double(at.z))) }
        let harness = site.isle.harness, theirs = [harness.axe, harness.spear, harness.spade]
        #expect(Set(engine.beside.tools.keys) == Set(Tool.allCases) && engine.beside.tools.values.allSatisfy { !$0.isHidden } && theirs.allSatisfy { $0.isHidden })
        let post = try at(.axe), foot = try at(.spear), spade = try at(.spade)
        #expect(abs(post.x + 0.6) < 0.06 && post.y > 0.05 && post.y < 0.25, "the end of it is at \(post)")
        #expect(abs(foot.x - 0.5) < 0.15 && foot.y > 0.25 && foot.y < 0.8, "the end of their spear is at \(foot)")
        #expect(spade.x > 0.8 && spade.x < 1.6 && spade.y > 0.3 && spade.y < 1.2, "the end of their spade is at \(spade)")
        #expect(simd_distance(foot, own) > 0.5 && simd_distance(spade, own) > 0.4, "they stand in their pack")
        #expect(simd_distance(SIMD2(there.x, there.z), site.isle.place) < 1.8 && engine.obstacles.isClear(x: there.x, z: there.z, radius: 0.3), "at \(own)")
        try getUp(site)
        #expect(engine.beside.lying == nil && engine.beside.isHidden && harness.shown == things && theirs.allSatisfy { !$0.isHidden })
    }

    /// Whoever has nothing but an axe has that standing there, and whoever has nothing has nothing.
    @Test(arguments: [[], [.axe], [.spear], [.spade], [.axe, .spear], [.axe, .spade]] as [Set<Tool>]) func nothingLiesThereThatTheyDoNotHave(tools: Set<Tool>) throws {
        let site = try done(tools: tools), beside = site.engine.beside
        try fallAsleep(site)
        #expect(beside.isHidden == tools.isEmpty && beside.loads.values.allSatisfy { $0.isHidden || beside.isHidden })
        for tool in Tool.allCases { #expect(beside.tools[tool]?.isHidden == !tools.contains(tool), "\(tool)") }
        try getUp(site)
        #expect(beside.isHidden && beside.lying == nil)
    }

    /// A spear that they have thrown and not got back is where it came down, and not beside them.
    @Test func aSpearThatIsSomewhereElseIsNotThere() throws {
        let site = try done(tools: Set(Tool.allCases)), engine = site.engine
        #expect(engine.driver.throwSpear())
        engine.driver.spearCameDown(at: site.isle.place + SIMD2(20, 0))
        try fallAsleep(site)
        #expect(engine.beside.tools[.spear]?.isHidden == true && [.axe, .spade].allSatisfy { engine.beside.tools[$0]?.isHidden == false })
    }
}
