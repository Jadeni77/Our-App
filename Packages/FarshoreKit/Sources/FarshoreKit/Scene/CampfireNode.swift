import Foundation
import SceneKit
import simd

/// A fire: a ring of stones, and wood burning down in it. What its light falls on
/// is `Firelight`'s business.
public final class CampfireNode: SCNNode {
    public let worldX: Double
    public let worldZ: Double

    /// Where the middle of its flames is just now, and how brightly they burn.
    private(set) var blaze = SIMD4<Float>.zero
    /// So that two fires in sight of each other do not flicker together.
    private let beat: Double

    /// Seconds for one that has just been lit to burn like any other, which is about
    /// as long as they are laying wood on it; and for its smoke to get all the way up.
    private static let catching = 2.6, climbing = 17.0
    /// How much of the wood is there from the first.
    static let kindling: Float = 0.55
    /// Seconds it has been alight **in the game**, where nothing burns while a menu is
    /// open. One that was there before anybody was has been alight for ever.
    private var age: Double
    /// **How big each of these is drawn is how far it has got.** The cards of the
    /// flames work out for themselves where they are, and take it from there.
    private var wood: SCNNode?
    private var fire: [SCNNode] = []
    private var smoke: SCNNode?
    private var glow: SCNNode?

    /// - Parameter isNew: lit just now, and not hours ago.
    init(x: Double, z: Double, on terrain: Terrain, kit: FireKit?, isNew: Bool = false) {
        worldX = x
        worldZ = z
        age = isNew ? 0 : .infinity
        beat = (x * 1.7 + z * 2.3).truncatingRemainder(dividingBy: 10)
        super.init()
        position = SCNVector3(Float(x), Float(terrain.height(atX: x, z: z)), Float(z))

        if let kit {
            let lean = SIMD3(Float(terrain.height(atX: x - 0.7, z: z) - terrain.height(atX: x + 0.7, z: z)), 1.4,
                             Float(terrain.height(atX: x, z: z - 0.7) - terrain.height(atX: x, z: z + 0.7)))
            let bed = SCNNode()
            bed.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(lean)) * simd_quatf(angle: Float(beat), axis: SIMD3(0, 1, 0))
            bed.addChildNode(SCNNode(geometry: kit.ring?.toItself()))
            let logs = SCNNode(geometry: kit.logs?.toItself())
            bed.addChildNode(logs)
            addChildNode(bed)
            wood = logs
            // Drawn after the sea, which would otherwise be painted over any
            // flame it stands behind.
            for (geometry, order, reach, top) in [(kit.glow, 57, Float(3), Float(4)), (kit.smoke, 58, 10, 24), (kit.flames, 60, 1, 2), (kit.sparks, 61, 2, 5)] {
                let node = SCNNode(geometry: geometry)
                node.renderingOrder = order
                node.castsShadow = false
                node.boundingBox = (SCNVector3(-reach, -0.5, -reach), SCNVector3(reach, top, reach))
                addChildNode(node)
                if geometry === kit.smoke { smoke = node } else { fire.append(node) }
                if geometry === kit.glow { glow = node }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// One frame: what hour it is, and how the flames happen to be leaping.
    ///
    /// - Parameters:
    ///   - seconds: what the flames move by. They leap on behind a menu, as the sea does.
    ///   - dt: how much of the game has gone by since the last one.
    func burn(seconds: Double, dt: Double, sky: SkyState) {
        age += dt
        let caught = grow(), t = seconds + beat
        // By day there is nothing to see of it, and it is the biggest thing here to draw.
        glow?.isHidden = FireKit.darkness(sky) <= 0
        let leap = 0.86 + 0.09 * sin(t * 9.1) + 0.06 * sin(t * 15.7 + 1.3) + 0.07 * sin(t * 3.3 + 0.6)
        let sway = SIMD3(Float(sin(t * 7.3)), Float(sin(t * 11.9)), Float(sin(t * 8.7 + 2))) * 0.05
        blaze = SIMD4(simdPosition + SIMD3(0, Firelight.height, 0) + sway,
                      Firelight.strength(sky) * Float(leap) * caught)
    }

    /// - Returns: how much of a fire it is by now, 0 to 1.
    private func grow() -> Float {
        let part = Float(simd_smoothstep(0, Self.catching, age)), caught = 0.15 + 0.85 * part
        wood?.simdScale = SIMD3(repeating: Self.kindling + (1 - Self.kindling) * part)
        for card in fire { card.simdScale = SIMD3(repeating: caught) }
        smoke?.simdScale = SIMD3(repeating: Float(min(max(age / Self.climbing, 0.02), 1)))
        return caught
    }
}
