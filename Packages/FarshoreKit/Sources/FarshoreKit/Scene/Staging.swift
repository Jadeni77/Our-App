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
    ///   - plants: whatever is in the way of an eye and of nobody's feet.
    static func best(from home: Home, on terrain: Terrain, among obstacles: Obstacles = .none, plants: [IslandThing] = []) -> Double {
        let spot = home.spot, landing = terrain.landing
        guard case .shelter(let shelter) = home else {
            guard hypot(spot.x - landing.x, spot.y - landing.z) > 30 else { return terrain.definition.outlook }
            return best(of: 32) { openness($0, from: spot, on: terrain) } ?? terrain.definition.outlook
        }
        let tall = obstacles.higher(than: Staging.title.eye.z, within: 52, of: spot), low = plants.filter { simd_distance(SIMD2($0.x, $0.z), spot) < 9 }
        return best(of: 64) { heading in
            let open = openness(heading, from: spot, on: terrain), into = cos(heading - shelter.place.yaw - .pi)
            return open + into - hidden(heading, at: spot, on: terrain, behind: tall, low)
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

    /// How much is in the way of the title, seen that way: what stands before the shelter and whoever stands next to it, or what the camera would be in.
    /// And a forest behind them hides the sky.
    private static func hidden(_ heading: Double, at spot: SIMD2<Double>, on terrain: Terrain, behind tall: [Obstacle], _ low: [IslandThing]) -> Double {
        let staging = Staging.title, ahead = SIMD2(sin(heading), cos(heading)), right = SIMD2(-ahead.y, ahead.x), eye = spot + ahead * staging.eye.x + right * staging.eye.y
        /// How far on something is from there, and how far to the side of the middle for each metre of that. They are both to the right of it.
        func seen(_ x: Double, _ z: Double) -> (far: Double, aside: Double) {
            let way = SIMD2(x, z) - eye, far = simd_dot(way, ahead)
            return (far, simd_dot(way, right) / max(far, 0.01))
        }
        let both = 0.05...0.52, near = -staging.eye.x + 0.6
        func isBeforeThem(_ far: Double, _ aside: Double, _ wide: Double) -> Bool { far > 0 && far < near && both.overlaps((aside - wide / far)...(aside + wide / far)) }
        var much = 0.0
        for thing in tall {
            let (far, aside) = seen(thing.x, thing.z), off = simd_distance(SIMD2(thing.x, thing.z), eye) - thing.radius
            // Whatever is as near to the camera as that fades, and there would be half a trunk in the picture.
            if off < 0.6 { much += 3 } else if off < 1.8, far > 0 { much += 0.8 }
            guard far > 0, abs(aside) < 0.8 else { continue }
            much += far > near ? 0.08 * max(1 - far / 45, 0) : isBeforeThem(far, aside, thing.radius) ? 1.5 : 0.4
        }
        for plant in low {
            let (far, aside) = seen(plant.x, plant.z)
            if isBeforeThem(far, aside, plant.spread) { much += 0.6 }
        }
        // Whoever stands farther down than the shelter does is only half in the picture, and from farther up the camera looks over both.
        let foot = terrain.height(atX: spot.x, z: spot.y), stand = spot - ahead * 1.8 + right * 0.4, there = terrain.height(atX: stand.x, z: stand.y)
        return much + 2 * max(foot - there - 0.25, 0) + 1.5 * max(terrain.surface(atX: eye.x, z: eye.y) - foot - 0.9, 0)
    }
}
