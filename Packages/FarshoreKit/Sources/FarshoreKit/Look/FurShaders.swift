import SceneKit

/// What a hare wears: hair, and nothing else.
enum Fur {
    /// - Parameter name: which of its two bodies.
    static func material(_ name: String, in bundle: Bundle) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = name
        material.lightingModel = .physicallyBased
        material.setValue(Textures.property(Textures.color(name, in: bundle)), forKey: "furColor")
        // Nowhere, until somebody says.
        for light in ["coatSun", "coatGround"] { material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: light) }
        return IslandLook.outdoors(material, surface: Shaders.fur, geometry: Shaders.personShape)
    }
}

extension Shaders {
    /// coatSun and coatGround: as in `coat`.
    static let fur = downy("furColor", soft: 0.35, under: 0.6, roughness: 0.92)
}
