import Foundation
import simd

/// How far the view has come round of itself, beside what the finger has turned it.
///
/// Whoever strikes a tree has it in front of them, and the camera is behind them: of the notch, and of the axe
/// going into it, there would be nothing to be seen. So while they lift the axe the view goes round to their
/// right hand. It stays where it is then, and the finger turns it as before. Whoever makes something has that in
/// front of them, too, and it is smaller than a tree: the view goes farther round for it, and comes closer until
/// they are done.
struct Vantage {
    /// What there is to be seen in front of them: a tree, what they make, or what they roast.
    enum Sight: Equatable, Sendable { case tree, hands(Tool), fire }

    /// Radians, to be added to where the finger says.
    private(set) var turned = 0.0
    private var from = 0.0, to = 0.0, since = Vantage.seconds
    /// How close it has come, 0 to 1.
    var near: Double { Double(closer.at) }
    private var closer = Slide(), isClose = false

    /// How far past them to the left it looks from there. A tree falls inside the picture then.
    private static let aside = 0.5
    /// How far it goes at most for a tree, and from how far off it does not go at all: whoever looks at them from
    /// the front wants to see that.
    private static let most = 0.7, quiteAnother = 1.9
    private static let seconds = 1.6

    /// They have got to it.
    /// - Parameters:
    ///   - facing: which way they face, as a heading.
    ///   - heading: which way the view does, with what it has turned already.
    mutating func attend(_ sight: Sight, facing: Double, looking heading: Double) {
        func short(_ angle: Double) -> Double { atan2(sin(angle), cos(angle)) }
        let now = short(heading - facing), way: Double
        switch sight {
        case .tree:
            let all = short(Self.aside - now)
            way = abs(all) < Self.quiteAnother ? min(max(all, -Self.most), Self.most) : 0
        case .hands(let tool):
            // Those can be seen from either side, and from farther round just as well. An axe they have on their right. The end of a spear
            // that they work on is on their left, and the rest of it is in front of whoever looks from the right.
            let (side, round) = tool == .axe ? (1.0, 1.05) : (-1.0, 1.3)
            isClose = true
            way = abs(now) < round ? (now * side < -0.3 ? -round : round) * side - now : 0
        case .fire:
            // From either side, whichever it is on already, with the flames in front of them and their face between those and the view.
            isClose = true
            way = abs(now) < 1.25 ? (now < 0 ? -1.25 : 1.25) - now : 0
        }
        if way != 0 { (from, to, since) = (turned, turned + way, 0) }
    }

    /// They are somewhere else now, and look that way there, wherever the finger says.
    mutating func face(_ heading: Double, looking finger: Double) { (turned, since) = (heading - finger, Self.seconds) }

    /// They are done with it. The view stays on that side, but no closer than it was.
    mutating func leave() { isClose = false }

    mutating func step(_ dt: Double) {
        closer.go(to: isClose ? 1 : 0, in: Self.seconds, on: dt)
        guard since < Self.seconds else { return }
        since += dt
        turned = since >= Self.seconds ? to : from + (to - from) * simd_smoothstep(0, 1, since / Self.seconds)
    }
}

/// Something heavy has hit the ground, and it is felt in the picture.
struct Jolt {
    private var since = Jolt.seconds
    private static let seconds = 0.7

    mutating func hit() { since = 0 }
    mutating func step(_ dt: Double) { since = min(since + dt, Self.seconds) }

    /// How far the camera is off, in metres, and how far it leans over, in radians.
    var up: Double { swing(9, 44) * -0.05 }
    var roll: Double { swing(7, 31) * 0.009 }

    /// Back and forth so fast, and less and less. At the end there is nothing left of it.
    private func swing(_ less: Double, _ fast: Double) -> Double { exp(-since * less) * sin(since * fast) * (1 - since / Self.seconds) }
}
