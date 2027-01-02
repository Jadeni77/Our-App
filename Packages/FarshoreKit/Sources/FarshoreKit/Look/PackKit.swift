import Foundation
import SceneKit
import simd

/// What somebody carries, as it looks: sticks in a bundle, and stones, meat, fish and roots in a sack.
///
/// **One more is one more.** On an island with no numbers this is where you see how much there
/// is, so every stick that is carried is a stick in the bundle, and every stone, every piece of
/// meat, every fish and every root a lump in the sack. Those that were there before stay as they are.
///
/// Both are made to lie against something, a back or the ground: that is at z = 0, and they
/// rise from it toward −z. The bundle lies along y, and the sack hangs from its neck, down y.
final class PackKit {
    let wood: SCNMaterial, handle: SCNMaterial, stone: SCNMaterial, cloth: SCNMaterial, meat: SCNMaterial, root: SCNMaterial, raw: SCNMaterial, fish: SCNMaterial
    /// The stick of a rod, which bends, and what is on the cord of it.
    let rod: SCNMaterial, float: SCNMaterial
    var outdoors: [SCNMaterial] { [wood, handle, stone, cloth, meat, root, raw, fish, rod, float] }

    /// What it is carried in.
    enum Load: CaseIterable {
        case bundle, sack

        init(_ supply: Supply) { self = supply == .wood ? .bundle : .sack }

        private var supplies: [Supply] { Supply.allCases.filter { Load($0) == self } }
        /// As many as can be in one.
        var most: Int { supplies.count * PackRules.most }
        /// How many of those that is.
        func count(in stock: Stock) -> Int { supplies.reduce(0) { $0 + stock[$1] } }
    }

    /// Metres across which the picture of the cloth was taken.
    static let weave: Float = 0.27
    /// From the middle of one stick to the middle of the next, which is how thick they are.
    private static let thick: Float = 0.040
    /// From the end of a bundle to its middle.
    static let half: Float = 0.42
    /// From the neck of the sack to the bottom.
    static let deep: Float = 0.30
    /// From the neck of it to the top, where the cloth stands up.
    private static let frill: Float = 0.055

    private var made: [Load: [Int: SCNGeometry]] = [:]

    init(_ props: Props, in bundle: Bundle) {
        wood = props.carried(.bark)
        handle = props.carried(.handle)
        stone = props.carried(.stone)
        cloth = Self.sacking(in: bundle)
        (meat, root, raw, fish) = (props.roast(), props.root(), props.root(), FishKit.paint(in: bundle))
        (rod, float) = (props.carried(.rod), props.float())
        (whole, bass) = (MeshPack(named: "root", in: bundle)?.mesh("root"), MeshPack(named: "fish", in: bundle)?.mesh("fish"))
    }

    /// What sacks and straps are made of. One for everything that is lit in the same way.
    static func sacking(in bundle: Bundle) -> SCNMaterial { Person.paint("sack", as: .cloth, in: bundle) }

    /// So many of them, as a shape of its own: see `SCNGeometry.toItself`. `nil` for none.
    func geometry(_ load: Load, _ count: Int) -> SCNGeometry? {
        let count = min(count, load.most)
        guard count > 0, let shape = Self.shapes[load]?[count - 1] else { return nil }
        if let known = made[load]?[count] { return known }
        let geometry = SCNGeometry(sources: shape.sources, elements: shape.elements)
        geometry.materials = load == .bundle ? [wood, cloth] : [cloth]
        made[load, default: [:]][count] = geometry
        return geometry
    }

    /// One stick, and no cord round it.
    private(set) lazy var stick: SCNGeometry? = geometry(.bundle, 1).map {
        let stick = SCNGeometry(sources: $0.sources, elements: Array($0.elements.prefix(1)))
        stick.materials = [wood]
        return stick
    }

    /// A tool, as there is more and more of it: its stick, the same with the stone in it, and then one more turn of
    /// the cord each time. The last one is all of it. See `Axe`, `Spear`, `Spade` and `Rod`.
    private(set) lazy var tools: [Tool: [SCNGeometry]] = Dictionary(uniqueKeysWithValues: Self.tools.map { kind, parts in
        (kind, parts.elements.map { some in
            let tool = SCNGeometry(sources: parts.sources, elements: some)
            tool.materials = Array(paints(kind).prefix(some.count))
            return tool
        })
    })
    /// What the stick of it is made of, what is tied to that, and the cord.
    private func paints(_ tool: Tool) -> [SCNMaterial] { tool == .rod ? [rod, float, cloth] : [handle, stone, cloth] }
    func whole(_ tool: Tool) -> SCNGeometry { tools[tool]!.last! }
    /// A rod with its float off it: see `Tackle`.
    private(set) lazy var bare: SCNGeometry = {
        let stick = Rod.bare.geometry()
        stick.materials = [rod]
        return stick
    }()
    /// The stone of each of them by itself, and of a rod the float.
    private(set) lazy var chips: [Tool: SCNGeometry] = Dictionary(uniqueKeysWithValues: Self.tools.map { kind, parts in
        let chip = SCNGeometry(sources: parts.sources, elements: [parts.elements[1][1]])
        chip.materials = [paints(kind)[1]]
        return (kind, chip)
    })
    private static let tools: [Tool: (sources: [SCNGeometrySource], elements: [[SCNGeometryElement]])] = [
        .axe: stages(Axe.parts, Axe.turns), .spear: stages(Spear.parts, Spear.turns), .spade: stages(Spade.parts, Spade.turns), .rod: stages(Rod.parts, Rod.turns)]
    private static func stages(_ parts: [MeshPack.Mesh], _ turns: [Int]) -> (sources: [SCNGeometrySource], elements: [[SCNGeometryElement]]) {
        let whole = shape(parts), solid = Array(whole.elements.prefix(2)), before = UInt32(parts[0].points.count + parts[1].points.count)
        let cord = parts[2].indices.map { $0 + before }
        return (whole.sources, [[solid[0]], solid] + turns.map { solid + [SCNGeometryElement(indices: Array(cord[..<$0]), primitiveType: .triangles)] })
    }

    /// The stick that they roast on, and the meat, whole and with more and more of it eaten: see `Spit`.
    private(set) lazy var spit: SCNGeometry = {
        let stick = Spit.stick.geometry()
        stick.materials = [handle]
        return stick
    }()
    private(set) lazy var pieces: [Supply: [SCNGeometry]] = [.meat: (Spit.pieces, meat), .fish: (bass.map(Spit.fish) ?? [], fish), .root: (whole.map(Spit.roots) ?? [], root)].mapValues { (all: [MeshPack.Mesh], paint: SCNMaterial) in
        all.map {
            let piece = $0.geometry()
            piece.materials = [paint]
            return piece
        }
    }
    /// A root as it comes out of the sack for somebody who plants it, and how far it goes each way from its middle. What the fire has done to the last one is
    /// not to be seen on it.
    private(set) lazy var tuber: (shape: SCNGeometry, half: SIMD3<Float>)? = whole.map { whole in
        let shape = whole.geometry()
        shape.materials = [raw]
        return (shape, whole.points.reduce(.zero) { simd_max($0, simd_abs($1)) })
    }
    private let whole: MeshPack.Mesh?, bass: MeshPack.Mesh?

    /// So many sticks as somebody has them in their hand, with no cord round them: along z, and with the lowest of them on y = 0.
    static func handful(_ count: Int) -> MeshPack.Mesh {
        var sticks = bundles[min(max(count, 1), Load.bundle.most) - 1][0]
        sticks.move(simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0))))
        let xs = sticks.points.map(\.x), low = sticks.points.map(\.y).min()!
        sticks.move(simd_float4x4(translation: SIMD3(-(xs.min()! + xs.max()!) / 2, -low, 0)))
        return sticks
    }

    /// Where every point is of a bundle of so many, for what lies on it.
    static func points(_ count: Int) -> [SIMD3<Float>] { count > 0 ? bundles[min(count, Load.bundle.most) - 1].flatMap(\.points) : [] }
    private static let bundles = (1...Load.bundle.most).map { bundle($0) }

    /// Every bundle and every sack there can be, all made with the first of them.
    ///
    /// One takes a few thousandths of a second, which on a frame is a third of all there is. And
    /// it would be the frame in which a stick lands on the others.
    private static let shapes: [Load: [(sources: [SCNGeometrySource], elements: [SCNGeometryElement])]] = [
        .bundle: bundles.map { shape($0) }, .sack: (1...Load.sack.most).map { shape([sack($0)]) }]

    /// - Parameter parts: what each of its materials is on.
    private static func shape(_ parts: [MeshPack.Mesh]) -> (sources: [SCNGeometrySource], elements: [SCNGeometryElement]) {
        var all = MeshPack.Mesh(), elements: [SCNGeometryElement] = []
        for mesh in parts {
            let from = all.indices.count
            all.add(mesh, matrix_identity_float4x4)
            elements.append(SCNGeometryElement(indices: Array(all.indices[from...]), primitiveType: .triangles))
        }
        return ([.points(all.points), .normals(all.normals), .uvs(all.uvs), .uvs(all.extras)], elements)
    }

    // MARK: - The bundle

    /// Where each of them lies, across and up, in sticks: three on whatever it is, and the
    /// rest in the hollows between those.
    private static let places: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0.5, 0.87), SIMD2(-0.5, 0.87), SIMD2(-1, 0), SIMD2(1.5, 0.87), SIMD2(0, 1.74), SIMD2(1, 1.74)]

    /// - Returns: the sticks, and the cords round them.
    private static func bundle(_ count: Int) -> [MeshPack.Mesh] {
        var all = MeshPack.Mesh(), random = SeededRandom(seed: 0x57C5)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let places = places.prefix(count).map { SIMD3(($0.x - 0.25) * thick, 0, -($0.y + 0.5) * thick) }
        for (i, place) in places.enumerated() {
            let long = between(0.80, 1) * half, wide = thick * between(0.84, 1.08)
            var one = stick(&random)
            // Lying along z, from −1 to 1, and one across.
            var m = simd_float4x4(simd_quatf(angle: between(-0.045, 0.045), axis: SIMD3(0, 0, 1)) * simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)))
            m.columns.0 *= wide
            m.columns.1 *= wide
            m.columns.2 *= long * (i % 2 == 0 ? 1 : -1)
            m.columns.3 = SIMD4(place + SIMD3(0, (half - long) * between(-1, 1), 0), 1)
            one.move(m)
            all.add(one, matrix_identity_float4x4)
        }
        // Little light gets in between them.
        let middle = places.reduce(.zero, +) / Float(places.count)
        for i in all.points.indices where count > 1 {
            let from = (all.points[i] - middle) * SIMD3(1, 0, 1), far = simd_length(from), out = simd_dot(from / max(far, 1e-5), all.normals[i])
            all.extras[i].x -= (1 - simd_smoothstep(-0.55, 0.65, out + far / thick * 0.18)) * 0.6 * (all.extras[i].x - 2 * bark.sheet)
        }
        all.faceOut()
        var cords = MeshPack.Mesh()
        for at in [-0.44, 0.42] as [Float] {
            guard let cord = Band(round: all.points, all.indices, middle: middle + SIMD3(0, at * half, 0), axis: SIMD3(0, 1, 0), wide: 0.030, thick: 0.005) else { continue }
            cords.add(cord.mesh, matrix_identity_float4x4)
        }
        return [all, cords]
    }

    /// The bark of thin branches, which is a strip down the side of a sheet: which one, where on
    /// it that is good to begin with, how much of it is half a stick long, and how much goes
    /// round it once. After that much it repeats, so that it closes without a seam. Further up
    /// there is something green growing on it.
    private static let bark = (sheet: Float(4), left: Float(0.66)...0.79, top: Float(0.27)...0.36, long: Float(0.36), around: Float(102) / 512)

    /// One stick: not quite straight, not quite round, thinner at one end, with a knot or two
    /// where there was a twig, and broken off at both ends. It lies along z, from −1 to 1, and is one thick.
    /// - Parameters:
    ///   - long: how many times as long as one of theirs it is to be.
    ///   - sides, rings: how finely it is made.
    static func stick(_ random: inout SeededRandom, long: Float = 1, sides: Int = 9, rings: Int = 25) -> MeshPack.Mesh {
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let tint = between(0, 1)
        let corner = SIMD2(between(bark.left.lowerBound, bark.left.upperBound), between(bark.top.lowerBound, bark.top.upperBound))
        let bow = (at: between(0, 6.28), much: between(0.06, 0.24)), wave = (at: between(0, 6.28), much: between(0.02, 0.06), often: between(3, 5))
        // On a ring, or between two of them they would be missed.
        let knots = (0..<3).map { _ in (around: between(0, 6.28), along: Float(Int(between(3, Float(rings - 3)))) / Float(rings - 1) * 2 - 1, high: between(0.08, 0.22)) }
        var mesh = MeshPack.Mesh()
        func ring(_ t: Float, _ size: Float, _ shade: Float, _ jag: Float) {
            let line = SIMD2(cos(bow.at), sin(bow.at)) * bow.much * (1 - t * t) + SIMD2(cos(wave.at), sin(wave.at)) * wave.much * sin(t * wave.often)
            for k in 0...sides {
                let angle = Float(k % sides) / Float(sides) * 2 * .pi, way = SIMD2(cos(angle), sin(angle))
                var out = 0.5 * (0.98 - 0.12 * t) * (1 + 0.03 * sin(angle * 2 + t * 5 + bow.at) + 0.02 * sin(t * 13 + wave.at)) * size
                for knot in knots where size == 1 {
                    let turned = remainder(angle - knot.around, 2 * .pi), over = (t - knot.along) * 14
                    out += knot.high * exp(-(turned * turned * 3 + over * over))
                }
                let at = line + way * out
                mesh.points.append(SIMD3(at.x, at.y, t + jag * (sin(angle + wave.at) * 0.022 + sin(angle * 3 + bow.at) * 0.006)))
                mesh.normals.append(SIMD3(way.x, way.y, 0))
                // Down the strip and up it again, as often as it takes: one stick is longer than it.
                let far = (abs(t) * long).truncatingRemainder(dividingBy: 2)
                mesh.uvs.append(corner + SIMD2(Float(k) / Float(sides) * bark.around, min(far, 2 - far) * bark.long))
                mesh.extras.append(SIMD2(shade + 2 * bark.sheet, tint))
            }
        }
        for i in 0..<rings { ring(Float(i) / Float(rings - 1) * 2 - 1, 1, 0.96, i == 0 || i == rings - 1 ? 1 : 0) }
        for i in 0..<(rings - 1) {
            for k in 0..<sides {
                let a = UInt32(i * (sides + 1) + k), c = a + UInt32(sides + 1)
                mesh.indices += [a, a + 1, c, a + 1, c + 1, c]
            }
        }
        mesh.smooth(columns: sides + 1, isClosed: true)
        // The ends, across the grain, where the wood is paler than the bark.
        for t in [Float(-1), 1] {
            let start = UInt32(mesh.points.count)
            ring(t, 0.98, 1.9, 1)
            for i in Int(start)..<mesh.points.count {
                let way = SIMD2(mesh.normals[i].x, mesh.normals[i].y)
                mesh.uvs[i] = corner + SIMD2(bark.around, bark.long) / 2 + way * bark.around / 4
                mesh.normals[i] = SIMD3(0, 0, t)
            }
            for k in 1..<UInt32(sides - 1) { mesh.indices += [start, start + k, start + k + 1] }
        }
        return mesh
    }

    // MARK: - The sack

    /// Cloth gathered at a neck with a cord round it. The more there is in it the
    /// rounder it hangs, and above that it falls in folds. With a quarter of what goes into it it is round already, and the last half
    /// goes mostly in between the rest.
    private static func sack(_ count: Int) -> MeshPack.Mesh {
        let half = PackRules.most, full = Float(min(count, half) - 1) / Float(half - 1), over = Float(max(count - half, 0)) / Float(half), more = min(over, 1) + max(over - 1, 0) * 0.25, rows = 34, columns = 49
        let belly = 0.060 + 0.044 * pow(full, 0.7) + 0.018 * more, level = 0.34 + 0.38 * full + 0.10 * more, neck: Float = 0.019
        var random = SeededRandom(seed: 0x5AC4)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        // One lump for each, wherever in the heap it came to lie.
        let lumps = (0..<count).map { i in (around: Float(i) * 2.4 + between(-0.4, 0.4), up: between(0.12, max(level - 0.04, 0.2)), out: between(0.016, 0.028)) }
        var mesh = MeshPack.Mesh()
        for row in 0..<rows {
            let t = Float(row) / Float(rows - 1), y = t * (deep + frill) - deep, up = (y + deep) / deep
            let bottom = (1 - pow(1 - min(up / 0.20, 1), 2)).squareRoot(), drawn = 1 - simd_smoothstep(level * 0.62, 1, up)
            var round = neck + (belly - neck) * max(bottom, 0.02) * drawn
            if up > 1 { round += 0.026 * simd_smoothstep(1, 1 + frill / deep, up) }
            for k in 0..<columns {
                let angle = Float(k % (columns - 1)) / Float(columns - 1) * 2 * .pi + .pi / 2
                let gathered = simd_smoothstep(level * 0.55, 1, up), fold = sin(angle * 8 + 1.6 * sin(angle * 3))
                var out = round * (1 + gathered * 0.26 * fold + 0.06 * sin(angle * 3 + up * 7) * drawn), pressed: Float = 0
                for lump in lumps {
                    let turned = remainder(angle - lump.around, 2 * .pi) * belly, over = (up - lump.up) * deep
                    pressed = max(pressed, lump.out * exp(-(turned * turned + over * over) / 0.0013))
                }
                out += pressed * drawn * bottom
                // Dark in the folds, where it is tied, and where nothing presses from inside.
                let shade = (1 - gathered * 0.42 * (0.5 - 0.5 * fold)) * (0.72 + 0.28 * max(min(pressed / 0.014, 1), gathered)) * (1 - 0.45 * exp(-pow((up - 1) / 0.05, 2)))
                // Flat where it lies on something.
                let across = cos(angle) * out * 1.12, away = sin(angle) * out * (sin(angle) > 0 ? 0.50 : 0.92)
                mesh.points.append(SIMD3(across, y, away - belly * 0.56))
                mesh.normals.append(simd_normalize(SIMD3(cos(angle), 0, sin(angle))))
                mesh.uvs.append(SIMD2(Float(k) / Float(columns - 1) * 2 * .pi * belly, y) / weave)
                mesh.extras.append(SIMD2(shade, 0))
            }
        }
        for row in 0..<UInt32(rows - 1) {
            for k in 0..<UInt32(columns - 1) {
                let a = row * UInt32(columns) + k, c = a + UInt32(columns)
                mesh.indices += [a, a + 1, c, a + 1, c + 1, c]
            }
        }
        mesh.smooth(columns: columns, isClosed: true)
        mesh.faceOut()
        if let cord = Band(round: mesh.points, mesh.indices, middle: SIMD3(0, 0, -belly * 0.56), axis: SIMD3(0, 1, 0), wide: 0.018, thick: 0.006) {
            mesh.add(cord.mesh, matrix_identity_float4x4)
        }
        return mesh
    }
}
