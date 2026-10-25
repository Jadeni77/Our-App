import Foundation

/// A fire in the world, reduced to what the rules need to know about it.
/// Deliberately not `FarshorePlacement`: `Rules/` does not import SwiftData,
/// and a pure function that took a `@Model` could not be called without a
/// store.
public struct FirePosition: Equatable, Sendable {
    public let id: UUID
    public let x: Double
    public let z: Double

    public init(id: UUID, x: Double, z: Double) {
        self.id = id
        self.x = x
        self.z = z
    }
}

/// What the one button is offering right now.
public enum ContextualAction: Equatable, Sendable {
    case take(ForagePoint)
    case buildFire
    case putOut(UUID)
}

/// Where a fire may go, and which verb the player is offered.
public enum PlacementRules {
    /// **Three.** Not a technical limit — a design statement. Unlimited fires
    /// would undo slice 2's whole tension, because "get back to the fire
    /// before dark" means nothing once the island is carpeted in them. Three
    /// makes a camp network something you place deliberately.
    ///
    /// When slice 3b gives placements a material cost, this may stay or go;
    /// either way the build in between was never broken.
    public static let maxCampfires = 3

    /// Fires must sit at least one warmth radius apart, so no fire is ever
    /// placed inside another's warm area. (Their discs still overlap at this
    /// distance, by 39% of each disc, and only touch at two radii; the rule
    /// is "not inside", not "not overlapping".)
    ///
    /// **Referenced, never restated.** `ProximityRules.fireWarmthRadius` is
    /// already the boundary between "this fire keeps you alive" and "it does
    /// not", and spacing measured by the same number is what makes the rule
    /// mean something rather than being an arbitrary distance. A literal here
    /// would be the seventh duplicated-decision defect on this project.
    ///
    /// **Deliberately the complementary boundary to `isNearAnyFire`.** Warmth
    /// is exclusive (`<` — at exactly one radius from a fire, it does NOT warm
    /// you; slice 2 settled that and `isNearAnyFire` keeps it); this spacing
    /// check is inclusive (`>=` — at exactly one radius you MAY build).
    /// Together they let a fire be built exactly on another's warmth boundary
    /// but never inside it. Do not change either to match the other.
    public static var minimumFireSpacing: Double { ProximityRules.fireWarmthRadius }

    /// Whether a fire may be built at `(x, z)`: below the cap, on dry ground,
    /// and no closer than `minimumFireSpacing` to any existing fire.
    public static func canBuild(atX x: Double, z: Double,
                                playerHeight: Double, seaLevel: Double,
                                fires: [FirePosition]) -> Bool {
        guard fires.count < maxCampfires else { return false }
        guard !ProximityRules.isInSea(playerHeight: playerHeight, seaLevel: seaLevel) else {
            return false
        }
        // Inclusive at exactly one radius: a fire may sit exactly ON another's
        // warmth boundary, never inside it.
        return fires.allSatisfy { hypot(x - $0.x, z - $0.z) >= minimumFireSpacing }
    }

    /// The fire the player is standing at, if putting it out is allowed.
    ///
    /// **Never the last one.** Death wakes you at a fire, so a player with
    /// none has nowhere to wake — and on an island with no meters they would
    /// have no way to find out why.
    public static func fireToPutOut(atX x: Double, z: Double,
                                    fires: [FirePosition]) -> UUID? {
        guard fires.count > 1 else { return nil }
        return fires
            .map { ($0, hypot(x - $0.x, z - $0.z)) }
            .filter { $0.1 <= ProximityRules.reachDistance }
            .min { $0.1 < $1.1 }?
            .0.id
    }

    /// Where death returns you: the oldest surviving fire.
    ///
    /// `fires.first` is correct only because `WorldStore.livePlacements`
    /// guarantees oldest-first ordering — a guarantee Task 3 verified by
    /// removing the sort and watching tests fail. Reorder that store without
    /// preserving this and death silently starts returning the player
    /// somewhere else.
    public static func homeFire(among fires: [FirePosition]) -> FirePosition? {
        fires.first
    }

    /// The single verb the button shows.
    ///
    /// **Forage wins — over every other verb, not only over building.**
    /// Standing at a bush means the player meant to eat, and neither putting
    /// out a fire nor building one gets to take that most obvious intent away
    /// from them. Checked in precedence order: `offer`, then `fireToPutOut`,
    /// then `canBuild`.
    public static func action(offer: ForagePoint?,
                              playerX: Double, playerZ: Double,
                              playerHeight: Double, seaLevel: Double,
                              fires: [FirePosition]) -> ContextualAction? {
        if let offer { return .take(offer) }
        if let id = fireToPutOut(atX: playerX, z: playerZ, fires: fires) { return .putOut(id) }
        if canBuild(atX: playerX, z: playerZ, playerHeight: playerHeight,
                    seaLevel: seaLevel, fires: fires) { return .buildFire }
        return nil
    }
}
