import SceneKit

/// What a crab is made of, as far as one can see. It has just come out of the sea.
enum Shell {
    static func material(in bundle: Bundle) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "crab"
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color("crab", in: bundle)), forKey: "shellColor")
        return IslandLook.outdoors(material, surface: Shaders.shell, geometry: Shaders.personShape)
    }
}

extension Shaders {
    static let shell = """
    #pragma arguments
    texture2d<float> shellColor;
    #pragma body
    constexpr sampler fsShell(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
    _surface.diffuse = float4(shellColor.sample(fsShell, in.fsSkinUV).rgb, 1.0);
    // Its belly is near the ground, and little light gets there.
    float fsUnder = 0.5 - 0.5 * dot(normalize(_surface.normal), scn_frame.viewTransform[1].xyz);
    _surface.ambientOcclusion = 1.0 - 0.65 * fsUnder;
    // It is wet, and shines a little.
    _surface.roughness = 0.42;
    _surface.metalness = 0.0;
    """
}
