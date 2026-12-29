import Foundation
import simd

/// A gull, as far as the rules of the island go: where it is, and what it is about.
struct Gull: Identifiable, Equatable, Sendable {
    enum Doing: Equatable, Sendable {
        /// On its feet, and at nothing in particular; on its way to somewhere, a few steps off.
        case stands, walks(SIMD2<Double>)
        /// It pecks at something, it calls, and it looks at whatever it has noticed: for so many seconds so far.
        case pecks(Double), calls(Double), looks(Double)
        /// It crouches and jumps.
        case springs(Double)
        /// It has left the ground so many seconds ago.
        case flies(Double)
        case lands(Descent)
        /// It is back on its feet and folds its wings.
        case folds(Double)
    }

    let id: Int
    /// Which of the flocks it belongs to.
    let flock: Int
    var place: SIMD2<Double>
    /// Metres. While it has its feet on the ground that is how high the ground is, and in the air it is the middle of its body.
    var height: Double
    /// As `LocomotionRules` has them.
    var heading: Double
    var doing: Doing = .stands
    /// Metres a second, over the ground and up.
    var speed = 0.0, climb = 0.0
    /// Radians that it leans over, with its left wing down.
    var bank = 0.0
    /// How hard it beats its wings, 0 to 1.
    var beats = 0.0
    /// Where somebody is whom it has noticed, or where something was that it has heard.
    var minds: SIMD2<Double>?

    /// Whether its feet are off the ground.
    var isAloft: Bool {
        switch doing {
        case .flies, .lands: return true
        default: return false
        }
    }
    /// Whether it is on its feet, and not about to leave or only just there.
    var isStanding: Bool {
        switch doing {
        case .stands, .walks, .pecks, .calls, .looks: return true
        case .springs, .flies, .lands, .folds: return false
        }
    }
}

// MARK: - On the wing

extension Gull {
    /// One moment in the air. It turns by leaning over, like everything that flies, and it takes a moment to lean over and to come up again.
    ///
    /// - Parameters:
    ///   - course: which way it wants to go.
    ///   - level: metres. How high it wants to be.
    ///   - pace: metres a second. How fast.
    ///   - most: metres a second. It gets up no faster than that.
    ///   - isBeating: whether it beats its wings although there is no need to.
    mutating func fly(_ course: Double, to level: Double, at pace: Double, up most: Double, seconds: Double, isBeating: Bool = false) {
        let gravity = 9.81, off = (course - heading).remainder(dividingBy: 2 * .pi)
        lean(to: atan(speed * off * 1.8 / gravity), seconds)
        heading += gravity * tan(bank) / max(speed, 3) * seconds
        speed += min(max(pace - speed, -2.5 * seconds), 6 * seconds)
        let rise = min(max((level - height) * 0.7, -1.9), most)
        climb += min(max(rise - climb, -3.5 * seconds), 5 * seconds)
        height += climb * seconds
        place += SIMD2(sin(heading), cos(heading)) * speed * seconds
        // It works to get up and to get faster.
        let isWorking = isBeating || rise > 0.3 || pace - speed > 0.4
        beats += ((isWorking ? 1 : 0) - beats) * (1 - exp(-seconds * 5))
    }

    private mutating func lean(to wanted: Double, _ seconds: Double) {
        let wanted = min(max(wanted, -GullRules.steepest), GullRules.steepest), most = GullRules.roll * seconds
        bank += min(max(wanted - bank, -most), most)
    }

    /// The way down: a curve from where it is, the way that it flies, to where it is going to stand.
    struct Descent: Equatable, Sendable {
        let from: SIMD3<Double>, to: SIMD3<Double>
        /// How the curve sets out, and how it arrives: both as long as the way is, and the end of it nearly level.
        private let out: SIMD3<Double>, into: SIMD3<Double>
        private let pace: Double
        /// How far along it is, 0 to 1.
        private var share = 0.0

        init(of gull: Gull, to spot: SIMD3<Double>) {
            from = SIMD3(gull.place.x, gull.height, gull.place.y)
            to = spot
            pace = max(gull.speed, 3)
            let far = simd_distance(from, spot), level = simd_normalize(SIMD3(spot.x - from.x, 0, spot.z - from.z))
            out = SIMD3(sin(gull.heading), gull.climb / pace, cos(gull.heading)) * far
            into = (level + SIMD3(0, -0.10, 0)) * far
        }

        private func point(at t: Double) -> SIMD3<Double> {
            let u = 1 - t, a = u * u * (1 + 2 * t), b = u * u * t, c = t * t * (3 - 2 * t), d = -t * t * u
            return from * a + out * b + to * c + into * d
        }
        var point: SIMD3<Double> { point(at: share) }
        /// Which way it goes there, and as long as the share of a second times it is.
        var way: SIMD3<Double> {
            let t = share, u = 1 - t
            return (to - from) * (6 * t * u) + out * (u * (1 - 3 * t)) + into * (t * (3 * t - 2))
        }
        /// Metres that are left of it.
        var left: Double {
            guard share < 1 else { return 0 }
            let many = 8, points = (0...many).map { point(at: share + (1 - share) * Double($0) / Double(many)) }
            return zip(points, points.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        }

        /// - Returns: metres a second. It slows down for as long as it takes to come down at a walk.
        mutating func go(_ seconds: Double) -> Double {
            let end = 0.9, slower = 2.6, speed = min(pace, (end * end + 2 * slower * left).squareRoot())
            share = min(share + speed * seconds / max(simd_length(way), 0.05), 1)
            return speed
        }
    }

    /// One moment on the way down.
    mutating func land(_ descent: Descent, seconds: Double) {
        var descent = descent
        let was = heading, along = descent.go(seconds), at = descent.point, way = simd_normalize(descent.way)
        (place, height) = (SIMD2(at.x, at.z), at.y)
        heading += (atan2(way.x, way.z) - was).remainder(dividingBy: 2 * .pi)
        (speed, climb) = (along * simd_length(SIMD2(way.x, way.z)), along * way.y)
        lean(to: atan(speed * (heading - was) / max(seconds, 1e-6) / 9.81), seconds)
        beats += -beats * (1 - exp(-seconds * 5))
        doing = .lands(descent)
    }
}
