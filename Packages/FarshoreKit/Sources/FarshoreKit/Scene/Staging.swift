import Foundation
import simd

/// A shot of the camp, described from the fire: how far on, how far to the
/// right, how far up. Written that way round so that it is the same picture
/// whichever way the camp happens to look.
struct Staging: Equatable {
    /// (forward, right, up) of the fire, in metres.
    var eye: SIMD3<Double>
    var aim: SIMD3<Double>
    var fov: Double
    /// How far the camera drifts while nobody is touching anything.
    var drift: Double

    /// Low behind the fire, looking out over the water, with whoever you are
    /// standing in the light of both and room for a name beside them.
    static let title = Staging(eye: SIMD3(-6.4, -1.5, 1.25), aim: SIMD3(12, -0.6, 2.6), fov: 40, drift: 0.32)
    /// The same evening from in front of them, close, with the island behind.
    static let portrait = Staging(eye: SIMD3(2.0, -2.4, 1.1), aim: SIMD3(-1.56, -0.58, 0.89), fov: 32, drift: 0.05)

    func shot(of fire: SIMD3<Double>, looking heading: Double, drifting seconds: Double) -> Shot {
        let ahead = SIMD3(sin(heading), 0, cos(heading)), right = SIMD3(-cos(heading), 0, sin(heading))
        func place(_ at: SIMD3<Double>) -> SIMD3<Double> { fire + ahead * at.x + right * at.y + SIMD3(0, at.z, 0) }
        // Two slow waves that never line up, so it never looks like a loop.
        let sway = SIMD3(sin(seconds * 0.07) * 0.6, sin(seconds * 0.11), sin(seconds * 0.083 + 1) * 0.18) * drift
        return Shot(eye: place(eye + sway), aim: place(aim), fov: fov)
    }

    /// How far down the picture the sea ends, 0 at the top and 1 at the bottom.
    var horizon: Double {
        let ahead = hypot(aim.x - eye.x, aim.y - eye.y), up = atan2(aim.z - eye.z, ahead)
        return 0.5 + tan(up) / tan(fov * .pi / 360) / 2
    }

    #if DEBUG
    /// Tried out from a script, so that a shot can be found without a build for
    /// every guess.
    func restaged(by stage: Stage?) -> Staging {
        guard let stage else { return self }
        var new = self
        new.eye = SIMD3(stage["ef"] ?? eye.x, stage["er"] ?? eye.y, stage["eu"] ?? eye.z)
        new.aim = SIMD3(stage["af"] ?? aim.x, stage["ar"] ?? aim.y, stage["au"] ?? aim.z)
        new.fov = stage["fov"] ?? fov
        return new
    }
    #endif
}

extension Shot {
    /// The same shot with the camera out of the ground, and out of the sea.
    func clear(of terrain: Terrain) -> Shot {
        var shot = self
        shot.eye.y = max(eye.y, FollowCamera.lowest(atX: eye.x, z: eye.z, over: terrain))
        return shot
    }
}

/// Which way to look at somebody's home, and past it.
enum Outlook {
    /// At the landing, the way the bay was drawn to be seen. From any other
    /// fire, over the most open ground there is, and out to sea and into the
    /// sunset if it can be had. And at a shelter into its open side, or as
    /// nearly so as there is something to be seen of it.
    ///
    /// - Parameters:
    ///   - obstacles: all that is solid.
    ///   - plants: whatever has leaves.
    static func best(from home: Home, on terrain: Terrain, among obstacles: Obstacles = .none, plants: [IslandThing] = []) -> Double {
        let spot = home.spot, landing = terrain.landing
        guard case .shelter(let shelter) = home else {
            guard hypot(spot.x - landing.x, spot.y - landing.z) > 30 else { return terrain.definition.outlook }
            return best(of: 32) { openness($0, from: spot, on: terrain) } ?? terrain.definition.outlook
        }
        let around = Surroundings(of: shelter, on: terrain, among: obstacles, plants)
        return best(of: 64) { heading in
            let into = cos(heading - shelter.place.yaw - .pi)
            // From the side it is a roof of their own, and from behind a heap of logs.
            return openness(heading, from: spot, on: terrain) + (into < 0 ? 3 : 1) * into - around.hidden(heading)
        } ?? terrain.definition.outlook
    }

    /// Of so many ways, all round.
    private static func best(of many: Int, _ worth: (Double) -> Double) -> Double? {
        var best: (heading: Double, worth: Double)?
        for n in 0..<many {
            let heading: Double = (Double(n) / Double(many) - 0.5) * 2 * Double.pi, worth = worth(heading)
            if worth > best?.worth ?? -.infinity { best = (heading, worth) }
        }
        return best?.heading
    }

    /// How far one can see that way, and how much of that is the sea.
    private static func openness(_ heading: Double, from spot: SIMD2<Double>, on terrain: Terrain) -> Double {
        let sea = terrain.definition.seaLevel, eye = terrain.height(atX: spot.x, z: spot.y) + 1.6
        var steepest = 0.0, water = 0.0
        for away in stride(from: 5.0, through: 150, by: 5) {
            let height = terrain.height(atX: spot.x + sin(heading) * away, z: spot.y + cos(heading) * away)
            steepest = max(steepest, (height - eye) / away)
            // Only water that can be seen over what is in front of it.
            if height < sea, (sea - eye) / away >= steepest - 0.02 { water += 1 }
        }
        return water / 30 - steepest * 4 + 0.35 * cos(heading - terrain.definition.outlook)
    }
}

/// What there is round a shelter, for whoever looks at it the way the title does.
private struct Surroundings {
    private let shelter: Shelter, terrain: Terrain, obstacles: Obstacles, spot: SIMD2<Double>, foot: Double
    /// All near it that is solid and none of its own logs, and the leaves there, and what nobody looks over, as far off as it hides the sky.
    private let solid: [Round], leaves: [Round], tall: [Obstacle]
    /// Something that hides what is behind it, and from how high over the sea to how high.
    private typealias Round = (spot: SIMD2<Double>, wide: Double, from: Double, to: Double)

    init(of shelter: Shelter, on terrain: Terrain, among obstacles: Obstacles, _ plants: [IslandThing]) {
        (self.shelter, self.terrain, self.obstacles) = (shelter, terrain, obstacles)
        let spot = SIMD2(shelter.place.x, shelter.place.z)
        (self.spot, foot) = (spot, terrain.height(atX: spot.x, z: spot.y))
        func round(_ x: Double, _ z: Double, _ wide: Double, _ from: Double, _ to: Double) -> Round {
            let ground = terrain.height(atX: x, z: z)
            return (SIMD2(x, z), wide, ground + from, ground + to)
        }
        solid = obstacles.higher(than: 0.5, within: 9, of: spot).map { round($0.x, $0.z, $0.radius, 0, $0.top) }.filter { simd_distance(shelter.nearest(to: $0.spot), $0.spot) > 0.2 }
        leaves = plants.filter { simd_distance(SIMD2($0.x, $0.z), spot) < 12 }.compactMap { plant in plant.leaves.map { round(plant.x, plant.z, $0.wide, $0.from, $0.to) } }
        tall = obstacles.higher(than: Staging.title.eye.z, within: 52, of: spot)
    }

    /// How much is in the way of the title, seen that way: what stands before the shelter and whoever stands next to it, or what the camera would be in.
    /// And a forest behind them hides the sky.
    func hidden(_ heading: Double) -> Double {
        let ahead = SIMD2(sin(heading), cos(heading)), right = SIMD2(-ahead.y, ahead.x), staging = Staging.title
        let high = staging.shot(of: SIMD3(spot.x, foot, spot.y), looking: heading, drifting: 0).clear(of: terrain).eye, eye = SIMD2(high.x, high.z)
        /// How far on something is from there, and how far to the side of the middle for each metre of that. They are both to the right of it.
        func seen(_ thing: SIMD2<Double>) -> (far: Double, aside: Double) {
            let way = thing - eye, far = simd_dot(way, ahead)
            return (far, simd_dot(way, right) / max(far, 0.01))
        }
        let both = 0.05...0.52, home = -staging.eye.x + 0.6
        func isBeforeThem(_ far: Double, _ aside: Double, _ wide: Double) -> Bool { far > 0 && far < home && both.overlaps((aside - wide / far)...(aside + wide / far)) }
        let near = solid + leaves
        var much = 0.0
        for thing in tall {
            let (far, aside) = seen(SIMD2(thing.x, thing.z))
            guard far > 0, abs(aside) < 0.8 else { continue }
            much += far > home ? 0.08 * max(1 - far / 45, 0) : isBeforeThem(far, aside, thing.radius) ? 1.5 : 0.4
        }
        // The camera would be in something. A trunk that is a little farther off fades, and there would be half of one in the picture.
        for thing in near where high.y > thing.from - 0.3 && high.y < thing.to + 0.9 && simd_distance(thing.spot, eye) < thing.wide + 0.6 { much += 3 }
        for thing in solid where high.y < thing.to + 0.9 {
            let off = simd_distance(thing.spot, eye) - thing.wide
            if off > 0.6, off < 1.8, simd_dot(thing.spot - eye, ahead) > 0 { much += 0.8 }
        }
        // Whoever stands there from head to foot, and the posts and the end of the roof: that can be behind them as well.
        let stand = LocomotionRules.spot(beside: spot, looking: heading), there = terrain.height(atX: stand.x, z: stand.y), them = Round(stand, 0.3, there, there + 1.75)
        for up in [0.25, 0.9, 1.6] where isHidden(SIMD3(stand.x, there + up, stand.y), from: high, by: near) { much += 1 }
        for part in Self.parts {
            let at = shelter.spot(part.x, part.z)
            if isHidden(SIMD3(at.x, foot + part.y, at.y), from: high, by: near + [them]) { much += 1 }
        }
        // Without room for them there they are somewhere else, and that may be right in front of it.
        if !LocomotionRules.hasRoom(at: stand, beside: spot, on: terrain, among: obstacles) { much += 2 }
        // Whoever stands farther down than the shelter does is only half in the picture, and from farther up the camera looks over both.
        return much + 2 * max(foot - there - 0.25, 0) + 1.5 * max(terrain.surface(atX: eye.x, z: eye.y) - foot - 0.9, 0)
    }
    private static let parts: [SIMD3<Double>] = [SIMD3(0.6, 0.3, 0), SIMD3(0.6, 1, 0), SIMD3(-0.6, 0.3, 0), SIMD3(-0.6, 1, 0), SIMD3(0.8, 0.3, -1), SIMD3(-0.8, 0.3, -1)]

    /// Whether the ground is in between, or one of those.
    private func isHidden(_ point: SIMD3<Double>, from eye: SIMD3<Double>, by things: [Round]) -> Bool {
        let way = point - eye, across = SIMD2(way.x, way.z), long = simd_length_squared(across)
        for part in stride(from: 0.1, to: 1, by: 0.1) {
            let at = eye + way * part
            if terrain.height(atX: at.x, z: at.z) > at.y { return true }
        }
        return things.contains { thing in
            // Leaves that reach in front of it count as well, where what they grow on stands beside it.
            let part = min(simd_dot(thing.spot - SIMD2(eye.x, eye.z), across) / long, 1)
            guard part > 0 else { return false }
            let at = eye + way * part
            return simd_distance(SIMD2(at.x, at.z), thing.spot) < thing.wide && at.y > thing.from && at.y < thing.to
        }
    }
}
