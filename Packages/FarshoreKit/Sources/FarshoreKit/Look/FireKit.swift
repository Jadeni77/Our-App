import Foundation
import SceneKit
import simd
import UIKit

/// What every fire on the island is made of, made once and lent to each.
///
/// The flames, sparks and smoke are a few dozen cards that the GPU moves by
/// itself: nothing here is simulated, so three fires cost what one does and a
/// fire that has been burning for an hour looks no different from a new one.
final class FireKit {
    let ring: SCNGeometry?
    let logs: SCNGeometry?
    let flames: SCNGeometry
    let sparks: SCNGeometry
    let smoke: SCNGeometry
    /// What fades with distance, for `Atmosphere`.
    let outdoors: [SCNMaterial]
    private let burning: [SCNMaterial]

    /// Metres. Where the stones end, which is also where you have to stop.
    static let radius: Double = 0.80

    init(props: Props) {
        let stone = props.still(.stone, surface: Shaders.charred), wood = props.still(.wood, surface: Shaders.charred)
        outdoors = [stone, wood]

        var circle = props.pack.mesh("pit")
        circle?.move(simd_float4x4(translation: SIMD3(0, 0.10, 0)))
        circle?.heat { at in 0.5 * (1 - simd_smoothstep(0.34, 0.62, simd_length(SIMD2(at.x, at.z)))) }
        ring = circle?.geometry()
        ring?.materials = [stone]
        logs = Self.stack(props.pack)?.geometry()
        logs?.materials = [wood]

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
        let puff = card(Shaders.smokeShape, Shaders.smoke)
        flames = Self.cards(Self.tongues, flame)
        var random = SeededRandom(seed: 0xF12E)
        func roll() -> Float { Float(random.nextDouble()) }
        sparks = Self.cards((0..<26).map { _ in Card(own: SIMD3(roll(), roll(), roll())) }, spark)
        smoke = Self.cards((0..<18).map { Card(own: SIMD3((Float($0) + roll() * 0.5) / 18, roll(), roll())) }, puff)
        burning = [stone, wood, flame, spark, puff]
    }

    func apply(seconds: Double, eye: SIMD3<Float>, sky: SkyState) {
        let dark = Self.darkness(sky)
        let clock = SCNVector4(Float(seconds), 1, simd_mix(1.20, 0.34, dark), 1)
        // Smoke is seen by whatever light there is, and there is always a little.
        let air = sky.ambient * (sky.ambientIntensity / 1000) + sky.keyColor * (sky.keyIntensity / 1000 * max(sky.key.y, 0.12) * 0.16) + sky.horizon * 0.22
        for material in burning {
            material.setValue(NSValue(scnVector4: clock), forKey: "fireClock")
            material.setValue(NSValue(scnVector4: SCNVector4(SIMD4(eye, 0))), forKey: "fireEye")
            material.setValue(NSValue(scnVector4: SCNVector4(SIMD4(air, 0))), forKey: "smokeColor")
        }
    }

    /// 0 in full day, 1 at night: how much of what you see is by firelight.
    static func darkness(_ sky: SkyState) -> Float { simd_smoothstep(0.12, 0.88, sky.exposure) }

    // MARK: - Shapes

    /// Leaning in on each other over a bed of coals, with two laid flat.
    private static func stack(_ pack: MeshPack) -> MeshPack.Mesh? {
        let sticks = ["brancha", "branchb", "branchc"].compactMap(pack.mesh)
        guard sticks.count == 3 else { return nil }
        var all = MeshPack.Mesh()
        func lay(_ stick: MeshPack.Mesh, from: SIMD3<Float>, to: SIMD3<Float>, roll: Float, thick: Float) {
            let low = stick.points.map(\.z).min() ?? 0, high = stick.points.map(\.z).max() ?? 1
            let along = to - from, long = simd_length(along) / (high - low)
            let turn = simd_quatf(from: SIMD3(0, 0, 1), to: simd_normalize(along)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
            var m = simd_float4x4(turn)
            m.columns.0 *= thick
            m.columns.1 *= thick
            m.columns.2 *= long
            m.columns.3 = SIMD4(from - turn.act(SIMD3(0, 0, low * long)), 1)
            all.add(stick, m)
        }
        for i in 0..<6 {
            let around = Float(i) * .pi / 3 + [0.1, -0.2, 0.25, 0, -0.15, 0.2][i]
            let out = SIMD3(cos(around), 0, sin(around))
            lay(sticks[i % 3], from: out * (0.37 + 0.03 * Float(i % 2)) + SIMD3(0, 0.03, 0),
                to: -out * 0.05 + SIMD3(0, 0.50 + 0.05 * Float(i % 3), 0), roll: Float(i) * 1.7, thick: [0.62, 0.95, 0.95][i % 3])
        }
        lay(sticks[0], from: SIMD3(-0.42, 0.06, -0.20), to: SIMD3(0.40, 0.07, 0.14), roll: 0.4, thick: 0.6)
        lay(sticks[1], from: SIMD3(0.20, 0.07, -0.42), to: SIMD3(-0.16, 0.06, 0.40), roll: 2.1, thick: 1.0)

        // The coals: a low heap, painted from the same bark as the rest.
        let around = 20, rings = 5, start = UInt32(all.points.count)
        for r in 0...rings {
            for a in 0..<around {
                let out = Float(r) / Float(rings), angle = Float(a) / Float(around) * 2 * .pi
                let lump = 0.018 * sin(angle * 5 + out * 9) * sin(angle * 3 - out * 7)
                let at = SIMD3(cos(angle) * out * 0.46, 0.085 * (1 - out * out) + lump * out, sin(angle) * out * 0.46)
                all.points.append(at)
                all.normals.append(simd_normalize(SIMD3(at.x * 0.5, 1, at.z * 0.5)))
                all.uvs.append(SIMD2(at.x, at.z) * 1.9)
                all.extras.append(SIMD2(0.9 + 2 * 5, 0))
            }
        }
        for r in 0..<rings {
            for a in 0..<around {
                let i = start + UInt32(r * around + a), j = start + UInt32(r * around + (a + 1) % around), n = UInt32(around)
                all.indices += [i, j, i + n, j, j + n, i + n]
            }
        }
        all.heat { 1 - simd_smoothstep(0.16, 0.50, simd_distance($0, SIMD3(0, 0.08, 0))) }
        return all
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
}

extension simd_float4x4 {
    init(translation: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4(translation, 1)
    }
}
