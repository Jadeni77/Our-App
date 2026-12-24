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
        for move in ["idle", "breathe", "look", "walk", "run", "weary", "kneel", "work", "rise"] {
            #expect(figure.clips[move] != nil, "\(who) cannot \(move)")
        }
        #expect(Set(figure.parts.map(\.material)) == ["body", "head", "opacity"])
        #expect((1.6...1.95).contains(figure.height))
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
        /// Where a point is as that bone sees it.
        func within(_ bone: Int, _ point: Int) -> SIMD3<Float> {
            let at = figure.unposed[bone] * SIMD4(all[point], 1)
            return SIMD3(at.x, at.y, at.z)
        }
        var strayed: Float = 0
        for clip in figure.clips.values {
            for i in 0...40 {
                let (turns, places) = figure.joints(of: clip.pose(through: Double(i) / 40))
                for point in under {
                    var now = SIMD3<Float>.zero
                    for k in 0..<4 {
                        let holder = Int(figure.holds[point][k])
                        now += figure.weights[point][k] * (turns[holder].act(within(holder, point)) + places[holder])
                    }
                    strayed = max(strayed, simd_distance(now, turns[bone].act(within(bone, point)) + places[bone]))
                }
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

    /// The whole point: on a slope, each ankle ends up as far above the ground
    /// under it as it was above the studio floor.
    @Test(arguments: Person.Who.allCases, [-0.5, -0.2, 0.2, 0.5] as [Float])
    func eachFootMeetsTheGroundUnderIt(who: Person.Who, slope: Float) throws {
        let figure = try figure(who), footing = try #require(Footing(figure))
        let pose = try #require(figure.clips["walk"]).pose(through: 0.0)
        func ground(_ at: SIMD2<Float>) -> Float { at.y * slope + at.x * 0.1 }
        let before = try ankles(figure, pose), after = try ankles(figure, footing.settle(pose, on: ground))
        for (was, now) in [(before.left, after.left), (before.right, after.right)] {
            #expect(abs((now.y - ground(SIMD2(was.x, was.z))) - was.y) < 0.03, "\(now.y) over \(ground(SIMD2(was.x, was.z)))")
        }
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

    /// Knees bend forward, even from dead straight, where there is nothing in
    /// the leg itself to say which way that is.
    @Test func aStraightLegBendsForwardAtTheKnee() {
        let hip = SIMD3<Float>(0, 0.9, 0), knee = SIMD3<Float>(0, 0.48, 0), ankle = SIMD3<Float>(0, 0.08, 0)
        let goal = SIMD3<Float>(0, 0.25, 0)
        let (thigh, calf) = Footing.bend(hip: hip, knee: knee, ankle: ankle, to: goal)
        let bent = hip + thigh.act(knee - hip)
        #expect(bent.z > 0.05)
        #expect(simd_distance(bent + calf.act(ankle - knee), goal) < 0.01)
    }
}
