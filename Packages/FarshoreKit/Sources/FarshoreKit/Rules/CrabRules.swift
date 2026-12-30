import Foundation

/// How near a crab lets somebody come, and how fast it is.
///
/// Somebody who runs is faster than that. All the hunting there is to it is to be there before it is in the water.
enum CrabRules {
    /// Metres from which it is off when somebody comes who goes that fast. Whoever stands still may watch it.
    static func reach(speed: Double) -> Double { 1.5 + 2.1 * min(max(speed / LocomotionRules.walkSpeed, 0), 1) }
    /// Metres. Whoever has got as near as that it threatens.
    static let tooNear = 1.2
    /// And as far as that from somebody it goes by, if there is another way.
    static let aside = 1.5

    /// Metres from something that comes down at which it is off. A tree shakes the ground farther than a spear, and an axe is nothing to it, or a spade.
    static func shock(of racket: DeerRules.Racket) -> Double {
        switch racket {
        case .chopping, .digging: return 0
        case .spear: return 3
        case .tree: return 12
        }
    }

    /// Metres a second: at ease, on its way back from the sea, and into it.
    static let stroll = 0.22, home = 0.4, flight = 0.75
    /// Metres a second that it gets faster every second, and radians that it turns in one. It is small, and has eight legs for that.
    static let haste = 6.0, turning = 5.5

    /// Seconds that it is at something. As long as `feed` takes: see `Tools/farshore-assets/crab/moves.py`.
    static let feeding = 5.0
    /// Seconds that it holds up its claws, and until it does that again.
    static let threat = 2.6, courage = 4.0

    /// Metres of water over it where it digs itself in, and over which nobody can get hold of it any more.
    static let deep = 0.9, outOfReach = 0.4
    /// Seconds until all of it is in the sand.
    static let digging = 0.8
    /// Seconds that it stays there, and metres from its place within which nobody may be for it to come out.
    static let hiding = 25.0...55.0, alone = 12.0

    /// So many pieces of meat from one.
    static let pieces = 1

    /// Metres from the middle of its place that it sits at most, and that it goes at a time.
    static let wide = 3.0, stretch = 0.3...0.9
    /// Metres round it that it needs, as it sits and as it runs.
    static let room = 0.2, body = 0.12
}
