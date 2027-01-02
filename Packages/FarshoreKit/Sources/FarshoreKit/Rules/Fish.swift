import Foundation
import simd

/// One fish, as it is right now.
struct Fish: Sendable, Equatable, Identifiable {
    enum Doing: Sendable, Equatable {
        /// Round the place where it lives, with the others.
        case swims
        /// Out of the water and back into it, for so many seconds by now. And how fast it comes out.
        case leaps(Double, fast: Double)
        /// Off to where it is deep, and there for so many seconds more.
        case flees(to: SIMD2<Double>), hides(Double)
        /// Aside, because something has come down next to it. For so many seconds more.
        case starts(Double)
        /// To a hook that is there, so far under the surface. It stays in front of it as long as nothing happens.
        case comes(to: SIMD2<Double>, under: Double)
        /// On that hook. Where it is then is up to whoever pulls at it: see `Angling`.
        case isOn
        /// Somebody has it, or it was only passing.
        case isGone
    }

    let id: Int
    var place: SIMD2<Double>
    /// How far its middle is under the level of the sea, in metres. Less than nothing when it jumps.
    var under: Double
    /// Which way it looks, as with everybody, and how far up, in radians.
    var heading: Double, pitch = 0.0
    var speed = 0.0
    /// How far it is bent to its left, as one over metres. How far its tail goes to either side, in metres, and where in that it is, in radians.
    var bend = 0.0, sweep = 0.0, beat = 0.0
    var doing = Doing.swims

    var ahead: SIMD2<Double> { SIMD2(sin(heading), cos(heading)) }

    /// Turns that way, and gets as fast as that, as quickly as a fish can. It swims where it looks.
    mutating func swim(toward way: SIMD2<Double>, at wanted: Double, turning: Double, haste: Double, _ seconds: Double) {
        let off = simd_length(way) > 1e-6 ? remainder(atan2(way.x, way.y) - heading, 2 * .pi) : 0, turn = min(max(off * 4, -turning), turning)
        heading = remainder(heading + min(max(turn * seconds, -abs(off)), abs(off)), 2 * .pi)
        // Across where it wants to go it would only get farther off. And the water stops it sooner than it gets fast.
        let fast = wanted * max(cos(off), 0.15)
        speed += min(max(fast - speed, -max(haste, 2.5) * seconds), haste * seconds)
        place += ahead * (speed * seconds)
        row(turn, seconds)
    }

    /// Its tail goes the faster the faster it swims, and it is bent the way that it turns.
    mutating func row(_ turn: Double, _ seconds: Double) {
        beat = (beat + seconds * 2 * .pi * (0.55 + speed / FishRules.stroke)).truncatingRemainder(dividingBy: 200 * .pi)
        let much = min(speed / 0.6, 1), soon = min(seconds * 9, 1)
        sweep += (0.010 + 0.034 * much - sweep) * soon
        bend += (min(max(turn * 0.55, -1.5), 1.5) - bend) * soon
    }

    /// Up or down, to where it is that far under.
    mutating func sink(to wanted: Double, at fast: Double, _ seconds: Double) {
        let way = min(max(wanted - under, -fast * seconds), fast * seconds)
        under += way
        pitch += (min(max(atan2(-way / max(seconds, 1e-6), max(speed, 0.2)), -0.9), 0.9) - pitch) * min(seconds * 5, 1)
    }
}
