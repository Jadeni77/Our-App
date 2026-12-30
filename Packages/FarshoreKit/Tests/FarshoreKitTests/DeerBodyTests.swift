import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a deer looks like while it does what it does.
///
/// On the main thread, because it makes shapes and what they are made of: see `SCNTransaction.workedOff`.
@MainActor struct DeerBodyTests {
    private func body(_ kind: Deer.Kind = .doe) throws -> DeerBody {
        DeerBody(try #require(DeerModel(kind, in: .module)), paint: SCNMaterial(), startingAt: 3)
    }
    private func deer(_ doing: Deer.Doing, at place: SIMD2<Double> = SIMD2(10, 20), heading: Double = 0.7) -> Deer {
        Deer(id: 0, kind: .doe, herd: 0, place: place, heading: heading, doing: doing)
    }
    nonisolated private static let picture = 1.0 / 30
    private static let feet = ["forehoofL", "forehoofR", "hindhoofL", "hindhoofR"]

    /// Where its hooves are, in the world.
    private func hoofs(_ body: DeerBody) -> [SIMD3<Float>] { Self.feet.compactMap(body.model.figure.bone).map { body.pelt.bones[$0].simdWorldPosition } }
    private func live(_ body: DeerBody, _ deer: Deer, _ seconds: Double = picture, from away: Double = 6, ground: (SIMD2<Double>) -> Double = { _ in 5 }) {
        for _ in 0..<max(Int((seconds / Self.picture).rounded()), 1) {
            body.live(deer, seconds: Self.picture, eye: SIMD3(Float(deer.place.x + away), 6, Float(deer.place.y)), ground: ground)
        }
    }

    /// Its skin as it is held just now, in the world: every so many points of it, and the bone that each hangs on most.
    private func skin(_ body: DeerBody, every: Int = 7) -> [(at: SIMD3<Float>, bone: String)] {
        let figure = body.model.figure, moves = zip(body.pelt.bones, figure.unposed).map { bone, unposed in bone.simdWorldTransform * unposed }
        return stride(from: 0, to: figure.points.count, by: every).map { i in
            let holds = figure.holds[i], weights = figure.weights[i], point = SIMD4(figure.points[i], 1)
            var at = SIMD4<Float>.zero, most = 0
            for k in 0..<4 {
                at += moves[Int(holds[k])] * point * weights[k]
                if weights[k] > weights[most] { most = k }
            }
            return (SIMD3(at.x, at.y, at.z), figure.bones[Int(holds[most])].name)
        }
    }

    /// Two skins, and never both or neither.
    @Test func fromAfarItHasAnotherSkin() throws {
        let body = try body(), deer = deer(.minds(9))
        live(body, deer, from: 5)
        #expect(!body.pelt.near.isHidden && body.pelt.far.isHidden)
        live(body, deer, from: 60)
        #expect(body.pelt.near.isHidden && !body.pelt.far.isHidden)
        // On the border between the two it does not go to and fro.
        var changes = 0, was = body.pelt.near.isHidden
        for step in 0..<60 {
            live(body, deer, from: 24.5 + sin(Double(step)))
            if body.pelt.near.isHidden != was { changes += 1 }
            was = body.pelt.near.isHidden
            #expect(body.pelt.near.isHidden != body.pelt.far.isHidden)
        }
        #expect(changes <= 1, "\(changes)")
        live(body, deer, from: 300)
        #expect(body.node.isHidden)
        live(body, deer, from: 5)
        #expect(!body.node.isHidden && !body.pelt.near.isHidden)
    }

    /// Whoever is put somewhere else stands there. It has not run all that way in one picture.
    @Test func whoIsPutSomewhereElseStandsThere() throws {
        let body = try body()
        live(body, deer(.minds(9)), 2)
        let stood = hoofs(body).map(\.y)
        live(body, deer(.minds(9), at: SIMD2(40, 20)))
        for (was, hoof) in zip(stood, hoofs(body)) {
            #expect(abs(hoof.y - was) < 0.01, "\(hoof.y) and not \(was)")
            #expect(simd_distance(SIMD2(hoof.x, hoof.z), SIMD2(40, 20)) < 1)
        }
    }

    /// Nobody sees every step from far off. Near by none is left out.
    @Test(arguments: [(6.0, 40), (60, 20), (120, 10)]) func fromFarOffFewerOfItsStepsAreWorkedOut(away: Double, times: Int) throws {
        let body = try body(), leg = try #require(body.model.figure.bone("femurL"))
        var walker = deer(.walks(.zero)), moved = 0
        walker.speed = 1.08
        live(body, walker, 1, from: away)
        for _ in 0..<40 {
            let was = body.pelt.bones[leg].simdOrientation
            walker.place += SIMD2(sin(walker.heading), cos(walker.heading)) * walker.speed * Self.picture
            live(body, walker, from: away)
            if body.pelt.bones[leg].simdOrientation != was { moved += 1 }
        }
        #expect(abs(moved - times) <= 1, "\(moved) of 40")
    }

    /// How far its hooves go in so many pictures, all of them together, and how far one does from one picture to the next while it is on the ground.
    private func steps(_ body: DeerBody, _ pictures: Int, _ deer: (Int) -> Deer) -> (went: Float, slid: Float) {
        var before = hoofs(body), slid: Float = 0, went: Float = 0
        for picture in 0..<pictures {
            live(body, deer(picture))
            let now = hoofs(body)
            for (one, next) in zip(before, now) {
                let far = simd_distance(SIMD2(one.x, one.z), SIMD2(next.x, next.z))
                went += far
                if max(one.y, next.y) < 5.036 { slid = max(slid, far) }
            }
            before = now
        }
        return (went, slid)
    }

    /// **Down to the grass and up again without a hoof that slides.** Whichever of them goes somewhere else is off the ground for it.
    @Test func whileItsHeadGoesDownItsHoovesStayOrAreLifted() throws {
        let body = try body(), up = deer(.minds(9)), down = deer(.grazes(9))
        live(body, up, 2)
        let (went, slid) = steps(body, 240) { $0 < 120 ? down : up }
        #expect(went > 0.3, "it never took a step")
        #expect(slid < 0.004, "\(slid) m in one picture")
    }

    /// A deer that sets out for somewhere behind it: it turns, and hardly gets on as long as it does, and then it walks on.
    private struct Turning {
        var deer: Deer, left: Double
        mutating func next() -> Deer {
            let picture = DeerBodyTests.picture, turn = min(max(left, -DeerRules.strolling * picture), DeerRules.strolling * picture)
            left -= turn
            deer.heading += turn
            deer.speed = min(deer.speed + DeerRules.ease.faster * picture, DeerRules.walk * max(cos(min(abs(left), .pi / 2)), 0.1))
            deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * deer.speed * picture
            return deer
        }
    }

    /// **It takes steps to get round.** With a walk alone its hooves would go round on the ground like those of a toy.
    @Test(arguments: [2.6, -2.6, 1.2]) func whileItTurnsItsHoovesStayOrAreLifted(far: Double) throws {
        let body = try body()
        var turning = Turning(deer: deer(.walks(.zero)), left: far)
        live(body, deer(.minds(9)), 2)
        let (went, slid) = steps(body, 120) { _ in turning.next() }
        #expect(went > 1, "\(went) m")
        #expect(slid < 0.004, "\(slid) m in one picture")
    }

    /// And they stay under it, turning and after that. It does not hop round either: there is always one of them on the ground, and mostly two.
    @Test(arguments: [2.6, -2.6]) func whileItTurnsItsHoovesStayUnderIt(far: Double) throws {
        let body = try body()
        func own() -> [SIMD3<Float>] { hoofs(body).map { body.node.simdConvertPosition($0, from: nil) } }
        func apart(_ one: SIMD3<Float>, _ other: SIMD3<Float>) -> Float { simd_distance(SIMD2(one.x, one.z), SIMD2(other.x, other.z)) }
        var turning = Turning(deer: deer(.walks(.zero)), left: far), up = [0, 0, 0, 0, 0], most: Float = 0, aside = [Float](repeating: 0, count: 4)
        live(body, deer(.minds(9)), 2)
        let stood = own()
        for picture in 0..<200 {
            live(body, turning.next())
            let now = own()
            // As long as it gets nowhere.
            if abs(turning.left) > 0.9 {
                up[now.filter { $0.y > 0.045 }.count] += 1
                most = max(most, zip(now, stood).map(apart).max() ?? 0)
            }
            if picture >= 140 { for i in 0..<4 { aside[i] += (now[i].x - stood[i].x) / 60 } }
        }
        #expect(up[4] == 0 && up[3] <= 2 && up[1] + up[2] > 20, "so many times so many at once: \(up)")
        #expect(most < 0.15, "\(most) m from where it belongs")
        #expect(aside.allSatisfy { abs($0) < 0.02 }, "straight on: \(aside)")
    }

    /// Off like a shot, it does not stay behind with a hoof that is still on the ground: no leg is that long.
    @Test func noHoofIsLeftBehind() {
        let stood = [SIMD3<Float>(0.08, 0.03, 0.3), SIMD3(-0.08, 0.03, 0.3), SIMD3(0.08, 0.03, -0.3), SIMD3(-0.08, 0.03, -0.3)]
        var stance = Stance(stood)
        stance.go(toward: stood, seconds: Self.picture)
        stance.leave(SIMD2(0, 0.2), turning: 0)
        stance.go(toward: stood, seconds: Self.picture)
        #expect(zip(stance.spots, stood).allSatisfy { abs($1.z - $0.z - 0.2) < 1e-5 }, "\(stance.spots)")
        stance.leave(SIMD2(0, 0.4), turning: 0)
        stance.go(toward: stood, seconds: Self.picture)
        #expect(zip(stance.spots, stood).allSatisfy { simd_distance($0, $1) < 0.3 }, "\(stance.spots)")
    }

    /// Straight on its steps go as far ahead of it and as far back as they were measured, however long it has been walking.
    @Test(arguments: [(DeerRules.walk, PaceRules.Pace.walk), (DeerRules.trot, .trot)]) func itsStepsGoWhereTheWalkHasThem(speed: Double, pace: PaceRules.Pace) throws {
        let body = try body(), clip = try #require(body.model.paces[pace])
        var walker = deer(.walks(.zero)), low = [Float](repeating: 9, count: 4), high = [Float](repeating: -9, count: 4)
        walker.speed = speed
        for picture in 0..<450 {
            walker.place += SIMD2(sin(walker.heading), cos(walker.heading)) * speed * Self.picture
            live(body, walker)
            guard picture > 300 else { continue }
            for (i, hoof) in hoofs(body).enumerated() {
                let ahead = body.node.simdConvertPosition(hoof, from: nil).z
                (low[i], high[i]) = (min(low[i], ahead), max(high[i], ahead))
            }
        }
        let strides = (0..<60).map { clip.pose(through: Double($0) / 60).ankles.map(\.z) }
        for i in 0..<4 {
            let measured = strides.map { $0[i] }, first = measured.max() ?? 0, last = measured.min() ?? 0
            #expect(abs(high[i] - first) < 0.045 && abs(low[i] - last) < 0.045, "\(Self.feet[i]): \(low[i]) to \(high[i]), and not \(last) to \(first)")
        }
    }

    /// Nor do they slide as it sets out, or as it comes to a stop.
    @Test func settingOutAndStoppingItsHoovesStayOrAreLifted() throws {
        let body = try body()
        var walker = deer(.walks(.zero))
        live(body, deer(.minds(9)), 2)
        let (went, slid) = steps(body, 180) { picture in
            walker.speed = picture < 90 ? min(walker.speed + DeerRules.ease.faster * Self.picture, DeerRules.walk) : max(walker.speed - DeerRules.ease.slower * Self.picture, 0)
            walker.place += SIMD2(sin(walker.heading), cos(walker.heading)) * walker.speed * Self.picture
            if walker.speed == 0 { walker.doing = .minds(9) }
            return walker
        }
        #expect(went > 4)
        #expect(slid < 0.004, "\(slid) m in one picture")
    }

    /// How far down its head is, in metres over the ground.
    private func head(_ body: DeerBody) throws -> Float { body.pelt.bones[try #require(body.model.figure.bone("head"))].simdWorldPosition.y - 5 }

    @Test func itsHeadIsWhereWhatItDoesWantsIt() throws {
        let body = try body()
        live(body, deer(.grazes(9)), 3)
        #expect(try head(body) < 0.5)
        live(body, deer(.minds(9)), 2)
        let minding = try head(body)
        live(body, deer(.looks(1)), 2)
        let looking = try head(body)
        #expect(minding > 0.95 && looking > minding, "\(minding), \(looking)")
    }

    /// Frightened it has its head up in a third of the time that it takes otherwise.
    @Test func inAFrightItsHeadComesUpFaster() throws {
        func time(_ fear: Double) throws -> Int {
            let body = try body()
            live(body, deer(.grazes(9)), 3)
            var up = deer(.looks(0))
            up.fear = fear
            for step in 1..<90 {
                live(body, up)
                if try head(body) > 0.9 { return step }
            }
            return 90
        }
        let (calm, afraid) = (try time(0), try time(0.8))
        #expect(afraid * 2 < calm, "\(afraid) and \(calm) pictures")
    }

    /// Its face is to whoever it has noticed, wherever they are, as far as a neck goes round.
    @Test(arguments: [0.4, 1.5, -1.5, 2.0, 3.0, -3.0]) func itLooksAtWhatItHasNoticed(side: Double) throws {
        let body = try body()
        var deer = deer(.looks(1))
        let way = deer.heading + side
        deer.minds = deer.place + SIMD2(sin(way), cos(way)) * 12
        live(body, deer, 2)
        let head = try #require(body.model.figure.bone("head")), ahead = body.pelt.bones[head].simdWorldOrientation.act(SIMD3(0, 0, 1))
        let looks = atan2(Double(ahead.x), Double(ahead.z)), off = abs((looks - way).remainder(dividingBy: 2 * .pi))
        #expect(off < max(abs(side) - 2.2, 0) + 0.2, "\(off) rad beside it")
        // And its hooves have nothing to do with that.
        #expect(hoofs(body).allSatisfy { abs($0.y - 5.032) < 0.006 })
    }

    /// Under way, whichever hoof is on the ground stays where it is, on the flat and on a hillside.
    @Test(arguments: [1.08, 3.5, 8.3], [0, 0.22]) func underWayItsHoovesHoldTheGround(speed: Double, slope: Double) throws {
        let body = try body()
        func ground(_ at: SIMD2<Double>) -> Double { 5 + at.y * slope }
        var deer = deer(speed > 2 ? .flees(1) : .walks(.zero), heading: 0.3)
        deer.speed = speed
        var before: [SIMD3<Float>] = [], slips: [Float] = [], under: Float = 0
        // In flight each of them is down for an instant only.
        for step in 0..<300 {
            deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * speed * Self.picture
            live(body, deer, ground: ground)
            let now = hoofs(body)
            for hoof in now { under = max(under, 0.032 - (hoof.y - Float(ground(SIMD2(Double(hoof.x), Double(hoof.z)))))) }
            if step > 45 {
                for (one, next) in zip(before, now) {
                    let highs = [one, next].map { $0.y - Float(ground(SIMD2(Double($0.x), Double($0.z)))) }
                    if highs.allSatisfy({ $0 < 0.037 }) { slips.append(simd_distance(one, next)) }
                }
            }
            before = now
        }
        #expect(slips.count > 20, "\(slips.count)")
        let typical = slips.sorted()[slips.count / 2]
        #expect(typical < Float(speed * Self.picture) * 0.12, "\(typical) m of \(speed * Self.picture)")
        #expect(under < 0.02, "\(under) m in the ground")
    }

    /// In flight its tail stands up, and it does not otherwise.
    @Test func inFlightItsTailIsUp() throws {
        let body = try body(), root = try #require(body.model.figure.bone("tail1")), tip = try #require(body.model.figure.bone("tail2"))
        func rise() -> Float { body.pelt.bones[tip].simdWorldPosition.y - body.pelt.bones[root].simdWorldPosition.y }
        live(body, deer(.grazes(5)), 2)
        #expect(rise() < 0)
        var gone = deer(.flees(1))
        gone.speed = 8
        for _ in 0..<45 {
            gone.place += SIMD2(sin(gone.heading), cos(gone.heading)) * 8 * Self.picture
            live(body, gone)
        }
        #expect(rise() > 0.05, "\(rise())")
    }

    /// Two of them who do the same do not do it as one.
    @Test func eachBreathesInItsOwnTime() throws {
        // Grazing: whoever minds looks round, and each of them another way.
        let deer = (0..<3).map { Deer(id: $0, kind: .doe, herd: 0, place: SIMD2(10, 20), heading: 0.7, doing: .grazes(9)) }
        let nodes = try #require(WildlifeNodes(deer, in: .module))
        for _ in 0..<20 { nodes.show(deer, seconds: Self.picture, eye: SIMD3(16, 6, 20)) { _ in 5 } }
        let backs = nodes.bodies.map { body in body.pelt.bones.map(\.simdWorldPosition) }
        for (one, other) in [(0, 1), (1, 2), (0, 2)] {
            let apart = zip(backs[one], backs[other]).map { simd_distance($0, $1) }.max() ?? 0
            #expect(apart > 0.0005, "\(one) and \(other): \(apart) m")
        }
    }

    /// One that is not on the island any more is not to be seen on it, and the others are where they are. It can come back.
    @Test func whoIsNotThereIsNotSeen() throws {
        let deer = (0..<3).map { Deer(id: $0, kind: .doe, herd: 0, place: SIMD2(10 + 3 * Double($0), 20), heading: 0.7, doing: .grazes(9)) }
        let nodes = try #require(WildlifeNodes(deer, in: .module))
        func show(_ some: [Int]) -> [Float?] {
            nodes.show(some.map { deer[$0] }, seconds: Self.picture, eye: SIMD3(16, 6, 20)) { _ in 5 }
            return nodes.bodies.map { $0.node.isHidden ? nil : $0.node.simdPosition.x }
        }
        #expect(show([0, 1, 2]) == [10, 13, 16])
        #expect(show([0, 2]) == [10, nil, 16])
        #expect(show([2]) == [nil, nil, 16])
        #expect(show([0, 1, 2]) == [10, 13, 16])
        #expect(nodes.body(of: 1) === nodes.bodies[1] && nodes.body(of: 7) == nil)
    }

    /// SceneKit leaves out what it takes to be out of sight, and it goes by a box. So no part of one is ever outside its own.
    @Test(arguments: Deer.Kind.allCases) func allOfItIsInItsBox(kind: Deer.Kind) throws {
        let body = try body(kind), box = body.pelt.near.boundingBox, low = SIMD3<Float>(box.min), high = SIMD3<Float>(box.max)
        var outside: [String] = []
        func look(_ what: String) {
            for point in skin(body) {
                let there = body.pelt.near.simdConvertPosition(point.at, from: nil)
                if any(there .< low) || any(there .> high) { outside.append("\(what): \(there)") }
            }
        }
        live(body, deer(.grazes(9)), 3)
        look("grazing")
        live(body, deer(.looks(1)), 2)
        look("looking")
        var gone = deer(.flees(1))
        gone.speed = 8.3
        for step in 0..<60 {
            gone.place += SIMD2(sin(gone.heading), cos(gone.heading)) * gone.speed * Self.picture
            live(body, gone)
            if step % 4 == 0 { look("in flight") }
        }
        for side in [1.0, -1] {
            gone.minds = gone.place + SIMD2(cos(gone.heading), -sin(gone.heading)) * side
            for step in 0..<60 {
                gone.doing = .falls(Double(step) * Self.picture)
                live(body, gone) { at in 5 + (at.x - 10) * 0.2 }
                if step % 4 == 0 { look("falling") }
            }
        }
        #expect(outside.isEmpty, "\(outside.count): \(outside.prefix(3))")
    }

    // MARK: - It is hit

    private static let hills: [@Sendable (SIMD2<Double>) -> Double] = [{ _ in 5 }, { 5 + ($0.x - 10) * 0.25 }, { 5 - ($0.x - 10) * 0.25 }, { 5 + ($0.y - 20) * 0.25 }, { 5 - ($0.y - 20) * 0.25 }]

    /// It falls onto its side, on a hillside along that, and there it lies. Whatever it was at just before, there is no picture in between
    /// in which it is suddenly somewhere else.
    @Test(arguments: [Deer.Doing.grazes(9), .looks(1), .walks(.zero)], 0..<5) func itFallsAndLiesThere(before: Deer.Doing, hill: Int) throws {
        let body = try body(), ground = Self.hills[hill]
        var deer = deer(before)
        live(body, deer, 2, ground: ground)
        // All but the ends of its legs, which fold up in no time.
        let slow = body.model.figure.bones.indices.filter { i in !["fore", "hind", "ear"].contains { body.model.figure.bones[i].name.hasPrefix($0) } }
        var last = body.pelt.bones.map(\.simdWorldPosition), most: Float = 0
        for step in 0..<75 {
            deer.doing = .falls(Double(step) * Self.picture)
            live(body, deer, ground: ground)
            let now = body.pelt.bones.map(\.simdWorldPosition)
            for i in slow { most = max(most, simd_distance(last[i], now[i])) }
            last = now
        }
        #expect(most < 0.12, "\(most) m from one picture to the next")
        let over = skin(body, every: 3).map { point in (point.at.y - Float(ground(SIMD2(Double(point.at.x), Double(point.at.z)))), point.bone) }
        let deepest = over.map(\.0).min() ?? -1, trunk = over.filter { ["hips", "loin", "back"].contains($0.1) }.map(\.0)
        #expect(deepest > -0.05 && deepest < 0.03, "\(deepest) m")
        #expect(try #require(trunk.max()) < 0.42, "\(trunk.max() ?? 0) m")
        for name in ["hips", "head", "forehoofL", "hindhoofL"] {
            let low = try #require(over.filter { $0.1 == name }.map(\.0).min())
            #expect(low < 0.16, "its \(name) is \(low) m off the ground")
        }
        deer.doing = .falls(9)
        live(body, deer, 1, ground: ground)
        #expect(body.pelt.bones.map(\.simdWorldPosition) == last)
    }

    /// **It falls away from whoever threw the spear**, and that is in the side that is up then. On its other side it lies as well as on this one.
    @Test(arguments: Deer.Kind.allCases, [1.1, -1.1, 2.6, -2.6]) func itFallsAwayFromWhoeverHitIt(kind: Deer.Kind, way: Double) throws {
        let body = try body(kind), turned = 0.7 + way
        var deer = deer(.minds(9))
        live(body, deer, 2)
        // As far as that to its left, or to its right.
        deer.minds = deer.place + SIMD2(sin(turned), cos(turned)) * 9
        for step in 0..<75 {
            deer.doing = .falls(Double(step) * Self.picture)
            live(body, deer)
        }
        func at(_ name: String) throws -> SIMD3<Float> { body.pelt.bones[try #require(body.model.figure.bone(name))].simdWorldPosition }
        let (hit, other) = way > 0 ? ("L", "R") : ("R", "L")
        for bone in ["scapula", "femur"] { #expect(try at(bone + hit).y > at(bone + other).y + 0.08, "its \(bone)") }
        let points = skin(body, every: 3).map(\.at.y), deepest = try #require(points.min())
        #expect(deepest > 4.95 && deepest < 5.03 && points.filter { $0 < 5.05 }.count > 20, "\(deepest) m")
    }

    /// **It lies where the rules have it**, which know nothing of its body: that is where somebody walks round it, and where their hands go. By then
    /// nothing of it moves any more.
    @Test(arguments: Deer.Kind.allCases, [(1.1, 0.0), (-1.1, 0), (2.6, 0), (-2.6, 0), (1.1, 0.35), (-1.1, 0.35)]) func itLiesWhereTheRulesHaveIt(kind: Deer.Kind, from: (way: Double, slope: Double)) throws {
        let body = try body(kind), turned = 0.7 + from.way
        func ground(_ at: SIMD2<Double>) -> Double { 5 + (at.x - 10) * from.slope }
        var deer = deer(.minds(9))
        live(body, deer, 2, ground: ground)
        deer.minds = deer.place + SIMD2(sin(turned), cos(turned)) * 9
        func at(_ name: String) throws -> SIMD3<Float> { body.pelt.bones[try #require(body.model.figure.bone(name))].simdWorldPosition }
        var step = 0
        while !deer.isDown {
            deer.doing = .falls(Double(step) * Self.picture)
            live(body, deer, ground: ground)
            step += 1
        }
        let trunk = deer.trunk, was = body.pelt.bones.map(\.simdWorldPosition)
        for (bone, along) in [("hips", -Deer.Trunk.half), ("chest", Deer.Trunk.half)] {
            let there = try at(bone), meant = trunk.middle + trunk.along * along, off = simd_distance(SIMD2(Double(there.x), Double(there.z)), meant)
            #expect(off < 0.09, "its \(bone) are \(off) m from there")
            // The skin over them is as high as somebody's hand is then.
            let high = Double(there.y) - ground(SIMD2(Double(there.x), Double(there.z)))
            #expect((0.09...0.22).contains(high), "\(high) m")
        }
        deer.doing = .falls(9)
        live(body, deer, 0.5, ground: ground)
        let went = zip(body.pelt.bones.map(\.simdWorldPosition), was).map { simd_distance($0, $1) }.max()!
        #expect(went < 0.01, "it went on for \(went) m")
    }

    /// Where a spear hits it is where it is seen, whatever it does: `SpearRules` knows nothing of its body. A hand's breadth beside it is
    /// beside it, and its legs and antlers do not count.
    @Test(arguments: [Deer.Doing.grazes(9), .looks(1), .walks(.zero)]) func itIsHitWhereItIsSeen(doing: Deer.Doing) throws {
        let body = try body(), terrain = Ground.drawn(seaLevel: 2) { _, _ in 5 }
        var deer = deer(doing, at: SIMD2(30, 20))
        if case .walks = doing { deer.speed = DeerRules.walk }
        for _ in 0..<60 {
            deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * deer.speed * Self.picture
            live(body, deer)
        }
        let beside = SIMD3(cos(deer.heading), 0, -sin(deer.heading)), middle = SIMD3(deer.place.x, 0, deer.place.y)
        let solid = ["hips", "loin", "back", "neck", "scapula", "femur", "head", "jaw"]
        var (many, fat, beyond) = (0, 0, [String: Int]())
        for (at, name) in skin(body, every: 5) {
            guard solid.contains(where: name.hasPrefix) else { continue }
            let there = SIMD3<Double>(at), side: Double = simd_dot(there - middle, beside)
            many += 1
            if !SpearRules.isStruck(deer, there, there, terrain) { beyond[name, default: 0] += 1 }
            let off = there + beside * (side < 0 ? -0.32 - side : 0.32 - side)
            if SpearRules.isStruck(deer, off, off, terrain) { fat += 1 }
        }
        #expect(many > 200)
        #expect(beyond.values.reduce(0, +) < many / 30, "\(beyond) of \(many)")
        #expect(fat == 0, "\(fat) of \(many)")
    }

    /// **It is heard as its side comes down on the ground**, once. One that has been lying there is not.
    @Test(arguments: [1.0 / 60, 1.0 / 30, 0.1]) func itIsHeardAsItComesDown(picture: Double) throws {
        let body = try body(), hips = try #require(body.model.figure.bone("hips"))
        var deer = deer(.looks(1)), highs: [Float] = [], heard: [Int] = []
        func live() -> Noise? { body.live(deer, seconds: picture, eye: SIMD3(Float(deer.place.x), 6, Float(deer.place.y)), ground: { _ in 5 }) }
        #expect(live() == nil)
        for n in 0..<Int(3 / picture) {
            deer.doing = .falls(Double(n) * picture)
            if let noise = live() {
                #expect(noise == .collapse)
                heard.append(n)
            }
            highs.append(body.pelt.bones[hips].simdWorldPosition.y - 5)
        }
        let at = try #require(heard.first), lies = highs.last!, before = max(at - Int((0.12 / picture).rounded(.up)), 0)
        #expect(heard.count == 1 && highs[at] - lies < 0.1 && highs[before] - lies > 0.12, "\(heard): \(highs[before]) m up, \(highs[at]) m, and \(lies) m in the end")
        let other = try self.body()
        #expect((0..<30).allSatisfy { n in
            deer.doing = .falls(60 + Double(n) * picture)
            return other.live(deer, seconds: picture, eye: SIMD3(Float(deer.place.x), 6, Float(deer.place.y)), ground: { _ in 5 }) == nil
        })
    }

    /// Running it is heard once in every stride, and walking not at all.
    @Test func itIsHeardOnceInAStride() throws {
        func heard(_ speed: Double, _ doing: Deer.Doing) throws -> Int {
            let body = try body()
            var deer = deer(doing), many = 0
            deer.speed = speed
            for _ in 0..<150 {
                deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * speed * Self.picture
                if body.live(deer, seconds: Self.picture, eye: SIMD3(Float(deer.place.x), 6, Float(deer.place.y)), ground: { _ in 5 }) == .hooves { many += 1 }
            }
            return many
        }
        #expect(try heard(1.08, .walks(.zero)) == 0)
        // Five seconds at that speed are seven strides and a half.
        let strides = try heard(8.4, .flees(1))
        #expect((6...8).contains(strides), "\(strides)")
    }

    /// And that is when its left forehoof comes down, not at some other moment of the stride.
    @Test(arguments: [3.6, 5.3, 8.4]) func itIsHeardAsItsHoofComesDown(speed: Double) throws {
        let body = try body()
        var deer = deer(.flees(1)), highs: [Float] = [], heard: [Int] = []
        deer.speed = speed
        for picture in 0..<150 {
            deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * speed * Self.picture
            if body.live(deer, seconds: Self.picture, eye: SIMD3(Float(deer.place.x), 6, Float(deer.place.y)), ground: { _ in 5 }) == .hooves { heard.append(picture) }
            highs.append(hoofs(body)[0].y - 5)
        }
        // Once it is under way.
        let low = try #require(highs.dropFirst(60).min()), high = try #require(highs.dropFirst(60).max()), times = heard.filter { $0 > 60 }
        #expect(times.count > 3)
        for time in times {
            let (before, then) = ((highs[time - 2] - low) / (high - low), (highs[time] - low) / (high - low))
            #expect(then < 0.12 && before > 0.2, "\(before) of the way up, and then \(then)")
        }
    }
}
