import Foundation
import SceneKit
import simd

/// What a rack is made of, and everything that can be in it, made once and lent to each of them: see `Rack`.
///
/// **One more is one more,** as on somebody's back. Whatever is in it can be seen there, each stick and each piece of meat, and those that were there before stay
/// where they are. So how much there is left is to be seen from the other side of the fire, and without a number.
///
/// It is in the space of the rack: the ground under the middle of it is at 0, and +z is out of its front.
final class RackKit {
    /// The poles and the twigs of it with their bark on, and the cord round them.
    let frame: SCNGeometry
    /// The same in pieces, for as long as somebody is putting it up: each of its poles, each of the twigs, and the cord round what crosses there, which needs all of those.
    let poles: [SCNGeometry], twigs: [SCNGeometry], cords: [(needs: [Int], shape: SCNGeometry)]
    /// What somebody has in their hand at it, as it lies there with the palm at 0: see `Hands.grips`. Of sticks that is a handful, and there is a shape for each number of them.
    private var handfuls: [Supply: [SCNGeometry]] = [:]
    /// A stone for each foot of it, and where those feet come out of ground that is level.
    let stones: [SCNGeometry], feet: [SIMD2<Float>]
    let bark: SCNMaterial, cord: SCNMaterial, stone: SCNMaterial, meat: SCNMaterial, fish: SCNMaterial, root: SCNMaterial
    var outdoors: [SCNMaterial] { [bark, cord, stone, meat, fish, root] }

    /// All that there can be of one kind, in the order in which it is put there.
    private struct Pile {
        /// What each of its materials is on, and how much of that there is when there are so many of them.
        var parts: [MeshPack.Mesh], ends: [[Int]], sources: [SCNGeometrySource] = []
        /// Each of them by itself, in its own space, and how it lies there.
        var pieces: [(shape: SCNGeometry, lie: simd_float4x4)]
    }
    private var piles: [Supply: Pile] = [:], made: [Supply: [Int: SCNGeometry]] = [:]

    /// How high the floor of it is, and how high the pole that meat hangs from.
    static let floor: Float = 0.745, top: Float = 1.49

    init(_ props: Props, in bundle: Bundle) {
        (bark, cord, stone, meat, fish, root) = (props.carried(.bark), PackKit.sacking(in: bundle), props.carried(.stone), props.roast(), FishKit.paint(in: bundle), props.root())
        let poles = Self.poles.enumerated().map { n, pole in Self.pole(pole, seed: UInt64(n)) }
        let ties = Self.cords(round: poles), (bark, cord, stone, meat, fish, root) = (bark, cord, stone, meat, fish, root)
        var wood = MeshPack.Mesh(), cords = MeshPack.Mesh()
        for pole in poles + Self.twigs { wood.add(pole, matrix_identity_float4x4) }
        for tie in ties { cords.add(tie.mesh, matrix_identity_float4x4) }
        frame = Self.geometry([wood, cords], [bark, cord])
        self.poles = poles.map { Self.geometry([$0], [bark]) }
        twigs = Self.twigs.map { Self.geometry([$0], [bark]) }
        self.cords = ties.map { ($0.needs, Self.geometry([$0.mesh], [cord])) }
        let rocks = (0..<6).compactMap { props.pack.mesh("rock\($0)-mid") }, tuber = MeshPack(named: "root", in: bundle)?.mesh("root"), bass = MeshPack(named: "fish", in: bundle)?.mesh("fish-far")
        stones = rocks.prefix(4).map { Self.geometry([$0], [stone]) }
        feet = Self.poles.prefix(4).map { let part = -$0.from.y / ($0.to.y - $0.from.y), at = simd_mix($0.from, $0.to, SIMD3(repeating: part)); return SIMD2(at.x, at.z) }
        piles[.wood] = pile(Self.sticks(), [bark])
        piles[.stone] = rocks.isEmpty ? nil : pile(Self.heap(of: rocks), [stone])
        piles[.meat] = pile(Self.hung(), [meat, cord])
        piles[.fish] = bass.map { pile(Self.hung($0), [fish, cord]) }
        piles[.root] = tuber.map { pile(Self.heap(of: $0), [root]) }
        handfuls[.wood] = (1...PackRules.most).map { Self.geometry([PackKit.handful($0)], [bark]) }
        // A stone as large as those that lie there, meat with one of its flat sides down, and a root along the hand.
        let flat = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))), across = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0)))
        for (supply, mesh, lie, paint) in [(Supply.stone, rocks.first, simd_float4x4(diagonal: SIMD4(0.05, 0.05, 0.05, 1)), stone), (.meat, Spit.strip, across * flat, meat), (.fish, bass, flat, fish), (.root, tuber, matrix_identity_float4x4, root)] {
            guard var mesh else { continue }
            mesh.move(lie)
            mesh.move(simd_float4x4(translation: SIMD3(0, -(mesh.points.map(\.y).min() ?? 0), 0)))
            handfuls[supply] = [Self.geometry([mesh], [paint])]
        }
    }

    /// So many of them in a hand. Of anything but sticks that is one: the others come after it.
    func handful(_ supply: Supply, _ many: Int) -> SCNGeometry? { handfuls[supply].flatMap { all in many > 0 ? all[min(many, all.count) - 1] : nil } }

    /// So many of them as they lie there, or all that there is room for, as a shape of its own: see `SCNGeometry.toItself`. `nil` for none.
    func geometry(_ supply: Supply, _ count: Int) -> SCNGeometry? {
        guard count > 0, let pile = piles[supply] else { return nil }
        let count = min(count, pile.pieces.count)
        if let known = made[supply]?[count] { return known.toItself() }
        let elements = pile.parts.indices.map { SCNGeometryElement(indices: Array(pile.parts[$0].indices[..<pile.ends[count - 1][$0]]), primitiveType: .triangles) }
        let geometry = SCNGeometry(sources: pile.sources, elements: elements)
        geometry.materials = pile.pieces[0].shape.materials
        made[supply, default: [:]][count] = geometry
        return geometry.toItself()
    }

    /// The so many-eth of them by itself, and how it lies there. No two of them share a shape.
    func piece(_ supply: Supply, _ n: Int) -> (shape: SCNGeometry, lie: simd_float4x4)? { piles[supply].flatMap { $0.pieces.indices.contains(n) ? $0.pieces[n] : nil } }

    // MARK: - What it is made of

    /// From one end to the other, and how thick: two pairs of legs, each of them crossed at the top, the pole that lies in both of the crossings, and the two that the
    /// floor lies on.
    static let poles: [(from: SIMD3<Float>, to: SIMD3<Float>, thick: Float)] = {
        func leg(_ side: Float, _ front: Float) -> (from: SIMD3<Float>, to: SIMD3<Float>, thick: Float) {
            // One beside the other where they cross.
            let out = side * (front > 0 ? 0.027 : -0.027), low = SIMD3(side * 0.69 + out, -0.32, front * 0.475), cross = SIMD3(side * 0.60 + out, 1.445, 0)
            return (low, cross + (cross - low) * 0.085, 0.050)
        }
        return [leg(-1, 1), leg(-1, -1), leg(1, 1), leg(1, -1), (SIMD3(-0.80, 1.485, 0.004), SIMD3(0.79, 1.495, -0.004), 0.046),
                (SIMD3(-0.79, 0.702, 0.243), SIMD3(0.81, 0.698, 0.247), 0.040), (SIMD3(0.80, 0.702, -0.243), SIMD3(-0.80, 0.700, -0.247), 0.042)]
    }()

    /// A stick from there to there, with its bark on.
    static func laid(_ stick: MeshPack.Mesh, from: SIMD3<Float>, to: SIMD3<Float>, thick: Float, roll: Float = 0) -> simd_float4x4 {
        let way = to - from, turn = simd_quatf(from: SIMD3(0, 0, 1), to: simd_normalize(way)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
        var m = simd_float4x4(turn)
        m.columns.0 *= thick
        m.columns.1 *= thick
        m.columns.2 *= simd_length(way) / 2
        m.columns.3 = SIMD4((from + to) / 2, 1)
        return m
    }

    private static func pole(_ pole: (from: SIMD3<Float>, to: SIMD3<Float>, thick: Float), seed: UInt64) -> MeshPack.Mesh {
        var random = SeededRandom(seed: 0x9A7E &+ seed * 31)
        let long = simd_distance(pole.from, pole.to) / (2 * PackKit.half)
        var stick = PackKit.stick(&random, long: long, sides: 9, rings: 33)
        stick.move(laid(stick, from: pole.from, to: pole.to, thick: pole.thick, roll: Float(seed) * 1.3))
        return stick
    }

    /// The floor: thin ones, close together, right across the two poles under them.
    static let twigs: [MeshPack.Mesh] = {
        var random = SeededRandom(seed: 0x7716)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let count = 23
        return (0..<count).map { n in
            let x = (Float(n) / Float(count - 1) - 0.5) * 1.12, thick = between(0.019, 0.027), y = floor - thick / 2, slant = between(-0.014, 0.014), long = between(0.315, 0.37), off = between(-0.02, 0.02)
            var twig = PackKit.stick(&random, long: 0.8, sides: 6, rings: 9)
            let ends = [SIMD3(x - slant, y, off - long), SIMD3(x + slant, y, off + long)]
            twig.move(laid(twig, from: ends[n % 2], to: ends[1 - n % 2], thick: thick, roll: between(0, 6)))
            return twig
        }
    }()

    /// Wherever two of them cross, the cord goes round both, first the one way and then the other.
    private static func cords(round poles: [MeshPack.Mesh]) -> [(needs: [Int], mesh: MeshPack.Mesh)] {
        func line(_ n: Int, at spot: SIMD3<Float>) -> (at: SIMD3<Float>, way: SIMD3<Float>) {
            let pole = Self.poles[n], way = simd_normalize(pole.to - pole.from)
            return (pole.from + way * simd_dot(spot - pole.from, way), way)
        }
        func round(_ some: [Int], _ middle: SIMD3<Float>, _ axis: SIMD3<Float>, wide: Float) -> (needs: [Int], mesh: MeshPack.Mesh)? {
            var all = MeshPack.Mesh()
            for n in some { all.add(poles[n], matrix_identity_float4x4) }
            return Band(round: all.points, all.indices, middle: middle, axis: axis, wide: wide, thick: 0.005).map { (some, $0.mesh) }
        }
        var cords: [(needs: [Int], mesh: MeshPack.Mesh)?] = []
        for side in [0, 2] {
            // Round both of the legs under the pole that lies in them, and then over that pole as well.
            let cross = (line(side, at: SIMD3(Self.poles[side].to.x, 1.44, 0)).at + line(side + 1, at: SIMD3(Self.poles[side].to.x, 1.44, 0)).at) / 2
            cords.append(round([side, side + 1], cross - SIMD3(0, 0.03, 0), SIMD3(0, 1, 0), wide: 0.040))
            for lean in [Float(-1), 1] { cords.append(round([side, side + 1, 4], cross + SIMD3(0, 0.022, 0), SIMD3(1, lean, 0), wide: 0.034)) }
            for (leg, bar) in [(side, 5), (side + 1, 6)] {
                let at = SIMD3(Self.poles[leg].from.x, 0.70, Self.poles[bar].from.z), (a, b) = (line(leg, at: at), line(bar, at: at)), middle = (a.at + b.at) / 2
                for axis in [a.way + b.way, a.way - b.way] { cords.append(round([leg, bar], middle, axis, wide: 0.034)) }
            }
        }
        return cords.compactMap { $0 }
    }

    // MARK: - What is in it

    /// What each of them is made of, in its own space, and how it lies there.
    private typealias Things = [(parts: [MeshPack.Mesh], lie: simd_float4x4)]

    private func pile(_ things: Things, _ paints: [SCNMaterial]) -> Pile {
        var parts = [MeshPack.Mesh](repeating: MeshPack.Mesh(), count: paints.count), ends: [[Int]] = []
        for thing in things {
            for (n, part) in thing.parts.enumerated() { parts[n].add(part, thing.lie) }
            ends.append(parts.map(\.indices.count))
        }
        let (sources, moved) = Self.joined(parts)
        return Pile(parts: moved, ends: ends, sources: sources, pieces: things.map { (Self.geometry($0.parts, paints), $0.lie) })
    }

    /// Sticks in a heap on the right, with their ends to the front: seven of them on the floor, and the others in the hollows between those.
    private static func sticks() -> Things {
        var random = SeededRandom(seed: 0x57AC)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let thick: Float = 0.041, rows = [7, 6, 5, 4, 2]
        var things: Things = []
        for (row, many) in rows.enumerated() {
            for n in inward(many) {
                let at = SIMD3(0.375 + (Float(n) - Float(many - 1) / 2) * thick, floor + thick * (0.5 + 0.87 * Float(row)), between(-0.03, 0.03)), long = between(0.86, 1) * PackKit.half, slant = between(-0.012, 0.012)
                let stick = PackKit.stick(&random, sides: 7, rings: 13), ends = [at - SIMD3(slant, 0, long), at + SIMD3(slant, 0, long)], isTurned = things.count % 2 == 0
                things.append(([stick], laid(stick, from: ends[isTurned ? 1 : 0], to: ends[isTurned ? 0 : 1], thick: thick * between(0.88, 1.04), roll: between(0, 6))))
            }
        }
        return things
    }

    /// Stones in the middle, in two layers.
    private static func heap(of rocks: [MeshPack.Mesh]) -> Things {
        var random = SeededRandom(seed: 0x5706)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        var things: Things = []
        for (row, many) in [4, 3].enumerated() {
            let spots = (0..<(many * many)).map { SIMD2(Float($0 % many), Float($0 / many)) - SIMD2(repeating: Float(many - 1) / 2) }.sorted { simd_length($0) < simd_length($1) }
            for spot in spots where things.count < RackRules.room.stone {
                let rock = rocks[things.count % rocks.count], low = rock.points.map(\.y).min() ?? 0, size = between(0.046, 0.055)
                let at = SIMD3(-0.035 + spot.x * 0.108 + between(-0.008, 0.008), floor + 0.064 * Float(row) - low * size - 0.004, spot.y * 0.128 + between(-0.01, 0.01))
                things.append(([rock], stood(at, size, turned: between(0, 6.28), leant: row == 0 ? 0 : between(-0.2, 0.2))))
            }
        }
        return things
    }

    /// Sweet potatoes on the left, as they came out of the sack.
    private static func heap(of tuber: MeshPack.Mesh) -> Things {
        var random = SeededRandom(seed: 0x2007)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        var things: Things = []
        for (row, many) in [(4, 2), (3, 2), (2, 1)].enumerated() {
            for n in inward(many.0 * many.1) {
                let x = Float(n % many.0) - Float(many.0 - 1) / 2, z = Float(n / many.0) - Float(many.1 - 1) / 2, size = between(0.9, 1.15)
                let at = SIMD3(-0.405 + x * 0.073 + between(-0.004, 0.004), floor + 0.030 + 0.052 * Float(row), z * 0.172 + between(-0.014, 0.014))
                things.append(([tuber], stood(at, size, turned: (n % 2 == 0 ? 0 : .pi) + between(-0.16, 0.16), leant: between(-0.05, 0.05))))
            }
        }
        return things
    }

    /// Meat, each piece of it on a loop of cord over the pole at the top.
    private static func hung() -> Things {
        var random = SeededRandom(seed: 0x3EA7)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let many = RackRules.room.meat
        return inward(many).map { n in
            let long = between(0.055, 0.105), size = between(0.92, 1.08), x = (Float(n) - Float(many - 1) / 2) * 0.071
            // From the top of the meat up both sides of the pole, and over it.
            let peak = Spit.hung.y * 0.93, over = (long + 0.046) / size, wide = 0.026 / size
            let path = [SIMD3<Float>(0, peak, 0), SIMD3(wide, peak + over * 0.72, 0), SIMD3(wide * 0.75, peak + over, 0), SIMD3(-wide * 0.75, peak + over, 0), SIMD3(-wide, peak + over * 0.72, 0), SIMD3(0, peak, 0)]
            let at = SIMD3(x, top + 0.024 - (peak + over) * size, 0)
            return ([Spit.strip, Self.string(path, thick: 0.0035 / size)], stood(at, size, turned: (n % 2 == 0 ? 1 : -1) * .pi / 2 + between(-0.5, 0.5), leant: 0))
        }
    }

    /// Fish, each of them by its tail on a loop of cord round the two poles under the floor: first the ones at the front.
    private static func hung(_ bass: MeshPack.Mesh) -> Things {
        var random = SeededRandom(seed: 0xF154)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        // With its head down, and where its tail is narrowest on the cord.
        var fish = bass
        fish.points = bass.points.map { SIMD3(-$0.y, -$0.z - 0.205, $0.x) }
        fish.normals = bass.normals.map { SIMD3(-$0.y, -$0.z, $0.x) }
        let row = RackRules.room.fish / 2
        return [Float(1), -1].flatMap { side in
            inward(row).map { n in
                let long = between(0.045, 0.085), size = between(0.90, 1.04), x = (Float(n) - Float(row - 1) / 2) * 0.140 + between(-0.005, 0.005)
                let over = (long + 0.040) / size, wide = 0.024 / size
                let path = [SIMD3<Float>(0, 0, 0), SIMD3(0, over * 0.68, wide), SIMD3(0, over, wide * 0.75), SIMD3(0, over, -wide * 0.75), SIMD3(0, over * 0.68, -wide), SIMD3(0, 0, 0)]
                let at = SIMD3(x, 0.700 + 0.021 - over * size, side * 0.245)
                // With its fins out each of them is wider than the room there is. Side by side like slats none of them is in the next.
                return ([fish, Self.string(path, thick: 0.0030 / size, out: SIMD3(1, 0, 0))], stood(at, size, turned: (n % 2 == 0 ? 0 : .pi) + side * between(0.92, 1.04), leant: 0))
            }
        }
    }

    /// Cord along a path that stays in one plane, and which way is out of that.
    static func string(_ path: [SIMD3<Float>], thick: Float, out flat: SIMD3<Float> = SIMD3(0, 0, 1)) -> MeshPack.Mesh {
        var mesh = MeshPack.Mesh(), along: Float = 0
        for (i, at) in path.enumerated() {
            let way = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)] + SIMD3(1e-5, 0, 0)), side = simd_normalize(simd_cross(way, flat))
            if i > 0 { along += simd_distance(path[i - 1], at) }
            for k in 0...4 {
                let angle = Float(k) * .pi / 2, out = side * cos(angle) + flat * sin(angle)
                mesh.points.append(at + out * thick)
                mesh.normals.append(out)
                mesh.uvs.append(SIMD2(Float(k) * 0.004, along) / PackKit.weave)
                mesh.extras.append(SIMD2(0.85, 1))
            }
        }
        for i in 0..<UInt32(path.count - 1) {
            for k in 0..<UInt32(4) {
                let a = i * 5 + k, c = a + 5
                mesh.indices += [a, c, a + 1, a + 1, c, c + 1]
            }
        }
        mesh.faceOut()
        return mesh
    }

    /// So many of them, from the middle of them outward.
    private static func inward(_ many: Int) -> [Int] { (0..<many).sorted { (abs(2 * $0 - many + 1), $0) < (abs(2 * $1 - many + 1), $1) } }

    private static func stood(_ at: SIMD3<Float>, _ size: Float, turned: Float, leant: Float) -> simd_float4x4 {
        var m = simd_float4x4(simd_quatf(angle: turned, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: leant, axis: SIMD3(0, 0, 1)))
        for i in 0..<3 { m[i] *= size }
        m.columns.3 = SIMD4(at, 1)
        return m
    }

    // MARK: - Shapes

    /// All of those in one, and the corners of each of them as they are called in that.
    private static func joined(_ parts: [MeshPack.Mesh]) -> (sources: [SCNGeometrySource], parts: [MeshPack.Mesh]) {
        var all = MeshPack.Mesh(), moved = parts
        for (n, part) in parts.enumerated() {
            let from = all.indices.count
            all.add(part, matrix_identity_float4x4)
            moved[n].indices = Array(all.indices[from...])
        }
        return ([.points(all.points), .normals(all.normals), .uvs(all.uvs), .uvs(all.extras)], moved)
    }

    static func geometry(_ parts: [MeshPack.Mesh], _ paints: [SCNMaterial]) -> SCNGeometry {
        let (sources, moved) = joined(parts), geometry = SCNGeometry(sources: sources, elements: moved.map { SCNGeometryElement(indices: $0.indices, primitiveType: .triangles) })
        geometry.materials = paints
        return geometry
    }
}
