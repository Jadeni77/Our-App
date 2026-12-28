import Foundation
import simd

/// A night that somebody sleeps through in their shelter, from when they are down on one knee in front of it until they are up again.
///
/// **Nobody sees them get into it or out of it.** It gets dark before their eyes first, as it does for whoever falls asleep, and
/// when there is something to be seen again they lie there, or are about to get up. In between the island goes on much faster than it
/// does for anybody who is awake: see `SleepRules.haste`.
struct Night {
    let shelter: Shelter
    /// From where somebody asleep in it is seen.
    let view: Bedside
    /// Where they knelt down in front of it. There was room for them.
    let knelt: SIMD2<Double>
    /// The day on which they lay down. When the next one begins they wake up.
    let day: Int
    /// What has woken them, if it was something that they need.
    private(set) var wokenBy: Need?
    /// How dark it is before their eyes, 0 to 1. At 1 there is nothing to be seen at all.
    private(set) var dark = 0.0

    private enum Phase { case nods, sleeps, wakes, rises }
    private var phase = Phase.nods, since = 0.0

    init(in shelter: Shelter, seen view: Bedside, from knelt: SIMD2<Double>, day: Int) { (self.shelter, self.view, self.knelt, self.day) = (shelter, view, knelt, day) }

    /// What is different from this picture on. It is dark in it.
    enum Change { case lies, stands }
    /// Whether they are up, and see the day.
    private(set) var isOver = false

    /// Seconds until their eyes begin to shut, and until they are; how long it stays dark, and until they are open again.
    private static let down = 0.45, closing = 0.6, still = 0.25, opening = 1.1
    /// Nobody can be woken before they have had a look at it.
    private static let least = 1.2

    var isAsleep: Bool { phase == .sleeps || phase == .wakes }
    /// Whether somebody who wants to get up can.
    var isSound: Bool { phase == .sleeps && since > Self.least }
    /// How many seconds of the island go by in one, with so many of its seconds left until morning.
    func haste(left: Double) -> Double { phase == .sleeps ? SleepRules.haste(after: since - Self.still, left: left) : 1 }

    mutating func step(_ dt: Double) -> Change? {
        since += dt
        switch phase {
        case .nods, .wakes:
            if phase == .wakes || since > Self.down { dark = min(dark + dt / Self.closing, 1) }
            guard dark == 1 else { return nil }
            defer { (phase, since) = (phase == .nods ? .sleeps : .rises, 0) }
            return phase == .nods ? .lies : .stands
        case .sleeps, .rises:
            if since > Self.still { dark = max(dark - dt / Self.opening, 0) }
            isOver = phase == .rises && dark == 0
            return nil
        }
    }

    /// Enough of that.
    mutating func wake(by need: Need? = nil) {
        guard isSound else { return }
        (phase, since, wokenBy) = (.wakes, 0, need)
    }

    /// They have thought better of it before they were asleep.
    mutating func leave() {
        if phase == .nods { (phase, since) = (.rises, Self.still) }
    }

    /// How far the camera has come nearer, so long after they fell asleep, 0 to 1: almost nothing at a time, and not to be noticed as such.
    var creep: Double { isAsleep ? 1 - exp(-since / 14) : 0 }
}
