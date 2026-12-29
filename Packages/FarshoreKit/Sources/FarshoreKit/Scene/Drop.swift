import Foundation
import simd

/// A log on its way to where it comes to lie: out of a trunk that has gone to pieces, or out of somebody's
/// hands.
///
/// It is worked out and not simulated, as all of `Fall` is: where it ends is known before it has left.
struct Drop {
    let from: simd_float4x4, to: simd_float4x4
    /// How long it takes to hit what it comes down on.
    let long: Double
    /// How much of the way down, and of the way there, it would have got if it had gone on as fast as it was
    /// when it came loose: 1 is all of it.
    private let down: Float, on: Float
    /// And how much higher up it is than that on the way, in metres: a quarter of this in the middle.
    private var arc: Float = 0

    private static let gravity = 9.8, least = 0.12
    /// How long it is off the ground again once it has hit it.
    private static let hop = 0.16
    /// When it lies still.
    var over: Double { long + Self.hop }

    /// Nothing holds it up any more, and it goes apart from the ones next to it.
    init(from: simd_float4x4, to: simd_float4x4) {
        let far = Double(max(from.columns.3.y - to.columns.3.y, 0))
        (self.from, self.to) = (from, to)
        long = max((2 * far / Self.gravity).squareRoot(), Self.least)
        (down, on) = (0, 2)
    }

    /// Somebody lets go of it, and it was as fast as that.
    init(from: simd_float4x4, to: simd_float4x4, at speed: SIMD3<Float>) {
        let way = simd_make_float3(to.columns.3 - from.columns.3), far = Double(max(-way.y, 0)), up = Double(speed.y)
        (self.from, self.to) = (from, to)
        long = max((up + (up * up + 2 * Self.gravity * far).squareRoot()) / Self.gravity, Self.least)
        down = far > 0.01 ? min(max(Float(-up * long / far), -2), 1) : 0
        // Whoever throws it a little too hard or not hard enough does not see that. It does not come back, and it
        // does not go faster and faster.
        let level = SIMD2(way.x, way.z), off = simd_length(level)
        on = off > 0.01 ? min(max(simd_dot(SIMD2(speed.x, speed.z), level / off) * Float(long) / off, 0.6), 2) : 1
    }

    /// Something throws it there, in an arc that takes so long. That may be higher up.
    init(from: simd_float4x4, to: simd_float4x4, in seconds: Double) {
        (self.from, self.to, long) = (from, to, seconds)
        (down, on, arc) = (1, 1, Float(Self.gravity * seconds * seconds / 2))
    }

    /// Where it is so long after it has come loose.
    func at(_ time: Double) -> simd_float4x4 {
        let t = Float(min(max(time / long, 0), 1)), size = simd_length(simd_make_float3(to.columns.0)), a = from.columns.3, b = to.columns.3, far = a.y - b.y
        let again = Float(min(max((time - long) / Self.hop, 0), 1)), up = 4 * again * (1 - again) * min(max(far, 0) * 0.12, 0.03)
        func turn(_ lie: simd_float4x4) -> simd_quatf {
            let x = simd_make_float3(lie.columns.0) / size, y = simd_make_float3(lie.columns.1) / size
            return simd_quatf(simd_float3x3(x, y, simd_cross(x, y)))
        }
        /// So much of the way, for something that was that fast at first.
        func part(_ fast: Float) -> Float { t * (fast + (1 - fast) * t) }
        let out = part(on), low = part(down)
        var lie = simd_float4x4(simd_slerp(turn(from), turn(to), out))
        lie.columns.0 *= size
        lie.columns.1 *= size
        lie.columns.2 *= size
        lie.columns.3 = SIMD4(a.x + (b.x - a.x) * out, a.y + (b.y - a.y) * low + arc * t * (1 - t) + up, a.z + (b.z - a.z) * out, 1)
        return lie
    }
}
