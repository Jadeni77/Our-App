import Foundation
import simd

/// A slim tree as something that an axe can be put to: the notch in it, the stump, and the logs that
/// come of it.
///
/// **All of it is cut out of the tree that stands there**, with planes, and closed again where it was
/// cut. So whatever is left has its bark, its bends and its knots.
///
/// Everything here is in the tree's own space, and as big as in its file: its foot is at the origin, and
/// y goes up it.
struct Timber {
    typealias Mesh = MeshPack.Mesh

    /// Which picture is wood that was cut just now, and how much of a tree all of that picture shows.
    static let pale = 7
    fileprivate static let tile: Float = 0.17

    /// Whatever is on the side that it looks to is above it.
    struct Plane {
        let at: SIMD3<Float>, up: SIMD3<Float>
        init(at: SIMD3<Float>, up: SIMD3<Float>) { (self.at, self.up) = (at, simd_normalize(up)) }
        func height(of point: SIMD3<Float>) -> Float { simd_dot(point - at, up) }
    }

    /// What there is to be seen where it is cut: the rings, right across it, or the grain, that way.
    enum Face { case rings, grain(SIMD3<Float>) }

    /// The trunk with every branch that grows out of it, and its twigs, each a thing of its own.
    let wood: Mesh, twigs: Mesh
    /// Where the middle of the trunk is, from the foot up, and how far it is from there to the bark.
    private let line: [(at: SIMD3<Float>, thick: Float)]
    private static let step: Float = 0.05
    /// So far up it is a trunk. Above that there are only branches.
    static let top = Float(FellingRules.trunk)
    private static let up = SIMD3<Float>(0, 1, 0)

    init?(_ pack: MeshPack) {
        guard let pieces = pack.mesh("tall-wood")?.pieces(), let trunk = pieces.first else { return nil }
        // Its foot is open, and in the ground, and so are two holes where a twig was.
        let wood = trunk.closed()
        self.wood = wood
        twigs = pieces.dropFirst().reduce(into: Mesh()) { $0.add($1, matrix_identity_float4x4) }
        line = (1...Int(Self.top / Self.step)).compactMap { n in
            wood.outlines(by: Plane(at: SIMD3(0, Float(n) * Self.step, 0), up: Self.up)).map { Self.middle(of: $0, from: Self.up) }.max { $0.thick < $1.thick }
        }
        guard line.count == Int(Self.top / Self.step) else { return nil }
    }

    /// The middle of an outline, and how thick something round is that has as much in it.
    /// - Parameter up: which way it is seen from.
    private static func middle(of outline: [SIMD3<Float>], from up: SIMD3<Float>) -> (at: SIMD3<Float>, thick: Float) {
        guard let first = outline.first else { return (.zero, 0) }
        var area: Float = 0, at = SIMD3<Float>.zero
        let next: [SIMD3<Float>] = outline.dropFirst() + [first]
        for (a, b) in zip(outline, next) {
            let part = simd_dot(simd_cross(a - first, b - first), up)
            let sum: SIMD3<Float> = a + b + first
            area += part / 2
            at += sum * (part / 6)
        }
        return (at / area, (abs(area) / .pi).squareRoot())
    }

    func middle(at y: Float) -> SIMD3<Float> { along(y).at }
    func radius(at y: Float) -> Float { along(y).thick }

    private func along(_ y: Float) -> (at: SIMD3<Float>, thick: Float) {
        let n = min(max(y / Self.step - 1, 0), Float(line.count - 1)), i = min(Int(n), line.count - 2), t = n - Float(i)
        return (simd_mix(line[i].at, line[i + 1].at, SIMD3(repeating: t)), line[i].thick + (line[i + 1].thick - line[i].thick) * t)
    }

    /// How far it is from the middle to the bark, that way.
    func bark(at y: Float, toward way: SIMD3<Float>) -> Float {
        let from = middle(at: y), side = SIMD3(-way.z, 0, way.x)
        var far: Float = 0
        for outline in wood.outlines(by: Plane(at: from, up: Self.up)) {
            for (a, b) in zip(outline, outline.dropFirst() + outline.prefix(1)) {
                let s = simd_dot(a - from, side), t = simd_dot(b - from, side)
                guard (s >= 0) != (t >= 0) else { continue }
                let out = simd_dot(simd_mix(a, b, SIMD3(repeating: s / (s - t))) - from, way)
                // A branch beside it is none of it.
                if out < radius(at: y) * 1.6 { far = max(far, out) }
            }
        }
        return far > 0 ? far : radius(at: y)
    }

    // MARK: - The notch

    /// What an axe has taken out of one side of it: from the bark to a line across the trunk.
    struct Notch {
        /// Which way it goes in. It is level.
        let way: SIMD3<Float>
        /// The middle of the line where it ends, and how far in that is.
        let tip: SIMD3<Float>, depth: Float
        /// Below the one and above the other there is wood.
        let floor: Plane, roof: Plane
        /// Where the roof comes out of the bark. The next stroke goes in above that.
        let rim: SIMD3<Float>

        /// Where the edge of the axe is that has cut the roof, so far in from the bark. After the first
        /// stroke that is almost all there is.
        func hit(deep: Float) -> SIMD3<Float> { rim + (way - SIMD3(0, Chopping.steep, 0)) * min(deep, depth * 0.8) }
    }

    /// How much of its thickness an axe goes through before the rest of it breaks.
    private static let through: Float = 0.62
    /// How much the floor of a notch goes up on the way in. So whoever stands in front of it sees it.
    private static let rise: Float = 0.14

    /// - Parameters:
    ///   - way: which way they strike, seen from above.
    ///   - y: how high up the floor of it is at the bark.
    ///   - share: how much of it is done, 0 to 1.
    func notch(from way: SIMD3<Float>, at y: Float, done share: Float) -> Notch {
        let way = simd_normalize(SIMD3(way.x, 0, way.z)), near = bark(at: y, toward: -way), depth = (near + bark(at: y, toward: way)) * Self.through * share
        let foot = middle(at: y) - way * near, tip = foot + way * depth + Self.up * (depth * Self.rise)
        return Notch(way: way, tip: tip, depth: depth, floor: Plane(at: tip, up: Self.up - way * Self.rise), roof: Plane(at: tip, up: Self.up + way * Chopping.steep),
                     rim: foot + Self.up * (depth * (Self.rise + Chopping.steep)))
    }

    /// What is left with a notch in it. Every part is whole.
    func notched(_ wood: [Mesh], _ notch: Notch) -> [Mesh] {
        wood.flatMap { part -> [Mesh] in
            let (over, foot) = part.cut(by: notch.floor, .grain(notch.way))
            return [foot, over.cut(by: notch.roof, .grain(notch.way - Self.up * Chopping.steep)).above].filter { !$0.indices.isEmpty }
        }
    }

    // MARK: - Down

    /// A tree that has broken: what stays, what comes down, and what that is in the end. `rest` are the
    /// branches.
    struct Felled { let notch: Notch, stump: Mesh, stem: Mesh, logs: [Log], rest: Mesh }

    /// - Parameters:
    ///   - wood: what was there before that notch.
    ///   - size: how many times as big it is as in its file.
    ///   - least: how many logs there are in it in any case: see `FelledTree.logs`.
    func fell(_ wood: [Mesh], behind notch: Notch, size: Float, atLeast least: Int = 0) -> Felled {
        let (stump, stem) = felled(wood, notch), (logs, rest) = logs(of: stem, above: notch, count: max(logs(above: notch, size: size), least))
        return Felled(notch: notch, stump: stump, stem: stem, logs: logs, rest: rest)
    }

    /// How steeply it breaks behind the notch: the last of it is torn, and longer on the far side.
    private static let torn: Float = 0.7

    /// What stays and what comes down, once it has broken behind that notch.
    /// - Parameter wood: what was there before it.
    func felled(_ wood: [Mesh], _ notch: Notch) -> (stump: Mesh, stem: Mesh) {
        var stump = Mesh(), stem = Mesh()
        let torn = Plane(at: notch.tip, up: Self.up - notch.way * Self.torn), same = matrix_identity_float4x4
        for (n, part) in notched(wood, notch).enumerated() {
            let (over, under) = part.cut(by: torn, .grain(Self.up))
            // The part below the notch ends below the notch.
            let isFoot = part.points.allSatisfy { notch.floor.height(of: $0) < 1e-4 }
            stump.add(isFoot ? part : under, same)
            guard !isFoot else { continue }
            stem.add(over, same)
            for outline in part.outlines(by: torn) where outline.count > 6 {
                let across = simd_cross(Self.up, notch.way)
                stump.add(Self.splinters(in: outline, by: torn, Self.up, across: across, seed: UInt64(n)), same)
                stem.add(Self.splinters(in: outline, by: torn, -Self.up, across: across, seed: UInt64(n) + 7), same)
            }
        }
        return (stump, stem)
    }

    /// Wood that was torn along its grain: what still stands up there, in flat pieces beside each other.
    /// - Parameter across: which way the notch ends. They are as wide as that goes.
    private static func splinters(in outline: [SIMD3<Float>], by torn: Plane, _ way: SIMD3<Float>, across: SIMD3<Float>, seed: UInt64) -> Mesh {
        var random = SeededRandom(seed: 0x5911 &+ seed), mesh = Mesh()
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let middle = middle(of: outline, from: up).at, count = 24
        // Four corners at the foot of each, and an edge on top that goes up or down.
        let faces = [[0, 1, 4], [2, 3, 5], [1, 2, 5], [1, 5, 4], [3, 0, 4], [3, 4, 5], [0, 2, 1], [0, 3, 2]]
        for n in 0..<count {
            // Somewhere between the middle and the bark, all the way round, and the longest at the bark.
            let edge = outline[(n * outline.count / count + Int(between(0, 2))) % outline.count], share = between(0.1, 1).squareRoot() * 0.93, foot = simd_mix(middle, edge, SIMD3(repeating: share))
            let long = between(0.005, 0.018) + (n % 3 == 0 ? between(0.01, 0.034) * share : 0), wide = between(0.004, 0.011), thick = between(0.0012, 0.0028), shade = between(0.7, 1) - 0.03
            let turned = simd_quatf(angle: between(-0.35, 0.35), axis: up)
            let x: SIMD3<Float> = turned.act(across) * wide, z: SIMD3<Float> = turned.act(simd_cross(across, up)) * thick
            let lean: SIMD3<Float> = z * between(-1.5, 1.5) + x * between(-0.2, 0.2)
            /// Across the slope that it stands on, and a little way into that.
            func low(_ out: SIMD3<Float>) -> SIMD3<Float> { foot + out - up * (torn.height(of: foot + out) / torn.up.y) - way * 0.002 }
            let grain = SIMD2<Float>(between(0, 1), between(0, 1)), up0: SIMD3<Float> = way * (long * between(0.15, 1)), up1: SIMD3<Float> = way * (long * between(0.15, 1))
            var corners: [SIMD3<Float>] = [low(x + z), low(x - z), low(-x - z), low(-x + z)]
            corners.append(foot + lean + x * 0.8 + up0)
            corners.append(foot + lean - x * 0.8 + up1)
            let sides = faces.map { $0.map { corners[$0] } }
            // Pointing down it is the other way round.
            let isOut = sides.reduce(Float(0)) { $0 + simd_dot($1[0] - foot, simd_cross($1[1] - foot, $1[2] - foot)) } > 0
            for face in sides {
                let flat = simd_cross(face[1] - face[0], face[2] - face[0]), start = UInt32(mesh.points.count)
                for corner in isOut ? face : [face[0], face[2], face[1]] {
                    mesh.points.append(corner)
                    mesh.normals.append(simd_normalize(isOut ? flat : -flat))
                    mesh.uvs.append(grain + SIMD2(simd_dot(corner - foot, across), corner.y - foot.y) / tile)
                    mesh.extras.append(SIMD2(shade + 2 * Float(pale), 0))
                }
                mesh.indices += [start, start + 1, start + 2]
            }
        }
        return mesh
    }

    // MARK: - Logs

    struct Log {
        /// It lies along x, with its thicker end toward −x, and its middle is at the origin.
        let wood: Mesh
        /// Where it was in the tree.
        let lie: simd_float4x4
        /// From end to end, and from the middle to the bark.
        let long: Float, thick: Float

        /// Down the middle of it, for whoever takes hold of it: it is bent, and thinner toward one end.
        /// - Parameter size: how many times as big as this it is.
        func load(_ size: Float) -> Carrying.Load {
            let along = SIMD3<Float>(1, 0, 0), whole = long * 0.94
            /// All round it, and its middle, so much of the way from the one end to the other.
            func cut(_ part: Float) -> (outline: [SIMD3<Float>], middle: (at: SIMD3<Float>, thick: Float))? {
                wood.outlines(by: Plane(at: along * ((part - 0.5) * whole), up: along)).map { ($0, Timber.middle(of: $0, from: along)) }.max { $0.1.thick < $1.1.thick }
            }
            let line = (0...12).compactMap { cut(Float($0) / 12)?.middle }, round = Carrying.Load(line: line, bark: [], size: 1, half: long / 2)
            // As close together as it takes for a hand: there may be the stump of a branch between two of the others.
            let count = max(Int(whole * size / 0.04), 1)
            let bark = (0...count).compactMap { n -> [Float]? in
                let part = Float(n) / Float(count)
                return cut(part).map { Self.round($0.outline, round.at((part - 0.5) * whole)) }
            }
            return Carrying.Load(line: line, bark: bark, size: size, half: long * size / 2)
        }

        /// How far an outline is from there, all the way round from +y toward +z.
        private static func round(_ outline: [SIMD3<Float>], _ middle: (at: SIMD3<Float>, thick: Float)) -> [Float] {
            let corners = outline.map { SIMD2($0.y - middle.at.y, $0.z - middle.at.z) }, next = corners.dropFirst() + corners.prefix(1), sides = 32
            return (0..<sides).map { n in
                let turn = Float(n) / Float(sides) * 2 * .pi, way = SIMD2(cos(turn), sin(turn))
                func side(_ p: SIMD2<Float>) -> Float { way.x * p.y - way.y * p.x }
                // Where a line that way goes through it, as far out as it does.
                let far = zip(corners, next).compactMap { a, b -> Float? in
                    let (from, to) = (side(a), side(b))
                    guard (from < 0) != (to < 0) else { return nil }
                    let at = simd_dot(a + (b - a) * (from / (from - to)), way)
                    return at > 0 ? at : nil
                }
                return far.max() ?? middle.thick
            }
        }
    }

    /// How long a log is, in metres, or as nearly as it can be.
    private static let log: Float = 1.6

    /// How far up the trunk each cut is, so many logs of the same length, from where it broke.
    private func cuts(above notch: Notch, count: Int) -> [Float] {
        let ys = Array(stride(from: notch.tip.y, to: Self.top, by: 0.01)) + [Self.top]
        var far: [Float] = [0]
        for (a, b) in zip(ys, ys.dropFirst()) { far.append(far.last! + simd_distance(middle(at: a), middle(at: b))) }
        return (0...count).map { n in ys[far.firstIndex { $0 >= far.last! * Float(n) / Float(count) - 1e-6 } ?? ys.count - 1] }
    }

    /// How many logs there are in a tree that is so many times as big as in its file.
    func logs(above notch: Notch, size: Float) -> Int {
        let ends = cuts(above: notch, count: 8), long = zip(ends, ends.dropFirst()).reduce(Float(0)) { $0 + simd_distance(middle(at: $1.0), middle(at: $1.1)) }
        return max(Int((long * size / Self.log).rounded()), 1)
    }

    /// The trunk that came down, in logs, the thickest first, and every branch that was on it.
    func logs(of stem: Mesh, above notch: Notch, count: Int) -> (logs: [Log], rest: Mesh) {
        let ends = cuts(above: notch, count: count)
        var rest = Mesh()
        func drop(_ part: Mesh) { rest.add(part, matrix_identity_float4x4) }
        let logs = zip(ends, ends.dropFirst()).enumerated().compactMap { n, span -> Log? in
            let (low, high) = span
            /// Straight across the trunk there.
            func across(_ y: Float) -> Plane { Plane(at: middle(at: y), up: middle(at: y + 0.05) - middle(at: y - 0.05)) }
            // Where it broke it is cut already.
            let (over, under) = stem.cut(by: across(high), .rings)
            if n == count - 1 { drop(over) }
            let part = n > 0 ? under.cut(by: across(low), .rings).above : under
            let ys = (0...16).map { n -> Float in low + (high - low) * Float(n) / 16 }, line = ys.map(along)
            /// The middle of the trunk where that is nearest to it.
            func nearest(_ point: SIMD3<Float>) -> (at: SIMD3<Float>, thick: Float) { line.min { simd_distance_squared($0.at, point) < simd_distance_squared($1.at, point) }! }
            /// How far out that is, of how far the bark is.
            func out(_ point: SIMD3<Float>) -> Float { let on = nearest(point); return simd_distance(on.at, point) / on.thick }
            // Whatever else went through there is not the trunk.
            var parts = part.pieces()
            let much: [Int] = parts.map { part in part.points.reduce(0) { out($1) < 1.3 ? $0 + 1 : $0 } }
            guard let most = much.max(), let trunk = much.firstIndex(of: most) else { return nil }
            var log = parts.remove(at: trunk)
            parts.forEach(drop)
            // Every branch off it, close to the bark, from the longest to the shortest.
            for _ in 0..<12 {
                guard let far = log.points.max(by: { out($0) < out($1) }), out(far) > 1.45 else { break }
                let on = nearest(far), axis = simd_normalize(line.last!.at - line[0].at), way = far - on.at, side = way - axis * simd_dot(way, axis)
                let (off, left) = log.cut(by: Plane(at: on.at + simd_normalize(side) * on.thick * 1.16, up: side), .rings)
                log = left
                // It is bent, and where it bends that way there is some of the trunk beyond the plane, too.
                for piece in off.pieces() {
                    if piece.points.allSatisfy({ out($0) < 1.45 }) { log.add(piece, matrix_identity_float4x4) } else { drop(piece) }
                }
            }
            let axis = simd_normalize(line.last!.at - line[0].at), half = (line.last!.at + line[0].at) / 2, mean = line.reduce(.zero) { $0 + $1.at } / Float(line.count)
            let at = mean + axis * simd_dot(half - mean, axis), side = simd_normalize(simd_cross(axis, SIMD3(0.3, 0.2, 1)))
            let lie = simd_float4x4(SIMD4(axis, 0), SIMD4(side, 0), SIMD4(simd_cross(axis, side), 0), SIMD4(at, 1))
            var own = Mesh()
            own.add(log, lie.inverse)
            return Log(wood: own, lie: lie, long: simd_distance(line.last!.at, line[0].at), thick: line.reduce(0) { $0 + $1.thick } / Float(line.count))
        }
        return (logs, rest)
    }
}

// MARK: - Cutting

extension MeshPack.Mesh {
    /// A corner that was not there before.
    private struct Corner { let point: SIMD3<Float>, normal: SIMD3<Float>, uv: SIMD2<Float>, extra: SIMD2<Float> }

    /// Some of the triangles of another mesh, with only those corners that they need.
    private struct Part {
        private(set) var mesh = MeshPack.Mesh()
        private var own: [Int32]
        init(of whole: MeshPack.Mesh) { own = Array(repeating: -1, count: whole.points.count) }

        mutating func add(_ i: Int, of whole: MeshPack.Mesh) {
            if own[i] < 0 {
                own[i] = Int32(mesh.points.count)
                push(Corner(point: whole.points[i], normal: whole.normals[i], uv: whole.uvs[i], extra: whole.extras[i]))
            }
            mesh.indices.append(UInt32(own[i]))
        }
        mutating func add(_ corner: Corner) {
            mesh.indices.append(UInt32(mesh.points.count))
            push(corner)
        }
        mutating func push(_ corner: Corner) {
            mesh.points.append(corner.point)
            mesh.normals.append(corner.normal)
            mesh.uvs.append(corner.uv)
            mesh.extras.append(corner.extra)
        }
    }

    /// Both parts of it, each closed where it was cut, if there is anything to see there.
    func cut(by plane: Timber.Plane, _ face: Timber.Face?) -> (above: Self, below: Self) {
        let heights = points.map(plane.height)
        if !heights.contains(where: { $0 < 0 }) { return (self, Self()) }
        if !heights.contains(where: { $0 >= 0 }) { return (Self(), self) }
        var above = Part(of: self), below = Part(of: self), rim: [(from: Corner, to: Corner)] = []
        for i in stride(from: 0, to: indices.count, by: 3) {
            let t = (Int(indices[i]), Int(indices[i + 1]), Int(indices[i + 2])), isUp = (heights[t.0] >= 0, heights[t.1] >= 0, heights[t.2] >= 0)
            if isUp.0 == isUp.1, isUp.1 == isUp.2 {
                if isUp.0 { [t.0, t.1, t.2].forEach { above.add($0, of: self) } } else { [t.0, t.1, t.2].forEach { below.add($0, of: self) } }
                continue
            }
            // One corner is on its side alone. From that one round to the other two.
            let (a, b, c) = isUp.1 == isUp.2 ? t : isUp.2 == isUp.0 ? (t.1, t.2, t.0) : (t.2, t.0, t.1), p = crossing(a, b, heights), q = crossing(a, c, heights)
            func split(_ one: inout Part, _ two: inout Part) {
                one.add(a, of: self); one.add(p); one.add(q)
                two.add(p); two.add(b, of: self); two.add(c, of: self)
                two.add(p); two.add(c, of: self); two.add(q)
            }
            if heights[a] >= 0 { split(&above, &below) } else { split(&below, &above) }
            // The way round as the part above is closed.
            if p.point != q.point { rim.append(heights[a] >= 0 ? (q, p) : (p, q)) }
        }
        if let face {
            for loop in Self.loops(rim) {
                Self.close(&above, loop, -plane.up, face)
                Self.close(&below, loop.reversed(), plane.up, face)
            }
        }
        return (above.mesh, below.mesh)
    }

    /// Round everything that such a cut goes through.
    func outlines(by plane: Timber.Plane) -> [[SIMD3<Float>]] {
        let heights = points.map(plane.height)
        var rim: [(from: Corner, to: Corner)] = []
        for i in stride(from: 0, to: indices.count, by: 3) {
            let t = (Int(indices[i]), Int(indices[i + 1]), Int(indices[i + 2])), isUp = (heights[t.0] >= 0, heights[t.1] >= 0, heights[t.2] >= 0)
            if isUp.0 == isUp.1, isUp.1 == isUp.2 { continue }
            let (a, b, c) = isUp.1 == isUp.2 ? t : isUp.2 == isUp.0 ? (t.1, t.2, t.0) : (t.2, t.0, t.1), p = crossing(a, b, heights), q = crossing(a, c, heights)
            if p.point != q.point { rim.append(heights[a] >= 0 ? (q, p) : (p, q)) }
        }
        return Self.loops(rim).map { $0.map(\.point) }
    }

    /// Where the way from one corner to another goes through the plane. It is counted from the same end
    /// whichever way round that is asked, or two faces that share an edge would have it in two places.
    private func crossing(_ i: Int, _ j: Int, _ heights: [Float]) -> Corner {
        let p = points[i], q = points[j], isFirst = p.x != q.x ? p.x < q.x : p.y != q.y ? p.y < q.y : p.z < q.z
        let (a, b) = isFirst ? (i, j) : (j, i), t = heights[a] / (heights[a] - heights[b])
        let at = heights[b] == 0 ? points[b] : points[a] + (points[b] - points[a]) * t
        return Corner(point: at, normal: simd_normalize(normals[a] + (normals[b] - normals[a]) * t), uv: uvs[a] + (uvs[b] - uvs[a]) * t, extra: extras[a] + (extras[b] - extras[a]) * t)
    }

    /// Those one after the other, each round one opening.
    private static func loops(_ rim: [(from: Corner, to: Corner)]) -> [[Corner]] {
        var at: [SIMD3<Float>: [Int]] = [:], used = Array(repeating: false, count: rim.count), loops: [[Corner]] = []
        for (i, edge) in rim.enumerated() { at[edge.from.point, default: []].append(i) }
        for start in rim.indices where !used[start] {
            var loop: [Corner] = [], next: Int? = start
            while let i = next {
                used[i] = true
                loop.append(rim[i].from)
                next = at[rim[i].to.point]?.first { !used[$0] }
            }
            if loop.count > 2 { loops.append(loop) }
        }
        return loops
    }

    /// Puts a face on an opening.
    /// - Parameter way: where that looks. Seen from there the loop goes round to the left.
    private static func close(_ part: inout Part, _ loop: [Corner], _ way: SIMD3<Float>, _ face: Timber.Face) {
        let x = simd_normalize(simd_cross(abs(way.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0), way)), y = simd_cross(way, x)
        let flat = loop.map { SIMD2(simd_dot($0.point, x), simd_dot($0.point, y)) }, next = { (i: Int) in (i + 1) % flat.count }
        func side(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
        var area: Float = 0, middle = SIMD2<Float>.zero
        for i in flat.indices {
            let part = side(flat[i] - flat[0], flat[next(i)] - flat[0]) / 2
            area += part
            middle += (flat[i] + flat[next(i)] + flat[0]) / 3 * part
        }
        middle = abs(area) > 1e-12 ? middle / area : flat[0]
        let sway = loop.reduce(0) { $0 + $1.extra.y } / Float(loop.count), depth = simd_dot(loop[0].point, way), sheet = 2 * Float(Timber.pale)
        /// A corner of the face: where it is of the way from the middle to that one.
        func corner(_ i: Int, _ share: Float, _ uv: SIMD2<Float>) -> Corner {
            let at = middle + (flat[i] - middle) * share
            return Corner(point: share == 1 ? loop[i].point : x * at.x + y * at.y + way * depth, normal: way, uv: uv, extra: SIMD2((share == 1 ? 0 : 0.97) + sheet, sway + (loop[i].extra.y - sway) * share))
        }
        /// From the middle to where the bark begins, which is dark, and from there to the outside of it.
        func fan(_ i: Int, _ uv: (Float, Int) -> SIMD2<Float>) {
            let k = next(i), a = (corner(i, 0.93, uv(0.93, i)), corner(i, 1, uv(1, i))), b = (corner(k, 0.93, uv(0.93, i + 1)), corner(k, 1, uv(1, i + 1)))
            for each in [corner(i, 0, uv(0, i)), a.0, b.0, a.0, a.1, b.1, a.0, b.1, b.0] { part.add(each) }
        }
        let isRound = flat.indices.allSatisfy { side(flat[$0] - middle, flat[next($0)] - middle) > 0 }
        if isRound, case .rings = face {
            // Grain that goes along the picture goes round the middle here.
            let thick = (area / .pi).squareRoot(), round = max((2 * .pi * thick / Timber.tile).rounded(), 1)
            var angles = [atan2(flat[0].y - middle.y, flat[0].x - middle.x)]
            for i in flat.indices {
                let a = flat[i] - middle, b = flat[next(i)] - middle
                angles.append(angles[i] + atan2(side(a, b), simd_dot(a, b)))
            }
            for i in flat.indices {
                fan(i) { share, k in SIMD2(share * thick / Timber.tile, (share == 0 ? (angles[i] + angles[i + 1]) / 2 : angles[k]) / (2 * .pi) * round) }
            }
            return
        }
        // Flat: along the grain, or for something with such an outline as it comes.
        var grain = y
        if case .grain(let along) = face { grain = along }
        let v = simd_normalize(SIMD2(simd_dot(grain, x), simd_dot(grain, y)) + SIMD2(0, 1e-6)), u = SIMD2(v.y, -v.x)
        func uv(_ at: SIMD2<Float>) -> SIMD2<Float> { SIMD2(simd_dot(at, u), simd_dot(at, v)) / Timber.tile }
        if isRound {
            for i in flat.indices { fan(i) { share, k in uv(middle + (flat[k % flat.count] - middle) * share) } }
        } else {
            for i in ears(of: flat) { part.add(corner(i, 1, uv(flat[i]))) }
        }
    }

    /// The same without a hole in it. What closes one is painted as what is round it.
    func closed() -> Self {
        /// Which of the corners is at a place, and to where there is a face from there, but none back.
        var corner: [SIMD3<Float>: UInt32] = [:], open: [SIMD3<Float>: [SIMD3<Float>]] = [:], places: [SIMD3<Float>] = []
        for i in stride(from: 0, to: indices.count, by: 3) {
            for k in 0..<3 {
                let a = points[Int(indices[i + k])], b = points[Int(indices[i + (k + 1) % 3])]
                if corner[a] == nil { corner[a] = indices[i + k] }
                if let back = open[b]?.firstIndex(of: a) { open[b]!.remove(at: back) } else {
                    open[a, default: []].append(b)
                    places.append(a)
                }
            }
        }
        var whole = self
        for start in places {
            var round = [start]
            while let next = open[round.last!]?.popLast(), next != start { round.append(next) }
            for k in 1..<max(round.count - 1, 1) { whole.indices += [round[0], round[k + 1], round[k]].map { corner[$0]! } }
        }
        return whole
    }

    /// Any outline in triangles: one corner after the other comes off it that has nothing in it.
    private static func ears(of flat: [SIMD2<Float>]) -> [Int] {
        var left = Array(flat.indices), triangles: [Int] = []
        func side(_ a: Int, _ b: Int, _ c: Int) -> Float { (flat[b].x - flat[a].x) * (flat[c].y - flat[a].y) - (flat[b].y - flat[a].y) * (flat[c].x - flat[a].x) }
        while left.count > 2 {
            let n = left.count
            let ear = left.indices.first { k in
                let (a, b, c) = (left[(k + n - 1) % n], left[k], left[(k + 1) % n])
                return side(a, b, c) > 0 && !left.contains { p in p != a && p != b && p != c && side(a, b, p) >= 0 && side(b, c, p) >= 0 && side(c, a, p) >= 0 }
            } ?? 0
            triangles += [left[(ear + n - 1) % n], left[ear], left[(ear + 1) % n]]
            left.remove(at: ear)
        }
        return triangles
    }

    /// Whatever hangs together in it, each for itself, the biggest first.
    func pieces() -> [Self] {
        var names: [SIMD3<Float>: Int32] = [:], above: [Int32] = []
        let name = points.map { point -> Int32 in
            if let known = names[point] { return known }
            names[point] = Int32(above.count)
            above.append(Int32(above.count))
            return Int32(above.count - 1)
        }
        func top(_ i: Int32) -> Int32 {
            var i = i
            while above[Int(i)] != i {
                above[Int(i)] = above[Int(above[Int(i)])]
                i = above[Int(i)]
            }
            return i
        }
        for i in stride(from: 0, to: indices.count, by: 3) {
            let first = top(name[Int(indices[i])])
            above[Int(top(name[Int(indices[i + 1])]))] = first
            above[Int(top(name[Int(indices[i + 2])]))] = first
        }
        var order: [Int32: Int] = [:], parts: [Self] = [], own = Array(repeating: UInt32.max, count: points.count)
        for i in stride(from: 0, to: indices.count, by: 3) {
            let piece = top(name[Int(indices[i])]), n = order[piece] ?? parts.count
            if n == parts.count {
                order[piece] = n
                parts.append(Self())
            }
            for k in i..<(i + 3) {
                let old = Int(indices[k])
                if own[old] == .max {
                    own[old] = UInt32(parts[n].points.count)
                    parts[n].points.append(points[old])
                    parts[n].normals.append(normals[old])
                    parts[n].uvs.append(uvs[old])
                    parts[n].extras.append(extras[old])
                }
                parts[n].indices.append(own[old])
            }
        }
        return parts.enumerated().sorted { ($1.element.indices.count, $0.offset) < ($0.element.indices.count, $1.offset) }.map(\.element)
    }
}
