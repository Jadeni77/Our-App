import Foundation
import SceneKit
import simd

/// Where the player is, and the body they are wearing.
///
/// **No physics body** — the ground is a height function, so standing on it is
/// one sample rather than a simulation. That is far cheaper, exactly
/// reproducible, and it cannot fall through the world.
public final class PlayerNode: SCNNode {
    public private(set) var worldX: Double = 0
    public private(set) var worldZ: Double = 0

    /// Which way the body is pointing, in the same `(sin, cos)` world
    /// convention `LocomotionRules` documents. Distinct from `heading`, which
    /// is where the *camera* looks: walking backward relative to where you are
    /// looking still faces the body the way it is walking.
    public private(set) var facing: Double = 0

    private(set) var person: Person?
    private(set) var velocity: SIMD2<Double> = .zero
    /// What there was to hear of them in the last frame.
    private(set) var heard = Person.Sounds()
    /// What they are bent over, while they are.
    private var attention: SIMD2<Double>?
    /// How high the water has been on them, and how wet that still is.
    private var tide = (line: -1000.0, wet: 0.0)

    public override init() {
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Changes bodies. The old one has to be taken out of the scene and not
    /// just forgotten: its parent holds on to it, so it would keep standing at
    /// the player's feet.
    func wear(_ person: Person?) {
        self.person?.node.removeFromParentNode()
        self.person = person
        guard let person else { return }
        addChildNode(person.node)
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0))
    }

    public func place(x: Double, z: Double, facing: Double? = nil, on terrain: Terrain) {
        worldX = x
        worldZ = z
        velocity = .zero
        attention = nil
        person?.getUp()
        if let facing { self.facing = facing }
        person?.node.simdOrientation = simd_quatf(angle: Float(self.facing), axis: SIMD3(0, 1, 0))
        settle(on: terrain)
    }

    /// Goes down on one knee and does something with their hands, turning to
    /// face it first.
    func busy(with act: Person.Act, at spot: SIMD2<Double>) {
        person?.perform(act)
        attention = spot
    }

    /// Down, and staying there until they are put somewhere else.
    func fall() {
        person?.perform(.fall)
        attention = nil
    }

    /// The spot this far in front of the body.
    func ahead(_ distance: Double) -> (x: Double, z: Double) {
        (x: worldX + sin(facing) * distance, z: worldZ + cos(facing) * distance)
    }

    public func step(input: SIMD2<Double>, heading: Double, dt: Double, terrain: Terrain,
                     obstacles: Obstacles = .none) {
        let wanted = LocomotionRules.displacement(input: input, heading: heading, dt: 1)
        velocity = LocomotionRules.velocity(velocity, toward: wanted, dt: dt)
        // Turned by what is asked for, not by what is happening: somebody
        // reversing looks where they mean to go before their weight follows.
        if wanted != .zero || person?.isBusy != true { attention = nil }
        let toward = attention.map { $0 - SIMD2(worldX, worldZ) } ?? wanted
        facing = FacingRules.face(current: facing, towards: toward, dt: dt)

        let before = SIMD2(worldX, worldZ)
        if velocity != .zero, dt > 0 { walk(dt, terrain, obstacles) }
        settle(on: terrain)
        soak(dt, terrain)

        guard let person else { return heard = Person.Sounds() }
        // Meaning to go is walking off. Not having come to a stop yet is not.
        if wanted != .zero { person.leave() }
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0))
        // What the ground says was covered, not what the thumb asked for, so
        // that a slope, or a tree, slows the legs with the rest of them.
        let covered = SIMD2(worldX, worldZ) - before
        let sine = sin(facing), cosine = cos(facing), foot = terrain.height(atX: worldX, z: worldZ)
        heard = person.live(travelled: (covered.x * covered.x + covered.y * covered.y).squareRoot(), seconds: dt,
                            gaze: heading - facing) { spot in
            let x = worldX + Double(spot.x) * cosine + Double(spot.y) * sine
            let z = worldZ - Double(spot.x) * sine + Double(spot.y) * cosine
            return Float(terrain.height(atX: x, z: z) - foot)
        }
    }

    private func walk(_ dt: Double, _ terrain: Terrain, _ obstacles: Obstacles) {
        let move = velocity * dt
        let length = (move.x * move.x + move.y * move.y).squareRoot()
        let here = terrain.height(atX: worldX, z: worldZ), sea = terrain.definition.seaLevel
        let factor = LocomotionRules.slopeFactor(from: here, to: terrain.height(atX: worldX + move.x, z: worldZ + move.y), over: length)
            * LocomotionRules.wadingFactor(depth: sea - here)
        let start = SIMD2(worldX, worldZ)
        // Out of your depth, you go along the shore instead of into the sea.
        for way in [move, SIMD2(move.x, 0), SIMD2(0, move.y)] where way != .zero {
            let end = obstacles.step(from: start, to: start + way * factor)
            let there = terrain.height(atX: end.x, z: end.y)
            guard sea - there <= LocomotionRules.wadingDepth || there >= here else { continue }
            worldX = end.x
            worldZ = end.y
            return
        }
    }

    /// Clothes darken where the water has been, and take a minute to dry.
    private func soak(_ dt: Double, _ terrain: Terrain) {
        let sea = terrain.definition.seaLevel, depth = sea - Double(position.y)
        tide.wet = max(tide.wet - dt / 60, 0)
        if depth > 0.05 { tide = (max(depth, tide.wet > 0.2 ? tide.line : 0), 1) }
        guard tide.wet > 0 else { return }
        let look = SCNVector4(0, Float(Double(position.y) + tide.line), Float(tide.wet), 0)
        for material in person?.materials ?? [] where material.name != Person.hair {
            material.setValue(NSValue(scnVector4: look), forKey: "personLook")
        }
    }

    private func settle(on terrain: Terrain) {
        position = SCNVector3(Float(worldX), Float(terrain.height(atX: worldX, z: worldZ)), Float(worldZ))
    }
}
