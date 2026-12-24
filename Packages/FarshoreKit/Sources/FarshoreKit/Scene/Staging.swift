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
        shot.eye.y = max(eye.y, terrain.surface(atX: eye.x, z: eye.z) + FollowCamera.clearance)
        return shot
    }
}

/// Which way to look from a camp.
enum Outlook {
    /// At the landing, the way the bay was drawn to be seen. From anywhere else,
    /// over the most open ground there is, and out to sea and into the sunset if
    /// it can be had.
    static func best(from camp: (x: Double, z: Double), on terrain: Terrain) -> Double {
        let landing = terrain.landing, sea = terrain.definition.seaLevel
        guard hypot(camp.x - landing.x, camp.z - landing.z) > 30 else { return terrain.definition.outlook }
        let eye = terrain.height(atX: camp.x, z: camp.z) + 1.6
        func openness(_ heading: Double) -> Double {
            var steepest = 0.0, water = 0.0
            for away in stride(from: 5.0, through: 150, by: 5) {
                let height = terrain.height(atX: camp.x + sin(heading) * away, z: camp.z + cos(heading) * away)
                steepest = max(steepest, (height - eye) / away)
                // Only water that can be seen over what is in front of it.
                if height < sea, (sea - eye) / away >= steepest - 0.02 { water += 1 }
            }
            return water / 30 - steepest * 4 + 0.35 * cos(heading - terrain.definition.outlook)
        }
        return stride(from: -Double.pi, to: .pi, by: .pi / 16).max { openness($0) < openness($1) } ?? terrain.definition.outlook
    }
}
