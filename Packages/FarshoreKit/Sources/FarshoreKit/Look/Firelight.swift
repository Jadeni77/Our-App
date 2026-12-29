import Foundation
import SceneKit
import simd

/// The light of the fires, on everything outdoors that it can fall on: the ground,
/// what stands on it, and water.
///
/// SceneKit has lamps, and for this they are no use. What is painted "physically
/// based" they light by the square of the distance, so that a face two steps from
/// the flames is burnt out before the far side of the camp can be seen at all.
/// Leaves and grass, which are painted another way, they light by another law
/// altogether and a hundred times less. So this is the one light the game works
/// out for itself: the same on whatever it falls on, gentle enough up close to be
/// looked at, and stopped by whoever stands in it.
struct Firelight {
    /// Where the middle of the flames is and how brightly they burn, nearest first.
    let fires: [SIMD4<Float>]
    /// Whoever stands in it: where their feet are, and how high their head is above
    /// them. No height, nobody.
    let body: SIMD4<Float>
    /// Which way they look.
    private let ahead: SIMD3<Float>

    /// How many of them a material has room for.
    static let most = 3

    /// Metres. **Referenced, never restated.** `fireWarmthRadius` is the line
    /// between "this fire keeps you alive" and "it does not". Light dies away long
    /// before it ends, so the end is set past the line: where the glow *looks*
    /// finished is where the warmth is.
    static let reach = Float(ProximityRules.fireWarmthRadius * 1.5)

    /// Metres above the stones: half way up the flames.
    static let height: Float = 0.75

    /// By day the sun is several times any fire, so this is only enough to warm the
    /// stones round it; after dark it is the whole reason a fire is worth building.
    static let byDay: Float = 10, byNight: Float = 25

    /// How brightly one burns at that hour. What drowns it is the sun on the sand, so
    /// it comes up as that goes down, a good while before the sky is dark; and the
    /// moon is not bright enough to matter.
    static func strength(_ sky: SkyState) -> Float {
        simd_mix(byNight, byDay, simd_smoothstep(0.1, 1, sky.onTheGround))
    }

    init(fires: [SIMD4<Float>], seenFrom eye: SIMD3<Float>, body: SIMD4<Float>, facing: Double = 0) {
        func away(_ fire: SIMD4<Float>) -> Float { simd_distance_squared(SIMD3(fire.x, fire.y, fire.z), eye) }
        self.fires = Array(fires.sorted { away($0) < away($1) }.prefix(Self.most))
        self.body = body
        ahead = SIMD3(Float(sin(facing)), 0, Float(cos(facing)))
    }

    /// What it falls on: anything at all, whoever stands in it, or what they have on their back.
    enum Thing { case any, them, load }

    /// As a material is given it: a column for each fire, and the last for whoever
    /// is in the way.
    ///
    /// Nobody stands in their own light, but what is on their back does. It lies closer to them
    /// than they are wide in this, so for that they stand a little further forward: or they
    /// would keep the light off it that comes from behind them, too.
    func columns(for thing: Thing) -> NSValue {
        func fire(_ i: Int) -> SIMD4<Float> { i < fires.count ? fires[i] : .zero }
        let body = thing == .them ? .zero : thing == .load ? self.body + SIMD4(ahead * 0.12, 0) : self.body
        return NSValue(scnMatrix4: SCNMatrix4(simd_float4x4(fire(0), fire(1), fire(2), body)))
    }
}

extension Shaders {
    /// How much light from `l` a surface keeps that is seen edge-on, with the light
    /// behind it. There the top of a fold is less than a pixel wide, and what reaches it
    /// is not to be trusted: by firelight it comes and goes along an edge as a row of
    /// sparks, and the sun gets to it straight through whoever is in the way.
    ///
    /// Asked once as a surface is made and once as it is lit. SceneKit makes one program
    /// of the two, and there it may only be said once.
    static let fold = """
    #ifndef FS_FOLD
    #define FS_FOLD
    static float fsBehind(float3 v, float3 l) { return smoothstep(0.1, 0.7, -dot(v, l)); }
    static float fsFold(float3 n, float3 v, float3 l) {
        return mix(1.0, smoothstep(0.0, 0.25, dot(n, v)), fsBehind(v, l));
    }
    // How much of such an edge a surface is. That is lit as what faces the camera is, which is
    // what the light is behind. The top of a shoulder is edge-on as well, but it faces the
    // sky, and there the sun belongs.
    static float fsHem(float3 n, float3 v, float3 l, float3 sky) {
        return (1.0 - fsFold(n, v, l)) * (1.0 - smoothstep(0.2, 0.6, dot(n, sky)));
    }
    #endif
    """

    static let firelight = """
    \(fold)
    /// How much of a fire can be seen from there, past whoever stands in between.
    /// They are as wide as people are at that height, and on their knees, which is
    /// when their head is so low, wider near the ground: there their knees and feet
    /// are, with room between them. A flame is not a point: the nearer to it they
    /// stand, the softer the edge of the shadow.
    static float fsPast(float3 at, float3 fire, float4 body) {
        if (body.w <= 0.0) { return 1.0; }
        // Where the line from here to the fire comes nearest to the line from their
        // feet to their head: `s` of the way along the one, `t` up the other.
        float3 along = fire - at, off = at - body.xyz;
        float a = dot(along, along), b = along.y * body.w, c = dot(along, off), e = body.w * body.w, f = off.y * body.w;
        float s = saturate((b * f - c * e) / max(a * e - b * b, 1e-4));
        float t = saturate((b * s + f) / e);
        s = saturate((b * t - c) / a);
        float3 gap = off + along * s;
        gap.y -= t * body.w;
        float knees = 1.0 - smoothstep(1.25, 1.50, body.w), up = smoothstep(0.35, 0.72, t);
        float wide = mix(mix(mix(0.13, 0.30, knees), 0.22, up), 0.095, smoothstep(0.80, 0.87, t));
        float blur = 0.02 + 0.10 * knees * (1.0 - up) + 0.30 * s;
        return smoothstep(wide - blur, wide + blur, length(gap));
    }

    /// What the fires add to a surface, in the world: where it is, which way it
    /// faces, which way the camera is, what colour it is, how rough, and how much
    /// light comes through it from behind.
    static float3 fsByFire(float3 at, float3 n, float3 v, float3 paint, float rough, float through, float4x4 fires) {
        float3 sum = float3(0.0);
        for (int i = 0; i < \(Firelight.most); i++) {
            float4 fire = fires[i];
            if (fire.w <= 0.0) { break; }
            float3 to = fire.xyz - at;
            float far = dot(to, to), end = far / \(Firelight.reach * Firelight.reach);
            if (end >= 1.0) { continue; }
            float3 l = to * rsqrt(far);
            // By the square of the distance only once it is well away: right beside
            // the flames that would burn everything out, and leave the rest dark.
            float blaze = fire.w * (1.0 - end * end) * (1.0 - end * end) / (far + 7.0);
            // They are as big as you are, and not a point, so that light creeps a
            // little way round. Only a little: it is because they are so low that
            // the ground gets dark as quickly as it does.
            float facing = dot(n, l);
            float3 got = paint * saturate((facing + 0.12) / 1.12);
            if (through > 0.0) {
                got += paint * float3(0.95, 1.0, 0.42) * through * (saturate(-facing) * 0.45 + 0.8 * pow(saturate(-dot(v, l)), 3.0));
            } else {
                // A leaf has no shine: the sun gives it none either.
                float3 h = normalize(l + v);
                float shine = saturate(dot(n, h)), across = saturate(dot(l, h)), k = max(rough * rough, 0.03);
                k *= k;
                float q = shine * shine * (k - 1.0) + 1.00001;
                got += 0.04 * min(k / (q * q * max(0.1, across * across) * (rough * 4.0 + 2.0)), 12.0) * saturate(facing * 4.0);
                got *= fsFold(n, v, l);
            }
            float3 hue = mix(float3(1.0, 0.37, 0.10), float3(1.0, 0.56, 0.24), saturate(blaze * 0.35));
            sum += got * hue * blaze * fsPast(at, fire.xyz, fires[\(Firelight.most)]);
        }
        return sum;
    }

    /// As much light as there is room for in a picture. SceneKit cuts off whatever is
    /// brighter than white, one colour at a time, so that a bright orange turns yellow
    /// and then has no shape left at all. This lets it down gently instead, half way
    /// between keeping its colour and going white the way film does. `white` is how
    /// bright that is at this hour.
    static float3 fsEased(float3 x) {
        float3 over = max(x - 0.7, 0.0) / 0.3;
        return min(x, 0.7) + 0.3 * over / (1.0 + over);
    }
    static float3 fsFitted(float3 c, float white) {
        c = max(c, 0.0) / white;
        float most = max(max(c.r, c.g), max(c.b, 1e-4));
        return mix(c * (fsEased(float3(most)).x / most), fsEased(c), 0.5) * white;
    }

    /// A surface as the sky lit it, by firelight as well. Only what the fires add to it
    /// is made to fit: sand at noon is very nearly white, and has to stay that way.
    static float3 fsWithFire(float3 seen, float3 lit, float white) {
        if (dot(lit, float3(1.0)) <= 0.0) { return seen; }
        return seen + fsFitted(seen + lit, white) - fsFitted(seen, white);
    }
    """
}
