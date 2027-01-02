import Foundation
import simd

/// The fishing rod: a long thin stick without its bark, and a cord that is tied to the thin end of it. On that are a float of light wood with a gull's
/// feather in it, a stone that is as good as a pebble, and a hook.
///
/// It goes along y, from the end that is held to the tip. On their back the cord goes down along it and is wound round it with the float under it, and as
/// long as they fish with it there is only the stick of it: see `PackKit.tools`, `Cord` and `Tackle`. **Hands hold it by the numbers here**, so what is drawn is what they have.
enum Rod {
    /// From one end to the other, and how thick it is at the one and at the other.
    static let long: Float = 2.10, thick: Float = 0.023, tip: Float = 0.006
    /// Where the float is bound to it, and the middle of that then. And where the cord is tied to it: it is not quite straight, as it grew.
    static let head: Float = 0.70, home = SIMD3<Float>(0, head, thick * 0.42 + 0.010), end = grown(long)
    /// Where the right hand and the left one have it to fish with.
    static let right: Float = 0.30, left: Float = 0.07
    /// How far any of it is from the straight line between its ends, that far up, on the side that the float is not on.
    static func out(at up: Float) -> Float { 0.5 * simd_mix(thick, tip, up / long) + 0.009 }
    /// Up to where it does not bend, and how much more it does toward its tip.
    static let stiff: Float = 0.30, limber: Float = 2.2
    /// What is bent does not get longer, and so its tip comes down as well.
    static let less = limber * limber / (2 * (2 * limber - 1) * (long - stiff))
    /// How far its tip is from where it would be, if that is bent so far across it. `Shaders.rodShape` has the same for all of it.
    static func bent(_ bend: SIMD3<Float>, along: SIMD3<Float>) -> SIMD3<Float> { bend - along * (less * simd_length_squared(bend)) }
    /// From the middle of the float to the end of its feather, and to where the cord leaves it at the bottom.
    static let feather: Float = 0.185, foot: Float = 0.036

    /// The stick, the float and the cord. Made once: see `PackKit.shapes`.
    static let parts: [MeshPack.Mesh] = made.parts
    /// How many corners there are of the cord after each turn of it, as with an axe.
    static let turns: [Int] = made.turns
    private static let made: (parts: [MeshPack.Mesh], turns: [Int]) = {
        let pole = Self.pole()
        var bound = float
        // Along the stick, with its feather to the thin end.
        bound.move(simd_float4x4(translation: home))
        let wound = cord(pole, bound)
        return ([pole, bound, wound.mesh], wound.turns)
    }()

    /// The stick as they fish with it. The cord goes up it from their hands to its tip, and is tied there.
    static let bare: MeshPack.Mesh = {
        var all = parts[0], cord = rest(from: right + 0.06)
        for y in [long - 0.016, long - 0.010] {
            if let turn = Band(round: all.points, all.indices, middle: grown(y), axis: SIMD3(0, 1, 0), wide: 0.006, thick: 0.0024) { cord.add(turn.mesh, matrix_identity_float4x4) }
        }
        // It bends with the stick, and so it is made of the same.
        for i in cord.extras.indices { cord.extras[i] = SIMD2(2 * Float(Timber.pale) + 1.15, 0.35) }
        all.add(cord, matrix_identity_float4x4)
        return all
    }()

    /// The hook: a twig that somebody has bent and made sharp, and a stone over it on the cord. The end of that is at the top of it, and the cord goes up from there.
    static let hook: MeshPack.Mesh = {
        let bent: [SIMD3<Float>] = (0...10).map { n in
            let turn = Float(n) / 10 * 3.6
            return n == 0 ? SIMD3(0, 0.004, 0) : SIMD3(0.011 - 0.011 * cos(max(turn - 0.5, 0)), -0.034 * min(turn / 0.5, 1) - 0.011 * sin(max(turn - 0.5, 0)), 0)
        }
        var mesh = RackKit.string(bent, thick: 0.0020)
        for i in mesh.extras.indices { mesh.extras[i] = SIMD2(0.75, 0) }
        // As big as a hazelnut, and not quite round.
        var stone = Whittled.stick([(-0.011, 0.05, 0, 1), (-0.0105, 0.45, 0, 1), (-0.007, 0.84, 0, 1), (0, 1, 0, 1), (0.006, 0.86, 0, 1), (0.0095, 0.48, 0, 1), (0.010, 0.05, 0, 1)], thick: 0.019, sides: 8) { _ in .zero }
        for i in stone.extras.indices { stone.extras[i] = SIMD2(0.30 + 0.05 * sin(stone.points[i].x * 900), 1) }
        mesh.add(stone, simd_float4x4(translation: SIMD3(0.004, 0.075, 0)))
        return mesh
    }()

    /// What goes up the stick from there to the tip of it.
    private static func rest(from foot: Float) -> MeshPack.Mesh {
        let path = stride(from: foot, through: long - 0.005, by: 0.19).map { (y: Float) -> SIMD3<Float> in
            let r = simd_mix(thick, tip, pow(y / long, 0.85)) / 2
            return grown(y) + SIMD3(0, 0, r + 0.001)
        }
        return RackKit.string(path, thick: 0.0013, out: SIMD3(1, 0, 0))
    }

    /// How far the middle of it is from the straight line between its ends, that far up: it is not quite straight, as it grew.
    private static func grown(_ up: Float) -> SIMD3<Float> { SIMD3(sin(up * 2.1 + 0.3) * 0.009, up, cos(up * 1.7 + 0.5) * 0.007) }

    /// Thinner and thinner to its tip.
    private static func pole() -> MeshPack.Mesh {
        func thin(_ y: Float) -> Float { simd_mix(1, tip / thick, pow(y / long, 0.85)) }
        let foot: [Whittled.Ring] = [(0, 0.05, 0, 0.5), (0, 0.80, 0, 0.60), (0.005, 1.02, 0, 0.66), (0.016, 1.04, 0, 0.68)]
        // Hands have made it darker where they have it, and there were twigs on it.
        let held: [Whittled.Ring] = stride(from: Float(0.06), through: 2.04, by: 0.066).map { y in
            let near: Float = min(min(abs(y - left), abs(y - right)) / 0.14, 1)
            var knot: Float = 0
            for at in [Float(0.258), 0.588, 0.984, 1.380, 1.710] { knot += exp(-pow((y - at) / 0.02, 2)) }
            return (y, thin(y) * (1 + 0.16 * knot), 0, 0.58 + 0.22 * near - 0.14 * knot)
        }
        let top: [Whittled.Ring] = [(long - 0.02, thin(long) * 1.02, 0, 0.8), (long, thin(long) * 1.15, 0, 0.8), (long, 0.02, 0, 0.8)]
        return Whittled.stick(foot + held + top, thick: thick, sides: 8) { y in SIMD2(grown(y).x, grown(y).z) }
    }

    /// The float: its middle is where it is in the water when nothing pulls at it.
    static let float: MeshPack.Mesh = {
        let body: [Whittled.Ring] = [(-foot, 0.05, 0, 1.0), (-foot, 0.18, 0, 1.0), (-0.030, 0.42, 0, 1.15), (-0.018, 0.80, 0, 1.3), (-0.004, 1, 0, 1.4), (0.010, 0.94, 0, 1.4), (0.022, 0.66, 0, 1.3), (0.031, 0.34, 0, 1.15), (0.034, 0.18, 0, 1.0), (0.034, 0.05, 0, 1.0)]
        var mesh = Whittled.stick(body, thick: 0.027, sides: 10) { _ in .zero }
        // There is only one sheet of this, and nothing of the feather is in the wood.
        for i in mesh.extras.indices { mesh.extras[i] = SIMD2(min((mesh.extras[i].x - 2 * Float(Timber.pale)) / 1.4, 1), 0) }
        mesh.add(vane, matrix_identity_float4x4)
        return mesh
    }()

    /// A feather from a gull's wing, with its quill in the wood: white, a little bent, and wider on the one side of the quill.
    private static let vane: MeshPack.Mesh = {
        let rows = 9, wide: [Float] = [-0.013, 0, 0.020]
        var mesh = MeshPack.Mesh()
        // The two sides of it are two sheets: what it is painted with is not to be seen from behind.
        for side in [Float(1), -1] {
            let start = UInt32(mesh.points.count)
            for row in 0..<rows {
                let t = Float(row) / Float(rows - 1), y = 0.028 + (feather - 0.028) * t, bent = 0.018 * t * t
                // Bare at the foot, and round at the end.
                let full = simd_smoothstep(0.10, 0.34, t) * (1 - pow(max(t - 0.62, 0) / 0.38, 2.2) * 0.96)
                for (k, out) in wide.enumerated() {
                    let x = out == 0 ? 0 : (out < 0 ? -1 : 1) * 0.0016 + out * full
                    mesh.points.append(SIMD3(x + bent, y + abs(out) * full * 0.5, side * 0.0006 + abs(out) * full * 0.25))
                    mesh.normals.append(SIMD3(Float(k - 1) * 0.35, 0, side))
                    mesh.uvs.append(SIMD2(0.70 + x * 1.5, 0.34 + y * 0.8))
                    // Black at the end of it, as the wings of those gulls are: so it can be seen before a bright sea and before a dark one.
                    mesh.extras.append(SIMD2((out == 0 ? 0.86 : 0.98) * simd_mix(1, 0.07, simd_smoothstep(0.74, 0.80, t)), 1))
                }
            }
            for row in 0..<UInt32(rows - 1) {
                for k in 0..<UInt32(2) {
                    let a = start + row * 3 + k, c = a + 3
                    mesh.indices += side > 0 ? [a, a + 1, c, a + 1, c + 1, c] : [a, c, a + 1, a + 1, c, c + 1]
                }
            }
        }
        for i in mesh.normals.indices { mesh.normals[i] = simd_normalize(mesh.normals[i]) }
        return mesh
    }()

    /// Round the stick and the float, turn beside turn, and from there along the stick to the tip of it and round that.
    private static func cord(_ pole: MeshPack.Mesh, _ float: MeshPack.Mesh) -> (mesh: MeshPack.Mesh, turns: [Int]) {
        var both = pole, all = MeshPack.Mesh(), turns: [Int] = []
        both.add(float, matrix_identity_float4x4)
        func wind(_ axis: SIMD3<Float>, _ at: SIMD3<Float>, _ wide: Float = 0.0075) {
            if let turn = Band(round: both.points, both.indices, middle: at, axis: axis, wide: wide, thick: 0.0024) { all.add(turn.mesh, matrix_identity_float4x4) }
        }
        for n in 0..<10 {
            let y = head - 0.026 + Float(n) * 0.0062
            wind(simd_normalize(SIMD3(n % 2 == 0 ? 0.06 : -0.06, 1, 0)), grown(y))
            if n == 9 {
                // What is left of it goes up the stick.
                all.add(rest(from: head + 0.03), matrix_identity_float4x4)
                for y in [long - 0.016, long - 0.010] { wind(SIMD3(0, 1, 0), grown(y), 0.006) }
            }
            turns.append(all.indices.count)
        }
        return (all, turns)
    }
}
