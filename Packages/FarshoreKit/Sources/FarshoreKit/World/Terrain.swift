import Foundation

/// A cell of the heightmap grid — the unit an edit is addressed to. A
/// `TerrainEdit` derives its id from `(worldID, x, z)`, so this is the type
/// that later makes two people digging one hole write one row.
public struct CellIndex: Hashable, Sendable {
    public let x: Int
    public let z: Int
    public init(x: Int, z: Int) { self.x = x; self.z = z }
}

/// The island in metres.
public struct Terrain: Sendable {
    public let field: HeightField
    public let definition: IslandDefinition
    /// What somebody has done to it since.
    public var earth = Earthwork()

    public init(field: HeightField, definition: IslandDefinition) {
        self.field = field
        self.definition = definition
    }

    /// The island as it was made. Whatever is worked out from it and has to stay where it is — what grows and lives where, and what it is
    /// called — goes by this one.
    public var untouched: Terrain { Terrain(field: field, definition: definition) }

    /// How far the island reaches, in metres, from the origin corner.
    ///
    /// **`width - 1`, not `width`, and it lives here so that only has to be
    /// got right once.** The heightmap is a grid of *vertices*, not of
    /// tiles: 512 samples describe 511 cells, so the last sample sits at
    /// `511 * cellSize`. Asking for anything beyond that samples off the
    /// end of the field.
    ///
    /// This is the "one decision, two literals" defect wearing its least
    /// visible costume — an *expression* rather than a number, which a grep
    /// for repeated literals slides straight past. Three places had already
    /// written it three different ways (the forage placer with the `- 1`,
    /// the engine's spawn point without it, a test's bound without it
    /// either), disagreeing by half a cell and agreeing with nothing. Slice
    /// 3's placements and slice 6's shared world would each have picked one
    /// of the three.
    public var extent: Double {
        Double(field.width - 1) * definition.cellSize
    }

    /// Where you wash ashore, and where the first campfire burns: the spot the
    /// island was authored around, or its middle when it names none.
    public var landing: (x: Double, z: Double) {
        definition.landing.map { (x: $0.x, z: $0.y) } ?? (x: extent / 2, z: extent / 2)
    }

    public var chunkCountX: Int {
        Int(ceil(Double(field.width - 1) / Double(ChunkGrid.cellsPerChunk)))
    }
    public var chunkCountZ: Int {
        Int(ceil(Double(field.depth - 1) / Double(ChunkGrid.cellsPerChunk)))
    }

    /// Ground height in metres, with whatever somebody has dug out of it or thrown up on it.
    public func height(atX x: Double, z: Double) -> Double { original(atX: x, z: z) + earth.change(atX: x, z: z) }

    /// How high it was before anybody touched it, in metres, **bilinearly interpolated**.
    ///
    /// Interpolation is not polish: samples are a metre apart, and reading the
    /// nearest one would have you climb the island in steps.
    public func original(atX x: Double, z: Double) -> Double {
        let gx = x / definition.cellSize
        let gz = z / definition.cellSize
        let x0 = Int(floor(gx)), z0 = Int(floor(gz))
        let fx = gx - Double(x0), fz = gz - Double(z0)

        let h00 = Double(field.sample(x: x0,     z: z0))
        let h10 = Double(field.sample(x: x0 + 1, z: z0))
        let h01 = Double(field.sample(x: x0,     z: z0 + 1))
        let h11 = Double(field.sample(x: x0 + 1, z: z0 + 1))

        let top = h00 + (h10 - h00) * fx
        let bottom = h01 + (h11 - h01) * fx
        let blended = top + (bottom - top) * fz

        return blended / Double(UInt16.max) * definition.heightScale
    }

    /// The highest thing there is at a spot, ground or water: what a camera has
    /// to stay above.
    public func surface(atX x: Double, z: Double) -> Double { max(height(atX: x, z: z), definition.seaLevel) }

    /// Metres up for every one along, the steepest way there is, as the ground lies that far
    /// to either side of a spot.
    public func steepness(atX x: Double, z: Double, within reach: Double) -> Double {
        let east = height(atX: x + reach, z: z) - height(atX: x - reach, z: z)
        let south = height(atX: x, z: z + reach) - height(atX: x, z: z - reach)
        return (east * east + south * south).squareRoot() / (2 * reach)
    }

    /// The same island with the ground made level at each of these spots, and
    /// eased back into the slope around it. Water lies flat, and a spring on a
    /// hillside would otherwise stand out of the hill on one side of itself.
    ///
    /// Done as the island is loaded and not drawn into the file, because where
    /// the springs are is worked out from the file.
    func levelled(at spots: [SIMD2<Double>], reach: Double = 1.9) -> Terrain {
        var samples = field.samples
        let edge = reach + 2.2
        for spot in spots {
            let level = original(atX: spot.x, z: spot.y) / definition.heightScale * Double(UInt16.max)
            let cell = cell(atX: spot.x, z: spot.y), around = Int(edge / definition.cellSize) + 1
            for z in max(cell.z - around, 0)...min(cell.z + around, field.depth - 1) {
                for x in max(cell.x - around, 0)...min(cell.x + around, field.width - 1) {
                    let away = hypot(Double(x) * definition.cellSize - spot.x, Double(z) * definition.cellSize - spot.y)
                    let t = min(max((edge - away) / (edge - reach), 0), 1)
                    let was = Double(samples[z * field.width + x])
                    samples[z * field.width + x] = UInt16(min(max(was + (level - was) * t * t * (3 - 2 * t), 0), Double(UInt16.max)))
                }
            }
        }
        var terrain = Terrain(field: HeightField(width: field.width, depth: field.depth, samples: samples), definition: definition)
        terrain.earth = earth
        return terrain
    }

    public func cell(atX x: Double, z: Double) -> CellIndex {
        CellIndex(x: Int(floor(x / definition.cellSize)),
                  z: Int(floor(z / definition.cellSize)))
    }

    public func worldPosition(of cell: CellIndex) -> (x: Double, z: Double) {
        (x: Double(cell.x) * definition.cellSize,
         z: Double(cell.z) * definition.cellSize)
    }
}
