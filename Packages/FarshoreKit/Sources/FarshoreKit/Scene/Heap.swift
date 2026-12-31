import Foundation
import SceneKit
import simd

/// What somebody left where they went down: the bundle, and the sack beside it.
final class Heap: SCNNode, Grounded {
    /// `nil` in an engine that nobody looks at.
    private let kit: PackKit?
    let loads: [PackKit.Load: SCNNode]
    /// Their axe, their spear and their spade, if those are not on their back either. Nobody lays them on the ground: they are where somebody else says.
    let tools: [Tool: SCNNode]
    private(set) var lying: Dropped?
    var terrain: Terrain
    var outdoors: [SCNMaterial] { kit?.outdoors ?? [] }

    /// How far from the middle of it their hands go to it, and where they are on it.
    static let edge = 0.2, reach = Errand.Reach(into: 0.12, above: 0.10, aside: 0.13)
    /// Which way the bundle points, and how far to the side of it the sack lies, in metres. It
    /// is only that they do not lie as if somebody had put them there.
    private static let turned = 0.9, beside = 0.30

    init(_ kit: PackKit?, on terrain: Terrain) {
        (self.kit, self.terrain) = (kit, terrain)
        loads = Dictionary(uniqueKeysWithValues: PackKit.Load.allCases.map { ($0, SCNNode(geometry: kit?.geometry($0, 1))) })
        tools = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, SCNNode(geometry: kit?.tools[$0]?.last)) })
        super.init()
        for node in [self] + tools.values { node.isHidden = true }
        for node in [SCNNode](loads.values) + tools.values { addChildNode(node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter there: where their tools are, as far as they are there as well.
    func show(_ dropped: Dropped?, tools there: [Tool: simd_float4x4] = [:]) {
        for (tool, node) in tools {
            node.isHidden = there[tool] == nil
            if let lie = there[tool] { node.simdTransform = lie }
        }
        guard dropped != lying else { return }
        lying = dropped
        isHidden = dropped == nil
        guard let dropped else { return }
        for (what, load) in loads {
            let many = what.count(in: dropped.stock)
            load.isHidden = many == 0
            load.geometry = kit?.geometry(what, many) ?? load.geometry
        }
        lay()
    }

    func hasChanged(at cells: Set<CellIndex>) { lay() }

    private func lay() {
        guard let lying else { return }
        let way = SIMD2(sin(Self.turned), cos(Self.turned)), middle = SIMD2(lying.x, lying.z)
        for (what, load) in loads {
            // The neck of the sack points another way, and is as far up as the middle of the bundle.
            let aside = what == .bundle ? .zero : SIMD2(-way.y, way.x) * Self.beside + way * 0.12
            load.simdTransform = Self.laid(at: middle + aside, pointing: what == .bundle ? way : simd_normalize(way + SIMD2(-way.y, way.x) * 0.5), on: terrain)
        }
    }

    /// On its flat side, with the slope, or on the sea.
    private static func laid(at spot: SIMD2<Double>, pointing way: SIMD2<Double>, on terrain: Terrain) -> simd_float4x4 {
        let ground = terrain.height(atX: spot.x, z: spot.y), sea = terrain.definition.seaLevel
        let up = ground > sea ? terrain.up(atX: spot.x, z: spot.y) : SIMD3(0, 1, 0)
        let across = simd_normalize(simd_cross(up, SIMD3(Float(way.x), 0, Float(way.y)))), along = simd_cross(across, up)
        return simd_float4x4(SIMD4(simd_cross(along, -up), 0), SIMD4(along, 0), SIMD4(-up, 0), SIMD4(Float(spot.x), Float(max(ground, sea)) - 0.006, Float(spot.y), 1))
    }
}
