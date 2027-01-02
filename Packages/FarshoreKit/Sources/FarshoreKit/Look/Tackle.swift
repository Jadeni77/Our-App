import SceneKit
import simd

/// What there is to be seen of the cord of a rod as long as somebody fishes with it: the float, a hook with a stone over it, and the cord itself, from the tip of the rod to the
/// hook. `Cord` says where all of that is.
final class Tackle {
    let root = SCNNode(), float: SCNNode, hook: SCNNode, string = SCNNode()
    /// What the cord is painted with. Where it goes is worked out while it is drawn: see `Shaders.cordShape`.
    let paint: SCNMaterial
    /// How thick it is, in metres.
    static let thick: Float = 0.003
    private static let pieces = (over: 18, under: 3)

    /// - Parameter stuff: what a float is made of: see `Props.float`.
    init(_ stuff: SCNMaterial) {
        let float = Rod.float.geometry(), hook = Rod.hook.geometry(), shape = Self.mesh.geometry()
        for geometry in [float, hook] { geometry.materials = [stuff] }
        (self.float, self.hook) = (SCNNode(geometry: float), SCNNode(geometry: hook))
        paint = IslandLook.outdoors(surface: Shaders.cord, geometry: Shaders.cordShape)
        paint.name = "cord"
        paint.lightingModel = .physicallyBased
        paint.isDoubleSided = true
        for key in ["cordFloat", "cordHook", "cordBelly"] { paint.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: key) }
        shape.materials = [paint]
        string.geometry = shape
        // It leaves the place that it is drawn at.
        string.boundingBox = (SCNVector3(-7, -7, -7), SCNVector3(7, 7, 7))
        for node in [self.float, self.hook, string] {
            node.castsShadow = false
            root.addChildNode(node)
        }
        root.isHidden = true
    }

    /// - Parameters:
    ///   - sea: how high that stands where the float is. What there is too much of the cord lies on it.
    ///   - eye: where it is looked at from.
    func show(_ cord: Cord, sea: Float, eye: SIMD3<Float>) {
        root.isHidden = cord.isBound
        float.simdTransform = Self.lie(cord.up, at: cord.float, to: eye)
        let way = cord.float - cord.hook
        hook.simdTransform = Self.lie(simd_length(way) > 1e-3 ? simd_normalize(way) : SIMD3(0, 1, 0), at: cord.hook)
        string.simdPosition = cord.tip
        say(cord.float - cord.tip, Self.thick, for: "cordFloat")
        say(cord.hook - cord.tip, sea - cord.tip.y, for: "cordHook")
        say(cord.belly, 0, for: "cordBelly")
    }

    /// All of it, small and there, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        root.isHidden = false
        for node in [float, hook] { node.simdTransform = simd_float4x4(translation: place) }
        string.simdPosition = place
        say(SIMD3(0.1, 0, 0), Self.thick, for: "cordFloat")
        say(SIMD3(0.1, -0.1, 0), -9, for: "cordHook")
    }

    private func say(_ xyz: SIMD3<Float>, _ w: Float, for key: String) { paint.setValue(NSValue(scnVector4: SCNVector4(SIMD4(xyz, w))), forKey: key) }
    private static func lie(_ up: SIMD3<Float>, at place: SIMD3<Float>) -> simd_float4x4 {
        var lie = simd_float4x4(up.y < -0.9999 ? simd_quatf(angle: .pi, axis: SIMD3(1, 0, 0)) : simd_quatf(from: SIMD3(0, 1, 0), to: up))
        lie.columns.3 = SIMD4(place, 1)
        return lie
    }

    /// With the flat side of its feather to there. Seen from its edge that would be a line and no more.
    private static func lie(_ up: SIMD3<Float>, at place: SIMD3<Float>, to eye: SIMD3<Float>) -> simd_float4x4 {
        let side = simd_cross(up, eye - place), long = simd_length(side)
        guard long > 1e-3 else { return lie(up, at: place) }
        return simd_float4x4(SIMD4(side / long, 0), SIMD4(up, 0), SIMD4(simd_cross(side / long, up), 0), SIMD4(place, 1))
    }

    /// A strip of two rows of points: how far along it each of them is, 0 to 1 up to the float and from there to 2, and on which side of it.
    private static let mesh: MeshPack.Mesh = {
        var mesh = MeshPack.Mesh()
        for i in 0...(pieces.over + pieces.under + 1) {
            // There are two at the float: one is across what comes to it, and the other across what goes on from it.
            let t = i <= pieces.over ? Float(i) / Float(pieces.over) : 1.0001 + 0.9999 * Float(i - pieces.over - 1) / Float(pieces.under)
            for side in [Float(-1), 1] {
                mesh.points.append(.zero)
                mesh.normals.append(SIMD3(0, 1, 0))
                mesh.uvs.append(SIMD2(t, side))
                mesh.extras.append(.zero)
            }
            let a = UInt32(i) * 2
            if i > 0 { mesh.indices += [a - 2, a - 1, a, a, a - 1, a + 1] }
        }
        return mesh
    }()
}

extension Shaders {
    /// A strip that looks at whoever looks at it, from the tip of the rod to the float and on to the hook.
    ///
    /// cordFloat: xyz from the tip to the float, and w how thick the cord is.
    /// cordHook: xyz from the tip to the hook, and w how high the sea is, from the tip as well.
    /// cordBelly: xyz how far the middle of it is from the straight line.
    static let cordShape = """
    #pragma arguments
    float4 cordFloat;
    float4 cordHook;
    float4 cordBelly;
    #pragma body
    float fsT = _geometry.texcoords[0].x, fsSide = _geometry.texcoords[0].y;
    float3 fsP = mix(cordFloat.xyz, cordHook.xyz, saturate(fsT - 1.0)), fsWay = cordHook.xyz - cordFloat.xyz;
    if (fsT <= 1.0) {
        fsP = cordFloat.xyz * fsT + cordBelly.xyz * (4.0 * fsT * (1.0 - fsT));
        fsWay = cordFloat.xyz + cordBelly.xyz * (4.0 - 8.0 * fsT);
        // What would be under the water lies on it, but for the last of it, which goes down to the float.
        fsP.y = max(fsP.y, min(cordHook.w + 0.004, cordFloat.y + (1.0 - fsT) * 0.6));
    }
    float3 fsTo = (scn_node.inverseModelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz - fsP;
    float fsFar = -(scn_node.modelViewTransform * float4(fsP, 1.0)).z;
    // From far away it is never thinner than it takes to be seen.
    float fsDot = 2.0 * fsFar * scn_frame.inverseResolution.y / scn_frame.projectionTransform[1][1];
    float3 fsOut = normalize(cross(fsWay, fsTo) + float3(1e-7, 0.0, 0.0));
    _geometry.position.xyz = fsP + fsOut * (fsSide * max(cordFloat.w * 0.5, fsDot * 0.65));
    float3 fsAlong = fsWay / max(length(fsWay), 1e-4);
    _geometry.normal = normalize(float3(0.0, 1.0, 0.0) - fsAlong * fsAlong.y + normalize(fsTo) * 0.35);
    """

    /// It is made of the same as what ties everything else together.
    static let cord = """
    #pragma body
    _surface.diffuse = float4(0.47, 0.37, 0.24, 1.0);
    _surface.roughness = 0.9;
    _surface.metalness = 0.0;
    """
}
