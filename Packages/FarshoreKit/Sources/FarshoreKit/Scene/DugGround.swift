import Foundation
import simd

/// A chunk of ground that somebody has been at, on the finer grid of `Earthwork`: which of its squares are drawn from all of those points,
/// and what there is to know about each.
///
/// Only those are. All of the island at a quarter of a metre would be sixteen times as much to draw.
struct DugGround {
    private static let fine = Earthwork.fine
    /// How many points there are along one side of the chunk, and how many more on every side of it have a say in how it looks.
    static let side = ChunkGrid.cellsPerChunk * fine + 1, around = 6
    private static let across = side + 2 * around

    /// How much higher every point is than it was, whether somebody has been at it, and how high it is. That last is only known round the
    /// squares that are drawn finely.
    private let change: [Float], isTouched: [Bool], tall: [Float]
    /// Which squares of the island's own grid have such a point in them, or right beside them. There the light on the ground is still another.
    private let isDug: [Bool]

    /// `nil` if nobody has been anywhere near.
    init?(_ chunk: ChunkIndex, in terrain: Terrain) {
        // A step of the island's own grid has to be a metre, as it is on every island there is.
        guard !terrain.earth.plots.isEmpty, terrain.definition.cellSize == 1 else { return nil }
        let cells = ChunkGrid.cellsPerChunk, across = Self.across, fine = Self.fine
        let first = SIMD2(chunk.x, chunk.z) &* cells &* fine, beyond = (Self.around + fine - 1) / fine
        var change = [Float](), isTouched = [Bool](), isAny = false
        for z in -beyond..<cells + beyond + 1 {
            for x in -beyond..<cells + beyond + 1 {
                guard let plot = terrain.earth.plots[CellIndex(x: chunk.x * cells + x, z: chunk.z * cells + z)] else { continue }
                if !isAny { (change, isTouched, isAny) = ([Float](repeating: 0, count: across * across), [Bool](repeating: false, count: across * across), true) }
                for n in 0..<16 where plot[n] != Earthwork.untouched {
                    let i = x * fine + n % fine + Self.around, j = z * fine + n / fine + Self.around
                    guard i >= 0, j >= 0, i < across, j < across else { continue }
                    (change[j * across + i], isTouched[j * across + i]) = (Float(plot[n]) / 1000, true)
                }
            }
        }
        guard isAny else { return nil }
        var isDug = [Bool](repeating: false, count: cells * cells), low = SIMD2(cells, cells), high = SIMD2(-1, -1)
        for z in 0..<cells {
            for x in 0..<cells {
                let i = x * fine + Self.around - 1, j = z * fine + Self.around - 1
                guard (j...j + fine + 2).contains(where: { isTouched[($0 * across + i)...($0 * across + i + fine + 2)].contains(true) }) else { continue }
                isDug[z * cells + x] = true
                (low, high) = (pointwiseMin(low, SIMD2(x, z)), pointwiseMax(high, SIMD2(x, z)))
            }
        }
        guard high.x >= 0 else { return nil }
        var tall = change
        let from = low &* fine, to = (high &+ 1) &* fine &+ 2 * Self.around
        for j in from.y...to.y {
            for i in from.x...to.x {
                let x = Double(first.x + i - Self.around) / Double(fine), z = Double(first.y + j - Self.around) / Double(fine)
                tall[j * across + i] += Float(terrain.original(atX: x, z: z))
            }
        }
        (self.change, self.isTouched, self.tall, self.isDug) = (change, isTouched, tall, isDug)
    }

    /// Whether that square of the chunk is drawn finely.
    func isFine(_ x: Int, _ z: Int) -> Bool {
        let cells = ChunkGrid.cellsPerChunk
        return x >= 0 && z >= 0 && x < cells && z < cells && isDug[z * cells + x]
    }

    private func at(_ i: Int, _ j: Int) -> Int { (j + Self.around) * Self.across + i + Self.around }
    func isTouched(_ i: Int, _ j: Int) -> Bool { isTouched[at(i, j)] }
    func change(_ i: Int, _ j: Int) -> Float { change[at(i, j)] }

    /// How high the ground is at a point of the chunk, counted from its first one.
    func height(_ i: Int, _ j: Int) -> Float { tall[at(i, j)] }

    /// How much steeper it is there than it was: so much up for every metre along x, and along z.
    func tilt(_ i: Int, _ j: Int) -> SIMD2<Float> {
        SIMD2(change[at(i + 1, j)] - change[at(i - 1, j)], change[at(i, j + 1)] - change[at(i, j - 1)]) * Float(Self.fine) / 2
    }

    /// How much of the sky there is to see from there over the ground around it, 0 to 1. It is as much of the light of the sky as gets there.
    ///
    /// Not counted is what the hill takes away of it: ground that nobody has been at knows nothing of that either.
    /// - Parameter slope: how that goes up there, along x and along z.
    func sky(_ i: Int, _ j: Int, on slope: SIMD2<Float>) -> Float {
        let spot = at(i, j), here = tall[spot]
        var sum: Float = 0
        for (way, long) in Self.ways {
            let hill = simd_dot(slope, SIMD2(Float(way.x), Float(way.y))) / (long * Float(Self.fine)), on = way.y * Self.across + way.x
            var rise: Float = 0
            for k in Self.steps { rise = max(rise, (tall[spot + on * k] - here) / (long * Float(k)) - hill) }
            // Whatever is up to that angle over the horizon is ground, and what is low there gives the least light.
            sum += 1 / (1 + rise * rise)
        }
        return sum / Float(Self.ways.count)
    }
    /// The eight points round one, and how many metres off they are.
    private static let ways: [(way: SIMD2<Int>, long: Float)] = {
        let straight = 1 / Float(fine), aslant = straight * Float(2).squareRoot()
        return [(SIMD2(1, 0), straight), (SIMD2(1, 1), aslant), (SIMD2(0, 1), straight), (SIMD2(-1, 1), aslant),
                (SIMD2(-1, 0), straight), (SIMD2(-1, -1), aslant), (SIMD2(0, -1), straight), (SIMD2(1, -1), aslant)]
    }()
    private static let steps = [1, 2, 3, 5]
}
