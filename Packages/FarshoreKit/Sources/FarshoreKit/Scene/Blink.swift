import Foundation

/// What they take the meat of: that deer (`Deer.id`), or the hare in that trap.
enum Kill: Equatable { case deer(Int), hare(inTrap: UUID) }

/// A moment that nobody sees: it gets dark before their eyes, and when there is something to be seen again it is done.
///
/// **What it takes to get the meat off a deer is not shown.** They get down to it, and then it is on their back and the deer is not there any more. The same goes for a hare that is
/// in a trap.
struct Blink {
    let kill: Kill
    /// How dark it is, 0 to 1. At 1 there is nothing to be seen at all.
    private(set) var dark = 0.0
    private(set) var isOver = false

    private enum Phase { case closes, stays, opens }
    private var phase = Phase.closes, since = 0.0
    /// Seconds until it is dark, that it stays so, and until it is light again.
    private static let closing = 0.35, still = 0.45, opening = 0.70

    init(_ kill: Kill) { self.kill = kill }

    /// - Returns: whether it is dark from this picture on. That is when it is done.
    mutating func step(_ dt: Double) -> Bool {
        since += dt
        switch phase {
        case .closes:
            dark = min(dark + dt / Self.closing, 1)
            guard dark == 1 else { return false }
            (phase, since) = (.stays, 0)
            return true
        case .stays:
            if since > Self.still { phase = .opens }
        case .opens:
            dark = max(dark - dt / Self.opening, 0)
            isOver = dark == 0
        }
        return false
    }

    /// They have thought better of it. Once it is dark that is too late.
    mutating func leave() {
        if phase == .closes { phase = .opens }
    }
}
