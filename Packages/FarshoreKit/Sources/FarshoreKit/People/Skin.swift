import SceneKit
import simd

/// Something that is held by bones, and moves as they do.
enum Skin {
    /// Which bones hold each of its points, and how firmly: four of them at most.
    struct Hold {
        let weights: SCNGeometrySource, bones: SCNGeometrySource

        init(_ weights: [SIMD4<Float>], by bones: [SIMD4<UInt16>]) {
            self.weights = SCNGeometrySource(data: weights.withUnsafeBytes { Data($0) }, semantic: .boneWeights,
                                             vectorCount: weights.count, usesFloatComponents: true, componentsPerVector: 4,
                                             bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
            self.bones = SCNGeometrySource(data: bones.withUnsafeBytes { Data($0) }, semantic: .boneIndices,
                                           vectorCount: bones.count, usesFloatComponents: false, componentsPerVector: 4,
                                           bytesPerComponent: 2, dataOffset: 0, dataStride: MemoryLayout<SIMD4<UInt16>>.stride)
        }
    }

    static func node(_ geometry: SCNGeometry, _ hold: Hold, bones: [SCNNode], unposed: [simd_float4x4]) -> SCNNode {
        let skin = SCNNode(geometry: geometry)
        skin.skinner = SCNSkinner(baseGeometry: geometry, bones: bones, boneInverseBindTransforms: unposed.map { NSValue(scnMatrix4: SCNMatrix4($0)) },
                                  boneWeights: hold.weights, boneIndices: hold.bones)
        skin.skinner?.skeleton = bones[0]
        // Modelled with arms out; what they are doing now fits in the same box.
        skin.boundingBox = (SCNVector3(-1.1, -0.6, -1.1), SCNVector3(1.1, 2.2, 1.1))
        return skin
    }

    /// A node for every bone of it, each in its parent.
    static func bones(of figure: Figure) -> [SCNNode] {
        let bones = figure.bones.map { bone in
            let node = SCNNode()
            node.name = bone.name
            node.simdPosition = bone.offset
            return node
        }
        for (i, bone) in figure.bones.enumerated() where bone.parent >= 0 { bones[bone.parent].addChildNode(bones[i]) }
        return bones
    }
}
