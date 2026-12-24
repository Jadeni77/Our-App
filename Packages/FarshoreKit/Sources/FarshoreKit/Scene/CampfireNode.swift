import Foundation
import SceneKit
import simd
import UIKit

/// A fire: a ring of stones, wood burning down in it, and the light it throws.
///
/// The picture says one thing the rules also say — how far its warmth reaches —
/// and says it by asking the same constant.
public final class CampfireNode: SCNNode {
    public let worldX: Double
    public let worldZ: Double

    private let glow = SCNNode()
    /// So that two fires in sight of each other do not flicker together.
    private let beat: Double

    /// Metres. Higher than the coals: a light down among them burns out the
    /// ground at your feet and leaves the trees dark.
    private static let height: Float = 1.05

    /// SceneKit's unit, where 1,000 lights a white wall to white. By day the
    /// sun is several times any fire, so this is only enough to warm the stones
    /// round it; after dark it is the whole reason a fire is worth building.
    private static let byDay: Float = 14, byNight: Float = 118

    init(x: Double, z: Double, on terrain: Terrain, kit: FireKit?) {
        worldX = x
        worldZ = z
        beat = (x * 1.7 + z * 2.3).truncatingRemainder(dividingBy: 10)
        super.init()
        position = SCNVector3(Float(x), Float(terrain.height(atX: x, z: z)), Float(z))

        if let kit {
            let lean = SIMD3(Float(terrain.height(atX: x - 0.7, z: z) - terrain.height(atX: x + 0.7, z: z)), 1.4,
                             Float(terrain.height(atX: x, z: z - 0.7) - terrain.height(atX: x, z: z + 0.7)))
            let bed = SCNNode()
            bed.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(lean)) * simd_quatf(angle: Float(beat), axis: SIMD3(0, 1, 0))
            bed.addChildNode(SCNNode(geometry: kit.ring?.toItself()))
            bed.addChildNode(SCNNode(geometry: kit.logs?.toItself()))
            addChildNode(bed)
            // Drawn after the sea, which would otherwise be painted over any
            // flame it stands behind.
            for (geometry, order, reach, top) in [(kit.smoke, 58, Float(10), Float(24)), (kit.flames, 60, 1, 2), (kit.sparks, 61, 2, 5)] {
                let node = SCNNode(geometry: geometry)
                node.renderingOrder = order
                node.castsShadow = false
                node.boundingBox = (SCNVector3(-reach, -0.5, -reach), SCNVector3(reach, top, reach))
                addChildNode(node)
            }
        }

        let light = SCNLight()
        light.type = .omni
        light.color = UIColor(red: 1.0, green: 0.62, blue: 0.32, alpha: 1)
        // **Referenced, never restated.** `fireWarmthRadius` is the line
        // between "this fire keeps you alive" and "it does not". Light dies
        // away long before it ends, so the end is set past the line: where the
        // glow *looks* finished is where the warmth is.
        light.attenuationStartDistance = 0
        light.attenuationEndDistance = ProximityRules.fireWarmthRadius * 1.5
        light.attenuationFalloffExponent = 2
        glow.light = light
        glow.position = SCNVector3(0, Self.height, 0)
        addChildNode(glow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// One frame: how dark it is, and how the flames happen to be leaping.
    func burn(seconds: Double, darkness: Float) {
        let t = seconds + beat
        let leap = 0.86 + 0.09 * sin(t * 9.1) + 0.06 * sin(t * 15.7 + 1.3) + 0.07 * sin(t * 3.3 + 0.6)
        glow.light?.intensity = CGFloat(simd_mix(Self.byDay, Self.byNight, darkness) * Float(leap))
        glow.simdPosition = SIMD3(Float(sin(t * 7.3)) * 0.035, Self.height + Float(sin(t * 11.9)) * 0.03, Float(sin(t * 8.7 + 2)) * 0.035)
    }
}
