import Foundation

/// How you are, in words.
///
/// There are no meters on this island, by the owner's ruling, and there is still
/// a fair question behind them: *how thirsty am I?* A person asked that does not
/// answer with a number, so neither does the pause screen.
enum FeelingRules {
    enum Feeling: Int, CaseIterable, Comparable, Sendable {
        /// Running out: the point where the body starts to show it.
        case desperate, low, fair, good

        static func < (a: Feeling, b: Feeling) -> Bool { a.rawValue < b.rawValue }
    }

    static func feeling(_ value: Double) -> Feeling {
        // The bottom one is `SurvivalRules`' own line and not a second number,
        // so that what the words say and what the body shows cannot disagree.
        if value < SurvivalRules.criticalThreshold { return .desperate }
        if value < 0.5 { return .low }
        return value < 0.78 ? .fair : .good
    }

    /// The parts of a day, as somebody without a watch would name them.
    enum Hour: String, CaseIterable, Sendable {
        case dawn, morning, midday, afternoon, evening, dusk, night, small

        init(timeOfDay time: Double) {
            let dusk = SessionClock.duskFraction
            switch time {
            case ..<0.06: self = .dawn
            case ..<(dusk * 0.40): self = .morning
            case ..<(dusk * 0.62): self = .midday
            case ..<(dusk * 0.82): self = .afternoon
            case ..<dusk: self = .evening
            case ..<(dusk + 0.06): self = .dusk
            case ..<0.92: self = .night
            default: self = .small
            }
        }
    }
}

/// The few moments of a day worth a line across the screen.
enum Moment: String, CaseIterable, Sendable {
    /// The first time the game is ever played, and every session after.
    case first, morning
    /// An hour's warning, in the only terms the island has.
    case lowSun
    case nightfall
    /// It is light again and you are still here.
    case survived
    /// It is not, and something they need has woken them.
    case cold, thirst, hunger

    static func woken(by need: Need) -> Moment {
        switch need {
        case .warmth: return .cold
        case .water: return .thirst
        case .food: return .hunger
        }
    }

    /// What has just happened, between one look at the clock and the next.
    ///
    /// `day` counts from the last time the clock started, so coming round from a
    /// blackout — which starts it again, at dawn — is not a night survived.
    static func passed(from before: (day: Int, hour: Double), to after: (day: Int, hour: Double)) -> Moment? {
        if after.day > before.day { return .survived }
        guard after.day == before.day else { return nil }
        func crossed(_ hour: Double) -> Bool { before.hour < hour && after.hour >= hour }
        if crossed(SessionClock.duskFraction) { return .nightfall }
        if crossed(lowSunHour) { return .lowSun }
        return nil
    }

    /// Two minutes or so before dark: long enough to walk home from anywhere.
    static let lowSunHour = SessionClock.duskFraction - 0.11
}
