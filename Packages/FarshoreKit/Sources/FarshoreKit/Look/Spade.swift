import Foundation
import simd

/// The stone spade: a long stick without its bark, split at one end, with a broad flat stone in the split and a cord round both.
///
/// It goes along y, from the end that is held to the edge of the stone, and the side that earth lies on looks along +x. **Hands hold it and
/// the ground is dug with it by the numbers here**, so what is drawn is what they have.
enum Spade {
    /// From one end to the other, to where the stick ends, and to where the stone is tied to it.
    static let long: Float = 1.50, stick: Float = 1.345, head: Float = 1.27
    /// How thick the stick is where hands are, and how wide the stone.
    static let thick: Float = 0.034, wide: Float = 0.19
    /// How far the stone is bent up from the stick, in radians. When they lift it, the stick goes down from their hands and the stone lies level.
    private static let bent: Float = 0.26
    /// Which way the side looks that earth lies on, and where the middle of a load is on it.
    static let face = SIMD3<Float>(cos(bent), -sin(bent), 0)
    static let load: SIMD3<Float> = {
        let down = SIMD3<Float>(sin(bent), cos(bent), 0), over: SIMD3<Float> = face * 0.012
        return SIMD3<Float>(0, head, 0) + down * 0.135 + over
    }()
    /// How that lies there: y away from the stone, and z on to its edge.
    static let holds = simd_float4x4(SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(face, 0), SIMD4<Float>(sin(bent), cos(bent), 0, 0), SIMD4<Float>(load, 1))
    /// Where the middle of its edge is.
    static let edge = SIMD3<Float>(tan(bent) * (long - head), long, 0)

    /// The stick, the stone and the cord. Made once: see `PackKit.shapes`.
    static let parts: [MeshPack.Mesh] = made.parts
    /// How many corners there are of the cord after each turn of it, as with an axe.
    static let turns: [Int] = made.turns
    private static let made: (parts: [MeshPack.Mesh], turns: [Int]) = {
        let pole = Self.pole(), blade = Self.blade(), wound = cord(pole, blade)
        // It is made with its face toward +z, where a split stick holds a stone.
        let turned = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0)))
        let parts = [pole, blade, wound.mesh].map { part -> MeshPack.Mesh in
            var all = MeshPack.Mesh()
            all.add(part, turned)
            return all
        }
        return (parts, wound.turns)
    }()

    /// As straight as they could find one, and wider where the stone is in it.
    private static func pole() -> MeshPack.Mesh {
        let foot: [Whittled.Ring] = [(0, 0.05, 0, 0.5), (0, 0.70, 0, 0.60), (0.005, 0.92, 0, 0.68), (0.018, 1.0, 0, 0.70)]
        // Hands have made it darker at the end and where they lift it.
        let held: [Whittled.Ring] = stride(from: Float(0.07), through: 1.11, by: 0.065).map { y in
            let end: Float = min(abs(y - 0.12) / 0.16, 1), low: Float = min(abs(y - 0.55) / 0.20, 1), knot: Float = exp(-pow((y - 0.83) / 0.02, 2))
            return (y, 1 + 0.06 * knot, 0, 0.58 + 0.20 * min(end, low) - 0.12 * knot)
        }
        let split: [Whittled.Ring] = [(1.160, 1.0, 0.05, 0.66), (1.185, 1.0, 0.30, 0.54), (1.215, 1.02, 0.62, 0.62), (1.250, 1.03, 0.80, 0.66), (1.285, 1.02, 0.85, 0.64), (1.315, 0.96, 0.80, 0.58)]
        let top: [Whittled.Ring] = [(1.335, 0.86, 0.70, 0.70), (stick, 0.66, 0.60, 0.84), (stick, 0.05, 0.02, 0.8)]
        return Whittled.stick(foot + held + split + top, thick: thick, sides: 12) { y in SIMD2(sin(y * 2.5 + 0.4) * 0.004, cos(y * 2.1 + 0.3) * 0.004) }
    }

    /// Broad, round in front, thin all along the edge, and narrower where the stick has it.
    private static func blade() -> MeshPack.Mesh {
        var blows: [Chipped.Blow] = [], random = SeededRandom(seed: 0x5BAD)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextDouble() }
        let half = Double(wide) / 2, tip = Double((long - head) / cos(bent)), foot = -0.075, widest = tip - 0.115
        /// Where its edge is in that direction from the middle of the round part of it, nought being straight ahead.
        func rim(_ way: Double) -> SIMD3<Double> { SIMD3(sin(way) * half, widest + cos(way) * (tip - widest), 0) }
        for z in [-1.0, 1] {
            // What is left of its flat sides.
            blows.append(Chipped.blow(SIMD3(between(-0.02, 0.02), between(-0.01, 0.02), z), through: SIMD3(0, 0.05, z * 0.0095)))
            blows.append(Chipped.blow(SIMD3(between(-0.03, 0.03), -0.05, z), through: SIMD3(0, foot + 0.02, z * 0.0085)))
            // Flakes off all round the edge: long ones in front, short ones at the sides.
            for n in -4...4 {
                let way = Double(n) * 0.36 + between(-0.06, 0.06), out = SIMD3(sin(way), cos(way), 0)
                blows.append(Chipped.blow(out * between(0.13, 0.19) + SIMD3(0, 0, z), through: rim(way) + SIMD3(0, 0, z * 0.0010)))
            }
            for x in [-1.0, 1] {
                for n in 0..<3 {
                    let up = widest - 0.03 - 0.055 * Double(n) + between(-0.008, 0.008)
                    blows.append(Chipped.blow(SIMD3(x * between(0.20, 0.32), between(-0.05, 0) - 0.03 * Double(n), z), through: SIMD3(x * (half - 0.10 * (widest - up) * 1.7), up, z * 0.0014)))
                }
            }
        }
        // Its outline.
        for n in -5...5 {
            let way = Double(n) * 0.29 + (n == 0 ? 0 : between(-0.03, 0.03)), at = rim(way)
            blows.append(Chipped.blow(SIMD3(sin(way) / half, cos(way) / (tip - widest), 0), through: at))
        }
        for x in [-1.0, 1] {
            blows.append(Chipped.blow(SIMD3(x, -0.17, 0), through: SIMD3(x * half, widest - 0.01, 0)))
            blows.append(Chipped.blow(SIMD3(x, -0.42, 0), through: SIMD3(x * (half - 0.020), 0.0, 0)))
            blows.append(Chipped.blow(SIMD3(x * 0.6, -1, 0), through: SIMD3(x * 0.040, foot, 0)))
        }
        blows.append(Chipped.blow(SIMD3(0.04, -1, 0), through: SIMD3(0, foot, 0)))
        var all = MeshPack.Mesh()
        all.add(Chipped.stone(blows, up: 0, shade: 0.62...0.96, &random), simd_float4x4(translation: SIMD3(0, head, 0)) * simd_float4x4(simd_quatf(angle: bent, axis: SIMD3(1, 0, 0))))
        return all
    }

    /// Round the stick and the foot of the stone, and crosswise over both.
    private static func cord(_ pole: MeshPack.Mesh, _ blade: MeshPack.Mesh) -> (mesh: MeshPack.Mesh, turns: [Int]) {
        var both = pole, all = MeshPack.Mesh(), turns: [Int] = []
        both.add(blade, matrix_identity_float4x4)
        func wind(_ axis: SIMD3<Float>, _ at: SIMD3<Float>) {
            if let turn = Band(round: both.points, both.indices, middle: at, axis: axis, wide: 0.0095, thick: 0.0032) { all.add(turn.mesh, matrix_identity_float4x4) }
            turns.append(all.indices.count)
        }
        for y in [1.166, 1.177, 1.188] as [Float] { wind(SIMD3(0, 1, 0), SIMD3(0, y, 0)) }
        for tilt in [Float(1), -1] {
            let axis = simd_normalize(SIMD3(tilt * 0.45, 0.89, 0))
            for turn in [Float(-0.0055), 0.0055] { wind(axis, SIMD3(0, 1.258, 0) + axis * turn) }
        }
        for y in [1.228, 1.239, 1.283, 1.294] as [Float] { wind(SIMD3(0, 1, 0), SIMD3(0, y, 0)) }
        return (all, turns)
    }
}
