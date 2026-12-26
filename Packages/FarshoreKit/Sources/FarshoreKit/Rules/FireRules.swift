import Foundation

/// How a fire burns down, and what keeps it going.
///
/// **Only while somebody is playing** (F3). What is left in one goes down from frame to
/// frame the way hunger does, and is never stored: every session begins with all of them
/// burning well, whoever has been away for however long.
public enum FireRules {
    /// What one is built from: the first sticks it has to burn, and the ring of stones
    /// round them.
    public static let price = Stock(wood: 4, stone: 5)
    /// What is put on one at a time.
    public static let helping = Stock(wood: 1)

    /// Seconds a stick is good for. A night takes five of them.
    public static let secondsPerStick = SessionClock.dayLength / 16
    /// Seconds in a fire that will hold no more. One that was full at dawn is still alight
    /// at dusk, and not for long.
    public static let full = secondsPerStick * 12
    /// From here on it can be seen to be running out.
    public static let low = secondsPerStick * 3
    /// Seconds in one that has just been built.
    public static var laid: Double { Double(price.wood) * secondsPerStick }

    /// Whether another stick would go on, all of it.
    public static func hasRoom(_ left: Double) -> Bool { left <= full - secondsPerStick }
    public static func isLow(_ left: Double) -> Bool { left < low }

    /// How high it burns, 1 for as high as ever and 0 for not at all. However little is
    /// left there is still a fire, and it warms like any other.
    public static func strength(_ left: Double) -> Double {
        left <= 0 ? 0 : 0.3 + 0.7 * min(left / low, 1)
    }
}

/// A fire, and how many seconds are left in it.
public struct Hearth: Equatable, Sendable {
    public let fire: FirePosition
    public var left: Double

    public init(_ fire: FirePosition, left: Double) {
        self.fire = fire
        self.left = left
    }

    /// The ring of stones and what is burnt in it. Nothing built is ever lost: a stick
    /// and it burns again.
    public var isOut: Bool { left <= 0 }
}
