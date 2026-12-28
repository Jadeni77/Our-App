import Foundation
import SceneKit
import simd

/// What somebody left where they went down: the bundle, and the sack beside it.
final class Heap: SCNNode {
    /// `nil` in an engine that nobody looks at.
    private let kit: PackKit?
    let loads: [Supply: SCNNode]
    /// On the other side of the sticks from the sack.
    let axe: SCNNode
    private(set) var lying: Dropped?
    var outdoors: [SCNMaterial] { kit?.outdoors ?? [] }

    /// How far from the middle of it their hands go to it, and where they are on it.
    static let edge = 0.2, reach = Errand.Reach(into: 0.12, above: 0.10, aside: 0.13)
    /// Which way the bundle points, and how far to the side of it the sack lies, in metres. It
    /// is only that they do not lie as if somebody had put them there.
    private static let turned = 0.9, beside = 0.30

    init(_ kit: PackKit?) {
        self.kit = kit
        loads = Dictionary(uniqueKeysWithValues: Supply.allCases.map { ($0, SCNNode(geometry: kit?.geometry($0, 1))) })
        axe = SCNNode(geometry: kit?.axes.last)
        super.init()
        for node in [self, axe] { node.isHidden = true }
        for node in loads.values + [axe] { addChildNode(node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter hasAxe: whether their axe lies there as well.
    func show(_ dropped: Dropped?, hasAxe: Bool = false, on terrain: Terrain) {
        guard dropped != lying || hasAxe == axe.isHidden else { return }
        lying = dropped
        isHidden = dropped == nil
        axe.isHidden = !hasAxe
        guard let dropped else { return }
        let way = SIMD2(sin(Self.turned), cos(Self.turned))
        for (supply, load) in loads {
            let many = min(dropped.stock[supply], PackRules.most)
            load.isHidden = many == 0
            load.geometry = kit?.geometry(supply, many) ?? load.geometry
            // The neck of the sack points another way, and is as far up as the middle of the bundle.
            let aside = supply == .wood ? .zero : SIMD2(-way.y, way.x) * Self.beside + way * 0.12
            load.simdTransform = Self.laid(at: SIMD2(dropped.x, dropped.z) + aside, pointing: supply == .wood ? way : simd_normalize(way + SIMD2(-way.y, way.x) * 0.5), on: terrain)
        }
        let aside = SIMD2(way.y, -way.x)
        axe.simdTransform = Self.laid(at: SIMD2(dropped.x, dropped.z) + aside * 0.2, pointing: simd_normalize(way + aside * 0.2), on: terrain) * Self.flat
    }

    /// An axe does not lie along the ground: it is on the end of its handle, and on whatever sticks out farthest where the stone is.
    private static let flat: simd_float4x4 = {
        let points = Axe.parts.flatMap(\.points), foot = points.filter { $0.y < 0.05 }.max { $0.z < $1.z } ?? .zero
        func steep(_ point: SIMD3<Float>) -> Float { atan2(point.z - foot.z, point.y - foot.y) }
        let head = points.filter { $0.y > Axe.long / 2 }.max { steep($0) < steep($1) } ?? .zero
        let turned = simd_quatf(angle: -steep(head), axis: SIMD3(1, 0, 0))
        return simd_float4x4(translation: SIMD3(0, -Axe.long / 2, -turned.act(head).z)) * simd_float4x4(turned)
    }()

    /// On its flat side, with the slope, or on the sea.
    private static func laid(at spot: SIMD2<Double>, pointing way: SIMD2<Double>, on terrain: Terrain) -> simd_float4x4 {
        let ground = terrain.height(atX: spot.x, z: spot.y), sea = terrain.definition.seaLevel
        let up = ground > sea ? terrain.up(atX: spot.x, z: spot.y) : SIMD3(0, 1, 0)
        let across = simd_normalize(simd_cross(up, SIMD3(Float(way.x), 0, Float(way.y)))), along = simd_cross(across, up)
        return simd_float4x4(SIMD4(simd_cross(along, -up), 0), SIMD4(along, 0), SIMD4(-up, 0), SIMD4(Float(spot.x), Float(max(ground, sea)) - 0.006, Float(spot.y), 1))
    }
}
