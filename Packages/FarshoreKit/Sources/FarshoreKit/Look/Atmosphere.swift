import Foundation
import SceneKit
import UIKit

/// The sky, the sea and the light, in the scene.
///
/// Owns the four things every outdoor shader reads and fills them from one
/// `SkyState` per frame. Whatever is drawn outdoors asks `dress` for its
/// materials' share of that, and then nothing has to remember to update it.
final class Atmosphere {
    let root = SCNNode()
    private let dome: SCNNode
    private let sea: SCNNode
    private let keyLight = IslandLook.makeKeyLight()
    private let ambient = SCNNode()
    private let domeMaterial: SCNMaterial
    private let seaMaterial: SCNMaterial
    private let seabedMaterial = IslandLook.seabedMaterial()
    private let ground: SCNMaterial
    private let definition: IslandDefinition, extent: Double
    private weak var scene: SCNScene?
    /// Everything that fades into the distance and is lit by the fires, how much
    /// light comes through it from behind, and whether it is what an animal wears.
    private var outdoors: [ObjectIdentifier: Outdoors] = [:]
    private typealias Outdoors = (material: SCNMaterial, through: Float, isCoat: Bool)
    /// What whoever is playing is made of, and what they carry.
    private var playing: [ObjectIdentifier: Firelight.Thing] = [:]
    /// Pools, which are lit the way the sea is.
    private var pools: [SCNMaterial] = []
    /// The shadows that something small lays on the ground by itself.
    private var shades: [SCNMaterial] = []
    private(set) var state = SkyState(timeOfDay: 0)
    /// How much of the sky is cloud.
    var cover: Float = 0.44

    init(scene: SCNScene, terrain: Terrain, ground: SCNMaterial, in bundle: Bundle) {
        self.scene = scene
        (definition, extent) = (terrain.definition, terrain.extent)
        self.ground = ground

        let noise = Textures.property(Textures.data("noise", "png", in: bundle))

        // The dome is small and close, drawn first and behind everything: it
        // moves with the camera, so its size is never seen.
        domeMaterial = SCNMaterial()
        domeMaterial.lightingModel = .constant
        domeMaterial.cullMode = .front
        domeMaterial.writesToDepthBuffer = false
        domeMaterial.readsFromDepthBuffer = false
        domeMaterial.shaderModifiers = [.fragment: Shaders.dome]
        domeMaterial.setValue(noise, forKey: "skyNoise")
        let ball = SCNSphere(radius: 30)
        ball.segmentCount = 48
        ball.firstMaterial = domeMaterial
        dome = SCNNode(geometry: ball)
        dome.renderingOrder = -10_000
        dome.castsShadow = false

        seaMaterial = SCNMaterial()
        seaMaterial.lightingModel = .constant
        seaMaterial.isDoubleSided = true
        seaMaterial.blendMode = .alpha
        seaMaterial.writesToDepthBuffer = false
        seaMaterial.shaderModifiers = [.geometry: Shaders.seaSwell, .fragment: Shaders.sea]
        seaMaterial.setValue(noise, forKey: "skyNoise")
        seaMaterial.setValue(Textures.property(Textures.data("ripples", "png", in: bundle)), forKey: "seaRipples")
        let floor = SCNMaterialProperty(contents: Textures.heights(of: terrain.field) as Any)
        floor.wrapS = .clamp
        floor.wrapT = .clamp
        seaMaterial.setValue(floor, forKey: "seaFloor")
        seaMaterial.setValue(floor, forKey: "swellFloor")
        let sheet = Self.seaSheet()
        sheet.firstMaterial = seaMaterial
        sea = SCNNode(geometry: sheet)
        sea.castsShadow = false
        sea.renderingOrder = 50
        // The swell moves vertices the mesh does not know about.
        sea.boundingBox = (SCNVector3(-6000, -3, -6000), SCNVector3(6000, 3, 6000))

        // Deep down the ground is not drawn, and beyond the edge of the map there is none. With nothing there, the sky shone up through the sea: a line of
        // sight goes in near the beach, where the water is clear, and comes out over the deep. One flat square under everything will do, to a kilometre
        // beyond the map. From that far down there is only a colour to be seen, and the ground has turned into it by then (`Shaders.seabed`).
        let square = SCNPlane(width: terrain.extent + 2000, height: terrain.extent + 2000), middle = Float(terrain.extent / 2)
        let lowest = Double(terrain.field.samples.min() ?? 0) / Double(UInt16.max) * terrain.definition.heightScale
        square.firstMaterial = seabedMaterial
        let seabed = SCNNode(geometry: square)
        seabed.name = "seabed"
        seabed.simdOrientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        seabed.simdPosition = SIMD3(middle, Float(lowest) - 0.05, middle)
        seabed.castsShadow = false

        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        for node in [dome, seabed, sea, keyLight, ambient] { root.addChildNode(node) }
        scene.rootNode.addChildNode(root)
        scene.background.contents = UIColor.black
        scene.lightingEnvironment.contents = IslandLook.surroundings()
        for material in [ground, seabedMaterial, seaMaterial] { dress(material) }
        spread(Ripples())
    }

    /// Give this material the air. Safe to call twice.
    func dress(_ material: SCNMaterial) {
        // Everything that is painted as a leaf is as thin as one.
        let isLeaf = material.shaderModifiers?[.lightingModel] == Shaders.leafLight
        // And whatever an animal wears has asked where the sun is.
        let thing: Outdoors = (material, isLeaf ? 0.8 : 0, material.value(forKey: "coatSun") != nil)
        guard outdoors.updateValue(thing, forKey: ObjectIdentifier(material)) == nil else { return }
        // No fire, until somebody says.
        material.setValue(NSValue(scnMatrix4: SCNMatrix4(simd_float4x4())), forKey: "fires")
        fill(thing)
    }

    /// Give fresh water the air, and the light the sea gets.
    func lightPool(_ material: SCNMaterial) {
        dress(material)
        pools.append(material)
    }

    /// Rings on the sea, where something has come down in it.
    func spread(_ ripples: Ripples) {
        for (key, some) in zip(["seaRings", "seaRingsToo"], ripples.columns) { seaMaterial.setValue(NSValue(scnMatrix4: SCNMatrix4(some)), forKey: key) }
    }

    /// What is painted like that lies on the ground on the side of something that the sun does not get to.
    func shade(_ material: SCNMaterial) { shades.append(material) }

    /// Whoever is playing, from now on: every material they are made of, and those of
    /// what they have on their back. What the one before them was made of is let go.
    func dress(player node: SCNNode, load: [SCNMaterial] = []) {
        for id in playing.keys { outdoors[id] = nil }
        playing = [:]
        node.enumerateHierarchy { child, _ in
            for material in child.geometry?.materials ?? [] where material.shaderModifiers?[.fragment] == Shaders.outdoors {
                dress(material)
                playing[ObjectIdentifier(material)] = load.contains { $0 === material } ? .load : .them
            }
        }
        // Some of that they only have in their hands now and then. It was black, because it was not there yet when everything else was lit.
        for material in load where playing[ObjectIdentifier(material)] == nil {
            dress(material)
            playing[ObjectIdentifier(material)] = .load
        }
    }

    /// One frame. `seconds` only ever goes up, from nothing when the island was
    /// made: it is what the waves run on, and it has nothing to do with the
    /// hour. The clouds have a clock of their own so that a night can go by over
    /// a sea that is in no hurry.
    func apply(timeOfDay: Double, seconds: Double, clouds: Double, camera: SCNNode) {
        state = SkyState(timeOfDay: timeOfDay)
        clock = Float(seconds)
        cloudClock = Float(clouds)
        let eye = camera.simdWorldPosition
        dome.simdPosition = eye
        // Moved in whole steps, so the mesh never slides under its own waves.
        let step: Float = 4
        sea.simdPosition = SIMD3((eye.x / step).rounded() * step, Float(definition.seaLevel), (eye.z / step).rounded() * step)

        keyLight.simdLook(at: -state.key, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        keyLight.light?.intensity = CGFloat(state.keyIntensity)
        keyLight.light?.color = Self.color(state.keyColor)
        ambient.light?.intensity = CGFloat(state.ambientIntensity)
        ambient.light?.color = Self.color(state.ambient)
        scene?.lightingEnvironment.intensity = CGFloat(state.environment)
        camera.camera?.exposureOffset = CGFloat(exposure)

        fillAir(domeMaterial)
        outdoors.values.forEach(fill)
        for material in [domeMaterial, seaMaterial] { fillClouds(material) }

        let size = SIMD2(Float(extent), Float(definition.heightScale))
        let seaLevel = Float(definition.seaLevel)
        set(seaMaterial, "seaShape", SIMD4(size.x, size.y, seaLevel, clock))
        set(seaMaterial, "swellShape", SIMD4(size.x, size.y, seaLevel, clock))
        let key = state.keyColor * (state.keyIntensity / 1000)
        var light: SIMD3<Float> = key * (max(state.key.y, 0) * 0.42)
        light += state.ambient * (state.ambientIntensity / 1000 * 1.1)
        light += (state.horizon + state.zenith) * 0.10
        set(seaMaterial, "seaLight", SIMD4(light, 0))
        for pool in pools { set(pool, "poolLight", SIMD4(light, clock)) }
        for shade in shades { set(shade, "shadeSun", SIMD4(state.key, state.sunshine)) }
        set(seaMaterial, "seaKey", SIMD4(state.key, 0))
        set(seaMaterial, "seaKeyColor", SIMD4(key, 0))
        // What the plain seabed is lit by. How much each of them counts for was found by trial, against sand as it is drawn.
        var open: SIMD3<Float> = key * (max(state.key.y, 0) * 1.62)
        open += state.ambient * (state.ambientIntensity / 1000)
        open += Float(state.environment) * 0.52
        for material in [ground, seabedMaterial] { set(material, "deepLight", SIMD4(open, seaLevel)) }
        set(ground, "gShape", SIMD4(size.x, seaLevel, size.y, clock))
        set(ground, "gSun", SIMD4(state.key, state.onTheGround))
        for id in playing.keys {
            if let worn = outdoors[id]?.material { set(worn, "personSun", SIMD4(state.key, 0)) }
        }
    }

    /// The same frame, under the roofs there are.
    func lay(_ floors: [Floor], seenFrom eye: SIMD3<Float>) { ground.setValue(Floor.columns(floors, seenFrom: eye), forKey: "gFloors") }

    /// The same frame, by firelight.
    func light(by light: Firelight) {
        let any = light.columns(for: .any), them = light.columns(for: .them), load = light.columns(for: .load)
        for (id, thing) in outdoors {
            let columns = switch playing[id] ?? .any { case .any: any; case .them: them; case .load: load }
            thing.material.setValue(columns, forKey: "fires")
        }
    }

    private(set) var clock: Float = 0
    private var cloudClock: Float = 0
    /// Stops by which the camera is open at this hour. How bright white is follows
    /// from it.
    private var exposure: Float { Float(IslandLook.baseExposure) + state.exposure }

    private func fill(_ thing: Outdoors) {
        fillAir(thing.material)
        set(thing.material, "outdoorLook", SIMD4(exp2(-exposure), thing.through, 0, 0))
        guard thing.isCoat else { return }
        set(thing.material, "coatSun", SIMD4(state.key, 0))
        // Of grass and sand, less what lies in the shadow of whoever stands there.
        set(thing.material, "coatGround", SIMD4(state.keyColor * state.onTheGround * SIMD3(0.30, 0.27, 0.19), 0))
        set(thing.material, "coatKey", SIMD4(state.keyColor * (state.keyIntensity / 1000), 0))
    }

    private func fillAir(_ material: SCNMaterial) {
        set(material, "skySun", SIMD4(state.sun, state.sunDisc))
        set(material, "skyZenith", SIMD4(state.zenith, state.stars))
        set(material, "skyHorizon", SIMD4(state.horizon, cloudClock))
        set(material, "skyGlow", SIMD4(state.glow, Float(definition.seaLevel)))
    }

    private func fillClouds(_ material: SCNMaterial) {
        set(material, "skyLit", SIMD4(state.cloudLit, cover))
        set(material, "skyShade", SIMD4(state.cloudShade, 0))
        set(material, "skyMoon", SIMD4(state.moon, simd_smoothstep(0.35, 0.95, state.stars) * simd_smoothstep(0, 0.06, state.moon.y)))
    }

    private func set(_ material: SCNMaterial, _ key: String, _ value: SIMD4<Float>) {
        material.setValue(NSValue(scnVector4: SCNVector4(value.x, value.y, value.z, value.w)), forKey: key)
    }

    private static func color(_ linear: SIMD3<Float>) -> UIColor {
        UIColor(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                                 components: [CGFloat(linear.x), CGFloat(linear.y), CGFloat(linear.z), 1])!)
    }

    /// A disc of water, fine underfoot and coarse at the horizon.
    private static func seaSheet() -> SCNGeometry {
        var radii: [Float] = [0]
        var r: Float = 0, step: Float = 1.6
        while r < 5200 { r += step; radii.append(r); step *= r < 60 ? 1.0 : 1.085 }
        let around = 120
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for radius in radii {
            for a in 0..<around {
                let angle = Float(a) / Float(around) * 2 * .pi
                points.append(SIMD3(cos(angle) * radius, 0, sin(angle) * radius))
            }
        }
        for ring in 0..<(radii.count - 1) {
            for a in 0..<around {
                let i = UInt32(ring * around + a), j = UInt32(ring * around + (a + 1) % around), n = UInt32(around)
                indices += [i, j, i + n, j, j + n, i + n]
            }
        }
        // SceneKit will not run a material with textures of its own on a mesh
        // without texture coordinates, whether or not the shader reads them.
        return SCNGeometry(sources: [.points(points), .normals(Array(repeating: SIMD3(0, 1, 0), count: points.count)),
                                     .uvs(points.map { SIMD2($0.x, $0.z) })],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
}

extension SCNGeometrySource {
    /// Packed straight from memory. `SCNVector3` arrays go through a copy per
    /// vertex, which on a quarter of a million of them is the loading screen.
    static func points(_ values: [SIMD3<Float>]) -> SCNGeometrySource { packed(values, .vertex) }
    static func normals(_ values: [SIMD3<Float>]) -> SCNGeometrySource { packed(values, .normal) }

    static func uvs(_ values: [SIMD2<Float>]) -> SCNGeometrySource {
        SCNGeometrySource(data: values.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: values.count,
                          usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
                          dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
    }

    private static func packed(_ values: [SIMD3<Float>], _ semantic: Semantic) -> SCNGeometrySource {
        SCNGeometrySource(data: values.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: values.count,
                          usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
                          dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
    }
}
