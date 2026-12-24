import Testing
@testable import FarshoreKit

/// Being shown how, once, and only what you have not already done.
struct LessonRulesTests {
    private let nothing = Practice()

    @Test func theyComeOneAtATimeInTheOrderAnybodyNeedsThem() {
        #expect(LessonRules.hint(learned: [], practice: nothing) == .walk)
        #expect(LessonRules.hint(learned: [.walk], practice: nothing) == .look)
        #expect(LessonRules.hint(learned: [.walk, .look], practice: nothing) == .run)
        #expect(LessonRules.hint(learned: [.walk, .look, .run], practice: nothing) == nil)
    }

    /// Shown is not learned: a hint stays until you have done what it says.
    @Test func aHintGoesAwayByBeingDone() {
        #expect(LessonRules.newlyLearned(nothing, learned: []).isEmpty)
        #expect(LessonRules.newlyLearned(Practice(walked: 0.2), learned: []).isEmpty, "a twitch is not walking")
        #expect(LessonRules.newlyLearned(Practice(walked: 3), learned: []) == [.walk])
        #expect(LessonRules.newlyLearned(Practice(turned: 1.5), learned: []) == [.look])
        #expect(LessonRules.newlyLearned(Practice(walked: 3), learned: [.walk]).isEmpty, "once")
    }

    /// Somebody who has played before runs before they are told how to walk.
    @Test func nobodyIsToldToDoWhatTheyHaveJustDone() {
        let old = Practice(ran: 4, turned: 2)
        #expect(LessonRules.newlyLearned(old, learned: []) == [.walk, .look, .run])
        #expect(LessonRules.hint(learned: [], practice: old) == nil)
    }

    /// The needs are learned by reading the card and putting it away, so no
    /// amount of walking about may use one up before it has been seen.
    @Test func walkingAboutTeachesNobodyAboutThirst() {
        let hours = Practice(walked: 9_999, ran: 9_999, turned: 9_999)
        for need in Need.allCases {
            #expect(!LessonRules.isLearned(Lesson(need), by: hours))
            #expect(!LessonRules.newlyLearned(hours, learned: []).contains(Lesson(need)))
        }
        #expect(Set(Need.allCases.map { Lesson($0) }).count == Need.allCases.count, "each has a lesson of its own")
    }
}
