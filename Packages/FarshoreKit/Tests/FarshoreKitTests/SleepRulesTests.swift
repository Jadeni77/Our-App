import Foundation
import Testing
@testable import FarshoreKit

/// When somebody can sleep, how the night goes by for them, and what wakes them.
struct SleepRulesTests {
    private func needs(warmth: Double = 1, water: Double = 1, food: Double = 1) -> SurvivalState { SurvivalState(warmth: warmth, water: water, food: food) }
    private let evening = SessionClock.duskFraction
    private let little = SurvivalRules.criticalThreshold - 0.01

    /// They can from the moment on at which the game tells them that the sun is about to set, and until it is light.
    @Test func nobodyIsTiredBeforeTheSunIsLow() {
        for hour in [0, 0.3, 0.6, Moment.lowSunHour - 0.001] { #expect(SleepRules.awake(hour: hour, needs: .rested, isByAFire: false) == .early, "at \(hour)") }
        for hour in [Moment.lowSunHour, evening, 0.85, 0.999] { #expect(SleepRules.awake(hour: hour, needs: .rested, isByAFire: false) == nil, "at \(hour)") }
        #expect(SleepRules.awake(hour: 0.3, needs: needs(water: little), isByAFire: false) == .early, "and that comes first")
    }

    /// Of several things that they lack the worst one is what keeps them awake.
    @Test func whoeverLacksSomethingLiesAwake() {
        func awake(_ needs: SurvivalState) -> SleepRules.Awake? { SleepRules.awake(hour: evening, needs: needs, isByAFire: false) }
        #expect(awake(needs(warmth: little)) == .cold)
        #expect(awake(needs(water: little)) == .thirsty)
        #expect(awake(needs(food: little)) == .hungry)
        #expect(awake(needs(warmth: little, water: 0.1, food: 0.2)) == .thirsty)
        // As much as the body begins to show, and not more: what the words say and what it shows cannot disagree.
        let enough = SurvivalRules.criticalThreshold
        #expect(awake(needs(warmth: enough, water: enough, food: enough)) == nil)
    }

    /// Next to one that burns they are warm before they are asleep. It is no help against anything else.
    @Test func byAFireNobodyIsTooCold() {
        #expect(SleepRules.awake(hour: evening, needs: needs(warmth: 0.01), isByAFire: true) == nil)
        #expect(SleepRules.awake(hour: evening, needs: needs(warmth: 0.01, food: 0.2), isByAFire: true) == .hungry)
    }

    /// Something that runs out wakes them while there is still time to do something about it.
    @Test func whateverRunsOutWakesThem() {
        func wakes(_ needs: SurvivalState, isByAFire: Bool = false) -> Need? { SleepRules.wakes(needs, isByAFire: isByAFire) }
        #expect(wakes(.rested) == nil)
        #expect(wakes(needs(warmth: 0.14)) == .warmth && wakes(needs(water: 0.14)) == .water && wakes(needs(food: 0.14)) == .food)
        #expect(wakes(needs(warmth: 0.12, water: 0.14, food: 0.13)) == .warmth)
        // Next to a fire they are getting warmer, and nobody is woken by that.
        #expect(wakes(needs(warmth: 0.01), isByAFire: true) == nil && wakes(needs(warmth: 0.01, food: 0.13), isByAFire: true) == .food)
        // Whoever has just been able to fall asleep does not wake up again at once.
        #expect(SleepRules.enough < SurvivalRules.criticalThreshold - 0.05)
    }

    /// **Nobody passes out asleep.** Whatever they had when they lay down, and however long the pictures took in which it went.
    @Test func nobodyPassesOutAsleep() {
        let least = SurvivalRules.criticalThreshold, longest = IslandEngine.maxFrameSeconds * SleepRules.haste(after: 60)
        for before in [needs(warmth: least), needs(water: least), needs(food: least), needs(warmth: least, water: least, food: least)] {
            var now = before, hour = SleepRules.earliest
            while hour < 1, SleepRules.wakes(now, isByAFire: false) == nil {
                now = SurvivalRules.step(now, dt: longest, isNight: hour >= evening, nearFire: false, inSea: false, isAsleep: true)
                hour += longest / SessionClock.dayLength
            }
            #expect(Need.allCases.allSatisfy { now.value(of: $0) > SleepRules.enough - 0.02 }, "\(before) came to \(now)")
        }
    }

    /// A night goes by in a few seconds. It neither begins nor ends with a jerk, and the last of it, when it gets light, takes the longest.
    @Test func aNightGoesByInSeconds() {
        func night(from hour: Double) -> [Double] {
            var (left, all) = ((1 - hour) * SessionClock.dayLength, [Double]())
            while left > 0 {
                all.append(SleepRules.haste(after: Double(all.count) / 30, left: left))
                left -= all.last! / 30
            }
            return all
        }
        let dusk = night(from: evening), early = night(from: SleepRules.earliest)
        #expect(dusk.count > 7 * 30 && dusk.count < 10 * 30 && early.count < 13 * 30, "\(dusk.count) and \(early.count) pictures")
        for all in [dusk, early] {
            #expect(all[0] == 1 && all.last! < 9 && all.max()! > 45, "\(all)")
            #expect(zip(all, all.dropFirst()).allSatisfy { abs($1 - $0) < 4 }, "\(all)")
        }
    }
}
