import SceneKit
import UIKit

/// The shadow of a crab on the ground that it is on.
///
/// **The shadows that the sun casts by itself begin half a metre from what casts them**, or little less: see `IslandLook.makeKeyLight`. A crab is lower than that,
/// and without this it looks as if it floated.
enum Shade {
    /// Metres from the middle of it to each side. With a low sun it is longer than that, and nobody can tell from what is left of it.
    private static let wide: Float = 0.6

    static func material() -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "shade"
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.black
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.shaderModifiers = [.geometry: Shaders.shadeShape, .fragment: Shaders.shade]
        // Straight above, until somebody says.
        material.setValue(NSValue(scnVector4: SCNVector4(0, 1, 0, 0.5)), forKey: "shadeSun")
        return material
    }

    /// What it is painted on. All of them can share one, because it casts no shadow itself.
    static func sheet(_ paint: SCNMaterial) -> SCNGeometry {
        let corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { SCNVector3(Float($0.0) * wide, 0, Float($0.1) * wide) }
        let up = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: 4)
        let sheet = SCNGeometry(sources: [SCNGeometrySource(vertices: corners), SCNGeometrySource(normals: up)],
                                elements: [SCNGeometryElement(indices: [0, 2, 1, 0, 3, 2] as [UInt16], primitiveType: .triangles)])
        sheet.firstMaterial = paint
        return sheet
    }
}

extension Shaders {
    /// shadeSun: which way the sun is, or the moon, and how much of the light on level ground is from there.
    static let shadeShape = """
    #pragma arguments
    float4 shadeSun;
    #pragma varyings
    float2 fsShadeAt;
    float4 fsShadeSun;
    #pragma body
    out.fsShadeAt = _geometry.position.xz;
    // A slope has more of its light the more it looks that way, and none if it looks away from it.
    float3 fsWay = normalize((scn_node.inverseModelTransform * float4(shadeSun.xyz, 0.0)).xyz);
    float fsLit = shadeSun.w * max(fsWay.y, 0.0) / max(shadeSun.y, 0.02);
    out.fsShadeSun = float4(fsWay, fsLit / (fsLit + 1.0 - shadeSun.w));
    // A little nearer to the eye than the sand is, or that would come through where it is not quite flat.
    float3 fsEye = (scn_node.inverseModelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz;
    _geometry.position.xyz += normalize(fsEye - _geometry.position.xyz) * 0.02;
    """

    static let shade = """
    #pragma transparent
    #pragma body
    float2 fsAt = in.fsShadeAt;
    float3 fsSun = normalize(in.fsShadeSun.xyz);
    // Its shell is half as high as it is long, and stands over the ground. A straight line from here to the sun: how near does that come to the middle of it,
    // if its edge is at 1? The same for its legs, which let some of the light through. With the sun over the ground, the line never gets near either of them below it.
    float3 fsShell = float3(0.105, 0.036, 0.066), fsLegs = float3(0.175, 0.030, 0.110);
    float3 fsOff = float3(fsAt.x, 0.0, fsAt.y) - float3(0.0, 0.066, 0.004);
    float3 fsFrom = fsOff / fsShell, fsWay = fsSun / fsShell;
    float fsNear = length(fsFrom - fsWay * dot(fsFrom, fsWay) / dot(fsWay, fsWay));
    float fsDark = 1.0 - smoothstep(0.80, 1.18, fsNear);
    fsFrom = (fsOff + float3(0.0, 0.034, 0.0)) / fsLegs;
    fsWay = fsSun / fsLegs;
    fsNear = length(fsFrom - fsWay * dot(fsFrom, fsWay) / dot(fsWay, fsWay));
    fsDark = max(fsDark, 0.5 * (1.0 - smoothstep(0.45, 1.15, fsNear)));
    // And little of the sky is to be seen from under it.
    float2 fsUnder = fsAt / float2(0.150, 0.108);
    fsDark = fsDark * \(IslandLook.shadow) * in.fsShadeSun.w + 0.85 * exp(-dot(fsUnder, fsUnder)) * (1.0 - in.fsShadeSun.w);
    fsDark *= 1.0 - smoothstep(0.40, 0.58, length(fsAt));
    _output.color = float4(0.0, 0.0, 0.0, fsDark * _output.color.a);
    """
}
