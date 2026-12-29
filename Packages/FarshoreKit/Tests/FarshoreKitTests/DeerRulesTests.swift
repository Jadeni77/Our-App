import Foundation
import Testing
@testable import FarshoreKit

/// What a deer notices, and how much it minds.
struct DeerRulesTests {
    private func reach(_ speed: Double, _ doing: Deer.Doing = .minds(1), side: Double = 0, isDark: Bool = false) -> Double {
        DeerRules.reach(speed: speed, doing: doing, side: side, isDark: isDark, nerves: 0)
    }

    /// The faster somebody goes, the farther off they are noticed, and somebody who stands still hardly at all.
    @Test func theFasterTheFarther() {
        let reaches = [0, 0.5, 1, 1.5, 2, LocomotionRules.walkSpeed].map { reach($0) }
        #expect(zip(reaches, reaches.dropFirst()).allSatisfy { $0 < $1 })
        #expect(reaches[0] < 6 && reaches[5] > 35, "\(reaches)")
    }

    @Test func withItsHeadInTheGrassItNoticesLess() {
        #expect(reach(1, .grazes(1)) < reach(1) * 0.8)
        #expect(reach(1, .looks(1)) > reach(1))
        // From right behind it least of all, but only as long as it has no reason to look round.
        #expect(reach(1, .grazes(1), side: .pi) < reach(1, .grazes(1)) * 0.8)
        #expect(reach(1, .walks(.zero), side: .pi) < reach(1, .walks(.zero)) * 0.8 && reach(1, .walks(.zero)) < reach(1))
        #expect(reach(1, .looks(1), side: .pi) == reach(1, .looks(1)))
        #expect(reach(1, isDark: true) < reach(1))
    }

    /// Once it has been frightened it is more easily frightened again.
    @Test func itRemembers() {
        #expect(DeerRules.reach(speed: 1, doing: .grazes(1), side: 0, isDark: false, nerves: 1) > reach(1, .grazes(1)) * 1.2)
    }

    @Test func nearerIsWorse() {
        func change(_ away: Double) -> Double { DeerRules.fear(0.5, reach: 20, away: away, seconds: 0.1) - 0.5 }
        #expect(change(5) > change(10) && change(10) > change(19) && change(19) > 0)
        #expect(change(21) < 0 && change(60) < change(21))
        #expect(DeerRules.fear(0.99, reach: 20, away: 3, seconds: 1) == 1)
        #expect(DeerRules.fear(0.01, reach: 20, away: 90, seconds: 1) == 0)
    }

    /// At a gallop it cannot turn on the spot.
    @Test func theFasterTheWider() {
        let turns = [0, 1, 3, 5, 8.5].map(DeerRules.turning)
        #expect(zip(turns, turns.dropFirst()).allSatisfy { $0 > $1 })
        #expect(8.5 / DeerRules.turning(8.5) > 3, "metres round")
    }

    // MARK: - One that somebody has taken

    /// **For an hour there is none in its place.** That is three days of the island for whoever plays them, and tomorrow there are nine again.
    @Test func forAnHourThereIsNoneInItsPlace() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func gone(_ ago: Double) -> Set<Int> { DeerRules.missing([4: now - ago], at: now) }
        #expect(gone(0) == [4] && gone(60) == [4] && gone(3_599) == [4])
        #expect(gone(3_601).isEmpty && gone(86_400).isEmpty)
        // A clock that has been put back is no reason to have none.
        #expect(gone(-5).isEmpty)
        #expect(DeerRules.missing([:], at: now).isEmpty && DeerRules.missing([1: now - 10, 7: now - 9_000, 8: now], at: now) == [1, 8])
    }
}
