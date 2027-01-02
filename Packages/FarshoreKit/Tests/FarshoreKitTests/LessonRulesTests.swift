import Foundation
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
        for card in Need.allCases.map({ Lesson($0) }) + Tool.allCases.map({ Lesson($0) }) + [.fire, .meat, .root, .shelter, .rack, .trap] {
            #expect(!LessonRules.isLearned(card, by: hours))
            #expect(!LessonRules.newlyLearned(hours, learned: []).contains(card))
        }
        #expect(Set(Need.allCases.map { Lesson($0) }).count == Need.allCases.count, "each has a lesson of its own")
    }

    /// One card at a time, each of them once, and what the body says first.
    @Test func aFireThatWantsWoodIsACardOfItsOwn() {
        let thirsty = SurvivalState(warmth: 1, water: 0.1, food: 1)
        func card(_ needs: SurvivalState, _ isFireLow: Bool, _ learned: Set<Lesson> = []) -> Lesson? { LessonRules.card(needs: needs, isFireLow: isFireLow, learned: learned) }
        #expect(card(.rested, false) == nil)
        #expect(card(.rested, true) == .fire)
        #expect(card(thirsty, true) == .water)
        #expect(card(thirsty, true, [.water]) == .fire)
        #expect(card(thirsty, true, [.water, .fire]) == nil)
        #expect(card(thirsty, false, [.water]) == nil)
    }

    /// **What to do with meat is said when there is some for the first time**, and not to somebody who runs after a crab. Whoever has been told at a deer is not
    /// told again.
    @Test func whatToDoWithMeatIsSaidWhenThereIsSome() {
        func card(_ meat: Int, offer: Offer = .nothing, needs: SurvivalState = .rested, learned: Set<Lesson> = []) -> Lesson? {
            LessonRules.card(needs: needs, isFireLow: false, offer: offer, carried: Stock(wood: 3, meat: meat), learned: learned)
        }
        #expect(card(0, offer: Offer(tap: .takeWhole(.crab(1)))) == nil && card(0) == nil)
        #expect(card(1) == .meat && card(1, offer: Offer(tap: .takeWhole(.crab(2)))) == .meat)
        #expect(card(1, learned: [.meat]) == nil)
        #expect(card(1, needs: SurvivalState(warmth: 1, water: 0.1, food: 1)) == .water)
    }

    /// And what to do with a root, as soon as they have the first one. Whoever comes by both on the same day is told about one after the other.
    @Test func whatToDoWithARootIsSaidWhenThereIsOne() {
        func card(_ stock: Stock, learned: Set<Lesson> = []) -> Lesson? { LessonRules.card(needs: .rested, isFireLow: false, carried: stock, learned: learned) }
        #expect(card(Stock(root: 1)) == .root && card(Stock(root: 1), learned: [.root]) == nil)
        #expect(card(Stock(meat: 1, root: 1)) == .meat && card(Stock(meat: 1, root: 1), learned: [.meat]) == .root)
    }

    /// A rack is the last of it, and nothing to be told about before they have what it takes.
    @Test func aRackIsSpokenOfWhenTheyCanBuildOne() {
        let enough = RackRules.price
        func card(_ carried: Stock, offer: Offer = Offer(hold: .buildRack), learned: Set<Lesson> = []) -> Lesson? { LessonRules.card(needs: .rested, isFireLow: false, offer: offer, carried: carried, learned: learned) }
        #expect(card(enough) == .rack && card(enough, learned: [.rack]) == nil)
        #expect(card(enough - .one(.stone)) == nil && card(enough, offer: .nothing) == nil && card(enough, offer: Offer(hold: .buildFire)) == nil)
        #expect(card(enough, offer: Offer(tap: .make(.axe), hold: .buildRack)) == .axe)
    }

    /// What a trap is good for is said at the first place where there can be one. What the body needs comes before that.
    @Test func aTrapIsSpokenOfWhereThereCanBeOne() {
        func card(_ offer: Offer, needs: SurvivalState = .rested, learned: Set<Lesson> = []) -> Lesson? { LessonRules.card(needs: needs, isFireLow: false, offer: offer, carried: TrapRules.price, learned: learned) }
        let offer = Offer(tap: .buildTrap, hold: .buildFire)
        #expect(card(offer) == .trap && card(offer, learned: [.trap]) == nil)
        #expect(card(offer, needs: SurvivalState(warmth: 1, water: 0.1, food: 1)) == .water)
        for other in [Offer(hold: .buildFire), Offer(hold: .takeTrapDown(UUID())), Offer(tap: .takeFromTrap(UUID()))] { #expect(card(other) == nil, "\(other)") }
    }

    /// **What to do when a fish takes it they are told once the float is in the water**, and not before: until then there is nothing to be seen of what it is about. And what is
    /// in the water is before their eyes, so that comes before what they have in their sack.
    @Test func whatToLookForIsSaidOnceTheFloatIsOut() {
        func card(_ offer: Offer, carried: Stock = .none, learned: Set<Lesson> = []) -> Lesson? { LessonRules.card(needs: .rested, isFireLow: false, offer: offer, carried: carried, learned: learned) }
        #expect(card(Offer(tap: .fish)) == nil && card(Offer(hold: .haul)) == nil && card(.nothing, carried: Stock(fish: 1)) == nil)
        #expect(card(Offer(tap: .strike)) == .fishing && card(Offer(tap: .strike), carried: Stock(meat: 2, root: 1)) == .fishing)
        #expect(card(Offer(tap: .strike), learned: [.fishing]) == nil)
    }

    /// With a log on their shoulder and no room for a shelter there is nothing to say about one.
    @Test func whereNothingCanBeMadeThereIsNoCard() {
        for offer in [Offer.nothing, Offer(tap: .putDown), Offer(tap: .cutDown(3), hold: .buildFire)] {
            #expect(LessonRules.card(needs: .rested, isFireLow: false, offer: offer, learned: []) == nil)
        }
    }

    /// The first time that they have what it takes. That can wait, and the rest of it cannot.
    @Test(arguments: [(Offer(tap: .make(.axe)), Lesson.axe), (Offer(tap: .make(.spear)), .spear), (Offer(tap: .make(.spade)), .spade), (Offer(tap: .make(.rod)), .rod), (Offer(tap: .takeMeat(3)), .meat), (Offer(tap: .strike), .fishing), (Offer(tap: .putDown, hold: .buildShelter), .shelter)]) func whatCanBeMadeIsTheLastOfTheCards(_ offer: Offer, _ lesson: Lesson) {
        func card(_ needs: SurvivalState = .rested, isFireLow: Bool = false, learned: Set<Lesson> = []) -> Lesson? {
            LessonRules.card(needs: needs, isFireLow: isFireLow, offer: offer, learned: learned)
        }
        #expect(card() == lesson)
        #expect(card(learned: [lesson]) == nil)
        #expect(card(learned: Set(Lesson.allCases).subtracting([lesson])) == lesson)
        #expect(card(isFireLow: true) == .fire)
        #expect(card(SurvivalState(warmth: 1, water: 0.1, food: 1)) == .water)
    }
}
