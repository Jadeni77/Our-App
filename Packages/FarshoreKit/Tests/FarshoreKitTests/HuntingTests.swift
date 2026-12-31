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
@Suite(.fewAtATime)
struct HuntingTests: DrivesAnIsland {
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

    /// It has been in the pictures that nobody sees, as everything has that can be somewhere on the island: the first time that the graphics chip meets a
    /// thing it stops for a moment, and that would be as it leaves their hand.
    @Test func whatFliesIsNotNewWhenItFlies() throws {
        let terrain = try island(), engine = makeEngine(terrain, camp: try camp(), isDressed: true), isle = try Isle(engine, terrain, forage(on: terrain), isShown: false), spear = engine.spearing.thrown
        var seen = 0
        for _ in 0..<IslandEngine.framesUnseen {
            isle.frame()
            guard !spear.isHidden, spear.geometry != nil, spear.parent != nil, let lens = engine.camera.camera else { continue }
            let at = engine.camera.simdConvertPosition(spear.simdWorldPosition, from: nil)
            seen += at.z < -Float(lens.zNear) && abs(at.x / at.z) < 0.3 && abs(at.y / at.z) < 0.3 ? 1 : 0
        }
        #expect(seen > 0)
        isle.frame()
        #expect(spear.isHidden && !isle.harness.spear.isHidden)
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
        #expect(hunt.heard.last.aim == .aims(isReady: true, isOnQuarry: false) && hunt.heard.last.offer == .nothing)
        engine.ask(.letGo)
        try #require(isle.wait(1) { hunt.thrown == .flies } != nil, "it never left their hand")
        // Where it was in their hand it is now, and there only. By where they have hold of it, and not by any place along it: it goes off along itself.
        let palm = isle.palms[0], hold = simd_make_float3(hunt.spear.lie * SIMD4(0, Spear.grip, 0, 1)), near = simd_distance(hold, palm)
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

    /// They turn to what they aim at, wherever that is from where they stand.
    @Test func theyTurnToWhatTheyAimAt() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(10, from: 0)
        for turn in [1.1, -0.9] {
            let feet = isle.place, way = hunt.way + turn, there = feet + SIMD2(sin(way), cos(way)) * 9, mark = SIMD3(there.x, isle.terrain.height(atX: there.x, z: there.y), there.y)
            try hunt.aim { mark }
            let off = atan2(sin(hunt.player.facing - way), cos(hunt.player.facing - way))
            #expect(abs(off) < 0.2, "they look \(off) past it")
            hunt.engine.ask(.lower)
            isle.wait(2) { false }
        }
    }

    /// Two taps, and they do it once.
    @Test func whoIsAskedTwiceDoesItOnce() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(10, from: 0)
        for _ in 0..<2 {
            hunt.engine.ask(.aim)
            isle.wait(0.1) { false }
        }
        #expect(hunt.player.errands.count == 1)
        try hunt.aim { hunt.ground(0) }
        #expect(hunt.player.errands.count == 1)
    }

    /// Whoever has their hands at something else gets up from that before they aim, and does not aim any more if they were told to stop by then.
    @Test(arguments: [false, true]) func oneThingAfterTheOther(isOver: Bool) throws {
        let hunt = try hunt(), isle = hunt.isle, player = hunt.player
        try hunt.stand(10, from: 0)
        let person = try #require(player.person), pelvis = person.bones[try #require(person.figure.bone("Pelvis"))]
        func high() -> Double { Double(pelvis.simdWorldPosition.y - player.position.y) }
        let stands = high(), ahead = isle.place + SIMD2(sin(player.facing), cos(player.facing)) * 0.6
        player.see(to: Errand(act: .stick, spot: ahead, edge: 0.1))
        try #require(isle.wait(3) { high() < stands * 0.7 } != nil, "or this proves nothing")
        hunt.engine.ask(.aim)
        isle.wait(0.1) { false }
        #expect(!player.isAiming && player.isToThrow)
        if isOver {
            hunt.engine.ask(.lower)
            #expect(isle.wait(3) { player.isAiming } == nil && player.errands.isEmpty)
        } else {
            #expect(isle.wait(3) { player.isAiming } != nil && high() > stands * 0.85, "\(high()) m, and standing it is \(stands) m")
        }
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

    /// For as long as it takes: one that is thrown up into the air is on its way for longer than any arm.
    @Test func theViewStaysUntilItIsDown() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(14, from: 0)
        try hunt.aim { hunt.ground(8) + SIMD3(0, 14, 0) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(1) { hunt.spear.isInTheAir } != nil)
        let after = try #require(isle.wait(9) { !hunt.spear.isInTheAir })
        #expect(after > 2 && hunt.engine.spearing.closeness > 0.99, "\(hunt.engine.spearing.closeness) after \(after) s")
    }

    /// Whoever walks off has seen enough of that, and looks where they go.
    @Test func whoeverWalksOffLooksWhereTheyGo() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(8, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(4) { hunt.lies != nil && !hunt.player.isThrowing } != nil)
        #expect(hunt.engine.spearing.closeness > 0.9)
        hunt.engine.write { $0.input = SIMD2(0, -1) }
        isle.wait(0.85) { false }
        #expect(hunt.engine.spearing.closeness < 0.1, "\(hunt.engine.spearing.closeness)")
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

    /// Whoever aims again does not look first at what they aimed at before.
    @Test func whoAimsAgainLooksWhereTheyAim() throws {
        let hunt = try hunt(), isle = hunt.isle, player = hunt.player
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.ask(.lower)
        try #require(isle.wait(3) { player.errands.isEmpty } != nil)
        let way = hunt.way + 2
        player.place(x: player.worldX, z: player.worldZ, facing: way, on: isle.terrain)
        hunt.engine.write { ($0.heading, $0.pitch) = (way, 0) }
        isle.wait(1) { false }
        hunt.engine.ask(.aim)
        var most = 0.0
        isle.wait(1) { most = max(most, abs((player.facing - way).remainder(dividingBy: 2 * .pi))); return player.isReady }
        #expect(player.isAiming && most < 0.1, "they turned \(most) rad away from it")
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
        // They turn round for it first.
        isle.wait(0.6) { false }
        await landed()
        #expect(!hunt.player.isAiming && simd_distance(isle.place, place) > 0.5 && hunt.heard.last.aim == .atHand)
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

    /// What the dot and the button go by: they are not ready before their arm is back, and they are until the spear has left their hand.
    @Test func itIsSaidWhenTheyAreReady() async throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 0)
        hunt.engine.ask(.aim)
        isle.wait(0.2) { false }
        await landed()
        #expect(hunt.heard.last.aim == .aims(isReady: false, isOnQuarry: false))
        try #require(isle.wait(3) { hunt.player.isReady } != nil)
        hunt.engine.ask(.letGo)
        isle.frame()
        isle.frame()
        await landed()
        #expect(hunt.player.isThrowing)
        #expect(hunt.heard.last.aim == .aims(isReady: true, isOnQuarry: false))
    }

    /// A log on the shoulder takes both arms, and there is no button for the spear then.
    @Test func whoHasALogOnTheirShoulderCannotAim() async throws {
        let heard = Heard(), site = try site(built: 0, heard: heard), engine = site.engine
        await landed()
        #expect(heard.last.aim == .atHand)
        try site.lift(0)
        await landed()
        #expect(heard.last.aim == .none)
        engine.ask(.aim)
        site.isle.wait(0.5) { false }
        #expect(!engine.player.isAiming && engine.player.isHauling)
    }

    /// Whoever has gone to bed goes there, and does not aim on the way.
    @Test func whoIsOnTheirWayToBedCannotAim() async throws {
        let heard = Heard(), site = try done(heard: heard), engine = site.engine
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        site.isle.wait(0.3) { false }
        await landed()
        #expect(!engine.player.isAsleep && heard.last.aim == .none)
        engine.ask(.aim)
        #expect(site.isle.wait(12) { engine.player.isAsleep } != nil)
    }

    /// And it takes a body: without one there would be nobody to let go of it.
    @Test func whoHasNoBodyCannotAim() async throws {
        let heard = Heard(), engine = makeEngine(try island(), camp: try camp(), heard: heard), drawn = frames()
        for n in 0..<20 { engine.renderer(drawn, updateAtTime: 100 + Double(n) / 30) }
        await landed()
        #expect(heard.last.tools.contains(.spear))
        #expect(heard.last.aim == .none)
    }

    /// With a tree to see to there is no hand for it either, and with no spear there is nothing to aim.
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
        #expect(hunt.heard.last.aim == .aims(isReady: true, isOnQuarry: true))
        engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        guard case .falls = hunt.deer[0].doing else { Issue.record("it stands there: \(hunt.deer[0].doing)"); return }
        await landed()
        #expect(hunt.heard.last.hits == 1)
        let first = try off(hunt), before = hunt.spear.point
        #expect(first < 0.11, "\(first) m")
        var most = 0.0
        for _ in 0..<75 {
            isle.frame()
            most = max(most, abs(try off(hunt) - first))
        }
        #expect(most < 0.05 && simd_distance(hunt.spear.point, before) > 0.2, "it goes along with it as that falls: \(most) m")
        // It stands up out of it, and not down into the ground.
        let end = SIMD3<Double>(simd_make_float3(hunt.spear.lie.columns.3))
        #expect(end.y > isle.terrain.height(atX: end.x, z: end.z) + 0.3, "\(end.y - isle.terrain.height(atX: end.x, z: end.z)) m")
        for one in hunt.deer.dropFirst() { #expect(simd_distance(one.place, hunt.spot) > 10, "\(one.id) is at \(one.place) still") }
    }

    /// How far the point of their spear is from the middle of that deer, wherever along it that is.
    private func off(_ hunt: Hunt) throws -> Double {
        let body = try #require(hunt.engine.fauna.nodes?.body(of: hunt.deer[0].id))
        let line = ["hips", "loin", "back", "chest", "neck1", "neck2", "neck3", "head"].compactMap(body.model.figure.bone).map { SIMD3<Double>(body.pelt.bones[$0].simdWorldPosition) }
        return zip(line, line.dropFirst()).map { from, to in
            let way = to - from, part = min(max(simd_dot(hunt.spear.point - from, way) / simd_dot(way, way), 0), 1)
            return simd_distance(from + way * part, hunt.spear.point)
        }.min()!
    }

    /// **Wherever it is hit, the spear is in there, and stays there as it falls.** What counts is a little more than there is of a deer: here it is hit
    /// over its back, and in the neck.
    @Test(arguments: [(0.0, 0.85, 0.11), (0.56, 0.35, 0.06)]) func whereverItIsHitItIsInThere(ahead: Double, up: Double, near: Double) throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(9, from: 1)
        func there() -> SIMD3<Double> {
            let deer = hunt.deer[0], at = deer.place + SIMD2(sin(deer.heading), cos(deer.heading)) * ahead
            return SIMD3(at.x, isle.terrain.height(atX: at.x, z: at.y) + up, at.y)
        }
        try hunt.aim { there() }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        guard case .falls = hunt.deer[0].doing else { Issue.record("it stands there: \(hunt.deer[0].doing)"); return }
        #expect(simd_distance(hunt.spear.point, there()) < 0.4, "it went in \(simd_distance(hunt.spear.point, there())) m from there")
        var most = try off(hunt)
        for _ in 0..<75 {
            isle.frame()
            most = max(most, try off(hunt))
        }
        #expect(most < near, "its point is up to \(most) m from the middle of it")
    }

    // MARK: - What there is to hear of it

    /// One that is on the run when it is hit goes on for a bit, and the spear with it. That is where it is to be found, and not where it hit.
    @Test func inOneThatRunsItGoesAlong() throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine
        try hunt.stand(14, from: 0)
        try hunt.aim { hunt.ground(0) + SIMD3(0, 0.5, 0) }
        engine.ask(.letGo)
        let from = isle.place
        try #require(isle.wait(3) { hunt.thrown == .flies && hunt.spear.point.y - isle.terrain.height(atX: hunt.spear.point.x, z: hunt.spear.point.z) < 1.1 } != nil)
        // Right in front of it by now, and away from them.
        let point = SIMD2(hunt.spear.point.x, hunt.spear.point.z), way = simd_normalize(point - from)
        var one = Deer(id: 4, kind: .doe, herd: 1, place: point + way * 0.75, heading: atan2(way.x, way.y), doing: .flees(2))
        (one.speed, one.minds) = (8, from)
        engine.fauna.pose([one])
        try #require(isle.wait(3) { hunt.deer[0].isDown } != nil, "it was not hit")
        isle.wait(1) { false }
        let spear = SIMD2(hunt.spear.point.x, hunt.spear.point.z), off = simd_distance(try #require(hunt.lies), spear)
        #expect(simd_distance(spear, point) > 1.5, "or this proves nothing")
        #expect(off < 0.15, "it is \(off) m from where it is said to be")
    }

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

    /// A tap can come late, when they have gone on already. From over there nobody gets it back.
    @Test func fromOverThereTheyDoNotGetIt() throws {
        let hunt = try hunt(), isle = hunt.isle
        try hunt.stand(12, from: 0)
        try hunt.aim { hunt.ground(0) }
        hunt.engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.wait(1) { false }
        let spot = hunt.lies
        hunt.engine.ask(.takeSpear)
        isle.wait(0.5) { false }
        #expect(hunt.lies == spot && hunt.player.errands.isEmpty)
    }

    /// **Whoever cuts down a tree that it is in has it lying there**, and gets it from there.
    @Test func whatIsInATreeComesDownWithIt() async throws {
        let hunt = try hunt(), isle = hunt.isle, engine = hunt.engine, terrain = isle.terrain
        engine.fauna.pose([])
        func at(_ tree: Tree, _ way: Double, _ off: Double) -> SIMD2<Double> { SIMD2(tree.thing.x, tree.thing.z) + SIMD2(sin(way), cos(way)) * off }
        /// Room to stand on the way there, and on its other side.
        func isFree(_ tree: Tree, _ way: Double) -> Bool {
            [-1.6, -1.25, 1.1, 2, 3, 4, 5, 6, 7].allSatisfy { (off: Double) -> Bool in
                let spot = at(tree, way, off)
                return engine.obstacles.isClear(x: spot.x, z: spot.y, radius: 0.5) && terrain.height(atX: spot.x, z: spot.y) > terrain.definition.seaLevel + 0.5 && terrain.steepness(atX: spot.x, z: spot.y, within: 0.5) < 0.4
            }
        }
        let ways: [Double] = (0..<24).map { Double($0) * .pi / 12 }
        let near = try #require(engine.woodcutting?.trees).filter { simd_distance(SIMD2($0.thing.x, $0.thing.z), engine.home.spot) < 90 }
        let (tree, way) = try #require(near.lazy.compactMap { tree in ways.first { isFree(tree, $0) }.map { (tree, $0) } }.first)
        let feet = at(tree, way, 7), trunk = at(tree, way, 0), behind = at(tree, way, -1.25)
        hunt.player.place(x: feet.x, z: feet.y, facing: way + .pi, on: terrain)
        engine.write { ($0.heading, $0.pitch) = (way + .pi, 0.05) }
        isle.wait(0.5) { false }
        try hunt.aim { SIMD3(trunk.x, terrain.height(atX: trunk.x, z: trunk.y) + 1.2, trunk.y) }
        engine.ask(.letGo)
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.wait(1) { false }
        /// How high up the lower end of it is.
        func over() throws -> Double { try hunt.ends().map { $0.y - terrain.height(atX: $0.x, z: $0.z) }.min()! }
        try #require(try over() > 0.6, "it is not in that tree")
        hunt.player.place(x: behind.x, z: behind.y, facing: way, on: terrain)
        engine.write { ($0.heading, $0.pitch) = (way, 0.1) }
        isle.wait(0.6) { false }
        await landed()
        engine.ask(.cutDown(tree.name))
        try #require(isle.wait(60) { hunt.thrown == .flies } != nil, "it stays up there")
        try #require(isle.wait(3) { hunt.lies != nil } != nil)
        isle.wait(1) { false }
        let ends = try hunt.ends(), high = ends.map { $0.y - terrain.height(atX: $0.x, z: $0.z) }.max()!, middle = (ends[0] + ends[1]) / 2, spot = try #require(hunt.lies)
        #expect(high < 0.35, "it lies \(high) m over the ground")
        #expect(simd_distance(spot, SIMD2(middle.x, middle.z)) < 0.05 && simd_distance(spot, trunk) < 2.5, "\(simd_distance(spot, trunk)) m from there")
    }

    /// What lies flat on the ground they get down for.
    @Test(arguments: 0..<4) func theyPickItUp(side: Int) throws {
        let hunt = try hunt(), isle = hunt.isle, terrain = isle.terrain
        try hunt.lose(side: side)
        let spot = try #require(hunt.lies), low = SIMD3(spot.x, terrain.height(atX: spot.x, z: spot.y) + 0.015, spot.y), off = SIMD2(spot.x + 1, spot.y + 1)
        let along = simd_normalize(SIMD3(off.x, terrain.height(atX: off.x, z: off.y) + 0.015, off.y) - low), half = Double(Spear.long) / 2
        let blunt = SIMD3<Float>(low - along * half), turn = simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(along))
        hunt.spear.simdTransform = simd_float4x4(translation: blunt) * simd_float4x4(turn)
        hunt.engine.ask(.takeSpear)
        var lowest = Double.infinity
        isle.wait(5) {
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

    /// Whoever goes down on the way to it has it on their back when they wake up. Until then it is where it was: in the ground, or in a deer that they have no room for.
    @Test(arguments: [false, true]) func whoGoesDownOnTheWayHasIt(isInADeer: Bool) async throws {
        let hunt = try hunt(with: isInADeer ? Stock(meat: PackRules.most) : Stock(wood: 2)), isle = hunt.isle
        if isInADeer { _ = try hunt.kill(from: 1) } else { try hunt.lose(side: 3) }
        await landed()
        #expect(hunt.heard.last.offer.tap == .takeSpear)
        hunt.engine.ask(.takeSpear)
        isle.wait(0.4) { false }
        hunt.engine.driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 1_000_000, isNight: true, now: isle.today)
        isle.wait(3) { false }
        #expect(hunt.engine.driver.state.isDead && hunt.player.errands.isEmpty && hunt.thrown == nil)
        _ = try hunt.ends()
        hunt.engine.wake(now: isle.today)
        isle.wait(0.5) { false }
        #expect(!hunt.engine.driver.state.isDead && hunt.thrown == nil && hunt.spear.isHidden && !isle.harness.spear.isHidden && isle.harness.held == nil)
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
