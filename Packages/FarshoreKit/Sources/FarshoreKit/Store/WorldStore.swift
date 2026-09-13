import Foundation
import SwiftData

/// Everything this package does to its store.
///
/// **The one place that knows a live placement is one with `deletedAt == nil`.**
/// Tombstones exist so a torn-down thing stays torn down (P21), which only
/// works if every reader honours them — and a rule enforced at three call
/// sites is a rule that will be missed at the fourth.
public final class WorldStore {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// Finds this island's world, or creates it. Runs on every launch, so it
    /// must be idempotent — see the derived id on `FarshoreWorld`, which is
    /// what makes it idempotent across *devices* as well as across launches.
    public func world(islandAsset: String) throws -> FarshoreWorld {
        let id = FarshoreWorld.derivedID(islandAsset: islandAsset)
        var descriptor = FetchDescriptor<FarshoreWorld>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first { return existing }

        let world = FarshoreWorld(islandAsset: islandAsset)
        context.insert(world)
        try context.save()
        return world
    }

    /// Oldest first. `PlacementRules.homeFire` takes the first element, and
    /// "you wake at your camp" must not depend on whatever order the store
    /// happened to hand back.
    public func livePlacements(worldID: UUID) throws -> [FarshorePlacement] {
        let descriptor = FetchDescriptor<FarshorePlacement>(
            predicate: #Predicate { $0.worldID == worldID && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        return try context.fetch(descriptor)
    }

    @discardableResult
    public func place(kind: PlacementKind, x: Double, z: Double,
                      worldID: UUID, now: Date) throws -> FarshorePlacement {
        let placement = FarshorePlacement(worldID: worldID, kind: kind, x: x, z: z, createdAt: now)
        context.insert(placement)
        try context.save()
        return placement
    }

    /// Tombstones, never deletes.
    public func remove(_ placement: FarshorePlacement, now: Date) throws {
        placement.deletedAt = now
        placement.updatedAt = now
        try context.save()
    }
}
