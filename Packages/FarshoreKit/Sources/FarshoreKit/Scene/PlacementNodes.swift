import Foundation
import SceneKit

/// The rendered placements — one child node per live `FarshorePlacement` —
/// kept in step with whatever the store currently calls live.
///
/// **No tests here**, for the same reason `ForageNodes` and `CampfireNode`
/// have none (task brief): this is a picture of a fact `PlacementRulesTests`
/// and `WorldStoreTests` already pin — where a fire sits, whether it is still
/// live — and asserting on the node tree would only pin the picture-drawing
/// code, not the placement behaviour behind it. Task 8 is where "is it
/// actually drawn" is tested, by driving a real coordinator through real
/// frames and reading `isPresent` back.
public final class PlacementNodes: SCNNode {
    private let terrain: Terrain

    /// Keyed by the placement's own id, so `reconcile` and `isPresent` can
    /// answer in a lookup rather than a walk of the child list.
    private var nodesByID: [UUID: SCNNode] = [:]

    public init(on terrain: Terrain) {
        self.terrain = terrain
        super.init()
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
    /// The coordinator hands it that set at construction and after every
    /// build and put-out (`IslandSceneView.Coordinator.refresh()`), not on
    /// every frame: a fetch per frame is a cost, and on the render thread a
    /// hazard, for a set that only that loop changes.
    public func reconcile(_ live: [(id: UUID, kind: PlacementKind, x: Double, z: Double)]) {
        let liveIDs = Set(live.map(\.id))
        for (id, node) in nodesByID where !liveIDs.contains(id) {
            node.removeFromParentNode()
            nodesByID.removeValue(forKey: id)
        }
        for placement in live where nodesByID[placement.id] == nil {
            guard let node = Self.makeNode(kind: placement.kind, x: placement.x, z: placement.z,
                                          on: terrain) else { continue }
            addChildNode(node)
            nodesByID[placement.id] = node
        }
    }

    /// Forwards to every placed fire, so a fire built anywhere on the island
    /// brightens after dark exactly like the one at spawn (task brief).
    public func setNight(_ isNight: Bool) {
        for child in childNodes {
            (child as? CampfireNode)?.setNight(isNight)
        }
    }

    /// Whether that placement currently has a node in the scene. `false` for
    /// an id nothing has ever placed and for one `reconcile` has since
    /// removed — and, because `.unknown` never gets a node in the first
    /// place, also the honest answer for a row a future build wrote that
    /// this one cannot draw. The one query this class offers, for the same
    /// reason `ForageNodes.isHidden` exists: so a test one layer up (Task 8)
    /// can check the picture rather than only the rule behind it.
    public func isPresent(id: UUID) -> Bool {
        nodesByID[id] != nil
    }

    /// `nil` for `.unknown`, so a placement kind this build has never heard
    /// of degrades to nothing rather than crashing or guessing at a picture
    /// for it — the only case this switch has to add over `ForageNodes`'s,
    /// since foraging has no equivalent of a row from a future build.
    ///
    /// Positioning is `CampfireNode`'s own job, not this function's: its
    /// `init(x:z:on:)` already calls `terrain.height(atX:z:)`, so there is
    /// nothing left here to place at `y = 0`.
    private static func makeNode(kind: PlacementKind, x: Double, z: Double,
                                 on terrain: Terrain) -> SCNNode? {
        switch kind {
        case .campfire: return CampfireNode(x: x, z: z, on: terrain)
        case .unknown: return nil
        }
    }
}
