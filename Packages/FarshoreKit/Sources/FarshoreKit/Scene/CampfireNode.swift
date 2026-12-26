import Foundation
import SceneKit
import simd

/// A fire: a ring of stones, and wood burning down in it. What its light falls on
/// is `Firelight`'s business.
public final class CampfireNode: SCNNode {
    public let worldX: Double
    public let worldZ: Double

    /// Where the middle of its flames is just now, and how brightly they burn: not at all
    /// once it is out.
    private(set) var blaze = SIMD4<Float>.zero
    /// So that two fires in sight of each other do not flicker together.
    private let beat: Double

    /// Seconds for one that has just been lit to burn like any other, which is about
    /// as long as they are laying wood on it; and for its smoke to get all the way up.
    private static let catching = 2.6, climbing = 17.0
    /// How much of the wood is there from the first; how high it still is when the last of it
    /// burns, all of it coals by then; and how high the ashes are.
    static let kindling: Float = 0.55, coals: Float = 0.76, ashes: Float = 0.45
    /// Seconds it has been alight **in the game**, where nothing burns while a menu is
    /// open. One that was there before anybody was has been alight for ever.
    private var age: Double
    /// Seconds since they laid the wood for it, by the same clock. That is done once: whoever
    /// lights it again puts a stick on what is still lying there.
    private var stood: Double
    /// Seconds since there was last a stick put on it.
    private var stoked = Double.infinity
    /// Whether somebody has put it out, and it has not just run out of wood. Then its flames are
    /// gone as fast as they can be, because next it is taken apart.
    private var isDoused = false
    /// What was left in it a frame ago, or `nil` if there has been no such frame: then it has
    /// been burning like this since long before.
    private var had: Double?
    /// How high it burns, how much of the wood is left, and how much of that is ashes, 0 to 1:
    /// each a little behind what there is in it, because nothing in a fire happens at once.
    private var high = 0.0, pile = 0.0, ash = 0.0
    /// How far up its smoke has got, and how far up there is none of it any more.
    private var climbed: Double, gone = 0.0, looked = 0.0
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
        stood = age
        climbed = isNew ? 0.02 : 1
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

    /// Another day. Whatever burns has been burning for hours.
    func settle() {
        (age, stood, stoked, had, climbed, gone) = (.infinity, .infinity, .infinity, nil, 1, 0)
    }

    /// One frame: what hour it is, how much there is left in it, and how the flames happen to
    /// be leaping.
    ///
    /// - Parameters:
    ///   - left: seconds until it is out, as `FireRules` counts them.
    ///   - seconds: what the flames move by. They leap on behind a menu, as the sea does.
    ///   - dt: how much of the game has gone by since the last one.
    func burn(left: Double, seconds: Double, dt: Double, sky: SkyState) {
        rise(by: max(seconds - looked, 0), isOut: left <= 0, dt)
        looked = seconds
        run(down: left, dt)
        // A flame goes up at once and sinks as it runs out of wood.
        let caught = Float(simd_smoothstep(0, Self.catching, age)), t = seconds + beat
        let flames = (0.15 + 0.85 * caught) * Float(high) * (1 + 0.32 * leap)
        for card in fire {
            card.isHidden = flames <= 0
            card.simdScale = SIMD3(repeating: max(flames, 0.001))
        }
        // By day there is nothing to see of it, and it is the biggest thing here to draw.
        if FireKit.darkness(sky) <= 0 { glow?.isHidden = true }

        let laid = Self.kindling + (1 - Self.kindling) * Float(simd_smoothstep(0, Self.catching, stood))
        let tall = simd_mix(simd_mix(Self.coals, 1, Float(pile)), Self.ashes, Float(ash)), wide = simd_mix(simd_mix(0.80, 1, Float(pile)), 0.74, Float(ash))
        wood?.simdScale = SIMD3(wide, tall, wide) * laid

        let flicker = 0.86 + 0.09 * sin(t * 9.1) + 0.06 * sin(t * 15.7 + 1.3) + 0.07 * sin(t * 3.3 + 0.6)
        let sway = SIMD3(Float(sin(t * 7.3)), Float(sin(t * 11.9)), Float(sin(t * 8.7 + 2))) * 0.05
        blaze = SIMD4(simdPosition + SIMD3(0, Firelight.height, 0) + sway, Firelight.strength(sky) * Float(flicker) * flames)
    }

    /// Follows what there is left in it.
    private func run(down left: Double, _ dt: Double) {
        let isOut = left <= 0
        age += dt
        stood += dt
        stoked += dt
        // Only a stick ever puts more in than there was, and only whoever puts it out takes all of
        // it at once.
        if let had, left > had + 1 { if had <= 0 { age = 0 } else { stoked = 0 } }
        if let had, isOut, had > 1 { isDoused = true }
        let now = (high: FireRules.strength(left), pile: simd_smoothstep(0, FireRules.full * 0.75, left), ash: isOut ? 1.0 : 0)
        func follow(_ value: inout Double, _ to: Double, up: Double, down: Double) {
            value += (to - value) * (had == nil ? 1 : 1 - exp(-dt * (to > value ? up : down)))
        }
        follow(&high, now.high, up: 4, down: isDoused ? 6 : 1.2)
        follow(&pile, now.pile, up: 3, down: 3)
        follow(&ash, now.ash, up: 1, down: 4)
        // It dies away for ever, and somebody has to say when that is.
        if isOut, high < 0.02 { high = 0 }
        had = left
    }

    /// How much higher the flames are for the stick that has just caught, 0 to 1.
    private var leap: Float {
        let t = min(stoked / 0.35, 100)
        return Float(t * exp(1 - t))
    }

    /// They have taken it apart. What is in the air by then stays there, and goes on up.
    /// - Returns: whether there is anything in the air.
    func clear() -> Bool {
        for part in childNodes where part !== smoke { part.removeFromParentNode() }
        (wood, fire, glow, high, blaze) = (nil, [], nil, 0, .zero)
        return isSmoking
    }

    /// Whether any of its smoke is still in the air.
    var isSmoking: Bool { smoke?.isHidden == false }

    /// The smoke of a new fire has to get up there first. When one goes out nothing more comes
    /// off it, and what there was goes on up, which takes as long as it took to get that far.
    private func rise(by seconds: Double, isOut: Bool, _ dt: Double) {
        if isOut { gone = had == nil ? 1 : min(gone + seconds / (Self.climbing * climbed), 1) } else {
            if gone >= 1 { (climbed, gone) = (0.02, 0) }
            gone = max(gone - dt / 4, 0)
            climbed = min(climbed + dt / Self.climbing, 1)
        }
        smoke?.isHidden = gone >= 1
        smoke?.simdScale = SIMD3(Float(max(1 - gone, 0.001)), 1, 1) * Float(climbed)
    }
}
