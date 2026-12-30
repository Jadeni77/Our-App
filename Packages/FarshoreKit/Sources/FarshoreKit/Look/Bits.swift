import Foundation
import SceneKit
import simd

/// What comes off a tree while it is cut down: chips where the axe goes in, and leaves from its crown.
///
/// **Where each of them comes down is worked out when it comes off.** So none is ever in the ground. And
/// none is made while anybody plays: what has lain there longest flies again.
final class Bits: SCNNode, Grounded {
    /// One of them on its way, from when it comes off.
    private struct Flight {
        let from: SIMD3<Float>, speed: SIMD3<Float>
        /// How quickly the air slows it down, and how fast it sinks when that is done.
        let drag: Float, sink: Float
        /// To which side a leaf swings and how far, how often, and where in that it begins. A chip does not.
        var swing = SIMD3<Float>.zero, beat: Float = 0, phase: Float = 0
        /// About what it turns, and how fast.
        let axis: SIMD3<Float>, spin: Float
        /// How it lies there in the end, where, and after how many seconds.
        var rest = simd_quatf(angle: 0, axis: up), to = SIMD3<Float>.zero, down: Float = 0

        func place(_ t: Float) -> SIMD3<Float> {
            let slowed = 1 - exp(-drag * t), far = slowed / drag
            let aside = swing * (slowed * (sin(beat * t + phase) - sin(phase)))
            return from + speed * far + aside - up * (sink * (t - far))
        }

        func turn(_ t: Float) -> simd_quatf {
            let left = max(down - t, 0)
            guard beat > 0 else { return simd_quatf(angle: -spin * left, axis: axis) * rest }
            // Like something in a bowl: the further to one side, the more that side of it is up.
            let rock = simd_quatf(angle: 0.9 * sin(beat * t + phase), axis: axis)
            return simd_slerp(rest, simd_quatf(angle: spin * left, axis: up) * rock, simd_smoothstep(0, 0.4, left))
        }
    }

    private struct Bit {
        let node: SCNNode
        var flight: Flight?, age: Float = 0, size: Float = 1
    }

    private static let up = SIMD3<Float>(0, 1, 0)
    /// So many come off with one stroke. There are as many of both as the thickest tree there is has.
    private static let perStroke = 12, most = (chips: 120, leaves: 200)
    /// From how far off anybody sees them, in metres.
    private static let reach: Float = 26

    private var chips: [Bit] = [], leaves: [Bit] = []
    private var next = (chip: 0, leaf: 0)
    /// Chips of bare wood, and those that have bark on one side. Leaves, and twigs with a few of them.
    private let shapes: (bare: [SCNGeometry], barked: [SCNGeometry], leaves: [SCNGeometry], twigs: [SCNGeometry])
    var terrain: Terrain
    private var random = SeededRandom(seed: 0xC41B5)
    /// Everything here that fades with distance.
    let outdoors: [SCNMaterial]

    init(_ props: Props, on terrain: Terrain) {
        self.terrain = terrain
        let fading = SIMD4(Self.reach - 6, Self.reach, 0, 1)
        let wood = props.timber(reach: fading)
        let green = props.leafy(props.leaves, shape: Shaders.timberShape, reach: fading)
        outdoors = [wood, green]
        func painted(_ mesh: MeshPack.Mesh, _ paint: SCNMaterial) -> SCNGeometry {
            let shape = mesh.geometry()
            shape.materials = [paint]
            return shape
        }
        shapes = (bare: (0..<4).map { painted(Self.chip($0, hasBark: false), wood) }, barked: (0..<3).map { painted(Self.chip($0 + 4, hasBark: true), wood) },
                  leaves: Self.singles.enumerated().map { painted(Self.leaf($1, tint: Float($0) * 0.25 + 0.15), green) },
                  twigs: Self.sprigs.enumerated().map { painted(Self.leaf($1, tint: Float($0) * 0.4 + 0.3), green) })
        super.init()
        func bit() -> Bit {
            let node = SCNNode()
            node.isHidden = true
            // They share their shapes, and are drawn in one go for it. See `SCNGeometry.toItself`.
            node.castsShadow = false
            addChildNode(node)
            return Bit(node: node)
        }
        chips = (0..<Self.most.chips).map { _ in bit() }
        leaves = (0..<Self.most.leaves).map { _ in bit() }
        // So that every one of these is drawn once before anybody is looking.
        for (n, shape) in (shapes.bare + shapes.barked).enumerated() { chips[n].node.geometry = shape }
        for (n, shape) in (shapes.leaves + shapes.twigs).enumerated() { leaves[n].node.geometry = shape }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }

    // MARK: - Coming off

    /// One stroke.
    /// - Parameters:
    ///   - notch: where the axe went in.
    ///   - out: which way that is open. It is level.
    ///   - isFirst: whether there was bark there.
    func chips(from notch: SIMD3<Float>, _ out: SIMD3<Float>, isFirst: Bool) {
        for n in 0..<Self.perStroke {
            let way = simd_quatf(angle: between(-1, 1), axis: Self.up).act(out), axis = simd_normalize(SIMD3(between(-1, 1), between(-1, 1), between(-1, 1)) + Self.up * 0.01)
            let speed: SIMD3<Float> = way * between(0.9, 2.9) + Self.up * between(0.4, 2.6), from: SIMD3<Float> = notch + way * between(0, 0.03) + Self.up * between(-0.02, 0.03)
            let shape = isFirst && n % 2 == 0 ? shapes.barked[n / 2 % shapes.barked.count] : shapes.bare[n % shapes.bare.count]
            launch(&chips[next.chip], Flight(from: from, speed: speed, drag: 0.5, sink: 9.8 / 0.5, axis: axis, spin: between(8, 24)), shape, size: between(0.65, 1.35), lift: 0.004)
            next.chip = (next.chip + 1) % chips.count
        }
    }

    /// Leaves that a stroke has shaken off.
    /// - Parameters:
    ///   - places: where they come off, one from each.
    ///   - size: how big the tree is.
    func leaves(from places: [SIMD3<Float>], size: Float) { shed(places, size, hurry: 0.5, twigs: 7, twig: 1) }

    /// And when all of its crown hits the ground.
    func burst(from places: [SIMD3<Float>], size: Float) { shed(places, size, hurry: 3.6, twigs: 3, twig: 1.7) }

    /// - Parameters:
    ///   - hurry: how fast they are thrown about, in metres a second.
    ///   - twigs: every so many-th is a twig, and `twig` how much bigger that is than the ones in the picture.
    private func shed(_ places: [SIMD3<Float>], _ size: Float, hurry: Float, twigs: Int, twig: Float) {
        for (n, place) in places.enumerated() {
            let around = between(0, 2 * .pi), swing = SIMD3(sin(around), 0, cos(around)), away = between(0, 2 * .pi), out = SIMD3(sin(away), 0, cos(away))
            let speed: SIMD3<Float> = out * (hurry * between(0.3, 1)) + Self.up * (hurry * between(0, 2)), isTwig = n % twigs == twigs - 1
            // Whatever is in the ground already comes up from there.
            let from = SIMD3(place.x, max(place.y, surface(place) + 0.1), place.z)
            var flight = Flight(from: from, speed: speed, drag: 3.2, sink: isTwig ? between(1.7, 2.2) : between(0.85, 1.4), axis: simd_cross(swing, Self.up), spin: between(-1.6, 1.6))
            (flight.swing, flight.beat, flight.phase) = (swing * between(0.10, 0.24), between(3.2, 5.2), between(0, 2 * .pi))
            let shape = isTwig ? shapes.twigs[n / twigs % shapes.twigs.count] : shapes.leaves[n % shapes.leaves.count]
            launch(&leaves[next.leaf], flight, shape, size: size * between(0.8, 1.15) * (isTwig ? twig : 1), lift: 0.012)
            next.leaf = (next.leaf + 1) % leaves.count
        }
    }

    private func surface(_ at: SIMD3<Float>) -> Float { Float(terrain.surface(atX: Double(at.x), z: Double(at.z))) }

    /// - Parameter lift: how high its middle is when it lies there.
    private func launch(_ bit: inout Bit, _ flight: Flight, _ shape: SCNGeometry, size: Float, lift: Float) {
        var flight = flight
        func isDown(_ t: Float) -> Bool { let at = flight.place(t); return at.y <= surface(at) + lift }
        var after: Float = 0
        while after < 20, !isDown(after + 0.04) { after += 0.04 }
        var step: Float = 0.02
        while step > 0.0005 {
            if !isDown(after + step) { after += step }
            step /= 2
        }
        let to = flight.place(after)
        flight.down = after
        flight.to = to
        flight.rest = simd_quatf(from: Self.up, to: terrain.up(atX: Double(to.x), z: Double(to.z))) * simd_quatf(angle: between(0, 2 * .pi), axis: Self.up)
        (bit.flight, bit.age, bit.size) = (flight, 0, size)
        bit.node.geometry = shape
    }

    // MARK: - On their way

    /// One picture.
    func step(_ dt: Double, eye: SIMD3<Float>) {
        for i in chips.indices { move(&chips[i], Float(dt), eye) }
        for i in leaves.indices { move(&leaves[i], Float(dt), eye) }
    }

    private func move(_ bit: inout Bit, _ dt: Float, _ eye: SIMD3<Float>) {
        guard let flight = bit.flight else { return }
        let was = bit.age
        bit.age += dt
        if was == 0 || was < flight.down {
            let t = min(bit.age, flight.down), at = flight.place(t)
            bit.node.simdTransform = simd_float4x4(translation: at) * simd_float4x4(flight.turn(t)) * simd_float4x4(diagonal: SIMD4(bit.size, bit.size, bit.size, 1))
        }
        let isFar = simd_distance(flight.to, eye) > Self.reach
        if bit.node.isHidden != isFar { bit.node.isHidden = isFar }
    }

    /// Where somebody has dug, what lay there went with the earth, and what is under that now nobody sees any more.
    func hasChanged(at cells: Set<CellIndex>) {
        func isOff(_ bit: Bit) -> Bool { bit.flight.map { abs($0.to.y - surface($0.to)) > 0.03 } ?? false }
        for i in chips.indices where isOff(chips[i]) { clear(&chips[i]) }
        for i in leaves.indices where isOff(leaves[i]) { clear(&leaves[i]) }
    }

    /// Another day. The wind has taken all of it.
    func settle() {
        for i in chips.indices { clear(&chips[i]) }
        for i in leaves.indices { clear(&leaves[i]) }
    }

    private func clear(_ bit: inout Bit) {
        bit.flight = nil
        bit.node.isHidden = true
    }

    // MARK: - Shapes

    /// A chip, in metres: split along the grain, thin at both ends, where the axe has gone in and where it
    /// has come out, and thicker between them.
    private static func chip(_ n: Int, hasBark: Bool) -> MeshPack.Mesh {
        var random = SeededRandom(seed: 0xC41F &+ UInt64(n) &* 7919), mesh = MeshPack.Mesh()
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        let long = between(0.020, 0.040), wide = between(0.007, 0.013), thick = between(0.0025, 0.0045)
        // Once round it: how far along, and how far to that side.
        let round: [SIMD2<Float>] = [SIMD2(-1, -0.2), SIMD2(-0.55, -0.9), SIMD2(0.45, -1), SIMD2(0.95, -0.45), SIMD2(0.8, 0.35), SIMD2(0.2, 1), SIMD2(-0.7, 0.75)]
        let skew = between(-0.35, 0.35)
        let rim = round.map { at -> SIMD3<Float> in
            let x = at.x * between(0.8, 1), z = at.y * between(0.75, 1) + x * skew
            return SIMD3(x * long, thick * (1 - 0.8 * abs(x)), z * wide)
        }
        let shift = SIMD2(between(0, 1), between(0, 1)), tint = between(0.2, 0.9)
        func face(_ corners: [SIMD3<Float>], bark: Bool = false) {
            let start = UInt32(mesh.points.count), flat = simd_normalize(simd_cross(corners[1] - corners[0], corners[2] - corners[0]))
            for corner in corners {
                mesh.points.append(corner)
                mesh.normals.append(flat)
                // The grain goes along the picture, and along the chip. Bark is as big as on a tree.
                let at = SIMD2(corner.z + corner.y, corner.x)
                mesh.uvs.append(shift + at / (bark ? 0.7 : 0.34))
                mesh.extras.append(SIMD2(bark ? 0.8 + 2 * 2 : 0.9 + 2 * Float(Timber.pale), tint))
            }
            mesh.indices += [start, start + 1, start + 2]
        }
        func below(_ at: SIMD3<Float>) -> SIMD3<Float> { SIMD3(at.x, -at.y, at.z) }
        let over = SIMD3(long * between(-0.2, 0.2), thick * 1.3, 0), under = SIMD3<Float>(0, -thick, 0)
        for i in rim.indices {
            let a = rim[i], b = rim[(i + 1) % rim.count]
            face([over, b, a], bark: hasBark)
            face([under, below(a), below(b)])
            face([a, b, below(b)])
            face([a, below(b), below(a)])
        }
        return mesh
    }

    /// Leaves that stand on their own in the picture of a tall tree's, and twigs at the rim of it: cut out
    /// round them, in dots from its upper left corner.
    private static let singles: [[SIMD2<Float>]] = [
        [SIMD2(306, 35), SIMD2(312, 28), SIMD2(321, 28), SIMD2(321, 42), SIMD2(313, 51), SIMD2(306, 51)],
        [SIMD2(359, 565), SIMD2(364, 562), SIMD2(380, 567), SIMD2(388, 580), SIMD2(382, 581), SIMD2(362, 572)],
        [SIMD2(364, 596), SIMD2(369, 592), SIMD2(377, 592), SIMD2(382, 598), SIMD2(381, 610), SIMD2(374, 616), SIMD2(369, 616), SIMD2(364, 606)],
        [SIMD2(933, 778), SIMD2(942, 773), SIMD2(955, 774), SIMD2(959, 779), SIMD2(954, 785), SIMD2(942, 786)]
    ]
    private static let sprigs: [[SIMD2<Float>]] = [
        [SIMD2(985.5, 326), SIMD2(985.5, 293), SIMD2(1008, 274), SIMD2(1023.5, 274), SIMD2(1023.5, 320), SIMD2(1015, 333), SIMD2(994.5, 333)],
        [SIMD2(924, 760), SIMD2(941, 760), SIMD2(942, 772), SIMD2(960, 773), SIMD2(960, 786), SIMD2(940, 787), SIMD2(939, 805), SIMD2(930, 805), SIMD2(918, 785)]
    ]

    /// One of those, as big as on a tree of its own size: a dot of that picture is so much of it. It is
    /// hollow, as leaves are.
    private static func leaf(_ outline: [SIMD2<Float>], tint: Float) -> MeshPack.Mesh {
        let dot: Float = 0.00162, middle = outline.reduce(.zero, +) / Float(outline.count), wide = outline.map { simd_distance($0, middle) }.max()!
        var mesh = MeshPack.Mesh()
        for (n, at) in ([middle] + outline).enumerated() {
            let off = (at - middle) * dot, slope = n == 0 ? .zero : simd_normalize(at - middle) * 0.35
            mesh.points.append(SIMD3(off.x, n == 0 ? -0.15 * wide * dot : 0, off.y))
            mesh.normals.append(simd_normalize(SIMD3(-slope.x, 1, -slope.y)))
            mesh.uvs.append(at / 1024)
            mesh.extras.append(SIMD2(0.86 + 2 * 1, tint))
        }
        let count = UInt32(outline.count)
        for i in 0..<count { mesh.indices += [0, 1 + (i + 1) % count, 1 + i] }
        return mesh
    }
}
