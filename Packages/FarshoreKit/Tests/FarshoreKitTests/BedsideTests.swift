import Foundation
import simd
import Testing
@testable import FarshoreKit

/// From where somebody is seen who sleeps in a shelter.
struct BedsideTests {
    private func shelter(_ yaw: Double = 0.6) -> Shelter { Shelter(id: UUID(), place: .init(x: 32, z: 32, yaw: yaw), logs: []) }
    /// From where that is, in the shelter's own space, and in degrees from straight ahead of it: to the left of whoever looks out is more than 0.
    private func eye(_ view: Bedside, _ shelter: Shelter, on terrain: Terrain) -> (at: SIMD2<Double>, turn: Double, high: Double) {
        let shot = view.shot(creep: 0, over: terrain), own = shelter.own(SIMD2(shot.eye.x, shot.eye.z))
        return (own, atan2(own.x, own.y) * 180 / .pi, shot.eye.y - terrain.height(atX: shot.eye.x, z: shot.eye.z))
    }

    /// It is open to one side, and it is from there that one sees who is in it. Not from right in front: a roof seen from there is a line.
    @Test(arguments: stride(from: 0, to: 6.2, by: 0.7).map { $0 }) func itIsSeenFromItsOpenSide(yaw: Double) {
        let shelter = shelter(yaw), ground = Ground.flat(), eye = eye(Bedside(of: shelter, on: ground, among: .none), shelter, on: ground)
        #expect((3.2...4.5).contains(simd_length(eye.at)) && (30...60).contains(abs(eye.turn)), "\(eye)")
        #expect((0.6...1.4).contains(eye.high))
    }

    /// **One sees their face.** From one side of it a post is right before that, and so it is from the other side that one looks if nothing speaks against it.
    @MainActor @Test(arguments: Person.Who.allCases, [0.0, 1]) func theirFaceCanBeSeen(who: Person.Who, creep: Double) throws {
        let person = try #require(Person(who, in: .module)), head = try #require(person.figure.bone("Head")), ground = Ground.flat(), shelter = Shelter(id: UUID(), place: .init(x: 0, z: 0, yaw: 0), logs: [])
        person.lieDown()
        person.live(travelled: 0, seconds: 1 / 60, gaze: 0) { _ in 0 }
        let there = person.bones[head].simdWorldPosition, face = IslandEngine.bed + SIMD2(Double(there.x), Double(there.z))
        let shot = Bedside(of: shelter, on: ground, among: .none).shot(creep: creep, over: ground), way = simd_normalize(SIMD2(shot.eye.x, shot.eye.z) - face)
        for post in [-Shelter.apart / 2, Shelter.apart / 2] {
            let to = SIMD2(post, 0) - face, off = abs(to.x * way.y - to.y * way.x)
            #expect(off > 0.17, "their face is at \(face), and the straight line to it \(off) m from the middle of a post")
        }
    }

    /// Whoever gets up walks on past it: that is what is ahead of the camera then, and it is still on the side from where one has looked at them.
    @Test(arguments: [0.0, 1.3, 4.4], [false, true]) func inTheMorningItIsNotInTheirWay(yaw: Double, isOther: Bool) {
        let shelter = shelter(yaw), ground = Ground.flat(), trunks = [32.0, 45, 58].map { turn -> Obstacle in
            let at = shelter.spot(sin(turn * .pi / 180) * 2, cos(turn * .pi / 180) * 2)
            return Obstacle(x: at.x, z: at.y, radius: 0.4)
        }
        let view = Bedside(of: shelter, on: ground, among: isOther ? Obstacles(trunks) : .none)
        func own(_ heading: Double) -> SIMD2<Double> { shelter.own(shelter.spot(0, 0) + SIMD2(sin(heading), cos(heading))) }
        let night = own(view.heading), morning = own(view.morning)
        #expect((night.x > 0) == isOther, "one looks \(night)")
        #expect(abs(morning.y) < 0.01 && morning.x * night.x > 0, "one looks \(morning), after \(night)")
        #expect(abs(view.morning) <= .pi && abs(view.heading) <= .pi)
    }

    /// Whoever is in it is in the middle of the picture, from their head to their feet, and so is all of the shelter.
    @Test(arguments: [0.0, 1]) func allOfItIsInThePicture(creep: Double) {
        let shelter = shelter(), ground = Ground.flat(), shot = Bedside(of: shelter, on: ground, among: .none).shot(creep: creep, over: ground)
        let ahead = simd_normalize(shot.aim - shot.eye), right = simd_normalize(simd_cross(ahead, SIMD3(0, 1, 0))), up = simd_cross(right, ahead), half = tan(shot.fov / 2 * .pi / 180)
        // How far from the middle, as a part of half the picture's height. An iPad's is the narrowest: a third wider than it is high.
        for (x, high, z) in [(-0.95, 0.0, 0.3), (0.95, 0, 0.3), (-0.6, 1.15, 0), (0.6, 1.15, 0), (-0.98, 0, -1.25), (0.98, 0, -1.25)] {
            let spot = shelter.spot(x, z), at = SIMD3(spot.x, ground.height(atX: spot.x, z: spot.y) + high, spot.y) - shot.eye, deep = simd_dot(at, ahead)
            let across = simd_dot(at, right) / deep / half, above = simd_dot(at, up) / deep / half
            #expect(abs(across) < 1.2 && abs(above) < 0.9, "\(x), \(high), \(z) is at \(across), \(above)")
        }
    }

    /// **Nothing stands in between.** With a trunk on one side it is seen from the other, and with a fire in front of it from where that is not in the way.
    @Test(arguments: [-1.0, 1]) func nothingStandsInBetween(side: Double) {
        let shelter = shelter(), ground = Ground.flat()
        func obstacle(_ turn: Double, _ away: Double, _ radius: Double) -> Obstacle {
            let at = shelter.spot(sin(turn * .pi / 180) * away, cos(turn * .pi / 180) * away)
            return Obstacle(x: at.x, z: at.y, radius: radius)
        }
        /// How near the straight lines come to it that lead from there to their head, to their middle and to their feet.
        func near(_ thing: Obstacle, _ view: Bedside) -> Double {
            let shot = view.shot(creep: 0, over: ground), eye = SIMD2(shot.eye.x, shot.eye.z)
            return [-0.75, 0, 0.75].map { end -> Double in
                let way = shelter.spot(end, 0.2) - eye, off = SIMD2(thing.x, thing.z) - eye, part = min(max(simd_dot(off, way) / simd_length_squared(way), 0), 1)
                return simd_length(off - way * part) - thing.radius
            }.min()!
        }
        let trunk = obstacle(45 * side, 2.5, 0.25)
        let seen = Bedside(of: shelter, on: ground, among: Obstacles([trunk]))
        #expect(near(trunk, seen) > 0.1)
        // A fire right in front, and a trunk to one side.
        let fire = obstacle(0, 1.75, FireKit.radius), both = Bedside(of: shelter, on: ground, among: Obstacles([trunk, fire]))
        #expect(near(trunk, both) > 0.1 && near(fire, both) > 0.1, "\(near(trunk, both)), \(near(fire, both))")
    }

    /// What grows there hides them as well, though nobody would run into it.
    @Test func noBushStandsInBetween() {
        let shelter = shelter(), ground = Ground.flat(), without = eye(Bedside(of: shelter, on: ground, among: .none), shelter, on: ground).at, at = shelter.spot(without.x * 0.7, without.y * 0.7)
        let bush = IslandThing(kind: .bush, x: at.x, z: at.y, turn: 0, scale: 1, variant: 0), eye = eye(Bedside(of: shelter, on: ground, among: .none, plants: [bush]), shelter, on: ground).at
        let way = SIMD2(0, 0.45) - eye, off = shelter.own(at) - eye, part = min(max(simd_dot(off, way) / simd_length_squared(way), 0), 1)
        #expect(simd_length(off - way * part) > bush.spread, "it is seen from \(eye)")
    }

    /// The land behind it hides the stars. So where a wall of it rises on that side it is seen from the other one.
    @Test(arguments: [-1.0, 1]) func itIsSeenAgainstTheSky(side: Double) {
        // It rises to one side, a good way off.
        let ground = Ground.drawn { x, _ in
            let far = (x - 32) * side - 10
            return 40 + max(far, 0) * 2.5
        }, shelter = shelter(0)
        let view = Bedside(of: shelter, on: ground, among: .none)
        #expect(sin(view.heading) * side < 0, "looks to \(view.heading)")
    }

    /// But for a little rise nobody gives up their face: from there a post would be right before it.
    @Test func aLittleHillIsWorthLessThanTheirFace() {
        let ground = Ground.drawn { x, _ in 40 + max(22 - x, 0) * 0.15 }, shelter = shelter(0), usual = eye(Bedside(of: shelter, on: Ground.flat(), among: .none), shelter, on: Ground.flat())
        let seen = eye(Bedside(of: shelter, on: ground, among: .none), shelter, on: ground)
        #expect(seen.turn == usual.turn && seen.turn > 0, "\(seen.turn), and on flat ground \(usual.turn)")
    }

    /// Whatever the land is like, it is seen from above the ground. In a hollow there is no side from where that comes by itself.
    @Test func itIsNeverSeenFromInTheGround() {
        let slopes: [SIMD2<Double>] = [SIMD2(0.25, 0), SIMD2(-0.25, 0), SIMD2(0, 0.25), SIMD2(0, -0.25), SIMD2(0.18, 0.18)]
        var grounds = slopes.map { slope in Ground.drawn { x, z in 60 + slope.x * x + slope.y * z } }
        grounds.append(Ground.drawn { x, z in 40 + 0.35 * hypot(x - 32, z - 32) })
        for (n, ground) in grounds.enumerated() {
            for yaw in stride(from: 0.0, to: 6.2, by: 0.8) {
                let shelter = shelter(yaw), seen = eye(Bedside(of: shelter, on: ground, among: .none), shelter, on: ground)
                #expect(seen.high > 0.3, "\(seen.high) m, \(yaw) on ground \(n)")
            }
        }
    }

    /// It comes nearer while they sleep, by less than half a metre, and looks at the same spot.
    @Test func itComesALittleNearer() {
        let shelter = shelter(), ground = Ground.flat(), view = Bedside(of: shelter, on: ground, among: .none), first = view.shot(creep: 0, over: ground), last = view.shot(creep: 1, over: ground)
        let nearer = simd_distance(first.eye, first.aim) - simd_distance(last.eye, last.aim)
        #expect((0.2...0.5).contains(nearer) && first.aim == last.aim && first.fov == last.fov)
    }
}
