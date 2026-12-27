import SceneKit
import simd

/// A piece of the ground that has a roof over it: there are dry leaves on it, and nothing grows there. What paints the ground and
/// what grows on it ask for it in the same words (`Shaders.floors`), so that the one begins where the other ends.
struct Floor: Equatable {
    /// From above: the middle of it, and how far it is from there to its one side, and which way.
    let middle: SIMD2<Float>, side: SIMD2<Float>
    /// How far from the middle to its front.
    let deep: Float

    /// The ones nearest to there, for the shaders: a column for each of them. How deep they are is in the last one, and how many.
    static func columns(_ floors: [Floor], seenFrom eye: SIMD3<Float> = .zero) -> NSValue {
        func away(_ floor: Floor) -> Float { simd_distance(floor.middle, SIMD2(eye.x, eye.z)) }
        let near = floors.count > ShelterRules.most ? Array(floors.sorted { away($0) < away($1) }.prefix(ShelterRules.most)) : floors
        var all = simd_float4x4()
        for (i, floor) in near.enumerated() {
            all[i] = SIMD4(lowHalf: floor.middle, highHalf: floor.side)
            all[3][i] = floor.deep
        }
        all[3][3] = Float(near.count)
        return NSValue(scnMatrix4: SCNMatrix4(all))
    }
}

extension Shaders {
    /// How far a spot is from the next one of them, and less than nothing on it.
    static let floors = """
    static float fsOffFloors(float2 spot, float4x4 floors) {
        float off = 1000.0;
        for (int i = 0; i < int(floors[3].w); i++) {
            float wide = max(length(floors[i].zw), 1e-4);
            float2 way = spot - floors[i].xy, along = floors[i].zw / wide;
            float2 over = abs(float2(dot(way, along), way.x * along.y - way.y * along.x)) - float2(wide, floors[3][i]);
            off = min(off, length(max(over, 0.0)) + min(max(over.x, over.y), 0.0));
        }
        return off;
    }
    """
}
