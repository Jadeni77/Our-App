import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Hunting on the real island: from the spear on their back until they have it again.
///
/// How it flies is tested in `SpearRulesTests`, how it lies there in `ThrownSpearTests`, and how somebody throws it in `AimingTests` and `ThrowingTests`. This is
/// about whether all of that is one thing when it is played.
@MainActor
struct HuntingTests: DrivesAnIsland {
    /// Somebody with a spear, in the open, and as many deer as a test wants, over there.
    @MainActor private final class Hunt {
        let isle: Isle, heard: Heard, sound: Recorder
        /// Where the deer are, and which way that is from whoever hunts them.
        private(set) var spot = SIMD2<Double>.zero, way = 0.0
        var engine: IslandEngine { isle.engine }
        var player: PlayerNode { engine.player }
        var deer: [Deer] { engine.fauna.life.deer }
        var spear: ThrownSpear { engine.spearing.thrown }
        /// Where it is, if it is not on their back.
        var thrown: Belongings.Thrown? { engine.driver.belongings.thrown }
        var lies: SIMD2<Double>? { if case .lies(let spot)? = thrown { spot } else { nil } }
        /// How far the camera is from their back.
        var away: Double { simd_distance(SIMD3<Double>(engine.camera.simdWorldPosition), SIMD3(player.worldX, Double(player.position.y) + 1.5, player.worldZ)) }

        init(_ isle: Isle, _ heard: Heard, _ sound: Recorder) {
            (self.isle, self.heard, self.sound) = (isle, heard, sound)
            isle.keepTime()
        }

        /// So many deer in the meadow, with their side to somebody who stands so far from there, and there is nothing between them.
        func stand(_ away: Double, from many: Int, _ doing: Deer.Doing = .grazes(1e6)) throws {
            let solid = engine.obstacles, terrain = isle.terrain
            func at(_ way: Double, _ off: Double) -> SIMD2<Double> { spot - SIMD2(sin(way), cos(way)) * off }
            spot = deer[0].place
            let ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1)
            way = try #require(ways.first { way in
                stride(from: -6.0, through: away + 1, by: 0.5).allSatisfy { (off: Double) -> Bool in
                    let there = at(way, off)
                    return terrain.height(atX: there.x, z: there.y) > terrain.definition.seaLevel + 0.4 && solid.isClear(x: there.x, z: there.y, radius: 0.7)
                }
            }, "there is no way there")
            var some = Array(deer.prefix(many))
            for n in some.indices {
                some[n].place = spot + SIMD2(cos(way), -sin(way)) * 3 * Double(n)
                (some[n].heading, some[n].doing) = (way + .pi / 2, doing)
            }
            engine.fauna.pose(some)
            let place = at(way, away)
            player.place(x: place.x, z: place.y, facing: way, on: terrain)
            engine.write { [way] in ($0.heading, $0.pitch) = (way, 0) }
            isle.wait(0.5) { false }
        }

        /// Turns the view until that is in the middle of it, as somebody does with their thumb.
        func look(at there: () -> SIMD3<Double>, for seconds: Double = 1.2) {
            isle.wait(seconds) {
                let off = simd_normalize(there() - SIMD3<Double>(engine.camera.simdWorldPosition))
                engine.write { ($0.heading, $0.pitch, $0.isLooking) = (atan2(off.x, off.z), -asin(off.y), true) }
                return false
            }
        }
        /// They aim at that, and have drawn back.
        func aim(at there: () -> SIMD3<Double>) throws {
            engine.ask(.aim)
            look(at: there, for: 0.6)
            try #require(isle.wait(3) { player.isReady } != nil, "they never drew back")
            look(at: there, for: 0.6)
        }
        /// It has come down over there, where nobody is, and they stand two metres from it, on one of the four sides of it that there is room on.
        func lose(side: Int) throws {
            try stand(12, from: 0)
            try aim { self.ground(0) }
            engine.ask(.letGo)
            try #require(isle.wait(3) { lies != nil } != nil)
            try come(side: side)
        }
        func come(side: Int) throws {
            let spot = try #require(lies), solid = engine.obstacles
            func isOpen(_ way: Double) -> Bool {
                [0.5, 1, 1.5, 2].allSatisfy { (off: Double) -> Bool in
                    let at = spot + SIMD2(sin(way), cos(way)) * off
                    return solid.isClear(x: at.x, z: at.y, radius: Obstacles.body)
                }
            }
            let all: [Double] = (0..<32).map { Double($0) * .pi / 16 }, ways = all.filter(isOpen)
            try #require(ways.count > 8, "there is no room round it")
            let way = ways[side * ways.count / 4]
            player.place(x: spot.x + 2 * sin(way), z: spot.y + 2 * cos(way), facing: way + .pi, on: isle.terrain)
            engine.write { ($0.heading, $0.pitch) = (way + .pi, 0) }
            isle.wait(0.5) { false }
        }
        /// Where its two ends are, over there or on them, whichever there is to see. It is never in both places, and never in neither.
        func ends() throws -> [SIMD3<Double>] {
            let own = isle.harness.spear
            try #require(own.isHidden != spear.isHidden, own.isHidden ? "it is nowhere" : "there are two of it")
            let lie = own.isHidden ? spear.lie : own.simdWorldTransform
            return [0, Spear.long].map { SIMD3<Double>(simd_make_float3(lie * SIMD4(0, $0, 0, 1))) }
        }
        /// How far either of its ends gets from one picture to the next at most until it hangs on their back.
        func watch(_ seconds: Double = 8) throws -> (jump: Double, after: Double?) {
            var last = try ends(), most = 0.0, time = 0.0
            while time < seconds {
                isle.frame()
                time += isle.pace
                let now = try ends()
                most = max(most, zip(now, last).map { simd_distance($0, $1) }.max()!)
                last = now
                if spear.isHidden, isle.harness.held == nil, player.errands.isEmpty { return (most, time) }
            }
            return (most, nil)
        }
        /// So far beyond the deer, or before them, on the ground.
        func ground(_ off: Double) -> SIMD3<Double> {
            let at = spot + SIMD2(sin(way), cos(way)) * off
            return SIMD3(at.x, isle.terrain.height(atX: at.x, z: at.y), at.y)
        }
    }

    private func hunt(tools: Set<Tool> = [.axe, .spear], with stock: Stock = Stock(wood: 2)) throws -> Hunt {
        let terrain = try island(), sound = Recorder(), heard = Heard()
        let engine = makeEngine(terrain, camp: try camp(with: stock, tools: tools), isDressed: true, sound: sound, heard: heard)
        return Hunt(try Isle(engine, terrain, forage(on: terrain)), heard, sound)
    }

    // MARK: - Making one

    /// **A spear is made where everybody can see it.** It is theirs at once. There is more and more of it in their hands, the view is on that side of
    /// them, and then it hangs on their back and can be thrown. The axe stays where it is all the time.
    @Test func theyMakeOne() async throws {
        let hunt = try hunt(tools: [.axe], with: Tool.spear.price), isle = hunt.isle, engine = hunt.engine, harness = isle.harness, player = hunt.player
        try hunt.stand(12, from: 0)
        await landed()
        #expect(hunt.heard.last.offer.tap == .make(.spear) && hunt.heard.last.aim == IslandReport.Aim.none && harness.spear.isHidden)
        engine.ask(.make(.spear))
        isle.frame()
        #expect(engine.driver.belongings.tools == [.axe, .spear] && engine.driver.belongings.carried == .none && harness.spear.isHidden)
        var parts: [Int] = [], isAxeThere = true, left = 0.0
        let done = isle.wait(9) {
            isAxeThere = isAxeThere && !harness.axe.isHidden
            if let making = harness.making, parts.last != making.parts {
                parts.append(making.parts)
                let off = simd_normalize(SIMD2(Double(engine.camera.simdWorldPosition.x) - player.worldX, Double(engine.camera.simdWorldPosition.z) - player.worldZ))
                left = simd_dot(off, SIMD2(cos(player.facing), -sin(player.facing)))
            }
            return !parts.isEmpty && harness.making == nil
        }
        #expect(done != nil && parts == Array(0...Spear.turns.count + 1), "\(parts)")
        #expect(isAxeThere && left > 0.9, "the view is \(left) to their left")
        #expect(isle.wait(3) { player.errands.isEmpty && player.person?.isBusy != true } != nil && !harness.spear.isHidden && harness.held == nil)
        engine.ask(.aim)
        #expect(isle.wait(3) { player.isReady } != nil, "they cannot throw it")
    }

    // MARK: - Aiming

    /// **It goes to where the middle of the picture is**, straight out of their hand, and from then on it is not on their back.
    @Test func itGoesToTheMiddleOfThePicture() async throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(12, from: 0)
        await landed()
        #expect(hunt.heard.last.aim == .atHand && hunt.spear.isHidden)
        try hunt.aim { hunt.ground(0) }
        await landed()
        #expect(hunt.heard.last.aim == .aims(isReady: true, isOnADeer: false) && hunt.heard.last.offer == .nothing)
        engine.ask(.letGo)
        try #require(isle.wait(1) { hunt.thrown == .flies } != nil, "it never left their hand")
        // Where it was in their hand it is now, and there only.
        let palm = isle.palms[0], lie = hunt.spear.lie, near = stride(from: Float(0), through: Spear.long, by: 0.02).map { simd_distance(simd_make_float3(lie * SIMD4(0, $0, 0, 1)), palm) }.min()!
        #expect(!hunt.spear.isHidden && isle.harness.spear.isHidden && near < 0.06, "\(near) m from their hand")
        let after = try #require(isle.wait(3) { hunt.lies != nil })
        #expect((0.5...1.2).contains(after), "\(after) s")
        #expect(simd_distance(try #require(hunt.lies), hunt.spot) < 0.35)
        await landed()
        #expect(hunt.heard.last.aim == .none && hunt.heard.last.hits == 0)
        // Whoever has nothing in their hands cannot aim it.
        engine.ask(.aim)
        isle.wait(1) { false }
        #expect(!hunt.player.isToThrow && isle.harness.spear.isHidden)
    }

    /// **The view goes over their shoulder**, and stays there until the spear has come down.
    @Test func theViewGoesOverTheirShoulder() throws {
        let hunt = try hunt(), isle = hunt.isle, lens = try #require(hunt.engine.camera.camera)
        try hunt.stand(14, from: 0)
        #expect(hunt.away > 3.8 && abs(lens.fieldOfView - Shot.playing) < 0.01)
        try hunt.aim { hunt.ground(0) }
        #expect((1.6...2.4).contains(hunt.away) && lens.fieldOfView < 40, "\(hunt.away) m")
        // On their right side, and they are not in the middle of it.
        let own = hunt.engine.camera.simdConvertPosition(hunt.player.simdWorldPosition + SIMD3(0, 1.6, 0), from: nil)
        #expect(own.x < -0.45 && own.z < 0, "\(own)")
        hunt.engine.ask(.letGo)
        try #require(isle.wait(4) { hunt.lies != nil } != nil)
        #expect(hunt.away < 2.4)
        #expect(isle.wait(3) { hunt.away > 3.8 && abs(lens.fieldOfView - Shot.playing) < 0.01 } != nil, "and it never went back")
    }

    /// Nobody aims at the ground between their feet, and when they are done the view is where the thumb has it.
    @Test func nobodyAimsBetweenTheirFeet() throws {
        let hunt = try hunt(), isle = hunt.isle
        func down() -> Double { Double(-asin(hunt.engine.camera.simdWorldFront.y)) }
        try hunt.stand(10, from: 0)
        hunt.engine.write { $0.pitch = 1.0 }
        isle.wait(1) { false }
        #expect(down() > 0.95)
        hunt.engine.ask(.aim)
        try #require(isle.wait(3) { hunt.player.isReady } != nil)
        #expect(abs(down() - FollowCamera.lowestAim) < 0.03, "\(down())")
        hunt.engine.ask(.lower)
        #expect(isle.wait(3) { down() > 0.95 } != nil)
    }

    // MARK: - Their feet

    /// **Whoever runs stops for it**, and the thumb on the stick may stay where it is. Pushed once more they walk off, with the spear on its way back.
    @Test func whoeverRunsStopsAndStandsThere() async throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(14, from: 0)
        engine.write { $0.input = SIMD2(0, 1) }
        isle.wait(0.6) { false }
        #expect(simd_length(hunt.player.velocity) > 2)
        engine.ask(.aim)
        #expect(isle.wait(2.5) { hunt.player.isReady } != nil, "they never stopped")
        let place = isle.place
        isle.wait(0.5) { false }
        #expect(isle.place == place && hunt.player.isReady)
        engine.write { $0.input = .zero }
        isle.wait(0.2) { false }
        #expect(hunt.player.isReady)
        engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.4) { false }
        await landed()
        #expect(!hunt.player.isAiming && simd_distance(isle.place, place) > 0.4 && hunt.heard.last.aim == .atHand)
        // What comes too late for that does nothing.
        engine.ask(.letGo)
        isle.wait(1.5) { false }
        #expect(hunt.thrown == nil && !isle.harness.spear.isHidden && hunt.spear.isHidden)
        #expect(hunt.away > 3.8)
    }

    /// Nobody walks off while their arm is on its way: the spear goes where they aimed it.
    @Test func nobodyWalksOffWithTheirArmOnItsWay() throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        let place = isle.place
        engine.ask(.letGo)
        engine.write { $0.input = SIMD2(1, 0) }
        try #require(isle.wait(1) { hunt.thrown == .flies } != nil)
        #expect(isle.place == place)
        isle.wait(0.5) { false }
        #expect(simd_distance(isle.place, place) > 0.4, "and now they do")
        isle.wait(2) { hunt.lies != nil }
        #expect(simd_distance(try #require(hunt.lies), hunt.spot) < 0.35)
    }

    /// Let go of too early it goes back to where it was.
    @Test func tooEarlyItGoesBack() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 0)
        hunt.engine.ask(.aim)
        isle.wait(0.5) { false }
        hunt.engine.ask(.letGo)
        isle.wait(2.5) { false }
        #expect(hunt.thrown == nil && !hunt.player.isToThrow && hunt.player.errands.isEmpty && !isle.harness.spear.isHidden && hunt.spear.isHidden)
    }

    /// With a tree or a log to see to there is no hand for it, and with no spear there is nothing to aim.
    @Test func whoHasNoHandForItCannotAim() async throws {
        let none = try hunt(tools: [.axe])
        try none.stand(12, from: 0)
        await landed()
        #expect(none.heard.last.aim == .none)
        none.engine.ask(.aim)
        none.isle.wait(1) { false }
        #expect(none.player.errands.isEmpty)

        let hunt = try hunt(), engine = hunt.engine, tree = try #require(engine.woodcutting?.trees.first { tree in
            simd_distance(SIMD2(tree.thing.x, tree.thing.z), hunt.engine.home.spot) < 60
        })
        try hunt.isle.stand(1.2, from: SIMD2(tree.thing.x, tree.thing.z), close: 1.0)
        engine.ask(.cutDown(tree.name))
        #expect(hunt.isle.wait(4) { hunt.player.isFelling && hunt.player.errands.first?.isBegun == true } != nil)
        await landed()
        #expect(hunt.heard.last.aim == .none)
        engine.ask(.aim)
        hunt.isle.wait(0.5) { false }
        #expect(!hunt.player.isToThrow && hunt.player.isFelling)
    }

    // MARK: - A deer

    /// **A deer that grazes there is hit**, falls, and has the spear in it from then on. The others are away.
    @Test(arguments: [7.0, 12]) func aDeerThatGrazesIsHit(away: Double) async throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(away, from: 3)
        func middle() -> SIMD3<Double> { SpearRules.middle(of: hunt.deer[0], on: isle.terrain) }
        try hunt.aim(at: middle)
        await landed()
        #expect(hunt.heard.last.aim == .aims(isReady: true, isOnADeer: true))
        engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        guard case .falls = hunt.deer[0].doing else { Issue.record("it stands there: \(hunt.deer[0].doing)"); return }
        await landed()
        #expect(hunt.heard.last.hits == 1)
        let body = try #require(engine.fauna.nodes?.body(of: hunt.deer[0].id)), bones = ["hips", "loin", "back", "chest", "neck1"].compactMap(body.model.figure.bone).map { body.bones[$0] }
        /// How far its point is from the middle of that deer.
        func off() -> Double {
            zip(bones, bones.dropFirst()).map { a, b in
                let from = SIMD3<Double>(a.simdWorldPosition), way = SIMD3<Double>(b.simdWorldPosition) - from, part = min(max(simd_dot(hunt.spear.point - from, way) / simd_dot(way, way), 0), 1)
                return simd_distance(from + way * part, hunt.spear.point)
            }.min()!
        }
        let first = off(), before = hunt.spear.point
        #expect(first < 0.11, "\(first) m")
        var most = 0.0
        isle.wait(2.5) { most = max(most, abs(off() - first)); return false }
        #expect(most < 0.05 && simd_distance(hunt.spear.point, before) > 0.2, "it goes along with it as that falls: \(most) m")
        // It stands up out of it, and not down into the ground.
        let end = SIMD3<Double>(simd_make_float3(hunt.spear.lie.columns.3))
        #expect(end.y > isle.terrain.height(atX: end.x, z: end.z) + 0.3, "\(end.y - isle.terrain.height(atX: end.x, z: end.z)) m")
        for one in hunt.deer.dropFirst() { #expect(simd_distance(one.place, hunt.spot) > 10, "\(one.id) is at \(one.place) still") }
    }

    // MARK: - What there is to hear of it

    /// **It is heard where it is**: in their hands, and then over there. And a deer as it goes down.
    @Test(arguments: [false, true]) func itIsHeardWhereItIs(isADeerThere: Bool) throws {
        let hunt = try hunt(), isle = hunt.isle
        func own() -> [Noise] { hunt.sound.own.filter { if case .step = $0 { false } else { true } } }
        try hunt.stand(14, from: isADeerThere ? 1 : 0)
        let before = own().count
        try hunt.aim { isADeerThere ? SpearRules.middle(of: hunt.deer[0], on: isle.terrain) : hunt.ground(0) }
        #expect(own().dropFirst(before) == [.cord])
        hunt.engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.frame()
        #expect(own().dropFirst(before) == [.cord, .swish])
        let what: Noise = isADeerThere ? .struck : .stab, there = hunt.sound.sources(of: what).compactMap { $0 }
        #expect(there.count == 1)
        let source = try #require(there.first)
        #expect(abs(source.away - 14) < 0.8 && abs(source.side) < 0.1, "\(source)")
        #expect(hunt.sound.sources(of: isADeerThere ? .stab : .struck).isEmpty)
        let down = isle.wait(3) { !hunt.sound.sources(of: .collapse).isEmpty }
        isle.wait(1) { false }
        guard isADeerThere else { #expect(down == nil); return }
        let falls = hunt.sound.sources(of: .collapse).compactMap { $0 }, after = down ?? 0
        #expect((0.7...1.1).contains(after) && falls.count == 1, "\(after) s")
        #expect(abs(try #require(falls.first).away - 14) < 0.8)
    }

    /// And if it comes down beside them they are away, all of them, and none is hurt.
    @Test func whatComesDownBesideThemDrivesThemAway() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 3)
        try hunt.aim { hunt.ground(-3) }
        #expect(hunt.deer.allSatisfy { if case .grazes = $0.doing { true } else { false } }, "nobody has done anything to them yet")
        hunt.engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.wait(2.5) { false }
        #expect(hunt.deer.count == 3 && hunt.deer.allSatisfy { simd_distance($0.place, hunt.spot) > 8 })
        #expect(!hunt.deer.contains { if case .falls = $0.doing { true } else { false } })
    }

    // MARK: - Getting it back

    /// **Where it has come down there is a sign over it**, and nowhere before that. It goes when they go for it.
    @Test func theySeeWhereItIs() throws {
        let hunt = try hunt(), isle = hunt.isle, sign = hunt.engine.marks.spear
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(1) { hunt.thrown == .flies } != nil)
        #expect(sign.opacity < 0.01)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.wait(1) { false }
        let ends = try hunt.ends(), off = SIMD3<Double>(sign.simdPosition) - ends[0]
        #expect(sign.opacity > 0.8 && off.y > 0.2 && off.y < 0.6 && simd_length(SIMD2(off.x, off.z)) < 0.9, "it is \(off) from the upper end of it")
        try hunt.come(side: 0)
        hunt.engine.ask(.takeSpear)
        isle.wait(1) { false }
        #expect(sign.opacity < 0.05)
    }

    /// **They go up to it, take hold of it where it is, and hang it on their back**, from wherever they come. It is theirs from the tap on, and it is
    /// never anywhere else all at once.
    @Test(arguments: 0..<4) func theyGetItBack(side: Int) async throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.lose(side: side)
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeSpear && hunt.heard.last.aim == .none)
        let before = hunt.spear.lie, noises = hunt.sound.own.count
        hunt.engine.ask(.takeSpear)
        isle.frame()
        // It may still quiver.
        #expect(hunt.thrown == nil && !hunt.spear.isHidden && simd_distance(hunt.spear.lie.columns.3, before.columns.3) < 0.02, "they have it before they are there")
        let (jump, after) = try hunt.watch()
        let time = try #require(after, "they have not got it after 8 s")
        #expect((2.0...6).contains(time), "\(time) s")
        #expect(jump < 0.35, "one end of it goes \(jump) m in one picture")
        let heard = hunt.sound.own.dropFirst(noises).filter { if case .step = $0 { false } else { true } }
        #expect(heard == [.pull, .cord], "\(heard)")
        await landed()
        #expect(hunt.heard.last.aim == .atHand)
        // And they can throw it again.
        try hunt.aim { hunt.ground(2) }
    }

    /// What lies flat on the ground they get down for.
    @Test(arguments: 0..<4) func theyPickItUp(side: Int) throws {
        let hunt = try hunt(), isle = hunt.isle, terrain = isle.terrain
        try hunt.lose(side: side)
        let spot = try #require(hunt.lies), low = SIMD3(spot.x, terrain.height(atX: spot.x, z: spot.y) + 0.015, spot.y), off = SIMD2(spot.x + 1, spot.y + 1)
        let along = simd_normalize(SIMD3(off.x, terrain.height(atX: off.x, z: off.y) + 0.015, off.y) - low)
        hunt.spear.simdTransform = simd_float4x4(translation: SIMD3<Float>(low - along * Double(Spear.long) / 2)) * simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(along)))
        hunt.engine.ask(.takeSpear)
        var lowest = Double.infinity
        isle.wait(3) {
            guard let person = hunt.player.person, let head = person.figure.bone("Head") else { return false }
            lowest = min(lowest, Double(person.bones[head].simdWorldPosition.y) - terrain.height(atX: hunt.player.worldX, z: hunt.player.worldZ))
            return hunt.player.errands.first?.isReached == true
        }
        #expect(lowest < 1.1, "their head is \(lowest) m up")
        let (jump, after) = try hunt.watch()
        #expect(after != nil && jump < 0.35, "after \(after ?? 0) s, and one end of it goes \(jump) m in one picture")
    }

    /// **Whoever walks off before they have it has it all the same.** It was theirs, and nobody has to go and look for it.
    @Test(arguments: [0.1, 0.5]) func whoWalksOffHasItOnTheirBack(after: Double) throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.lose(side: 1)
        hunt.engine.ask(.takeSpear)
        isle.wait(after) { false }
        #expect(!hunt.spear.isHidden && isle.harness.spear.isHidden)
        hunt.engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.2) { false }
        #expect(hunt.player.errands.isEmpty && hunt.spear.isHidden && !isle.harness.spear.isHidden && isle.harness.held == nil)
    }

    /// **And whoever does with their hand on it takes it along.** It is out of the ground first, and nobody whirls round with it.
    @Test func whoWalksOffWithItTakesItAlong() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.lose(side: 2)
        hunt.engine.ask(.takeSpear)
        try #require(isle.wait(6) { hunt.player.errands.first?.isReached == true } != nil)
        let from = isle.place, facing = hunt.player.facing
        hunt.engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.25) { false }
        #expect(simd_distance(isle.place, from) < 0.02 && abs(hunt.player.facing - facing) < 0.05, "they are off with it in the ground")
        let (jump, after) = try hunt.watch(4)
        #expect(after != nil && jump < 0.6, "after \(after ?? 0) s, and one end of it goes \(jump) m in one picture")
        isle.wait(1) { false }
        #expect(simd_distance(isle.place, from) > 1.5, "\(simd_distance(isle.place, from)) m")
    }

    /// Whoever goes down on the way to it has it on their back when they wake up. Until then it is where it was.
    @Test func whoGoesDownOnTheWayHasIt() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.lose(side: 3)
        hunt.engine.ask(.takeSpear)
        isle.wait(0.4) { false }
        hunt.engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(3) { false }
        #expect(hunt.engine.driver.state.isDead && hunt.player.errands.isEmpty && hunt.thrown == nil)
        _ = try hunt.ends()
        hunt.engine.wake(now: isle.today)
        isle.wait(0.5) { false }
        #expect(!hunt.engine.driver.state.isDead && hunt.spear.isHidden && !isle.harness.spear.isHidden && isle.harness.held == nil)
    }

    // MARK: - It is theirs

    /// On the way back from the title it is on their back, wherever it was left.
    @Test func aNewSessionBeginsWithItOnTheirBack() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        hunt.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        isle.wait(0.2) { false }
        #expect(hunt.thrown == nil && hunt.spear.isHidden)
        hunt.engine.write { ($0.framing, $0.glide) = (.follow, 0) }
        isle.wait(0.5) { false }
        #expect(!isle.harness.spear.isHidden)
    }

    /// Whoever goes down while they aim has it on their back.
    @Test func whoeverGoesDownHasItOnTheirBack() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(3) { false }
        #expect(hunt.engine.driver.state.isDead && hunt.thrown == nil && !isle.harness.spear.isHidden && hunt.spear.isHidden)
        let off = simd_distance(isle.harness.spear.simdTransform.columns.3, isle.harness.slung.columns.3)
        #expect(off < 0.01, "\(off) m off")
    }
}
