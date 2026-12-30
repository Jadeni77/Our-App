import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The two people, read from the files that ship, and what happens to their
/// legs on a hillside.
struct FigureTests {
    private func figure(_ who: Person.Who) throws -> Figure {
        try #require(Figure(named: "person-\(who.rawValue)", in: .module))
    }

    @Test(arguments: Person.Who.allCases)
    func everybodyHasEveryMoveTheGameAsksFor(who: Person.Who) throws {
        let figure = try figure(who)
        for move in ["idle", "breathe", "look", "walk", "run", "weary", "kneel", "work", "rise", "chop", "sleep"] {
            #expect(figure.clips[move] != nil, "\(who) cannot \(move)")
        }
        #expect(Set(figure.parts.map(\.material)) == ["body", "head", "opacity"])
        #expect((1.6...1.95).contains(figure.height))
    }

    /// **Their eyes shut.** Looked at from the front there are eyeballs between their lids, and with every point of those as far on as the file
    /// says there is nothing but lids. And a lid goes over an eye, and not through it or away from it.
    @Test(arguments: Person.Who.allCases, [-1, 1] as [Float]) func theirEyesShut(who: Person.Who, side: Float) throws {
        let figure = try figure(who), lids = figure.other.filter { figure.points[$0.point].x * side > 0 }
        var middle = SIMD3<Float>.zero, isLid = Set<Int>()
        #expect(lids.count > 40)
        for lid in lids {
            #expect(simd_length(lid.off) < 0.012 && abs(lid.off.x) < 0.001)
            middle += figure.points[lid.point] / Float(lids.count)
            isLid.insert(lid.point)
        }
        let head = try #require(figure.parts.first { $0.material == "head" }), corners = figure.indices[head.first..<head.first + head.count].map { Int($0) }
        var near: [[Int]] = []
        for first in stride(from: 0, to: corners.count, by: 3) {
            let three = Array(corners[first..<first + 3])
            if three.contains(where: { simd_distance(figure.points[$0], middle) < 0.03 }) { near.append(three) }
        }
        /// Whether it is not a lid that is there for whoever looks at that spot.
        func isOpen(_ spot: SIMD2<Float>, _ points: [SIMD3<Float>]) -> Bool {
            var nearest = -Float.infinity, isOpen = false
            for three in near {
                let a = points[three[0]], b = points[three[1]] - a, c = points[three[2]] - a, to = SIMD2<Float>(spot.x - a.x, spot.y - a.y)
                let whole: Float = b.x * c.y - c.x * b.y
                guard abs(whole) > 1e-12 else { continue }
                let s: Float = (to.x * c.y - c.x * to.y) / whole, t: Float = (b.x * to.y - to.x * b.y) / whole
                guard s >= 0, t >= 0, s + t <= 1 else { continue }
                let z: Float = a.z + s * b.z + t * c.z
                if z > nearest { (nearest, isOpen) = (z, !three.contains(where: isLid.contains)) }
            }
            return isOpen
        }
        /// Of so many spots on that eye, how many are not a lid.
        func open(_ shut: Float) -> Int {
            var points = figure.points, seen = 0
            for lid in lids { points[lid.point] += lid.off * shut }
            for i in 0..<11 {
                for j in 0..<9 {
                    let spot = SIMD2<Float>(middle.x + Float(i) * 0.002 - 0.01, middle.y + Float(j) * 0.001 - 0.004)
                    if isOpen(spot, points) { seen += 1 }
                }
            }
            return seen
        }
        #expect(open(0) > 25, "\(open(0)) of 99")
        #expect(open(1) == 0, "\(open(1)) of 99")
        #expect(open(0.5) < open(0))
    }

    /// Every corner of every triangle, and every bone a point is held by, has
    /// to exist: SceneKit does not check, and what it draws instead is shards.
    @Test(arguments: Person.Who.allCases)
    func theSkinIsWhole(who: Person.Who) throws {
        let figure = try figure(who)
        #expect(figure.indices.allSatisfy { Int($0) < figure.points.count })
        #expect(figure.holds.allSatisfy { hold in (0..<4).allSatisfy { Int(hold[$0]) < figure.bones.count } })
        #expect(figure.weights.allSatisfy { abs($0.sum() - 1) < 0.01 })
        #expect(figure.parts.map(\.count).reduce(0, +) == figure.indices.count)
        #expect(figure.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    /// **Shoes to cross an island in.** The woman this one is made from wears pointed boots,
    /// on heels a centimetre across.
    @Test(arguments: Person.Who.allCases, [-1, 1] as [Float])
    func theyStandOnSolidHeelsWithRoomForTheirToes(who: Person.Who, side: Float) throws {
        let foot = try figure(who).points.filter { $0.x * side > 0 && $0.y < 0.13 }
        let back = try #require(foot.map(\.z).min()), front = try #require(foot.map(\.z).max())
        /// From one end of them to the other, to the side and lengthways.
        func size(_ points: [SIMD3<Float>]) throws -> SIMD2<Float> {
            let xs = points.map(\.x).sorted(), zs = points.map(\.z).sorted()
            return SIMD2(try #require(xs.last) - xs[0], try #require(zs.last) - zs[0])
        }
        let heel = try size(foot.filter { $0.y < 0.012 && $0.z < back + 0.09 })
        #expect(heel.x > 0.045 && heel.y > 0.04, "\(heel)")
        let toes = try size(foot.filter { $0.z > front - 0.02 })
        #expect(toes.x > 0.045, "\(toes)")
    }

    /// **A heel is one solid piece.** The ankle over it bends, most of all when they kneel,
    /// and whatever of the heel hangs on the leg as well as on the foot bends with it: then
    /// its underside folds, and there is a hole in it.
    @Test(arguments: Person.Who.allCases, [-1, 1] as [Float])
    func aHeelDoesNotBend(who: Person.Who, side: Float) throws {
        let figure = try figure(who), all = figure.points, bone = try #require(figure.bone(side > 0 ? "L Foot" : "R Foot"))
        let foot = all.indices.filter { all[$0].x * side > 0 && all[$0].y < 0.13 }
        let back = try #require(foot.map { all[$0].z }.min())
        let under = foot.filter { all[$0].y < 0.012 && all[$0].z < back + 0.09 }
        #expect(under.count > 3)
        var strayed: Float = 0
        for clip in figure.clips.values {
            for i in 0...40 {
                let joints = figure.joints(of: clip.pose(through: Double(i) / 40))
                for point in under { strayed = max(strayed, simd_distance(figure.skin(point, joints), figure.carried(point, by: bone, joints))) }
            }
        }
        #expect(strayed < 0.001, "\(strayed) m")
    }

    /// Standing, walking or running, the lower foot is on the ground — which is
    /// at zero, because that is where the terrain puts it. The ankle is about
    /// ten centimetres up.
    @Test(arguments: Person.Who.allCases, ["idle", "walk", "run", "weary"])
    func theLowerFootIsOnTheGround(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let ankles = [try #require(figure.bone("L Foot")), try #require(figure.bone("R Foot"))]
        let lowest = (0..<40).map { i in
            let places = figure.joints(of: clip.pose(through: Double(i) / 40)).places
            return ankles.map { places[$0].y }.min()!
        }
        #expect(lowest.min()! > 0.03 && lowest.min()! < 0.16, "\(lowest.min()!)")
    }

    /// **Nobody kneels on air.** Whoever stays in one place is on the ground all the while,
    /// and not only at their lowest. He once knelt down as much as 2.7 centimetres above it,
    /// she 1.7, and in a low sun there was light under their boots. What is done once is on
    /// it to the millimetre; what goes round and round may breathe.
    @Test(arguments: Person.Who.allCases, ["idle", "breathe", "look", "kneel", "work", "rise"])
    func whoeverStaysInOnePlaceStaysOnTheGround(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let heights = (0...60).map { lowest(figure, clip.pose(through: Double($0) / 60)) }
        let slack: Float = clip.loops ? 0.005 : 0.001
        #expect(heights.min()! > -slack && heights.max()! < slack, "from \(heights.min()!) to \(heights.max()!) m")
    }

    /// How high the lowest point of their boots is over the ground, or of one of them: 1 is the
    /// left one, -1 the right one.
    private func lowest(_ figure: Figure, _ pose: Figure.Pose, _ side: Float? = nil, over ground: (SIMD2<Float>) -> Float = { _ in 0 }) -> Float {
        let joints = figure.joints(of: pose)
        return figure.points.indices.filter { figure.points[$0].y < 0.04 && figure.points[$0].x * (side ?? figure.points[$0].x) > 0 }.map {
            let at = figure.skin($0, joints)
            return at.y - ground(SIMD2(at.x, at.z))
        }.min()!
    }

    /// **Feet stay where they land.** The recorded speed is what the game plays
    /// a clip against, so a wrong one is a slide. Measured from the legs: while
    /// a foot is down, it goes backward under the body as fast as the body is
    /// said to go forward.
    @Test(arguments: Person.Who.allCases, ["walk", "run"])
    func theRecordedSpeedIsTheSpeedOfTheFeet(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let ankles = [try #require(figure.bone("L Foot")), try #require(figure.bone("R Foot"))]
        let steps = 120, dt = clip.seconds / Double(steps)
        let strides = (0...steps).map { i in figure.joints(of: clip.pose(at: Double(i) * dt)).places }
        // Down, and not merely the lower of the two: there is a moment in every
        // running stride when neither foot is on the ground.
        let ground = strides.flatMap { places in ankles.map { places[$0].y } }.min()!
        var speeds: [Double] = []
        for (now, next) in zip(strides, strides.dropFirst()) {
            for ankle in ankles where now[ankle].y < ground + 0.02 && next[ankle].y < ground + 0.02 {
                speeds.append(Double(now[ankle].z - next[ankle].z) / dt)
            }
        }
        #expect(speeds.count > steps / 10)
        let typical = speeds.sorted()[speeds.count / 2]
        #expect(abs(typical - clip.speed) < clip.speed * 0.12, "feet \(typical), said \(clip.speed)")
    }

    /// Strides begin with the left foot forward, so that a walk can become a
    /// run without the feet changing places in between.
    @Test(arguments: Person.Who.allCases, ["walk", "run", "weary"])
    func everyStrideStartsOnTheSameFoot(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let left = try #require(figure.bone("L Foot")), right = try #require(figure.bone("R Foot"))
        func lead(_ through: Double) -> Float {
            let places = figure.joints(of: clip.pose(through: through)).places
            return places[left].z - places[right].z
        }
        #expect(lead(0) > 0.2)
        #expect(lead(0.5) < -0.2)
    }

    /// A footstep is heard when a foot is seen to land: it is down, and a moment
    /// ago it was not. The two of them land half a stride apart.
    @Test(arguments: Person.Who.allCases, ["walk", "run", "weary"])
    func aFootLandsWhereItMeetsTheGround(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let landing = figure.landing(of: clip)
        for (side, lands) in [("L", landing.x), ("R", landing.y)] {
            let joints = [try #require(figure.bone(side + " Foot")), try #require(figure.bone(side + " Toe0"))]
            func height(_ through: Double) -> Float {
                let places = figure.joints(of: clip.pose(through: through - floor(through))).places
                return joints.map { joint in
                    places[joint].y - (0..<50).map { figure.joints(of: clip.pose(through: Double($0) / 50)).places[joint].y }.min()!
                }.min()!
            }
            #expect(height(lands) < 0.015, "\(side) is in the air at \(lands)")
            #expect(height(lands - 0.06) > height(lands) + 0.004, "\(side) was down before \(lands)")
            #expect(height(lands - 0.2) > 0.02, "\(side) never left the ground")
        }
        let apart = landing.y - landing.x
        #expect(abs(apart - floor(apart) - 0.5) < 0.08)
    }

    /// A clip that loops has no seam, or there is a hitch in every stride.
    @Test(arguments: Person.Who.allCases, ["idle", "walk", "run", "weary", "breathe"])
    func loopsHaveNoSeam(who: Person.Who, move: String) throws {
        let figure = try figure(who), clip = try #require(figure.clips[move])
        let last = figure.joints(of: clip.pose(at: clip.seconds - 1e-6)).places
        let first = figure.joints(of: clip.pose(at: 0)).places
        #expect(zip(last, first).allSatisfy { simd_distance($0, $1) < 0.01 })
    }

    /// Down on one knee is down: the hips come most of the way to the ground,
    /// and getting up brings them back.
    @Test(arguments: Person.Who.allCases)
    func kneelingGoesDownAndRisingComesUp(who: Person.Who) throws {
        let figure = try figure(who)
        let kneel = try #require(figure.clips["kneel"]), rise = try #require(figure.clips["rise"])
        let standing = kneel.pose(at: 0).hips.y
        #expect(kneel.pose(at: kneel.seconds).hips.y < standing - 0.25)
        #expect(abs(rise.pose(at: rise.seconds).hips.y - standing) < 0.06)
    }

    // MARK: - Files that are not what they say

    @Test func aFileCutShortIsRefusedAndNotReadPastItsEnd() throws {
        let url = try #require(Bundle.module.url(forResource: "person-f", withExtension: "body"))
        let whole = try Data(contentsOf: url)
        #expect(Figure(whole) != nil)
        for share in [0.02, 0.3, 0.9, 0.999] { #expect(Figure(whole.prefix(Int(Double(whole.count) * share))) == nil) }
        #expect(Figure(Data("not a person".utf8)) == nil)
        #expect(Figure(Data()) == nil)
    }

    // MARK: - Feet on a hillside

    private func ankles(_ figure: Figure, _ pose: Figure.Pose) throws -> (left: SIMD3<Float>, right: SIMD3<Float>) {
        let places = figure.joints(of: pose).places
        return (places[try #require(figure.bone("L Foot"))], places[try #require(figure.bone("R Foot"))])
    }

    @Test(arguments: Person.Who.allCases)
    func onFlatGroundNothingIsChanged(who: Person.Who) throws {
        let figure = try figure(who), footing = try #require(Footing(figure))
        let pose = try #require(figure.clips["walk"]).pose(through: 0.3)
        let before = try ankles(figure, pose), after = try ankles(figure, footing.settle(pose) { _ in 0 })
        #expect(simd_distance(before.left, after.left) < 0.012)
        #expect(simd_distance(before.right, after.right) < 0.012)
    }

    /// **The whole point: on a hillside each boot is as far above the ground as it was above the
    /// studio floor**, and one that is on the ground lies on it. An ankle that is as far above it
    /// as before does not do: a boot that lies on a slope is taller, measured straight up, and
    /// on the steepest ground anybody walks on it was 6 centimetres in the rock.
    @Test(arguments: Person.Who.allCases, [SIMD2(0, 0.25), SIMD2(0.1, -0.6), SIMD2(0.8, 0), SIMD2(-0.5, 0.7), SIMD2(0.3, 1.1)] as [SIMD2<Float>])
    func eachBootMeetsTheGroundUnderIt(who: Person.Who, slope: SIMD2<Float>) throws {
        let figure = try figure(who), footing = try #require(Footing(figure))
        func ground(_ at: SIMD2<Float>) -> Float { simd_dot(at, slope) }
        for (move, through) in [("idle", 0), ("walk", 0), ("walk", 0.12), ("walk", 0.3), ("walk", 0.5), ("walk", 0.62), ("walk", 0.8)] {
            let pose = try #require(figure.clips[move]).pose(through: through), after = footing.settle(pose, on: ground)
            for side in [1, -1] as [Float] {
                let was = lowest(figure, pose, side), now = lowest(figure, after, side, over: ground)
                #expect(abs(now - was) < 0.01, "\(move) at \(through): \(now) m, not \(was)")
            }
        }
    }

    /// One that is well up in the air behind them has nothing to do with the hillside.
    @Test(arguments: Person.Who.allCases) func aFootInTheAirIsHeldAsItWas(who: Person.Who) throws {
        let figure = try figure(who), footing = try #require(Footing(figure)), run = try #require(figure.clips["run"])
        var seen = 0
        for i in 0..<20 {
            let pose = run.pose(through: Double(i) / 20), after = footing.settle(pose) { $0.y * 0.8 }
            for (side, name) in [(1, "L Foot"), (-1, "R Foot")] as [(Float, String)] where lowest(figure, pose, side) > 0.2 {
                let foot = try #require(figure.bone(name))
                let turned = figure.joints(of: after).turns[foot] * figure.joints(of: pose).turns[foot].inverse
                // The slope itself is 0.67 steep, as an angle.
                #expect(abs(turned.angle) < 0.12, "\(turned.angle) at \(i * 5) %")
                seen += 1
            }
        }
        #expect(seen > 0, "or nobody lifts their feet")
    }

    /// Every pose says where its ankles belong. Recorded ones say what the joints say, between
    /// two frames too: a little beside it, and the knees make up for it, back and forth, thirty
    /// times a second.
    @Test(arguments: Person.Who.allCases) func inWhatWasRecordedTheAnklesAreWhereTheJointsPutThem(who: Person.Who) throws {
        let figure = try figure(who)
        for (name, clip) in figure.clips {
            for i in 0...100 {
                let pose = clip.pose(through: Double(i) / 100), at = try ankles(figure, pose)
                #expect(pose.ankles.count == 2)
                #expect(simd_distance(pose.ankles[0], at.left) < 1e-5 && simd_distance(pose.ankles[1], at.right) < 1e-5, "\(name) at \(i) %")
            }
        }
    }

    /// **On the way from one pose to another so are the feet**, in a straight line, and the legs
    /// bend for it. Mixing the joints alone puts them somewhere else, by up to 16 centimetres.
    @Test(arguments: Person.Who.allCases, [("idle", 0.03), ("kneel", 0.12)] as [(String, Float)])
    func onTheWayToAnotherPoseTheFeetAreOnTheWayToo(who: Person.Who, from: (move: String, astray: Float)) throws {
        let figure = try figure(who), footing = try #require(Footing(figure))
        let from = (pose: try #require(figure.clips[from.move]).pose(through: 1), astray: from.astray), walk = try #require(figure.clips["walk"])
        var astray: Float = 0
        for i in 0..<20 {
            let to = walk.pose(through: Double(i) / 20)
            for part in [0.25, 0.5, 0.75] as [Float] {
                let mixed = from.pose.toward(to, part), alone = try ankles(figure, mixed), after = try ankles(figure, footing.settle(mixed) { _ in 0 })
                for (foot, now, without) in [(0, after.left, alone.left), (1, after.right, alone.right)] {
                    let there = simd_mix(from.pose.ankles[foot], to.ankles[foot], SIMD3(repeating: part)), off = now - there
                    // Up, a little, where the boot is tipped and would be in the ground.
                    #expect(abs(off.x) < 0.0005 && abs(off.z) < 0.0005 && off.y > -0.0005 && off.y < 0.015, "\(off)")
                    astray = max(astray, simd_distance(without, there))
                }
            }
        }
        #expect(astray > from.astray, "or there is nothing to put right")
    }

    /// **A foot in the ground is lifted onto it**, and the knee gives. The body stays where it
    /// was: hips that came up with the foot would be seen to hop.
    @Test(arguments: Person.Who.allCases, [0.03, 0.12] as [Float])
    func aFootInTheGroundIsLiftedOntoIt(who: Person.Who, deep: Float) throws {
        let figure = try figure(who), footing = try #require(Footing(figure))
        var pose = try #require(figure.clips["idle"]).pose(at: 0)
        pose.hips.y -= deep
        for i in pose.ankles.indices { pose.ankles[i].y -= deep }
        #expect(lowest(figure, pose) < -deep + 0.005)
        let after = footing.settle(pose) { _ in 0 }
        #expect(abs(lowest(figure, after)) < 0.002, "\(lowest(figure, after)) m")
        #expect(after.hips == pose.hips)
    }

    /// Bones do not stretch. A leg that reached farther than it is long would
    /// be the solver inventing somebody.
    @Test func legsKeepTheirLength() throws {
        let figure = try figure(.woman), footing = try #require(Footing(figure))
        let pose = try #require(figure.clips["run"]).pose(through: 0.2)
        let after = footing.settle(pose) { $0.y * 0.9 - 0.3 }
        func lengths(_ pose: Figure.Pose) throws -> [Float] {
            let places = figure.joints(of: pose).places
            return try ["L", "R"].flatMap { side in
                let thigh = places[try #require(figure.bone("\(side) Thigh"))], calf = places[try #require(figure.bone("\(side) Calf"))]
                return [simd_distance(thigh, calf), simd_distance(calf, places[try #require(figure.bone("\(side) Foot"))])]
            }
        }
        for (a, b) in zip(try lengths(pose), try lengths(after)) { #expect(abs(a - b) < 0.001) }
    }

    // MARK: - Knees

    /// **A knee is a hinge**: whatever they do, it turns about one axis of the thigh and no
    /// other. `Footing` bends it about that one.
    @Test(arguments: Person.Who.allCases, ["L Calf", "R Calf"]) func aKneeIsAHinge(who: Person.Who, calf: String) throws {
        let figure = try figure(who), knee = try #require(figure.bone(calf))
        for (name, clip) in figure.clips {
            for i in 0...50 {
                let turn = clip.pose(through: Double(i) / 50).turns[knee], bent = 2 * atan2(turn.imag.z, turn.real)
                #expect(abs(turn.imag.x) < 0.001 && abs(turn.imag.y) < 0.001 && bent < 0.01 && bent > -.pi, "\(name) at \(i * 2) %: \(turn)")
            }
        }
    }

    /// **However straight a leg is, its knee bends the same way.** A straight one does not say
    /// which way that is. Guessed, it was 6 to 10 degrees beside the way the knee does bend, and
    /// whoever walked slowly had a knee jump aside, for one picture, each time that leg was
    /// straight.
    @Test(arguments: Person.Who.allCases, [0, 1]) func aKneeBendsTheSameWayHoweverStraightTheLeg(who: Person.Who, side: Int) throws {
        let figure = try figure(who), footing = try #require(Footing(figure)), name = ["L", "R"][side]
        let thigh = try #require(figure.bone(name + " Thigh")), calf = try #require(figure.bone(name + " Calf"))
        let foot = try #require(figure.bone(name + " Foot")), toes = try #require(figure.bone(name + " Toe0"))
        let knees = try (0...16).map { quarter in
            var pose = try #require(figure.clips["idle"]).pose(at: 0)
            pose.turns[calf] = simd_quatf(angle: -Float(quarter) / 4 * .pi / 180, axis: SIMD3(0, 0, 1))
            pose.ankles[side].y += 0.1
            let places = figure.joints(of: footing.settle(pose) { _ in 0 }).places
            #expect(simd_distance(places[foot], pose.ankles[side]) < 0.001)
            let ahead = places[toes] - places[foot], out = places[calf] - (places[thigh] + places[foot]) / 2
            #expect(simd_dot(out, simd_normalize(SIMD3(ahead.x, 0, ahead.z))) > 0.1, "\(out)")
            return places[calf]
        }
        let jump = zip(knees, knees.dropFirst()).map { simd_distance($0, $1) }.max()!
        #expect(jump < 0.003, "\(jump) m")
    }
}
