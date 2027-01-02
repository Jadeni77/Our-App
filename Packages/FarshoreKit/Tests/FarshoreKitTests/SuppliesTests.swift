import Foundation
import Testing
@testable import FarshoreKit

/// What can be carried, and what becomes of it when whoever carried it goes down.
struct SuppliesTests {
    // MARK: - So many of each

    /// **Every kind on its own.** Eight sticks are not five stones, however many that makes
    /// together.
    @Test func whatThereIsCoversAPriceOnlyIfItCoversEachKind() {
        let price = Stock(wood: 4, stone: 5)
        #expect(Stock(wood: 4, stone: 5).covers(price))
        #expect(Stock(wood: 8, stone: 8).covers(price))
        #expect(!Stock(wood: 3, stone: 8).covers(price))
        #expect(!Stock(wood: 8, stone: 4).covers(price))
        #expect(Stock.none.covers(.none))
    }

    @Test func addingAndTakingAwayKeepTheKindsApart() {
        var stock = Stock(wood: 2, stone: 7)
        stock[.wood] += 1
        #expect(stock == Stock(wood: 3, stone: 7))
        #expect(stock + Stock(wood: 1) == Stock(wood: 4, stone: 7))
        #expect(stock - Stock(stone: 5) == Stock(wood: 3, stone: 2))
        #expect(stock + Stock(meat: 4) - Stock(meat: 1) == Stock(wood: 3, stone: 7, meat: 3))
        #expect(stock + Stock(root: 3) - Stock(root: 1) == Stock(wood: 3, stone: 7, root: 2))
        #expect(stock + Stock(fish: 5) - Stock(fish: 2) == Stock(wood: 3, stone: 7, fish: 3))
        for supply in Supply.allCases {
            var one = Stock.none
            one[supply] += 1
            #expect(one == .one(supply) && one[supply] == 1 && Supply.allCases.reduce(0) { $0 + one[$1] } == 1)
        }
    }

    /// Two players' records can add up to less than nothing (F5). Nobody carries less
    /// than nothing.
    @Test func lessThanNothingIsNothing() {
        #expect(Stock(wood: -2, stone: 3).atLeastNothing == Stock(wood: 0, stone: 3))
        #expect(Stock(wood: 1, stone: -1).atLeastNothing == Stock(wood: 1, stone: 0))
        #expect(Stock(wood: 1, meat: -1).atLeastNothing == Stock(wood: 1))
        #expect(Stock(meat: 1, root: -2).atLeastNothing == Stock(meat: 1))
        #expect(Stock(fish: -3, root: 2).atLeastNothing == Stock(root: 2))
    }

    @Test func thereIsRoomForEightOfEach() {
        #expect(PackRules.hasRoom(for: .wood, beside: Stock(wood: 7, stone: 8)))
        #expect(!PackRules.hasRoom(for: .wood, beside: Stock(wood: 8, stone: 0)))
        #expect(PackRules.hasRoom(for: .stone, beside: Stock(wood: 8, stone: 7)))
        #expect(!PackRules.hasRoom(for: .stone, beside: Stock(wood: 0, stone: 8)))
        #expect(PackRules.hasRoom(for: .meat, beside: Stock(wood: 8, stone: 8, meat: 7)) && !PackRules.hasRoom(for: .meat, beside: Stock(meat: 8)))
        #expect(PackRules.hasRoom(for: .root, beside: Stock(wood: 8, stone: 8, meat: 8, root: 7)) && !PackRules.hasRoom(for: .root, beside: Stock(root: 8)))
        #expect(PackRules.hasRoom(for: .fish, beside: Stock(wood: 8, stone: 8, meat: 8, fish: 7, root: 8)) && !PackRules.hasRoom(for: .fish, beside: Stock(fish: 8)))
        // Two islands' worth of records can come together to more than that.
        #expect(!PackRules.hasRoom(for: .wood, beside: Stock(wood: 11)))
    }

    /// **These words are in people's saved islands.** Another word for wood is a stock
    /// of nothing.
    @Test func theWordsInTheStoreAreForGood() {
        #expect(Supply.allCases.map(\.rawValue) == ["wood", "stone", "meat", "fish", "sweetpotato"])
        #expect(Tool.allCases.map(\.rawValue) == ["axe", "spear", "spade", "rod"])
        #expect(Set(Supply.allCases.map(\.rawValue)).isDisjoint(with: Tool.allCases.map(\.rawValue)), "they are kept in the same place")
    }

    // MARK: - What is theirs, and where it is

    @Test func everythingTheyHaveIsOnTheirBack() {
        let things = Belongings(owned: Stock(wood: 3, stone: 2))
        #expect(things.carried == Stock(wood: 3, stone: 2))
        #expect(things.dropped == nil)
    }

    /// It lies where they fell and is still theirs: what is picked up afterwards is on
    /// their back, and beside the rest.
    @Test func whatTheyCarriedLiesWhereTheyFell() {
        var things = Belongings(owned: Stock(wood: 3, stone: 2))
        things.drop(atX: 10, z: 20)
        #expect(things.carried == .none)
        #expect(things.dropped == Dropped(x: 10, z: 20, stock: Stock(wood: 3, stone: 2)))
        #expect(things.owned == Stock(wood: 3, stone: 2))

        things.owned[.wood] += 1
        #expect(things.carried == Stock(wood: 1))
        #expect(things.dropped?.stock == Stock(wood: 3, stone: 2))

        things.takeBack()
        #expect(things.dropped == nil)
        #expect(things.carried == Stock(wood: 4, stone: 2))
    }

    /// **An axe is theirs for good.** It is neither wood nor stone, and does not lie about anywhere.
    @Test func theAxeStaysWithThem() {
        #expect(Belongings(owned: Stock(wood: 3)).tools.isEmpty)
        var things = Belongings(owned: Stock(wood: 3), tools: [.axe])
        things.drop(atX: 10, z: 20)
        #expect(things.tools == [.axe] && things.carried == .none)
        #expect(things.dropped?.stock == Stock(wood: 3))
    }

    /// **A spear that was thrown is not on their back.** It is where it came down, whatever becomes of them.
    @Test func aSpearIsWhereItCameDown() {
        var things = Belongings(owned: Stock(wood: 3), tools: [.axe, .spear])
        #expect(things.thrown == nil && things.atHand == [.axe, .spear])
        things.thrown = .flies
        #expect(things.atHand == [.axe] && things.tools == [.axe, .spear])
        things.thrown = .lies(SIMD2(4, 5))
        things.drop(atX: 10, z: 20)
        #expect(things.thrown == .lies(SIMD2(4, 5)) && things.atHand == [.axe])
        things.takeBack()
        #expect(things.thrown == .lies(SIMD2(4, 5)), "that was the wood")
        things.thrown = nil
        #expect(things.atHand == [.axe, .spear])
        #expect(Belongings(owned: .none).atHand == [])
    }

    /// There is one bundle to look for and never two. Whoever goes down with nothing on
    /// them leaves the one they had where it was.
    @Test func theOldBundleJoinsTheNewOne() {
        var things = Belongings(owned: Stock(wood: 3))
        things.drop(atX: 10, z: 20)
        things.drop(atX: 50, z: 60)
        #expect(things.dropped == Dropped(x: 10, z: 20, stock: Stock(wood: 3)))

        things.owned[.stone] += 2
        things.drop(atX: 50, z: 60)
        #expect(things.dropped == Dropped(x: 50, z: 60, stock: Stock(wood: 3, stone: 2)))
        #expect(things.carried == .none)
    }

    @Test func whoeverHasNothingLeavesNothing() {
        var things = Belongings(owned: .none)
        things.drop(atX: 10, z: 20)
        #expect(things.dropped == nil)

        things.owned = Stock(wood: -2)
        #expect(things.carried == .none)
        things.drop(atX: 10, z: 20)
        #expect(things.dropped == nil)
    }
}
