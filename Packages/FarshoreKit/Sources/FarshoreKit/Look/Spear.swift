import Foundation
import simd

/// The spear: a long straight stick without its bark, split at one end, with a chipped stone in the split and a cord
/// round all of it.
///
/// It goes along y, from its blunt end to the point of the stone, and the stone is flat along z. **Hands hold it by the
/// numbers here, and it flies and sticks by them**, so what is drawn is what they have.
enum Spear {
    /// From one end to the other, to where the stick ends, and to the middle of the stone.
    static let long: Float = 1.66, stick: Float = 1.575, head: Float = 1.59
    /// How thick the stick is where hands are, and how wide the stone.
    static let thick: Float = 0.029, wide: Float = 0.040
    /// How far any of it is from the straight line between its ends, that far up: no stick is quite straight, there is cord round the end of it, and the
    /// stone comes to a point.
    static func out(at up: Float) -> Float { up < 1.44 ? 0.018 : 0.031 * min((long - up) / (long - 1.56), 1) }
    /// Where it is held to be thrown: a little in front of where it is as heavy on the one side as on the other.
    static let grip: Float = 0.90

    /// The stick, the stone and the cord. Made once: see `PackKit.shapes`.
    static let parts: [MeshPack.Mesh] = made.parts
    /// How many corners there are of the cord after each turn of it, as with an axe.
    static let turns: [Int] = made.turns
    private static let made: (parts: [MeshPack.Mesh], turns: [Int]) = {
        let pole = Self.pole(), point = Self.point(), wound = cord(pole, point)
        return ([pole, point, wound.mesh], wound.turns)
    }()

    /// As straight as they could find one, a little thinner toward the point, and wider where the stone is in it.
    private static func pole() -> MeshPack.Mesh {
        let foot: [Whittled.Ring] = [(0, 0.05, 0, 0.5), (0, 0.66, 0, 0.62), (0.004, 0.86, 0, 0.7), (0.016, 0.98, 0, 0.72)]
        // It is thickest a third of the way up, where it was nearest to the ground as it grew, and hands have made it darker.
        let held: [Whittled.Ring] = stride(from: Float(0.07), through: 1.45, by: 0.069).map { y in
            let off: Float = min(abs(y - grip) / 0.22, 1), knot: Float = exp(-pow((y - 0.52) / 0.02, 2)) + exp(-pow((y - 1.21) / 0.02, 2))
            return (y, 1.06 - 0.20 * max(y - 0.5, 0) + 0.07 * knot, 0, 0.60 + 0.18 * off - 0.12 * knot)
        }
        let split: [Whittled.Ring] = [(1.478, 0.88, 0.1, 0.64), (1.500, 0.90, 0.5, 0.52), (1.522, 0.92, 0.85, 0.62), (1.545, 0.92, 0.9, 0.66)]
        let top: [Whittled.Ring] = [(1.562, 0.84, 0.8, 0.70), (stick, 0.62, 0.7, 0.85), (stick, 0.05, 0.02, 0.8)]
        return Whittled.stick(foot + held + split + top, thick: thick, sides: 10) { y in SIMD2(sin(y * 2.3 + 0.5) * 0.006, cos(y * 1.9 + 0.2) * 0.005) }
    }

    /// A leaf of dark stone: thin, widest a third of the way up, and sharp from there to the point.
    private static func point() -> MeshPack.Mesh {
        var blows: [Chipped.Blow] = [], random = SeededRandom(seed: 0x5EA2)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextDouble() }
        let tip = Double(long - stick), half = Double(wide) / 2, widest = 0.022
        for z in [-1.0, 1] {
            for x in [-1.0, 1] {
                // The edge from there to the point, struck off in four, and the one down to what the stick holds.
                for n in 0..<4 {
                    let t = (Double(n) + 0.5) / 4, bow = 0.0035 * sin(t * .pi)
                    let at = SIMD3(x * (half * (1 - t) + bow), widest + (tip - widest) * t, 0)
                    blows.append(Chipped.blow(SIMD3(x * (0.27 + between(0, 0.09)), 0.02 + 0.13 * t + between(-0.03, 0.03), z), through: at))
                }
                blows.append(Chipped.blow(SIMD3(x * 0.34, -0.10, z), through: SIMD3(x * half, widest, 0)))
                blows.append(Chipped.blow(SIMD3(x * 0.8, -0.35, z * 0.5), through: SIMD3(x * 0.013, -0.012, 0)))
            }
            // What is left of its flat sides.
            blows.append(Chipped.blow(SIMD3(between(-0.05, 0.05), between(-0.04, 0.02), z), through: SIMD3(0, 0.02, z * 0.0062)))
        }
        blows.append(Chipped.blow(SIMD3(0.05, -1, 0), through: SIMD3(0, -0.034, 0)))
        return Chipped.stone(blows, up: stick, shade: 0.66...1, &random)
    }

    /// Round the split, below the stone and over the foot of it, and once crosswise.
    private static func cord(_ pole: MeshPack.Mesh, _ point: MeshPack.Mesh) -> (mesh: MeshPack.Mesh, turns: [Int]) {
        var both = pole, all = MeshPack.Mesh(), turns: [Int] = []
        both.add(point, matrix_identity_float4x4)
        func wind(_ axis: SIMD3<Float>, _ at: SIMD3<Float>) {
            if let turn = Band(round: both.points, both.indices, middle: at, axis: axis, wide: 0.0088, thick: 0.0028) { all.add(turn.mesh, matrix_identity_float4x4) }
            turns.append(all.indices.count)
        }
        for y in [1.474, 1.483, 1.492, 1.501, 1.534, 1.543, 1.552] as [Float] { wind(SIMD3(0, 1, 0), SIMD3(0, y, 0)) }
        for tilt in [Float(1), -1] { wind(simd_normalize(SIMD3(tilt * 0.5, 0.86, 0)), SIMD3(0, 1.518, 0)) }
        return (all, turns)
    }
}
