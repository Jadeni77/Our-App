import Foundation
import SceneKit
import simd

/// The rendered placements — one child node per live `FarshorePlacement` —
/// kept in step with whatever the store currently calls live.
///
/// This is a picture of a fact `PlacementRulesTests` and `WorldStoreTests`
/// already pin: where a fire sits, and whether it is still live. Whether it is
/// actually drawn is `IslandEngineTests`' question, asked by driving a real
/// engine through real frames and reading `isPresent` back, and what it looks
/// like is `IslandRenderTests`'.
public final class PlacementNodes: SCNNode, Grounded {
    var terrain: Terrain
    /// What fires are made of. `nil` is a fire you can feel and not see much
    /// of, which is still better than no island.
    private let kit: FireKit?

    /// Keyed by the placement's own id, so `reconcile` and `isPresent` can
    /// answer in a lookup rather than a walk of the child list.
    private var nodesByID: [UUID: SCNNode] = [:]
    /// Those that have been taken apart, as long as there is anything to be seen of them: a
    /// stone or two for a moment, and for longer than that their smoke.
    private var going: [CampfireNode] = []

    /// Whether it has been told once what there is. All of that was alight before
    /// there was anybody to see it; whatever comes after that is only being laid.
    private var isTold = false
    /// One corner of a log, to be drawn before there is any.
    private let sample = SCNNode()

    init(on terrain: Terrain, kit: FireKit? = nil) {
        self.terrain = terrain
        self.kit = kit
        super.init()
        guard let kit else { return }
        let ups = [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: 3), spots = [SIMD2<Float>](repeating: .zero, count: 3)
        sample.geometry = SCNGeometry(sources: [.points([.zero, SIMD3(0, 0, 1), SIMD3(1, 0, 0)]), .normals(ups), .uvs(spots), .uvs(spots), .uvs(spots)],
                                      elements: [SCNGeometryElement(indices: [UInt32(0), 1, 2], primitiveType: .triangles)])
        sample.geometry?.materials = [kit.log]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Brings the scene into line with the store's current live set: adds a
    /// node for any id not yet seen, removes one whose id is no longer in
    /// `live`, and leaves every other node exactly as it was.
    ///
    /// **Reconciled from the whole live set each time it may have changed,
    /// rather than from an add/remove event** — the same shape as
    /// `ForageNodes.reconcile`, and for the same reason. Whether a placement
    /// is live is derived from `WorldStore` (a fire is gone once `remove`
    /// tombstones it, P21), not announced by it — `WorldStore` has no
    /// publisher, only a fetch that this file has no way to be told to
    /// repeat. `ForageNodes`'s doc comment records what happens when a scene
    /// instead waits for a callback that was never wired: a picked bush
    /// stayed on screen for its full regrowth window because nothing ever
    /// called `setAvailable`. Diffing the id set is what makes that same
    /// failure structurally impossible for a fire that was just built or put
    /// out: there is no event to forget to send, only a set to be handed.
    ///
    /// The engine hands it that set on every frame, but reads the store only after
    /// something has been built or put out (`IslandEngine.refresh()`): a fetch per
    /// frame is a cost, and on the render thread a hazard. In between it is what
    /// the player's hands are at that changes it (`IslandEngine.seen`).
    public func reconcile(_ live: [(id: UUID, kind: PlacementKind, x: Double, z: Double)]) {
        let liveIDs = Set(live.map(\.id))
        for (id, node) in nodesByID where !liveIDs.contains(id) {
            nodesByID.removeValue(forKey: id)
            guard let fire = node as? CampfireNode else { node.removeFromParentNode(); continue }
            fire.clear()
            going.append(fire)
        }
        for placement in live where nodesByID[placement.id] == nil {
            guard let node = makeNode(kind: placement.kind, x: placement.x, z: placement.z) else { continue }
            addChildNode(node)
            nodesByID[placement.id] = node
        }
        isTold = true
    }

    /// What somebody is at who lays a fire, or takes one apart.
    struct Work {
        let fire: UUID
        /// How much of it there is, 0 to 1, as `Laying` has it.
        let share: Double
        /// Where they are.
        let from: SIMD2<Double>
        /// Where their palms are in this picture, the right one first. Everything goes through one.
        var palms: [SIMD3<Float>] = []
    }

    /// One frame, for every fire there is: one built anywhere on the island
    /// brightens after dark exactly like the one at spawn.
    ///
    /// - Parameters:
    ///   - hearths: how much is left in each. One that it is told nothing about burns as well as
    ///     any.
    ///   - work: the one that somebody is at. Of all others there is everything.
    ///   - spent: for how long they have been burning since the last one, if that is more than `dt`.
    func burn(_ hearths: [Hearth] = [], work: Work? = nil, seconds: Double, dt: Double, spent: Double? = nil, eye: SIMD3<Float>, sky: SkyState) {
        kit?.apply(seconds: seconds, eye: eye, sky: sky)
        for (id, node) in nodesByID {
            let left = hearths.first { $0.fire.id == id }?.left ?? FireRules.full
            (node as? CampfireNode)?.burn(left: left, work: work?.fire == id ? work : nil, seconds: seconds, dt: dt, spent: spent, sky: sky)
        }
        for fire in going {
            fire.burn(left: 0, seconds: seconds, dt: dt, spent: spent, sky: sky)
            if fire.isGone { fire.removeFromParentNode() }
        }
        going.removeAll(where: \.isGone)
    }

    /// Where a log comes to lie that somebody throws onto that fire, with its thinner end that way: see `CampfireNode`.
    func lie(of log: Logs.Log, on fire: UUID, along way: SIMD3<Float>) -> simd_float4x4? { (nodesByID[fire] as? CampfireNode)?.lie(of: log, along: way) }

    /// It is there, and burns.
    func burn(_ log: Logs.Log, on fire: UUID) { (nodesByID[fire] as? CampfireNode)?.burn(log) }

    /// What there may be on a fire one day, there in the picture before anybody looks. Until `settle`. It is beside
    /// the fires and not among them: every child of this one is a fire.
    func rehearse(at place: SIMD3<Float>) {
        sample.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.1, 0.1, 0.1, 1))
        if sample.parent == nil { parent?.addChildNode(sample) }
    }

    /// Another day: see `CampfireNode.settle`. The air is clear by then.
    func settle() {
        sample.removeFromParentNode()
        for fire in going { fire.removeFromParentNode() }
        going = []
        for child in childNodes { (child as? CampfireNode)?.settle() }
    }

    /// The light each of them throws, in no order: see `Firelight`. One that is out throws
    /// none, and is not among them.
    var lights: [SIMD4<Float>] { childNodes.compactMap { ($0 as? CampfireNode)?.blaze }.filter { $0.w > 0 } }

    /// Where there is no grass for them: see `CampfireNode.bare`.
    var bare: [SIMD3<Float>] { childNodes.compactMap { ($0 as? CampfireNode)?.bare }.filter { $0.z > FireKit.bare(0) } }

    /// Whether that placement currently has a node in the scene. `false` for
    /// an id nothing has ever placed and for one `reconcile` has since
    /// removed — and, because `.unknown` never gets a node in the first
    /// place, also the honest answer for a row a future build wrote that
    /// this one cannot draw. The one query this class offers, for the same
    /// reason `ForageNodes.isHidden` exists: so a test one layer up
    /// can check the picture rather than only the rule behind it.
    public func isPresent(id: UUID) -> Bool {
        nodesByID[id] != nil
    }

    /// `nil` for `.unknown`, so a placement kind this build has never heard
    /// of degrades to nothing rather than crashing or guessing at a picture
    /// for it — the only case this switch has to add over `ForageNodes`'s,
    /// since foraging has no equivalent of a row from a future build.
    /// What is left of a tree is drawn by `TimberNodes`, a rack by `Racks` and a trap by `Traps`.
    ///
    /// Positioning is `CampfireNode`'s own job, not this function's: its
    /// `init(x:z:on:)` already calls `terrain.height(atX:z:)`, so there is
    /// nothing left here to place at `y = 0`.
    private func makeNode(kind: PlacementKind, x: Double, z: Double) -> SCNNode? {
        switch kind {
        case .campfire: return CampfireNode(x: x, z: z, on: terrain, kit: kit, isNew: isTold)
        case .felled, .log, .shelter, .built, .rack, .trap, .sprung, .bed, .unknown: return nil
        }
    }
}
