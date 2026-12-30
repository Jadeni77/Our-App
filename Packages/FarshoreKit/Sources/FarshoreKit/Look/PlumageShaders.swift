import SceneKit

/// What a gull wears: feathers, and a bill and two feet that have none.
enum Plumage {
    /// - Parameter name: which of its two bodies.
    static func material(_ name: String, in bundle: Bundle) -> SCNMaterial {
        let material = IslandLook.outdoors(surface: Shaders.plumage, geometry: Shaders.personShape)
        material.name = name
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color(name, in: bundle)), forKey: "plumeColor")
        // Nowhere, until somebody says.
        for light in ["coatSun", "coatGround", "coatKey"] { material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: light) }
        return material
    }
}

extension Shaders {
    /// coatSun and coatGround: as in `coat`. coatKey: how bright the sun is, or the moon, straight from there.
    static let plumage = downy("plumeColor", soft: 0.30, under: 0.45, roughness: 0.72, keys: "float4 coatKey;", through: """
    // The long feathers of open wings are as thin as paper. All of those are in one quarter of the picture.
    float fsThin = step(in.fsSkinUV.x, 0.5) * step(in.fsSkinUV.y, 0.5);
    fsLight += coatKey.rgb * saturate(-dot(fsN, fsSun)) * 0.40 * fsThin;
    """)

    /// What feathers and hair have in common, painted with one picture.
    /// - Parameters:
    ///   - soft: how far its edges turn to whoever looks.
    ///   - under: how much less of the sky there is for what faces the ground.
    ///   - through: more light on it, besides that from the ground. `keys` are the values that it needs.
    static func downy(_ picture: String, soft: Double, under: Double, roughness: Double, keys: String = "", through: String = "") -> String {
        """
        #pragma arguments
        texture2d<float> \(picture);
        float4 coatSun;
        float4 coatGround;
        \(keys)
        #pragma declaration
        \(fold)
        #pragma body
        constexpr sampler fsDown(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
        float3 fsC = \(picture).sample(fsDown, in.fsSkinUV).rgb;
        float3 fsN = normalize(_surface.normal);
        float3 fsSun = (scn_frame.viewTransform * float4(coatSun.xyz, 0.0)).xyz;
        // It has no sharp edge, and is as bright there as where it faces whoever looks.
        float fsFacing = saturate(dot(fsN, _surface.view));
        fsN = normalize(fsN + _surface.view * \(soft) * (1.0 - fsFacing));
        _surface.normal = normalize(mix(fsN, _surface.view, fsHem(fsN, _surface.view, fsSun, scn_frame.viewTransform[1].xyz)));
        _surface.diffuse = float4(fsC, 1.0);
        // What faces the ground sees less of the sky, and more of the ground in the sun.
        float fsUnder = 0.5 - 0.5 * dot(fsN, scn_frame.viewTransform[1].xyz);
        _surface.ambientOcclusion = 1.0 - \(under) * fsUnder;
        float3 fsLight = coatGround.rgb * fsUnder;
        \(through)
        _surface.emission = float4(fsC * fsLight, 1.0);
        _surface.roughness = \(roughness);
        _surface.metalness = 0.0;
        """
    }
}
