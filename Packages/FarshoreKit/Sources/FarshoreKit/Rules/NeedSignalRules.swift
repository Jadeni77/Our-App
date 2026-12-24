import Foundation

/// How loudly each need is allowed to speak through the screen.
///
/// The owner rejected meters, rings and numbers, repeatedly (task 6 brief) —
/// the needs speak through the picture itself instead. What makes that testable
/// at all is keeping "how strong is this effect right now" and "which need's
/// first lesson is due" as pure functions here.
///
/// No SwiftUI, no wall clock — same discipline as every other file in
/// `Rules/`.
public enum NeedSignalRules {
    /// Zero until `value` drops below `SurvivalRules.criticalThreshold`,
    /// then ramps linearly to 1 as the need reaches empty. Every effect in
    /// `sight` starts from this one number: one function, and not three
    /// hand-tuned copies of the same arithmetic.
    public static func intensity(_ value: Double) -> Double {
        let threshold = SurvivalRules.criticalThreshold
        guard threshold > 0, value < threshold else { return 0 }
        guard value > 0 else { return 1 }
        return (threshold - value) / threshold
    }

    /// Whether something the body needs is running out — any of the three. It
    /// is what makes the player's own walk grow heavy, which can be seen with
    /// the screen's edges covered by two thumbs.
    public static func isFailing(_ state: SurvivalState) -> Bool {
        intensity(state.value(of: state.lowest)) > 0
    }

    /// What running out does to the way everything looks.
    ///
    /// Each need has a look of its own, so that two at once can still be told
    /// apart: colour drains out of the cold and ice grows over it, thirst glares
    /// and yellows, and hunger closes in from the sides.
    public struct Sight: Equatable, Sendable {
        /// Times the usual.
        public var saturation = 1.0
        /// Stops, added.
        public var glare = 0.0
        /// Which way the light has turned: toward blue below nothing, toward
        /// yellow above it, -1 to 1.
        public var tint = 0.0
        /// How far the dark has come in from the sides, 0 to 1.
        public var dark = 0.0
        /// How far the ice has, 0 to 1.
        public var frost = 0.0
        /// How unsteady it all is, 0 to 1: only when very little is left.
        public var swimming = 0.0
    }

    public static func sight(_ state: SurvivalState) -> Sight {
        let cold = intensity(state.warmth), thirst = intensity(state.water), hunger = intensity(state.food)
        return Sight(saturation: (1 - 0.68 * cold) * (1 - 0.35 * hunger), glare: 0.42 * thirst, tint: 0.5 * thirst - cold,
                     dark: hunger, frost: cold, swimming: max(1 - state.value(of: state.lowest) / faint, 0))
    }

    /// Of any need: this little left, and you are about to go out. It is felt in
    /// the hand as well as seen.
    public static let faint = 0.10

    /// Which need, if any, should block the screen with a first-time card
    /// right now.
    ///
    /// `taught` is the set of needs the player has already dismissed a card
    /// for — never merely shown one (Moonshot M38: a lesson never on screen
    /// was not taught, and neither was one shown and not put away: see
    /// `Game.putCardAway`).
    ///
    /// Filters to needs that are both **critical** and **untaught**, then
    /// picks the worst of those — deliberately not `SurvivalState.lowest`
    /// directly, which answers a different question ("which need is worst
    /// overall") and can keep pointing at a need that is already taught
    /// (say food, sitting at 0.05) forever, masking a second need (water)
    /// crossing critical later while food is still numerically lower.
    /// Filtering to untaught-and-critical first is what lets every need
    /// still get its own card.
    public static func needForFirstTimeCard(state: SurvivalState, taught: Set<Need>) -> Need? {
        Need.allCases
            .filter { !taught.contains($0) && state.value(of: $0) < SurvivalRules.criticalThreshold }
            .min { state.value(of: $0) < state.value(of: $1) }
    }
}
