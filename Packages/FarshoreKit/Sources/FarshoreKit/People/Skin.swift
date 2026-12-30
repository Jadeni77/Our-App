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

    /// The other shape that a skin can have: see `Figure.other`.
    struct Other {
        private let sources: [SCNGeometrySource]

        /// - Returns: `nil` if it has no other.
        init?(_ figure: Figure) {
            guard !figure.other.isEmpty else { return nil }
            var off = [SIMD3<Float>](repeating: .zero, count: figure.points.count)
            for point in figure.other { off[point.point] = point.off }
            // Never without the normals: SceneKit makes some up then, and whoever blinks is black from head to foot.
            sources = [.points(off), .normals(figure.turns(after: off))]
        }

        /// What gives a skin that shape. The weight of it is how much of that it has, 0 to 1.
        func morpher(_ elements: [SCNGeometryElement]) -> SCNMorpher {
            let morpher = SCNMorpher()
            morpher.calculationMode = .additive
            morpher.targets = [SCNGeometry(sources: sources, elements: elements)]
            return morpher
        }
    }

    /// What a skin is made from. That is worked out once, however many there are who wear it.
    final class Pattern {
        private let figure: Figure, sources: [SCNGeometrySource], hold: Hold, other: Other?

        init(_ figure: Figure) {
            self.figure = figure
            sources = [.points(figure.points), .normals(figure.normals), .uvs(figure.uvs)]
            hold = Hold(figure.weights, by: figure.holds)
            other = Other(figure)
        }

        /// One of its skins, on those bones. Each of them has a shape of its own: see `SCNGeometry.toItself`.
        /// - Parameter room: all the space that it ever takes up, whatever it does.
        func skin(_ name: String, _ paint: SCNMaterial, on bones: [SCNNode], within room: (SCNVector3, SCNVector3)) -> SCNNode {
            let elements = figure.parts.filter { $0.material == name }.map {
                SCNGeometryElement(indices: Array(figure.indices[$0.first..<($0.first + $0.count)]), primitiveType: .triangles)
            }
            let geometry = SCNGeometry(sources: sources, elements: elements)
            geometry.materials = [paint]
            let skin = Skin.node(geometry, hold, bones: bones, unposed: figure.unposed)
            skin.morpher = other?.morpher(elements)
            skin.boundingBox = room
            return skin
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
