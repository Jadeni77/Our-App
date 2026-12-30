import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a gull looks like while it does what it does.
///
/// On the main thread, because it makes shapes and what they are made of: see `SCNTransaction.workedOff`.
@MainActor struct GullBodyTests {
    nonisolated private static let picture = 1.0 / 30
    private func body() throws -> GullBody { GullBody(try #require(GullModel(in: .module)), paint: (SCNMaterial(), SCNMaterial()), startingAt: 3) }
    private func gull(_ doing: Gull.Doing, at place: SIMD2<Double> = SIMD2(10, 20), high: Double = 5, heading: Double = 0.7) -> Gull {
        Gull(id: 0, flock: 0, place: place, height: high, heading: heading, doing: doing)
    }
    private func live(_ body: GullBody, _ gull: Gull, _ seconds: Double = picture, from away: Double = 5) {
        for _ in 0..<max(Int((seconds / Self.picture).rounded()), 1) {
            body.live(gull, seconds: Self.picture, eye: SIMD3(Float(gull.place.x + away), Float(gull.height), Float(gull.place.y)))
        }
    }

    /// The same places on both of its bodies.
    private struct Marks {
        var bill = SIMD3<Float>.zero, crown = SIMD3<Float>.zero, tail = SIMD3<Float>.zero, left = SIMD3<Float>.zero, right = SIMD3<Float>.zero
        /// How low its feet get.
        var sole: Float = 0
    }
    /// Which points of its skin those are: as it was made, it looks along +z, and the one that flies has its wings out.
    private func points(of figure: Figure) -> (marks: [Int], toes: [Int]) {
        func most(_ way: SIMD3<Float>, _ bones: [String]) -> Int {
            let some = figure.points.indices.filter { bones.contains(figure.bones[Int(figure.holds[$0][0])].name) }
            return some.max { simd_dot(figure.points[$0], way) < simd_dot(figure.points[$1], way) } ?? 0
        }
        let all = figure.bones.map(\.name)
        return ([most(SIMD3(0, 0, 1), ["head", "jaw"]), most(SIMD3(0, 1, 0), ["head"]), most(SIMD3(0, 0, -1), ["tail"]), most(SIMD3(1, 0, 0), all), most(SIMD3(-1, 0, 0), all)],
                figure.points.indices.filter { figure.bones[Int(figure.holds[$0][0])].name.hasPrefix("toes") })
    }
    /// Those of a body in the world, as it is held just now.
    private func marker(_ model: GullModel) -> (GullBody) -> Marks {
        let known = (stands: points(of: model.stands), flies: points(of: model.flies))
        return { body in
            let isFlying = body.stands.root.isHidden, half = isFlying ? body.flies : body.stands, figure = isFlying ? model.flies : model.stands
            let (marks, toes) = isFlying ? known.flies : known.stands
            let joints: Figure.Joints = (half.bones.map(\.simdWorldOrientation), half.bones.map(\.simdWorldPosition))
            let at = marks.map { figure.skin($0, joints) }
            return Marks(bill: at[0], crown: at[1], tail: at[2], left: at[3], right: at[4], sole: toes.reduce(Float(999)) { min($0, figure.skin($1, joints).y) })
        }
    }

    /// One of them through all of it: it stands there, somebody comes, it flies round, and it comes down again.
    /// - Parameter early: metres that it has left to go when somebody jumps up there, the first time that it comes down. It turns back, then.
    private func round(_ body: GullBody, day: Int = 2, turningBack early: Double? = nil, each: (Gull) -> Void) throws {
        let shore = GullsTests.beach
        var gulls = Gulls([GullsTests.flock], day: day, hour: 0.3, on: shore)
        let id = try #require(gulls.all.first { !$0.isAloft }).id, home = gulls.all[id].place
        var at = home + SIMD2(16, 2), hasFlown = false, hasTurned = early == nil
        for _ in 0..<(30 * 240) {
            let isComing = !hasFlown
            if isComing { at -= simd_normalize(at - home) * 1.4 * Self.picture }
            var somebody = Wildlife.Somebody(place: at, speed: isComing ? 1.4 : 0)
            if let early, !hasTurned, case .lands(let way) = gulls.all[id].doing, way.left < early {
                (somebody, hasTurned) = (.init(place: SIMD2(way.to.x + 9, way.to.z), speed: 2.8), true)
            }
            gulls.step(Self.picture, hour: 0.3, near: somebody, on: shore)
            let one = gulls.all[id]
            body.live(one, seconds: Self.picture, eye: SIMD3(Float(one.place.x) + 4, Float(one.height) + 1, Float(one.place.y)))
            each(one)
            if one.isAloft { hasFlown = true }
            if hasFlown, case .stands = one.doing {
                #expect(hasTurned, "nobody has frightened it as it came down")
                return
            }
        }
        Issue.record("it has not come down again")
    }

    // MARK: - Two bodies

    /// **One body at a time**, and one skin of that: with its wings open in the air and folded on the ground.
    @Test func itHasOneBodyAtATime() throws {
        let body = try body()
        var isOne = true, isRight = true, seen: Set<Bool> = []
        try round(body) { gull in
            let flies = !body.flies.root.isHidden, stands = !body.stands.root.isHidden, half = flies ? body.flies : body.stands
            isOne = isOne && flies != stands && half.near.isHidden != half.far.isHidden
            if gull.isAloft { isRight = isRight && flies } else if gull.isStanding { isRight = isRight && stands }
            seen.insert(flies)
        }
        #expect(isOne && isRight && seen.count == 2)
    }

    /// **Nothing about it jumps**, not where one body takes over from the other either: its bill, its crown and its tail go on from where they were.
    @Test func nothingAboutItJumps() throws {
        let body = try body(), marks = marker(body.model)
        for (day, early) in [(2, nil), (5, nil), (9, nil), (2, 2.5), (5, 5), (9, 12)] as [(Int, Double?)] {
            var was: (gull: Gull, marks: Marks, isFlying: Bool)?, worst = [(0, ""), (0, ""), (0, "")], swaps: [Float] = []
            try round(body, day: day, turningBack: early) { gull in
                let now = marks(body), isFlying = body.stands.root.isHidden
                if let was {
                    // Beyond what the rules have moved it. In the air they say how high its body is, and on the ground its feet.
                    let rise = gull.isAloft && was.gull.isAloft ? gull.height - was.gull.height : 0
                    let moved = SIMD3(Float(gull.place.x - was.gull.place.x), Float(rise), Float(gull.place.y - was.gull.place.y))
                    let off = [(now.bill, was.marks.bill), (now.crown, was.marks.crown), (now.tail, was.marks.tail)].map { simd_distance($0 - moved, $1) }
                    if isFlying != was.isFlying { swaps.append(off.max() ?? 9) } else {
                        for i in 0..<3 where Int(off[i] * 1000) > worst[i].0 {
                            worst[i] = (Int(off[i] * 1000), "\("\(was.gull.doing)".prefix(11)) to \("\(gull.doing)".prefix(11))")
                        }
                    }
                }
                was = (gull, now, isFlying)
            }
            #expect(swaps.count == 2 && (swaps.max() ?? 9) < 0.08, "day \(day): \(swaps) m from one to the other")
            // Millimetres in a picture. A bird turns its head as fast as that.
            for (one, most) in zip(worst, [130, 80, 80]) { #expect(one.0 < most, "day \(day): \(one.1)") }
        }
    }

    // MARK: - On the ground

    /// **Its feet are on the sand**, from the moment that it is down, and on its way there they do not go into it.
    @Test func itsFeetAreOnTheSand() throws {
        let body = try body(), marks = marker(body.model)
        var lowest: Float = 9, highest: Float = -9, inTheAir: Float = 9, folding: (Float, Float) = (9, -9)
        try round(body) { gull in
            let over = marks(body).sole - Float(GullsTests.beach.ground(gull.place))
            switch gull.doing {
            case .flies, .lands: inTheAir = min(inTheAir, over)
            case .folds: folding = (min(folding.0, over), max(folding.1, over))
            case .springs: lowest = min(lowest, over)
            default: (lowest, highest) = (min(lowest, over), max(highest, over))
            }
        }
        #expect(lowest > -0.02 && highest < 0.02, "from \(lowest) to \(highest) m")
        #expect(folding.0 > -0.02 && folding.1 < 0.03, "as its wings close from \(folding.0) to \(folding.1) m")
        #expect(inTheAir > -0.02, "\(inTheAir) m")
    }

    /// As it walks, a foot that is down stays where it is.
    @Test func aFootThatIsDownStaysThere() throws {
        let body = try body(), toes = try ["toesL", "toesR"].map { try #require(body.model.stands.bone($0)) }
        var walker = gull(.walks(SIMD2(20, 40))), was: [SIMD3<Float>] = [], worst: Float = 0, down = 0
        walker.speed = GullRules.walk
        for n in 0..<120 {
            walker.place += SIMD2(sin(walker.heading), cos(walker.heading)) * walker.speed * Self.picture
            live(body, walker)
            let now = toes.map { body.stands.bones[$0].simdWorldPosition }
            if n > 20 {
                let low = min(now[0].y, now[1].y)
                for (a, b) in zip(now, was) where a.y < low + 0.002 && b.y < low + 0.002 {
                    worst = max(worst, simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z)))
                    down += 1
                }
            }
            was = now
        }
        #expect(down > 60 && worst < 0.004, "\(worst) m in a picture, \(down)")
    }

    /// It turns one eye to whoever comes, as far as its neck goes, and does not look at them when it has not noticed them.
    @Test func itTurnsItsHeadToWhoeverComes() throws {
        let head = try #require(try body().model.stands.bone("head"))
        func looks(_ side: Double?, _ doing: Gull.Doing) throws -> Double {
            let body = try body()
            var one = gull(doing, heading: 0)
            one.minds = side.map { one.place + SIMD2(sin($0), cos($0)) * 9 }
            live(body, one, 1.5)
            let way = body.stands.bones[head].simdWorldTransform.columns.2
            return Double(atan2(way.x, way.z))
        }
        for side in [1.4, -1.4, 2.6, -2.6] {
            let turned = try looks(side, .looks(1))
            #expect(turned * side > 0 && abs(turned) > 0.5 && abs(turned) < 1.8, "to \(side): \(turned)")
        }
        // With one eye, and not with its bill, which stays beside them.
        let aside = try looks(1.4, .looks(1))
        #expect((0.6...1.1).contains(aside), "\(aside)")
        // Now and then it looks elsewhere by itself.
        let calm = try looks(1.4, .stands), alone = try looks(nil, .stands)
        #expect(abs(calm - alone) < 0.01, "\(calm) and \(alone)")
    }

    /// Its whole neck turns, a little more from bone to bone.
    @Test func itsNeckTurnsWithItsHead() throws {
        func held(_ side: Double?) throws -> [simd_quatf] {
            let body = try body()
            var one = gull(.looks(1), heading: 0)
            one.minds = side.map { one.place + SIMD2(sin($0), cos($0)) * 9 }
            live(body, one, 1.5)
            return try ["neck1", "neck2", "head"].map { body.stands.bones[try #require(body.model.stands.bone($0))].simdWorldOrientation }
        }
        let calm = try held(nil), turned = try held(1.4), by = zip(turned, calm).map { now, was in (now * was.inverse).angle }
        #expect((0.15...0.4).contains(by[0] / by[2]) && (0.4...0.7).contains(by[1] / by[2]) && by[2] > 0.6, "\(by)")
    }

    /// As it turns on the spot it lifts its feet.
    @Test func itStepsRoundAsItTurns() throws {
        let body = try body(), toes = try ["toesL", "toesR"].map { try #require(body.model.stands.bone($0)) }
        func highest(_ turns: Double) -> Float {
            var one = gull(.stands), high: Float = -9, low: Float = 9
            for _ in 0..<60 {
                one.heading += turns * Self.picture
                live(body, one)
                for toe in toes { let y = body.stands.bones[toe].simdWorldPosition.y; (high, low) = (max(high, y), min(low, y)) }
            }
            return high - low
        }
        let still = highest(0), turning = highest(1.4)
        #expect(turning > still + 0.015, "\(turning) and \(still) m")
    }

    /// It is seen to call, and to peck: its bill is wide open and up, or down at the sand.
    @Test func itIsSeenToDoWhatItDoes() throws {
        let body = try body(), marks = marker(body.model), jaw = try #require(body.model.stands.bone("jaw"))
        let calls = gull(.calls(1.06), heading: 0), pecks = gull(.pecks(0.28 * GullRules.pecking), heading: 0), stands = gull(.stands, heading: 0)
        live(body, calls, 0.5)
        let up = marks(body).bill.y, open = body.stands.bones[jaw].simdOrientation.angle
        live(body, stands, 0.5)
        let still = marks(body).bill.y, shut = body.stands.bones[jaw].simdOrientation.angle
        live(body, pecks, 0.5)
        let down = marks(body).bill.y
        #expect(up > still + 0.08 && open > shut + 0.25, "\(up), \(still), \(open), \(shut)")
        #expect(down < 5.03, "\(down)")
    }

    // MARK: - In the air

    /// Off the ground it beats its wings as hard as it can, and once it glides it holds them still.
    @Test func itBeatsItsWingsToGetUp() throws {
        var climbing: [Float] = [], gliding: [Float] = []
        let body = try body(), marks = marker(body.model)
        var one = gull(.flies(0.3), high: 9, heading: 0)
        (one.speed, one.climb, one.beats) = (5, 3, 1)
        for n in 0..<30 {
            one.doing = .flies(0.3 + Double(n) * 0.02)
            live(body, one)
            climbing.append(marks(body).left.y)
        }
        (one.doing, one.speed, one.climb, one.beats) = (.flies(20), GullRules.cruise, 0, 0)
        live(body, one, 1)
        for _ in 0..<30 {
            live(body, one)
            gliding.append(marks(body).left.y)
        }
        // When it works to get on it beats them as well, and not as hard.
        var working: [Float] = []
        one.beats = 1
        for _ in 0..<30 {
            live(body, one)
            working.append(marks(body).left.y)
        }
        func swing(_ highs: [Float]) -> Float { (highs.max() ?? 0) - (highs.min() ?? 0) }
        #expect(swing(climbing) > 0.7 && swing(gliding) < 0.1, "\(swing(climbing)) and \(swing(gliding)) m")
        #expect(swing(working) > 0.4, "\(swing(working)) m")
    }

    /// In a turn its inner wing is down, and its bill points up when it climbs. Its head stays more level than the rest of it.
    @Test func itLeansAndPoints() throws {
        let body = try body(), mark = marker(body.model), head = try #require(body.model.flies.bone("head"))
        for side in [1.0, -1.0] {
            var one = gull(.flies(20), high: 30, heading: 0.4)
            (one.speed, one.bank) = (GullRules.cruise, 0.6 * side)
            live(body, one, 0.5)
            let marks = mark(body)
            #expect(Double(marks.right.y - marks.left.y) * side > 0.55, "it leans the other way: \(marks.left.y) and \(marks.right.y)")
            let level = body.flies.bones[head].simdWorldTransform.columns.0.y, tilted = body.node.simdWorldTransform.columns.0.y
            #expect(abs(level) < 0.5 * abs(tilted), "\(level) and \(tilted)")
        }
        for climb in [2.0, -1.5] {
            var one = gull(.flies(20), high: 30, heading: 0.4)
            (one.speed, one.climb) = (GullRules.cruise, climb)
            live(body, one)
            #expect(Double(body.node.simdWorldTransform.columns.2.y) * climb > 0.05)
        }
    }

    // MARK: - From afar

    /// Fewer feathers farther off, none at all where nobody can see it, and no going to and fro on the border.
    @Test func fromAfarItIsPlainer() throws {
        let body = try body()
        for (doing, reach) in [(Gull.Doing.stands, GullBody.onFoot), (.flies(20), GullBody.onTheWing)] {
            let one = gull(doing, high: 30)
            func half() -> GullBody.Half { body.stands.root.isHidden ? body.flies : body.stands }
            live(body, one, from: 5)
            #expect(!half().near.isHidden && half().far.isHidden)
            live(body, one, from: Double(reach.full) + 3)
            #expect(half().near.isHidden && !half().far.isHidden)
            for border in [reach.full, reach.again] {
                var changes = 0, was = half().near.isHidden
                for step in 0..<60 {
                    live(body, one, from: Double(border) + 0.7 * sin(Double(step)))
                    if half().near.isHidden != was { changes += 1 }
                    was = half().near.isHidden
                }
                #expect(changes <= 1, "\(changes) at \(border) m")
            }
            live(body, one, from: Double(GullBody.gone) + 5)
            #expect(body.node.isHidden)
            live(body, one, from: 5)
            #expect(!body.node.isHidden && !half().near.isHidden)
        }
    }

    /// **Whoever sees one come down sees it stand there**, however far off that is.
    @Test func itIsStillThereWhenItIsDown() throws {
        let body = try body()
        for away in stride(from: 40.0, through: 360, by: 20) {
            live(body, gull(.flies(20), high: 1), from: away)
            let wasThere = !body.node.isHidden
            live(body, gull(.stands, high: 1), from: away)
            #expect(body.node.isHidden != wasThere, "from \(away) m")
        }
    }

    /// **From far off it is as fast as from close by**, although it is held anew for every other picture only.
    @Test func fromFarOffItIsAsFast() throws {
        let body = try body(), marks = marker(body.model)
        func beats(from away: Double) -> (beats: Int, pictures: Int) {
            var one = gull(.flies(20), high: 9, heading: 0), highs: [Float] = []
            (one.speed, one.beats) = (GullRules.cruise, 1)
            live(body, one, 1, from: away)
            for _ in 0..<120 {
                live(body, one, from: away)
                highs.append(marks(body).left.y)
            }
            let middle = highs.reduce(0, +) / Float(highs.count), steps = zip(highs, highs.dropFirst())
            return (steps.filter { $0 < middle && $1 >= middle }.count, steps.filter { abs($0 - $1) > 1e-5 }.count)
        }
        let near = beats(from: 5), far = beats(from: 100)
        #expect(near.beats > 6 && abs(near.beats - far.beats) <= 1, "\(near.beats) beats, and \(far.beats)")
        #expect(near.pictures > 110 && (55...62).contains(far.pictures), "\(near.pictures) and \(far.pictures) of 120 pictures")
    }

    /// **It is drawn as soon as any of it is in the picture**: whatever it does, all of its skin is in the room that it is said to take up.
    @Test func allOfItIsInItsRoom() throws {
        let body = try body()
        for (half, figure) in [(body.stands, body.model.stands), (body.flies, body.model.flies)] {
            for skin in [half.near, half.far] {
                // What is hidden takes up none.
                skin.isHidden = false
                let room = skin.boundingBox, low = SIMD3<Float>(room.min), high = SIMD3<Float>(room.max)
                var out: Float = -9
                for clip in figure.clips.values {
                    for n in 0..<10 {
                        let joints = figure.joints(of: clip.pose(through: Double(n) / 10))
                        for i in figure.points.indices { let at = figure.skin(i, joints); out = max(out, simd_reduce_max(simd_max(low - at, at - high))) }
                    }
                }
                #expect(out < 0, "\(out) m outside of it")
            }
        }
    }

    /// Whoever is put somewhere else is there, and its wings do not go on from where they were on the other side of the island.
    @Test func whoIsPutSomewhereElseIsThere() throws {
        let body = try body(), marks = marker(body.model)
        live(body, gull(.pecks(1)), 0.5)
        let there = gull(.stands, at: SIMD2(90, 70), heading: 2)
        live(body, there)
        let once = marks(body)
        live(body, there, 0.4)
        let later = marks(body)
        #expect(simd_distance(body.node.simdPosition, SIMD3(90, 5, 70)) < 1e-4)
        #expect(simd_distance(once.bill, later.bill) < 0.05, "its head is still down")
    }

    /// All of it has been in a picture before anybody sees it.
    @Test func allOfItIsRehearsed() throws {
        let body = try body()
        body.rehearse(at: SIMD3(1, 2, 3))
        for half in [body.stands, body.flies] { #expect(!half.root.isHidden && !half.near.isHidden && !half.far.isHidden) }
        #expect(!body.node.isHidden && simd_distance(body.node.simdWorldPosition, SIMD3(1, 2, 3)) < 1e-5)
        live(body, gull(.stands))
        #expect(body.flies.root.isHidden && simd_distance(body.node.simdWorldPosition, SIMD3(10, 5, 20)) < 1e-4)
        #expect(simd_length(body.node.simdWorldTransform.columns.0) > 0.999, "it is still as small as for the rehearsal")
    }
}
