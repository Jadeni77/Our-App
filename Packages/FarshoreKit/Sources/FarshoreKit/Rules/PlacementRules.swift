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

/// A place a fire might go: a step ahead of you, where you can watch it being
/// laid, and not under your own feet.
public struct BuildSpot: Equatable, Sendable {
    /// Metres ahead of the player.
    public static let ahead: Double = 1.6
    /// Rise over run. Steeper than this and the logs would roll out of it.
    public static let steepest: Double = 0.42

    public let x: Double
    public let z: Double
    /// Of the ground there, in metres.
    public let height: Double
    /// Whether there is room for it: no trunk or stone in the way, nothing to eat
    /// or drink under it, and level enough to lay a fire on.
    public let isOpen: Bool

    public init(x: Double, z: Double, height: Double, isOpen: Bool = true) {
        self.x = x
        self.z = z
        self.height = height
        self.isOpen = isOpen
    }
}

/// What the one button is offering right now.
public enum ContextualAction: Hashable, Sendable {
    case take(ForagePoint)
    case buildFire
    case putOut(UUID)

    /// **What you take is a tap; what you change is a hold.** Drinking twice costs
    /// nothing. A fire is one of three there will ever be, and putting one out is
    /// the only thing on this island that takes something away — so both ask you
    /// to mean it.
    var isHeld: Bool { if case .take = self { return false } else { return true } }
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

    /// Whether a fire may be built there: below the cap, on open dry ground,
    /// and no closer than `minimumFireSpacing` to any existing fire.
    public static func canBuild(at spot: BuildSpot, seaLevel: Double, fires: [FirePosition]) -> Bool {
        guard spot.isOpen, fires.count < maxCampfires else { return false }
        guard !ProximityRules.isInSea(playerHeight: spot.height, seaLevel: seaLevel) else { return false }
        // Inclusive at exactly one radius: a fire may sit exactly ON another's
        // warmth boundary, never inside it.
        return fires.allSatisfy { hypot(spot.x - $0.x, spot.z - $0.z) >= minimumFireSpacing }
    }

    /// The fire the player is standing at, if putting it out is allowed.
    ///
    /// **Never the last one.** Death wakes you at a fire, so a player with
    /// none has nowhere to wake — and on an island with no meters they would
    /// have no way to find out why.
    public static func fireToPutOut(atX x: Double, z: Double,
                                    fires: [FirePosition]) -> UUID? {
        guard fires.count > 1 else { return nil }
        return ProximityRules.nearestInReach(from: (x: x, z: z), among: fires) {
            (x: $0.x, z: $0.z)
        }?.id
    }

    /// Where death returns you: the oldest surviving fire.
    ///
    /// `fires.first` is correct only because `WorldStore.livePlacements`
    /// guarantees oldest-first ordering, which its tests hold it to. Reorder
    /// that store without preserving this and death silently starts returning
    /// the player somewhere else.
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
    public static func action(offer: ForagePoint?, playerX: Double, playerZ: Double, spot: BuildSpot,
                              seaLevel: Double, fires: [FirePosition]) -> ContextualAction? {
        if let offer { return .take(offer) }
        if let id = fireToPutOut(atX: playerX, z: playerZ, fires: fires) { return .putOut(id) }
        if canBuild(at: spot, seaLevel: seaLevel, fires: fires) { return .buildFire }
        return nil
    }
}
