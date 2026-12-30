import Foundation
import SceneKit

/// One chunk of terrain as `SCNGeometry`.
public enum TerrainMeshBuilder {
    /// Where a chunk's node has to stand, in the world: in the middle of its own
    /// ground. Every point of it is measured from there.
    ///
    /// **Not in the corner of the island with all the others**, although every one
    /// of them would look right there. SceneKit picks how finely to draw a chunk by
    /// how far ahead of the camera its *node* is, and never asks where the shape
    /// that hangs on it is. From the corner that came out as the far side of the
    /// island for the ground under your feet, or right beside you for the mountain,
    /// depending on which way you looked.
    static func middle(of chunk: ChunkIndex, in terrain: Terrain) -> SIMD3<Float> {
        let size = Double(ChunkGrid.cellsPerChunk) * terrain.definition.cellSize
        let x = (Double(chunk.x) + 0.5) * size, z = (Double(chunk.z) + 0.5) * size
        // Of the island as it was: it does not move when somebody digs there.
        return SIMD3(Float(x), Float(terrain.original(atX: x, z: z)), Float(z))
    }

    /// Builds the chunk **inclusive of its far edge**: a 32-cell chunk is 33
    /// vertices across, and its last column is its neighbour's first. Its points
    /// are measured from the `middle` of it, which is where its node has to stand.
    ///
    /// Sharing the seam closes the island all but for the last digit. Two
    /// neighbours measured from two middles do not always round to the same dot,
    /// and a pinhole of sky shows between them. That is why even the finest
    /// version of the ground is drawn with a skirt (`TerrainNode`).
    ///
    /// The ground is painted by where it is in the world (`Shaders.ground`),
    /// which is why it never shows a seam. What the texture coordinates say is
    /// where somebody has been at it: see `Mesh.bare`.
    public static func geometry(for chunk: ChunkIndex, in terrain: Terrain) -> SCNGeometry {
        mesh(for: chunk, in: terrain, everyNth: 1, skirt: 0).geometry()
    }

    /// What a chunk is drawn from. Only numbers, so that many threads can work them out at once:
    /// what SceneKit is told has to be finished on the thread that told it (`SCNTransaction.workedOff`).
    struct Mesh: Sendable {
        let name: String
        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = []
        /// Whether somebody has been at the ground there, 0 to 1, and how much of the sky there is to see over what is round it.
        var bare: [SIMD2<Float>] = []
        /// How level it was before that, which is the y of its normal, and how many metres higher it is now.
        var was: [SIMD2<Float>] = []

        mutating func add(_ point: SIMD3<Float>, _ normal: SIMD3<Float>, bare: SIMD2<Float> = SIMD2(0, 1), was: SIMD2<Float>) -> UInt32 {
            points.append(point)
            normals.append(normal)
            self.bare.append(bare)
            self.was.append(was)
            return UInt32(points.count - 1)
        }

        func geometry() -> SCNGeometry {
            // Two bytes are enough for each of them, unless somebody has turned over all of it.
            let element = points.count > Int(UInt16.max) ? SCNGeometryElement(indices: indices, primitiveType: .triangles)
                                                         : SCNGeometryElement(indices: indices.map { UInt16($0) }, primitiveType: .triangles)
            let geometry = SCNGeometry(sources: [.points(points), .normals(normals), .uvs(bare), .uvs(was)], elements: [element])
            geometry.name = name
            return geometry
        }
    }

    /// The same chunk from every `everyNth` vertex, with a skirt of `skirt`
    /// metres hanging from its rim. Two neighbours do not quite meet, and at
    /// different detail not nearly; the skirt is what you see through the gap in
    /// place of the sky.
    ///
    /// Where somebody has been at the ground it is drawn from every point that they could have been at, but only up close.
    static func mesh(for chunk: ChunkIndex, in terrain: Terrain, everyNth step: Int, skirt: Float) -> Mesh {
        let cells = ChunkGrid.cellsPerChunk / step
        let side = cells + 1
        let field = terrain.field, earth = terrain.earth, isUntouched = earth.plots.isEmpty
        let cellSize = Float(terrain.definition.cellSize)
        let tall = Float(terrain.definition.heightScale) / Float(UInt16.max)
        let originX = chunk.x * ChunkGrid.cellsPerChunk
        let originZ = chunk.z * ChunkGrid.cellsPerChunk
        let middle = middle(of: chunk, in: terrain)
        let dug = step == 1 ? DugGround(chunk, in: terrain) : nil, fine = Earthwork.fine

        func original(_ x: Int, _ z: Int) -> Float { Float(field.sample(x: x, z: z)) * tall }
        // From far off a hole is only what the few points there are have of it.
        func height(_ x: Int, _ z: Int) -> Float { original(x, z) + (step == 1 || isUntouched ? 0 : Float(earth[x * fine, z * fine] ?? 0)) }

        var mesh = Mesh(name: "chunk-\(chunk.x)-\(chunk.z)")
        mesh.points.reserveCapacity(side * side + (skirt > 0 ? side * 4 : 0))
        mesh.normals.reserveCapacity(mesh.points.capacity)
        // How it slopes, at every corner: so much up along x, and along z.
        var slopes: [SIMD2<Float>] = []
        for i in 0..<side {
            for j in 0..<side {
                let x = originX + j * step, z = originZ + i * step
                // Central differences over one cell. Cheaper and steadier than
                // averaging face normals, and it reads the same surface the
                // player actually walks on.
                let slope = SIMD2(height(x + 1, z) - height(x - 1, z), height(x, z + 1) - height(x, z - 1)) / (2 * cellSize)
                slopes.append(slope)
                let point = SIMD3(Float(x) * cellSize, height(x, z), Float(z) * cellSize) - middle
                if let dug, dug.isFine(j, i) || dug.isFine(j - 1, i) || dug.isFine(j, i - 1) || dug.isFine(j - 1, i - 1) {
                    let u = j * fine, v = i * fine, change = dug.change(u, v)
                    _ = mesh.add(point + SIMD3(0, change, 0), facing(slope + dug.tilt(u, v)), bare: SIMD2(dug.isTouched(u, v) ? 1 : 0, dug.sky(u, v, on: slope)), was: SIMD2(facing(slope).y, change))
                } else if !isUntouched, step > 1, let change = earth[x * fine, z * fine] {
                    _ = mesh.add(point, facing(slope), bare: SIMD2(1, 1), was: SIMD2(1, Float(change)))
                } else {
                    let faces = facing(slope)
                    _ = mesh.add(point, faces, was: SIMD2(faces.y, 0))
                }
            }
        }

        /// The points of a square that is drawn finely, row by row. Those on its edges it has in common with the ones beside it.
        var finer = [UInt32](repeating: 0, count: dug == nil ? 0 : DugGround.side * DugGround.side)
        func vertex(_ i: Int, _ j: Int) -> UInt32 {
            if i % fine == 0, j % fine == 0 { return UInt32(j / fine * side + i / fine) }
            guard let dug else { return 0 }
            let there = finer[j * DugGround.side + i]
            // The first ones are the corners, so that none of these is number nothing.
            guard there == 0 else { return there }
            let x = min(i / fine, cells - 1), z = min(j / fine, cells - 1), a = z * side + x
            let across = Float(i - x * fine) / Float(fine), along = Float(j - z * fine) / Float(fine)
            let near = simd_mix(slopes[a], slopes[a + 1], SIMD2(repeating: across)), far = simd_mix(slopes[a + side], slopes[a + side + 1], SIMD2(repeating: across))
            let slope = simd_mix(near, far, SIMD2(repeating: along))
            let point = SIMD3(Float(originX) + Float(i) / Float(fine), dug.height(i, j), Float(originZ) + Float(j) / Float(fine)) - middle
            let new = mesh.add(point, facing(slope + dug.tilt(i, j)), bare: SIMD2(dug.isTouched(i, j) ? 1 : 0, dug.sky(i, j, on: slope)), was: SIMD2(facing(slope).y, dug.change(i, j)))
            finer[j * DugGround.side + i] = new
            return new
        }

        func square(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
            // Split along the flatter diagonal, so a ridge is a ridge and
            // not a row of teeth.
            let isFlatter = abs(mesh.points[Int(a)].y - mesh.points[Int(d)].y) < abs(mesh.points[Int(b)].y - mesh.points[Int(c)].y)
            mesh.indices += isFlatter ? [a, c, d, a, d, b] : [a, c, b, b, c, d]
        }

        mesh.indices.reserveCapacity(cells * cells * 6 + (skirt > 0 ? cells * 24 : 0))
        for i in 0..<cells {
            for j in 0..<cells {
                let topLeft = UInt32(i * side + j), bottomLeft = topLeft + UInt32(side)
                guard let dug else { square(topLeft, topLeft + 1, bottomLeft, bottomLeft + 1); continue }
                if dug.isFine(j, i) {
                    for v in 0..<fine {
                        for u in 0..<fine {
                            let x = j * fine + u, z = i * fine + v
                            square(vertex(x, z), vertex(x + 1, z), vertex(x, z + 1), vertex(x + 1, z + 1))
                        }
                    }
                    continue
                }
                let isBeside = (up: dug.isFine(j, i - 1), left: dug.isFine(j - 1, i), down: dug.isFine(j, i + 1), right: dug.isFine(j + 1, i))
                guard isBeside.up || isBeside.left || isBeside.down || isBeside.right else { square(topLeft, topLeft + 1, bottomLeft, bottomLeft + 1); continue }
                // Beside a finer one it has all the points on that side that the other has, and goes from its middle to every one of them.
                let x = j * fine, z = i * fine
                var round: [UInt32] = []
                func goAlong(_ isFine: Bool, _ from: SIMD2<Int>, _ way: SIMD2<Int>) { for k in 0..<(isFine ? fine : 1) { round.append(vertex(from.x + way.x * k, from.y + way.y * k)) } }
                goAlong(isBeside.left, SIMD2(x, z), SIMD2(0, 1))
                goAlong(isBeside.down, SIMD2(x, z + fine), SIMD2(1, 0))
                goAlong(isBeside.right, SIMD2(x + fine, z + fine), SIMD2(0, -1))
                goAlong(isBeside.up, SIMD2(x + fine, z), SIMD2(-1, 0))
                let hub = vertex(x + fine / 2, z + fine / 2)
                for k in round.indices { mesh.indices += [hub, round[k], round[(k + 1) % round.count]] }
            }
        }

        if skirt > 0 {
            // Round the rim the same way each time, so every face looks out.
            let last = cells * fine
            func rim(_ from: SIMD2<Int>, _ way: SIMD2<Int>, _ isFine: (Int) -> Bool) -> [UInt32] {
                var rim: [UInt32] = []
                for k in 0..<cells {
                    for n in 0..<(isFine(k) ? fine : 1) { rim.append(vertex(from.x + way.x * (k * fine + n), from.y + way.y * (k * fine + n))) }
                }
                return rim + [vertex(from.x + way.x * last, from.y + way.y * last)]
            }
            let rims = [rim(SIMD2(last, 0), SIMD2(-1, 0)) { dug?.isFine(cells - 1 - $0, 0) == true }, rim(SIMD2(0, 0), SIMD2(0, 1)) { dug?.isFine(0, $0) == true },
                        rim(SIMD2(0, last), SIMD2(1, 0)) { dug?.isFine($0, cells - 1) == true }, rim(SIMD2(last, last), SIMD2(0, -1)) { dug?.isFine(cells - 1, cells - 1 - $0) == true }]
            for rim in rims {
                let base = UInt32(mesh.points.count)
                for i in rim.map(Int.init) { _ = mesh.add(mesh.points[i] - SIMD3(0, skirt, 0), mesh.normals[i], bare: mesh.bare[i], was: mesh.was[i]) }
                for k in 0..<rim.count - 1 {
                    let a = rim[k], b = rim[k + 1], c = base + UInt32(k), d = c + 1
                    mesh.indices += [a, c, b, b, c, d]
                }
            }
        }
        return mesh
    }

    /// Which way ground faces that goes up so much along x, and along z.
    private static func facing(_ slope: SIMD2<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(-slope.x, 1, -slope.y)) }

    /// The most the ground moves, in metres, when a chunk is drawn from every
    /// `everyNth` vertex instead of from all of them.
    static func lost(from chunk: ChunkIndex, in terrain: Terrain, everyNth step: Int) -> Double {
        let field = terrain.field, tall = terrain.definition.heightScale / Double(UInt16.max)
        let originX = chunk.x * ChunkGrid.cellsPerChunk, originZ = chunk.z * ChunkGrid.cellsPerChunk
        var worst = 0.0
        for z in 0...ChunkGrid.cellsPerChunk {
            for x in 0...ChunkGrid.cellsPerChunk {
                // The corners of the coarse square this vertex is inside.
                let x0 = min(x / step * step, ChunkGrid.cellsPerChunk - step), z0 = min(z / step * step, ChunkGrid.cellsPerChunk - step)
                let fx = Double(x - x0) / Double(step), fz = Double(z - z0) / Double(step)
                func height(_ dx: Int, _ dz: Int) -> Double { Double(field.sample(x: originX + x0 + dx, z: originZ + z0 + dz)) }
                let near = height(0, 0) + (height(step, 0) - height(0, 0)) * fx
                let far = height(0, step) + (height(step, step) - height(0, step)) * fx
                worst = max(worst, abs(near + (far - near) * fz - Double(field.sample(x: originX + x, z: originZ + z))))
            }
        }
        return max(worst * tall, lost(of: terrain.earth, from: chunk, in: terrain, everyNth: step))
    }

    /// The same for what somebody has done to it: a hole that is between two of the points is not there at all.
    private static func lost(of earth: Earthwork, from chunk: ChunkIndex, in terrain: Terrain, everyNth step: Int) -> Double {
        guard !earth.plots.isEmpty else { return 0 }
        let cells = ChunkGrid.cellsPerChunk, fine = Earthwork.fine, wide = step * fine
        let low = SIMD2(chunk.x, chunk.z) &* cells &* fine, high = low &+ cells * fine
        var worst = 0.0
        for z in 0...cells {
            for x in 0...cells {
                let cell = CellIndex(x: chunk.x * cells + x, z: chunk.z * cells + z)
                guard let plot = earth.plots[cell] else { continue }
                for n in 0..<16 where plot[n] != Earthwork.untouched {
                    let i = cell.x * fine + n % fine, j = cell.z * fine + n / fine
                    guard i <= high.x, j <= high.y else { continue }
                    let i0 = min((i - low.x) / wide * wide, cells * fine - wide) + low.x, j0 = min((j - low.y) / wide * wide, cells * fine - wide) + low.y
                    let across = Double(i - i0) / Double(wide), along = Double(j - j0) / Double(wide)
                    let near = (earth[i0, j0] ?? 0) * (1 - across) + (earth[i0 + wide, j0] ?? 0) * across
                    let far = (earth[i0, j0 + wide] ?? 0) * (1 - across) + (earth[i0 + wide, j0 + wide] ?? 0) * across
                    worst = max(worst, abs(near * (1 - along) + far * along - Double(plot[n]) / 1000))
                }
            }
        }
        return worst
    }
}
