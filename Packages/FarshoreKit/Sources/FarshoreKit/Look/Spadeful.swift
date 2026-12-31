import Foundation
import SceneKit
import simd

/// A load of earth: on a spade, and in the air once they have thrown it.
///
/// It is one mesh of lumps and crumbs. What becomes of each of them in the air is worked out while it is drawn, see `Shaders.spadefulShape`:
/// they come apart, and every one turns about itself. All of them together go where `Dig.Load` says.
final class Spadeful {
    let node = SCNNode()
    let paint: SCNMaterial
    /// How much of it there is, and whether it has left the blade.
    private(set) var much: Float = 0
    private(set) var isInTheAir = false

    /// What it is made of: how much of it is sand, how far down it comes from, and how much of what grew or lay there is still on it, all 0 to 1.
    struct Kind: Equatable { var sand: Float = 0, low: Float = 0, turf: Float = 0, ground = GroundCover.Kind.grass }
    var kind = Kind() {
        didSet { paint.setValue(NSValue(scnVector4: SCNVector4(kind.sand, kind.low, kind.turf, kind.ground == .leaves ? 2 : 1)), forKey: "fsEarth") }
    }

    /// - Parameter ground: what the ground is painted with. This has the same earth in it.
    init(like ground: SCNMaterial) {
        paint = IslandLook.outdoors(surface: Shaders.spadeful, geometry: Shaders.spadefulShape)
        paint.lightingModel = .physicallyBased
        paint.name = "spadeful"
        (ground.value(forKey: "gColors") as? SCNMaterialProperty).map { paint.setValue(SCNMaterialProperty(contents: $0.contents as Any), forKey: "gColors") }
        // Two of them can be there at once, and each casts a shadow of its own.
        let shape = Self.mesh.geometry()
        shape.firstMaterial = paint
        node.geometry = shape
        // It leaves the place that it is drawn at.
        node.boundingBox = (SCNVector3(-4, -4, -4), SCNVector3(4, 4, 4))
        defer { kind = Kind() }
        hide()
    }

    /// On the blade of a spade that lies like that, so much of it.
    func lie(on spade: simd_float4x4, _ much: Float) {
        (self.much, isInTheAir) = (much, false)
        node.isHidden = much == 0
        let lie: simd_float4x4 = spade * Spade.holds
        node.simdWorldTransform = lie
        say(speed: .zero, after: 0)
    }

    /// In the air, from where it was, so long after that.
    func fly(_ load: Dig.Load, after seconds: Double) {
        isInTheAir = true
        say(speed: SIMD3<Float>(load.speed), after: Float(seconds))
    }

    /// To be seen there, for as long as nobody looks: see `IslandEngine.framesUnseen`.
    func rehearse(at place: SIMD3<Float>) {
        lie(on: matrix_identity_float4x4, 1)
        node.simdWorldPosition = place
    }

    func hide() {
        (much, isInTheAir) = (0, false)
        node.isHidden = true
        say(speed: .zero, after: 0)
    }

    /// Tells whoever draws it. It is drawn in its own space, and that stays as the blade was.
    private func say(speed: SIMD3<Float>, after seconds: Float) {
        let back = node.simdWorldTransform.inverse
        func own(_ way: SIMD3<Float>) -> SIMD3<Float> { simd_make_float3(back * SIMD4(way, 0)) }
        let on = own(speed), down = own(SIMD3(0, -Float(Dig.Load.drop), 0))
        paint.setValue(NSValue(scnVector4: SCNVector4(on.x, on.y, on.z, seconds)), forKey: "fsThrow")
        paint.setValue(NSValue(scnVector4: SCNVector4(down.x, down.y, down.z, much)), forKey: "fsFall")
    }

    // MARK: - What it is made of

    /// So far it goes to either side of its middle, to either end of the blade, and up.
    private static let wide: Float = 0.088, long: Float = 0.108, high: Float = 0.095

    /// How high it is there.
    private static func top(_ x: Float, _ z: Float) -> Float { high * pow(max(1 - x * x / (wide * wide) - z * z / (long * long), 0), 0.6) }

    /// It lies on y = 0, and goes along z to the edge of the blade. With every corner there is the middle of the lump that it is a corner of,
    /// and which one that is.
    static let mesh: MeshPack.Mesh = {
        var all = MeshPack.Mesh(), random = SeededRandom(seed: 0x10AD), count: Float = 0
        func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }
        func lump(_ shape: Crumbs.Shape, at middle: SIMD3<Float>, _ size: Float, flat: Float) {
            let turn = simd_quatf(angle: between(0, 2 * .pi), axis: SIMD3(0, 1, 0)), tilt = simd_quatf(angle: between(-0.4, 0.4), axis: SIMD3(1, 0, 0)), long = between(0.85, 1.2)
            let points = shape.points.map { p -> SIMD3<Float> in
                let much = size * between(0.78, 1.18)
                return (turn * tilt).act(SIMD3(p.x * long, p.y * flat, p.z) * much)
            }
            for side in shape.sides {
                let p = side.map { points[$0] }, out = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
                for corner in p {
                    all.indices.append(UInt32(all.points.count))
                    all.points.append(middle + corner)
                    // Broken, but not cut.
                    all.normals.append(simd_normalize(out + simd_normalize(corner) * 1.1))
                    all.uvs.append(SIMD2(middle.x, middle.y))
                    all.extras.append(SIMD2(middle.z, count))
                }
            }
            count += 1
        }
        // The spade has cut it out in one piece, more or less, and that has broken.
        for at in [SIMD3<Float>(-0.040, 0.030, -0.052), SIMD3(0.038, 0.028, -0.040), SIMD3(-0.034, 0.030, 0.040), SIMD3(0.040, 0.030, 0.048), SIMD3(0.002, 0.054, 0.000)] {
            lump(Crumbs.lump, at: at, between(0.046, 0.056), flat: 0.72)
        }
        for n in 0..<14 {
            let way = Float(n) * 2.4, out = (Float(n) + 0.5) / 14, x = cos(way) * out.squareRoot() * wide * 0.86, z = sin(way) * out.squareRoot() * long * 0.88, size = between(0.018, 0.034)
            lump(Crumbs.lump, at: SIMD3(x, max(top(x, z) - size * 0.2, size * 0.5), z), size, flat: 0.8)
        }
        for _ in 0..<150 {
            let way = between(0, 2 * .pi), out = between(0, 1).squareRoot() * 0.98, x = cos(way) * out * wide, z = sin(way) * out * long, size = 0.005 + 0.013 * pow(between(0, 1), 2)
            lump(Crumbs.crumb, at: SIMD3(x, top(x, z) + size * 0.3, z), size, flat: 0.8)
        }
        return all
    }()
}
