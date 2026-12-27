import Foundation
import simd

/// The stone axe: a stick without its bark, split at one end, with a chipped stone in the split and
/// a cord round all of it.
///
/// It goes along y, from the end that is held to the end with the stone, and its edge looks along
/// +x. **Hands hold it and trees are struck with it by the numbers here**, so what is drawn is what
/// they have.
enum Axe {
    /// From one end of the handle to the other, and to the middle of the stone.
    static let long: Float = 0.66, head: Float = 0.58
    /// From the middle of the handle to the edge of the stone, and how long that edge is.
    static let edge: Float = 0.10, wide: Float = 0.076
    /// How thick the handle is where hands are.
    static let thick: Float = 0.034

    /// The handle, the stone and the cord. Made once: see `PackKit.shapes`.
    static let parts: [MeshPack.Mesh] = made.parts
    /// How many corners there are of the cord after each turn of it. Whoever makes one winds them one after
    /// the other.
    static let turns: [Int] = made.turns
    private static let made: (parts: [MeshPack.Mesh], turns: [Int]) = {
        let stick = handle(), chip = stone(), wound = cord(stick, chip)
        return ([stick, chip, wound.mesh], wound.turns)
    }()

    // MARK: - The handle

    /// Which picture is wood without bark, how many metres of it that shows, and where it is good.
    private static let peeled = (sheet: Float(Timber.pale), across: Float(0.42), corner: SIMD2<Float>(0.62, 0.30))

    /// Not quite straight, a little thicker at the end, and wider where the stone is in it.
    private static func handle() -> MeshPack.Mesh {
        /// Up the handle, how thick it is there of what it is elsewhere, how far it is split, and how dark.
        typealias Ring = (y: Float, size: Float, split: Float, shade: Float)
        let sides = 14, r = thick / 2
        let foot: [Ring] = [(0, 0.05, 0, 0.5), (0, 0.78, 0, 0.62), (0.004, 1, 0, 0.7), (0.014, 1.1, 0, 0.72), (0.034, 1.04, 0, 0.66)]
        // Hands have made it darker in the middle.
        let held: [Ring] = stride(from: Float(0.055), through: 0.49, by: 0.029).map { y in
            let off: Float = abs(y - 0.26) / 0.24
            return (y, 1, 0, 0.62 + 0.16 * off)
        }
        let split: [Ring] = [(0.512, 1.02, 0.12, 0.62), (0.534, 1.04, 0.55, 0.5), (0.556, 1.04, 0.9, 0.62), (0.58, 1.04, 1, 0.66), (0.604, 1.04, 0.95, 0.62), (0.626, 1.02, 0.7, 0.5)]
        let top: [Ring] = [(0.644, 0.98, 0.5, 0.7), (0.655, 0.88, 0.42, 0.8), (long, 0.7, 0.3, 0.85), (long, 0.05, 0.02, 0.8)]
        let rings = foot + held + split + top
        var mesh = MeshPack.Mesh()
        for (i, ring) in rings.enumerated() {
            let line = SIMD2(sin(ring.y * 7 + 0.4), cos(ring.y * 5.3)) * 0.0022
            for k in 0...sides {
                let angle = Float(k % sides) / Float(sides) * 2 * .pi, way = SIMD2(cos(angle), sin(angle))
                let round: Float = r * ring.size * (1 + 0.03 * sin(angle * 2 + ring.y * 9))
                let out = way * round * SIMD2(1, 1 + 0.65 * ring.split), up: Float = i < 2 ? -5 : i > rings.count - 3 ? 5 : 0
                mesh.points.append(SIMD3(line.x + out.x, ring.y, line.y + out.y))
                mesh.normals.append(SIMD3(way.x, up, way.y))
                // Round to the one side and back again, so that there is no seam.
                let far = abs(Float(k) / Float(sides) - 0.5) * 2 * .pi * r
                mesh.uvs.append(peeled.corner + SIMD2(far, ring.y) / peeled.across)
                mesh.extras.append(SIMD2(ring.shade + 2 * peeled.sheet, 0.35))
            }
        }
        for i in 0..<UInt32(rings.count - 1) {
            for k in 0..<UInt32(sides) {
                let a = i * UInt32(sides + 1) + k, c = a + UInt32(sides + 1)
                mesh.indices += [a, c, a + 1, a + 1, c, c + 1]
            }
        }
        // Both ends are closed by a ring that is next to nothing.
        for (first, way) in [(0, Float(-1)), (rings.count - 1, 1)] {
            let start = UInt32(first * (sides + 1))
            for k in 1..<UInt32(sides - 1) { mesh.indices += [start, start + k, start + k + 1] }
            for k in 0...sides { mesh.normals[Int(start) + k] = SIMD3(0, way, 0) }
        }
        let ends = mesh.normals
        mesh.smooth(columns: sides + 1, isClosed: true)
        for i in [0, 1, rings.count - 2, rings.count - 1].flatMap({ ring in (0...sides).map { ring * (sides + 1) + $0 } }) { mesh.normals[i] = simd_normalize(ends[i]) }
        mesh.faceOut()
        return mesh
    }

    // MARK: - The stone

    /// Where in the picture of the stones there is a dark one without moss, and how many metres of it
    /// that shows.
    private static let dark = (sheet: Float(0), middle: SIMD2<Float>(0.732, 0.196), across: SIMD2<Float>(1.75, 1.2))

    /// What is left of a block after so many blows. Each of them took off everything beyond a plane,
    /// and left a face there.
    private static func stone() -> MeshPack.Mesh {
        typealias Blow = (way: SIMD3<Double>, at: Double)
        var blows: [Blow] = [], random = SeededRandom(seed: 0x5707)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextDouble() }
        /// Through that place, and that way out.
        func strike(_ x: Double, _ y: Double, _ z: Double, _ at: SIMD3<Double>) {
            let way = simd_normalize(SIMD3(x, y, z))
            blows.append((way, simd_dot(way, at)))
        }
        let edge = Double(Self.edge), half = Double(wide) / 2
        for side in [-1.0, 1] {
            // Thinner and thinner to the edge, by one long face and a few short ones.
            strike(0.205, 0, side, SIMD3(edge, 0, side * 0.0009))
            for y in [-0.027, -0.008, 0.011, 0.029] { strike(0.30 + between(0, 0.10), y * 5 + between(-0.05, 0.05), side, SIMD3(edge - 0.001, y, side * 0.0013)) }
            // What the handle holds, and what sticks out behind it.
            strike(between(-0.06, 0.02), between(-0.05, 0.05), side, SIMD3(0, 0, side * 0.0175))
            strike(-0.22, 0.30, side, SIMD3(-0.02, 0.012, side * 0.0165))
            strike(-0.26, -0.24, side, SIMD3(-0.024, -0.012, side * 0.0165))
        }
        for up in [-1.0, 1] {
            // Wider toward the edge.
            strike(-0.10, up, between(-0.08, 0.08), SIMD3(0.045, up * (half - 0.004), 0))
            strike(0.55 + between(-0.1, 0.1), up, 0.05, SIMD3(edge, up * (half - 0.012), 0))
            for side in [-1.0, 1] {
                strike(-0.10, up, side * between(0.55, 0.8), SIMD3(0.04, up * (half - 0.005), side * 0.005))
                strike(-0.45, up, side * between(0.4, 0.6), SIMD3(-0.018, up * 0.026, side * 0.007))
                strike(0.24, up * 0.8, side, SIMD3(0.055, up * 0.026, side * 0.0085))
            }
            strike(-1, up * 0.55, between(-0.2, 0.2), SIMD3(-0.041, up * 0.012, 0))
        }
        strike(1, 0.04, 0, SIMD3(edge, 0, 0))
        strike(-1, 0.05, 0.1, SIMD3(-0.045, 0, 0))

        var mesh = MeshPack.Mesh()
        for (i, blow) in blows.enumerated() {
            let u = simd_normalize(simd_cross(blow.way, abs(blow.way.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))), v = simd_cross(blow.way, u), middle = blow.way * blow.at
            var face: [SIMD3<Double>] = [middle - u - v, middle + u - v, middle + u + v, middle - u + v]
            for (j, other) in blows.enumerated() where j != i { face = cut(face, other.way, other.at) }
            guard face.count > 2 else { continue }
            let start = UInt32(mesh.points.count), shade = Float(between(0.62, 1)), moved = SIMD2(Float(between(-0.012, 0.012)), Float(between(-0.02, 0.02)))
            for corner in face {
                let at = SIMD3<Float>(corner)
                mesh.points.append(at + SIMD3(0, head, 0))
                mesh.normals.append(SIMD3<Float>(blow.way))
                // Seen from the side. Nearly all of its faces look that way.
                mesh.uvs.append(dark.middle + moved + SIMD2(at.x - 0.028 + at.z * 0.5, at.y + at.z * 0.5) / dark.across)
                mesh.extras.append(SIMD2(shade + 2 * dark.sheet, 0.4))
            }
            for k in 1..<UInt32(face.count - 1) { mesh.indices += [start, start + k, start + k + 1] }
        }
        mesh.faceOut()
        return mesh
    }

    /// What of a face is on this side of a plane.
    private static func cut(_ face: [SIMD3<Double>], _ way: SIMD3<Double>, _ at: Double) -> [SIMD3<Double>] {
        var kept: [SIMD3<Double>] = []
        for (i, a) in face.enumerated() {
            let b = face[(i + 1) % face.count], from = simd_dot(a, way) - at, to = simd_dot(b, way) - at
            if from <= 0 { kept.append(a) }
            if (from < 0 && to > 0) || (from > 0 && to < 0) { kept.append(a + (b - a) * (from / (from - to))) }
        }
        return kept
    }

    // MARK: - The cord

    /// Crosswise over the stone and the split, and round the handle on either side of it.
    private static func cord(_ handle: MeshPack.Mesh, _ stone: MeshPack.Mesh) -> (mesh: MeshPack.Mesh, turns: [Int]) {
        var both = handle, all = MeshPack.Mesh(), turns: [Int] = []
        both.add(stone, matrix_identity_float4x4)
        func wind(_ axis: SIMD3<Float>, _ at: SIMD3<Float>) {
            if let turn = Band(round: both.points, both.indices, middle: at, axis: axis, wide: 0.0095, thick: 0.0032) { all.add(turn.mesh, matrix_identity_float4x4) }
            turns.append(all.indices.count)
        }
        for tilt in [Float(1), -1] {
            let axis = simd_normalize(SIMD3(tilt * 0.62, 0.78, 0))
            for turn in [Float(-0.0055), 0.0055] { wind(axis, SIMD3(-0.002, head, 0) + axis * turn) }
        }
        for y in [0.504, 0.514, 0.524, 0.633, 0.643] as [Float] { wind(SIMD3(0, 1, 0), SIMD3(0, y, 0)) }
        return (all, turns)
    }
}
