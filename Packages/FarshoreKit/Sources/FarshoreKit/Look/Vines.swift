import Foundation
import simd

/// A sweet potato as far as it is above the ground: vines that run out over it, and leaves on stalks along them.
///
/// **There is no picture of one at any age.** What it looks like follows from which one it is and from how far it has grown. So it is a little
/// different every hour, no two are alike, and whoever comes back the next day sees that something has happened.
struct Vines {
    /// One that comes out of the ground where the root is, or out of a vine.
    private struct Leaf {
        /// When it comes: how far the plant has grown by then, or how far out along its vine it is.
        let from: Float
        /// Which way it goes, from the way that its vine goes there, and how far over to that side its stalk leans.
        let way: Float, lean: Float
        /// Metres, once it is full-grown: its stalk, and itself.
        let stalk: Float, long: Float
        /// How far down it looks, how far round it has turned to the light, and how far its two sides are folded up.
        let tilt: Float, turn: Float, fold: Float
        let picture: Int, shade: Float
        /// How far the plant has grown by the time that it turns yellow, if it does.
        let old: Float?
    }
    private struct Runner {
        let from: Float, long: Float
        /// Which way it goes, and how it bends on the way.
        let way: Float, sway: Float, phase: Float, bend: Float
        let leaves: [Leaf]
    }
    private let crown: [Leaf], runners: [Runner]

    /// - Parameter seed: which one it is. From the same number comes the same plant, on every phone.
    init(seed: UInt64) {
        var random = SeededRandom(seed: seed &* 0x9E37_79B9_7F4A_7C15)
        func roll(_ low: Float, _ high: Float) -> Float { low + Float(random.nextDouble()) * (high - low) }
        // The first throws after numbers that are close together are close together as well.
        for _ in 0..<4 { _ = random.next() }
        let around = roll(0, 2 * .pi)
        crown = (0..<17).map { n in
            let isFirst = n < 3
            return Leaf(from: isFirst ? -0.135 + 0.02 * Float(n) : 0.02 + 0.03 * Float(n - 3), way: around + Float(n) * 2.4 + roll(-0.3, 0.3), lean: isFirst ? roll(0.62, 0.8) : roll(0.15, 0.65),
                        stalk: isFirst ? roll(0.10, 0.13) : roll(0.17, 0.29), long: isFirst ? roll(0.105, 0.13) : roll(0.14, 0.185), tilt: roll(0.10, 0.5),
                        // Most of them look outward. A few look the other way: they cover the middle.
                        turn: roll(-0.5, 0.5) + (!isFirst && n % 3 == 0 ? .pi : 0), fold: roll(0.10, 0.34),
                        picture: Int(roll(0, 5.99)), shade: roll(0.7, 1), old: n < 4 ? 0.76 + 0.05 * Float(n) + roll(0, 0.04) : nil)
        }
        let first = roll(0, 2 * .pi)
        // Every other one stays short: it fills what is left open between two long ones.
        runners = (0..<12).map { n in
            let long = n % 2 == 0 ? roll(0.62, 0.9) : roll(0.36, 0.62), knots = Int((long - 0.05) / Self.between)
            return Runner(from: 0.05 + 0.027 * Float(n) + roll(0, 0.02), long: long, way: first + Float(n) * .pi / 6 + roll(-0.2, 0.2), sway: roll(0.35, 0.8), phase: roll(0, 2 * .pi), bend: roll(-1.5, 1.5),
                          leaves: (0..<knots).map { knot in
                let side: Float = (knot + n) % 2 == 0 ? 1 : -1, share = Float(knot) / Float(knots)
                return Leaf(from: 0.05 + (Float(knot) + roll(-0.15, 0.15)) * Self.between, way: side * roll(0.5, 1.5), lean: roll(0.25, 0.8), stalk: roll(0.14, 0.24) * (1 - 0.5 * share), long: roll(0.13, 0.175) * (1 - 0.25 * share),
                            tilt: roll(0.08, 0.55), turn: roll(-0.6, 0.6), fold: roll(0.10, 0.34), picture: Int(roll(0, 5.99)), shade: roll(0.68, 1), old: knot == 0 && n % 3 == 0 ? 0.88 + roll(0, 0.08) : nil)
            })
        }
    }

    /// Metres from one leaf to the next along a vine.
    private static let between: Float = 0.052

    // MARK: - As it is by then

    /// A leaf as it is by now, in the plant's own space: where its stalk begins, how that goes, and where the leaf hangs from it.
    struct Shown {
        /// Which one of the plant's it is, and how far along which vine it is. That is nought for what comes out of the ground itself.
        let name: Int, vine: Int, along: Float
        let foot: SIMD3<Float>, knee: SIMD3<Float>, at: SIMD3<Float>
        /// Which way it goes over the ground.
        let way: Float
        let long: Float, tilt: Float, fold: Float, picture: Int, shade: Float, isOld: Bool
    }
    /// A vine as it is by now, from one leaf to the next, and how far along it each of those is.
    private typealias Path = [(at: SIMD3<Float>, along: Float, way: Float)]

    func leaves(_ grown: Double, over height: (SIMD2<Float>) -> Float) -> [Shown] {
        let grown = Float(min(max(grown, 0), 1))
        var all: [Shown] = crown.enumerated().compactMap { n, leaf in
            let out = SIMD2(sin(leaf.way), cos(leaf.way)) * 0.012
            return Self.shown(leaf, name: n, on: (0, 0), from: SIMD3(out.x, height(out), out.y), way: 0, size: simd_smoothstep(0, 0.36, grown - leaf.from), age: grown - leaf.from, grown, over: height)
        }
        for (n, runner) in runners.enumerated() {
            let path = path(of: runner, grown, over: height)
            guard let end = path.last?.along else { continue }
            for (k, leaf) in runner.leaves.enumerated() where leaf.from < end {
                let next = path.firstIndex { $0.along >= leaf.from } ?? path.count - 1, a = path[max(next - 1, 0)], b = path[next]
                let part = b.along > a.along ? (leaf.from - a.along) / (b.along - a.along) : 0
                Self.shown(leaf, name: 100 * (n + 1) + k, on: (n + 1, leaf.from), from: simd_mix(a.at, b.at, SIMD3(repeating: part)), way: b.way, size: simd_smoothstep(0, 0.2, end - leaf.from), age: end - leaf.from, grown, over: height)
                    .map { all.append($0) }
            }
        }
        return all
    }

    /// - Parameter size: how much of it there is, 0 to 1. What is hardly there yet is left out.
    private static func shown(_ leaf: Leaf, name: Int, on vine: (n: Int, along: Float), from foot: SIMD3<Float>, way: Float, size: Float, age: Float, _ grown: Float, over height: (SIMD2<Float>) -> Float) -> Shown? {
        guard size > 0.06 else { return nil }
        // An old one lies down.
        let isOld = leaf.old.map { grown >= $0 } ?? false, tired = simd_smoothstep(0.45, 1.1, age) * 0.5, lean = min(leaf.lean + tired * 0.4, 0.9), stalk = leaf.stalk * pow(size, 0.6)
        let way = way + leaf.way, out = SIMD3(sin(way), 0, cos(way)), up = (1 - lean * lean).squareRoot() * stalk
        // Up at first, and then over to the side that it leans to.
        var knee = foot + out * (lean * stalk * 0.34) + SIMD3(0, up * 0.56, 0), at = foot + out * (lean * stalk) + SIMD3(0, up, 0)
        // Where the ground rises it is not in it.
        knee.y = max(knee.y, height(SIMD2(knee.x, knee.z)) + 0.02 * size)
        at.y = max(at.y, height(SIMD2(at.x, at.z)) + 0.035 * size)
        // Nor is its tip: it hangs down as far as there is room for it, and then the leaf lies there.
        let long = leaf.long * size, end = SIMD2(at.x + sin(way + leaf.turn) * long, at.z + cos(way + leaf.turn) * long), room = (at.y - height(end) - 0.006) / long
        return Shown(name: name, vine: vine.n, along: vine.along, foot: foot, knee: knee, at: at, way: way + leaf.turn, long: long, tilt: min(leaf.tilt + tired, asin(min(max(room, -0.9), 0.9)) - hangs), fold: leaf.fold, picture: leaf.picture, shade: leaf.shade, isOld: isOld)
    }

    private func path(of runner: Runner, _ grown: Float, over height: (SIMD2<Float>) -> Float) -> Path {
        let long = runner.long * min(max((grown - runner.from) / (1 - runner.from), 0), 1), step = Self.between / 2
        guard long > 0.01 else { return [] }
        var path: Path = [], at = SIMD2<Float>.zero, along: Float = 0
        func add(_ way: Float) {
            // From one leaf to the next it bows up a little, and where it still grows it lifts its head.
            let bow = 0.004 + 0.009 * abs(sin(along / Self.between * .pi + runner.phase)) * simd_smoothstep(0, 0.05, along), head = 0.035 * simd_smoothstep(0.10, 0, long - along) * simd_smoothstep(0.02, 0.10, long)
            path.append((SIMD3(at.x, height(at) + bow + head, at.y), along, way))
        }
        func way(_ along: Float) -> Float { runner.way + runner.sway * sin(along * 8 + runner.phase) + runner.bend * along }
        add(way(0))
        while along < long - 1e-4 {
            let next = min(step, long - along), way = way(along + next / 2)
            at += SIMD2(sin(way), cos(way)) * next
            along += next
            add(way)
        }
        return path
    }

    // MARK: - Its shape

    /// How much farther down than its beginning a whole leaf looks: from there to the tip it bends by `bends`.
    private static let hangs: Float = 0.18, bends: Float = 0.55

    /// The six leaves of a sheet (`Tools/farshore-assets/crops.py`): the middle of each, and how far down in it are where the stalk goes over into it, and its tip.
    private static let pictures: [(middle: Float, foot: Float, tip: Float)] = [
        (0.1667, 0.4102, 0.0039), (0.5, 0.4453, 0.0039), (0.8333, 0.4427, 0.0039), (0.1667, 0.8633, 0.4818), (0.5, 0.8659, 0.4818), (0.8333, 0.8906, 0.4818),
    ]
    /// Below that is what vines and stalks are made of.
    static let strip: Float = 0.9531

    /// All of it at that age, with the root at nought.
    ///
    /// - Parameters:
    ///   - grown: 0 when it has just been planted, and 1 when it is ripe.
    ///   - isNear: whether somebody stands before it. From farther off nobody sees a stalk, or that a leaf is folded.
    ///   - height: how high the ground is there, over where the root is.
    func mesh(grown: Double, isNear: Bool, over height: (SIMD2<Float>) -> Float) -> MeshPack.Mesh {
        var mesh = MeshPack.Mesh()
        build(grown, isNear, over: height, into: &mesh) { _, _, _ in }
        return mesh
    }

    /// - Parameter goes: is told, for every piece that has been added, how many corners that are, how far along a vine they are, and which one that is.
    private func build(_ grown: Double, _ isNear: Bool, over height: (SIMD2<Float>) -> Float, into mesh: inout MeshPack.Mesh, _ goes: (Int, Float, Int) -> Void) {
        let leaves = leaves(grown, over: height)
        for leaf in leaves {
            let before = mesh.points.count, light = leaf.shade * Self.light(on: leaf, under: leaves)
            isNear ? Self.add(leaf, light, to: &mesh) : Self.addFlat(leaf, light, to: &mesh)
            if isNear {
                // The stalks of those along the vines are under all of the others: nobody sees that they bend.
                let stalk = [(leaf.foot, 0.0026), (leaf.knee, 0.0022), (leaf.at, 0.0017)] as [(at: SIMD3<Float>, thick: Float)]
                Self.addTube(leaf.vine == 0 ? stalk : [stalk[0], stalk[2]], shade: (0.5 * light, light), sway: (0, 0.26), isOld: leaf.isOld, to: &mesh)
            }
            goes(mesh.points.count - before, leaf.along, leaf.vine)
        }
        for (n, runner) in runners.enumerated() {
            let path = path(of: runner, Float(min(max(grown, 0), 1)), over: height), thick: Float = isNear ? 0.0036 : 0.0045
            guard path.count > 1 else { continue }
            let some = path.enumerated().filter { $0.offset % (isNear ? 2 : 4) == 0 || $0.offset == path.count - 1 }.map(\.element), before = mesh.points.count
            Self.addTube(some.map { ($0.at, thick * (1 - 0.55 * $0.along / runner.long)) }, shade: (0.4, 0.95), sway: (0, 0), isOld: false, isFlat: !isNear, to: &mesh)
            let each = (mesh.points.count - before) / some.count
            for ring in some { goes(each, ring.along, n + 1) }
        }
    }

    /// How much light gets down to it past the others: 1 when there is none over it.
    private static func light(on leaf: Shown, under others: [Shown]) -> Float {
        var covered: Float = 0
        for other in others where other.at.y > leaf.at.y {
            let off = simd_length(SIMD2(other.at.x - leaf.at.x, other.at.z - leaf.at.z))
            covered += simd_smoothstep(0.12, 0.04, off) * simd_smoothstep(0, 0.05, other.at.y - leaf.at.y) * min(other.long / 0.12, 1)
        }
        return max(1 - 0.13 * covered, 0.45)
    }

    // MARK: - Out of the ground

    /// All of it for whoever pulls it up: as it was, and what every corner of it goes along with.
    struct Loose {
        fileprivate(set) var mesh = MeshPack.Mesh()
        /// Its vines, from one leaf to the next, as they lay: see `Trailing`. Those that it has not got yet are not among them.
        fileprivate(set) var strings: [[SIMD3<Float>]] = []
        /// For every corner which of those it goes along with, and between which two points of it. −1 is what comes out of the ground itself.
        fileprivate var holds: [(string: Int, point: Int, part: Float)] = []

        /// Where all of it is when its vines are like that.
        ///
        /// - Parameters:
        ///   - stalks: where that is which came out of the ground itself, and how far round it has turned.
        func bent(as now: [[SIMD3<Float>]], stalks: SIMD3<Float>, turned: simd_quatf) -> (points: [SIMD3<Float>], normals: [SIMD3<Float>]) {
            // How far every point of a vine has turned with it.
            let turns = zip(strings, now).map { was, now in was.indices.map { k -> simd_quatf in
                let (a, b) = (max(k - 1, 0), min(k + 1, was.count - 1)), from = simd_normalize(was[b] - was[a]), to = simd_normalize(now[b] - now[a])
                return simd_dot(from, to) > -0.999 ? simd_quatf(from: from, to: to) : simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0))
            } }
            var points = mesh.points, normals = mesh.normals
            for (i, hold) in holds.enumerated() {
                guard hold.string >= 0 else {
                    (points[i], normals[i]) = (stalks + turned.act(points[i]), turned.act(normals[i]))
                    continue
                }
                let (n, k, part) = hold, a = turns[n][k], b = turns[n][k + 1], turn = simd_normalize(simd_quatf(vector: simd_mix(a.vector, simd_dot(a.vector, b.vector) < 0 ? -b.vector : b.vector, SIMD4(repeating: part))))
                let was = simd_mix(strings[n][k], strings[n][k + 1], SIMD3(repeating: part)), at = simd_mix(now[n][k], now[n][k + 1], SIMD3(repeating: part))
                (points[i], normals[i]) = (at + turn.act(points[i] - was), turn.act(normals[i]))
            }
            return (points, normals)
        }
    }

    /// - Parameter grown: as in `mesh`. That is what it looks like until somebody pulls.
    func loose(_ grown: Double, over height: (SIMD2<Float>) -> Float) -> Loose {
        var loose = Loose(), numbers: [Int: Int] = [:]
        for (n, runner) in runners.enumerated() {
            let path = path(of: runner, Float(min(max(grown, 0), 1)), over: height)
            guard path.count > 1 else { continue }
            numbers[n + 1] = loose.strings.count
            loose.strings.append(path.enumerated().filter { $0.offset % 2 == 0 || $0.offset == path.count - 1 }.map(\.element.at))
        }
        var mesh = MeshPack.Mesh(), holds: [(string: Int, point: Int, part: Float)] = []
        build(grown, true, over: height, into: &mesh) { count, along, vine in
            guard let n = numbers[vine] else { return holds += Array(repeating: (-1, 0, 0), count: count) }
            // From one leaf to the next it is always as far, except to the end.
            let last = loose.strings[n].count - 2, k = min(Int(along / Self.between), last), long = min(Self.between, ends(n, vine) - Float(k) * Self.between)
            holds += Array(repeating: (n, k, min(max((along - Float(k) * Self.between) / max(long, 1e-5), 0), 1)), count: count)
        }
        func ends(_ n: Int, _ vine: Int) -> Float { path(of: runners[vine - 1], Float(min(max(grown, 0), 1)), over: height).last?.along ?? 0 }
        (loose.mesh, loose.holds) = (mesh, holds)
        return loose
    }

    /// How wide a leaf is at the most, by how far up it that is. Both of it are counted in how long it is.
    private static let outline: [(up: Float, wide: Float)] = [(0, 0.33), (0.28, 0.39), (0.66, 0.36), (1, 0.05)]
    /// Next to it in the sheet is the next one.
    private static func within(_ wide: Float, _ tall: Float) -> Float { min(wide, 0.166 / tall) }

    /// A leaf from close to: folded along its middle, and its tip hangs down.
    private static func add(_ leaf: Shown, _ light: Float, to mesh: inout MeshPack.Mesh) {
        let base = UInt32(mesh.points.count), picture = pictures[leaf.picture], tall = picture.foot - picture.tip, across = SIMD3(cos(leaf.way), 0, -sin(leaf.way)), out = SIMD3(sin(leaf.way), 0, cos(leaf.way))
        func ahead(_ down: Float) -> SIMD3<Float> { out * cos(down) - SIMD3(0, sin(down), 0) }
        // The stalk ends between the two lobes of it.
        var middle = leaf.at - ahead(leaf.tilt) * (leaf.long * 0.08), before: Float = 0
        for (up, most) in outline {
            let wide = within(most, tall)
            let down = leaf.tilt + bends * up * up, way = ahead(leaf.tilt + bends * pow((up + before) / 2, 2)), normal = simd_cross(ahead(down), across)
            middle += way * ((up - before) * leaf.long)
            before = up
            let fold = leaf.fold * (1 - 0.5 * up), shade = min(light * (0.72 + 0.28 * up), 0.99) + (leaf.isOld ? 2 : 0)
            for side in [-1, 0, 1] as [Float] {
                mesh.points.append(middle + (across * (side * cos(fold)) + normal * (abs(side) * sin(fold))) * (wide * leaf.long))
                mesh.normals.append(simd_normalize(normal * cos(fold) - across * (side * sin(fold))))
                mesh.uvs.append(SIMD2(picture.middle + side * wide * tall, picture.foot - up * tall))
                mesh.extras.append(SIMD2(shade, 0.26 + 0.08 * up))
            }
        }
        for row in 0..<UInt32(outline.count - 1) {
            for column in 0..<UInt32(2) {
                let a = base + row * 3 + column
                mesh.indices += [a, a + 1, a + 3, a + 1, a + 4, a + 3]
            }
        }
    }

    /// And from farther off: three triangles.
    private static func addFlat(_ leaf: Shown, _ light: Float, to mesh: inout MeshPack.Mesh) {
        let base = UInt32(mesh.points.count), picture = pictures[leaf.picture], tall = picture.foot - picture.tip, across = SIMD3(cos(leaf.way), 0, -sin(leaf.way)), down = leaf.tilt + hangs
        let ahead = SIMD3(sin(leaf.way) * cos(down), -sin(down), cos(leaf.way) * cos(down)), normal = simd_cross(ahead, across), foot = leaf.at - ahead * (leaf.long * 0.08)
        for (up, most) in [(0, -0.33), (0, 0.33), (0.45, -0.40), (0.45, 0.40), (1, 0)] as [(Float, Float)] {
            let side = most < 0 ? -within(-most, tall) : within(most, tall)
            mesh.points.append(foot + (ahead * up + across * side) * leaf.long)
            mesh.normals.append(normal)
            mesh.uvs.append(SIMD2(picture.middle + side * tall, picture.foot - up * tall))
            mesh.extras.append(SIMD2(min(light * (0.72 + 0.28 * up), 0.99) + (leaf.isOld ? 2 : 0), 0.3))
        }
        mesh.indices += [0, 1, 2, 1, 3, 2, 2, 3, 4].map { $0 + base }
    }

    /// A stalk or a vine, with three sides, or as a band that lies there.
    private static func addTube(_ path: [(at: SIMD3<Float>, thick: Float)], shade: (from: Float, to: Float), sway: (from: Float, to: Float), isOld: Bool, isFlat: Bool = false, to mesh: inout MeshPack.Mesh) {
        let base = UInt32(mesh.points.count), sides = isFlat ? 2 : 3
        for (n, (at, thick)) in path.enumerated() {
            let part = Float(n) / Float(path.count - 1), along = simd_normalize(path[min(n + 1, path.count - 1)].at - path[max(n - 1, 0)].at)
            let across = simd_normalize(simd_cross(abs(along.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0), along)), over = simd_cross(along, across)
            for side in 0..<sides {
                let turn = isFlat ? Float(side) * .pi : Float(side) / 3 * 2 * .pi + .pi / 2, out = across * cos(turn) + over * sin(turn)
                mesh.points.append(at + out * thick)
                mesh.normals.append(isFlat ? over : out)
                mesh.uvs.append(SIMD2(Float(n) * 0.09, 0.962 + 0.03 * Float(side) / Float(sides - 1)))
                mesh.extras.append(SIMD2(simd_mix(shade.from, shade.to, part) + (isOld ? 2 : 0), simd_mix(sway.from, sway.to, part)))
            }
        }
        for n in 0..<UInt32(path.count - 1) {
            for side in 0..<UInt32(isFlat ? 1 : 3) {
                let a = base + n * UInt32(sides) + side, b = base + n * UInt32(sides) + (side + 1) % UInt32(sides), next = UInt32(sides)
                mesh.indices += [a, b, a + next, b, b + next, a + next]
            }
        }
    }
}
