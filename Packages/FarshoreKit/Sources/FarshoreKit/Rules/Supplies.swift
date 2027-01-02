import Foundation

/// What can be picked up and carried off.
///
/// **The store keeps these words** (`FarshoreGather.kind`), so there can be more of
/// them and never other ones.
public enum Supply: String, CaseIterable, Sendable {
    case wood, stone
    /// A piece of it, as it comes from a deer.
    case meat
    /// A whole one, as it comes out of the sea.
    case fish
    /// A sweet potato. It is roasted like meat, and another one grows from it.
    case root = "sweetpotato"
}

/// So many sticks, so many stones, so much meat, so many fish and so many roots: what somebody has, or what something takes.
public struct Stock: Hashable, Sendable {
    public var wood: Int
    public var stone: Int
    public var meat: Int
    public var fish: Int
    public var root: Int

    public init(wood: Int = 0, stone: Int = 0, meat: Int = 0, fish: Int = 0, root: Int = 0) {
        (self.wood, self.stone, self.meat, self.fish, self.root) = (wood, stone, meat, fish, root)
    }

    public static let none = Stock()

    public static func one(_ supply: Supply) -> Stock {
        var stock = none
        stock[supply] = 1
        return stock
    }

    public subscript(_ supply: Supply) -> Int {
        get {
            switch supply {
            case .wood: return wood
            case .stone: return stone
            case .meat: return meat
            case .fish: return fish
            case .root: return root
            }
        }
        set {
            switch supply {
            case .wood: wood = newValue
            case .stone: stone = newValue
            case .meat: meat = newValue
            case .fish: fish = newValue
            case .root: root = newValue
            }
        }
    }

    /// Whether that much can be taken out of it: enough of every kind, each for itself.
    public func covers(_ price: Stock) -> Bool {
        Supply.allCases.allSatisfy { self[$0] >= price[$0] }
    }

    /// Records from two phones can add up to less than nothing (F5), and nobody has
    /// less than nothing.
    public var atLeastNothing: Stock { Supply.allCases.reduce(into: .none) { $0[$1] = max(self[$1], 0) } }

    public static func + (a: Stock, b: Stock) -> Stock { Supply.allCases.reduce(into: a) { $0[$1] += b[$1] } }
    public static func - (a: Stock, b: Stock) -> Stock { Supply.allCases.reduce(into: a) { $0[$1] -= b[$1] } }
}

/// How much one person can carry.
///
/// Not how much there can be: that is everything that was gathered less everything that
/// was used, and has no end to it. So whoever comes to have more than this, because two
/// phones' worth of records have come together, has all of it, and picks up no more.
public enum PackRules {
    /// Of each. Enough wood for a night by the fire and half of another.
    public static let most = 8

    public static func hasRoom(for supply: Supply, beside carried: Stock) -> Bool { hasRoom(for: .one(supply), beside: carried) }

    /// Whether there is room for all of that. Nobody pulls something up to leave half of it there.
    static func hasRoom(for stock: Stock, beside carried: Stock) -> Bool { Supply.allCases.allSatisfy { stock[$0] == 0 || carried[$0] + stock[$0] <= most } }
}

/// What there is to be had from a deer.
public enum MeatRules {
    /// So many pieces from one. Two deer are all that anybody can carry (`PackRules.most`).
    public static let pieces = 4
}

extension Supply {
    /// Whether it is something to eat, and not something to build with.
    var isFood: Bool { RoastRules.foods.contains(self) }
}

/// What can be roasted, and what it does for whoever eats it. One at a time, and they eat it there and then. Raw it is no food.
public enum RoastRules {
    /// Whoever has more than one kind roasts the first of them: that is what they had to run after.
    public static let foods: [Supply] = [.meat, .fish, .root]
    /// How much of all their hunger one of it stills.
    public static func fills(_ food: Supply) -> Double {
        switch food {
        case .meat: return 0.4
        case .fish: return 0.35
        case .root: return 0.3
        case .wood, .stone: return 0
        }
    }
    /// Whether they are hungry enough for something: half of a piece of meat at the least does them good.
    public static func isHungry(_ state: SurvivalState) -> Bool { state.food < 1 - fills(.meat) / 2 }
}

/// What they make for themselves out of sticks and a stone. There is one of each, and it is theirs for good.
///
/// **The store keeps these words** (`FarshoreGather.kind`), as it does those of a `Supply`. It is not one: nobody
/// carries eight axes, or puts one on a fire.
public enum Tool: String, CaseIterable, Sendable {
    /// A stone bound to the end of a stick, with the bark of another one.
    case axe
    /// The same, on a pole that is as long as two of them.
    case spear
    /// A broad flat stone on a pole, to dig with.
    case spade
    /// A long thin pole with a cord at the end of it, to fish with. The stone is what makes the float stand up in the water.
    case rod

    public var price: Stock {
        switch self {
        case .axe: return Stock(wood: 2, stone: 1)
        case .spear: return Stock(wood: 3, stone: 1)
        case .spade: return Stock(wood: 2, stone: 2)
        case .rod: return Stock(wood: 3, stone: 1)
        }
    }
}

/// What somebody had on them when they went down, and where that was.
public struct Dropped: Equatable, Sendable {
    public let x: Double
    public let z: Double
    public let stock: Stock
}

/// Everything somebody has: on their back, or lying where they fell.
///
/// **Where it lies is not stored, and so nothing can be lost by it.** Going out costs the
/// session and never the island (F3). The store knows how much there is, and a new session
/// begins with all of it on their back.
public struct Belongings: Equatable, Sendable {
    /// Gathered less used, as the store has it.
    public var owned: Stock
    /// What they have made. It is theirs for good: whoever goes down has it when they wake.
    public var tools: Set<Tool>
    /// There is one of these at the most. Two would be one to look for and one to forget.
    public private(set) var dropped: Dropped?
    /// Where their spear is, if it is not on their back.
    public var thrown: Thrown?
    public enum Thrown: Equatable, Sendable {
        case flies
        /// It came down there.
        case lies(SIMD2<Double>)
    }

    public init(owned: Stock, tools: Set<Tool> = []) { (self.owned, self.tools) = (owned, tools) }

    /// What is on their back, and all that can be used.
    public var carried: Stock { (owned - (dropped?.stock ?? .none)).atLeastNothing }
    public var atHand: Set<Tool> { thrown == nil ? tools : tools.subtracting([.spear]) }

    /// They have gone down there. What lay about from the last time is with it now.
    public mutating func drop(atX x: Double, z: Double) {
        guard carried != .none else { return }
        dropped = Dropped(x: x, z: z, stock: owned.atLeastNothing)
    }

    public mutating func takeBack() { dropped = nil }
}
