import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a hare looks like while it does what it does.
///
/// On the main thread, because it makes shapes and what they are made of: see `SCNTransaction.workedOff`.
@MainActor struct HareBodyTests {
    nonisolated private static let picture = 1.0 / 30, middle = SIMD2(150.0, 150.0)
    private func body() throws -> HareBody { HareBody(try #require(HareModel(in: .module)), paint: (SCNMaterial(), SCNMaterial()), startingAt: 3) }
    private func hare(_ doing: Hare.Doing, at place: SIMD2<Double> = SIMD2(10, 20), heading: Double = 0.7, speed: Double = 0) -> Hare {
        Hare(id: 0, place: place, heading: heading, doing: doing, speed: speed)
    }
    private func live(_ body: HareBody, _ hare: Hare, _ seconds: Double = picture, from away: Double = 4, held: simd_float4x4? = nil, on ground: (SIMD2<Double>) -> Double = { _ in 5 }) {
        for _ in 0..<max(Int((seconds / Self.picture).rounded()), 1) {
            body.live(hare, seconds: Self.picture, eye: SIMD3(Float(hare.place.x + away), Float(ground(hare.place)), Float(hare.place.y)), held: held, on: ground)
        }
    }

    /// The same places on both of its bodies.
    private struct Marks {
        var nose = SIMD3<Float>.zero, ear = SIMD3<Float>.zero, tail = SIMD3<Float>.zero, back = SIMD3<Float>.zero
        var low: Float = 0, high: Float = 0
        var all: [SIMD3<Float>] { [nose, ear, tail, back] }
    }
    /// Which points of its skin those are. As it was made it looks along +z.
    private func points(of figure: Figure) -> [Int] {
        func most(_ way: SIMD3<Float>, _ bones: [String]) -> Int {
            let some = figure.points.indices.filter { bones.contains(figure.bones[Int(figure.holds[$0][0])].name) }
            return some.max { simd_dot(figure.points[$0], way) < simd_dot(figure.points[$1], way) } ?? 0
        }
        return [most(SIMD3(0, 0, 1), ["head"]), most(SIMD3(0.3, 1, 0), ["earL"]), most(SIMD3(0, 0, -1), ["tail"]), most(SIMD3(0, 1, 0), ["loin"])]
    }
    /// Those of a body in the world, as it is held just now.
    private func marker(_ model: HareModel) -> (HareBody) -> Marks {
        let known = (sits: points(of: model.sits), runs: points(of: model.runs))
        return { body in
            let isSitting = body.runs.root.isHidden, pelt = isSitting ? body.sits : body.runs, figure = isSitting ? model.sits : model.runs
            let joints: Figure.Joints = (pelt.bones.map(\.simdWorldOrientation), pelt.bones.map(\.simdWorldPosition))
            let at = (isSitting ? known.sits : known.runs).map { figure.skin($0, joints) }
            let highs = stride(from: 0, to: figure.points.count, by: 3).map { figure.skin($0, joints).y }
            return Marks(nose: at[0], ear: at[1], tail: at[2], back: at[3], low: highs.min() ?? 0, high: highs.max() ?? 0)
        }
    }

    /// One of them through all of it: it is at home, somebody comes, it hides, it runs, and it goes home again.
    private func round(_ body: HareBody, day: Int = 1, each: (Hare) -> Void) {
        let ground = HaresTests.meadow
        var hares = Hares([Self.middle], day: day, on: ground), at = Self.middle + SIMD2(0, 26), hasRun = false
        for n in 0..<(30 * 200) {
            let one = hares.all[0], isComing = n > 30 * 60 && !hasRun, way = one.place - at
            if isComing { at += simd_normalize(way) * 1.4 * Self.picture }
            hares.step(Self.picture, near: isComing ? .init(place: at, speed: 1.4) : nil, on: ground)
            if case .flees = hares.all[0].doing { hasRun = true }
            let now = hares.all[0]
            body.live(now, seconds: Self.picture, eye: SIMD3(Float(now.place.x) + 3, 1, Float(now.place.y)), held: nil) { _ in 0 }
            each(now)
        }
        #expect(hasRun)
    }

    // MARK: - Two bodies

    /// **One body at a time**, and one skin of that: the round one as long as it sits there, and the other for all that it does.
    @Test func itHasOneBodyAtATime() throws {
        let body = try body()
        var isOne = true, isRight = true, sat = 0, seen: Set<Bool> = []
        round(body) { hare in
            let sits = !body.sits.root.isHidden, runs = !body.runs.root.isHidden, pelt = sits ? body.sits : body.runs
            isOne = isOne && sits != runs && pelt.near.isHidden != pelt.far.isHidden
            if case .sits = hare.doing { sat += 1 } else { sat = 0 }
            // It takes a moment to sit down.
            if sat == 0 { isRight = isRight && runs } else if Double(sat) * Self.picture > 0.4 { isRight = isRight && sits }
            seen.insert(sits)
        }
        #expect(isOne && isRight && seen.count == 2)
    }

    /// **Nothing about it jumps**, not even as one body takes over from the other.
    @Test func nothingAboutItJumps() throws {
        for day in 1...3 {
            let body = try body(), marks = marker(body.model)
            var last: (marks: Marks, place: SIMD2<Double>, heading: Double, isSitting: Bool)?, worst: (still: Float, runs: Float, change: Float) = (0, 0, 0), changes = 0
            round(body, day: day) { hare in
                let now = marks(body), isSitting = body.runs.root.isHidden
                defer { last = (now, hare.place, hare.heading, isSitting) }
                guard let last else { return }
                let gone = SIMD3(Float(hare.place.x - last.place.x), 0, Float(hare.place.y - last.place.y))
                // As it wheels round, what is farther out goes farther.
                let wheels = Float(abs(hare.heading - last.heading)) * 0.35
                let most = zip(now.all, last.marks.all).map { simd_length($0 - $1 - gone) - wheels }.max() ?? 0
                if isSitting != last.isSitting { (worst.change, changes) = (max(worst.change, most), changes + 1) }
                else if hare.speed > 1 { worst.runs = max(worst.runs, most) } else { worst.still = max(worst.still, most) }
            }
            #expect(changes >= 4, "\(changes)")
            #expect(worst.still < 0.11 && worst.runs < 0.11 && worst.change < 0.055, "day \(day): \(worst)")
        }
    }

    /// From its haunches it comes down before it goes on, and does not drop.
    @Test func itComesDownFromItsHaunches() throws {
        let body = try body(), marks = marker(body.model)
        live(body, hare(.listens(0)), 2)
        let high = marks(body).ear.y
        var last = high, most: Float = 0
        for _ in 0..<20 {
            live(body, hare(.hops(SIMD2(60, 60))))
            let now = marks(body).ear.y
            (most, last) = (max(most, last - now), now)
        }
        #expect(high - last > 0.15 && most < 0.07, "\(high - last) m down, and \(most) m of that from one picture to the next")
    }

    /// **It gets round as it sits down and lean again as it gets up**, and not from one picture to the next.
    @Test func itGetsRoundLittleByLittle() throws {
        let body = try body(), model = body.model
        /// How wide it is as it is drawn, behind its shoulders.
        func wide() -> Float {
            let isSitting = body.runs.root.isHidden, pelt = isSitting ? body.sits : body.runs, figure = isSitting ? model.sits : model.runs
            let joints: Figure.Joints = (pelt.bones.map(\.simdWorldOrientation), pelt.bones.map(\.simdWorldPosition)), round = Float(pelt.near.morpher?.weight(forTargetAt: 0) ?? 0)
            var off = [SIMD3<Float>](repeating: .zero, count: figure.points.count)
            for point in figure.other { off[point.point] = point.off * round }
            return figure.points.indices.filter { ["chest", "loin"].contains(figure.bones[Int(figure.holds[$0][0])].name) }.map { abs(figure.skin($0, joints, off[$0]).x) }.max() ?? 0
        }
        func own(_ doing: Hare.Doing) -> Hare { hare(doing, at: .zero, heading: 0) }
        live(body, own(.nibbles(0)), 1)
        let lean = wide()
        var seen: [Float] = [lean]
        for doing in [Hare.Doing.sits(9), .nibbles(0)] {
            for _ in 0..<30 { live(body, own(doing)); seen.append(wide()) }
            #expect(body.runs.near.morpher?.weight(forTargetAt: 0) == body.runs.far.morpher?.weight(forTargetAt: 0))
        }
        let steps = zip(seen, seen.dropFirst()).map { abs($1 - $0) }.max() ?? 9
        #expect(seen[30] - lean > 0.03, "\(lean) and \(seen[30])")
        #expect(steps < 0.012, "\(steps)")
        #expect(abs((seen.last ?? 9) - lean) < 0.003)
    }

    // MARK: - On the ground

    /// It is on the ground whatever it does, and in none of it, but for when it leaps.
    @Test func itIsOnTheGround() throws {
        let body = try body(), marks = marker(body.model)
        var low: (least: Float, most: Float) = (9, -9), leaps: Float = 0, still = 0
        round(body) { hare in
            let at = marks(body).low
            low.least = min(low.least, at)
            still = hare.speed < 0.1 ? still + 1 : 0
            // Where it stops it comes down from its last hop first.
            if case .flees = hare.doing { leaps = max(leaps, at) } else if still > 5 { low.most = max(low.most, at) }
        }
        #expect(low.least > -0.015 && low.most < 0.015, "\(low)")
        #expect((0.06...0.2).contains(leaps), "\(leaps)")
    }

    /// On a slope it lies as the ground does, and sits up straight all the same.
    @Test func itLiesAsTheGroundDoes() throws {
        let slope: (SIMD2<Double>) -> Double = { $0.x * 0.5 }
        for heading in [0.0, 1.2, 3, -2] {
            for (doing, upright) in [(Hare.Doing.lies, 0.0), (.sits(9), 0), (.listens(1), 0.7)] {
                let body = try body()
                live(body, hare(doing, heading: heading), 2, on: slope)
                let up = simd_normalize(simd_make_float3(body.node.simdTransform.columns.1)), out = simd_normalize(SIMD3<Float>(-0.5, 1, 0))
                let off = acos(min(simd_dot(up, out), 1)), whole = acos(out.y)
                #expect(Double(off / whole) > upright - 0.02 && Double(off / whole) < upright + 0.12, "\(doing) \(heading): \(off / whole)")
                let ahead = simd_make_float3(body.node.simdTransform.columns.2)
                #expect(abs(atan2(ahead.x, ahead.z) - Float(heading)) < 0.35)
            }
        }
    }

    // MARK: - What it does

    /// One leap for as far as it goes in one, and one hop for as far as that is.
    @Test(arguments: [(9.5, 2.75), (0.8, 0.42)]) func itsStepsAreAsLongAsItsWay(speed: Double, stride: Double) throws {
        let body = try body(), marks = marker(body.model)
        var one = hare(speed > 1 ? .flees(0) : .hops(SIMD2(999, 999)), speed: speed), lows: [Float] = [], gone = 0.0
        for n in 0..<900 {
            one.place += one.ahead * (speed / 120)
            body.live(one, seconds: 1.0 / 120, eye: SIMD3(Float(one.place.x) + 3, 5, Float(one.place.y)), held: nil) { _ in 5 }
            // Once it has got going.
            if n >= 120 { (lows, gone) = (lows + [marks(body).tail.y], gone + speed / 120) }
        }
        let mean = lows.reduce(0, +) / Float(lows.count), ups = zip(lows, lows.dropFirst()).filter { $0 < mean && $1 >= mean }.count
        #expect(abs(Double(ups) - gone / stride) < 1.5, "\(ups) in \(gone) m")
    }

    /// Its ears are up when it listens, and on its back when it hides. When it eats its nose is in the grass.
    @Test func whatItDoesIsToBeSeen() throws {
        func marks(_ doing: Hare.Doing) throws -> Marks {
            let body = try body(), marks = marker(body.model)
            live(body, hare(doing), 1.5, on: { _ in 0 })
            return marks(body)
        }
        let (sits, eats, listens, lies) = (try marks(.sits(9)), try marks(.nibbles(9)), try marks(.listens(1)), try marks(.lies))
        #expect(listens.high > 0.58 && listens.nose.y > 0.42)
        #expect(lies.high < 0.24 && lies.ear.y < lies.high + 0.01 && lies.nose.y < 0.14)
        #expect(eats.nose.y < 0.11 && sits.nose.y > 0.2)
        #expect((0.36...0.46).contains(sits.high))
    }

    /// One that a spear has hit falls on its side, and stays like that.
    @Test func itFallsAndLiesThere() throws {
        let body = try body(), marks = marker(body.model)
        var one = hare(.flees(1), speed: 9.5)
        for _ in 0..<30 { one.place += one.ahead * (9.5 / 30); live(body, one, on: { _ in 0 }) }
        for n in 0..<60 {
            one.doing = .falls(Double(n) / 30)
            one.speed = max(9.5 - Double(n) * 14 / 30, 0)
            one.place += one.ahead * (one.speed / 30)
            live(body, one, on: { _ in 0 })
        }
        let there = marks(body)
        #expect(there.high < 0.17 && abs(there.low) < 0.02, "\(there)")
        live(body, one, 3, on: { _ in 0 })
        #expect(zip(marks(body).all, there.all).allSatisfy { simd_distance($0, $1) < 0.001 })
    }

    /// Where a spear hits it is where it is seen, whatever it does: `SpearRules` knows nothing of its body. A hand's breadth beside it is beside it, and its ears and
    /// its feet do not count.
    @Test(arguments: [Hare.Doing.sits(9), .nibbles(9), .listens(1), .lies, .hops(SIMD2(60, 60)), .flees(1)]) func itIsHitWhereItIsSeen(doing: Hare.Doing) throws {
        let body = try body(), terrain = Ground.drawn(seaLevel: 2) { _, _ in 5 }
        var one = hare(doing, at: SIMD2(25, 20))
        switch doing { case .hops: one.speed = HareRules.hop; case .flees: one.speed = HareRules.run; default: break }
        var (many, beyond, fat) = (0, [String: Int](), 0)
        for n in 0..<75 {
            one.place += one.ahead * (one.speed * Self.picture)
            live(body, one)
            guard n >= 45, n % 3 == 0 else { continue }
            let isSitting = body.runs.root.isHidden, pelt = isSitting ? body.sits : body.runs, figure = isSitting ? body.model.sits : body.model.runs
            let joints: Figure.Joints = (pelt.bones.map(\.simdWorldOrientation), pelt.bones.map(\.simdWorldPosition))
            let beside = SIMD3(cos(one.heading), 0, -sin(one.heading)), middle = SIMD3(one.place.x, 0, one.place.y)
            for point in stride(from: 0, to: figure.points.count, by: 11) {
                let name = figure.bones[Int(figure.holds[point][0])].name
                guard ["hips", "loin", "chest", "neck", "head", "thigh", "blade"].contains(where: name.hasPrefix) else { continue }
                let there = SIMD3<Double>(figure.skin(point, joints)), side: Double = simd_dot(there - middle, beside)
                many += 1
                if !SpearRules.isStruck(one, there, there, terrain) { beyond[name, default: 0] += 1 }
                let off = there + beside * (side < 0 ? -0.25 - side : 0.25 - side)
                if SpearRules.isStruck(one, off, off, terrain) { fat += 1 }
            }
        }
        #expect(many > 500)
        #expect(beyond.values.reduce(0, +) < many / 30, "\(beyond) of \(many)")
        #expect(fat == 0, "\(fat) of \(many)")
    }

    /// Whoever has it has it, and nobody sees one that is not there.
    @Test func itIsWhereTheirHandsAre() throws {
        let body = try body(), marks = marker(body.model), hands = simd_float4x4(translation: SIMD3(3, 7, 1))
        live(body, hare(.falls(2)), 1)
        live(body, hare(.falls(2)), 1, held: hands)
        #expect(simd_distance(marks(body).back, SIMD3(3, 7.2, 1)) < 0.25)
        // Limp, with its head and its feet below its back.
        #expect(marks(body).nose.y < marks(body).back.y - 0.1)
        #expect(!body.node.isHidden)
        live(body, hare(.isGone(100)))
        #expect(body.node.isHidden)
    }

    // MARK: - Far off

    @Test func farOffItHasFewerCorners() throws {
        let body = try body()
        for doing in [Hare.Doing.sits(9), .lies] {
            for (away, isNear, isThere) in [(5.0, true, true), (8.5, true, true), (12, false, true), (8.5, false, true), (7, true, true), (100, false, true), (130, false, false)] {
                live(body, hare(doing), 1, from: away)
                let pelt = body.runs.root.isHidden ? body.sits : body.runs
                #expect(body.node.isHidden == !isThere && (!isThere || pelt.near.isHidden == !isNear), "\(doing) at \(away) m")
            }
        }
    }

    /// **Each of them has its own time.** Of several that do the same, no two do it in step, or nearly so.
    @Test func eachOfThemHasItsOwnTime() throws {
        for doing in [Hare.Doing.nibbles(99), .listens(99), .lies] {
            let some = (0..<6).map { n in Hare(id: n, place: SIMD2(10 + Double(n) * 2, 20), heading: 0, doing: doing) }, nodes = try #require(HareNodes(some, in: .module))
            // Once they have settled, for as long as the longest of what they do takes.
            func go(_ seconds: Double) { nodes.show(some, seconds: seconds, eye: SIMD3(14, 5, 24), held: nil) { _ in 5 } }
            for _ in 0..<30 { go(Self.picture) }
            var apart: [[Int]: Double] = [:]
            for _ in 0..<60 {
                go(0.1)
                let held = nodes.bodies.map { $0.runs.bones.map(\.simdOrientation) }
                for n in 0..<6 {
                    for other in 0..<n { apart[[other, n], default: 0] += Double(zip(held[other], held[n]).map { ($0 - $1).length }.max() ?? 0) }
                }
            }
            let least = try #require(apart.min { $0.value < $1.value }), most = apart.values.max() ?? 0
            #expect(least.value > most * 0.25, "\(doing): \(least.key) are only \(least.value / most) as far apart as others")
        }
    }

    /// For a picture that nobody sees: both bodies, with all of their skins.
    @Test func itRehearses() throws {
        let body = try body()
        live(body, hare(.sits(9)), from: 500)
        body.rehearse(at: SIMD3(1, 2, 3))
        for part in [body.node, body.sits.root, body.sits.near, body.sits.far, body.runs.root, body.runs.near, body.runs.far] { #expect(!part.isHidden) }
        #expect(simd_distance(body.node.simdPosition, SIMD3(1, 2, 3)) < 0.001)
    }
}
