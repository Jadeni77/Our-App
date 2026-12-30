import Foundation
import SceneKit

/// The whole island, as one node per chunk.
///
/// One node each rather than one merged mesh, because **rebuilding only what
/// changed is the performance claim this design rests on** — and you cannot
/// rebuild part of a merged mesh. `ChunkGrid.chunksTouched(byEditing:in:)`
/// decides the set; this only obeys it.
public final class TerrainNode: SCNNode, Grounded {
    var terrain: Terrain
    private let material: SCNMaterial
    private var chunkNodes: [ChunkIndex: SCNNode] = [:]

    public init(terrain: Terrain, material: SCNMaterial) {
        self.terrain = terrain
        self.material = material
        super.init()
        for x in 0..<terrain.chunkCountX {
            for z in 0..<terrain.chunkCountZ {
                let node = SCNNode()
                // The hills shade themselves by facing away from the sun. Drawing
                // them all again to cast a shadow within ninety metres does not
                // earn what it costs.
                node.castsShadow = false
                chunkNodes[ChunkIndex(x: x, z: z)] = node
                addChildNode(node)
            }
        }
        rebuild(chunks: Set(chunkNodes.keys))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func hasChanged(at cells: Set<CellIndex>) {
        rebuild(chunks: cells.reduce(into: []) { $0.formUnion(ChunkGrid.chunksTouched(byEditing: $1, in: terrain)) })
    }

    /// Replaces geometry for exactly these chunks.
    public func rebuild(chunks: Set<ChunkIndex>) {
        let wanted = Array(chunks.filter { chunkNodes[$0] != nil })
        var built = [[Level]](repeating: [], count: wanted.count)
        built.withUnsafeMutableBufferPointer { slots in
            // Each writes its own slot and nothing else.
            nonisolated(unsafe) let slots = slots
            DispatchQueue.concurrentPerform(iterations: wanted.count) { slots[$0] = self.levels(of: wanted[$0]) }
        }
        for (index, levels) in zip(wanted, built) {
            chunkNodes[index]?.simdPosition = TerrainMeshBuilder.middle(of: index, in: terrain)
            chunkNodes[index]?.geometry = shape(of: levels)
        }
    }

    /// How many metres ahead of the camera the middle of a chunk is when it is
    /// drawn from every second vertex, and from every fourth — at the earliest.
    /// The near side of it is some twenty-five metres closer than that. Where it
    /// would shave something off (a cliff, a rock standing in the sea) it waits
    /// until the loss is too small to see: `patience` metres for every metre lost.
    static let coarser: [(everyNth: Int, from: Double)] = [(2, 80), (4, 165)]
    private static let patience = 300.0

    /// What a chunk is drawn from, and from how many metres away on.
    private typealias Level = (mesh: TerrainMeshBuilder.Mesh, from: Double)

    /// So many metres down in the sea nobody sees what the ground is like. It takes long to draw, and there would be nothing to show for it. Where it is
    /// left out, one plain floor lies under all of the sea: see `Atmosphere`.
    static let unseen = 7.0

    /// Whether all of it lies deeper than that.
    static func isUnseen(_ index: ChunkIndex, in terrain: Terrain) -> Bool {
        let n = ChunkGrid.cellsPerChunk, across = 0...n
        let highest = across.flatMap { z in across.map { x in terrain.field.sample(x: index.x * n + x, z: index.z * n + z) } }.max() ?? 0
        return Double(highest) / Double(UInt16.max) * terrain.definition.heightScale <= terrain.definition.seaLevel - unseen
    }

    /// The finest first. None for seabed that nobody sees.
    private func levels(of index: ChunkIndex) -> [Level] {
        guard !Self.isUnseen(index, in: terrain) else { return [] }
        var finest = TerrainMeshBuilder.mesh(for: index, in: terrain, everyNth: 1, skirt: 0.6)
        Crumbs.strew(over: index, on: terrain, onto: &finest)
        return [(finest, 0)] + Self.coarser.map { level in
            let lost = TerrainMeshBuilder.lost(from: index, in: terrain, everyNth: level.everyNth)
            return (TerrainMeshBuilder.mesh(for: index, in: terrain, everyNth: level.everyNth, skirt: 1.2 * Float(level.everyNth)),
                    max(level.from, lost * Self.patience))
        }
    }

    private func shape(of levels: [Level]) -> SCNGeometry? {
        let shapes = levels.map { $0.mesh.geometry() }
        for shape in shapes { shape.materials = [material] }
        shapes.first?.levelsOfDetail = zip(shapes, levels).dropFirst().map { SCNLevelOfDetail(geometry: $0, worldSpaceDistance: $1.from) }
        return shapes.first
    }
}
