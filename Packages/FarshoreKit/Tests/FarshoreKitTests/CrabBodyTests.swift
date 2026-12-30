import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a crab looks like while it does what it does.
///
/// On the main thread, because it makes shapes and what they are made of: see `SCNTransaction.workedOff`.
@MainActor struct CrabBodyTests {
    nonisolated private static let picture = 1.0 / 30
    private static let beach = CrabsTests.beach
    private func body() throws -> CrabBody { CrabBody(try #require(CrabModel(in: .module)), paint: SCNMaterial(), shade: Shade.sheet(Shade.material()), startingAt: 3) }
    private func crab(_ doing: Crab.Doing = .sits, at place: SIMD2<Double> = SIMD2(151.4, 180), heading: Double = 0.7, speed: Double = 0, sunk: Double = 0) -> Crab {
        Crab(id: 0, place: place, heading: heading, doing: doing, speed: speed, sunk: sunk)
    }
    private func live(_ body: CrabBody, _ crab: Crab, _ seconds: Double = picture, from away: Double = 3, held: simd_float4x4? = nil) {
        let high = Self.beach.ground(crab.place)
        for _ in 0..<max(Int((seconds / Self.picture).rounded()), 1) {
            body.live(crab, seconds: Self.picture, eye: SIMD3(Float(crab.place.x + away), Float(high), Float(crab.place.y)), held: held) { Self.beach.ground($0) }
        }
    }
    /// Where those bones of it end, in the world: at the point that is farthest out.
    private func ends(_ body: CrabBody, _ names: [String]) throws -> () -> [SIMD3<Float>] {
        let figure = body.model.figure, still = figure.joints(of: body.model.stand.pose(at: 0))
        let points = try names.map { name in
            let bone = try #require(figure.bone(name))
            let own = figure.points.indices.filter { figure.weights[$0][0] > 0.5 && Int(figure.holds[$0][0]) == bone }
            return try #require(own.max { simd_distance(figure.skin($0, still), still.places[bone]) < simd_distance(figure.skin($1, still), still.places[bone]) })
        }
        return {
            let joints: Figure.Joints = (body.pelt.bones.map(\.simdWorldOrientation), body.pelt.bones.map(\.simdWorldPosition))
            return points.map { figure.skin($0, joints) }
        }
    }
    private static let feet = ["1L", "2L", "3L", "4L", "1R", "2R", "3R", "4R"].map { "toe" + $0 }

    // MARK: - On the sand

    /// **All of its feet are on the sand**, whichever way it stands on a beach that goes down to the sea.
    @Test func itStandsOnTheSlope() throws {
        let body = try body(), feet = try ends(body, Self.feet)
        for turn in 0..<12 {
            live(body, crab(heading: Double(turn) * .pi / 6), 0.5)
            let off = feet().map { $0.y - Float(Self.beach.ground(SIMD2(Double($0.x), Double($0.z)))) }
            #expect((off.min() ?? -9) > -0.009 && (off.max() ?? 9) < 0.009, "\(turn): \(off)")
            #expect(simd_distance(SIMD2(body.node.simdPosition.x, body.node.simdPosition.z), SIMD2(151.4, 180)) < 1e-4)
        }
    }

    /// **Its feet do not slide**, whichever side it goes to and however fast.
    @Test(arguments: [CrabRules.flight, -CrabRules.flight, CrabRules.stroll, -CrabRules.home]) func itsFeetDoNotSlide(speed: Double) throws {
        let body = try body(), feet = try ends(body, Self.feet)
        // Along the water, where the ground is level under it.
        var one = crab(.goes(.zero), heading: speed > 0 ? -.pi / 2 : .pi / 2, speed: speed), all: [[SIMD3<Float>]] = []
        let seconds = 1.0 / 60
        for n in 0..<200 {
            one.place += SIMD2(cos(one.heading), -sin(one.heading)) * speed * seconds
            body.live(one, seconds: seconds, eye: SIMD3(Float(one.place.x) + 2, 13, Float(one.place.y)), held: nil) { Self.beach.ground($0) }
            // How far it is over the sand, and where.
            if n > 40 { all.append(feet().map { SIMD3($0.x, $0.y - Float(Self.beach.ground(SIMD2(Double($0.x), Double($0.z)))), $0.z) }) }
        }
        var slides: [Float] = [], gone = 0
        for foot in Self.feet.indices {
            let own = all.map { $0[foot] }, low = own.map(\.y).min() ?? 0
            for (a, b) in zip(own, own.dropFirst()) {
                if max(a.y, b.y) < low + 0.0012 { slides.append(simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z))) } else { gone += 1 }
            }
        }
        // As it comes down and as it leaves the ground it is still on its way, or already.
        slides.sort()
        #expect(slides[slides.count * 6 / 10] < 0.0006 && slides.last! < 0.005, "\(slides[slides.count * 6 / 10]) and \(slides.last!) m in a sixtieth of a second")
        #expect(slides.count > 350 && gone > 250, "\(slides.count) times down, \(gone) up")
    }

    /// As it turns on the spot its feet go as well.
    @Test func itStepsRoundAsItTurns() throws {
        let body = try body(), feet = try ends(body, Self.feet)
        var one = crab(), highest: Float = 0
        for _ in 0..<30 {
            one.heading += 0.12
            live(body, one)
            highest = max(highest, (feet().map { $0.y - Float(Self.beach.ground(SIMD2(Double($0.x), Double($0.z)))) }).max() ?? 0)
        }
        #expect(highest > 0.010, "\(highest) m")
    }

    // MARK: - What it does

    /// **Nothing about it jumps** when it goes from one thing to the next.
    @Test func nothingAboutItJumps() throws {
        for day in [1, 2, 3] {
            let body = try body(), marks = try ends(body, ["handL", "handR", "toe1L", "toe4R", "body"]), id = 0
            var crabs = Crabs([SIMD2(151.2, 180)], day: day, on: Self.beach), at = SIMD2(160.0, 181), n = 0
            var was: (crab: Crab, marks: [SIMD3<Float>])?, worst: (Float, String) = (0, ""), kinds: Set<String> = []
            for _ in 0..<(30 * 160) {
                n += 1
                // Up to it, to stand there until it is gone, and away.
                let away = simd_distance(crabs.all[id].place, at), isComing = n > 300 && n < 900
                let speed = isComing && away > 0.9 && crabs.all[id].sunk == 0 ? 2.8 : 0
                if speed > 0 { at += simd_normalize(crabs.all[id].place - at) * speed * Self.picture }
                if n == 900 { at.x += 40 }
                crabs.step(Self.picture, near: .init(place: at, speed: speed), on: Self.beach)
                let one = crabs.all[id]
                live(body, one)
                let now = marks()
                if let was, one.sunk < 1, was.crab.sunk < 1 {
                    let gone = SIMD3(Float(one.place.x - was.crab.place.x), 0, Float(one.place.y - was.crab.place.y))
                    for (a, b) in zip(now, was.marks) where simd_distance(a - gone, b) > worst.0 { worst = (simd_distance(a - gone, b), "\(was.crab.doing) to \(one.doing)") }
                    kinds.insert(String("\(one.doing)".prefix(5)))
                }
                was = (one, now)
            }
            #expect(kinds.count >= 5, "\(kinds)")
            // It turns, and its legs go four times as fast as it does.
            #expect(worst.0 < 0.075, "day \(day): \(worst)")
        }
    }

    /// **Its legs take a moment from one thing to the next**: when it stops, and when somebody lifts it up.
    @Test func itsLegsTakeAMoment() throws {
        let body = try body(), toes = try ends(body, Self.feet)
        func own() -> [SIMD3<Float>] { let home = body.node.simdWorldTransform.inverse; return toes().map { let at = home * SIMD4($0, 1); return SIMD3(at.x, at.y, at.z) } }
        /// How far any of them goes at once in the pictures after that, and how far in all of them.
        func change(_ next: () -> Void) -> (once: Float, all: Float) {
            let from = own()
            var was = from, once: Float = 0
            for _ in 0..<20 {
                next()
                let now = own()
                once = max(once, zip(now, was).map { simd_distance($0, $1) }.max() ?? 0)
                was = now
            }
            return (once, zip(was, from).map { simd_distance($0, $1) }.max() ?? 0)
        }
        var one = crab(.goes(.zero), heading: -.pi / 2, speed: CrabRules.stroll)
        for _ in 0..<17 { one.place += SIMD2(cos(one.heading), -sin(one.heading)) * one.speed * Self.picture; live(body, one) }
        one.speed = 0
        let stops = change { live(body, one) }
        live(body, crab(.isCaught), 1)
        let lifted = change { live(body, crab(.isCaught), held: simd_float4x4(translation: SIMD3(151, 13.4, 180.2))) }
        #expect(stops.all > 0.02 && stops.once < 0.6 * stops.all, "as it stops: \(stops) m")
        #expect(lifted.all > 0.03 && lifted.once < 0.4 * lifted.all, "as it is lifted up: \(lifted) m")
    }

    /// Its claws are up when it threatens somebody, and when somebody reaches for it. They stay up as it turns to whoever goes round it.
    @Test func itHoldsUpItsClaws() throws {
        let body = try body(), claws = try ends(body, ["handL", "handR"]), ground = Float(Self.beach.ground(SIMD2(151.4, 180)))
        func high(_ doing: Crab.Doing) -> Float { live(body, crab(doing), 1); return (claws().map(\.y).min() ?? 0) - ground }
        #expect(high(.threatens(0.5)) > 0.11 && high(.isCaught) > 0.11)
        #expect(high(.sits) < 0.08 && high(.goes(.zero)) < 0.08)
        var one = crab(.threatens(0.5)), lowest = high(.threatens(0.5))
        for _ in 0..<30 {
            one.heading += 0.1
            live(body, one)
            lowest = min(lowest, (claws().map(\.y).min() ?? 0) - ground)
        }
        #expect(lowest > 0.125, "\(lowest) m")
    }

    /// One claw after the other goes down to the sand when it feeds, as long as the rules say that it does.
    @Test func itFeeds() throws {
        let body = try body(), claws = try ends(body, ["handL", "handR"])
        var low: [Float] = [9, 9]
        for step in 0..<Int(CrabRules.feeding / Self.picture) {
            live(body, crab(.feeds(Double(step) * Self.picture)))
            for (k, claw) in claws().enumerated() { low[k] = min(low[k], claw.y - Float(Self.beach.ground(SIMD2(Double(claw.x), Double(claw.z))))) }
        }
        #expect(low[0] < 0.02 && low[1] < 0.02, "\(low) m over the sand")
        // How far it has got with that is what the rules say, and nothing else.
        func at(_ long: Double) -> [SIMD3<Float>] { live(body, crab(.feeds(long)), 1.5); return claws() }
        let once = at(1.2), again = at(1.2), later = at(2.4)
        #expect(zip(once, again).allSatisfy { simd_distance($0, $1) < 0.001 } && zip(once, later).contains { simd_distance($0, $1) > 0.01 })
    }

    /// **It digs itself in**, with its legs: with all of it in the sand it is not there any more.
    @Test func itDigsItselfIn() throws {
        let body = try body(), marks = try ends(body, ["body"]), feet = try ends(body, Self.feet), ground = Float(Self.beach.ground(SIMD2(151.4, 180)))
        var last: Float = 9
        for sunk in [0, 0.25, 0.5, 0.75, 0.99] {
            live(body, crab(.hides(20), sunk: sunk), 0.3)
            let high = marks()[0].y - ground, were = feet()
            live(body, crab(.hides(20), sunk: sunk))
            let gone = zip(feet(), were).map { simd_distance($0, $1) }.max() ?? 0
            #expect((gone > 0.002) == (sunk > 0), "\(sunk): its feet go \(gone) m from one picture to the next")
            #expect(high < last - (sunk > 0 ? 0.01 : 0) && !body.node.isHidden, "\(sunk): \(high) m")
            last = high
        }
        #expect(last < 0, "some of it is still to be seen: \(last) m")
        live(body, crab(.hides(20), sunk: 1))
        #expect(body.node.isHidden)
        live(body, crab(.goes(.zero), sunk: 0.9))
        #expect(!body.node.isHidden)
    }

    /// **Its shadow lies on the sand** while it goes down into that, and goes with it. It casts none itself.
    @Test func itsShadowStaysOnTheSand() throws {
        let body = try body(), ground = Float(Self.beach.ground(SIMD2(151.4, 180)))
        for sunk in [0, 0.3, 0.6, 0.9] {
            live(body, crab(.hides(20), sunk: sunk))
            #expect(!body.shade.isHidden && abs(body.shade.opacity - (1 - sunk)) < 0.01, "\(sunk): \(body.shade.opacity)")
            #expect(simd_distance(body.shade.simdWorldPosition, SIMD3(151.4, ground, 180)) < 0.002, "\(sunk): \(body.shade.simdWorldPosition)")
        }
        #expect(!body.shade.castsShadow)
        // After the sand and before the sea, which is at 50.
        #expect(body.shade.renderingOrder > 0 && body.shade.renderingOrder < 40)
        // Nobody sees where it is as long as it is in a hand.
        live(body, crab(.isCaught), held: simd_float4x4(translation: SIMD3(151, 13.4, 180.2)))
        #expect(body.shade.isHidden)
        live(body, crab())
        #expect(!body.shade.isHidden)
    }

    // MARK: - In a hand

    /// **In somebody's hand it is where that is**, however that is turned, and its legs go on.
    @Test func itIsInTheHand() throws {
        let body = try body(), toes = try ends(body, Self.feet), claws = try ends(body, ["handL", "handR"]), one = crab(.isCaught)
        live(body, one, 0.8)
        let threat = claws().map { (body.node.simdWorldTransform.inverse * SIMD4($0, 1)).y }
        var hand = simd_float4x4(simd_quatf(angle: 1.1, axis: simd_normalize(SIMD3(1, 2, 0.4))))
        hand.columns.3 = SIMD4(151, 13.4, 180.2, 1)
        live(body, one, 0.6, held: hand)
        #expect((0..<4).allSatisfy { simd_distance(body.node.simdWorldTransform[$0], hand[$0]) < 1e-4 })
        let before = toes()
        live(body, one, held: hand)
        #expect(zip(toes(), before).contains { simd_distance($0, $1) > 0.002 }, "it is dead")
        // It does not hold them up any more.
        let up = claws().map { (hand.inverse * SIMD4($0, 1)).y }
        #expect(zip(up, threat).allSatisfy { $0 < $1 - 0.04 }, "\(up) and before \(threat) m")
        // Farther off than it is ever drawn otherwise, for whoever looks from there sees the hand.
        #expect(!body.node.isHidden)
    }

    // MARK: - From afar

    /// **It is drawn as soon as any of it is in the picture**: whatever it does, all of its skin is in the room that it is said to take up.
    @Test func allOfItIsInItsRoom() throws {
        let body = try body(), figure = body.model.figure
        for skin in [body.pelt.near, body.pelt.far] {
            // What is hidden takes up none.
            skin.isHidden = false
            let room = skin.boundingBox, low = SIMD3<Float>(room.min), high = SIMD3<Float>(room.max)
            var out: Float = -9
            for clip in figure.clips.values {
                for n in 0..<12 {
                    let joints = figure.joints(of: clip.pose(through: Double(n) / 12))
                    for i in figure.points.indices { let at = figure.skin(i, joints); out = max(out, simd_reduce_max(simd_max(low - at, at - high))) }
                }
            }
            #expect(out < -0.01, "\(out) m outside of it")
        }
    }

    /// Fewer corners farther off, nothing where nobody can see it, and no going to and fro on the border.
    @Test func fromAfarItIsPlainer() throws {
        let body = try body(), one = crab()
        live(body, one, from: 2)
        #expect(!body.pelt.near.isHidden && body.pelt.far.isHidden && !body.node.isHidden)
        live(body, one, from: Double(CrabBody.reach.full) + 1)
        #expect(body.pelt.near.isHidden && !body.pelt.far.isHidden)
        // Whoever comes down the beach sees from there that something moves at the water.
        live(body, one, from: 30)
        #expect(!body.node.isHidden)
        for border in [CrabBody.reach.full, CrabBody.reach.again] {
            var changes = 0, was = body.pelt.near.isHidden
            for step in 0..<60 {
                live(body, one, from: Double(border) + 0.4 * sin(Double(step)))
                if body.pelt.near.isHidden != was { changes += 1 }
                was = body.pelt.near.isHidden
            }
            #expect(changes <= 1, "\(changes) at \(border) m")
        }
        live(body, one, from: Double(CrabBody.reach.gone) + 1)
        #expect(body.node.isHidden)
        live(body, one, from: 2)
        #expect(!body.node.isHidden && !body.pelt.near.isHidden)
    }

    /// Whoever is put somewhere else is there, and as if it had always been there.
    @Test func whoIsPutSomewhereElseIsThere() throws {
        let body = try body(), marks = try ends(body, ["handL", "toe2R"])
        live(body, crab(.threatens(1)), 1)
        let there = crab(at: SIMD2(151.4, 90), heading: 2)
        live(body, there)
        let once = marks()
        live(body, there, 0.5)
        #expect(zip(once, marks()).allSatisfy { simd_distance($0, $1) < 0.02 }, "its claws are still up")
    }

    /// All of it has been in a picture before anybody sees it.
    @Test func allOfItIsRehearsed() throws {
        let body = try body()
        live(body, crab(.hides(20), sunk: 1))
        body.rehearse(at: SIMD3(1, 2, 3))
        #expect([body.node, body.pelt.near, body.pelt.far, body.shade].allSatisfy { !$0.isHidden && $0.opacity == 1 } && simd_distance(body.node.simdWorldPosition, SIMD3(1, 2, 3)) < 1e-5)
        live(body, crab())
        #expect(simd_length(body.node.simdWorldTransform.columns.0) > 0.999, "it is still as small as for the rehearsal")
    }
}
