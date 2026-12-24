import Foundation
import Testing
@testable import FarshoreKit

/// What is said instead of a number.
struct FeelingRulesTests {
    @Test func moreIsNeverSaidToFeelWorse() {
        let said = stride(from: 0.0, through: 1, by: 0.01).map(FeelingRules.feeling)
        #expect(zip(said, said.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(Set(said) == Set(FeelingRules.Feeling.allCases), "every word is said by something")
        #expect(FeelingRules.feeling(1) == .good)
    }

    /// The worst word and the first frost arrive together. With no meters these
    /// are the only two things that can be compared, and they must agree.
    @Test func theWorstWordIsSaidExactlyWhenItShows() {
        for value in stride(from: 0.0, through: 1, by: 0.005) {
            #expect((FeelingRules.feeling(value) == .desperate) == (NeedSignalRules.intensity(value) > 0), "\(value)")
        }
    }

    /// The day goes through every part of itself, in order, once.
    @Test func theHoursComeInOrder() {
        var seen: [FeelingRules.Hour] = []
        for time in stride(from: 0.0, to: 1, by: 0.002) {
            let hour = FeelingRules.Hour(timeOfDay: time)
            if seen.last != hour { seen.append(hour) }
        }
        #expect(seen == FeelingRules.Hour.allCases)
    }

    /// "Nightfall" on the pause screen and the clock going over to night are the
    /// same moment.
    @Test func theWordForNightAgreesWithTheClock() {
        let start = Date(timeIntervalSince1970: 0), clock = SessionClock(startedAt: start)
        let dark: Set<FeelingRules.Hour> = [.dusk, .night, .small]
        for time in stride(from: 0.001, to: 1, by: 0.003) {
            let now = start.addingTimeInterval(time * SessionClock.dayLength)
            #expect(clock.isNight(at: now) == dark.contains(FeelingRules.Hour(timeOfDay: time)), "\(time)")
        }
    }
}

/// The few moments of a day worth a line across the sky.
struct MomentTests {
    private func passed(_ day: Int, _ hour: Double, to nextDay: Int, _ nextHour: Double) -> Moment? {
        Moment.passed(from: (day, hour), to: (nextDay, nextHour))
    }

    @Test func eachIsSaidOnceAsItIsPassed() {
        var said: [Moment] = []
        var before = (day: 0, hour: 0.0)
        for frame in 1...3_000 {
            let time = Double(frame) / 2_000, after = (day: Int(time), hour: time - Double(Int(time)))
            if let moment = Moment.passed(from: before, to: after) { said.append(moment) }
            before = after
        }
        // A day and a half.
        #expect(said == [.lowSun, .nightfall, .survived])
    }

    /// The warning comes with time enough to walk home, and in daylight.
    @Test func theWarningComesBeforeTheDark() {
        let warning = (SessionClock.duskFraction - Moment.lowSunHour) * SessionClock.dayLength
        #expect(warning > 90 && warning < 240)
    }

    /// **Waking up dead is not living through the night.** The clock starts again
    /// at dawn, which from the hour alone looks exactly like a new morning.
    @Test func comingRoundFromABlackoutIsNotANightSurvived() {
        #expect(passed(0, 0.9, to: 0, 0) == nil)
        #expect(passed(2, 0.5, to: 0, 0) == nil)
        #expect(passed(0, 0.999, to: 1, 0) == .survived)
    }

    @Test func nothingIsSaidWhenNothingHasPassed() {
        #expect(passed(0, 0.3, to: 0, 0.3) == nil)
        #expect(passed(0, SessionClock.duskFraction, to: 0, SessionClock.duskFraction + 0.01) == nil, "already said")
    }
}
