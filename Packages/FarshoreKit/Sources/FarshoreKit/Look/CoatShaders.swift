import SceneKit

/// What a deer wears: hair for the most part, and horn, antler, a nose and two eyes.
enum Coat {
    static func material(in bundle: Bundle) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "coat"
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color("deer", in: bundle)), forKey: "coatColor")
        material.setValue(Textures.property(Textures.data("deer-n", in: bundle)), forKey: "coatShape")
        // Nowhere, until somebody says.
        for light in ["coatSun", "coatGround"] { material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: light) }
        return IslandLook.outdoors(material, surface: Shaders.coat, geometry: Shaders.personShape)
    }
}

extension Shaders {
    /// coatSun: which way the sun is, or the moon. coatGround: what the ground throws back of its light.
    static let coat = """
    #pragma arguments
    texture2d<float> coatColor;
    texture2d<float> coatShape;
    float4 coatSun;
    float4 coatGround;
    #pragma declaration
    \(relief)
    \(fold)
    #pragma body
    constexpr sampler fsCoat(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    float3 fsC = coatColor.sample(fsCoat, in.fsSkinUV).rgb;
    float3 fsK = coatShape.sample(fsCoat, in.fsSkinUV).rgb;
    float fsBend = length(fwidth(normalize(_surface.normal)));
    float3 fsN = fsRelief(normalize(_surface.normal), _surface.position, in.fsSkinUV, fsK.rg * 2.0 - 1.0);
    // Nothing about it is as matte as its hair.
    float fsHairy = smoothstep(0.62, 0.80, fsK.b);
    // Its edges are not sharp: hair stands off there, and is as bright as what is turned to whoever looks.
    float fsFacing = saturate(dot(fsN, _surface.view));
    fsN = normalize(fsN + _surface.view * 0.35 * fsHairy * (1.0 - fsFacing));
    // As with people, the light of a sun behind it comes through its shadow at the edges.
    float3 fsSun = (scn_frame.viewTransform * float4(coatSun.xyz, 0.0)).xyz;
    float fsEdge = fsHem(fsN, _surface.view, fsSun, scn_frame.viewTransform[1].xyz);
    float fsThin = smoothstep(0.5, 1.0, fsBend) * fsBehind(_surface.view, fsSun);
    _surface.normal = normalize(mix(fsN, _surface.view, max(fsEdge, fsThin)));
    _surface.diffuse = float4(fsC, 1.0);
    // What faces the ground sees less of the sky, and more of the ground in the sun, which is warm. Without that the white underneath them would be
    // as blue in the shade as the sky.
    float fsUnder = 0.5 - 0.5 * dot(fsN, scn_frame.viewTransform[1].xyz);
    _surface.ambientOcclusion = 1.0 - 0.6 * fsUnder;
    _surface.emission = float4(fsC * coatGround.rgb * fsUnder, 1.0);
    // An eye is a mirror as big as a dot from a few steps away, and would flash like one.
    float fsFar = saturate(length(_surface.position) / 12.0);
    _surface.roughness = clamp(fsK.b, mix(0.08, 0.35, fsFar), 1.0);
    _surface.metalness = 0.0;
    """
}
