import Foundation
import simd

/// What has been done to the ground since the island was made: how much lower or higher it is than it was.
///
/// **A grid of its own, four times as fine as the island's.** A hole that somebody digs with a spade is hardly wider than one step of
/// that, and on it would be a dent with four corners. It lies on top of the island and is not in it, because where things grow and live
/// is worked out from how the island was made, and would move with every stroke of a spade.
public struct Earthwork: Sendable, Equatable {
    /// How many points there are to a metre.
    static let fine = 4
    /// One square metre of it, as it is kept: how many millimetres each of its points is higher than it was, along x first. The points on
    /// its far edges are its neighbours'.
    typealias Plot = SIMD16<Int16>
    /// What is there for a point that nobody has touched. One that has been filled up again to where it was is something else: nothing
    /// grows on it.
    static let untouched = Int16.min
    /// So many millimetres lower or higher than it was nobody ever makes it. What says so is broken.
    static let most = 2_000
    /// Where more than so much of the ground is `bare`, nothing is left of what grew there.
    static let torn = 0.3

    /// Every square metre that somebody has been at.
    private(set) var plots: [CellIndex: Plot] = [:]
    /// All of them are between those two. How high the ground is gets asked for thousands of times in a picture, and most of that is about places
    /// where nobody has ever dug: there is nothing to be looked up for those.
    private var low = SIMD2(Int.max, Int.max), high = SIMD2(Int.min, Int.min)

    init(_ plots: [CellIndex: Plot] = [:]) {
        self.plots = plots.filter { $0.value != Self.none }
        for cell in self.plots.keys { reach(cell) }
    }
    private mutating func reach(_ cell: CellIndex) {
        let at = SIMD2(cell.x, cell.z)
        (low, high) = (SIMD2(min(low.x, at.x), min(low.y, at.y)), SIMD2(max(high.x, at.x), max(high.y, at.y)))
    }
    public static func == (a: Earthwork, b: Earthwork) -> Bool { a.plots == b.plots }
    private static let none = Plot(repeating: untouched)

    private static func home(_ i: Int, _ j: Int) -> (plot: CellIndex, at: Int) {
        (CellIndex(x: i >> 2, z: j >> 2), (j & 3) * fine + (i & 3))
    }

    /// How many metres higher the point is that is so many quarters of a metre along x and z. `nil` if nobody has touched it.
    subscript(i: Int, j: Int) -> Double? {
        get {
            let home = Self.home(i, j)
            guard let much = plots[home.plot]?[home.at], much != Self.untouched else { return nil }
            return Double(much) / 1000
        }
        set {
            let home = Self.home(i, j)
            var plot = plots[home.plot] ?? Self.none
            plot[home.at] = newValue.map { Int16(min(max(($0 * 1000).rounded(), -32_767), 32_767)) } ?? Self.untouched
            plots[home.plot] = plot == Self.none ? nil : plot
            reach(home.plot)
        }
    }

    /// How many metres higher the ground is there than it was.
    public func change(atX x: Double, z: Double) -> Double { between(x, z) { Double($0) / 1000 } }

    /// How much of the ground there somebody has been at, 0 to 1.
    public func bare(atX x: Double, z: Double) -> Double { between(x, z) { _ in 1 } }

    /// Whether nothing is left there of what grew.
    func isTorn(atX x: Double, z: Double) -> Bool { bare(atX: x, z: z) > Self.torn }

    /// What the four points round a place have in common, each as much as it is near. One that nobody has touched counts for nothing.
    private func between(_ x: Double, _ z: Double, _ worth: (Int16) -> Double) -> Double {
        guard !plots.isEmpty else { return 0 }
        let u = x * Double(Self.fine), v = z * Double(Self.fine), i = Int(u.rounded(.down)), j = Int(v.rounded(.down)), first = Self.home(i, j)
        // The points beyond it may be the next one's.
        guard first.plot.x >= low.x - 1, first.plot.x <= high.x, first.plot.z >= low.y - 1, first.plot.z <= high.y else { return 0 }
        let across = u - Double(i), along = v - Double(j), plot = plots[first.plot]
        func at(_ aside: Int, _ on: Int) -> Double {
            let home = Self.home(i + aside, j + on)
            guard let much = (home.plot == first.plot ? plot : plots[home.plot])?[home.at], much != Self.untouched else { return 0 }
            return worth(much)
        }
        let near = at(0, 0) * (1 - across) + at(1, 0) * across, far = at(0, 1) * (1 - across) + at(1, 1) * across
        return near * (1 - along) + far * along
    }

    /// Which square metres are not as they are in the other one.
    func changed(from other: Earthwork) -> Set<CellIndex> {
        var cells = Set(plots.keys.filter { plots[$0] != other.plots[$0] })
        for cell in other.plots.keys where plots[cell] == nil { cells.insert(cell) }
        return cells
    }
}
