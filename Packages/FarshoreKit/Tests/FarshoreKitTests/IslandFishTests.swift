import Foundation
import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The fish in the sea round the real island.
///
/// What they do is tested where it is decided, in `ShoalsTests`, and what that looks like in `FishNodesTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandFishTests: DrivesAnIsland {
    private func morning(_ engine: IslandEngine) { engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: engine.obstacles, camps: []) }

    /// On the sand in front of that school, with dry feet, and looking at it.
    private func stand(_ wilds: Wilds, at n: Int) throws {
        let engine = wilds.engine, terrain = wilds.isle.terrain, home = engine.fauna.shoals.homes[n]
        var best = (away: Double.infinity, place: SIMD2<Double>.zero)
        for turn in stride(from: 0, to: 2 * Double.pi, by: 0.05) {
            for away in stride(from: 2.0, to: min(best.away, 14), by: 0.25) {
                let place = home + SIMD2(sin(turn), cos(turn)) * away
                guard terrain.height(atX: place.x, z: place.y) > terrain.definition.seaLevel + 0.1, engine.obstacles.isClear(x: place.x, z: place.y, radius: 0.5) else { continue }
                best = (away, place)
                break
            }
        }
        try #require(best.away < 14, "there is no beach there")
        let way = atan2(home.x - best.place.x, home.y - best.place.y)
        engine.player.place(x: best.place.x, z: best.place.y, facing: way, on: terrain)
        engine.write { ($0.heading, $0.pitch) = (way, FollowCamera.restingPitch) }
        morning(engine)
        for _ in 0..<2 { wilds.isle.frame() }
    }
    private func ashore(_ n: Int = 0) throws -> Wilds {
        let wilds = try wilds(with: .none)
        try stand(wilds, at: n)
        return wilds
    }
    private func areOff(_ fish: some Sequence<Fish>) -> Bool { fish.allSatisfy { if case .flees = $0.doing { true } else { false } } }

    // MARK: - What is to be seen

    /// **What is to be seen is where they are**, and it goes up and down with the sea.
    @Test func everyOneOfThemIsThere() throws {
        let wilds = try ashore(), engine = wilds.engine, fins = try #require(engine.fauna.fins), terrain = wilds.isle.terrain, level = terrain.definition.seaLevel
        #expect(wilds.fish.count == terrain.definition.shoals.count * FishRules.school && fins.root.parent != nil && !fins.root.isHidden)
        var off: Float = 0, wrong = 0, most = 0, (low, high) = (Double.infinity, -Double.infinity)
        wilds.isle.wait(14) {
            let eye = engine.camera.simdWorldPosition
            let here = wilds.fish.filter { $0.doing != .isGone && simd_distance($0.place, SIMD2(Double(eye.x), Double(eye.z))) < FishRules.seen }, bodies = fins.bodies.filter { !$0.node.isHidden }
            if bodies.count != here.count { wrong += 1 }
            most = max(most, here.count)
            for (fish, body) in zip(here, bodies) {
                let sea = engine.sea(at: fish.place).high
                off = max(off, simd_distance(body.node.simdWorldPosition, SIMD3(Float(fish.place.x), Float(sea - fish.under), Float(fish.place.y))))
                (low, high) = (min(low, sea - level), max(high, sea - level))
            }
            return false
        }
        #expect(off < 0.01 && wrong == 0 && most >= FishRules.school, "\(off) m, \(wrong) pictures with too many or not enough of them, \(most)")
        #expect(high - low > 0.07, "the sea goes from \(low) to \(high) m")
    }

    /// They have the light and the air of the hour.
    @Test func theyAreInTheLightOfTheHour() throws {
        let wilds = try ashore(), engine = wilds.engine, fins = try #require(engine.fauna.fins)
        for hour in [0.1, 0.4, 0.65] {
            engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            wilds.isle.frame()
            let state = SkyState(timeOfDay: hour)
            for body in fins.bodies {
                let sun = SIMD4<Float>(try #require(body.paint.value(forKey: "skySun") as? NSValue).scnVector4Value)
                #expect(simd_distance(sun, SIMD4(state.sun, state.sunDisc)) < 0.02, "at \(hour): \(sun)")
            }
        }
    }

    /// Everything about them has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutThemIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), fins = try #require(wilds.engine.fauna.fins)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            let isThere = fins.bodies.allSatisfy { body in [body.node, body.near, body.far].allSatisfy { !$0.isHidden } && simd_distance(body.node.simdWorldPosition, eye) < 5 }
            #expect(!fins.root.isHidden && isThere)
        }
        for _ in 0..<3 { wilds.isle.frame() }
        let shown = fins.bodies.filter { !$0.node.isHidden }
        #expect(shown.count % FishRules.school == 0 && shown.allSatisfy { abs(simd_length($0.node.simdWorldTransform.columns.0) - 1) < 1e-4 }, "\(shown.count)")
    }

    /// **Whoever stands on the beach can see them**, at every one of their places and as long as it is day: more of it than a few dots, and dark. Only right after sunrise, with the
    /// light coming in low from behind, do some of them shine instead.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"), arguments: [0.06, 0.35]) func whoeverStandsOnTheBeachCanSeeThem(hour: Double) throws {
        let wilds = try wilds(with: .none), engine = wilds.engine, fins = try #require(engine.fauna.fins), size = CGSize(width: 1311, height: 603)
        let lens = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        (lens.scene, lens.pointOfView) = (engine.scene, engine.camera)
        func picture() throws -> [UInt8] {
            try autoreleasepool {
                SCNTransaction.flush()
                let image = try #require(lens.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage), (wide, high) = (Int(size.width), Int(size.height))
                var bytes = [UInt8](repeating: 0, count: wide * high * 4)
                CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
                return bytes
            }
        }
        var seen: [(school: Int, dots: Int, darker: Int)] = []
        engine.wake(now: engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
        for n in engine.fauna.shoals.homes.indices {
            try stand(wilds, at: n)
            // Past whoever stands there, and past what they have on their back.
            engine.write { $0.heading += 0.5 }
            wilds.isle.wait(0.4) { false }
            let with = try picture()
            fins.root.isHidden = true
            let without = try picture()
            fins.root.isHidden = false
            var (dots, darker) = (0, 0)
            for i in stride(from: 0, to: with.count, by: 4) {
                let change = (0..<3).reduce(0) { $0 + Int(with[i + $1]) - Int(without[i + $1]) }
                if abs(change) > 45 { (dots, darker) = (dots + 1, darker + (change < 0 ? 1 : 0)) }
            }
            seen.append((n, dots, darker))
        }
        let poor = seen.filter { $0.dots < 120 || (hour > 0.1 && $0.darker * 5 < $0.dots * 4) }
        #expect(seen.count == 19 && poor.isEmpty, "\(poor)")
        // A few of their places are far from the sand.
        #expect(seen.filter { $0.dots > 250 }.count >= 15, "\(seen)")
    }

    /// **And one that jumps is heard**, from where it is: as it comes out, and a good deal more as it is back in there.
    @Test func whoeverJumpsIsHeard() throws {
        let wilds = try ashore(), engine = wilds.engine, here = wilds.isle.place
        wilds.sound.rewind()
        var jumps: [(away: Double, isDown: Bool)] = []
        #expect(wilds.isle.wait(45) { jumps += engine.fauna.splashes.map { (simd_distance($0.at, here), $0.isDown) }; return jumps.contains(where: \.isDown) } != nil)
        for isDown in [false, true] {
            let meant = jumps.filter { $0.isDown == isDown }.map(\.away), heard = wilds.sound.sources(of: .leap(isDown: isDown)).map { $0?.away ?? 0 }
            #expect(!meant.isEmpty && heard.count == meant.count && zip(meant, heard).allSatisfy { abs($0 - $1) < 0.05 }, "\(isDown): \(meant), and \(heard)")
        }
    }

    /// **Whatever breaks the sea leaves a ring in it, and drops**: a fish that jumps, as it comes out and as it goes in again, and a spear that somebody has thrown in there.
    @Test func whatBreaksTheSeaLeavesARing() throws {
        let wilds = try wilds(with: .none, tools: [.spear]), engine = wilds.engine, home = engine.fauna.shoals.homes[0]
        try stand(wilds, at: 0)
        func isThere(_ at: SIMD2<Double>) -> Bool { engine.splashes.ripples.all.contains { simd_distance($0.at, at) < 0.05 } }
        var jumps: [SIMD2<Double>] = [], lost = 0
        func look() {
            for each in engine.fauna.splashes {
                jumps.append(each.at)
                if !isThere(each.at) { lost += 1 }
            }
        }
        #expect(wilds.isle.wait(45) { look(); return jumps.count > 1 } != nil)
        #expect(lost == 0 && jumps.contains { simd_distance($0, home) < 6 }, "\(jumps.count) of them, and \(lost) without a ring")
        #expect(engine.splashes.sprays.contains { !$0.node.isHidden })

        engine.ask(.aim)
        try #require(wilds.isle.wait(4) { engine.player.isReady } != nil, "they never drew back")
        let here = wilds.isle.place, high = engine.camera.shot.eye.y - wilds.isle.terrain.definition.seaLevel
        engine.write { $0.pitch = atan2(high, simd_distance(here, home) + 2) }
        wilds.isle.wait(0.5) { look(); return false }
        engine.ask(.letGo)
        var hit: SIMD2<Double>?
        wilds.isle.wait(4) {
            look()
            hit = engine.splashes.ripples.all.map(\.at).first { at in !jumps.contains { simd_distance($0, at) < 0.05 } }
            return hit != nil
        }
        #expect(hit.map { simd_distance($0, home) < 5 } == true, "\(hit as Any), and not at \(home)")
    }

    // MARK: - What they notice

    /// Nobody on the sand frightens them. Whoever goes into the water where they are does, and not while they only stand there on the title.
    @Test func onlyWhoeverIsInTheWaterIsNoticed() throws {
        let wilds = try ashore(), terrain = wilds.isle.terrain
        wilds.isle.wait(4) { false }
        #expect(!wilds.fish.prefix(FishRules.school).contains { if case .flees = $0.doing { true } else { false } })
        for framing in [Cinema.Framing.title, .follow] {
            let wilds = try self.wilds(opening: framing)
            morning(wilds.engine)
            let home = wilds.engine.fauna.shoals.homes[0]
            wilds.engine.player.place(x: home.x, z: home.y, facing: 0, on: terrain)
            for _ in 0..<2 { wilds.isle.frame() }
            #expect(areOff(wilds.fish.prefix(FishRules.school)) == (framing == .follow), "\(framing): \(wilds.fish.prefix(FishRules.school).map(\.doing))")
        }
    }

    /// A spear that comes down among them sends them off. And nobody sees any of them asleep.
    @Test func whatComesDownAmongThemSendsThemOff() throws {
        let wilds = try ashore()
        wilds.engine.fauna.hear(.spear, at: wilds.fish[2].place + SIMD2(0.5, 0))
        #expect(areOff(wilds.fish.prefix(FishRules.school)))
        let site = try done(), engine = site.engine, fins = try #require(engine.fauna.fins)
        #expect(!fins.root.isHidden)
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        try #require(site.isle.wait(20) { engine.night?.isAsleep == true } != nil)
        site.isle.frame()
        #expect(fins.root.isHidden)
    }

    /// **All of them are there every morning**, those that somebody has caught as well. As long as it is the same day they are not.
    @Test func inTheMorningAllOfThemAreThere() throws {
        let wilds = try ashore(), engine = wilds.engine
        engine.fauna.angle { shoals, _ in for id in [1, 3] { shoals.take(id) } }
        wilds.isle.wait(40) { false }
        #expect(wilds.fish.filter { $0.doing == .isGone }.map(\.id) == [1, 3])
        // Whoever gets up in the same night has the same day.
        engine.fauna.settle(dawn: engine.wallClock(), hour: 0.8, isMorning: false, among: engine.obstacles, camps: [])
        #expect(wilds.fish.filter { $0.doing == .isGone }.map(\.id) == [1, 3])
        engine.wake(now: engine.wallClock())
        wilds.isle.frame()
        #expect(wilds.fish.count == engine.fauna.shoals.homes.count * FishRules.school && !wilds.fish.contains { $0.doing == .isGone })
    }
}
