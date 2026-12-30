import Foundation
import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// The hares on the real island, from the short grass to the sack of whoever gets one.
///
/// What they do is tested where it is decided, in `HaresTests`, and what that looks like in `HareBodyTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandHareTests: DrivesAnIsland {
    /// It is the same day in every one of them.
    private func morning(_ engine: IslandEngine) { engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: engine.obstacles, camps: []) }
    /// So far from one of them, and looking at it.
    private func meadow(_ away: Double = 17, from n: Int = 0, with stock: Stock = .none) throws -> Wilds {
        let wilds = try wilds(with: stock)
        morning(wilds.engine)
        try wilds.stand(away, from: wilds.hares[n].place)
        wilds.isle.frame()
        return wilds
    }
    /// They walk toward one of them until that is so.
    private func come(_ wilds: Wilds, to n: Int, thumb: Double = 1, until isSo: () -> Bool) -> Bool {
        let engine = wilds.engine, isle = wilds.isle
        defer { engine.write { $0.input = .zero } }
        return isle.wait(20) {
            let way = wilds.hares[n].place - isle.place
            engine.write { ($0.input, $0.heading) = (SIMD2(0, thumb), atan2(way.x, way.y)) }
            return isSo()
        } != nil
    }
    /// One of them has been hit, and they stand so far from it: before its nose, on its left, behind its tail or on its right.
    private func beside(_ side: Int = 0, _ away: Double = 2, with stock: Stock = .none) throws -> Wilds {
        let wilds = try wilds(with: stock), engine = wilds.engine
        morning(engine)
        engine.fauna.strike(hare: 0)
        try #require(wilds.isle.wait(2) { wilds.hares[0].isDown } != nil)
        let hare = wilds.hares[0], way = hare.heading + Double(side) * .pi / 2, place = hare.place + SIMD2(sin(way), cos(way)) * away
        try #require(engine.obstacles.isClear(x: place.x, z: place.y, radius: 0.4))
        engine.player.place(x: place.x, z: place.y, facing: way + .pi, on: wilds.isle.terrain)
        engine.write { $0.heading = way + .pi }
        wilds.isle.frame()
        return wilds
    }
    private func body(_ wilds: Wilds) throws -> HareBody { try #require(wilds.engine.fauna.furs).bodies[0] }
    private func isOff(_ hare: Hare) -> Bool { if case .flees = hare.doing { true } else { false } }

    // MARK: - What is to be seen

    /// **What is to be seen is where they are**, and nothing of those that are a long way off.
    @Test func everyOneOfThemIsThere() throws {
        let wilds = try meadow(), furs = try #require(wilds.engine.fauna.furs), terrain = wilds.isle.terrain
        #expect(wilds.hares.count == 6 && furs.bodies.count == 6 && furs.root.parent != nil && !furs.root.isHidden)
        var off: Float = 0, wrong = 0, seen: Set<Int> = []
        wilds.isle.wait(20) {
            let eye = wilds.engine.camera.simdWorldPosition
            for (hare, body) in zip(wilds.hares, furs.bodies) {
                let at = body.node.simdWorldPosition, meant = SIMD3(Float(hare.place.x), Float(terrain.height(atX: hare.place.x, z: hare.place.y)), Float(hare.place.y))
                off = max(off, simd_distance(at, meant))
                if body.node.isHidden != (simd_distance(at, eye) > HareBody.reach.gone) { wrong += 1 }
                if !body.node.isHidden { seen.insert(hare.id) }
            }
            return false
        }
        #expect(off < 0.01, "\(off) m")
        #expect(wrong == 0, "\(wrong) of them seen or not seen by mistake")
        #expect(!seen.isEmpty && seen.count < 6, "\(seen)")
    }

    /// **Whoever comes near one can see it**, as flat as it lies there, from most sides. Now and then there is a bush in between.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with")) func whoeverComesCanSeeIt() throws {
        let wilds = try wilds(with: .none), engine = wilds.engine, isle = wilds.isle, furs = try #require(engine.fauna.furs)
        let lens = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = try #require(engine.camera.camera), size = CGSize(width: 1311, height: 603), part = 48
        (lens.scene, lens.pointOfView) = (engine.scene, engine.camera)
        /// What is drawn round there.
        func picture(of spot: SIMD3<Float>) throws -> [UInt8] {
            let at = simd_float4x4(eye.projectionTransform(withViewportSize: size)) * engine.camera.simdWorldTransform.inverse * SIMD4(spot, 1)
            let x = Int((at.x / at.w + 1) / 2 * Float(size.width)), y = Int((1 - at.y / at.w) / 2 * Float(size.height))
            return try autoreleasepool {
                SCNTransaction.flush()
                let whole = try #require(lens.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage)
                let image = try #require(whole.cropping(to: CGRect(x: x - part / 2, y: y - part / 2, width: part, height: part)))
                var bytes = [UInt8](repeating: 0, count: part * part * 4)
                CGContext(data: &bytes, width: part, height: part, bitsPerComponent: 8, bytesPerRow: part * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(image, in: CGRect(x: 0, y: 0, width: part, height: part))
                return bytes
            }
        }
        /// Which dots are different with it and without it.
        func dots(of node: SCNNode, by least: Int) throws -> Set<Int> {
            let spot = node.simdWorldPosition, with = try picture(of: spot)
            node.isHidden = true
            let without = try picture(of: spot)
            node.isHidden = false
            func difference(_ dot: Int) -> Int {
                var sum = 0
                for colour in 0..<3 { sum += abs(Int(with[dot * 4 + colour]) - Int(without[dot * 4 + colour])) }
                return sum
            }
            return Set((0..<part * part).filter { difference($0) > least })
        }
        var sides = 0, seen = 0
        for n in wilds.hares.indices {
            var own: [Double] = []
            for side in 0..<6 {
                morning(engine)
                let hare = wilds.hares[n].place, way = Double(side) * .pi / 3, place = hare - SIMD2(sin(way), cos(way)) * 10.5
                guard engine.obstacles.isClear(x: place.x, z: place.y, radius: 0.5), isle.terrain.height(atX: place.x, z: place.y) > isle.terrain.definition.seaLevel else { continue }
                engine.player.place(x: place.x, z: place.y, facing: way, on: isle.terrain)
                engine.write { $0.heading = way }
                isle.frame()
                guard come(wilds, to: n, until: { wilds.hares[n].doing == .lies }) else { continue }
                isle.wait(0.5) { false }
                let node = furs.bodies[n].node, there = try dots(of: node, by: 30)
                // And as it is with nothing else in the world.
                let others = engine.scene.rootNode.childNodes.filter { !$0.isHidden && $0 !== furs.root && $0 !== engine.camera && $0.light == nil }
                others.forEach { $0.isHidden = true }
                let whole = try dots(of: node, by: 12)
                others.forEach { $0.isHidden = false }
                #expect(whole.count > 40, "number \(n) from side \(side): \(whole.count) dots")
                own.append(Double(there.intersection(whole).count) / Double(max(whole.count, 1)))
            }
            (sides, seen) = (sides + own.count, seen + own.filter { $0 > 0.4 }.count)
            #expect(own.count > 3 && own.filter { $0 > 0.4 }.count * 2 >= own.count, "number \(n): \(own)")
        }
        #expect(seen * 3 > sides * 2, "from \(seen) of \(sides) sides")
    }

    /// The sun falls on both of their bodies as it does on everything, at every hour.
    @Test func theirFurKnowsWhereTheSunIs() throws {
        let wilds = try wilds(), engine = wilds.engine, fur = try #require(engine.fauna.furs).fur
        for hour in [0.1, 0.6] {
            engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            wilds.isle.frame()
            let state = SkyState(timeOfDay: hour)
            for paint in [fur.sits, fur.runs] {
                func given(_ key: String) throws -> SIMD3<Float> { simd_make_float3(SIMD4<Float>(try #require(paint.value(forKey: key) as? NSValue).scnVector4Value)) }
                let (sun, air) = (try given("coatSun"), try given("skySun"))
                #expect(simd_distance(sun, state.key) < 0.02 && simd_distance(air, state.sun) < 0.02, "at \(hour): \(sun) and \(air)")
            }
        }
    }

    /// Everything about them has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutThemIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), furs = try #require(wilds.engine.fauna.furs)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            let isThere = furs.bodies.allSatisfy { body in
                [body.node, body.sits.root, body.sits.near, body.sits.far, body.runs.root, body.runs.near, body.runs.far].allSatisfy { !$0.isHidden } && simd_distance(body.node.simdWorldPosition, eye) < 5
            }
            #expect(!furs.root.isHidden && isThere)
        }
        for _ in 0..<3 { wilds.isle.frame() }
        for (hare, body) in zip(wilds.hares, furs.bodies) {
            let at = body.node.simdWorldPosition
            #expect(simd_distance(SIMD2(Double(at.x), Double(at.z)), hare.place) < 0.01 && abs(simd_length(body.node.simdWorldTransform.columns.0) - 1) < 1e-4)
            #expect(body.node.isHidden || body.sits.root.isHidden != body.runs.root.isHidden)
        }
    }

    // MARK: - What they notice

    /// **It lies down flat as they come, and is off before they get there.** Whoever creeps gets nearer to it than whoever walks as fast as they can.
    @Test func itHidesAndThenItIsOff() throws {
        var flat: [Double] = [], off: [Double] = []
        for thumb in [1.0, 0.3] {
            let wilds = try meadow(), isle = wilds.isle
            func away() -> Double { simd_distance(wilds.hares[0].place, isle.place) }
            var has = (listened: false, lain: false)
            try #require(come(wilds, to: 0, thumb: thumb) {
                switch wilds.hares[0].doing {
                case .listens: has.listened = true
                case .lies: if !has.lain { (has.lain, flat) = (true, flat + [away()]) }
                case .flees: off.append(away())
                default: break
                }
                return off.count > (thumb == 1 ? 0 : 1)
            }, "it let them come")
            #expect(has.listened && has.lain)
            isle.wait(3) { false }
            #expect(away() > 15, "\(away()) m")
        }
        #expect(abs(flat[0] - HareRules.flat(speed: LocomotionRules.walkSpeed)) < 0.5 && abs(off[0] - HareRules.off(speed: LocomotionRules.walkSpeed)) < 0.5, "\(flat), \(off)")
        #expect(flat[1] < flat[0] - 2 && off[1] < off[0] - 1, "\(flat), \(off)")
    }

    /// Whoever is on the title only stands there, and in the night that somebody sleeps through nobody sees any of them.
    @Test func onlyWhoeverIsAboutIsNoticed() throws {
        for framing in [Cinema.Framing.title, .follow] {
            let wilds = try wilds(opening: framing), first = wilds.hares[0].place
            wilds.engine.player.place(x: first.x + 3.5, z: first.y, facing: 0, on: wilds.isle.terrain)
            wilds.isle.wait(1) { false }
            #expect((wilds.hares[0].doing == .lies) == (framing == .follow), "\(framing): \(wilds.hares[0].doing)")
        }
        let site = try done(), engine = site.engine, furs = try #require(engine.fauna.furs)
        #expect(!furs.root.isHidden)
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        try #require(site.isle.wait(20) { engine.night?.isAsleep == true } != nil)
        site.isle.frame()
        let asleep = engine.fauna.hares.all
        #expect(furs.root.isHidden)
        site.isle.wait(2) { false }
        #expect(engine.fauna.hares.all == asleep && furs.root.isHidden)
    }

    /// A spear that comes down beside one sends it off, and so does a tree a good way away.
    @Test func whatComesDownNearItSendsItOff() throws {
        for (racket, away, isNear) in [(DeerRules.Racket.spear, 2.0, true), (.spear, 8, false), (.tree, 30, true), (.tree, 60, false)] {
            let wilds = try meadow()
            wilds.engine.fauna.hear(racket, at: wilds.hares[0].place + SIMD2(away, 0))
            #expect(isOff(wilds.hares[0]) == isNear, "\(racket) at \(away) m")
        }
    }

    // MARK: - With the spear

    /// **One that lies flat is theirs if they aim well**, each of the six: the dot tells them, it falls, and the spear stands in the ground through it.
    @Test(arguments: 0..<6) func whoeverAimsWellHitsIt(n: Int) async throws {
        let wilds = try meadow(from: n), engine = wilds.engine, terrain = wilds.isle.terrain, hunt = Hunt(wilds.isle, wilds.heard, wilds.sound, wilds.camp)
        try #require(come(wilds, to: n) { wilds.hares[n].doing == .lies }, "it never lay down")
        try hunt.aim { SpearRules.middle(of: wilds.hares[n], on: terrain) }
        await landed()
        #expect(wilds.heard.last.aim == .aims(isReady: true, isOnQuarry: true))
        try #require(wilds.hares[n].doing == .lies, "it did not wait for that")
        let there = wilds.hares[n].place
        wilds.sound.rewind()
        engine.ask(.letGo)
        #expect(wilds.isle.wait(3) { wilds.hares[n].isDown } != nil, "\(wilds.hares[n])")
        await landed()
        #expect(wilds.heard.last.hits == 1 && wilds.sound.sources(of: .struck).count == 1)
        let spear = try #require(hunt.lies)
        #expect(simd_distance(wilds.hares[n].place, there) < 0.05 && simd_distance(spear, there) < 1.3, "the spear is \(simd_distance(spear, there)) m from it")
        #expect(wilds.sound.sources(of: .stab).count == 1, "it is not in the ground")
        // It is one body on the ground, and none of the others has noticed anything of it but those next to it.
        let body = try #require(engine.fauna.furs).bodies[n]
        #expect(!body.node.isHidden && !body.runs.root.isHidden)
        #expect(wilds.hares.filter { simd_distance($0.place, there) > 12 }.allSatisfy { !isOff($0) })
    }

    // MARK: - Into the sack

    /// **They take it with both hands, from whichever side they come**, and it is theirs once they have put it away.
    @Test(arguments: 0..<4) func whoeverStandsThereTakesIt(side: Int) async throws {
        let wilds = try beside(side), engine = wilds.engine, isle = wilds.isle, body = try body(wilds)
        await landed()
        #expect(wilds.heard.last.offer.tap == .takeWhole(.hare(0)))
        let hold = try #require(engine.fauna.grasp(of: .hare(0))), there = body.node.simdConvertPosition(hold.at, to: nil)
        // As it lies there, that is in it and not in the air.
        let over = Double(there.y) - isle.terrain.height(atX: Double(there.x), z: Double(there.z)), aside = simd_distance(SIMD2(there.x, there.z), SIMD2<Float>(wilds.hares[0].place))
        #expect((0.02...0.14).contains(over) && aside < 0.2, "\(over) m up, \(aside) m from its middle")
        wilds.sound.rewind()
        engine.ask(.takeWhole(.hare(0)))
        isle.frame()
        #expect(engine.player.errands.map(\.whole) == [.hare(0)])
        #expect(isle.wait(5) { engine.player.held != nil } != nil, "they never got to it")
        let off = isle.palms.map { simd_distance($0, there) }
        #expect(off.count == 2 && off.allSatisfy { $0 < 0.17 }, "\(off) m from its body")
        #expect(engine.driver.belongings.carried == .none && wilds.sound.own.contains(.pick))
        // From there it goes with them, without a jump, and not without them. All the others stay where they are.
        let bodies = try #require(engine.fauna.furs).bodies
        var last = body.node.simdConvertPosition(hold.at, to: nil), jump: Float = 0, far: Float = 0, isSeen = true, isAlone = true
        let after = isle.wait(4) {
            guard engine.player.held != nil else { return true }
            let at = body.node.simdConvertPosition(hold.at, to: nil), near = isle.palms.map { simd_distance($0, at) }.min() ?? 9
            (jump, far, last) = (max(jump, simd_distance(at, last)), max(far, near), at)
            isSeen = isSeen && !body.node.isHidden
            for (hare, other) in zip(wilds.hares, bodies).dropFirst() where simd_distance(SIMD2(other.node.simdWorldPosition.x, other.node.simdWorldPosition.z), SIMD2<Float>(hare.place)) > 0.1 { isAlone = false }
            return false
        }
        #expect(after != nil && isSeen && isAlone)
        #expect(jump < 0.2 && far < 0.2, "it jumps \(jump) m and is \(far) m from their hands")
        #expect(wilds.hares[0].isGone && body.node.isHidden && !engine.player.errands.contains { $0.whole != nil })
        await landed()
        #expect(engine.driver.belongings.carried == Stock(meat: 2) && wilds.heard.last.carried == Stock(meat: 2))
        #expect(try wilds.camp.stock() == Stock(meat: 2))
    }

    /// While they get down to it nobody asks them for it a second time.
    @Test func itIsNotOfferedTwice() async throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle
        engine.ask(.takeWhole(.hare(0)))
        var asked = 0
        for _ in 0..<10 {
            isle.wait(0.1) { false }
            await landed()
            if wilds.heard.last.offer.tap == .takeWhole(.hare(0)) { asked += 1 }
        }
        #expect(asked == 0)
        #expect(!engine.player.errands.isEmpty || engine.player.held != nil, "they were at it all that time")
    }

    /// **Whoever walks off has not got it.** It lies where it lay, and is there for them when they come back.
    @Test func whoeverWalksOffHasNotGotIt() async throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle, there = wilds.hares[0].place
        engine.ask(.takeWhole(.hare(0)))
        isle.wait(0.2) { false }
        try #require(!engine.player.errands.isEmpty && engine.player.held == nil, "or this proves nothing")
        wilds.sound.rewind()
        engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(3) { false }
        await landed()
        #expect(wilds.hares[0].isDown && wilds.hares[0].place == there && engine.player.errands.isEmpty && !wilds.sound.own.contains(.pick))
        #expect(engine.driver.belongings.carried == .none)
        #expect(try wilds.camp.stock() == .none)
        try #require(come(wilds, to: 0) { simd_distance(isle.place, there) < 1.5 })
        isle.wait(0.5) { false }
        engine.ask(.takeWhole(.hare(0)))
        #expect(isle.wait(6) { engine.driver.belongings.carried == Stock(meat: 2) } != nil)
    }

    /// Whoever walks off with it in their hands puts it away as they go.
    @Test func whoeverHasItKeepsIt() throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle
        engine.ask(.takeWhole(.hare(0)))
        try #require(isle.wait(5) { engine.player.held != nil } != nil)
        engine.write { $0.input = SIMD2(0, -1) }
        #expect(isle.wait(4) { engine.driver.belongings.carried == Stock(meat: 2) } != nil)
        #expect(wilds.hares[0].isGone)
    }

    /// The player chooses who they are while somebody reaches for it, or has it in their hands already: whoever comes instead has it.
    @Test(arguments: [false, true]) func whoComesInsteadOfThemHasIt(isAtIt: Bool) throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle
        engine.ask(.takeWhole(.hare(0)))
        try #require(isle.wait(5) { isAtIt ? engine.player.held != nil : engine.player.errands.first?.isBegun == true } != nil)
        try #require((engine.player.held != nil) == isAtIt, "or this proves nothing")
        engine.player.wear(try #require(Person(.man, in: .module)))
        #expect(isle.wait(6) { engine.driver.belongings.carried.meat == 2 && engine.player.errands.isEmpty } != nil, "they never get it")
        #expect(wilds.hares[0].isGone)
    }

    /// Whoever passes out over it has not got it. It is on the ground where it was, and not where their hands were.
    @Test func whoeverGoesDownOverItHasNotGotIt() throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle, body = try body(wilds), there = body.node.simdWorldPosition
        engine.ask(.takeWhole(.hare(0)))
        try #require(isle.wait(5) { engine.player.held != nil } != nil)
        isle.wait(0.4) { false }
        try #require(engine.player.held != nil && simd_distance(body.node.simdWorldPosition, there) > 0.2, "or this proves nothing")
        engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(0.2) { false }
        #expect(engine.driver.state.isDead && wilds.hares[0].isDown && engine.driver.belongings.carried.meat == 0)
        #expect(!body.node.isHidden && simd_distance(body.node.simdWorldPosition, there) < 0.02)
    }

    /// With no room for more meat they see that they have none, and cannot have it. With room for one piece they have that.
    @Test func thereHasToBeRoomForIt() async throws {
        let full = try beside(with: Stock(meat: PackRules.most))
        await landed()
        #expect(full.heard.last.offer.tap == nil && full.heard.last.noRoomFor == .meat, "\(full.heard.last.offer)")
        full.engine.ask(.takeWhole(.hare(0)))
        full.isle.wait(0.5) { false }
        #expect(full.hares[0].isDown && full.engine.player.errands.isEmpty)

        let nearly = try beside(with: Stock(meat: PackRules.most - 1))
        nearly.engine.ask(.takeWhole(.hare(0)))
        #expect(nearly.isle.wait(6) { nearly.hares[0].isGone } != nil)
        #expect(nearly.engine.driver.belongings.carried.meat == PackRules.most)
    }

    /// The light is over the one that lies there.
    @Test func theLightIsOverIt() throws {
        let wilds = try beside(), light = wilds.engine.marks.glint
        #expect(wilds.isle.wait(2) { light.opacity > 0.5 } != nil)
        let at = SIMD2(Double(light.simdPosition.x), Double(light.simdPosition.z)), up = Double(light.simdPosition.y) - wilds.isle.terrain.height(atX: at.x, z: at.y)
        #expect(simd_distance(at, wilds.hares[0].place) < 0.05 && (0.3...0.6).contains(up), "\(simd_distance(at, wilds.hares[0].place)) m off, \(up) m up")
    }

    /// **If it cannot be written down that they have it they do not have it**, and it lies there as before.
    @Test func whatCannotBeWrittenDownIsNotTheirs() throws {
        let terrain = try island(), camp = try UnwritableStore(fireAtX: terrain.landing.x, z: terrain.landing.z)
        let isle = try Isle(IslandEngine(terrain: terrain, store: camp.store, worldID: camp.worldID, isDressed: true) { _ in }, terrain, forage(on: terrain)), engine = isle.engine
        isle.keepTime()
        morning(engine)
        engine.fauna.strike(hare: 0)
        try #require(isle.wait(2) { engine.fauna.hares.all[0].isDown } != nil)
        let hare = engine.fauna.hares.all[0].place, body = try #require(engine.fauna.furs).bodies[0], there = body.node.simdWorldPosition
        engine.player.place(x: hare.x + 1.4, z: hare.y, facing: -.pi / 2, on: terrain)
        isle.frame()
        engine.ask(.takeWhole(.hare(0)))
        try #require(isle.wait(5) { engine.player.held != nil } != nil)
        #expect(isle.wait(6) { engine.player.held == nil && engine.player.errands.isEmpty } != nil)
        #expect(engine.driver.belongings.carried.meat == 0 && engine.fauna.hares.all[0].isDown)
        #expect(!body.node.isHidden && simd_distance(body.node.simdWorldPosition, there) < 0.02)
    }

    // MARK: - Another day

    /// **All of them are there every morning**, the one that they have taken as well. As long as it is the same day it is not.
    @Test func inTheMorningAllOfThemAreThere() throws {
        let wilds = try beside(), engine = wilds.engine, isle = wilds.isle
        engine.ask(.takeWhole(.hare(0)))
        try #require(isle.wait(6) { engine.driver.belongings.carried.meat == 2 } != nil)
        isle.wait(60) { false }
        #expect(wilds.hares[0].isGone)
        engine.wake(now: engine.wallClock())
        isle.frame()
        #expect(wilds.hares.count == 6 && zip(wilds.hares, isle.terrain.definition.hares).allSatisfy { !$0.isGone && !$0.isDown && simd_distance($0.place, $1) <= 2 * HareRules.roams })
    }
}
