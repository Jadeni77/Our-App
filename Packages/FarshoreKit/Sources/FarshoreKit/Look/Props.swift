import Foundation
import SceneKit
import simd

/// Everything the island is dressed with that comes out of a file: shapes, and
/// the sheets they are painted from.
///
/// Loaded once and shared by the woods, the fires, the springs and the fruit.
/// The sheets come to a hundred megabytes between them once the GPU has them,
/// so "each of them loads its own" is not an option.
final class Props {
    enum Stuff { case wood, stone }

    let pack: MeshPack
    let leaves: SCNMaterialProperty
    let pictures: SCNMaterialProperty
    let noise: SCNMaterialProperty
    let ripples: SCNMaterialProperty
    private let wood: (colors: SCNMaterialProperty, shapes: SCNMaterialProperty)
    private let stone: (colors: SCNMaterialProperty, shapes: SCNMaterialProperty)
    private let seaLevel: Float
    /// Whatever the wind moves and distance fades. Kept here so that whoever
    /// asks for a material does not also have to remember to feed it.
    private var living: [SCNMaterial] = []

    init?(terrain: Terrain, in bundle: Bundle) {
        guard let pack = MeshPack(in: bundle) else { return nil }
        self.pack = pack
        func sheets(_ name: String, _ ext: String, _ layers: Int, _ isColor: Bool) -> SCNMaterialProperty {
            Textures.property(Textures.stack(name, ext, layers: layers, isColor: isColor, in: bundle))
        }
        leaves = sheets("plants-leaves", "png", 6, true)
        pictures = sheets("plants-far", "png", 4, true)
        wood = (sheets("wood", "jpg", 8, true), sheets("wood-n", "jpg", 8, false))
        stone = (sheets("stone", "jpg", 3, true), sheets("stone-n", "jpg", 3, false))
        noise = Textures.property(Textures.data("noise", "png", in: bundle))
        ripples = Textures.property(Textures.data("ripples", "png", in: bundle))
        seaLevel = Float(terrain.definition.seaLevel)
    }

    func geometry(_ name: String, _ material: SCNMaterial) -> SCNGeometry? {
        let made = pack.mesh(name)?.geometry()
        made?.materials = [material]
        made?.name = name
        return made
    }

    // MARK: - Materials

    /// Leaves, grass, flowers: anything cut out of a picture. `reach` is what
    /// `Shaders.plantShape` calls plantReach.
    func leafy(_ sheets: SCNMaterialProperty, shape: String, surface: String = Shaders.leaves, reach: SIMD4<Float>) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.isDoubleSided = true
        material.shaderModifiers = [.geometry: shape, .surface: surface, .lightingModel: Shaders.leafLight, .fragment: Shaders.outdoors]
        material.setValue(sheets, forKey: "leafSheets")
        return alive(material, reach)
    }

    /// Wood and stone that comes and goes with distance.
    ///
    /// - Parameter isLoose: lying about to be picked up. That has been out in the sun and the
    ///   salt, and is paler than the same wood on a tree: lighter than the soil in the woods and
    ///   darker than sand, so that it can be seen on both.
    func solid(_ stuff: Stuff, reach: SIMD4<Float>, isLoose: Bool = false) -> SCNMaterial {
        alive(painted(stuff, surface: Shaders.solid, shape: Shaders.plantShape, isLoose: isLoose), reach)
    }

    /// What a tree is that does not stand where it grew any more: its wood, and its leaves. Where that was
    /// it has to be told.
    func falling(reach: SIMD4<Float>) -> (wood: SCNMaterial, leaves: SCNMaterial) {
        (alive(painted(.wood, surface: Shaders.solid, shape: Shaders.fallingWood), reach), leafy(leaves, shape: Shaders.fallingLeaves, reach: reach))
    }

    /// What is left of a tree that was cut down.
    func timber(reach: SIMD4<Float>) -> SCNMaterial { alive(painted(.wood, surface: Shaders.solid, shape: Shaders.timberShape), reach) }

    /// Wood and stone that a fire is made of.
    func charred(_ stuff: Stuff) -> SCNMaterial { painted(stuff, surface: Shaders.charred, shape: Shaders.fireShape) }

    /// A log that somebody has thrown onto one.
    func burningLog() -> SCNMaterial { painted(.wood, surface: Shaders.charredLog, shape: Shaders.burningShape) }

    /// What somebody has picked up, and carries.
    enum Carried { case bark, handle, stone }

    /// Bark is almost grey in its picture, and by moonlight, which is blue, that was the colour of
    /// iron. A handle has been in somebody's hands for a while, and is no longer the colour of wood
    /// that was cut just now.
    func carried(_ what: Carried) -> SCNMaterial {
        let material = painted(what == .stone ? .stone : .wood, surface: Shaders.carried, shape: Shaders.carriedShape)
        let look = switch what {
        case .bark: SIMD4(0, -0.8, seaLevel, 0.35)
        case .handle: SIMD4(0, -0.2, seaLevel, -0.12)
        case .stone: SIMD4(0, 0.75, seaLevel, 1.5)
        }
        material.setValue(NSValue(scnVector4: SCNVector4(look)), forKey: "solidLook")
        // Nowhere, until somebody says.
        material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "personSun")
        return material
    }

    /// Meat, as it is out of the sack. How brown it is has to be said: see `Harness.roast`.
    func roast() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.setValue(noise, forKey: "roastNoise")
        for key in ["roastLook", "personSun"] { material.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: key) }
        return IslandLook.outdoors(material, surface: Shaders.roast, geometry: Shaders.carriedShape)
    }

    func berries(reach: SIMD4<Float>) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        return alive(IslandLook.outdoors(material, surface: Shaders.berries, geometry: Shaders.plantShape), reach)
    }

    /// Takes in a material made elsewhere that reads the wind and the camera.
    @discardableResult
    func alive(_ material: SCNMaterial, _ reach: SIMD4<Float>) -> SCNMaterial {
        material.setValue(NSValue(scnVector4: SCNVector4(reach)), forKey: "plantReach")
        living.append(material)
        return material
    }

    private func painted(_ stuff: Stuff, surface: String, shape: String, isLoose: Bool = false) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        let sheets = stuff == .wood ? wood : stone
        material.setValue(sheets.colors, forKey: "solidColors")
        material.setValue(sheets.shapes, forKey: "solidShapes")
        var look = stuff == .wood ? SIMD4(0.35, 0.12, seaLevel, 0) : SIMD4(0.75, 0.62, seaLevel, 0)
        if isLoose { look = SIMD4(0, stuff == .wood ? 0.3 : 0.5, seaLevel, 1.5) }
        material.setValue(NSValue(scnVector4: SCNVector4(look)), forKey: "solidLook")
        return IslandLook.outdoors(material, surface: surface, geometry: shape)
    }

    /// One frame. `player` is where the leaves have to part for the camera.
    func apply(eye: SIMD3<Float>, player: SIMD3<Float>, seconds: Double, sky: SkyState) {
        let wind = NSValue(scnVector4: SCNVector4(Float(seconds), 1, Float(Breeze.way.x), Float(Breeze.way.y)))
        let around = NSValue(scnVector4: SCNVector4(SIMD4(sky.environment * SIMD3<Float>(0.36, 0.42, 0.52), 0)))
        let from = NSValue(scnVector4: SCNVector4(SIMD4(eye, 0)))
        let focus = NSValue(scnVector4: SCNVector4(SIMD4(player + SIMD3(0, 1.1, 0), 0)))
        for material in living {
            material.setValue(wind, forKey: "windClock")
            material.setValue(around, forKey: "leafSky")
            material.setValue(from, forKey: "plantEye")
            material.setValue(focus, forKey: "plantFocus")
        }
    }
}
