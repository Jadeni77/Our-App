import Foundation
import SceneKit
import simd

/// What somebody left where they went down: the bundle, and the sack beside it.
final class Heap: SCNNode {
    /// `nil` in an engine that nobody looks at.
    private let kit: PackKit?
    let loads: [Supply: SCNNode]
    private(set) var lying: Dropped?
    var outdoors: [SCNMaterial] { kit?.outdoors ?? [] }

    /// Which way the bundle points, and how far to the side of it the sack lies, in metres. It
    /// is only that they do not lie as if somebody had put them there.
    private static let turned = 0.9, beside = 0.30

    init(_ kit: PackKit?) {
        self.kit = kit
        loads = Dictionary(uniqueKeysWithValues: Supply.allCases.map { ($0, SCNNode(geometry: kit?.geometry($0, 1))) })
        super.init()
        isHidden = true
        for load in loads.values { addChildNode(load) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter isInHand: whether somebody has just gone down for it. Then it goes when their
    ///   hands get there, as everything does that is picked up.
    func show(_ dropped: Dropped?, isInHand: Bool = false, on terrain: Terrain) {
        guard dropped != lying else { return }
        lying = dropped
        removeAllActions()
        guard let dropped else {
            if isInHand { runAction(.sequence([.wait(duration: 0.7), .hide()])) } else { isHidden = true }
            return
        }
        isHidden = false
        let way = SIMD2(sin(Self.turned), cos(Self.turned))
        for (supply, load) in loads {
            let many = min(dropped.stock[supply], PackRules.most)
            load.isHidden = many == 0
            load.geometry = kit?.geometry(supply, many) ?? load.geometry
            // The neck of the sack points another way, and is as far up as the middle of the bundle.
            let aside = supply == .wood ? .zero : SIMD2(-way.y, way.x) * Self.beside + way * 0.12
            load.simdTransform = Self.laid(at: SIMD2(dropped.x, dropped.z) + aside, pointing: supply == .wood ? way : simd_normalize(way + SIMD2(-way.y, way.x) * 0.5), on: terrain)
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
