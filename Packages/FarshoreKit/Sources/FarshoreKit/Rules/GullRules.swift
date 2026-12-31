import Foundation

/// How near a gull lets somebody come, and how fast it is.
///
/// Nobody can catch one, or hit one with a spear. They are there to be seen and heard, and for how the whole beach gets up when somebody runs along it.
enum GullRules {
    /// Metres from which it looks up at somebody who goes that fast, and from which it is off. Whoever stands still may stand near them.
    static func reach(speed: Double) -> (looks: Double, flies: Double) {
        let share = min(max(speed / LocomotionRules.walkSpeed, 0), 1)
        return (9 + 11 * share, 4 + 10 * share)
    }

    /// Metres from which it is off when it hears that. They live beside the surf, and it takes more than it does with a deer.
    static func reach(of racket: DeerRules.Racket) -> Double {
        switch racket {
        case .chopping: return 22
        case .tree: return 45
        case .spear: return 16
        case .digging: return 8
        }
    }
    /// And when somebody throws something.
    static let throwing = 25.0

    /// Metres from whatever has frightened them to where they settle again, and from where somebody lives.
    static let far = 40.0, shy = 18.0
    /// Metres from one to the next, as they stand, and as one goes past another one.
    static let apart = 0.9, passing = 0.65

    // MARK: - On its feet

    /// Metres a second: at ease, and out of somebody's way.
    static let walk = 0.48, hurry = 0.75
    /// Seconds that it is at something. As long as `peck` and `call` take: see `Tools/farshore-assets/gull/moves.py`.
    static let pecking = 2.8, calling = 4.4

    // MARK: - Up and down

    /// Seconds until its feet leave the ground, and metres from the ground to the middle of its body when they do.
    static let springing = 0.36, leap = 0.31
    /// Metres from there to its toes as it comes down on them, and seconds until its wings are folded and until it stands.
    static let touch = 0.295, folding = 0.20, settling = 0.56

    // MARK: - On the wing

    /// Metres a second, at ease and in a fright, and for as long as it has to turn round.
    static let cruise = 9.5, flight = 11.0, turning = 4.5
    /// Radians: it leans over no farther than that, and that much in a second.
    static let steepest = 0.7, roll = 2.6
}
