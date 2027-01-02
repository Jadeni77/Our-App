import Foundation
import simd

/// The stick that they roast on, peeled and with a point, and the piece of meat that is on it, the fish or the root.
///
/// It goes along y, from the end that they hold it by to its point, and they bite into the side of the meat that its x points to. **They hold it
/// by the numbers here**, as they do an axe.
enum Spit {
    /// From one end to the other, and how thick it is.
    static let long: Float = 0.80, thick: Float = 0.013
    /// How far up it the middle of the meat is, and how far from there to the ends of that, to its sides and to its flat ones.
    static let meat: Float = 0.715, half = SIMD3<Float>(0.041, 0.058, 0.029)

    /// Thinner toward the point, and darker where hands have had it.
    static let stick: MeshPack.Mesh = {
        let foot: [Whittled.Ring] = [(0, 0.05, 0, 0.8), (0, 0.80, 0, 0.8), (0.004, 1, 0, 0.7)]
        let rest: [Whittled.Ring] = stride(from: Float(0.06), through: 0.74, by: 0.068).map { y in
            let knot: Float = exp(-pow((y - 0.33) / 0.012, 2))
            return (y, 1.08 - 0.28 * y + 0.16 * knot, 0, 0.62 + 0.16 * min(abs(y - 0.18) / 0.15, 1) - 0.1 * knot)
        }
        let point: [Whittled.Ring] = [(0.765, 0.80, 0, 0.8), (0.782, 0.55, 0, 0.85), (0.794, 0.25, 0, 0.8), (long, 0.04, 0, 0.6)]
        return Whittled.stick(foot + rest + point, thick: thick, sides: 7) { y in SIMD2(sin(y * 4.1) * 0.0035, cos(y * 3.3) * 0.003) }
    }()

    /// What there is of the meat before the first bite, and after each of them but the last. As with everything that is cut off something
    /// else, no two sides of it are alike.
    static let pieces: [MeshPack.Mesh] = [[], [bites[0]], bites].map { piece($0) }
    /// A piece as it is hung up: cut long and flat, with its flat sides to where x points and away from there. There are many of them in one place, and nobody has
    /// one before their eyes.
    static let strip: MeshPack.Mesh = {
        var mesh = piece([], rows: 13, columns: 13, half: hung)
        for (i, p) in mesh.points.enumerated() {
            let up = p.y / hung.y
            // It is wider further down, and does not hang quite straight.
            mesh.points[i] = SIMD3(p.x + 0.009 * sin(up * 2.3 + 0.7), p.y, p.z * (1 - 0.20 * up) + 0.006 * sin(up * 3.1))
            // What is white in it goes the long way.
            mesh.uvs[i].y *= 0.5
        }
        return mesh
    }()
    static let hung = SIMD3<Float>(0.014, 0.112, 0.033)
    /// Where they bite into it, from the middle of it, and how far round.
    private typealias Bite = (at: SIMD3<Float>, wide: Float)
    private static let bites: [Bite] = [(SIMD3(0.047, 0.030, 0.002), 0.031), (SIMD3(0.046, -0.014, -0.003), 0.034)]

    /// The same for a root, as it is out of the ground: one of the smaller ones, with the stick through the length of it.
    static func roots(_ whole: MeshPack.Mesh) -> [MeshPack.Mesh] {
        var root = whole
        root.points = whole.points.map { SIMD3($0.x, $0.z, -$0.y) * 0.8 }
        root.normals = whole.normals.map { SIMD3($0.x, $0.z, -$0.y) }
        for i in root.extras.indices { root.extras[i].y = 0 }
        let bites: [Bite] = [(SIMD3(0.041, 0.032, 0.002), 0.036), (SIMD3(0.041, -0.022, -0.003), 0.038)]
        return [[], [bites[0]], bites].map { bitten(root, $0) }
    }

    /// And for a fish: one of the smaller ones, with the stick through it from its tail to its mouth, and they bite into its back.
    static func fish(_ whole: MeshPack.Mesh) -> [MeshPack.Mesh] {
        var fish = whole
        fish.points = whole.points.map { SIMD3($0.y, $0.z, $0.x) * 0.62 }
        fish.normals = whole.normals.map { SIMD3($0.y, $0.z, $0.x) }
        for i in fish.extras.indices { fish.extras[i].y = 0 }
        let bites: [Bite] = [(SIMD3(0.040, 0.030, 0.002), 0.034), (SIMD3(0.038, -0.030, -0.003), 0.036)]
        return [[], [bites[0]], bites].map { bitten(fish, $0) }
    }

    private static func bitten(_ whole: MeshPack.Mesh, _ bites: [Bite]) -> MeshPack.Mesh {
        guard !bites.isEmpty else { return whole }
        var mesh = whole
        for (i, p) in whole.points.enumerated() {
            let middle = SIMD3(0, p.y, 0), left = left(of: p - middle, from: middle, bites, atan2(p.z, p.x), p.y / half.y)
            mesh.points[i] = middle + (p - middle) * left
            mesh.extras[i].y = simd_smoothstep(0, 0.12, 1 - left)
        }
        // Where there is none of its skin left it faces as the sides round every corner do on average.
        var ways: [SIMD3<Float>: SIMD3<Float>] = [:]
        for n in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = (0..<3).map { mesh.points[Int(mesh.indices[n + $0])] }, way = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            for corner in corners { ways[corner, default: .zero] += way }
        }
        for i in mesh.points.indices where mesh.extras[i].y > 0 { ways[mesh.points[i]].map { if simd_length($0) > 1e-9 { mesh.normals[i] = simd_normalize($0) } } }
        return mesh
    }

    /// How much there is left of it that way out from its middle, 0 to 1.
    /// - Parameters:
    ///   - angle: which way that is round the stick, and `up` how far up it: no two teeth are alike.
    private static func left(of whole: SIMD3<Float>, from middle: SIMD3<Float>, _ bites: [Bite], _ angle: Float, _ up: Float) -> Float {
        var left: Float = 1
        for (n, bite) in bites.enumerated() {
            let to = bite.at - middle, teeth = 1 + 0.05 * sin(angle * 11 + up * 14 + Float(n)), long = max(simd_length_squared(whole), 1e-8)
            let along = simd_dot(to, whole) / long, off = (bite.wide * teeth) * (bite.wide * teeth) - simd_length_squared(to - whole * along)
            if off > 0, along > 0 { left = min(left, max(along - (off / long).squareRoot(), 0.12)) }
        }
        return left
    }

    private static func piece(_ bites: [Bite], rows: Int = 23, columns: Int = 33, half: SIMD3<Float> = half) -> MeshPack.Mesh {
        var mesh = MeshPack.Mesh()
        for row in 0..<rows {
            // Close together toward the ends, where it goes round.
            let up = -cos(Float(row) / Float(rows - 1) * .pi), round = pow(max(1 - pow(abs(up), 2.5), 0), 0.42)
            for k in 0..<columns {
                let angle = Float(k % (columns - 1)) / Float(columns - 1) * 2 * .pi, way = SIMD2(cos(angle), sin(angle))
                var lump: Float = 1 + 0.10 * sin(angle * 2 + up * 2.1 + 0.6) + 0.06 * sin(angle * 3 - up * 3.7 + 2)
                lump += 0.035 * sin(angle * 5 + up * 6.3) + 0.03 * sin(up * 9 + 1)
                // One end is thinner than the other.
                let size = round * lump * (0.92 - 0.14 * up)
                let middle = SIMD3(0.005 * sin(up * 2.4), up * half.y, 0), whole = SIMD3(way.x * half.x * size, up * half.y * 0.05 * way.x, way.y * half.z * size)
                // As far out from there as there is anything left of it.
                let left = left(of: whole, from: middle, bites, angle, up), inside = simd_smoothstep(0, 0.12, 1 - left)
                mesh.points.append(middle + whole * left)
                mesh.normals.append(simd_normalize(SIMD3(way.x * round, up, way.y * round) + SIMD3(0, up * 0.01, 0)))
                mesh.uvs.append(SIMD2(Float(k) / Float(columns - 1), up * 0.5 + 0.5))
                mesh.extras.append(SIMD2(0.96, inside))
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
        return mesh
    }
}
