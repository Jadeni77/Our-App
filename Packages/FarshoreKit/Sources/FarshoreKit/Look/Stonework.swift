import Foundation
import simd

/// A stick without its bark, as somebody makes one who has a stone to do it with.
enum Whittled {
    /// Up the stick, how thick it is there of what it is elsewhere, how far it is split, and how dark.
    typealias Ring = (y: Float, size: Float, split: Float, shade: Float)
    /// Which picture is wood without bark, how many metres of it that shows, and where it is good.
    private static let peeled = (sheet: Float(Timber.pale), across: Float(0.42), corner: SIMD2<Float>(0.62, 0.30))

    /// - Parameters:
    ///   - rings: from the one end to the other. The first and the last are next to nothing: they close it.
    ///   - bend: how far off a straight line it is, so far up.
    static func stick(_ rings: [Ring], thick: Float, sides: Int, bend: (Float) -> SIMD2<Float>) -> MeshPack.Mesh {
        let r = thick / 2
        var mesh = MeshPack.Mesh()
        for (i, ring) in rings.enumerated() {
            let line = bend(ring.y)
            for k in 0...sides {
                let angle = Float(k % sides) / Float(sides) * 2 * .pi, way = SIMD2(cos(angle), sin(angle))
                let round: Float = r * ring.size * (1 + 0.03 * sin(angle * 2 + ring.y * 9))
                let out = way * round * SIMD2(1, 1 + 0.65 * ring.split), up: Float = i < 2 ? -5 : i > rings.count - 3 ? 5 : 0
                mesh.points.append(SIMD3(line.x + out.x, ring.y, line.y + out.y))
                mesh.normals.append(SIMD3(way.x, up, way.y))
                // Round to the one side and back again, so that there is no seam.
                let far = abs(Float(k) / Float(sides) - 0.5) * 2 * .pi * r
                mesh.uvs.append(peeled.corner + SIMD2(far, ring.y) / peeled.across)
                mesh.extras.append(SIMD2(ring.shade + 2 * peeled.sheet, 0.35))
            }
        }
        for i in 0..<UInt32(rings.count - 1) {
            for k in 0..<UInt32(sides) {
                let a = i * UInt32(sides + 1) + k, c = a + UInt32(sides + 1)
                mesh.indices += [a, c, a + 1, a + 1, c, c + 1]
            }
        }
        for (first, way) in [(0, Float(-1)), (rings.count - 1, 1)] {
            let start = UInt32(first * (sides + 1))
            for k in 1..<UInt32(sides - 1) { mesh.indices += [start, start + k, start + k + 1] }
            for k in 0...sides { mesh.normals[Int(start) + k] = SIMD3(0, way, 0) }
        }
        let ends = mesh.normals
        mesh.smooth(columns: sides + 1, isClosed: true)
        for i in [0, 1, rings.count - 2, rings.count - 1].flatMap({ ring in (0...sides).map { ring * (sides + 1) + $0 } }) { mesh.normals[i] = simd_normalize(ends[i]) }
        mesh.faceOut()
        return mesh
    }
}

/// What is left of a block of stone after so many blows. Each of them took off everything beyond a plane, and left a face there.
enum Chipped {
    /// Which way the face looks, and how far out it is that way.
    typealias Blow = (way: SIMD3<Double>, at: Double)
    /// Where in the picture of the stones there is a dark one without moss, and how many metres of it
    /// that shows.
    private static let dark = (sheet: Float(0), middle: SIMD2<Float>(0.732, 0.196), across: SIMD2<Float>(1.75, 1.2))

    /// Through that place, and that way out.
    static func blow(_ way: SIMD3<Double>, through at: SIMD3<Double>) -> Blow {
        let way = simd_normalize(way)
        return (way, simd_dot(way, at))
    }

    /// - Parameters:
    ///   - up: how far along y the middle of it is moved.
    ///   - shade: how light and how dark its faces are.
    static func stone(_ blows: [Blow], up: Float, shade: ClosedRange<Double>, _ random: inout SeededRandom) -> MeshPack.Mesh {
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextDouble() }
        var mesh = MeshPack.Mesh()
        for (i, blow) in blows.enumerated() {
            let u = simd_normalize(simd_cross(blow.way, abs(blow.way.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))), v = simd_cross(blow.way, u), middle = blow.way * blow.at
            var face: [SIMD3<Double>] = [middle - u - v, middle + u - v, middle + u + v, middle - u + v]
            for (j, other) in blows.enumerated() where j != i { face = cut(face, other.way, other.at) }
            guard face.count > 2 else { continue }
            let start = UInt32(mesh.points.count), dim = Float(between(shade.lowerBound, shade.upperBound))
            let moved = SIMD2(Float(between(-0.012, 0.012)), Float(between(-0.02, 0.02)))
            for corner in face {
                let at = SIMD3<Float>(corner)
                mesh.points.append(at + SIMD3(0, up, 0))
                mesh.normals.append(SIMD3<Float>(blow.way))
                // Seen from the side. Nearly all of its faces look that way.
                mesh.uvs.append(dark.middle + moved + SIMD2(at.x - 0.028 + at.z * 0.5, at.y + at.z * 0.5) / dark.across)
                mesh.extras.append(SIMD2(dim + 2 * dark.sheet, 0.4))
            }
            for k in 1..<UInt32(face.count - 1) { mesh.indices += [start, start + k, start + k + 1] }
        }
        mesh.faceOut()
        return mesh
    }

    /// What of a face is on this side of a plane.
    private static func cut(_ face: [SIMD3<Double>], _ way: SIMD3<Double>, _ at: Double) -> [SIMD3<Double>] {
        var kept: [SIMD3<Double>] = []
        for (i, a) in face.enumerated() {
            let b = face[(i + 1) % face.count], from = simd_dot(a, way) - at, to = simd_dot(b, way) - at
            if from <= 0 { kept.append(a) }
            if (from < 0 && to > 0) || (from > 0 && to < 0) { kept.append(a + (b - a) * (from / (from - to))) }
        }
        return kept
    }
}
