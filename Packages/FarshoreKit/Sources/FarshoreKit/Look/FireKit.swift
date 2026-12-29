import Foundation
import SceneKit
import simd
import UIKit

/// What every fire on the island is made of, made once and lent to each.
///
/// The flames, sparks, glow and smoke are a few dozen cards that the GPU moves by
/// itself: nothing here is simulated, so three fires cost what one does and a
/// fire that has been burning for an hour looks no different from a new one.
final class FireKit {
    let ring: SCNGeometry?
    let logs: SCNGeometry?
    /// The same two in pieces, for a fire that is being laid or taken apart: the stones one after
    /// another round the ring, and the wood from the bottom up.
    let stones: [Piece], wood: [Piece]
    /// What lies under the wood once it has burnt for a while.
    let coals: SCNGeometry
    struct Piece {
        let shape: SCNGeometry
        /// Where the middle of it is.
        let at: SIMD3<Float>
    }
    let flames: SCNGeometry
    let sparks: SCNGeometry
    let glow: SCNGeometry
    let smoke: SCNGeometry
    /// What a log on one of them is made of.
    let log: SCNMaterial
    /// What fades with distance, for `Atmosphere`.
    let outdoors: [SCNMaterial]
    private let burning: [SCNMaterial]
    /// The tops of the stones, and whatever else a log can come to lie on.
    private let brim: [SIMD3<Float>]

    /// Metres. Where the stones end, which is also where you have to stop.
    static let radius: Double = 0.80
    /// Where a hand is that lays a stick on it: over the stones, and the end of the stick is in
    /// the middle.
    static let reach = Errand.Reach(into: 0.12, above: 0.34)
    /// Where something is that is held over it: at the side of the flames, and as high as they are bright.
    static let flames = Errand.Reach(into: 0.60, above: 0.60)
    /// And where their hands are that lay the stones of it or take them away.
    static let brim = Errand.Reach(into: 0.08, above: 0.16, aside: 0.17)

    /// Whether a plant would be standing in a fire that was there.
    static func covers(_ plant: IslandThing, x: Double, z: Double) -> Bool {
        hypot(x - plant.x, z - plant.z) < radius + plant.spread
    }

    /// How far from its middle no grass grows when so much of it is there, 0 to 1 as `Laying` has it:
    /// it gives way as the stones are laid. Below nought it grows all over, the widest flower as well.
    static func bare(_ laid: Double) -> Float {
        simd_mix(-0.44, Float(radius) + 0.06, Float(simd_clamp(laid * Laying.seconds / Laying.stones.last!, 0, 1)))
    }

    init(props: Props) {
        let stone = props.charred(.stone), wood = props.charred(.wood), coal = props.charred(.wood)
        log = props.burningLog()
        outdoors = [stone, wood, coal, log]
        for (material, lumps) in [(stone, SIMD4<Float>.zero), (wood, SIMD4(9, 12, 0.20, 0)), (coal, SIMD4(12, 12, 0.22, 1)), (log, SIMD4(104, 8.5, 0.20, 0))] {
            material.setValue(NSValue(scnVector4: SCNVector4(lumps)), forKey: "fireLumps")
            material.setValue(props.noise, forKey: "fireNoise")
        }

        func made(_ mesh: MeshPack.Mesh, of material: SCNMaterial) -> SCNGeometry {
            let shape = mesh.geometry()
            shape.materials = [material]
            return shape
        }
        func pieces(_ meshes: [MeshPack.Mesh], of material: SCNMaterial) -> [Piece] {
            meshes.map { Piece(shape: made($0, of: material), at: $0.points.reduce(.zero, +) / Float(max($0.points.count, 1))) }
        }
        let pile = Self.pile(in: props.pack)
        let round = Self.ring(in: props.pack)
        ring = round.map { made($0, of: stone) }
        brim = round?.points.filter { $0.y > 0.1 } ?? []
        logs = pile.isEmpty ? nil : made(pile.reduce(into: MeshPack.Mesh()) { $0.add($1, matrix_identity_float4x4) }, of: wood)
        stones = pieces(Self.stones(in: props.pack), of: stone)
        self.wood = pieces(pile, of: wood)
        coals = made(Self.bed(), of: coal)

        func card(_ shape: String, _ paint: String) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.isDoubleSided = true
            material.blendMode = .alpha
            material.writesToDepthBuffer = false
            material.shaderModifiers = [.geometry: shape, .fragment: paint]
            material.setValue(props.noise, forKey: "fireNoise")
            return material
        }
        let flame = card(Shaders.flameShape, Shaders.flame), spark = card(Shaders.sparkShape, Shaders.spark)
        let halo = card(Shaders.glowShape, Shaders.glow), puff = card(Shaders.smokeShape, Shaders.smoke)
        flames = Self.cards(Self.tongues, flame)
        var random = SeededRandom(seed: 0xF12E)
        func roll() -> Float { Float(random.nextDouble()) }
        sparks = Self.cards((0..<26).map { _ in Card(own: SIMD3(roll(), roll(), roll())) }, spark)
        glow = Self.cards([Card(own: .zero)], halo)
        let puffs = 30
        smoke = Self.cards((0..<puffs).map { Card(own: SIMD3((Float($0) + roll() * 0.3) / Float(puffs), roll(), roll())) }, puff)
        burning = outdoors + [flame, spark, halo, puff]
    }

    func apply(seconds: Double, eye: SIMD3<Float>, sky: SkyState) {
        let dark = Self.darkness(sky)
        let clock = SCNVector4(Float(seconds), 1, simd_mix(1.20, 0.34, dark), 1)
        // Smoke is seen by whatever light there is, and there is always a little.
        let around = sky.ambient * (sky.ambientIntensity / 1000), sun = sky.keyColor * (sky.keyIntensity / 1000 * max(sky.key.y, 0.12) * 0.16)
        let air: SIMD3<Float> = around + sun + sky.horizon * 0.22
        for material in burning {
            material.setValue(NSValue(scnVector4: clock), forKey: "fireClock")
            material.setValue(NSValue(scnVector4: SCNVector4(SIMD4(eye, dark))), forKey: "fireEye")
            material.setValue(NSValue(scnVector4: SCNVector4(SIMD4(air, 0))), forKey: "smokeColor")
        }
    }

    /// 0 in full day, 1 at night: how much of what you see is by firelight.
    static func darkness(_ sky: SkyState) -> Float { simd_smoothstep(0.12, 0.88, sky.exposure) }

    /// What a log lies on that goes right across the fire, on one side of it: how far out that is, how high, how far from there
    /// up to the line between the ends of the log, and how far along that line from the middle of the fire.
    struct Seat { var far: Float, high: Float, thick: Float, along: Float }

    /// - Parameters:
    ///   - turned: how it is turned, from its own space into that of the fire.
    ///   - side: 1 for the side that its thinner end is on, and -1 for the other one.
    ///   - shift: how far its middle is from the middle of the fire, toward its thicker end.
    func seat(of log: Carrying.Load, turned: simd_float3x3, toward side: Float, shifted shift: Float) -> Seat {
        let way = turned.columns.0, level = simd_length(SIMD2(way.x, way.z)), out = SIMD2(way.x, way.z) / level, rise = way.y / level * side, edge = Float(Self.radius) - 0.2
        // Where it goes down toward its end, the bark over a stone belongs to a place farther along it.
        let under = log.thick * way.y * side
        var best = Seat(far: edge, high: 0, thick: log.reach(edge * side / level + shift, turned).down, along: edge / level), most = -Float.infinity
        for at in brim {
            let far = (at.x * out.x + at.z * out.y) * side
            guard far > 0.4 else { continue }
            let along = (far - under) / level, it = log.at(along * side + shift), middle = turned * SIMD3(0, it.at.y, it.at.z) * log.size
            let aside = (at.x - middle.x) * out.y - (at.z - middle.z) * out.x
            guard abs(aside) < it.thick else { continue }
            // It is round, and beside the middle of it there is more room under it.
            let line = at.y + (it.thick * it.thick - aside * aside).squareRoot() / level - middle.y, thick = it.thick / level - middle.y
            // The one that holds it up is the one for which it has to be highest in the middle of the fire.
            if line - far * rise > most { (most, best) = (line - far * rise, Seat(far: far, high: line - thick, thick: thick, along: along)) }
        }
        return best
    }

    // MARK: - Shapes

    static func ring(in pack: MeshPack) -> MeshPack.Mesh? {
        var ring = pack.mesh("pit")
        ring?.move(simd_float4x4(translation: SIMD3(0, 0.10, 0)))
        ring?.heat { at in 0.5 * (1 - simd_smoothstep(0.46, 0.72, simd_length(SIMD2(at.x, at.z)))) }
        return ring
    }

    /// Where one stone of the ring ends and the next begins, in degrees round it. The model is all
    /// in one piece, and there it is lowest.
    private static let seams: [Float] = [16, 54, 90, 117, 150, 178, 205, 227, 247, 280, 318, 344]

    /// Each stone of it by itself, and with it what lies in front of it on the inside. What is
    /// under the ground is left out: it would be seen as the stone comes down.
    static func stones(in pack: MeshPack) -> [MeshPack.Mesh] {
        guard let ring = ring(in: pack) else { return [] }
        var sides = [[Int]](repeating: [], count: seams.count)
        for side in stride(from: 0, to: ring.indices.count, by: 3) {
            let corners = (0..<3).map { ring.points[Int(ring.indices[side + $0])] }, middle = corners.reduce(.zero, +)
            guard corners.contains(where: { $0.y > 0 }) else { continue }
            let turn = atan2(middle.z, middle.x) * 180 / .pi, round = turn < 0 ? turn + 360 : turn
            sides[seams.firstIndex { round < $0 } ?? 0].append(side)
        }
        return sides.map(ring.part)
    }

    /// How high the split wood of a fire goes, from the lowest of its tips to the highest there can be.
    static let tips: ClosedRange<Float> = 0.36...0.58

    /// Split wood leaning in on itself, a log to either side of it, and
    /// the small stuff it was lit with lying about underneath. From the bottom up, as it is laid.
    ///
    /// The small stuff stays down there. A branch has arms, and stood on end in
    /// the middle of a fire it has a head too.
    static func pile(in pack: MeshPack) -> [MeshPack.Mesh] {
        let sticks = ["brancha", "branchb", "branchc"].compactMap(pack.mesh)
        guard sticks.count == 3 else { return [] }
        var all: [MeshPack.Mesh] = [], random = SeededRandom(seed: 0x10C5)
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        func lay(_ stick: MeshPack.Mesh, from: SIMD3<Float>, to: SIMD3<Float>, roll: Float, thick: Float) {
            let low = stick.points.map(\.z).min() ?? 0, high = stick.points.map(\.z).max() ?? 1
            let along = to - from, long = simd_length(along) / (high - low)
            let turn = simd_quatf(from: SIMD3(0, 0, 1), to: simd_normalize(along)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
            var m = simd_float4x4(turn)
            m.columns.0 *= thick
            m.columns.1 *= thick
            m.columns.2 *= long
            m.columns.3 = SIMD4(from - turn.act(SIMD3(0, 0, low * long)), 1)
            var laid = MeshPack.Mesh()
            laid.add(stick, m)
            all.insert(laid, at: 0)
        }
        for i in 0..<7 {
            let around = Float(i) / 7 * 2 * .pi + between(-0.16, 0.16), across = around + between(-0.9, 0.9)
            lay(split(arc: between(1.7, 2.9), turned: between(0, 6)),
                from: SIMD3(cos(around), 0, sin(around)) * between(0.33, 0.40) + SIMD3(0, 0.02, 0),
                to: SIMD3(cos(across), 0, sin(across)) * -between(0.02, 0.07) + SIMD3(0, between(Self.tips.lowerBound, Self.tips.upperBound), 0),
                roll: between(0, 6), thick: between(0.050, 0.066))
        }
        lay(split(arc: 3.5, turned: 0), from: SIMD3(-0.40, 0.055, -0.28), to: SIMD3(0.24, 0.06, -0.40), roll: 0.4, thick: 0.058)
        lay(split(arc: 3.5, turned: 2), from: SIMD3(0.42, 0.055, 0.06), to: SIMD3(-0.05, 0.06, 0.44), roll: 2.1, thick: 0.062)
        lay(sticks[0], from: SIMD3(-0.44, 0.05, 0.02), to: SIMD3(0.10, 0.09, 0.36), roll: 1.4, thick: 0.45)
        lay(sticks[2], from: SIMD3(0.40, 0.05, -0.22), to: SIMD3(-0.20, 0.10, -0.10), roll: 0.2, thick: 0.5)

        // Hottest at the bottom, and black as far up as the flames go.
        for i in all.indices { all[i].heat { 1 - simd_smoothstep(0.16, 0.50, simd_distance($0 * SIMD3(1, 0.75, 1), SIMD3(0, 0.06, 0))) } }
        return all
    }

    /// What is left of wood that has burnt: a heap of coals in the middle, and ashes round it as far
    /// as the stones and a little way in under them. At its edge it is in the ground.
    static func bed() -> MeshPack.Mesh {
        let around = 32, rings = 10, wide: Float = 0.60
        func high(_ x: Float, _ z: Float) -> Float {
            let out = simd_length(SIMD2(x, z)) / wide
            let lumps = 0.012 * sin(x * 31 + 1) * sin(z * 27 + x * 9) + 0.007 * sin(x * 57 + z * 13) * sin(z * 61 + 2)
            return 0.030 + 0.058 * (1 - simd_smoothstep(0, 0.72, out)) + lumps * (1 - out) - 0.080 * simd_smoothstep(0.80, 1, out)
        }
        var bed = MeshPack.Mesh()
        for r in 0...rings {
            for a in 0..<around {
                let out = Float(r) / Float(rings) * wide, angle = (Float(a) + Float(r % 2) / 2) / Float(around) * 2 * .pi
                let x = cos(angle) * out, z = sin(angle) * out, step: Float = 0.012
                bed.points.append(SIMD3(x, high(x, z), z))
                bed.normals.append(simd_normalize(SIMD3(high(x - step, z) - high(x + step, z), 2 * step, high(x, z - step) - high(x, z + step))))
                bed.uvs.append(SIMD2(x, z) * 1.9)
                bed.extras.append(SIMD2(0.9 + 2 * 1, 0))
            }
        }
        for r in 0..<rings {
            for a in 0..<around {
                let i = UInt32(r * around + a), j = UInt32(r * around + (a + 1) % around), n = UInt32(around)
                bed.indices += [i, j, i + n, j, j + n, i + n]
            }
        }
        // Black all over, and hot enough to glow where the wood stands on it.
        bed.heat { 0.45 + 0.55 * (1 - simd_smoothstep(0.10, 0.44, simd_length(SIMD2($0.x, $0.z)))) }
        return bed
    }

    /// A length of firewood, one long and one thick, lying along z: bark round as
    /// much of it as `arc` says, and split flat from there in to the heart.
    static func split(arc: Float, turned: Float) -> MeshPack.Mesh {
        var log = MeshPack.Mesh()
        let sides = 9, lengths = 6
        /// From one end to the other, over a piece of the way round it.
        func strip(_ across: [(at: SIMD2<Float>, out: SIMD2<Float>)], sheet: Float, shade: Float, wide: Float) {
            let start = UInt32(log.points.count), n = UInt32(across.count)
            for z in 0...lengths {
                let along = Float(z) / Float(lengths), girth = 1.06 - 0.12 * along + 0.05 * sin(along * 9 + turned)
                let bow = SIMD2(sin(turned), cos(turned)) * (0.30 * sin(along * .pi))
                for (i, edge) in across.enumerated() {
                    let knot = 1 + 0.07 * sin(Float(i) * 1.7 + along * 6 + turned * 3)
                    let at = edge.at * (girth * knot) + bow
                    log.points.append(SIMD3(at.x, at.y, along))
                    log.normals.append(SIMD3(edge.out.x, edge.out.y, 0))
                    log.uvs.append(SIMD2(Float(i) / Float(across.count - 1) * wide + turned, along * 1.1 + turned))
                    log.extras.append(SIMD2(shade + 2 * sheet, 0))
                }
            }
            for z in 0..<UInt32(lengths) {
                for i in 0..<(n - 1) {
                    let a = start + z * n + i, b = a + 1, c = a + n, d = c + 1
                    log.indices += [a, b, c, b, d, c]
                }
            }
        }
        let bark = (0...sides).map { i -> SIMD2<Float> in
            let angle = turned + arc * Float(i) / Float(sides)
            return SIMD2(cos(angle), sin(angle))
        }
        let first = bark[0], last = bark[sides], heart = (first + last) * -0.12
        let left = SIMD2(-last.y, last.x), right = SIMD2(first.y, -first.x)
        strip(bark.map { ($0, $0) }, sheet: 1, shade: 0.92, wide: 0.55)
        strip([(last, left), (heart, left)], sheet: 3, shade: 0.85, wide: 0.3)
        strip([(heart, right), (first, right)], sheet: 3, shade: 0.85, wide: 0.3)
        // Both ends, across the grain.
        for (z, out) in [(0, Float(-1)), (lengths, 1)] {
            let start = UInt32(log.points.count), rim = (0...sides).map { log.points[z * (sides + 1) + $0] }
            for at in [SIMD3(heart.x, heart.y, Float(z) / Float(lengths))] + rim {
                log.points.append(at)
                log.normals.append(SIMD3(0, 0, out))
                log.uvs.append(SIMD2(at.x, at.y) * 0.16 + turned)
                log.extras.append(SIMD2(0.5 + 2 * 3, 0))
            }
            for i in 1...UInt32(sides) { log.indices += out > 0 ? [start, start + i, start + i + 1] : [start, start + i + 1, start + i] }
        }
        return log
    }

    private struct Card {
        var foot = SIMD3<Float>.zero
        var size = SIMD2<Float>(1, 1)
        /// Three numbers of its own, by which it differs from the next.
        var own: SIMD3<Float>
        /// Flames stand on their foot; sparks and smoke are centred on it.
        var stands = false
    }

    private static let tongues: [Card] = {
        let spots: [(x: Float, z: Float, wide: Float, tall: Float)] = [
            (0, 0, 0.74, 1.12), (0.13, 0.06, 0.52, 0.80), (-0.12, 0.09, 0.50, 0.86), (0.02, -0.15, 0.50, 0.74),
            (0.23, -0.10, 0.34, 0.46), (-0.22, -0.07, 0.34, 0.50), (0.03, 0.25, 0.32, 0.42)]
        return spots.enumerated().map { i, s in
            Card(foot: SIMD3(s.x, 0.05, s.z), size: SIMD2(s.wide, s.tall), own: SIMD3(Float(i) * 0.137 + 0.05, 0, 0), stands: true)
        }
    }()

    private static func cards(_ cards: [Card], _ material: SCNMaterial) -> SCNGeometry {
        var mesh = MeshPack.Mesh()
        for card in cards {
            let base = UInt32(mesh.points.count)
            let corners: [SIMD2<Float>] = card.stands ? [SIMD2(-0.5, 0), SIMD2(0.5, 0), SIMD2(0.5, 1), SIMD2(-0.5, 1)]
                : [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
            for corner in corners {
                mesh.points.append(card.foot)
                mesh.normals.append(card.own)
                mesh.uvs.append(corner)
                mesh.extras.append(card.size)
            }
            mesh.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        let geometry = mesh.geometry()
        geometry.materials = [material]
        return geometry
    }
}

extension MeshPack.Mesh {
    /// Marks how close to the fire each point is, in the place where a living
    /// plant keeps how far it sways.
    mutating func heat(_ of: (SIMD3<Float>) -> Float) {
        for i in points.indices { extras[i].y = of(points[i]) }
    }

    mutating func move(_ by: simd_float4x4) {
        var moved = MeshPack.Mesh()
        moved.add(self, by)
        self = moved
    }

    /// Some of its sides by themselves, each given by where in `indices` it begins.
    func part(_ sides: [Int]) -> MeshPack.Mesh {
        var part = MeshPack.Mesh(), names: [UInt32: UInt32] = [:]
        for corner in sides.flatMap({ indices[$0..<($0 + 3)] }) {
            if names[corner] == nil {
                names[corner] = UInt32(part.points.count)
                part.points.append(points[Int(corner)])
                part.normals.append(normals[Int(corner)])
                part.uvs.append(uvs[Int(corner)])
                part.extras.append(extras[Int(corner)])
            }
            part.indices.append(names[corner]!)
        }
        return part
    }
}

extension simd_float4x4 {
    init(translation: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4(translation, 1)
    }
}
