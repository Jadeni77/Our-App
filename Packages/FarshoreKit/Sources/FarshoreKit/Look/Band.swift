import Foundation
import simd

/// A strip of cloth pulled tight round something, whatever shape that is.
///
/// Under a pull it goes straight across whatever is hollow. So what it lies on is not the thing
/// itself but the smallest shape without hollows that the thing fits into. That is worked out
/// for each row of the strip by itself, so that it lies flat on a shoulder too.
struct Band {
    /// What of the thing is under one point of the strip: some of its points, and how much of
    /// each. On somebody it is how the strip goes along with them.
    typealias Hold = [(point: Int, part: Float)]

    private(set) var mesh = MeshPack.Mesh()
    private(set) var holds: [Hold] = []

    /// Where each row of it is, of its width, how far up, of its thickness, and how much light
    /// gets there. Along both sides it is folded over and sewn down.
    private static let rows: [(across: Float, up: Float, shade: Float)] = [
        (-0.5, 0, 0.45), (-0.44, 1, 0.95), (-0.31, 1, 0.9), (-0.25, 0.5, 0.6), (0, 0.6, 1), (0.25, 0.5, 0.6), (0.31, 1, 0.9), (0.44, 1, 0.95), (0.5, 0, 0.45)]
    /// From one place on it to the next, in metres, and how many of them there are at least and
    /// at most.
    private static let step: Float = 0.012, places = 40...140
    /// What lies on something is not in it, however roughly either of them is drawn.
    private static let clear: Float = 0.003

    /// `nil` if the middle is not inside of anything, all the way across.
    ///
    /// - Parameters:
    ///   - middle: somewhere inside of the thing.
    ///   - axis: which way the strip is wide.
    ///   - tan: how much of the brown of a strap it has, and not of the pale cloth of a sack.
    init?(round points: [SIMD3<Float>], _ indices: [UInt32], middle: SIMD3<Float>, axis: SIMD3<Float>, wide: Float, thick: Float, tan: Float = 1) {
        let across = simd_normalize(axis), any: SIMD3<Float> = abs(across.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
        let u = simd_normalize(simd_cross(any, across)), v = simd_cross(across, u)
        let heights = points.map { simd_dot($0 - middle, across) }
        let near = Self.crossed(indices, heights, within: wide * 0.6)
        let hulls = Self.rows.map { row in
            // And over whatever is highest half way to the rows beside it.
            let cuts = [-0.07, 0, 0.07].flatMap { Self.cuts(points, near, heights, (row.across + $0) * wide) }
            return Self.hull(cuts.map { Corner(at: SIMD2(simd_dot($0.at - middle, u), simd_dot($0.at - middle, v)), hold: $0.hold) })
        }
        let around = min(max(Int(Self.length(of: hulls[hulls.count / 2]) / Self.step), Self.places.lowerBound), Self.places.upperBound), columns = around + 1
        for (row, hull) in zip(Self.rows, hulls) {
            guard let line = Self.line(along: hull, places: around) else { return nil }
            let shift = row.across * wide
            var along: Float = 0
            for k in 0..<columns {
                let (at, out, hold) = line[k % around]
                if k > 0 { along += simd_distance(line[k - 1].at, at) }
                let up = at + out * (Self.clear + thick * row.up)
                mesh.points.append(middle + across * shift + u * up.x + v * up.y)
                mesh.normals.append(u * out.x + v * out.y)
                mesh.uvs.append(SIMD2(shift, along) / PackKit.weave)
                mesh.extras.append(SIMD2(row.shade, tan))
                holds.append(hold)
            }
        }
        let n = UInt32(columns)
        for row in 0..<UInt32(Self.rows.count - 1) {
            for k in 0..<UInt32(around) {
                let a = row * n + k, b = a + 1, c = a + n, d = c + 1
                mesh.indices += [a, c, b, b, c, d]
            }
        }
        mesh.smooth(columns: columns, isClosed: true)
        mesh.faceOut()
    }

    // MARK: - The cut

    private struct Corner { let at: SIMD2<Float>, hold: Hold }

    /// Every triangle that comes that close to the middle of the strip.
    private static func crossed(_ indices: [UInt32], _ heights: [Float], within reach: Float) -> [UInt32] {
        var near: [UInt32] = []
        for i in stride(from: 0, to: indices.count - 2, by: 3) {
            let (a, b, c) = (heights[Int(indices[i])], heights[Int(indices[i + 1])], heights[Int(indices[i + 2])])
            if min(a, b, c) < reach, max(a, b, c) > -reach { near += indices[i...(i + 2)] }
        }
        return near
    }

    /// Where each of them goes through the plane that far from the middle.
    private static func cuts(_ points: [SIMD3<Float>], _ indices: [UInt32], _ heights: [Float], _ level: Float) -> [(at: SIMD3<Float>, hold: Hold)] {
        var cuts: [(at: SIMD3<Float>, hold: Hold)] = []
        for corner in stride(from: 0, to: indices.count - 2, by: 3) {
            for side in 0..<3 {
                let i = Int(indices[corner + side]), j = Int(indices[corner + (side + 1) % 3]), a = heights[i] - level, b = heights[j] - level
                guard (a > 0) != (b > 0) else { continue }
                let t = a / (a - b)
                cuts.append((simd_mix(points[i], points[j], SIMD3(repeating: t)), [(i, 1 - t), (j, t)]))
            }
        }
        return cuts
    }

    /// The outermost of them, once round to the left.
    private static func hull(_ corners: [Corner]) -> [Corner] {
        let sorted = corners.sorted { ($0.at.x, $0.at.y) < ($1.at.x, $1.at.y) }
        func half(_ corners: some Sequence<Corner>) -> [Corner] {
            var kept: [Corner] = []
            for next in corners {
                while kept.count > 1 {
                    let a = kept[kept.count - 1].at - kept[kept.count - 2].at, b = next.at - kept[kept.count - 2].at
                    if a.x * b.y - a.y * b.x > 1e-9 { break }
                    kept.removeLast()
                }
                kept.append(next)
            }
            return kept.dropLast()
        }
        return half(sorted) + half(sorted.reversed())
    }

    private static func length(of hull: [Corner]) -> Float {
        hull.indices.reduce(0) { $0 + simd_distance(hull[$1].at, hull[($1 + 1) % hull.count].at) }
    }

    /// Once round it in so many steps of the same length: where each is, which way is out
    /// there, and what of the thing that is.
    ///
    /// Cloth does not go round a corner as sharply as this does. So it is rounded off, and then
    /// moved out again as far as that has cut into the corner. What is beside the corner goes out
    /// with it, and further off always less: moved by itself, the corner would only be sharp
    /// again.
    private static func line(along hull: [Corner], places: Int) -> [(at: SIMD2<Float>, out: SIMD2<Float>, hold: Hold)]? {
        // With the middle to the left of every side of it.
        let isRound = hull.indices.allSatisfy { i in simd_cross(hull[i].at, hull[(i + 1) % hull.count].at).z > 0 }
        guard hull.count > 2, isRound, let start = ahead(of: hull) else { return nil }
        let step = length(of: hull) / Float(places)
        var (side, gone) = start, holds: [Hold] = [], line: [SIMD2<Float>] = []
        for _ in 0..<places {
            var (p, q) = (hull[side], hull[(side + 1) % hull.count]), long = simd_distance(p.at, q.at)
            while gone > long {
                gone -= long
                side = (side + 1) % hull.count
                (p, q) = (hull[side], hull[(side + 1) % hull.count])
                long = simd_distance(p.at, q.at)
            }
            let t = long > 0 ? gone / long : 0
            line.append(simd_mix(p.at, q.at, SIMD2(repeating: t)))
            holds.append(p.hold.map { ($0.point, $0.part * (1 - t)) } + q.hold.map { ($0.point, $0.part * t) })
            gone += step
        }
        func at(_ k: Int) -> Int { (k + places) % places }
        for _ in 0..<soft { line = line.indices.map { line[$0] / 2 + (line[at($0 - 1)] + line[at($0 + 1)]) / 4 } }
        let ways = line.indices.map { k in
            let way = line[at(k + 1)] - line[at(k - 1)]
            return simd_normalize(SIMD2(way.y, -way.x))
        }
        let cut = line.indices.map { k in hull.reduce(Float(0)) { max($0, simd_dot($1.at - line[k], ways[k])) } }
        var moved = line.indices.map { k in (-soft...soft).reduce(Float(0)) { max($0, cut[at(k + $1)]) } }
        for _ in 0..<soft { moved = moved.indices.map { moved[$0] / 2 + (moved[at($0 - 1)] + moved[at($0 + 1)]) / 4 } }
        return line.indices.map { (line[$0] + ways[$0] * moved[$0], ways[$0], holds[$0]) }
    }
    /// How many times every place is put half way between itself and those beside it, which is
    /// also how many places away that can still be felt.
    private static let soft = 4

    /// Where it is met by somebody walking out from the middle: which side of it, and how far
    /// along that. All the rows of a strip begin there, or it would be twisted.
    private static func ahead(of hull: [Corner]) -> (side: Int, gone: Float)? {
        for i in hull.indices {
            let p = hull[i].at, q = hull[(i + 1) % hull.count].at
            // To the right of the one and to the left of the other.
            guard p.y <= 0, q.y > 0 else { continue }
            return (i, simd_distance(p, q) * p.y / (p.y - q.y))
        }
        return nil
    }
}

extension MeshPack.Mesh {
    /// Normals for points that lie in rows of so many, each facing the same way as the one it
    /// has. If it is closed, the last of a row is the first of it again.
    mutating func smooth(columns: Int, isClosed: Bool) {
        let rows = points.count / columns, old = normals
        for row in 0..<rows {
            for k in 0..<columns {
                func point(_ row: Int, _ k: Int) -> SIMD3<Float> {
                    let k = isClosed ? (k + columns - 1) % (columns - 1) : min(max(k, 0), columns - 1)
                    return points[min(max(row, 0), rows - 1) * columns + k]
                }
                let along = point(row, k + 1) - point(row, k - 1), over = point(row + 1, k) - point(row - 1, k), n = simd_cross(along, over)
                guard simd_length(n) > 1e-12 else { continue }
                normals[row * columns + k] = simd_normalize(n) * (simd_dot(n, old[row * columns + k]) < 0 ? -1 : 1)
            }
        }
    }

    /// Every triangle turned so that it is seen from the side its corners face.
    mutating func faceOut() {
        for i in stride(from: 0, to: indices.count - 2, by: 3) {
            let (a, b, c) = (Int(indices[i]), Int(indices[i + 1]), Int(indices[i + 2]))
            let way = simd_cross(points[b] - points[a], points[c] - points[a])
            if simd_dot(way, normals[a] + normals[b] + normals[c]) < 0 { indices.swapAt(i + 1, i + 2) }
        }
    }
}
