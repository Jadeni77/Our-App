import Foundation
import simd

/// How a trap is put together by somebody on one knee in front of it: two sticks after the other two, now with the one hand and now with the other, and the cord round all of that.
/// Then they lift the front of it with both of them, and the right one puts the last stick under there. It is taken apart the other way round.
///
/// **This is the only clock there is for it,** as `Racking` is for a rack: where a hand is (`Hands`), what there is in it, what leaves it and when that lands, and how far up the
/// cage is (`Traps`), when there is one less on their back and what there is to hear (`Errand`). All in seconds from when their hands have got to it, and in the space of the
/// trap: x is on their right, and z comes toward them.
enum Trapping {
    struct Step: Equatable {
        /// 0 is the right one. And which sticks of it those are: see `TrapKit.sticks`.
        let hand: Int, sticks: Range<Int>
        /// When it has got hold of them beside their knee, when they leave it, and where the palm is then.
        let has: Double, at: Double, palm: SIMD3<Float>
    }
    /// Two of them at a time, and the three that shut it at the top are the last. Each hand gets enough for two times whenever it is down there, and has longer for that way.
    static let steps: [Step] = {
        func at(_ n: Int) -> Double { 0.32 + 0.25 * Double(n) + 0.16 * Double(n / 4) }
        return (0...TrapKit.pairs).map { n in
            let hand = n % 2, side: Float = hand == 0 ? 1 : -1, first = n % 4 < 2 ? n : n - 2, sticks = 2 * n..<(n == TrapKit.pairs ? TrapKit.sticks.count : 2 * n + 2)
            return Step(hand: hand, sticks: sticks, has: first < 2 ? 0.03 + 0.25 * Double(hand) : (at(first - 2) + at(first)) / 2 + 0.01, at: at(n),
                        palm: SIMD3(side * (0.24 - 0.012 * Float(n)), TrapKit.sticks[2 * n].from.y + 0.07, 0.27 + 0.03 * side))
        }
    }()
    /// How long something takes from a hand to where it belongs, and how much later the next one leaves it.
    static let fall = 0.26, apart = 0.05
    /// When the cord is round it, when both hands are at the front of it, when they begin to lift that and when it is up; when the right hand has the last stick, when that is under
    /// there, and when the left one lets go.
    static let cord = 3.52, holds = 3.66, lifts = 3.74, up = 4.26, takes = 4.52, prop = 4.84, free = 5.14
    static let seconds = 5.20

    /// How far up it is by then. A little farther than in the end, until there is something under it.
    static func angle(at now: Double) -> Float {
        let over: Float = 1.07, lifted = Float(simd_smoothstep(lifts, up, now)) * over, down = Float(simd_smoothstep(prop + fall - 0.04, free, now))
        return TrapKit.open * (lifted + (1 - over) * down)
    }

    // MARK: - Their hands

    /// Where a hand is: with what is to be laid down the so many-eth time, or at one of these. What they have not laid down yet leans on their thigh.
    enum Place: Equatable { case step(Int), heap, edge, prop }
    /// One place after the other for each of them, and how long it stays there. Whenever it has nothing left it goes back beside their knee.
    static let ways: [[(from: Double, to: Double, place: Place)]] = (0...1).map { hand in
        var way: [(from: Double, to: Double, place: Place)] = [], has = -1.0
        for (n, step) in steps.enumerated() where step.hand == hand {
            if step.has != has { way.append((step.has - 0.02, step.has + 0.02, .heap)) }
            has = step.has
            way.append((step.at - 0.03, step.at + 0.05, .step(n)))
        }
        way.append((holds, hand == 0 ? up : free, .edge))
        if hand == 0 { way += [(takes - 0.02, takes + 0.02, .heap), (prop - 0.05, prop + 0.10, .prop)] }
        return way
    }
    /// Where the palm is there, by then.
    static func palm(_ place: Place, _ hand: Int, at now: Double) -> SIMD3<Float> {
        let side: Float = hand == 0 ? 1 : -1
        switch place {
        case .step(let n): return steps[n].palm
        case .heap: return SIMD3(side * 0.36, 0.30, 0.62)
        case .edge: return TrapKit.edge(angle(at: now), side * 0.20)
        case .prop: return simd_mix(TrapKit.prop.from, TrapKit.prop.to, SIMD3(repeating: 0.52))
        }
    }

    // MARK: - On their back, and to be heard

    /// So many of the sticks on their back they have got out of it by then: each of those is four of these.
    static func laid(by now: Double) -> Stock {
        let all = steps.filter { $0.has <= now }.map(\.sticks.count).reduce(0, +) + (takes <= now ? 1 : 0)
        return Stock(wood: (all + 3) / 4)
    }

    static let noises: [(what: Noise, at: Double)] = steps.map { (.feed, $0.at + fall) } + [(.cord, cord), (.wood, lifts + 0.06), (.feed, prop + fall)]
}
