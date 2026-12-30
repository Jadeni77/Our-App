import Foundation

/// What a deer notices, how much it minds, and how fast it is.
///
/// There is no button for being quiet, and nothing that says how well it is going. Both can be seen: how fast somebody
/// goes is up to their thumb, and whether a deer has noticed is up to its head.
enum DeerRules {
    /// Metres. How far off a deer notices somebody who goes that fast.
    ///
    /// - Parameter side: which way they are from where it is going or eats, in radians. Right behind it, it does not see so much of them.
    static func reach(speed: Double, doing: Deer.Doing, side: Double, isDark: Bool, nerves: Double) -> Double {
        let share = min(max(speed / LocomotionRules.walkSpeed, 0), 1), known = 5 + 35 * pow(share, 1.3)
        let attention: Double
        switch doing {
        case .grazes: attention = abs(side) > 2.4 ? 0.5 : 0.7
        case .walks: attention = abs(side) > 2.4 ? 0.65 : 0.85
        case .minds, .flees: attention = 1
        case .looks: attention = 1.15
        case .falls: return 0
        }
        return known * attention * (isDark ? 0.8 : 1) * (1 + 0.35 * nerves)
    }

    /// What has become of its fear after that long, with somebody that far away whom it would notice from `reach`.
    static func fear(_ fear: Double, reach: Double, away: Double, seconds: Double) -> Double {
        let near = reach / max(away, 0.5)
        let change = near > 1 ? 0.25 + 1.3 * (near - 1) : -0.16 * (1 - near)
        return min(max(fear + change * seconds, 0), 1)
    }

    /// With that much of it it looks up, and with that little it goes back to what it was at.
    static let looking = 0.25, easy = 0.10
    /// Seconds that it looks for at least.
    static let look = 2.2
    /// Metres. Nearer than that nobody gets who is on their feet.
    static let tooNear = 4.0

    // MARK: - One that has been hit

    /// Seconds until all of it is on the ground.
    static let falling = 1.7
    /// And from when somebody has taken it until there is another one in its place: three days for whoever is there all the time.
    static let away: TimeInterval = 3 * SessionClock.dayLength

    /// Which of those that somebody has taken there are not at that moment.
    static func missing(_ taken: [Int: Date], at now: Date) -> Set<Int> {
        Set(taken.filter { (0..<away).contains(now.timeIntervalSince($0.value)) }.keys)
    }

    // MARK: - How fast

    static let walk = 1.08, trot = 3.4, canter = 4.8, flight = 8.3

    /// How fast it runs from something that far away. Out of sight it does not run any more.
    static func running(from away: Double) -> Double {
        switch away {
        case ..<42: return flight
        case ..<58: return canter
        case ..<72: return trot
        default: return 0
        }
    }

    /// Metres a second that it gets faster every second, and slower: at ease, and running for its life.
    static let ease = (faster: 1.6, slower: 2.2), haste = (faster: 9.0, slower: 5.0)
    /// And falling.
    static let sliding = 9.0

    /// Radians a second that it can turn at that speed. It wheels round on the spot, and at a gallop it takes some metres.
    static func turning(_ speed: Double) -> Double { 5.0 / (1 + speed * 0.32) }
    /// At ease nobody turns that quickly.
    static let strolling = 1.7

    /// What there is to be heard, how far, and how much of a fright it is.
    enum Racket: Sendable {
        /// An axe going into a tree, a tree coming down, and a spear that hits something close by. And a spade going into the ground.
        case chopping, tree, spear, digging
        var reach: Double {
            switch self {
            case .chopping: return 60
            case .tree: return 45
            case .spear: return 16
            case .digging: return 24
            }
        }
        var fright: Double { self == .chopping || self == .digging ? 0.55 : 1 }
    }
}
