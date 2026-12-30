import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody who goes to bed in a shelter, lies in it, and gets up in front of it.
///
/// How the night goes by meanwhile is in `NightTests`, and all of it together in `IslandSleepTests`.
@MainActor
struct SleepingTests {
    private static let frame = 1.0 / 60

    private func live(_ person: Person, for seconds: Double, _ look: () -> Void = {}) {
        for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
            person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
            look()
        }
    }
    private func at(_ person: Person, _ bone: String) throws -> SIMD3<Float> { person.bones[try #require(person.figure.bone(bone))].simdWorldPosition }

    /// Every so-manieth point of their skin, or those, where they are in the world.
    private func skin(_ person: Person, _ points: [Int]? = nil) -> [SIMD3<Float>] {
        let figure = person.figure, moves = zip(person.bones, figure.unposed).map { $0.simdWorldTransform * $1 }
        var all: [SIMD3<Float>] = []
        for i in points ?? Array(stride(from: 0, to: figure.points.count, by: 9)) {
            let point = SIMD4(figure.points[i], 1)
            var at = SIMD4<Float>.zero
            for k in 0..<4 { at += moves[Int(figure.holds[i][k])] * point * figure.weights[i][k] }
            all.append(simd_make_float3(at))
        }
        return all
    }

    /// How far their eyes are shut.
    private func shut(_ person: Person) -> Double {
        person.node.childNodes.compactMap(\.morpher).map { Double($0.weight(forTargetAt: 0)) }.max() ?? -1
    }

    // MARK: - Asleep

    /// They lie on their right side, curled up, on the ground and not in it, with their face to where they would look on their feet.
    @Test(arguments: Person.Who.allCases) func theyLieOnTheirSide(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        live(person, for: 0.5)
        person.lieDown()
        live(person, for: Self.frame)
        #expect(person.isAsleep)
        let skin = skin(person), low = skin.map(\.y).min()!, high = skin.map(\.y).max()!, long = skin.map(\.x).max()! - skin.map(\.x).min()!
        #expect((-0.06...0.03).contains(low) && high < 0.55 && (1.2...1.75).contains(long), "\(low) to \(high), \(long) long")
        let eyes = self.skin(person, person.figure.other.map(\.point)), eye = eyes.reduce(.zero, +) / Float(eyes.count), head = try at(person, "Head"), hips = try at(person, "Pelvis")
        #expect(head.x < hips.x - 0.4 && eye.z > head.z + 0.05 && abs(eye.y - head.y) < 0.05, "their head is at \(head), and their eyes at \(eye)")
        for knee in ["L Calf", "R Calf"] { #expect(try at(person, knee).z > hips.z + 0.1) }
    }

    /// **They breathe, and do nothing else.** And there is no picture in which the recording begins anew for everybody to see.
    @Test(arguments: Person.Who.allCases) func theyBreathe(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        person.lieDown()
        live(person, for: Self.frame)
        let shoulder = try #require(person.figure.bone("L UpperArm")), before = person.bones.map(\.simdWorldPosition)
        var last = before, jump: Float = 0, rises: [Float] = [], far: Float = 0
        live(person, for: 11) {
            let now = person.bones.map(\.simdWorldPosition)
            jump = max(jump, zip(last, now).map { simd_distance($0, $1) }.max()!)
            far = max(far, zip(before, now).map { simd_distance($0, $1) }.max()!)
            rises.append(now[shoulder].y)
            last = now
        }
        #expect(jump < 0.004, "\(jump) m from one picture to the next")
        #expect(far < 0.06, "\(far) m away from where it was")
        #expect(rises.max()! - rises.min()! > 0.001, "\(rises.max()! - rises.min()!) m: is anybody alive?")
    }

    /// Their eyes are shut as long as they sleep, and open when they are up.
    @Test(arguments: Person.Who.allCases) func theirEyesAreShut(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        person.lieDown()
        var least = 1.0
        live(person, for: 8) { least = min(least, shut(person)) }
        #expect(least == 1, "\(least)")
        person.wakeUp()
        least = 1
        live(person, for: 1) { least = min(least, shut(person)) }
        #expect(least == 0)
    }

    /// **Nobody keeps their eyes open for long, and nobody blinks like a clock.** It is over before anybody has seen more of it than that.
    @Test(arguments: Person.Who.allCases) func theyBlink(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        var shuts: [Double] = [], begins: [Double] = [], times: [Double] = [], time = 0.0
        live(person, for: 60) {
            let now = shut(person)
            if now > 0 { if shuts.last ?? 0 == 0 { begins.append(time); times.append(0) }; times[times.count - 1] += Self.frame }
            shuts.append(now)
            time += Self.frame
        }
        #expect((10...30).contains(begins.count), "\(begins.count) times a minute")
        #expect(times.allSatisfy { $0 < 0.25 } && shuts.max() ?? 0 > 0.9)
        let gaps = zip(begins, begins.dropFirst()).map { $1 - $0 }, least = try #require(gaps.min()), most = try #require(gaps.max())
        #expect(least > 1.2 && most < 7 && most - least > 1.5, "\(gaps)")
        #expect(begins[0] < 0.1, "the first one is where nobody sees it yet")
    }

    // MARK: - Getting down and up

    /// They get down on one knee in front of it and stay there: it is not they who say when it gets dark. Whoever walks off gets up again.
    @Test(arguments: Person.Who.allCases) func onTheirWayToBedTheyStayDown(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        live(person, for: 0.5)
        let standing = try at(person, "Pelvis").y
        person.perform(.bed)
        live(person, for: 1.4)
        let down = try at(person, "Pelvis").y
        #expect(down < standing - 0.35)
        live(person, for: 6)
        #expect(try abs(at(person, "Pelvis").y - down) < 0.05 && person.isBusy)
        person.leave()
        live(person, for: 2)
        #expect(try at(person, "Pelvis").y > standing - 0.05)
    }

    /// **They are down on one knee when it gets light, and then they get up.** At no time is anything of them somewhere else at once.
    /// Not before whoever looks at them has their eyes open.
    @Test(arguments: Person.Who.allCases, [0, 1.5]) func theyGetUp(who: Person.Who, after seconds: Double) throws {
        let person = try #require(Person(who, in: .module))
        live(person, for: 0.5)
        let standing = try at(person, "Pelvis").y
        person.lieDown()
        live(person, for: 3)
        person.wakeUp(after: seconds)
        #expect(!person.isAsleep)
        live(person, for: Self.frame)
        var heights = [try at(person, "Pelvis").y], last = person.bones.map(\.simdWorldPosition), jump: Float = 0
        #expect(heights[0] < standing - 0.35, "\(heights[0])")
        live(person, for: seconds)
        #expect(try abs(at(person, "Pelvis").y - heights[0]) < 0.03 && person.isBusy)
        live(person, for: 3) {
            let now = person.bones.map(\.simdWorldPosition)
            jump = max(jump, zip(last, now).map { simd_distance($0, $1) }.max()!)
            heights.append(now[person.figure.bone("Pelvis")!].y)
            last = now
        }
        #expect(jump < 0.06, "\(jump) m from one picture to the next")
        #expect(heights.last! > standing - 0.03 && !person.isBusy)
        // They are down for a moment, so that whoever opens their eyes sees them there, and up soon after.
        let up = try #require(heights.firstIndex { $0 > standing - 0.05 })
        #expect((0.8...2.6).contains(Double(up) * Self.frame), "\(Double(up) * Self.frame) s")
        // Whoever gets up from there leans forward first, and that is a bit lower.
        var top: Float = 0, deepest: Float = 0
        for height in heights { (top, deepest) = (max(top, height), max(deepest, top - height)) }
        #expect(deepest < 0.06, "they go down again, by \(deepest) m")
    }

    // MARK: - In a shelter

    /// One that is done, out of logs like that, in a meadow.
    private func plot(_ who: Person.Who? = .woman, of sizes: [Double] = Yard.sizes, on terrain: Terrain = Ground.flat(), from: SIMD2<Double> = SIMD2(0, 2.2)) throws -> Plot {
        for built in 7..<13 {
            let plot = try Plot(who, built: built, of: sizes, from: from, next: SIMD2(6, 6), on: terrain)
            if plot.shelters.all.first?.isDone == true { return plot }
        }
        throw Nowhere()
    }

    /// **From anywhere round it they go to the open side of it**, stop in the middle of that and get down, looking into it. There they stay.
    @Test(arguments: [SIMD2(0.0, -2.6), SIMD2(2.6, -0.4), SIMD2(-2.6, -0.8), SIMD2(0.9, 0.9), SIMD2(0, 0.35), SIMD2(-0.4, 4.6)], [true, false])
    func theyGetDownInFrontOfIt(from: SIMD2<Double>, isSeen: Bool) throws {
        let plot = try plot(isSeen ? .woman : nil, from: from)
        plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
        #expect(plot.player.isAtBed == nil)
        plot.go(12) { plot.player.isAtBed != nil }
        #expect(plot.player.isAtBed?.shelter == plot.id, "they are at \(plot.own)")
        #expect(simd_distance(plot.own, SIMD2(0, Shelter.front)) < 0.21 && plot.sight.y < -0.97, "at \(plot.own), looking to \(plot.sight)")
        plot.go(4)
        #expect(plot.player.isAtBed != nil && plot.player.errands.count == 1 && !plot.player.isAsleep)
        #expect(simd_distance(plot.own, SIMD2(0, Shelter.front)) < 0.21)
    }

    /// **Whatever lies in front of it, they go to bed.** Nobody sees how they get in, so whoever cannot get any nearer gets down where they are. It would be a
    /// button that does nothing otherwise.
    @Test(arguments: [(SIMD3(0.56, 1.0, 1.37), SIMD2(1.7, 0.7)), (SIMD3(-0.12, 1.71, 0.49), SIMD2(0, 2.4)), (SIMD3(0.03, 1.0, 1.39), SIMD2(-1.7, 0.7)), (SIMD3(0, 1.25, 0), SIMD2(0.2, 2.2))])
    func whateverLiesThereTheyGoToBed(log: SIMD3<Double>, from: SIMD2<Double>) throws {
        let plot = try plot(), along = SIMD2(cos(log.z), sin(log.z))
        for t in stride(from: -0.8, through: 0.8, by: 0.05) {
            let own = SIMD2(log.x, log.y) + along * t, at = plot.bare.spot(own.x, own.y)
            plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.09, top: 0.3))
        }
        try plot.stand(at: from)
        plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
        plot.go(12) { plot.player.isAtBed != nil }
        let there = plot.own
        try #require(plot.player.isAtBed != nil, "they are at \(there)")
        plot.go(1)
        #expect(there.y > 0.4 && simd_dot(plot.sight, simd_normalize(-there)) > 0.98, "at \(there), looking to \(plot.sight)")
        #expect(plot.player.person?.isBusy == true)
    }

    /// The same for somebody behind it who gets round neither end of it.
    @Test func whoGetsRoundNeitherEndOfItGoesToBedBehindIt() throws {
        let plot = try plot()
        try plot.stand(at: SIMD2(0.2, -2.2))
        for side in [-1.0, 1] { for z in stride(from: -3.4, through: 0, by: 0.3) { let at = plot.bare.spot(1.5 * side, z); plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.25)) } }
        plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
        plot.go(12) { plot.player.isAtBed != nil }
        #expect(plot.player.isAtBed != nil && plot.own.y < -1.2, "they are at \(plot.own)")
    }

    /// The thumb may still be on the stick when they tap that. It is what they have asked for that counts, for a moment: they come to a stop for it, and go to bed.
    /// Whoever goes on pushing walks off.
    @Test func aThumbThatIsStillOnTheStickKeepsNobodyUp() throws {
        // From a little way off, and from right in front of it, where they are down at once.
        for (from, seconds, isInBed) in [(2.2, 0.5, true), (2.2, 2.5, false), (0.6, 2.5, false)] {
            let plot = try plot(from: SIMD2(0, from))
            plot.go(0.3, input: SIMD2(1, 0), heading: plot.place.yaw + .pi)
            plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
            plot.go(seconds, input: SIMD2(1, 0), heading: plot.place.yaw + .pi)
            plot.go(12) { plot.player.isAtBed != nil }
            #expect((plot.player.isAtBed != nil) == isInBed && plot.player.errands.isEmpty != isInBed, "after \(seconds) s with it on the stick, from \(from), they are at \(plot.own)")
        }
    }

    /// Whoever walks off instead is not on their way to bed any more, and the next thing that they are asked for is not kept waiting.
    @Test func whoWalksOffDoesNotGoToBed() throws {
        let plot = try plot()
        plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
        plot.go(12) { plot.player.isAtBed != nil }
        try #require(plot.player.isAtBed != nil)
        plot.go(0.8)
        plot.go(0.5, input: SIMD2(0, 1), heading: plot.place.yaw)
        #expect(plot.player.isAtBed == nil && plot.player.errands.isEmpty)
        plot.go(1.5, input: SIMD2(0, 1), heading: plot.place.yaw)
        #expect(plot.own.y > 2, "\(plot.own)")
    }

    /// Nobody lies down in half a shelter.
    @Test func nobodySleepsInHalfAShelter() throws {
        let plot = try Plot(built: 5)
        plot.woodcutting.sleep(in: plot.id, by: plot.player, among: plot.obstacles)
        #expect(plot.player.errands.isEmpty)
    }

    /// **There is room for them in it.** Nothing of them is in the wood, and nothing in the ground or over it, whatever the land and the logs are like.
    @Test(arguments: Person.Who.allCases, 0..<7) func thereIsRoomForThemInIt(who: Person.Who, ground: Int) throws {
        let grounds = [Ground.flat(), Ground.drawn { x, _ in 40 + 0.15 * x }, Ground.drawn { x, _ in 60 - 0.15 * x }, Ground.drawn { _, z in 40 + 0.15 * z }, Ground.drawn { _, z in 60 - 0.15 * z },
                       Ground.flat(), Ground.flat()]
        let sizes = ground == 5 ? [Yard.sizes.min()!] : ground == 6 ? [Yard.sizes.max()!] : Yard.sizes
        let plot = try plot(who, of: sizes, on: grounds[ground]), bed = plot.bare.spot(IslandEngine.bed.x, IslandEngine.bed.y), terrain = plot.terrain
        plot.player.lie(at: bed, facing: plot.place.yaw, on: terrain)
        plot.go(0.1)
        let person = try #require(plot.player.person), root = person.node.simdWorldTransform.inverse
        var inWood: Float = .infinity, offGround: [Float] = [], where_ = SIMD3<Float>.zero
        for point in skin(person) {
            let off = plot.off(simd_make_float3(root * SIMD4(point, 1)))
            if off < inWood { (inWood, where_) = (off, point) }
            offGround.append(point.y - Float(terrain.surface(atX: Double(point.x), z: Double(point.z))))
        }
        let own = plot.bare.own(SIMD2(Double(where_.x), Double(where_.z)))
        #expect(inWood > 0.015, "\(inWood) m, at \(own), \(where_.y - Float(terrain.height(atX: plot.place.x, z: plot.place.z))) m up")
        #expect(offGround.min()! > -0.08, "\(offGround.min()!) m in the ground")
        #expect(offGround.filter { $0 < 0.05 }.count * 7 > offGround.count, "only \(offGround.filter { $0 < 0.05 }.count) of \(offGround.count) touch it")
    }

    /// In a hollow they lie on all of it, and not as low as the one spot under the middle of them.
    @Test func inAHollowTheyLieOnAllOfIt() throws {
        /// How high they are over the ground, on the average.
        func high(_ ground: Terrain) throws -> Float {
            let plot = try plot(on: ground)
            plot.player.lie(at: plot.bare.spot(IslandEngine.bed.x, IslandEngine.bed.y), facing: plot.place.yaw, on: ground)
            plot.go(0.1)
            let all = skin(try #require(plot.player.person)).map { $0.y - Float(ground.surface(atX: Double($0.x), z: Double($0.z))) }
            return all.reduce(0, +) / Float(all.count)
        }
        let flat = try high(Ground.flat()), hollow = try high(Ground.drawn { x, z in 50 - 0.3 * exp(-((x - 32) * (x - 32) + (z - 32) * (z - 32)) * 2) })
        #expect(abs(hollow - flat) < 0.02, "\(hollow) m over the ground, and \(flat) where it is flat")
    }

    /// Whoever they are changed into lies there as they did, and whoever is put somewhere else stands there.
    @Test func somebodyElseLiesThereToo() throws {
        let plot = try plot(on: Ground.drawn { x, z in 40 + 0.1 * x + 0.05 * z }), bed = plot.bare.spot(IslandEngine.bed.x, IslandEngine.bed.y)
        plot.player.lie(at: bed, facing: plot.place.yaw, on: plot.terrain)
        plot.go(0.1)
        let before = try #require(plot.player.person?.node.simdTransform)
        plot.player.wear(try #require(Person(.man, in: .module)))
        let person = try #require(plot.player.person)
        #expect(person.who == .man && person.isAsleep && plot.player.isAsleep && person.node.simdTransform == before)
        #expect(before.columns.1.y < 0.9999, "or they lie as if it were flat")

        plot.player.place(x: 30, z: 30, facing: 1, on: plot.terrain)
        plot.go(0.1)
        #expect(!plot.player.isAsleep && !person.isAsleep && person.node.simdPosition == .zero && simd_distance(person.node.simdTransform.columns.1, SIMD4(0, 1, 0, 0)) < 1e-5)
    }

    /// Whoever is asleep goes nowhere, however long somebody pushes the stick, and however fast they were on the way there.
    @Test func whoeverIsAsleepStaysThere() throws {
        let plot = try plot()
        // Away from it: there they get up some speed.
        plot.go(1, input: SIMD2(0, 1), heading: plot.player.facing + .pi)
        try #require(plot.player.pace > 1)
        plot.player.lie(at: plot.bare.spot(0, -0.2), facing: plot.place.yaw, on: plot.terrain)
        let before = plot.own
        plot.go(1, input: SIMD2(0, 1), heading: 1)
        #expect(plot.own == before && plot.player.isAsleep && plot.player.velocity == .zero && plot.player.pace == 0)
    }
}
