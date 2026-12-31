import Foundation
import simd

/// What is known of something at some moments of a stroke. It goes smoothly from each of them to the next.
struct Course {
    private let stops: [(at: Float, what: [SIMD3<Float>])]
    /// Whether it goes on from the last one to the first one, round and round. Otherwise it stays as it is there.
    private let isRound: Bool

    init(isRound: Bool, _ stops: [(at: Float, what: [SIMD3<Float>])]) { (self.isRound, self.stops) = (isRound, stops) }

    func at(_ u: Float) -> [SIMD3<Float>] {
        let count = stops.count, last = stops.lastIndex { $0.at <= u } ?? 0, i = isRound ? last : min(last, count - 2)
        let near = (-1...2).map { (n: Int) -> (at: Float, what: [SIMD3<Float>]) in
            let next = i + n
            return stops[isRound ? (next + count) % count : min(max(next, 0), count - 1)]
        }
        let from = near[1].at, to = near[2].at > from ? near[2].at : 1, t = min(max((u - from) / (to - from), 0), 1)
        return near[1].what.indices.map { n in Self.through(near.map { $0.what[n] }, t) }
    }

    /// Smoothly from the second one to the third one.
    private static func through(_ all: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
        let (a, b, c, d) = (all[0], all[1], all[2], all[3])
        let once: SIMD3<Float> = c - a, early: SIMD3<Float> = a * 2 - b * 5, late: SIMD3<Float> = c * 4 - d
        let twice: SIMD3<Float> = early + late, across: SIMD3<Float> = (b - c) * 3, ends: SIMD3<Float> = d - a
        let thrice: SIMD3<Float> = across + ends
        let steep: SIMD3<Float> = thrice * t + twice
        let bent: SIMD3<Float> = steep * t + once
        return b + bent * (t / 2)
    }
}

/// On its way from one end of something to the other. It sets off, stops and turns round like something
/// that weighs something: never at once.
struct Slide {
    private(set) var at: Float
    private var speed: Float = 0

    init(at: Float = 0) { self.at = at }

    /// - Parameter long: how many seconds all of the way takes.
    mutating func go(to end: Float, in long: Double, on seconds: Double) {
        let push = 4 / Float(long * long), t = Float(seconds), left = end - at
        // No faster than it can still stop from.
        let fit = push * ((t * t + 2 * abs(left) / push).squareRoot() - t)
        speed += min(max((left < 0 ? -fit : fit) - speed, -push * t), push * t)
        at += speed * t
        if abs(end - at) < 1e-4, abs(speed) <= push * t { (at, speed) = (end, 0) }
    }
}

/// How far somebody has got with something that they swing with both hands, an axe at a tree or a spade in the ground: off their back, so many
/// strokes, and back where it was.
///
/// All of it goes from 0 to 1 and back in its own time, so that whatever they are asked for, and
/// whenever, they go on from where they are.
struct Strokes {
    /// When something happens in a stroke. It begins with the edge in the wood, or in the ground.
    struct Times {
        /// Where in it they begin the first one: with it up in front of them.
        let start: Double
        /// From when on they finish it if they are asked to stop, from when on it is as good as there and nobody holds it back any more, and how
        /// far after one they can stop.
        let committed, late, out: Double
        /// From when to when it goes on from where the last stroke went in to where the next one will. Not before it is out of there, and it is
        /// settled by the time that it comes down.
        let onward: (from: Float, to: Float)
        /// Seconds until it is in front of them, or on their back again.
        let draw: Double
    }
    let tool: Tool
    private let times: Times

    private var ways = (right: Slide(), left: Slide(), drawn: Slide(), body: Slide(), swing: Slide(), carried: Slide())
    /// How far each hand is on its way to it, how far it is on its way from their back to where they
    /// begin, and how much of the body is in it.
    var right: Float { ways.right.at }
    var left: Float { ways.left.at }
    var drawn: Float { ways.drawn.at }
    var body: Float { ways.body.at }
    /// How far they have it as they walk with it, 0 to 1.
    var carried: Float { ways.carried.at }
    private var isToGo = false
    /// Whether they can go somewhere else with it now.
    var isCarried: Bool { isToGo && !isLeaving && carried == 1 }
    /// How many strokes it has been. With a whole one the edge is in there.
    private(set) var beat: Double
    /// Whether it is on their back, or will be there next.
    private(set) var isLeaving = false
    /// What they have been asked for since.
    private var next: Tool?
    /// After which stroke they are done, and how long they have it in their hands then.
    private var last: Int?, pause = 0.0

    /// Seconds until a hand is on the handle, and beside them again, and until the body is in it.
    static let reach = 0.52, back = 0.58, lean = 0.60
    /// Whether they are off as soon as the one that is as good as there has hit.
    private var isOff = false

    init(_ tool: Tool) {
        self.tool = tool
        times = tool == .spade ? Digging.times : Chopping.times
        beat = times.start
    }

    /// How far they have gone on from where the last stroke went in to where the next one will.
    var onward: Float { beat < 1 ? 1 : simd_smoothstep(times.onward.from, times.onward.to, Float(beat - beat.rounded(.down))) }

    /// Whether it is anywhere but on their back.
    var isAtWork: Bool { !isLeaving || drawn > 0 || next != nil }
    var isOver: Bool { !isAtWork && max(right, left, body) == 0 }

    /// They have it in front of them already, and it goes onto their back.
    static func away(_ tool: Tool) -> Strokes {
        var strokes = Strokes(tool)
        (strokes.ways.right, strokes.ways.drawn, strokes.isLeaving) = (Slide(at: 1), Slide(at: 1), true)
        return strokes
    }

    /// That was the last one. A stroke that is on its way they finish.
    /// - Parameter seconds: how long they stay like that. What they are told last counts.
    mutating func finish(after seconds: Double) {
        if last != nil { pause = seconds }
        guard !isLeaving, last == nil else { return }
        let whole = Int(beat), isOnItsWay = ways.swing.at > 0 && beat - Double(whole) > times.committed
        if whole == 0, !isOnItsWay { return leave() }
        (last, pause) = (isOnItsWay ? whole + 1 : whole, seconds)
    }

    /// They are to go somewhere else with it, and to go on there: see `again`. A stroke that is on its way they finish.
    mutating func carry() {
        guard !isLeaving else { return }
        if last == nil { last = ways.swing.at > 0 && beat - beat.rounded(.down) > times.committed ? Int(beat) + 1 : Int(beat) }
        (isToGo, pause) = (true, .infinity)
    }

    /// Back where it was, from wherever it is. Only what is as good as in there still gets there.
    mutating func leave() {
        next = nil
        if ways.swing.at > 0.5, beat - beat.rounded(.down) > times.late { isOff = true } else { isLeaving = true }
    }

    /// Once more, with that one. It has to be on their back before they can take it from there, or another one.
    mutating func again(_ tool: Tool) {
        if tool != self.tool { leave() }
        if isLeaving || tool != self.tool { next = tool } else { (last, isOff, isToGo) = (nil, false, false) }
    }

    /// - Returns: whether they have just got hold of it, and whether it has just hit.
    mutating func go(on seconds: Double, rate: Double) -> (isThere: Bool, hasStruck: Bool) {
        // Another one is somewhere else, and their hand lets go of this one first.
        if isLeaving, let next, drawn == 0, next == tool || max(right, left, body) == 0 {
            let was = ways
            self = Strokes(next)
            ways = was
        }
        let hadIt = right == 1, whole = Int(beat), isDone = last.map { beat >= Double($0) + times.out } ?? false
        let letsGo = isLeaving && drawn == 0
        ways.right.go(to: letsGo ? 0 : 1, in: letsGo ? Self.back : Self.reach, on: seconds)
        if hadIt { ways.drawn.go(to: isLeaving ? 0 : 1, in: times.draw, on: seconds) }
        ways.left.go(to: !isLeaving && drawn > 0.25 ? 1 : 0, in: Self.reach, on: seconds)
        // They stand up straight for as long as it is on their back. Bent over backwards, they had the
        // stone in it.
        let isOff = isToGo && isDone && !isLeaving
        ways.body.go(to: !isLeaving && drawn > 0.1 && !isOff ? 1 : 0, in: Self.lean, on: seconds)
        ways.carried.go(to: isOff ? 1 : 0, in: Self.lean, on: seconds)
        ways.swing.go(to: !isLeaving && !isDone && drawn > 0.55 && carried < 0.4 ? 1 : 0, in: isLeaving ? 0.2 : 0.3, on: seconds)
        beat += seconds * rate * Double(ways.swing.at)
        if isDone, ways.swing.at == 0, !isLeaving {
            pause -= seconds
            if pause <= 0 { leave() }
        }
        let isThere = !hadIt && right == 1 && !isLeaving, hasStruck = Int(beat) > whole && !isLeaving
        if self.isOff, hasStruck { (isLeaving, self.isOff) = (true, false) }
        return (isThere, hasStruck)
    }
}
