import Foundation
import simd

/// How a rack is put up by somebody who stands in front of it: a stone for each of its feet, the legs, the pole at the top, the two that the floor lies on, and the twigs
/// of that floor. It is taken apart the other way round.
///
/// **This is the only clock there is for it,** as `Laying` is for a fire: when a hand is there (`Hands`), when something leaves it and lands (`Racks`), when there is one
/// less of it on their back and what there is to hear (`Errand`).
///
/// Everything here is as they see it: x is on their right, y goes up from the ground under the middle of it, and z comes toward them.
enum Racking {
    /// A stone, a pole by its number in `RackKit.poles`, or so many-eth of the handfuls of twigs: all of them for somebody in front of it.
    enum Piece: Equatable { case foot(Int), pole(Int), twigs(Int) }
    struct Step {
        let what: Piece
        /// Which hand does it, 0 for the right one, and `nil` for both of them.
        let hand: Int?
        /// When it leaves that hand, in seconds from when they began.
        let at: Double
        /// Where the palm is then. Of both of them the right one.
        let palm: SIMD3<Float>
    }
    static let steps: [Step] = [
        Step(what: .foot(2), hand: 0, at: 0.50, palm: SIMD3(0.42, 0.62, 0.40)), Step(what: .foot(0), hand: 1, at: 0.73, palm: SIMD3(-0.42, 0.62, 0.40)),
        Step(what: .foot(3), hand: 0, at: 0.96, palm: SIMD3(0.34, 0.66, 0.28)), Step(what: .foot(1), hand: 1, at: 1.19, palm: SIMD3(-0.34, 0.66, 0.28)),
        Step(what: .pole(2), hand: 0, at: 1.55, palm: SIMD3(0.42, 1.06, 0.42)), Step(what: .pole(0), hand: 1, at: 1.85, palm: SIMD3(-0.42, 1.06, 0.42)),
        Step(what: .pole(3), hand: 0, at: 2.15, palm: SIMD3(0.36, 1.14, 0.32)), Step(what: .pole(1), hand: 1, at: 2.45, palm: SIMD3(-0.36, 1.14, 0.32)),
        Step(what: .pole(4), hand: nil, at: 2.90, palm: SIMD3(0.28, 1.40, 0.20)),
        Step(what: .pole(6), hand: 1, at: 3.28, palm: SIMD3(-0.26, 0.92, 0.29)), Step(what: .pole(5), hand: 0, at: 3.53, palm: SIMD3(0.26, 0.86, 0.36)),
        Step(what: .twigs(0), hand: 1, at: 3.80, palm: SIMD3(-0.40, 0.88, 0.30)), Step(what: .twigs(3), hand: 0, at: 4.00, palm: SIMD3(0.40, 0.88, 0.30)),
        Step(what: .twigs(1), hand: 1, at: 4.20, palm: SIMD3(-0.15, 0.88, 0.30)), Step(what: .twigs(2), hand: 0, at: 4.40, palm: SIMD3(0.15, 0.88, 0.30))]
    /// How long something takes from a hand to where it belongs, and how much later each twig of a handful leaves it.
    static let fall = 0.30, apart = 0.02
    /// All of it. The other way round this is also how long it takes them to get to the first of the twigs.
    static let seconds = 4.90
    static let handfuls = 4

    /// What that piece is to somebody who stands behind it: everything is on the other side.
    static func behind(_ piece: Piece) -> Piece {
        let other = [3, 2, 1, 0, 4, 6, 5]
        return switch piece {
        case .foot(let n): .foot(other[n])
        case .pole(let n): .pole(other[n])
        case .twigs(let n): .twigs(handfuls - 1 - n)
        }
    }

    /// What has left their hands by then. The twigs are all of one stick.
    static func laid(by now: Double) -> Stock {
        let gone = steps.filter { $0.at <= now }.map(\.what)
        return Stock(wood: gone.filter { if case .pole = $0 { true } else { $0 == .twigs(0) } }.count, stone: gone.filter { if case .foot = $0 { true } else { false } }.count)
    }

    /// What there is to hear of it, and when.
    static let noises: [(what: Noise, at: Double)] = steps.flatMap { step -> [(what: Noise, at: Double)] in
        let at = step.at + fall
        switch step.what {
        case .foot: return [(.clack, at)]
        case .pole(let n): return n < 4 ? [(.feed, at)] : [(.feed, at), (.cord, at + 0.05)]
        case .twigs(let n): return n == 0 || n == 2 ? [(.wood, at)] : []
        }
    }
}
