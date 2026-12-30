import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The crabs on the real island, from the wet sand to the sack of whoever catches one.
///
/// What they do is tested where it is decided, in `CrabsTests`, and what that looks like in `CrabBodyTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandCrabTests: DrivesAnIsland {
    /// Up the beach from one of them, and looking at it. It has not seen anybody yet.
    private func ashore(_ away: Double, from n: Int = 0, with stock: Stock = .none) throws -> Wilds {
        let wilds = try wilds(with: stock), engine = wilds.engine, terrain = wilds.isle.terrain
        engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: engine.obstacles, camps: [])
        let crab = wilds.crabs[n].place, ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1)
        func at(_ way: Double, _ off: Double) -> SIMD2<Double> { crab - SIMD2(sin(way), cos(way)) * off }
        func high(_ way: Double) -> Double { terrain.height(atX: at(way, away).x, z: at(way, away).y) }
        let open = ways.filter { way in
            stride(from: 0.4, through: away, by: 0.4).allSatisfy { off in engine.obstacles.isClear(x: at(way, off).x, z: at(way, off).y, radius: 0.5) }
        }
        let way = try #require(open.max { high($0) < high($1) }), place = at(way, away)
        engine.player.place(x: place.x, z: place.y, facing: way, on: terrain)
        engine.write { $0.heading = way }
        wilds.isle.frame()
        return wilds
    }
    private func body(_ wilds: Wilds, _ n: Int) throws -> CrabBody { try #require(wilds.engine.fauna.shells).bodies[n] }
    /// They walk up to it with their thumb on the stick, and ask for it as soon as they can.
    private func chase(_ wilds: Wilds, _ n: Int = 0, thumb: Double = 1) throws {
        let engine = wilds.engine, isle = wilds.isle
        try #require(isle.wait(8) {
            let way = wilds.crabs[n].place - isle.place
            engine.write { ($0.input, $0.heading) = (SIMD2(0, thumb), atan2(way.x, way.y)) }
            return simd_length(way) < 2.2
        } != nil, "they never got near it")
        engine.ask(.takeWhole(.crab(n)))
        isle.frame()
    }

    // MARK: - What is to be seen

    /// **What is to be seen is where they are**, and nothing of those that are in the sand or a long way off.
    @Test func everyOneOfThemIsThere() throws {
        let wilds = try ashore(9), shells = try #require(wilds.engine.fauna.shells), terrain = wilds.isle.terrain
        #expect(wilds.crabs.count == 6 && shells.bodies.count == 6 && shells.root.parent != nil && !shells.root.isHidden)
        var off: Float = 0, wrong = 0, seen: Set<Int> = []
        wilds.isle.wait(20) {
            let eye = wilds.engine.camera.simdWorldPosition
            for (crab, body) in zip(wilds.crabs, shells.bodies) {
                let at = body.node.simdWorldPosition, meant = SIMD3(Float(crab.place.x), Float(terrain.height(atX: crab.place.x, z: crab.place.y)), Float(crab.place.y))
                if crab.sunk == 0 { off = max(off, simd_distance(at, meant)) }
                if body.node.isHidden != (crab.sunk == 1 || simd_distance(at, eye) > CrabBody.reach.gone) { wrong += 1 }
                if !body.node.isHidden { seen.insert(crab.id) }
            }
            return false
        }
        #expect(off < 0.01 && wrong == 0 && !seen.isEmpty && seen.count < 6, "\(off) m, \(wrong) of them seen or not seen by mistake, \(seen)")
    }

    /// Each of them moves in its own time, and not all of them as one.
    @Test func eachOfThemHasItsOwnTime() throws {
        let wilds = try ashore(9), bodies = try #require(wilds.engine.fauna.shells).bodies
        let still = zip(wilds.crabs, bodies).filter { $0.0.doing == .sits }.map { $0.1.pelt.bones.map(\.simdOrientation) }
        var alike = 0
        for (n, one) in still.enumerated() {
            for other in still.dropFirst(n + 1) {
                let off = zip(one, other).map { 1 - abs(simd_dot($0.vector, $1.vector)) }.max() ?? 0
                if off < 1e-6 { alike += 1 }
            }
        }
        #expect(still.count > 2 && alike == 0, "\(alike) pairs of \(still.count)")
    }

    /// **Their shadows fall as the sun has it**, at every hour, and what they are painted with has the light and the air of that hour as well.
    @Test func theirShadowsGoWithTheSun() throws {
        let wilds = try ashore(9), engine = wilds.engine, shells = try #require(engine.fauna.shells)
        func given(_ paint: SCNMaterial, _ key: String) throws -> SIMD4<Float> { SIMD4<Float>(try #require(paint.value(forKey: key) as? NSValue).scnVector4Value) }
        for hour in [0.1, 0.4, 0.65] {
            engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            wilds.isle.frame()
            let state = SkyState(timeOfDay: hour), shade = try given(shells.shade, "shadeSun"), air = try given(shells.shell, "skySun")
            #expect(simd_distance(shade, SIMD4(state.key, state.sunshine)) < 0.02, "at \(hour): \(shade)")
            #expect(simd_distance(air, SIMD4(state.sun, state.sunDisc)) < 0.02, "at \(hour): \(air)")
        }
    }

    /// Everything about them has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutThemIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), shells = try #require(wilds.engine.fauna.shells)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            let isThere = shells.bodies.allSatisfy { body in [body.node, body.pelt.near, body.pelt.far, body.shade].allSatisfy { !$0.isHidden } && simd_distance(body.node.simdWorldPosition, eye) < 5 }
            #expect(!shells.root.isHidden && isThere)
        }
        for _ in 0..<3 { wilds.isle.frame() }
        for (crab, body) in zip(wilds.crabs, shells.bodies) {
            let at = body.node.simdWorldPosition
            #expect(simd_distance(SIMD2(Double(at.x), Double(at.z)), crab.place) < 0.01 && abs(simd_length(body.node.simdWorldTransform.columns.0) - 1) < 1e-4)
        }
    }

    /// Whoever is on the title only stands there, and in the night that somebody sleeps through nobody sees any of them.
    @Test func onlyWhoeverIsAboutIsNoticed() throws {
        for framing in [Cinema.Framing.title, .follow] {
            let wilds = try wilds(opening: framing), first = wilds.crabs[0].place
            wilds.engine.player.place(x: first.x + 1, z: first.y, facing: 0, on: wilds.isle.terrain)
            wilds.isle.wait(2) { false }
            let isAtEase = switch wilds.crabs[0].doing { case .sits, .feeds, .goes: true; default: false }
            #expect(isAtEase == (framing == .title), "\(framing): \(wilds.crabs[0].doing)")
        }
        let site = try done(), engine = site.engine, shells = try #require(engine.fauna.shells)
        #expect(!shells.root.isHidden)
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        try #require(site.isle.wait(20) { engine.night?.isAsleep == true } != nil)
        site.isle.frame()
        let asleep = engine.fauna.crabs.all
        #expect(shells.root.isHidden)
        site.isle.wait(2) { false }
        #expect(engine.fauna.crabs.all == asleep && shells.root.isHidden)
    }

    /// A spear that comes down beside one sends it off.
    @Test func whatComesDownBesideItSendsItOff() throws {
        let wilds = try ashore(9)
        #expect(wilds.crabs[0].doing == .sits)
        wilds.engine.fauna.hear(.spear, at: wilds.crabs[0].place + SIMD2(0.5, 0))
        let isOff = if case .flees = wilds.crabs[0].doing { true } else { false }
        #expect(isOff)
    }

    // MARK: - Into the sack

    /// **They have one with their thumb on the stick the whole time**: it stays where it is with its claws up, they go up to it and get down, both of their hands
    /// are on its shell, and it is in the sack when they have put it away. Until then it is not theirs.
    @Test(arguments: 0..<6) func whoeverIsQuickCatchesOne(n: Int) async throws {
        let wilds = try ashore(6, from: n), engine = wilds.engine, isle = wilds.isle, body = try body(wilds, n)
        wilds.sound.rewind()
        try chase(wilds, n)
        let there = wilds.crabs[n].place
        #expect(wilds.crabs[n].isCaught && engine.player.errands.map(\.whole) == [.crab(n)])
        #expect(engine.driver.belongings.carried == .none, "it is theirs before they are there")
        #expect(isle.wait(5) { engine.player.held != nil } != nil, "they never got to it")
        #expect(simd_distance(wilds.crabs[n].place, there) < 0.12)
        // It is where it was, between their hands.
        let shell = body.node.simdConvertPosition(SIMD3(0, 0.066, 0), to: nil), palms = isle.palms
        let off = palms.map { simd_distance($0, shell) }
        #expect(off.allSatisfy { $0 < 0.16 }, "\(off) m from its shell")
        // And the others are where they were as well.
        for (crab, body) in zip(wilds.crabs, try #require(engine.fauna.shells).bodies) where crab.id != n {
            let at = body.node.simdWorldPosition
            #expect(simd_distance(SIMD2(Double(at.x), Double(at.z)), crab.place) < 0.05, "number \(crab.id) is at \(at)")
        }
        #expect(engine.driver.belongings.carried == .none && wilds.sound.own.contains(.stone))
        // From there it goes with them, without a jump, and not without them.
        var last = body.node.simdWorldPosition, jump: Float = 0, far: Float = 0, isSeen = true
        let after = isle.wait(4) {
            guard engine.player.held != nil else { return true }
            let at = body.node.simdWorldPosition, near = isle.palms.map { simd_distance($0, at) }.min() ?? 9
            (jump, far, last) = (max(jump, simd_distance(at, last)), max(far, near), at)
            isSeen = isSeen && !body.node.isHidden
            return false
        }
        #expect(after != nil && jump < 0.2 && far < 0.13 && isSeen, "it jumps \(jump) m and is \(far) m from their hands")
        #expect(wilds.crabs[n].sunk == 1 && body.node.isHidden && !engine.player.errands.contains { $0.whole != nil })
        await landed()
        #expect(engine.driver.belongings.carried == Stock(meat: 1) && wilds.heard.last.carried == Stock(meat: 1))
        #expect(try wilds.camp.stock() == Stock(meat: 1))
        // And off they go again: their thumb is still on the stick.
        engine.write { $0.input = SIMD2(0, 0.6) }
        #expect(isle.wait(2) { engine.player.pace > 0.8 } != nil)
    }

    /// **In the sea they get down to it as well.** It has run from them until it is under water, and they reach for it from the other side, where they are in it up to their hips.
    /// On their feet they would not get to it, and it would come up into their hands by itself.
    @Test(arguments: [0, 2, 5]) func theyGetDownToItInTheSea(n: Int) throws {
        let wilds = try ashore(5, from: n), engine = wilds.engine, isle = wilds.isle, terrain = isle.terrain, person = try #require(engine.player.person)
        func under(_ at: SIMD2<Double>) -> Double { terrain.definition.seaLevel - terrain.height(atX: at.x, z: at.y) }
        try #require(isle.wait(12) {
            let way = wilds.crabs[n].place - isle.place
            engine.write { ($0.input, $0.heading) = (SIMD2(0, 1), atan2(way.x, way.y)) }
            return under(wilds.crabs[n].place) > 0.34
        } != nil, "it never gets there")
        let crab = wilds.crabs[n].place, ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1)
        let out = try #require(ways.max { under(crab + SIMD2(sin($0), cos($0)) * 1.4) < under(crab + SIMD2(sin($1), cos($1)) * 1.4) }), at = crab + SIMD2(sin(out), cos(out)) * 1.4
        engine.player.place(x: at.x, z: at.y, facing: out + .pi, on: terrain)
        engine.write { ($0.input, $0.heading) = (.zero, out + .pi) }
        engine.ask(.takeWhole(.crab(n)))
        let head = try #require(person.figure.bone("Head"))
        var lowest = Double.infinity
        #expect(isle.wait(6) {
            lowest = min(lowest, Double(person.bones[head].simdWorldPosition.y) - terrain.definition.seaLevel)
            return engine.player.held != nil
        } != nil, "they never got to it")
        try #require(under(isle.place) > 0.38, "\(under(isle.place)) m: or this proves nothing")
        // Their hands are where it is on the bottom of the sea.
        let place = wilds.crabs[n].place, shell = SIMD3(Float(place.x), Float(terrain.height(atX: place.x, z: place.y)) + 0.066, Float(place.y))
        let off = isle.palms.map { simd_distance($0, shell) }
        #expect(off.allSatisfy { $0 < 0.16 }, "\(off) m from its shell")
        #expect(lowest > 0.1, "their head is \(lowest) m over the water")
        #expect(isle.wait(4) { engine.driver.belongings.carried == Stock(meat: 1) } != nil)
    }

    /// **Whoever walks off has not got it**, and it is off as well. That is so for whoever has let go of the stick since, and then goes somewhere else.
    @Test func whoeverWalksOffHasNotGotIt() async throws {
        let wilds = try ashore(6), engine = wilds.engine, isle = wilds.isle
        try chase(wilds)
        engine.write { $0.input = .zero }
        isle.wait(0.2) { false }
        try #require(wilds.crabs[0].isCaught && engine.player.held == nil, "or this proves nothing")
        wilds.sound.rewind()
        engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.4) { false }
        #expect(!wilds.crabs[0].isCaught && wilds.crabs[0].sunk < 1 && engine.player.errands.isEmpty)
        #expect(!wilds.sound.own.contains(.stone), "it sounds as if they had it")
        isle.wait(4) { false }
        await landed()
        #expect(engine.driver.belongings.carried == .none && wilds.heard.last.carried == .none)
        #expect(try wilds.camp.stock() == .none)
    }

    /// Whoever walks off with it in their hands puts it away as they go.
    @Test func whoeverHasItKeepsIt() throws {
        let wilds = try ashore(6), engine = wilds.engine, isle = wilds.isle
        try chase(wilds)
        engine.write { $0.input = .zero }
        try #require(isle.wait(5) { engine.player.held != nil } != nil)
        engine.write { $0.input = SIMD2(0, -1) }
        #expect(isle.wait(4) { engine.driver.belongings.carried == Stock(meat: 1) } != nil)
        #expect(wilds.crabs[0].sunk == 1 && !wilds.crabs[0].isCaught)
    }

    /// The player chooses who they are while somebody reaches for it, or has it in their hands already: whoever comes instead has it.
    @Test(arguments: [false, true]) func whoComesInsteadOfThemHasIt(isAtIt: Bool) throws {
        let wilds = try ashore(6), engine = wilds.engine, isle = wilds.isle
        try chase(wilds)
        try #require(isle.wait(5) { isAtIt ? engine.player.held != nil : engine.player.errands.first?.isBegun == true } != nil)
        try #require((engine.player.held != nil) == isAtIt, "or this proves nothing")
        engine.player.wear(try #require(Person(.man, in: .module)))
        #expect(isle.wait(6) { engine.driver.belongings.carried.meat == 1 && engine.player.errands.isEmpty } != nil, "they never get it")
        #expect(wilds.crabs[0].sunk == 1)
    }

    /// Whoever passes out over it has not got it. It is where it was, and in nobody's way.
    @Test func whoeverGoesDownOverItHasNotGotIt() throws {
        let wilds = try ashore(6), engine = wilds.engine, isle = wilds.isle
        try chase(wilds)
        try #require(isle.wait(5) { engine.player.held != nil } != nil)
        engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(0.2) { false }
        #expect(engine.driver.state.isDead && !wilds.crabs[0].isCaught && wilds.crabs[0].sunk < 1 && engine.driver.belongings.carried.meat == 0)
    }

    /// With no room for more meat they see that they have none, and cannot have it.
    @Test func withNoRoomForItItIsNotOffered() async throws {
        let wilds = try ashore(2.0, with: Stock(meat: PackRules.most)), engine = wilds.engine
        // It is within reach for a moment, if it runs or if it does not.
        engine.write { $0.input = .zero }
        wilds.isle.wait(0.2) { false }
        await landed()
        #expect(wilds.heard.last.offer.tap == nil && wilds.heard.last.noRoomFor == .meat, "\(wilds.heard.last.offer)")
        engine.ask(.takeWhole(.crab(0)))
        wilds.isle.frame()
        #expect(!wilds.crabs[0].isCaught && engine.player.errands.isEmpty)
    }

    /// The light is over the one that is meant, and goes with it.
    @Test func theLightIsOverIt() async throws {
        let wilds = try ashore(2.2), engine = wilds.engine, light = engine.marks.glint
        var far = 0.0, seen = 0
        wilds.isle.wait(1.5) {
            guard engine.fauna.whole(near: wilds.isle.place) != nil else { return false }
            let at = SIMD2(Double(light.simdPosition.x), Double(light.simdPosition.z))
            if light.opacity > 0.3 { (far, seen) = (max(far, simd_distance(at, wilds.crabs[0].place)), seen + 1) }
            return false
        }
        #expect(seen > 10 && far < 0.05, "\(far) m off, in \(seen) pictures")
        await landed()
    }

    /// **If it cannot be written down that they have it they do not have it**, and it is there as before.
    @Test func whatCannotBeWrittenDownIsNotTheirs() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z)
        let isle = try Isle(IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: true) { _ in }, terrain, forage(on: terrain)), engine = isle.engine
        isle.keepTime()
        engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: engine.obstacles, camps: [])
        let crab = engine.fauna.crabs.all[0].place
        engine.player.place(x: crab.x + 1.2, z: crab.y, facing: -.pi / 2, on: terrain)
        isle.frame()
        engine.ask(.takeWhole(.crab(0)))
        isle.frame()
        try #require(engine.fauna.crabs.all[0].isCaught)
        #expect(isle.wait(6) { !engine.fauna.crabs.all[0].isCaught } != nil)
        #expect(engine.driver.belongings.carried.meat == 0 && engine.fauna.crabs.all[0].sunk < 1 && engine.player.errands.isEmpty)
    }

    // MARK: - Another day

    /// **All of them are there every morning**, the one that they have taken as well. As long as it is the same day it is not.
    @Test func inTheMorningAllOfThemAreThere() throws {
        let wilds = try ashore(6), engine = wilds.engine, isle = wilds.isle
        try chase(wilds)
        engine.write { $0.input = .zero }
        try #require(isle.wait(6) { engine.driver.belongings.carried.meat == 1 } != nil)
        isle.wait(60) { false }
        #expect(wilds.crabs[0].sunk == 1)
        engine.wake(now: engine.wallClock())
        isle.frame()
        let shore = Shore(terrain: isle.terrain, obstacles: engine.obstacles)
        #expect(wilds.crabs.allSatisfy { $0.sunk == 0 && shore.isWet($0.place) } && wilds.crabs.count == 6)
    }
}
