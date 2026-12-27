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
    /// How far the ground has turned them aside from the way they want to go. It follows the
    /// steps slowly, because each of them finds its own way along a wall.
    private var aside = 0.0
    /// What there was to hear of them in the last frame.
    private(set) var heard = Person.Sounds()
    /// What they have been asked to do with their hands and are not done with, in that order.
    private(set) var errands: [Errand] = []
    /// What there was to hear of those in the last frame.
    private(set) var noises: [Noise] = []
    /// Where the edge of their axe goes into the tree that they cut down, in the world: where it did
    /// with the last stroke, and where it will with the next. Whoever knows the tree says so.
    var edge: (last: SIMD3<Float>, next: SIMD3<Float>)?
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
        aside = 0
        (errands, noises) = ([], [])
        person?.getUp()
        if let facing { self.facing = facing }
        person?.node.simdOrientation = simd_quatf(angle: Float(self.facing), axis: SIMD3(0, 1, 0))
        settle(on: terrain)
    }

    /// How far ahead of their feet somebody's hands are, down on one knee.
    static let arm = 0.55
    /// How fast they go up to something of themselves. It is only ever a few steps.
    private static let pace = 2.0
    /// How deep the water is at most where they get down on one knee. In deeper water what they
    /// left there floats at least as high as their knees.
    private static let shallow = 0.3

    /// Does something with their hands, after whatever else they have been asked to do. What they
    /// are on their way to already they do not go to twice.
    func see(to errand: Errand) {
        guard errand.thing == nil || !errands.contains(where: { $0.thing == errand.thing && !$0.isReached }) else { return }
        errands.append(errand)
        // Whoever looks on while a tree falls has something else to do now.
        if errands[0].isEnding { person?.finish() }
    }

    /// Whether they are cutting down a tree, or on their way to one, and are to go on with it.
    var isFelling: Bool { errands.contains { $0.tree != nil && !$0.isEnding && !$0.isLeft } }

    /// That is enough. A stroke that is on its way they finish.
    func stopFelling() {
        errands.removeAll { $0.tree != nil && !$0.isBegun }
        guard let i = errands.firstIndex(where: { $0.tree != nil && !$0.isEnding }) else { return }
        errands[i].isEnding = true
        person?.finish()
    }

    /// That tree is through, and falls. They look at that before they put the axe away, unless there is
    /// something else for them to do.
    func watch(_ name: Int) {
        errands.removeAll { $0.tree?.name == name && !$0.isBegun }
        guard let i = errands.firstIndex(where: { $0.tree?.name == name }) else { return }
        errands[i].isEnding = true
        person?.finish(watching: errands.count == 1)
    }

    /// Down, and staying there until they are put somewhere else.
    func fall() {
        (errands, noises) = ([], [])
        person?.perform(.fall)
    }

    /// The spot this far in front of the body.
    func ahead(_ distance: Double) -> (x: Double, z: Double) {
        (x: worldX + sin(facing) * distance, z: worldZ + cos(facing) * distance)
    }

    public func step(input: SIMD2<Double>, heading: Double, dt: Double, terrain: Terrain,
                     obstacles: Obstacles = .none) {
        let asked = LocomotionRules.displacement(input: input, heading: heading, dt: 1)
        noises = []
        // Nobody is kept from walking off. What they had not got to yet they take in passing, and
        // what they have in their hand they put away as they go.
        if asked != .zero {
            Errand.quiet(&errands)
            for var errand in errands where !errand.isReached && errand.tree == nil { noises += errand.go(on: 1) }
            // A tree is not something that can be taken in passing.
            errands.removeAll { $0.tree == nil ? !$0.isReached : !$0.isBegun }
            for i in errands.indices where errands[i].tree != nil { errands[i].isLeft = true }
        }
        let wanted = asked == .zero ? onward(dt, terrain) : asked
        velocity = LocomotionRules.velocity(velocity, toward: wanted, dt: dt)
        let before = SIMD2(worldX, worldZ)
        // Only where a step ends is looked at. So a picture that took long is several short
        // steps: in a single one they could go right over the last bit of a cliff.
        let steps = max((dt * 30).rounded(.up), 0)
        var turn = 0.0
        if velocity != .zero { for _ in 0..<Int(steps) { turn = walk(dt / steps, terrain, obstacles) } }
        settle(on: terrain)
        soak(dt, terrain)

        // Turned by what is asked for, not by what is happening: somebody
        // reversing looks where they mean to go before their weight follows.
        // Only where the ground turns them aside do they look along it.
        aside += (turn - aside) * (1 - exp(-dt / 0.15))
        let ahead = asked == .zero ? errands.first { (!$0.isReached || person?.isBusy == true) && !$0.isLeft } : nil
        let toward = ahead.map { look(to: $0, from: before) } ?? LocomotionRules.turned(wanted, by: aside)
        facing = FacingRules.face(current: facing, towards: toward, dt: dt)

        defer { finish() }
        guard let person else { return heard = Person.Sounds() }
        // Meaning to go is walking off. Not having come to a stop yet is not.
        if asked != .zero { person.leave() }
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0))
        // What the ground says was covered, not what the thumb asked for, so
        // that a slope, or a tree, slows the legs with the rest of them.
        let covered = SIMD2(worldX, worldZ) - before
        let sine = sin(facing), cosine = cos(facing), foot = terrain.height(atX: worldX, z: worldZ)
        // Looking at what they go for, they may be going away from it.
        let isBack = ahead != nil && simd_dot(covered, SIMD2(sine, cosine)) < 0
        heard = person.live(travelled: simd_length(covered) * (isBack ? -1 : 1), seconds: dt,
                            gaze: heading - facing, aim: errands.first.flatMap { $0.isReached ? nil : aim(for: $0, person, terrain) }) { spot in
            let x = worldX + Double(spot.x) * cosine + Double(spot.y) * sine
            let z = worldZ - Double(spot.x) * sine + Double(spot.y) * cosine
            return Float(terrain.height(atX: x, z: z) - foot)
        }
        guard let first = errands.first, first.tree == nil else { return }
        if heard.hasDrawn || heard.isAtIt { errands[0].isDrawn = true }
        if heard.isAtIt { errands[0].grasp.map { person.hands?.take($0) } }
        if heard.isAtIt || errands[0].isReached { noises += errands[0].go(on: person.hands?.done ?? 1) }
    }

    /// Done with the first of them: out of their hands and on their back in one and the same
    /// picture. With nobody to be seen there are no hands to wait for.
    private func finish() {
        guard errands.first?.isBegun == true, person?.hands?.isAtWork != true else { return }
        noises += errands[0].go(on: 1)
        errands.removeFirst()
    }

    /// Where a tree is best that is so thick, from where they stand.
    private func stand(by thick: Double) -> SIMD2<Double> { person?.stand(by: thick) ?? SIMD2(0, Self.arm + thick) }

    /// Which way they turn for that: to it, or past it as much as it takes to have a tree at their right
    /// hand. From farther off they look where they go.
    private func look(to errand: Errand, from place: SIMD2<Double>) -> SIMD2<Double> {
        let way = errand.spot - place
        guard let thick = errand.tree?.thick else { return way }
        let best = stand(by: thick), near = 1 - simd_smoothstep(1.0, 1.6, simd_length(way))
        return LocomotionRules.turned(way, by: -atan2(best.x, best.y) * near)
    }

    /// Where their hands go for that.
    private func aim(for errand: Errand, _ person: Person, _ terrain: Terrain) -> Hands.Aim? {
        if let thick = errand.tree?.thick {
            guard let edge, !errand.isLeft else { return nil }
            func own(_ at: SIMD3<Float>) -> SIMD3<Float> { person.node.simdConvertPosition(at, from: nil) }
            return person.hands?.aim(from: own(edge.last), to: own(edge.next), thick: Float(thick))
        }
        if let grasp = errand.grasp { return grasp.aim(for: person.node) }
        guard let reach = errand.reach else { return nil }
        // The edge of what they stand in is behind them. It is in front of them, too.
        let place = SIMD2(worldX, worldZ), way = errand.spot - place, away = max(simd_length(way), 1e-6), at = place + way / away * max(away - errand.edge + reach.into, Double(Hands.nearest))
        let spot = person.node.simdConvertPosition(SIMD3(Float(at.x), Float(terrain.surface(atX: at.x, z: at.y) + reach.above), Float(at.y)), from: nil)
        return Hands.Aim(at: spot, along: SIMD3(0, -0.25, 1), wide: Float(reach.aside))
    }

    /// How they go about what they have been asked to do, one thing after the other: up to it,
    /// as near as their hands need to be, and then down.
    ///
    /// - Returns: which way they walk for it, and how fast.
    private func onward(_ dt: Double, _ terrain: Terrain) -> SIMD2<Double> {
        guard var next = errands.first, !next.isBegun else { return .zero }
        // For that one place is as good as another.
        if next.isAxe {
            let here = ahead(Self.arm)
            next.spot = SIMD2(here.x, here.z)
            errands[0].spot = next.spot
        }
        let way = next.spot - SIMD2(worldX, worldZ), away = max(simd_length(way), 1e-6), speed = simd_length(velocity)
        // A fire has stones round it, and nobody gets down with a boot in those: from there they
        // step back. On anything else they may be standing.
        let isStone = next.fire != nil, isTree = next.tree != nil
        let stand = next.tree.map { simd_length(self.stand(by: $0.thick)) } ?? next.edge + (isStone ? max(Self.arm, person?.room ?? 0) : Self.arm)
        let isNearer = abs(away - stand) < next.nearest - Self.pace / 4 * dt
        (errands[0].nearest, errands[0].stuck) = isNearer ? (abs(away - stand), 0) : (next.nearest, next.stuck + dt)
        // For less than a step nobody gets going, and nobody stops dead. Whatever is in their
        // way, they do not lean on it for long.
        let isSlow = speed < 0.5, on = speed * LocomotionRules.answering
        // A tree has to be where the axe comes down.
        let isTooNear = (isStone || isTree) && away < stand - (isSlow ? (isTree ? 0.06 : 0.1) : on)
        let isTooFar = away > (isSlow ? (isTree ? stand + 0.06 : next.edge + Self.arm + 0.25) : stand + on)
        guard isTooNear || isTooFar, errands[0].stuck < 0.5 else {
            if isTree {
                // Somewhere else they would strike at the air. And whoever is down on one knee gets up first.
                if abs(away - stand) > 0.2 { errands.removeFirst(); return .zero }
                if person?.isBusy == true { return .zero }
                edge = nil
            }
            person?.perform(next.act, isUpright: terrain.definition.seaLevel - Double(position.y) > Self.shallow)
            errands[0].isBegun = true
            return .zero
        }
        person?.leave()
        if isTooNear { person?.stepBack(by: stand - away) }
        // Turning round comes first.
        return way / away * Self.pace * (isTooNear ? -0.5 : 1) * max(simd_dot(way / away, SIMD2(sin(facing), cos(facing))), 0)
    }

    /// One step, and by how much it had to turn aside.
    private func walk(_ dt: Double, _ terrain: Terrain, _ obstacles: Obstacles) -> Double {
        let start = SIMD2(worldX, worldZ), here = terrain.height(atX: worldX, z: worldZ), sea = terrain.definition.seaLevel
        let wading = LocomotionRules.wadingFactor(depth: sea - here)
        // Nobody gets onto a cliff on foot. Whoever is on one all the same can go anywhere.
        let isOnACliff = !LocomotionRules.canStand(atX: worldX, z: worldZ, on: terrain)
        // Out of your depth, you go along the shore instead of into the sea; and at a cliff
        // along the foot of it, or along the edge.
        for (way, turn) in LocomotionRules.ways(round: velocity * dt) {
            let length = (way.x * way.x + way.y * way.y).squareRoot()
            let factor = wading * LocomotionRules.slopeFactor(from: here, to: terrain.height(atX: start.x + way.x, z: start.y + way.y), over: length)
            let end = obstacles.step(from: start, to: start + way * factor)
            // Going round a trunk may bring them out behind where they are. They would only
            // come back again, and so on for as long as anybody pushes.
            guard simd_dot(end - start, velocity) > 0 else { continue }
            let there = terrain.height(atX: end.x, z: end.y)
            guard sea - there <= LocomotionRules.wadingDepth || there >= here,
                  isOnACliff || LocomotionRules.canStand(atX: end.x, z: end.y, on: terrain) else { continue }
            worldX = end.x
            worldZ = end.y
            return turn
        }
        return 0
    }

    /// Clothes darken where the water has been, and take a minute to dry.
    private func soak(_ dt: Double, _ terrain: Terrain) {
        let sea = terrain.definition.seaLevel, depth = sea - Double(position.y)
        tide.wet = max(tide.wet - dt / 60, 0)
        if depth > 0.05 { tide = (max(depth, tide.wet > 0.2 ? tide.line : 0), 1) }
        guard tide.wet > 0 else { return }
        let look = SCNVector4(0, Float(Double(position.y) + tide.line), Float(tide.wet), 0)
        for material in (person?.materials ?? []) + (person?.harness?.cloth ?? []) where material.name != Person.hair {
            material.setValue(NSValue(scnVector4: look), forKey: "personLook")
        }
    }

    private func settle(on terrain: Terrain) {
        position = SCNVector3(Float(worldX), Float(terrain.height(atX: worldX, z: worldZ)), Float(worldZ))
    }
}
