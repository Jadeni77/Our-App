import Foundation
import os
import SceneKit
import simd

/// `plants.mesh`: every plant and stone the island is dressed with.
///
/// Written by `Tools/farshore-assets/plants.py` as a table of contents and then
/// plain arrays, because SceneKit has no file format it can read on a phone
/// that carries what the shaders need: which sheet a triangle is painted from,
/// how shaded it is, and how far the wind may move it.
final class MeshPack {
    struct Entry: Decodable {
        let name: String
        let at: Int
        let vertices: Int
        let indices: Int
        let low: [Float]
        let high: [Float]
        /// Metres from the foot to the top, for trees.
        let tall: Float?
        /// The far picture: width, height, and where its centre stands.
        let far: [Float]?
    }

    struct Mesh {
        var points: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        /// x: shade 0…1 plus twice the sheet. y: how far it sways.
        var extras: [SIMD2<Float>] = []
        /// x and z of where it grows, if there are several plants in it and they want to know: see `Shaders.vineShape`.
        var roots: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        func geometry() -> SCNGeometry {
            SCNGeometry(sources: [.points(points), .normals(normals), .uvs(uvs), .uvs(extras)] + (roots.isEmpty ? [] : [.uvs(roots)]),
                        elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        }

        mutating func add(_ other: Mesh, _ move: simd_float4x4) {
            let base = UInt32(points.count)
            points += other.points.map { let p = move * SIMD4($0, 1); return SIMD3(p.x, p.y, p.z) }
            normals += other.normals.map { let n = move * SIMD4($0, 0); return simd_normalize(SIMD3(n.x, n.y, n.z)) }
            uvs += other.uvs
            extras += other.extras
            roots += other.roots.map { let r = move * SIMD4($0.x, 0, $0.y, 1); return SIMD2(r.x, r.z) }
            indices += other.indices.map { $0 + base }
        }
    }

    private let data: Data
    private let start: Int
    private(set) var entries: [String: Entry] = [:]

    init?(named name: String = "plants", in bundle: Bundle) {
        guard let url = bundle.url(forResource: name, withExtension: "mesh"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 8,
              data.prefix(4) == Data("FSM1".utf8) else { return nil }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard data.count >= 8 + length,
              let table = try? JSONDecoder().decode([Entry].self, from: data.subdata(in: 8..<(8 + length))) else { return nil }
        self.data = data
        start = 8 + length
        entries = Dictionary(table.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func mesh(_ name: String) -> Mesh? {
        guard let entry = entries[name] else { return nil }
        let low = SIMD3(entry.low[0], entry.low[1], entry.low[2])
        let span = simd_max(SIMD3(entry.high[0], entry.high[1], entry.high[2]) - low, SIMD3(repeating: 1e-5)) / 65535
        var mesh = Mesh()
        data.withUnsafeBytes { raw in
            mesh.points.reserveCapacity(entry.vertices)
            for i in 0..<entry.vertices {
                let at = start + entry.at + i * 16
                func u16(_ o: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: at + o, as: UInt16.self)) }
                func i16(_ o: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: at + o, as: Int16.self)) / 4096 }
                func i8(_ o: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: at + o, as: Int8.self)) / 127 }
                mesh.points.append(low + SIMD3(u16(0), u16(2), u16(4)) * span)
                mesh.normals.append(simd_normalize(SIMD3(i8(6), i8(7), i8(8))))
                mesh.uvs.append(SIMD2(i16(10), i16(12)))
                mesh.extras.append(SIMD2(min(Float(raw[at + 14]) / 255, 0.999) + 2 * Float(raw[at + 9]), Float(raw[at + 15]) / 255))
            }
            let at = start + entry.at + entry.vertices * 16
            mesh.indices = (0..<entry.indices).map { UInt32(raw.loadUnaligned(fromByteOffset: at + $0 * 2, as: UInt16.self)) }
        }
        return mesh
    }
}

extension SCNGeometry {
    /// The same shape, as something SceneKit will not lump in with others like
    /// it. **Whatever casts a shadow has to have one.** Things that share a shape
    /// are drawn in one go, and when the shadows are cast in more than one stage
    /// some of such a crowd is left out, a different some from one frame to the
    /// next. It costs a pointer: the vertices are still the same vertices.
    func toItself() -> SCNGeometry { copy() as? SCNGeometry ?? self }
}
