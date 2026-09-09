import Foundation
import SwiftData
import CryptoKit

/// What a placement is. Stored as its `rawValue`, never as the enum itself —
/// see `FarshorePlacement.kind`.
public enum PlacementKind: String, Sendable, CaseIterable {
    case campfire
    /// A placement written by a build that knew something this one does not.
    /// It stays in the store and renders nothing.
    case unknown

    public init(storing raw: String) {
        self = PlacementKind(rawValue: raw) ?? .unknown
    }
}

/// The island you keep.
///
/// **Every attribute has a default and nothing is `@Attribute(.unique)`**, and
/// that is not style. `Persistence.makeContainer` mirrors on-disk stores to
/// CloudKit, which supports neither — a non-defaulted attribute produces a
/// store that refuses to load, and the app turns that into a `fatalError`.
/// Twenty attributes across five models learned this the hard way.
@Model
public final class FarshoreWorld {
    /// Plain `UUID()`, not `derivedID(islandAsset:)`, even though every real
    /// world is built through `init(islandAsset:)` and gets the derived id
    /// there. CloudKit's rule is only that a default *exists* — it does not
    /// have to be the "right" one — and a default that ran a SHA-1 on every
    /// bare `FarshoreWorld()` (as `@Model` synthesis and SwiftData's own
    /// decoding path can construct) would be a CryptoKit call this type does
    /// not otherwise need and one no other model in this app pays.
    public var id: UUID = UUID()
    public var islandAsset: String = ""
    /// User data. Never translated (springboard S6).
    public var name: String = ""
    public var createdAt: Date = Date.now

    public init(islandAsset: String, name: String = "", createdAt: Date = .now) {
        self.id = FarshoreWorld.derivedID(islandAsset: islandAsset)
        self.islandAsset = islandAsset
        self.name = name
        self.createdAt = createdAt
    }

    /// **Derived, not random**, because the same person has two devices.
    ///
    /// These rows mirror to their private CloudKit database, so "first launch"
    /// happens twice. Two `UUID()`s means two worlds, each holding half the
    /// placements, and picking either one loses the other half. A UUID built
    /// from the island's name means both launches write the same row and the
    /// merge is a no-op.
    ///
    /// The parent spec's §5.1 gives `IslandWorld` an own `UUID`; this is a
    /// deliberate deviation, and it expires when the world picker arrives —
    /// a world the player *chose* to create is genuinely new and takes a fresh
    /// `UUID`. Version 5, name-based, so it is stable across builds, platforms
    /// and Swift versions in a way `hashValue` explicitly is not.
    public static func derivedID(islandAsset: String) -> UUID {
        // A fixed namespace UUID, arbitrary but frozen forever: changing it
        // orphans every world anyone has ever played.
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000001")!
        return uuidV5(namespace: namespace, name: islandAsset)
    }
}

/// Something the player put down.
///
/// Same CloudKit rules as `FarshoreWorld`: defaults everywhere, no unique
/// constraints, and `worldID` is a plain field rather than a SwiftData
/// relationship — the parent spec §5.1 describes rows that *travel*, not an
/// object graph, and slice 6 will be moving rows.
@Model
public final class FarshorePlacement {
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// The raw string, so an unrecognised kind survives instead of failing to
    /// decode. Read it through `placementKind`.
    public var kind: String = ""
    public var x: Double = 0
    public var z: Double = 0
    /// Unused by a campfire, which is round. Present because every later
    /// placement needs it and adding a field to a mirrored schema is a
    /// migration.
    public var yaw: Double = 0
    /// Also decides which fire is home — see `PlacementRules.homeFire`.
    public var createdAt: Date = Date.now
    public var updatedAt: Date = Date.now
    /// **Sticky tombstone** (P21): a thing you deliberately tore down must not
    /// come back. Rebuilding writes a *new* row with a new id, so stickiness
    /// costs nothing.
    public var deletedAt: Date?
    /// The LWW tiebreak, in slice 6. Nil until then, and present now because
    /// the schema is additive-only.
    public var authorID: String?

    public init(worldID: UUID, kind: PlacementKind, x: Double, z: Double,
                yaw: Double = 0, createdAt: Date = .now) {
        self.id = UUID()
        self.worldID = worldID
        self.kind = kind.rawValue
        self.x = x
        self.z = z
        self.yaw = yaw
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var placementKind: PlacementKind { PlacementKind(storing: kind) }
}

/// What this package persists — **all of it**.
///
/// Referenced by the app's `SchemaV8` and by a standalone container, so the
/// two can never disagree about which models exist. Also what the F3 tripwire
/// test asserts against.
public enum FarshoreStore {
    public static let models: [any PersistentModel.Type] = [
        FarshoreWorld.self, FarshorePlacement.self
    ]
}

/// RFC 4122 version 5: a UUID that is a pure function of a namespace and a
/// name. `hashValue` would not do — it is explicitly not stable across
/// launches, let alone across devices.
func uuidV5(namespace: UUID, name: String) -> UUID {
    var bytes = withUnsafeBytes(of: namespace.uuid) { Array($0) }
    bytes.append(contentsOf: Array(name.utf8))
    var digest = Array(Insecure.SHA1.hash(data: Data(bytes)).prefix(16))
    digest[6] = (digest[6] & 0x0F) | 0x50   // version 5
    digest[8] = (digest[8] & 0x3F) | 0x80   // RFC 4122 variant
    return UUID(uuid: (digest[0], digest[1], digest[2], digest[3],
                       digest[4], digest[5], digest[6], digest[7],
                       digest[8], digest[9], digest[10], digest[11],
                       digest[12], digest[13], digest[14], digest[15]))
}
