import Foundation
import Testing
@testable import FarshoreKit

/// How long a fire lasts, and what it takes to keep one. A stick is worth what these
/// say it is worth.
struct FireRulesTests {
    private let dusk = SessionClock.duskFraction * SessionClock.dayLength
    private let night = (1 - SessionClock.duskFraction) * SessionClock.dayLength

    /// **The shape of a day.** The fire you woke at is alight when you get back to it in
    /// the evening, and not for much longer.
    @Test func oneLitAtDawnIsOutJustAfterDark() {
        #expect(FireRules.full > dusk)
        #expect(FireRules.full < dusk + 60)
    }

    /// One person can carry what a night takes, and have some to spare.
    @Test func aNightTakesFiveSticks() {
        let sticks = Int((night / FireRules.secondsPerStick).rounded(.up))
        #expect(sticks == 5)
        #expect(sticks < PackRules.most)
    }

    /// A stick is not half used: it goes on when all of it is of use.
    @Test func thereIsRoomForAStickWhenAllOfItWillBurn() {
        let stick = FireRules.secondsPerStick
        #expect(!FireRules.hasRoom(FireRules.full))
        #expect(!FireRules.hasRoom(FireRules.full - stick + 1))
        #expect(FireRules.hasRoom(FireRules.full - stick))
        #expect(FireRules.hasRoom(0))
    }

    /// **It can be seen that it is running out**, and there is time to do something
    /// about it. There is no other way to find out.
    @Test func itBurnsLowerTowardTheEnd() {
        #expect(FireRules.strength(FireRules.full) == 1)
        #expect(FireRules.strength(FireRules.low) == 1)
        let going = stride(from: FireRules.low, through: 1, by: -4).map(FireRules.strength)
        #expect(zip(going, going.dropFirst()).allSatisfy { $0 > $1 })
        #expect((FireRules.strength(0.01)) > 0.2)
        #expect(FireRules.strength(0) == 0)
        #expect(FireRules.low >= 180)
    }

    /// A new one burns what it was built from, and is not already asking for more.
    @Test func aNewOneBurnsWhatItWasBuiltFrom() {
        #expect(FireRules.laid == Double(FireRules.price.wood) * FireRules.secondsPerStick)
        #expect(!FireRules.isLow(FireRules.laid))
        #expect(FireRules.price.stone > 0)
        // It can be carried there, all at once.
        #expect(Supply.allCases.allSatisfy { FireRules.price[$0] <= PackRules.most })
    }

    @Test func aFireWithNothingLeftInItIsOut() {
        let fire = FirePosition(id: UUID(), x: 0, z: 0)
        #expect(Hearth(fire, left: 0).isOut)
        #expect(!Hearth(fire, left: 0.1).isOut)
        #expect(FireRules.isLow(0) && FireRules.isLow(FireRules.low - 1) && !FireRules.isLow(FireRules.low))
    }
}
