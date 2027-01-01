import Foundation
import SceneKit
import simd

/// What a trap is made of, made once and lent to each of them: see `Trap`.
///
/// **Two sticks across two others, and each pair of them a little shorter and farther in,** until three more shut it at the top. What holds all that together is a cord from one
/// corner over the top to the other one. One more stick keeps the front of it up.
///
/// It is in the space of the trap, and as it is when it has come down: the ground under the middle of it is at 0, and +z is out of its mouth.
final class TrapKit {
    /// All of the cage, and what it stands on as long as it is up.
    let cage: SCNGeometry, prop: SCNGeometry
    /// The cage in pieces, for as long as somebody is putting it together: each of its sticks, from the bottom up, and the cord.
    let sticks: [SCNGeometry], cord: SCNGeometry
    let bark: SCNMaterial, string: SCNMaterial
    var outdoors: [SCNMaterial] { [bark, string] }

    init(_ props: Props, in bundle: Bundle) {
        (bark, string) = (props.carried(.bark), PackKit.sacking(in: bundle))
        let (bark, string) = (bark, string), sticks = Self.sticks.enumerated().map { Self.mesh(of: $1, seed: UInt64($0)) }, cords = Self.cords()
        var wood = MeshPack.Mesh()
        for stick in sticks { wood.add(stick, matrix_identity_float4x4) }
        cage = RackKit.geometry([wood, cords], [bark, string])
        prop = RackKit.geometry([Self.mesh(of: Self.prop, seed: 40)], [bark])
        self.sticks = sticks.map { RackKit.geometry([$0], [bark]) }
        cord = RackKit.geometry([cords], [string])
    }

    typealias Stick = (from: SIMD3<Float>, to: SIMD3<Float>, thick: Float)
    /// How many pairs of them there are, how much farther in and how much higher each of those is than the one before.
    static let pairs = 10
    private static let inward: Float = 0.034, higher: Float = 0.0315
    private static func off(_ pair: Int) -> Float { Float(Trap.half) - inward * Float(pair) }
    private static func high(_ pair: Int) -> Float { 0.016 + higher * Float(pair) }

    /// Of each pair the one on the right or at the back comes first. The lowest of them go from left to right, or there would be nothing at the front to lift it by.
    static let sticks: [Stick] = {
        var random = SeededRandom(seed: 0x74A9)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        func stick(_ off: Float, _ high: Float, long: Float, isAcross: Bool) -> Stick {
            let slant = between(-0.008, 0.008), (near, far) = (-long + between(-0.018, 0.018), long + between(-0.018, 0.018)), thick = between(0.029, 0.036)
            func at(_ along: Float, _ off: Float) -> SIMD3<Float> { isAcross ? SIMD3(along, high, off) : SIMD3(off, high, along) }
            return random.nextDouble() < 0.5 ? (at(near, off - slant), at(far, off + slant), thick) : (at(far, off + slant), at(near, off - slant), thick)
        }
        let layers = (0..<pairs).flatMap { pair in [1, -1].map { side in stick(off(pair) * (pair % 2 == 0 ? -side : side), high(pair), long: off(pair) + 0.082, isAcross: pair % 2 == 0) } }
        return layers + [Float(0.066), 0, -0.066].map { stick($0, high(pairs), long: off(pairs - 1) + 0.055, isAcross: true) }
    }()

    private static func mesh(of stick: Stick, seed: UInt64) -> MeshPack.Mesh {
        var random = SeededRandom(seed: 0x57C1 &+ seed * 37)
        let long = simd_distance(stick.from, stick.to) / (2 * PackKit.half)
        var mesh = PackKit.stick(&random, long: long, sides: 7, rings: max(Int(long * 15), 5))
        mesh.move(RackKit.laid(mesh, from: stick.from, to: stick.to, thick: stick.thick, roll: Float(seed) * 1.3))
        return mesh
    }

    /// In the corner between the ends of two sticks up to the top, over that, and down on the other side: two of them, and they cross up there.
    private static func cords() -> MeshPack.Mesh {
        var all = MeshPack.Mesh()
        for side in [Float(-1), 1] {
            let up = (0..<pairs).map { pair in let out = off(pair) + 0.021; return SIMD3(side * out, high(pair), out) } + [SIMD3(side * 0.085, high(pairs) + 0.014, 0.085), SIMD3(side * 0.02, high(pairs) + 0.0215, 0.02)]
            let path = up + up.reversed().map { $0 * SIMD3(-1, 1, -1) }
            all.add(RackKit.string(path, thick: 0.0042, out: simd_normalize(SIMD3(-1, 0, side))), matrix_identity_float4x4)
        }
        return all
    }

    // MARK: - Up and down

    /// How far its front is up, as an angle round the edge at the back of it.
    static let open: Float = 0.60
    static func raised(_ angle: Float) -> simd_float4x4 {
        let back = simd_float4x4(translation: SIMD3(0, 0, -Float(Trap.half)))
        return back * simd_float4x4(simd_quatf(angle: -angle, axis: SIMD3(1, 0, 0))) * back.inverse
    }
    /// Where the front edge of it is that far up, so far on the right of the middle.
    static func edge(_ angle: Float, _ right: Float) -> SIMD3<Float> { simd_make_float3(raised(angle) * SIMD4(right, high(0), off(0), 1)) }
    /// From the ground up to under that, and beside the middle of it: that is where a hare goes in.
    static let prop: Stick = { let top = edge(open, 0.262) - SIMD3(0, 0.018, 0); return (SIMD3(0.285, -0.006, top.z + 0.045), top, 0.029) }()
}
