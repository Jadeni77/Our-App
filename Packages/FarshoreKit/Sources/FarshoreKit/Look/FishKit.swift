import Foundation
import SceneKit
import simd

/// A sea bass, as it is in the water and out of it: see `Tools/farshore-assets/fish/make.py`.
///
/// Its head is along z and its back along y. It has no bones: it is bent as it is drawn, by what `Shaders.fishShape` is told, and for that every one that
/// moves has a material of its own.
///
/// It is drawn like anything else that is not see-through, and the sea comes over it. And then once more: see `Shaders.fishUnder`.
final class FishKit {
    /// From its mouth to the end of its tail, and how much of that is in front of its middle.
    static let long: Float = 0.45, ahead: Float = 0.18
    private let near: MeshPack.Mesh, far: MeshPack.Mesh, bundle: Bundle

    /// - Returns: `nil` if there is no picture of one. The island has none then.
    init?(in bundle: Bundle) {
        guard let pack = MeshPack(named: "fish", in: bundle), let near = pack.mesh("fish"), let far = pack.mesh("fish-far") else { return nil }
        (self.near, self.far, self.bundle) = (near, far, bundle)
    }

    /// One that swims, jumps or hangs on a cord: as it is from near by and from farther off, what both of these are painted with, and how dark it is in the sea.
    /// None of that is anybody else's.
    func swimmer() -> (near: SCNGeometry, far: SCNGeometry, paint: SCNMaterial, dark: SCNMaterial) {
        let one = (near: near.geometry(), far: far.geometry(), paint: Self.paint(in: bundle), dark: Self.dark())
        for shape in [one.near, one.far] { shape.materials = [one.paint] }
        return one
    }

    private static func dark() -> SCNMaterial {
        let dark = SCNMaterial()
        dark.name = "fish in the sea"
        dark.lightingModel = .constant
        dark.blendMode = .alpha
        dark.writesToDepthBuffer = false
        dark.isDoubleSided = true
        dark.shaderModifiers = [.geometry: Shaders.fishShape, .fragment: Shaders.fishUnder]
        for key in ["fishIn", "fishBend"] { dark.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: key) }
        return dark
    }

    /// What one is painted with, in the water, in somebody's hand, over a fire and on a rack.
    static func paint(in bundle: Bundle) -> SCNMaterial {
        let paint = IslandLook.outdoors(surface: Shaders.fishSkin, geometry: Shaders.fishShape)
        paint.name = "fish"
        paint.lightingModel = .physicallyBased
        // Its fins are as thin as paper.
        paint.isDoubleSided = true
        paint.setValue(Textures.property(Textures.color("fish", in: bundle)), forKey: "fishColors")
        paint.setValue(Textures.property(Textures.data("noise", "png", in: bundle)), forKey: "roastNoise")
        for key in ["roastLook", "fishBend"] { paint.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: key) }
        return paint
    }
}

extension Shaders {
    /// How a fish is bent.
    ///
    /// fishBend: x how far its tail goes to either side as it swims, in metres, y where in that it is, in radians, z how far all of it is bent to its left,
    /// as one over metres, and w how far the fins at its sides are up.
    static let fishShape = """
    #pragma arguments
    float4 fishBend;
    #pragma varyings
    float2 fsFishUV;
    #pragma body
    float3 fsP = _geometry.position.xyz, fsN = _geometry.normal;
    // From its mouth on, and the farther back the more of it goes to and fro.
    float fsBack = saturate((\(FishKit.ahead) - fsP.z) / \(FishKit.long)), fsWide = fishBend.x * (0.12 + 0.88 * fsBack * fsBack), fsWave = fishBend.y - fsBack * 5.6;
    float fsOff = fsWide * sin(fsWave) + fishBend.z * fsP.z * fsP.z;
    float fsSlope = (fsWide * cos(fsWave) * 5.6 - fishBend.x * 1.76 * fsBack * sin(fsWave)) / \(FishKit.long) + 2.0 * fishBend.z * fsP.z;
    float fsEven = 1.0 / sqrt(1.0 + fsSlope * fsSlope);
    fsP.y += _geometry.texcoords[1].y * fishBend.w;
    _geometry.position.xyz = float3(fsOff + fsP.x * fsEven, fsP.y, fsP.z - fsP.x * fsSlope * fsEven);
    _geometry.normal = float3((fsN.x + fsN.z * fsSlope) * fsEven, fsN.y, (fsN.z - fsN.x * fsSlope) * fsEven);
    out.fsFishUV = _geometry.texcoords[0];
    """

    /// What there is of a fish that is in the sea, when that has been drawn over it. **The sea is as clear as it is deep**, whatever is in it: a fish half-way down
    /// would be as hard to see as the sand under it. So where one is, it gets as dark as it would be with only the water in it that is over the fish.
    ///
    /// fishIn: x how high the sea stands there, and y how deep it is.
    static let fishUnder = """
    #pragma transparent
    #pragma arguments
    float4 fishIn;
    #pragma body
    float3 fsAt = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz, fsEye = scn_frame.inverseViewTransform[3].xyz;
    float fsUnder = fishIn.x - fsAt.y, fsSteep = saturate(normalize(fsEye - fsAt).y), fsIn = 1.0 - \(mirror("fsSteep"));
    float fsAll = \(clear("fishIn.y", "fsSteep")) * fsIn, fsHalf = \(clear("fsUnder", "fsSteep")) * fsIn;
    _output.color = float4(0.0, 0.0, 0.0, fsUnder > 0.0 ? saturate((fsHalf - fsAll) / (1.0 - fsAll)) : 0.0);
    """

    /// Dark on its back, and silver at its sides. Over a fire it gets brown.
    ///
    /// roastLook: x how brown it is, 0 to 1.
    static let fishSkin = """
    #pragma arguments
    texture2d<float> fishColors;
    texture2d<float> roastNoise;
    float4 roastLook;
    #pragma body
    constexpr sampler fsScales(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
    constexpr sampler fsHard(filter::linear, mip_filter::linear, address::repeat);
    float3 fsC = fishColors.sample(fsScales, in.fsFishUV).rgb, fsFine = roastNoise.sample(fsHard, in.fsFishUV * float2(9.0, 4.5)).rgb;
    float fsBright = smoothstep(0.16, 0.52, dot(fsC, float3(0.30, 0.59, 0.11)));
    float fsHere = smoothstep(0.0, 0.5, roastLook.x * 1.4 - fsFine.r * 0.5), fsBlack = smoothstep(0.70, 1.0, fsFine.g * 0.6 + roastLook.x * 0.4) * roastLook.x;
    fsC = mix(fsC, mix(fsC * float3(0.62, 0.36, 0.17) + float3(0.055, 0.022, 0.006), float3(0.020, 0.012, 0.008), fsBlack), fsHere);
    _surface.diffuse = float4(fsC, 1.0);
    _surface.roughness = mix(mix(0.50, 0.24, fsBright), 0.55, fsHere);
    _surface.metalness = 0.45 * fsBright * (1.0 - fsHere);
    """
}
