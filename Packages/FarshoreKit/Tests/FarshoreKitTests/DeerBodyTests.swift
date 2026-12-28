import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a deer looks like while it does what it does.
struct DeerBodyTests {
    private func body(_ kind: Deer.Kind = .doe) throws -> DeerBody {
        DeerBody(try #require(DeerModel(kind, in: .module)), paint: SCNMaterial(), startingAt: 3)
    }
    private func deer(_ doing: Deer.Doing, at place: SIMD2<Double> = SIMD2(10, 20), heading: Double = 0.7) -> Deer {
        Deer(id: 0, kind: .doe, herd: 0, place: place, heading: heading, doing: doing)
    }
    private static let picture = 1.0 / 30
    private static let feet = ["forehoofL", "forehoofR", "hindhoofL", "hindhoofR"]

    /// Where its hooves are, in the world.
    private func hoofs(_ body: DeerBody) -> [SIMD3<Float>] { Self.feet.compactMap(body.model.figure.bone).map { body.bones[$0].simdWorldPosition } }
    private func live(_ body: DeerBody, _ deer: Deer, _ seconds: Double = picture, from away: Double = 6, ground: (SIMD2<Double>) -> Double = { _ in 5 }) {
        for _ in 0..<max(Int((seconds / Self.picture).rounded()), 1) {
            body.live(deer, seconds: Self.picture, eye: SIMD3(Float(deer.place.x + away), 6, Float(deer.place.y)), ground: ground)
        }
    }

    /// Two skins, and never both or neither.
    @Test func fromAfarItHasAnotherSkin() throws {
        let body = try body(), deer = deer(.minds(9))
        live(body, deer, from: 5)
        #expect(!body.near.isHidden && body.far.isHidden)
        live(body, deer, from: 60)
        #expect(body.near.isHidden && !body.far.isHidden)
        // On the border between the two it does not go to and fro.
        var changes = 0, was = body.near.isHidden
        for step in 0..<60 {
            live(body, deer, from: 24.5 + sin(Double(step)))
            if body.near.isHidden != was { changes += 1 }
            was = body.near.isHidden
            #expect(body.near.isHidden != body.far.isHidden)
        }
        #expect(changes <= 1, "\(changes)")
        live(body, deer, from: 300)
        #expect(body.node.isHidden)
        live(body, deer, from: 5)
        #expect(!body.node.isHidden && !body.near.isHidden)
    }

    /// **Down to the grass and up again without a hoof that slides.** Whichever of them goes somewhere else is off the ground for it.
    @Test func whileItsHeadGoesDownItsHoovesStayOrAreLifted() throws {
        let body = try body(), up = deer(.minds(9)), down = deer(.grazes(9))
        live(body, up, 2)
        var before = hoofs(body), slid: Float = 0, went: Float = 0
        for step in 0..<240 {
            live(body, step < 120 ? down : up)
            let now = hoofs(body)
            for (one, next) in zip(before, now) {
                let far = simd_distance(SIMD2(one.x, one.z), SIMD2(next.x, next.z))
                went += far
                if min(one.y, next.y) < 5.034 { slid = max(slid, far) }
            }
            before = now
        }
        #expect(went > 0.3, "it never took a step")
        #expect(slid < 0.012, "\(slid) m in one picture")
    }

    /// How far down its head is, in metres over the ground.
    private func head(_ body: DeerBody) throws -> Float { body.bones[try #require(body.model.figure.bone("head"))].simdWorldPosition.y - 5 }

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
        let head = try #require(body.model.figure.bone("head")), ahead = body.bones[head].simdWorldOrientation.act(SIMD3(0, 0, 1))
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
        func rise() -> Float { body.bones[tip].simdWorldPosition.y - body.bones[root].simdWorldPosition.y }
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
        let deer = (0..<3).map { Deer(id: $0, kind: .doe, herd: 0, place: SIMD2(10, 20), heading: 0.7, doing: .minds(9)) }
        let nodes = try #require(WildlifeNodes(deer, in: .module))
        for _ in 0..<20 { nodes.show(deer, seconds: Self.picture, eye: SIMD3(16, 6, 20)) { _ in 5 } }
        let backs = nodes.bodies.map { body in body.bones.map(\.simdWorldPosition) }
        for (one, other) in [(0, 1), (1, 2), (0, 2)] {
            let apart = zip(backs[one], backs[other]).map { simd_distance($0, $1) }.max() ?? 0
            #expect(apart > 0.0005, "\(one) and \(other): \(apart) m")
        }
    }

    /// SceneKit leaves out what it takes to be out of sight, and it goes by a box. So no part of one is ever outside its own.
    @Test(arguments: Deer.Kind.allCases) func allOfItIsInItsBox(kind: Deer.Kind) throws {
        let body = try body(kind), figure = body.model.figure, (low, high) = body.near.boundingBox
        var outside: [String] = []
        func look(_ what: String) {
            let moves = zip(body.bones, figure.unposed).map { bone, unposed in body.near.simdConvertTransform(bone.simdWorldTransform, from: nil) * unposed }
            // Every seventh point will do: there are thousands of them.
            for i in stride(from: 0, to: figure.points.count, by: 7) {
                var at = SIMD4<Float>.zero
                let point = SIMD4(figure.points[i], 1)
                for k in 0..<4 { at += moves[Int(figure.holds[i][k])] * point * figure.weights[i][k] }
                let isInside = at.x > low.x && at.y > low.y && at.z > low.z && at.x < high.x && at.y < high.y && at.z < high.z
                if !isInside { outside.append("\(what): \(at)") }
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
        #expect(outside.isEmpty, "\(outside.count): \(outside.prefix(3))")
    }

    /// Running it is heard once in every stride, and walking not at all.
    @Test func itIsHeardOnceInAStride() throws {
        func heard(_ speed: Double, _ doing: Deer.Doing) throws -> Int {
            let body = try body()
            var deer = deer(doing), many = 0
            deer.speed = speed
            for _ in 0..<150 {
                deer.place += SIMD2(sin(deer.heading), cos(deer.heading)) * speed * Self.picture
                if body.live(deer, seconds: Self.picture, eye: SIMD3(Float(deer.place.x), 6, Float(deer.place.y)), ground: { _ in 5 }) { many += 1 }
            }
            return many
        }
        #expect(try heard(1.08, .walks(.zero)) == 0)
        // Five seconds at that speed are seven strides and a half.
        let strides = try heard(8.4, .flees(1))
        #expect((6...8).contains(strides), "\(strides)")
    }
}
