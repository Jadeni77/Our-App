import Foundation

/// Sleeping in a shelter that is done: when somebody can, how the night goes by for them, and what wakes them.
///
/// **It is not a need.** Nothing gets worse for whoever never sleeps. What there is to be had by it is the night itself: it is
/// over in a few seconds, and only half as cold. What it costs is what a night costs, and whether that is too much was decided
/// in the evening, by what was put on the fire.
enum SleepRules {
    /// Why somebody who lies down now would only lie awake.
    enum Awake: String, CaseIterable, Sendable { case early, cold, thirsty, hungry }

    /// From when on they can: from the moment on at which the game says that the sun is about to set.
    static let earliest = Moment.lowSunHour
    /// How much of the cold of a night gets to them in there.
    static let cold = 0.5
    /// With less than that of something they wake up. It is less than it takes to fall asleep, or they would be awake again at once, and
    /// still enough to get up and do something about it.
    static let enough = 0.15

    /// What keeps them awake, or `nil` if they fall asleep. Of several things that they lack it is the one that they have the least of.
    /// Whoever is too cold, and next to a fire that burns, is warm before they are asleep.
    static func awake(hour: Double, needs: SurvivalState, isByAFire: Bool) -> Awake? {
        guard hour >= earliest else { return .early }
        let lacking = Need.allCases.filter { needs.value(of: $0) < SurvivalRules.criticalThreshold && !($0 == .warmth && isByAFire) }
        switch lacking.min(by: { needs.value(of: $0) < needs.value(of: $1) }) {
        case .warmth: return .cold
        case .water: return .thirsty
        case .food: return .hungry
        case nil: return nil
        }
    }

    /// What wakes them, if anything does. Next to a fire that burns they are getting warmer, however cold they are still.
    static func wakes(_ needs: SurvivalState, isByAFire: Bool) -> Need? {
        Need.allCases.filter { needs.value(of: $0) < enough && !($0 == .warmth && isByAFire) }.min { needs.value(of: $0) < needs.value(of: $1) }
    }

    /// How many seconds of the island go by in one, so long after they have fallen asleep, and with so many of its seconds left until it
    /// gets light. It begins slowly, or it would be a cut, and it ends slowly: the first light is worth a look.
    static func haste(after seconds: Double, left: Double = .infinity) -> Double {
        let t = min(max(seconds / 1.4, 0), 1)
        return min(1 + (most - 1) * t * t * (3 - 2 * t), least + max(left, 0) / 1.5)
    }
    private static let most = 48.0, least = 8.0
}
