import Foundation
import Testing
@testable import FarshoreKit

/// The pure decisions behind "no meters": how strongly a need shows in the
/// picture, and which need's first-time card is due. Kept apart from whatever
/// draws them so that they can be pinned in a test instead of judged by eye.
struct NeedSignalRulesTests {
    private let threshold = SurvivalRules.criticalThreshold

    @Test func aNeedAtFullStrengthHasNoIntensity() {
        #expect(NeedSignalRules.intensity(1) == 0)
    }

    @Test func aNeedExactlyAtTheThresholdHasNoIntensity() {
        // The brief is explicit: nothing on screen while the player is
        // fine, and "fine" is defined as at-or-above the threshold, not
        // strictly above it.
        #expect(NeedSignalRules.intensity(threshold) == 0)
    }

    @Test func aNeedJustBelowTheThresholdHasBarelyAnyIntensity() {
        let justBelow = NeedSignalRules.intensity(threshold - 0.001)
        #expect(justBelow > 0)
        #expect(justBelow < 0.01)
    }

    @Test func anEmptyNeedIsAtFullIntensity() {
        #expect(NeedSignalRules.intensity(0) == 1)
    }

    /// The midpoint of the critical range, pinned exactly rather than just
    /// "somewhere between 0 and 1" — this is the number every visual
    /// multiplies its opacity by, so its scale has to be right, not merely
    /// its direction.
    @Test func intensityRampsLinearlyThroughTheCriticalRange() {
        let midpoint = NeedSignalRules.intensity(threshold / 2)
        #expect(abs(midpoint - 0.5) < 0.0001)
    }

    @Test func intensityNeverExceedsOne() {
        #expect(NeedSignalRules.intensity(-5) == 1)
    }

    // MARK: - In the picture

    /// The owner's ruling, in its strictest form: while nothing is wrong there is
    /// nothing whatever on the screen about it. Down to the very threshold.
    @Test func thePictureIsPlainUntilSomethingIsWrong() {
        #expect(NeedSignalRules.sight(.rested) == NeedSignalRules.Sight())
        #expect(NeedSignalRules.sight(SurvivalState(warmth: threshold, water: threshold, food: threshold)) == NeedSignalRules.Sight())
    }

    /// Each need has a look of its own. With no meters, two of them looking alike
    /// would be two of them that cannot be told apart.
    @Test func eachNeedLooksLikeItself() {
        let cold = NeedSignalRules.sight(SurvivalState(warmth: 0.12, water: 1, food: 1))
        let thirsty = NeedSignalRules.sight(SurvivalState(warmth: 1, water: 0.12, food: 1))
        let hungry = NeedSignalRules.sight(SurvivalState(warmth: 1, water: 1, food: 0.12))

        #expect(cold.frost > 0 && cold.tint < 0 && cold.saturation < 0.8)
        #expect(cold.glare == 0 && cold.dark == 0)
        #expect(thirsty.glare > 0 && thirsty.tint > 0)
        #expect(thirsty.frost == 0 && thirsty.dark == 0)
        #expect(hungry.dark > 0)
        #expect(hungry.frost == 0 && hungry.glare == 0)
    }

    /// The world swims only when there is next to nothing left, and that is the
    /// same for all three: it is the last warning.
    @Test func thePictureSwimsOnlyAtTheVeryEnd() {
        let faint = NeedSignalRules.faint
        #expect(faint < threshold)
        #expect(NeedSignalRules.sight(SurvivalState(warmth: 1, water: faint, food: 1)).swimming == 0)
        #expect(NeedSignalRules.sight(SurvivalState(warmth: 1, water: 1, food: faint / 2)).swimming > 0.4)
        #expect(NeedSignalRules.sight(SurvivalState(warmth: 0, water: 1, food: 1)).swimming == 1)
    }

    @Test func nothingIsDueWhenEveryNeedIsFine() {
        #expect(NeedSignalRules.needForFirstTimeCard(state: .rested, taught: []) == nil)
    }

    @Test func theOneCriticalNeedIsDue() {
        let state = SurvivalState(warmth: 1, water: threshold - 0.01, food: 1)
        #expect(NeedSignalRules.needForFirstTimeCard(state: state, taught: []) == .water)
    }

    /// A need already taught must not fire its card again, even while it
    /// stays critical.
    @Test func anAlreadyTaughtNeedIsNeverDueAgain() {
        let state = SurvivalState(warmth: 1, water: 0.01, food: 1)
        #expect(NeedSignalRules.needForFirstTimeCard(state: state, taught: [.water]) == nil)
    }

    /// Among several critical, untaught needs, the worst one speaks —
    /// mirrors `SurvivalState.lowest`'s own tie-break reasoning, but over
    /// the untaught subset rather than all three.
    @Test func theWorstUntaughtCriticalNeedIsChosen() {
        let state = SurvivalState(warmth: 0.2, water: 0.05, food: 0.15)
        #expect(NeedSignalRules.needForFirstTimeCard(state: state, taught: []) == .water)
    }

    /// The case `SurvivalState.lowest` alone would get wrong: food is the
    /// numerically lowest need overall, but it is already taught, so water
    /// — critical and untaught — must be the one that fires, not `nil`.
    @Test func anAlreadyTaughtLowestNeedDoesNotMaskAnotherCriticalNeed() {
        let state = SurvivalState(warmth: 1, water: 0.2, food: 0.01)
        #expect(state.lowest == .food)
        #expect(NeedSignalRules.needForFirstTimeCard(state: state, taught: [.food]) == .water)
    }

    @Test func aNeedAboveTheThresholdIsNeverDueEvenIfUntaught() {
        let state = SurvivalState(warmth: 1, water: threshold + 0.01, food: 1)
        #expect(NeedSignalRules.needForFirstTimeCard(state: state, taught: []) == nil)
    }

    // MARK: - In the body

    /// Any one of the three is enough to slow somebody down, and none of them
    /// is until it is actually running out.
    @Test func theBodyShowsItWhenAnyNeedIsRunningOut() {
        #expect(!NeedSignalRules.isFailing(.rested))
        let brink = SurvivalRules.criticalThreshold
        #expect(!NeedSignalRules.isFailing(SurvivalState(warmth: brink, water: brink, food: brink)))
        #expect(NeedSignalRules.isFailing(SurvivalState(warmth: brink - 0.01, water: 1, food: 1)))
        #expect(NeedSignalRules.isFailing(SurvivalState(warmth: 1, water: brink - 0.01, food: 1)))
        #expect(NeedSignalRules.isFailing(SurvivalState(warmth: 1, water: 1, food: brink - 0.01)))
    }
}
