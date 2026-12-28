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

    /// Not quite straight, a little thicker at the end, and wider where the stone is in it.
    private static func handle() -> MeshPack.Mesh {
        typealias Ring = Whittled.Ring
        let foot: [Ring] = [(0, 0.05, 0, 0.5), (0, 0.78, 0, 0.62), (0.004, 1, 0, 0.7), (0.014, 1.1, 0, 0.72), (0.034, 1.04, 0, 0.66)]
        // Hands have made it darker in the middle.
        let held: [Ring] = stride(from: Float(0.055), through: 0.49, by: 0.029).map { y in
            let off: Float = abs(y - 0.26) / 0.24
            return (y, 1, 0, 0.62 + 0.16 * off)
        }
        let split: [Ring] = [(0.512, 1.02, 0.12, 0.62), (0.534, 1.04, 0.55, 0.5), (0.556, 1.04, 0.9, 0.62), (0.58, 1.04, 1, 0.66), (0.604, 1.04, 0.95, 0.62), (0.626, 1.02, 0.7, 0.5)]
        let top: [Ring] = [(0.644, 0.98, 0.5, 0.7), (0.655, 0.88, 0.42, 0.8), (long, 0.7, 0.3, 0.85), (long, 0.05, 0.02, 0.8)]
        return Whittled.stick(foot + held + split + top, thick: thick, sides: 14) { y in SIMD2(sin(y * 7 + 0.4), cos(y * 5.3)) * 0.0022 }
    }

    // MARK: - The stone

    private static func stone() -> MeshPack.Mesh {
        var blows: [Chipped.Blow] = [], random = SeededRandom(seed: 0x5707)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextDouble() }
        func strike(_ x: Double, _ y: Double, _ z: Double, _ at: SIMD3<Double>) { blows.append(Chipped.blow(SIMD3(x, y, z), through: at)) }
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

        return Chipped.stone(blows, up: head, shade: 0.62...1, &random)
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
