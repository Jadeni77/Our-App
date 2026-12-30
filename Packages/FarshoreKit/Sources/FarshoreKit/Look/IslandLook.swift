import Foundation
import os
import SceneKit
import UIKit

/// How the camera sees the island, and the materials the island is made of.
///
/// What *time of day* does to it is `SkyState`'s; this is everything that does
/// not change with the hour.
public enum IslandLook {
    /// A new material for something outdoors: distance fades into the same sky the dome draws. See `Shaders.outdoors`.
    static func outdoors(surface: String? = nil, geometry: String? = nil, lighting: String? = nil, last: String = Shaders.outdoors) -> SCNMaterial {
        var parts: [SCNShaderModifierEntryPoint: String] = [.fragment: last]
        (parts[.surface], parts[.geometry], parts[.lightingModel]) = (surface, geometry, lighting)
        return kinds.withLockUnchecked { kinds in
            if kinds[parts] == nil {
                let first = SCNMaterial()
                first.shaderModifiers = parts
                kinds[parts] = first
            }
            return kinds[parts]!.copy() as! SCNMaterial
        }
    }
    /// One material of each kind, that nobody gets. SceneKit reads a shader from beginning to end for every material that it is given to, and there
    /// are some seventy of them on an island. A copy has been read.
    private static let kinds = OSAllocatedUnfairLock<[[SCNShaderModifierEntryPoint: String]: SCNMaterial]>(uncheckedState: [:])

    /// The ground: sand, meadow, forest floor and rock, laid by height, slope
    /// and the cover map, and earth where somebody has dug, on one material for the whole island.
    static func groundMaterial(for terrain: Terrain, in bundle: Bundle) -> SCNMaterial {
        let material = outdoors(surface: Shaders.ground, geometry: Shaders.groundShape, last: Shaders.seabed)
        material.lightingModel = .physicallyBased
        material.name = "ground"
        let layers = ["sand", "grass", "soil", "rock", "earth"].map { "ground-" + $0 }
        material.setValue(Textures.property(Textures.layers(layers, isColor: true, in: bundle)), forKey: "gColors")
        material.setValue(Textures.property(Textures.layers(layers.map { $0 + "-n" }, isColor: false, in: bundle)), forKey: "gShapes")
        material.setValue(Textures.property(Textures.data("noise", "png", in: bundle)), forKey: "gNoise")
        material.setValue(Textures.property(Textures.data(GroundCover.assetName(for: terrain.definition), "png",
                                                          in: bundle)), forKey: "gCover")
        material.setValue(SCNMaterialProperty(contents: Textures.heights(of: terrain.field) as Any), forKey: "gHeights")
        // No shelter, until somebody says.
        material.setValue(Floor.columns([]), forKey: "gFloors")
        return material
    }

    /// The floor of the sea where it lies too deep for anybody to see what it is like. It has a colour and nothing else, and takes next to no time to draw.
    /// As ground it took up to half as long again as all the rest of the picture.
    static func seabedMaterial() -> SCNMaterial {
        let material = outdoors(last: Shaders.seabed)
        material.lightingModel = .constant
        material.name = "seabed"
        material.diffuse.contents = UIColor.black
        return material
    }

    /// A plain material for things built in code.
    static func plain(_ color: UIColor, roughness: Double) -> SCNMaterial {
        let material = outdoors()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = roughness
        return material
    }

    /// Stops added to every hour of the day. The one dial for "the whole game
    /// is too dark".
    static let baseExposure: CGFloat = 0.0

    private static let bloom: CGFloat = 0.38
    private static let vignette: CGFloat = 0.55
    private static let saturation: CGFloat = 1.06

    /// Sees the island the way somebody in this state would.
    /// - Parameter dark: how far their eyes are shut, 0 to 1. At 1 it is black, whatever there is to be seen.
    static func see(_ sight: NeedSignalRules.Sight, dark: Double = 0, through camera: SCNCamera) {
        camera.saturation = saturation * sight.saturation
        // To the eye half as bright is much less than half the light.
        let stops = dark < 1 ? max(2.2 * log2(1 - dark), black) : black
        camera.exposureOffset += sight.glare + stops
        camera.bloomIntensity = bloom + sight.glare * 1.6
        camera.whiteBalanceTemperature = sight.tint * 2.2
        camera.colorFringeStrength = sight.swimming * 2.2
        camera.colorFringeIntensity = sight.swimming > 0 ? 1 : 0
    }

    /// With so many stops less even the sun is not to be seen.
    private static let black = -30.0

    public static func configure(camera: SCNCamera) {
        camera.projectionDirection = .vertical
        camera.fieldOfView = Shot.playing
        camera.zNear = 0.15
        camera.zFar = 6000
        camera.wantsHDR = true
        // **The hour decides the exposure, not the picture.** Auto-exposure
        // exists to cancel global changes in brightness, and nightfall is one:
        // left on, it spends the next few seconds undoing the night. It also
        // meters the sun when you look at it and turns the island black.
        camera.wantsExposureAdaptation = false
        camera.bloomIntensity = bloom
        camera.bloomThreshold = 1.1
        camera.bloomBlurRadius = 12
        camera.vignettingIntensity = vignette
        camera.vignettingPower = 0.75
        camera.contrast = 0.06
        camera.saturation = saturation
        camera.wantsDepthOfField = false
        camera.motionBlurIntensity = 0
    }

    /// How much of the sun's light a shadow takes away, or of the moon's.
    static let shadow = 0.88

    /// The light that casts the shadows, sun or moon. Aimed, coloured and
    /// dimmed by `Atmosphere`.
    static func makeKeyLight() -> SCNNode {
        let light = SCNLight()
        light.type = .directional
        light.castsShadow = true
        light.shadowMode = .forward
        light.automaticallyAdjustsShadowProjection = true
        light.maximumShadowDistance = 90
        // SceneKit draws the shadows in zones, one behind the other. To make an edge soft it
        // asks about every spot eight times, sometimes a little nearer the light than the
        // spot is, and in the nearest zone that is up to sixty centimetres: it goes by how
        // deep the map of shadows is, which is the whole island. Whatever is closer to its
        // shadow than that throws only a part of it. So with a low sun the nearest zone has
        // to end in front of whoever is playing, or their shadow begins well behind their
        // feet. The factor says how far it reaches, and a small one brings it closer,
        // whatever its description says. Four zones, because with three the far ones would
        // be too big, and shade goes missing where they meet.
        light.shadowCascadeCount = 4
        light.shadowCascadeSplittingFactor = 0.05
        light.shadowMapSize = CGSize(width: 2048, height: 2048)
        light.shadowSampleCount = 8
        light.shadowRadius = 2.5
        light.shadowBias = 2
        light.shadowColor = UIColor(white: 0, alpha: shadow)
        let node = SCNNode()
        node.light = light
        return node
    }

    /// What surfaces reflect: a soft sky over a dim ground. Drawn here rather
    /// than photographed, because it has to serve every hour of the day —
    /// `SkyState.environment` turns it up and down and the ambient light tints
    /// what it leaves.
    static func surroundings() -> UIImage {
        let size = CGSize(width: 256, height: 128)
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; return f }())
            .image { context in
                let colors = [UIColor(red: 0.42, green: 0.55, blue: 0.74, alpha: 1), UIColor(red: 0.66, green: 0.74, blue: 0.82, alpha: 1),
                              UIColor(red: 0.80, green: 0.80, blue: 0.78, alpha: 1), UIColor(red: 0.34, green: 0.32, blue: 0.27, alpha: 1),
                              UIColor(red: 0.17, green: 0.16, blue: 0.13, alpha: 1)].map(\.cgColor)
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                          locations: [0, 0.36, 0.49, 0.54, 1])!
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
    }
}
