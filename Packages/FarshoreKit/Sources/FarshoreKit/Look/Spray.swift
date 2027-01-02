import SceneKit
import simd

/// Drops that fly up where something has come down in the sea, or out of it.
///
/// It is one mesh of them. Where each of them is in the air is worked out while it is drawn: see `Shaders.sprayShape`.
final class Spray {
    let node = SCNNode()
    let paint = SCNMaterial()
    /// Seconds since they flew up, and how hard.
    private(set) var age = Double.infinity
    private var hard: Float = 0
    /// How many drops there are. Metres a second: as fast as the fastest of them gets up if it was as hard as can be. And seconds until all of them are down.
    static let drops = 120, fast: Float = 3.1
    static let life = 2 * Double(fast) / 9.8

    init() {
        let shape = Self.mesh.geometry()
        paint.name = "spray"
        paint.lightingModel = .constant
        paint.blendMode = .alpha
        paint.writesToDepthBuffer = false
        paint.isDoubleSided = true
        paint.shaderModifiers = [.geometry: Shaders.sprayShape, .fragment: Shaders.spray]
        shape.firstMaterial = paint
        node.geometry = shape
        // After the sea.
        (node.renderingOrder, node.castsShadow) = (61, false)
        // It leaves the place that it is drawn at.
        node.boundingBox = (SCNVector3(-2, -1, -2), SCNVector3(2, 2, 2))
        node.isHidden = true
        say()
    }

    /// Up with them, and more of them and higher the harder it was, 0 to 1. They come out of the sea all round that.
    func rise(from place: SIMD3<Float>, hard: Float, wide: Float) {
        (age, self.hard) = (0, hard)
        node.simdPosition = place
        paint.setValue(NSValue(scnVector4: SCNVector4(wide, 0, 0, 0)), forKey: "sprayFrom")
        say()
    }

    func step(_ seconds: Double) {
        guard age < Self.life else { return node.isHidden = true }
        say()
        node.isHidden = false
        age += seconds
    }

    /// To be seen there, for as long as nobody looks: see `IslandEngine.framesUnseen`.
    func rehearse(at place: SIMD3<Float>) {
        rise(from: place, hard: 0.5, wide: 0.1)
        (age, node.isHidden) = (0.1, false)
        say()
    }

    private func say() { paint.setValue(NSValue(scnVector4: SCNVector4(Float(min(age, 100)), hard, Self.fast, 0)), forKey: "sprayNow") }

    /// Four corners for each of them: which corner that is, and which of them.
    private static let mesh: MeshPack.Mesh = {
        var all = MeshPack.Mesh()
        for n in 0..<drops {
            let first = UInt32(all.points.count)
            for corner in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                all.points.append(.zero)
                all.normals.append(SIMD3(0, 1, 0))
                all.uvs.append(corner)
                all.extras.append(SIMD2(Float(n), Float(n) / Float(drops)))
            }
            all.indices += [0, 1, 2, 0, 2, 3].map { first + $0 }
        }
        return all
    }()
}

extension Shaders {
    /// Every drop up and to a side of its own, and down again. The faster it is the longer it looks, and it is always turned to whoever looks.
    ///
    /// sprayNow: x seconds, y how hard it was, z how fast the fastest of them gets up. sprayFrom: x how far from the middle they come out of the water.
    static let sprayShape = """
    #pragma arguments
    float4 sprayNow;
    float4 sprayFrom;
    #pragma varyings
    float3 fsDrop;
    #pragma body
    float fsN = _geometry.texcoords[1].x, fsT = sprayNow.x, fsHard = sprayNow.y;
    float4 fsA = fract(sin(fsN * float4(12.99, 78.23, 37.72, 51.37) + 0.5) * 437.58);
    // Most of them stay low, and the small ones get farthest.
    float fsUp = sprayNow.z * sqrt(fsHard) * mix(0.28, 1.0, fsA.x * fsA.x), fsOut = mix(0.10, 0.95, fsA.y) * mix(0.4, 1.0, fsHard), fsBig = mix(0.012, 0.004, fsA.x) * mix(0.5, 1.2, fsA.z * fsA.z);
    float2 fsSide = float2(cos(fsA.w * 6.2832), sin(fsA.w * 6.2832));
    float3 fsWay = float3(fsSide.x * fsOut, fsUp - 9.8 * fsT, fsSide.y * fsOut), fsAt = float3(fsSide.x, 0.0, fsSide.y) * (sprayFrom.x * (0.4 + 0.6 * fsA.z)) + float3(fsSide.x * fsOut, fsUp, fsSide.y * fsOut) * fsT - float3(0.0, 4.9 * fsT * fsT, 0.0);
    bool fsIsThere = fsAt.y > -0.02 && _geometry.texcoords[1].y < 0.15 + 0.85 * fsHard;
    float3 fsRight = scn_frame.inverseViewTransform[0].xyz, fsHigh = scn_frame.inverseViewTransform[1].xyz;
    float2 fsGoes = float2(dot(fsWay, fsRight), dot(fsWay, fsHigh));
    float fsQuick = length(fsGoes);
    fsGoes = fsQuick > 0.01 ? fsGoes / fsQuick : float2(0.0, 1.0);
    float2 fsCorner = _geometry.texcoords[0], fsFlat = fsGoes * (fsCorner.y * (fsBig + fsQuick * 0.009)) + float2(-fsGoes.y, fsGoes.x) * (fsCorner.x * fsBig);
    _geometry.position.xyz = fsIsThere ? fsAt + fsRight * fsFlat.x + fsHigh * fsFlat.y : float3(0.0, -5.0, 0.0);
    out.fsDrop = float3(fsCorner, fsA.z);
    """

    /// As light as the froth of the sea.
    static let spray = """
    #pragma transparent
    #pragma arguments
    float4 poolLight;
    #pragma body
    float fsFar = length(in.fsDrop.xy), fsMuch = (1.0 - smoothstep(0.35, 1.0, fsFar)) * mix(0.55, 0.95, in.fsDrop.z);
    _output.color = float4(poolLight.rgb * (0.80 * fsMuch), fsMuch);
    """
}
