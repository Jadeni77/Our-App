import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody at the edge of the sea with their rod, and with one of the places in front of them where there are fish.
@MainActor private struct Angler {
    let wilds: Wilds, home: SIMD2<Double>, stands: SIMD2<Double>
    var engine: IslandEngine { wilds.engine }
    var isle: Isle { wilds.isle }
    var news: IslandReport { engine.reported }
    var state: Hooking.State { news.line.state }
    var fisher: Fisher? { engine.player.person?.hands?.fisher }
    var isFighting: Bool { if case .fights = state { true } else { false } }
    /// How many of the fish there are not in the sea any more.
    var gone: Int { wilds.fish.filter { $0.doing == .isGone }.count }
    /// And how many of them have to do with the hook.
    var taken: Int {
        func isOnIt(_ fish: Fish) -> Bool { switch fish.doing { case .comes, .isOn: true; default: false } }
        return wilds.fish.filter(isOnIt).count
    }
    /// Where the middle of their picture is, on the sea.
    var middle: SIMD2<Double> {
        let shot = engine.camera.shot, way = shot.aim - shot.eye, at = shot.eye + way * ((isle.terrain.definition.seaLevel - shot.eye.y) / way.y)
        return SIMD2(at.x, at.z)
    }

    /// Whether it comes to that in time.
    @discardableResult func wait(_ seconds: Double = 6, until isSo: () -> Bool) -> Bool { isle.wait(seconds, until: isSo) != nil }

    /// They look at that, and have come to a stand by the time that they do.
    func look(at spot: SIMD2<Double>) {
        let here = isle.place, high = isle.terrain.height(atX: here.x, z: here.y) - isle.terrain.definition.seaLevel
        var way = atan2(spot.x - here.x, spot.y - here.y)
        for _ in 0..<3 {
            let aim = here + SIMD2(-cos(way), sin(way)) * FollowCamera.shoulder
            way = atan2(spot.x - aim.x, spot.y - aim.y)
        }
        let (heading, pitch) = (way, atan2(FollowCamera.lookAtHeight + high, simd_distance(spot, here)))
        engine.write { ($0.heading, $0.pitch) = (heading, pitch) }
        wait(1.5) { false }
    }
    /// They stand there, and look at where the fish are.
    func stand() {
        engine.player.place(x: stands.x, z: stands.y, facing: atan2(home.x - stands.x, home.y - stands.y), on: isle.terrain)
        look(at: home)
    }
    /// The float is out, and one has taken it.
    func hook() -> Bool {
        engine.ask(.fish)
        guard wait(6, until: { state == .waits(isUnder: false) }), wait(90, until: { state == .waits(isUnder: true) }) else { return false }
        engine.ask(.strike)
        return wait(1) { isFighting }
    }
    /// They pull at it until that is so, and let it go for as long as it fights.
    func pull(until isSo: () -> Bool) -> Bool {
        defer { engine.write { $0.held = nil } }
        return wait(60) {
            if case .fights(let isDashing, _) = state { engine.write { $0.held = isDashing ? nil : .haul } }
            return isSo()
        }
    }
}

/// Somebody on the real island with their rod, from the button to the fish in their sack.
///
/// What goes on in the water is tested in `AnglingRulesTests`, what they do with their hands in `FishingTests`, and where the cord is in `CordTests`.
@MainActor
@Suite(.fewAtATime)
struct HookingTests: DrivesAnIsland {
    /// At the edge of the sea, with one of those places as far off as a float goes, and looking at it.
    /// - Parameters:
    ///   - n: `nil` for a place where none of them live.
    ///   - isFarUp: as far from the edge of the water as the cord is long enough for, and not right at it.
    private func ashore(_ n: Int? = 0, with stock: Stock = .none, tools: Set<Tool> = Set(Tool.allCases), isFarUp: Bool = false) throws -> Angler {
        let wilds = try wilds(with: stock, tools: tools), engine = wilds.engine, terrain = wilds.isle.terrain
        engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: engine.obstacles, camps: [])
        let homes = engine.fauna.shoals.homes, shore = engine.fauna.angle { _, shore in shore }
        // As deep as where they live, and nearly forty metres from the nearest of them.
        let home = n.map { homes[$0] } ?? SIMD2(468, 92)
        func high(_ place: SIMD2<Double>) -> Double { terrain.height(atX: place.x, z: place.y) - terrain.definition.seaLevel }
        var best = (much: -1.0, place: SIMD2<Double>.zero)
        for turn in stride(from: 0, to: 2 * Double.pi, by: 0.1) {
            for away in stride(from: 4.0, through: isFarUp ? 7 : 5.5, by: 0.25) {
                let way = SIMD2(sin(turn), cos(turn)), place = home + way * away
                guard isFarUp || high(place) < 0.5, engine.obstacles.isClear(x: place.x, z: place.y, radius: 0.5), let spot = AnglingRules.spot(from: place, toward: home, on: shore), isFarUp || simd_distance(spot, home) < 0.1 else { continue }
                let much = isFarUp ? stride(from: 0, to: away, by: 0.05).first { high(place - way * $0) < 0 } ?? 0 : high(place)
                if much > best.much { best = (much, place) }
            }
        }
        try #require(best.much > -AnglingRules.wet, "nobody gets a float in there")
        let angler = Angler(wilds: wilds, home: home, stands: best.place)
        angler.stand()
        return angler
    }

    // MARK: - From the button to the sack

    /// **All that there is to be done for it is on the one button**, and at the end there is a fish in their sack, and one less in the sea.
    @Test(arguments: [0, 4]) func fromTheButtonToTheSack(_ n: Int) throws {
        let angler = try ashore(n), engine = angler.engine
        #expect(angler.news.offer.tap == .fish && angler.news.line == .init(), "\(angler.news.offer)")
        engine.ask(.fish)
        #expect(angler.wait(1) { angler.state == .isBusy } && angler.news.offer == .nothing, "nothing to be done until it is out there")
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
        #expect(angler.news.line.casts == 1 && angler.news.offer == Offer(tap: .strike))
        #expect(angler.wait(90) { angler.state == .waits(isUnder: true) })
        #expect(angler.news.line.bites == 1 && angler.news.offer == Offer(tap: .strike))
        engine.ask(.strike)
        #expect(angler.wait(1) { angler.isFighting } && angler.news.offer == Offer(hold: .haul))
        #expect(angler.pull { angler.news.line.catches == 1 })
        #expect(angler.gone == 1 && angler.news.carried == .none && angler.news.offer == .nothing, "they have it in front of them, and look at it")
        #expect(angler.wait(8) { angler.news.carried == .one(.fish) })
        #expect(try angler.wilds.camp.store.stock(worldID: angler.wilds.camp.worldID) == .one(.fish))
        #expect(angler.news.line.losses == 0 && angler.news.line.dashes > 0)
        // And out with it again, for as long as they have it in their hands. By then they look at the water again.
        #expect(angler.wait(1) { angler.state == .isIdle } && angler.wait(1) { angler.news.offer == Offer(tap: .fish) })

        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) } && angler.news.line.casts == 2)
    }

    /// **From up on the beach they lift it out where the water ends**, and it comes over the sand to them and not through it.
    @Test(arguments: [2, 4]) func fromUpOnTheBeachItComesOverTheSand(_ n: Int) throws {
        let angler = try ashore(n, isFarUp: true), engine = angler.engine, terrain = angler.isle.terrain, here = angler.isle.place
        func over(_ place: SIMD3<Float>) -> Double { Double(place.y) - terrain.height(atX: Double(place.x), z: Double(place.z)) }
        #expect(angler.hook())
        var wet = Double.infinity, dry = Double.infinity, far = 0.0
        #expect(angler.pull {
            for one in angler.wilds.fish where one.doing == .isOn {
                wet = min(wet, over(SIMD3(Float(one.place.x), Float(terrain.definition.seaLevel - one.under), Float(one.place.y))))
                far = simd_distance(one.place, here)
            }
            return angler.news.line.catches == 1
        })
        #expect(far > 2 && wet > 0.04, "\(far) m from them, and \(wet) m over the sand at least")
        let body = try #require(engine.hooking.body).node
        angler.wait(1.3) {
            // From its mouth to its tail, and only where there is no water.
            for along in [-0.22, 0, 0.22] as [Float] {
                let at = simd_make_float3(body.simdWorldTransform * SIMD4(0, 0, along, 1))
                if terrain.height(atX: Double(at.x), z: Double(at.z)) > terrain.definition.seaLevel - 0.05 { dry = min(dry, over(at)) }
            }
            return false
        }
        #expect(dry > 0 && dry < 2, "\(dry) m over the sand on its way to them")
        #expect(angler.wait(8) { angler.news.carried.fish == 1 })
    }

    /// Nobody throws their spear with it, and when they have had enough the rod is where it was.
    @Test func whenTheyHaveHadEnoughItIsWhereItWas() throws {
        let angler = try ashore(), engine = angler.engine, harness = angler.isle.harness
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
        #expect(engine.driver.belongings.thrown == nil && !harness.spear.isHidden && harness.bent != nil)
        engine.ask(.strike)
        #expect(angler.wait(2) { angler.state == .isIdle } && angler.news.line.losses == 0 && angler.news.offer == Offer(tap: .fish))
        #expect(angler.wait(9) { angler.fisher == nil && engine.player.errands.isEmpty })
        #expect(angler.state == .none && harness.bent == nil && engine.hooking.cord.isBound && engine.hooking.root.childNodes.allSatisfy { $0.isHidden })
        #expect(angler.news.offer.tap == .fish)
    }

    /// It comes down where they look, if that is not too near and not too far.
    @Test func itComesDownWhereTheyLook() throws {
        let angler = try ashore(), here = angler.isle.place, ahead = simd_normalize(angler.home - here)
        var went: [(far: Double, round: Double)] = []
        for (turn, far) in [(0.0, 4.6), (0.3, 5.2), (-0.3, 4.2), (0.1, 9)] as [(Double, Double)] {
            let to = SIMD2(ahead.x * cos(turn) + ahead.y * sin(turn), ahead.y * cos(turn) - ahead.x * sin(turn))
            angler.look(at: here + to * far)
            let middle = angler.middle - here, casts = angler.news.line.casts, light = angler.engine.marks.glint, lit = SIMD2(Double(light.simdPosition.x), Double(light.simdPosition.z)) - here
            #expect(light.opacity > 0.5)
            angler.engine.ask(.fish)
            #expect(angler.wait(6) { angler.news.line.casts == casts + 1 })
            let float = angler.engine.hooking.cord.float, at = SIMD2(Double(float.x), Double(float.z)) - here
            let meant = simd_normalize(middle) * min(max(simd_length(middle), AnglingRules.reach.lowerBound), AnglingRules.reach.upperBound)
            #expect(simd_distance(at, meant) < 0.1, "\(simd_distance(at, meant)) m off, \(turn) round and \(far) m out")
            #expect(simd_distance(at, lit) < 0.1, "\(simd_distance(at, lit)) m from where the light was that shows them where it will be")
            went.append((simd_length(at), atan2(at.x, at.y) - atan2(ahead.x, ahead.y)))
            angler.engine.ask(.strike)
            #expect(angler.wait(9) { angler.fisher == nil })
        }
        #expect(went[3].far > went[2].far + 0.9 && went[1].round > went[0].round + 0.2 && went[2].round < went[0].round - 0.2, "\(went)")
    }

    // MARK: - Where they can

    /// They have to stand there, with their rod and both hands for it, and look at the water.
    @Test func itIsOfferedWhereThereIsWaterAhead() throws {
        let angler = try ashore(), engine = angler.engine, here = angler.isle.place
        #expect(angler.news.offer.tap == .fish)
        angler.look(at: here * 2 - angler.home)
        #expect(angler.news.offer.tap != .fish, "that is the land")
        angler.look(at: angler.home)
        #expect(angler.news.offer.tap == .fish)
        // Nobody is asked that in passing.
        engine.write { $0.input = SIMD2(1, 0) }
        angler.wait(0.2) { false }
        #expect(!angler.wait(0.6) { angler.news.offer.tap == .fish })
        engine.write { $0.input = .zero }
        // And from up there the cord does not get there.
        let terrain = angler.isle.terrain, off = simd_normalize(here - angler.home)
        let up = try #require(stride(from: 1.0, to: 30, by: 0.5).map { here + off * $0 }.first { terrain.height(atX: $0.x, z: $0.y) > terrain.definition.seaLevel + AnglingRules.dry + 0.1 })
        engine.player.place(x: up.x, z: up.y, on: terrain)
        angler.look(at: angler.home)
        #expect(angler.news.offer.tap != .fish)
    }

    /// Whoever has no rod is not asked, and is not told either.
    @Test func withoutARodThereIsNoFishing() throws {
        let angler = try ashore(tools: [.axe, .spear, .spade])
        #expect(angler.news.offer.tap != .fish && angler.news.noRoomFor == nil)
        angler.engine.ask(.fish)
        angler.wait(1) { false }
        #expect(angler.fisher == nil && angler.state == .none)
    }

    /// Whoever has as many as they can carry is told so, and not asked.
    @Test func withAsManyAsTheyCanCarryTheyAreTold() throws {
        let angler = try ashore(with: Stock(fish: PackRules.most))
        #expect(angler.news.offer.tap != .fish && angler.news.noRoomFor == .fish)
        angler.look(at: angler.isle.place * 2 - angler.home)
        #expect(angler.news.noRoomFor == nil)
        // And with room for one more they are after that one.
        let other = try ashore(with: Stock(fish: PackRules.most - 1))
        #expect(other.news.offer.tap == .fish && other.news.noRoomFor == nil && other.hook() && other.pull { other.news.line.catches == 1 })
        #expect(other.wait(8) { other.state == .isIdle } && other.news.carried.fish == PackRules.most && other.wait(1) { other.news.noRoomFor == .fish } && other.news.offer == .nothing)
    }

    /// As long as they have it in front of them they have no hand for anything else, and nobody offers them that.
    @Test func theirHandsAreFull() throws {
        let angler = try ashore(with: Stock(wood: 8, stone: 8), tools: [.rod, .spear, .spade]), engine = angler.engine
        #expect(angler.news.offer.tap == .fish && angler.news.aim == .atHand, "an axe they can make anywhere")
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
        #expect(angler.news.aim == .none && angler.news.spade == .nothing)
        for request in [IslandEngine.Request.aim, .level] { engine.ask(request) }
        angler.wait(0.5) { false }
        #expect(angler.state == .waits(isUnder: false) && engine.player.errands.count == 1)
    }

    // MARK: - What can go wrong

    /// Too late, torn off, and not held on to: all of that they notice, and have nothing for it.
    @Test func whatGetsAwayIsNotTheirs() throws {
        let angler = try ashore(), engine = angler.engine
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) } && angler.wait(90) { angler.state == .waits(isUnder: true) })
        #expect(angler.wait(3) { angler.news.line.losses == 1 } && angler.state == .waits(isUnder: false), "it is still out there, for the next one")
        #expect(angler.wait(90) { angler.state == .waits(isUnder: true) })
        engine.ask(.strike)
        #expect(angler.wait(1) { angler.isFighting })
        engine.write { $0.held = .haul }
        #expect(angler.wait(60) { angler.news.line.losses == 2 || angler.news.line.catches == 1 })
        engine.write { $0.held = nil }
        #expect(angler.news.line.losses == 2 && angler.wait(3) { angler.state == .isIdle }, "whoever pulls all the time has torn it off")
        #expect(angler.hook())
        var notes: [Fight.Note] = []
        func isRid() -> Bool {
            if case .fights(_, let note?) = angler.state { notes.append(note) }
            return angler.news.line.losses == 3
        }
        #expect(angler.wait(30, until: isRid) && angler.wait(3) { angler.state == .isIdle }, "whoever does not pull at all is rid of it")
        #expect(!notes.isEmpty && notes.allSatisfy { $0 == .hold }, "nobody pulls for them")
        #expect(angler.news.carried == .none && angler.news.line.catches == 0 && angler.gone == 0)
    }

    /// How far they have got when something comes in between.
    enum Moment: CaseIterable { case draws, flies, waits, isUnder, fights, hangs, looks, idles }
    private func come(to moment: Moment, _ angler: Angler) -> Bool {
        let engine = angler.engine
        switch moment {
        case .draws:
            engine.ask(.fish)
            return angler.wait(3) { (angler.fisher?.drawn ?? 0) > 0.6 }
        case .flies:
            engine.ask(.fish)
            return angler.wait(5) { engine.hooking.cord.isFlying }
        case .waits:
            engine.ask(.fish)
            return angler.wait(6) { angler.state == .waits(isUnder: false) } && !angler.wait(1) { false }
        case .isUnder:
            engine.ask(.fish)
            return angler.wait(90) { angler.state == .waits(isUnder: true) }
        case .fights: return angler.hook() && !angler.wait(0.6) { false }
        case .hangs: return angler.hook() && angler.pull { angler.news.line.catches == 1 } && !angler.wait(0.5) { false }
        case .looks: return angler.hook() && angler.pull { angler.news.line.catches == 1 } && angler.wait(4) { angler.fisher?.raises == 1 }
        case .idles:
            engine.ask(.fish)
            guard angler.wait(6, until: { angler.state == .waits(isUnder: false) }) else { return false }
            engine.ask(.strike)
            return angler.wait(3) { angler.state == .isIdle }
        }
    }

    /// **Nobody is kept from walking off.** They take the rod along onto their back, and nothing of it is left out there. What they have out of the water by then is theirs.
    @Test(arguments: Moment.allCases) func whoeverWalksOffTakesItAlong(_ moment: Moment) throws {
        let angler = try ashore(), engine = angler.engine, from = angler.isle.place
        try #require(come(to: moment, angler), "they never got there")
        engine.write { $0.input = SIMD2(0, -1) }
        #expect(angler.wait(0.2) { angler.news.offer.main != .strike && angler.news.offer.main != .haul })
        // Nothing has to do with the hook any more from when it is out of the water, and not only once all of it is on their back.
        #expect(angler.wait(0.6) { engine.hooking.angling == nil && angler.taken == 0 } && angler.fisher != nil)
        #expect(angler.wait(6) { angler.fisher == nil && engine.player.errands.isEmpty }, "\(angler.fisher?.stage as Any)")
        #expect(simd_distance(angler.isle.place, from) > 1, "\(simd_distance(angler.isle.place, from)) m")
        engine.write { $0.input = .zero }
        angler.wait(1) { false }
        #expect(angler.state == .none && engine.hooking.angling == nil && engine.hooking.cord.isBound && angler.isle.harness.bent == nil && engine.hooking.root.childNodes.allSatisfy { $0.isHidden })
        #expect(angler.taken == 0, "one of them is still on it")
        let hasOne = moment == .hangs || moment == .looks
        #expect(angler.news.carried == (hasOne ? .one(.fish) : .none) && angler.gone == (hasOne ? 1 : 0))
    }

    /// Where none of them live one comes by from the deep, and that is one more than there are. Whoever leaves for the title while it has to do with the hook has all of them as they were.
    @Test(arguments: [Moment.waits, .isUnder, .fights, .hangs]) func theOneThatCameByIsGoneWhenTheyAre(_ moment: Moment) throws {
        let angler = try ashore(nil), engine = angler.engine, all = engine.fauna.shoals.homes.count * FishRules.school
        try #require(come(to: moment, angler), "they never got there")
        #expect(angler.wait(30) { angler.wilds.fish.count == all + 1 }, "none has come by")
        engine.write { ($0.framing, $0.glide) = (.title, 0) }
        angler.wait(1) { false }
        #expect(engine.hooking.angling == nil && angler.wilds.fish.count == all && angler.taken == 0)
    }

    /// Whoever walks off with it in their hand puts it away first, and is not asked whether they want to go on before they have a hand for that. That is so without the view that comes round as well.
    @Test(arguments: [false, true]) func theyAreAskedAgainOnceItIsInTheirSack(isStill: Bool) throws {
        let angler = try ashore(), engine = angler.engine
        engine.write { $0.isStill = isStill }
        try #require(come(to: .hangs, angler), "they never got there")
        engine.write { $0.input = SIMD2(0, -1) }
        angler.wait(0.2) { false }
        engine.write { $0.input = .zero }
        let casts = angler.news.line.casts
        #expect(angler.wait(12) { angler.news.offer.tap == .fish })
        engine.ask(.fish)
        #expect(angler.wait(8) { angler.news.line.casts == casts + 1 }, "they were asked, and nothing came of it")
        #expect(angler.news.carried == .one(.fish))
    }

    /// As soon as they have walked off they can do everything else again, and do not have to wait until the rod is on their back.
    @Test func whoeverWalksOffHasTheirHandsFreeForSomethingElse() throws {
        let angler = try ashore(), engine = angler.engine
        try #require(come(to: .waits, angler))
        #expect(engine.reported.offer == Offer(tap: .strike))
        engine.write { $0.input = SIMD2(0, -1) }
        #expect(angler.wait(1) { simd_length(engine.player.velocity) > 1 })
        engine.write { $0.input = .zero }
        #expect(angler.wait(1) { angler.news.offer.main != nil } && angler.fisher != nil, "\(angler.news.offer), \(angler.fisher?.stage as Any)")
    }

    /// Whoever passes out, and whoever leaves for the title, has it on their back, and nothing is on it any more.
    @Test(arguments: [Moment.flies, .isUnder, .fights, .hangs, .looks], [false, true]) func whoeverIsGoneHasItOnTheirBack(_ moment: Moment, isOut: Bool) throws {
        let angler = try ashore(), engine = angler.engine, harness = angler.isle.harness
        try #require(come(to: moment, angler), "they never got there")
        if isOut {
            engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: angler.isle.today)
        } else {
            engine.write { ($0.framing, $0.glide) = (.title, 0) }
        }
        angler.wait(3) { false }
        #expect(engine.driver.state.isDead == isOut && angler.fisher == nil && engine.hooking.angling == nil && engine.hooking.cord.isBound && harness.bent == nil)
        #expect(engine.hooking.root.childNodes.allSatisfy { $0.isHidden } && !harness.rod.isHidden && angler.news.line.state == .none)
        let off = simd_distance(harness.rod.simdTransform.columns.3, harness.shouldered.columns.3)
        #expect(off < 0.01, "\(off) m off")
        // What was out of the water by then is theirs.
        let hasOne = moment == .hangs || moment == .looks
        #expect(engine.driver.belongings.carried == (hasOne ? .one(.fish) : .none), "\(engine.driver.belongings.carried)")
    }

    // MARK: - Where the view goes

    /// Where something is in their picture: from -1 to 1 across it and up it, and how far from the eye.
    private func seen(_ at: SIMD3<Float>, by angler: Angler) -> (x: Double, y: Double, far: Double) {
        let shot = angler.engine.camera.shot, ahead = simd_normalize(shot.aim - shot.eye), right = simd_normalize(simd_cross(ahead, SIMD3(0, 1, 0))), up = simd_cross(right, ahead)
        let way = SIMD3<Double>(at) - shot.eye, far = simd_dot(way, ahead), half = tan(shot.fov * .pi / 360)
        return (simd_dot(way, right) / far / half / 2.17, simd_dot(way, up) / far / half, far)
    }
    /// How near the straight line from the eye to there comes to them: the middle of them, and as high as they are.
    private func past(_ at: SIMD3<Float>, _ angler: Angler) -> Double {
        let eye = angler.engine.camera.shot.eye, a = SIMD2(eye.x, eye.z), b = SIMD2(Double(at.x), Double(at.z)), here = angler.isle.place
        let part = min(max(simd_dot(here - a, b - a) / simd_length_squared(b - a), 0), 1), high = eye.y + (Double(at.y) - eye.y) * part - Double(angler.engine.player.simdWorldPosition.y)
        return high > 1.75 ? 1 : simd_distance(here, a + (b - a) * part)
    }

    /// **The float is in the middle of their picture**, wherever they looked when they threw it out, and they are not in the way. The finger turns the view as ever from there.
    @Test(arguments: [0, 6]) func theyHaveItInTheMiddleOfThePicture(_ n: Int) throws {
        let angler = try ashore(n), engine = angler.engine, heading = engine.told.heading
        for (turn, pitch) in [(0, 0.16), (0.2, 0.3), (-0.2, 0.05)] as [(Double, Double)] {
            engine.write { ($0.heading, $0.pitch) = (heading + turn, pitch) }
            angler.wait(2) { false }
            engine.ask(.fish)
            #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
            angler.wait(0.5) { false }
            let float = engine.hooking.cord.float, at = seen(float, by: angler)
            #expect(abs(at.x) < 0.08 && (-0.35...0.05).contains(at.y) && at.far < 8.5, "\(at)")
            #expect(past(float, angler) > 0.4, "they are in the way: \(past(float, angler)) m")
            // And a finger that goes across the glass meanwhile does what it always does.
            let before = angler.middle
            engine.write { ($0.heading, $0.pitch) = ($0.heading + 0.25, $0.pitch) }
            angler.wait(1) { false }
            #expect(simd_distance(before, angler.middle) > 1, "\(simd_distance(before, angler.middle)) m")
            engine.ask(.strike)
            #expect(angler.wait(9) { angler.fisher == nil })
        }
    }

    /// As long as one is on the hook it is in the picture, and they are not in front of it.
    @Test(arguments: [0, 3]) func theyNeverLoseSightOfTheOneThatTheyPullAt(_ n: Int) throws {
        let angler = try ashore(n), engine = angler.engine
        #expect(angler.hook())
        var (worst, near) = ((x: 0.0, y: 0.0, far: 0.0), Double.infinity)
        #expect(angler.pull {
            guard angler.isFighting, let id = engine.hooking.angling?.fish else { return angler.news.line.catches == 1 }
            let fish = angler.wilds.fish[id], at = SIMD3(Float(fish.place.x), Float(angler.isle.terrain.definition.seaLevel - fish.under), Float(fish.place.y)), spot = seen(at, by: angler)
            if max(abs(spot.x), abs(spot.y)) > max(abs(worst.x), abs(worst.y)) { worst = spot }
            near = min(near, past(at, angler))
            return angler.news.line.catches == 1
        })
        #expect(abs(worst.x) < 0.7 && abs(worst.y) < 0.85, "\(worst)")
        #expect(near > 0.3, "\(near) m past them")
    }

    /// **How hard one pulls is to be seen by how far the rod bends**, and so all of it is in the picture, up to its tip, from soon after they have pulled it up until they nearly have
    /// the fish. And when they have lost it, or have it, the view is as close to the float again as before.
    @Test(arguments: [0, 3]) func theyHaveTheWholeRodInThePicture(_ n: Int) throws {
        let angler = try ashore(n), engine = angler.engine
        #expect(angler.hook())
        angler.wait(0.9) { false }
        var (highest, lowest) = ((y: -1.0, far: 0.0), (y: 1.0, far: 0.0))
        #expect(angler.pull {
            guard angler.isFighting, let id = engine.hooking.angling?.fish else { return angler.news.line.catches == 1 }
            let fish = angler.wilds.fish[id], far = simd_distance(fish.place, angler.isle.place), tip = seen(engine.hooking.cord.tip, by: angler).y
            let at = seen(SIMD3(Float(fish.place.x), Float(angler.isle.terrain.definition.seaLevel - fish.under), Float(fish.place.y)), by: angler).y
            if far > 2.6, tip > highest.y { highest = (tip, far) }
            if at < lowest.y { lowest = (at, far) }
            return angler.news.line.catches == 1
        })
        #expect(highest.y < 0.97 && lowest.y > -0.85, "the tip is at \(highest), and the fish at \(lowest)")
        #expect(angler.wait(9) { angler.news.carried.fish == 1 && angler.news.offer.tap == .fish })
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
        angler.wait(0.5) { false }
        #expect(abs(engine.camera.shot.fov - FollowCamera.float.fov) < 0.5, "\(engine.camera.shot.fov)")
    }

    /// **The view comes round to what they have caught**: that and their face are in it, one beside the other. And when it is in the sack they look at the water again.
    @Test(arguments: [false, true]) func theViewComesRoundToWhatTheyHaveCaught(isStill: Bool) throws {
        let angler = try ashore(), engine = angler.engine
        engine.write { $0.isStill = isStill }
        #expect(angler.hook())
        let spot = engine.hooking.cord.float, fov = (isStill ? FollowCamera.float : FollowCamera.fight).fov
        angler.wait(1.5) { false }
        #expect(angler.isFighting && abs(engine.camera.shot.fov - fov) < 0.5, "\(engine.camera.shot.fov)")
        #expect(angler.pull { angler.news.line.catches == 1 })
        func way() -> Double { let shot = engine.camera.shot; return atan2(shot.aim.x - shot.eye.x, shot.aim.z - shot.eye.z) }
        #expect(angler.wait(4) { angler.fisher?.raises == 1 })
        let round = remainder(way() - engine.player.facing, 2 * .pi)
        guard !isStill else { return #expect(abs(round) < 0.6, "nothing goes round of itself for whoever has asked for that: \(round)") }
        #expect((-1.8 ... -1.4).contains(round), "\(round)")
        let person = try #require(engine.player.person), face = person.bones[try #require(person.figure.bone("Head"))].simdWorldPosition, body = try #require(engine.hooking.body).node.simdWorldPosition
        for place in [face, body] { #expect(abs(seen(place, by: angler).x) < 0.5 && abs(seen(place, by: angler).y) < 0.75, "\(seen(place, by: angler))") }
        #expect(abs(seen(face, by: angler).x - seen(body, by: angler).x) > 0.05 && seen(body, by: angler).far < 2.8)
        // It is long, high and flat, and the flat side of it is the one to look at.
        let fish = try #require(engine.hooking.body).node, flat = simd_make_float3(fish.simdWorldTransform.columns.0), toEye = simd_normalize(engine.camera.simdWorldPosition - body)
        #expect(abs(simd_dot(simd_normalize(flat), toEye)) > 0.7, "\(simd_dot(simd_normalize(flat), toEye))")
        #expect(angler.wait(4) { angler.news.carried.fish == 1 })
        // That is when they can go on, and the next one goes to where the last one went, and not to where they looked at the fish.
        #expect(angler.wait(0.8) { angler.news.offer.tap == .fish })
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.news.line.casts == 2 })
        let off = simd_distance(engine.hooking.cord.float, spot)
        #expect(off < 0.3, "\(off) m from there")
    }

    /// Whoever turns the view before they swing it out again has that one in the middle of their picture as well, and the picture does not go anywhere else first.
    @Test func theNextOneIsInTheMiddleAsWell() throws {
        let angler = try ashore(), engine = angler.engine
        try #require(come(to: .idles, angler), "they never got there")
        var last = SIMD3<Float>.zero
        for turn in [0.35, -0.3, 0] {
            engine.write { $0.heading += turn }
            angler.wait(1) { false }
            let (before, casts) = (angler.middle, angler.news.line.casts)
            var most = 0.0
            engine.ask(.fish)
            #expect(angler.wait(6) {
                most = max(most, simd_distance(angler.middle, before))
                return angler.news.line.casts == casts + 1
            })
            #expect(most < 0.4, "\(most) m, \(turn) round")
            angler.wait(1) { false }
            let at = seen(engine.hooking.cord.float, by: angler)
            #expect(abs(at.x) < 0.08 && (-0.35...0.05).contains(at.y), "\(at)")
            // Whoever has not turned the view since gets it to where the last one was.
            let off = simd_distance(engine.hooking.cord.float, last)
            #expect(turn != 0 || off < 0.15, "\(off) m from the last one")
            last = engine.hooking.cord.float
            engine.ask(.strike)
            #expect(angler.wait(3) { angler.state == .isIdle })
        }
    }

    // MARK: - What is to be seen

    /// The sea is hit where the float comes down, and where a fish breaks it.
    @Test func theSeaIsHit() throws {
        let angler = try ashore(), engine = angler.engine
        func rings() -> Int { engine.splashes.ripples.all.count }
        #expect(rings() == 0)
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.news.line.casts == 1 } && rings() == 1)
        let float = engine.hooking.cord.float, ring = try #require(engine.splashes.ripples.all.first)
        #expect(simd_distance(SIMD2(Double(float.x), Double(float.z)), ring.at) < 0.05)
        // And the sea is drawn with it.
        var sea: SCNMaterial?
        engine.scene.rootNode.enumerateHierarchy { node, _ in
            for paint in node.geometry?.materials ?? [] where paint.value(forKey: "seaRings") != nil { sea = paint }
        }
        let drawn = try #require(sea?.value(forKey: "seaRings") as? NSValue).scnMatrix4Value
        #expect(simd_distance(SIMD2(Double(drawn.m11), Double(drawn.m12)), ring.at) < 0.01)
    }

    // MARK: - What is to be heard

    /// **They hear all of it, from where it is:** the float that comes down, somebody at the hook, what has taken it, what fights, and what hangs there and flaps. Each of those once for
    /// every time that it happens.
    @Test func itIsHeardAsWell() throws {
        let angler = try ashore(), engine = angler.engine, here = angler.isle.place
        var heard: [(what: Noise, at: SIMD2<Double>, when: Double)] = [], clock = 0.0, unseen: [Noise] = []
        /// What is in this picture. Whenever the water is heard there is a ring in it.
        func note() {
            clock += 1.0 / 30
            heard += engine.hooking.noises.map { ($0.what, $0.at, clock) }
            for noise in engine.hooking.noises where ![.swish, .creak, .flap, .cord].contains(noise.what) && !engine.hooking.splashes.contains(where: { $0.at == noise.at }) { unseen.append(noise.what) }
        }
        @discardableResult func listen(_ seconds: Double, until isSo: () -> Bool) -> Bool {
            angler.wait(seconds) {
                note()
                return isSo()
            }
        }
        func all(_ noise: Noise) -> [SIMD2<Double>] { heard.filter { $0.what == noise }.map(\.at) }
        func float() -> SIMD2<Double> { SIMD2(Double(engine.hooking.cord.float.x), Double(engine.hooking.cord.float.z)) }

        angler.wilds.sound.rewind()
        engine.ask(.fish)
        #expect(listen(6) { angler.news.line.casts == 1 } && heard.map(\.what) == [.plop] && angler.wilds.sound.own.filter { $0 == .swish }.count == 1)
        let down = float(), loud = angler.wilds.sound.sources(of: .plop)
        #expect(simd_distance(try #require(all(.plop).first), down) < 0.1)
        #expect(loud.count == 1 && abs((loud.first??.away ?? 0) - simd_distance(down, here)) < 0.2, "\(loud)")
        #expect(listen(90) { angler.news.line.bites == 1 })
        let nibbles = all(.nibble), gulps = all(.gulp)
        #expect(angler.news.line.nibbles > 0 && nibbles.count == angler.news.line.nibbles && gulps.count == 1 && (nibbles + gulps).allSatisfy { simd_distance($0, down) < 0.3 })

        heard = []
        engine.ask(.strike)
        #expect(listen(1) { angler.isFighting } && all(.swish) == [here] && all(.creak).isEmpty, "\(heard)")
        engine.write { $0.held = .haul }
        #expect(listen(0.3) { !all(.creak).isEmpty } && all(.creak) == [here], "it has to bend")
        engine.write { $0.held = nil }
        var fights: [(heard: SIMD2<Double>, is: SIMD2<Double>)] = [], was = angler.news.line.dashes
        #expect(angler.pull {
            note()
            if angler.news.line.dashes > was { (fights, was) = (fights + [(all(.thrash).last ?? .zero, float())], angler.news.line.dashes) }
            return angler.news.line.catches == 1
        })
        #expect(was > 0 && all(.thrash).count == was && fights.allSatisfy { simd_distance($0.heard, $0.is) < 0.6 }, "\(fights)")
        #expect(all(.leap(isDown: true)).count == 1, "it breaks the water for the last time")

        // And then it hangs there.
        (heard, clock) = ([], 0)
        #expect(listen(8) { angler.news.carried == .one(.fish) })
        let flaps = heard.filter { $0.what == .flap }.map(\.when)
        #expect(flaps.count == 2 && flaps[0] < 0.15 && abs(flaps[1] - flaps[0] - 1.9) < 0.1, "\(flaps)")
        #expect(all(.cord) == [here] && abs((heard.last { $0.what == .cord }?.when ?? 0) - clock) < 0.05, "it is in their sack")
        #expect(unseen.isEmpty, "\(unseen)")
    }

    /// **Whoever does the wrong thing hears it as well:** for as long as they pull at one that wants to be off the rod goes on creaking, over and over. And what gets away is heard, too.
    @Test func itCreaksForAsLongAsItIsTooMuch() throws {
        let angler = try ashore(), engine = angler.engine
        #expect(angler.hook())
        engine.write { $0.held = .haul }
        var creaks: [(at: Double, isDashing: Bool)] = [], clock = 0.0, leaps = 0, rings = 0
        #expect(angler.wait(60) {
            clock += 1.0 / 30
            let isDashing = if case .fights(isDashing: true, _) = angler.state { true } else { false }
            creaks += engine.hooking.noises.filter { $0.what == .creak }.map { _ in (clock, isDashing) }
            leaps += engine.hooking.noises.filter { $0.what == .leap(isDown: true) }.count
            if angler.news.line.losses == 1 { rings = engine.hooking.splashes.count }
            return angler.news.line.losses == 1
        })
        #expect(creaks.filter(\.isDashing).count >= 2 && zip(creaks, creaks.dropFirst()).allSatisfy { $1.at - $0.at > 0.35 } && leaps == 1 && rings == 1, "\(creaks), \(leaps), \(rings)")
    }

    /// Too late, or nothing on it: all that there is to be heard of it is a drop.
    @Test func nothingOnItIsHardlyHeard() throws {
        let angler = try ashore(), engine = angler.engine
        engine.ask(.fish)
        #expect(angler.wait(6) { angler.state == .waits(isUnder: false) })
        engine.ask(.strike)
        var heard: [Noise] = []
        #expect(angler.wait(3) { heard += engine.hooking.noises.map(\.what); return angler.state == .isIdle })
        #expect(heard == [.swish, .nibble], "\(heard)")
    }

    /// Everything about it has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutItIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), hooking = wilds.engine.hooking, tackle = try #require(hooking.tackle), body = try #require(hooking.body)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            #expect([tackle.root, tackle.float, tackle.hook, tackle.string, body.node, body.near, body.far].allSatisfy { !$0.isHidden } && simd_distance(tackle.float.simdWorldPosition, eye) < 5 && simd_distance(body.node.simdWorldPosition, eye) < 5)
        }
        for _ in 0..<3 { wilds.isle.frame() }
        #expect(tackle.root.isHidden && body.node.isHidden && hooking.root.parent === wilds.engine.scene.rootNode)
    }

    /// **The feather is what they look at, and it can be seen by day and by night**, wherever the light comes from: it is white, and so thin that light comes through it.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"), arguments: [2, 9]) func theFeatherIsSeenAtAnyHour(_ n: Int) throws {
        let angler = try ashore(n), engine = angler.engine, size = CGSize(width: 1562, height: 720), lens = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let float = try #require(engine.hooking.tackle?.float)
        (lens.scene, lens.pointOfView) = (engine.scene, engine.camera)
        for hour in [0.08, 0.3, 0.5, 0.66, 0.9] {
            engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            angler.stand()
            engine.ask(.fish)
            #expect(angler.wait(6) { angler.state == .waits(isUnder: false) }, "at \(hour)")
            angler.wait(1.2) { false }
            let (wide, high) = (Int(size.width), Int(size.height))
            let bytes: [UInt8] = try autoreleasepool {
                SCNTransaction.flush()
                let image = try #require(lens.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
                var bytes = [UInt8](repeating: 0, count: wide * high * 4)
                CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
                return bytes
            }
            // Half way up the white of it.
            let at = seen(float.simdConvertPosition(SIMD3(0.006, 0.10, 0), to: nil), by: angler), x = Int((1 + at.x) / 2 * Double(wide)), y = Int((1 - at.y) / 2 * Double(high))
            func bright(_ x: Int, _ y: Int) -> Double { let i = (min(max(y, 0), high - 1) * wide + min(max(x, 0), wide - 1)) * 4; return 0.21 * Double(bytes[i]) + 0.72 * Double(bytes[i + 1]) + 0.07 * Double(bytes[i + 2]) }
            let white = (-1...1).map { bright(x + $0, y) }.max()!, sea = (20...40).flatMap { [bright(x - $0, y), bright(x + $0, y)] }.sorted()[21]
            #expect(white > 1.25 * sea, "at \(hour): \(white), and the sea beside it \(sea)")
        }
    }

    /// It has the light and the air of the hour.
    @Test func itIsInTheLightOfTheHour() throws {
        let angler = try ashore(), engine = angler.engine, paints = engine.hooking.outdoors
        #expect(paints.count == 3)
        for hour in [0.1, 0.4, 0.65] {
            engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            angler.isle.frame()
            let state = SkyState(timeOfDay: hour)
            for paint in paints {
                let sun = SIMD4<Float>(try #require(paint.value(forKey: "skySun") as? NSValue).scnVector4Value)
                #expect(simd_distance(sun, SIMD4(state.sun, state.sunDisc)) < 0.02, "at \(hour): \(sun)")
            }
        }
    }
}
