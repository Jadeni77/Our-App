import Foundation
import SwiftData
import CryptoKit

/// What a placement is. Stored as its `rawValue`, never as the enum itself —
/// see `FarshorePlacement.kind`.
public enum PlacementKind: String, Sendable, CaseIterable {
    case campfire
    /// A tree that was cut down, and one of its logs.
    case felled, log
    /// A shelter, and a log that is part of one. That is the same row as when it lay there.
    case shelter, built
    /// Where they keep what neither of them carries. What is in it is written down in `FarshoreTally`.
    case rack
    /// A trap for hares that is set, and one with a hare in it. That is the same row, and how it is since when is up to that: see `Trap`.
    case trap, sprung
    /// Where whoever has this phone sleeps. It is nobody else's business: see `WorldStore.sleep`.
    case bed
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
    /// Names the *placement*, not the row — and nothing may make it unique
    /// (CloudKit mirroring forbids `@Attribute(.unique)`), so two rows can
    /// carry one id: two devices each wrote the spawn fire before either had
    /// heard of the other's. Readers treat the id as the identity and the rows
    /// as copies of it — see `WorldStore.collapsingDuplicates`, and
    /// `WorldStore.remove`, which tombstones every copy.
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// The raw string, so an unrecognised kind survives instead of failing to
    /// decode. Read it through `placementKind`.
    public var kind: String = ""
    public var x: Double = 0
    public var z: Double = 0
    /// Which way it lies. Unused by a campfire, which is round.
    public var yaw: Double = 0
    /// Also decides which fire is home — see `PlacementRules.homeFire`.
    public var createdAt: Date = Date.now
    public var updatedAt: Date = Date.now
    /// **Sticky tombstone** (P21): a thing you deliberately tore down must not
    /// come back. Rebuilding writes a *new* row with a new id, so stickiness
    /// costs nothing. The first fire is lit again under the next id in its row:
    /// see `spawnFireID(worldID:after:)`.
    public var deletedAt: Date?
    /// Nil so far. Which of two versions counts is told by what they say: see
    /// `SharedRecord.counts`.
    public var authorID: String?

    /// `id` is fresh and random unless the caller passes one, and **a built
    /// fire never does**: `spawnFireID(worldID:)` is the one id that is passed,
    /// and says why the others must not be.
    public init(id: UUID = UUID(), worldID: UUID, kind: PlacementKind, x: Double, z: Double,
                yaw: Double = 0, createdAt: Date = .now) {
        self.id = id
        self.worldID = worldID
        self.kind = kind.rawValue
        self.x = x
        self.z = z
        self.yaw = yaw
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var placementKind: PlacementKind { PlacementKind(storing: kind) }

    /// The id of the spawn fire: the one fire that every device writes by itself.
    ///
    /// **Derived from the world, for the reason `FarshoreWorld.derivedID` is
    /// derived from the island.** The spawn fire is written by whichever
    /// device finds no fire burning, and these rows mirror to the player's own
    /// private CloudKit database, so a second device that launches before sync
    /// arrives finds the same empty world and writes its own. With random ids
    /// those are two fires that merge side by side, and they cannot be
    /// converged afterwards: a row keeps the id it was written with. With this
    /// id they are two copies of one fire. Deriving is only half of it — `id`
    /// cannot be unique under CloudKit, so the merge keeps both rows whatever
    /// they are called — and the other half is
    /// `WorldStore.collapsingDuplicates`, which reads the copies as one.
    ///
    /// **Put out it is down for good, like anything else, and the next one has the
    /// next id in the same row.** Two people can each put out one of the last two
    /// fires while they are out of touch, and somebody has to be able to wake up
    /// somewhere. Every phone counts how many of them were put out (`gone`), and so
    /// comes to the same id again.
    ///
    /// **Three ids, three rules, and the difference is the point:**
    /// - the *world's* id derives from the island. An island is one thing, so
    ///   every device that opens it must arrive at the same row;
    /// - the *spawn fire's* id derives from the world. Every device writes it,
    ///   so every device must arrive at the same fire;
    /// - a *built fire's* id derives from nothing. Building is something a
    ///   player chose to do, and two fires built by two hands are two fires.
    ///   Derived from the world, every fire would be the spawn fire; derived
    ///   from the spot, a fire built there on one device would swallow the one
    ///   built there on another, and a fire rebuilt where one was put out would
    ///   take the id of the tombstone it replaces — which P21 says is a new row
    ///   with a new id. `aBuiltFireDoesNotConvergeAcrossDevices` builds at one
    ///   spot on two devices and fails if the ids ever agree.
    ///
    /// Version 5 in a namespace of its own, so no world id can ever equal a
    /// spawn fire's. Frozen forever: changing the namespace strands every spawn
    /// fire anyone has written. The next derived thing takes `…000F`.
    public static func spawnFireID(worldID: UUID, after gone: Int = 0) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000002")!
        return uuidV5(namespace: namespace, name: worldID.uuidString + (gone > 0 ? "/" + String(gone) : ""))
    }

    /// The id of where whoever has this phone sleeps. They do that in one place.
    static func bedID(worldID: UUID) -> UUID {
        uuidV5(namespace: UUID(uuidString: "F0A25000-0000-4000-8000-00000000000C")!, name: worldID.uuidString)
    }

    /// The id of a tree that was cut down, by what the tree is called (`Tree.name`).
    ///
    /// **Derived, because there is one of every tree** (F14). It stood there before anybody came, and two
    /// phones can each cut it down before either has heard of the other. It is one stump all the same.
    static func treeID(_ tree: Int, worldID: UUID) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000004")!
        return uuidV5(namespace: namespace, name: worldID.uuidString + "/" + String(tree))
    }

    /// And of its logs, counted from the stump.
    static func logID(_ log: Int, of treeID: UUID) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000005")!
        return uuidV5(namespace: namespace, name: treeID.uuidString + "/" + String(log))
    }
}

/// Something that was picked up.
///
/// **Only ever added to.** What there is, is every one of these less every
/// `FarshoreSpend` (F5, `WorldStore.stock`), and is not written down anywhere. A
/// total that was, would be changed on two phones at once and be wrong on one of them.
///
/// The same CloudKit rules as the rest: defaults everywhere, nothing unique, and the kind
/// a word, so that one this build has never heard of stays in the store and is counted as
/// nothing.
@Model
public final class FarshoreGather {
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// `Supply.rawValue`, or `Tool.rawValue`, or `deer` and which one.
    public var kind: String = ""
    public var amount: Int = 0
    public var createdAt: Date = Date.now
    /// Nil until slice 6, as on a placement.
    public var authorID: String?

    /// The id is a random one unless one is given, and only what comes back of something
    /// that was taken down is given one, and a tool: two sticks are two sticks, on however
    /// many phones they were picked up.
    public convenience init(id: UUID = UUID(), worldID: UUID, supply: Supply, amount: Int, createdAt: Date) {
        self.init(id: id, worldID: worldID, kind: supply.rawValue, amount: amount, createdAt: createdAt)
    }

    init(id: UUID, worldID: UUID, kind: String, amount: Int, createdAt: Date) {
        self.id = id
        self.worldID = worldID
        self.kind = kind
        self.amount = amount
        self.createdAt = createdAt
    }

    /// A deer that somebody has taken, as the store keeps it: with its number behind that, as in `deer-4`.
    static let deer = "deer-"

    /// The id of a tool. There is one of each, and it is theirs for good, whichever of their phones they made it on.
    static func toolID(_ tool: Tool, worldID: UUID) -> UUID {
        let namespace: UUID
        switch tool {
        case .axe: namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000006")!
        case .spear: namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000007")!
        case .spade: namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000009")!
        case .rod: namespace = UUID(uuidString: "F0A25000-0000-4000-8000-00000000000F")!
        }
        return uuidV5(namespace: namespace, name: worldID.uuidString)
    }

    /// The id of what somebody has from a plant: of that plant, and of nothing that grows there after it. Two phones can each pull up the same one, and
    /// there was only one there.
    static func harvestID(from cropID: UUID, plantedAt: Date) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-00000000000B")!
        return uuidV5(namespace: namespace, name: cropID.uuidString + "/" + String(Int(plantedAt.timeIntervalSince1970.rounded())))
    }

    /// The id of what comes back of something that is taken down.
    ///
    /// **Derived from it, for the same reason as the spawn fire's** (F14): two phones can
    /// each put out the same fire before either has heard of the other, and there was only
    /// ever one ring of stones round it. Both write down the same record, and
    /// `WorldStore.stock` counts it once. One for each kind, because what comes back can be
    /// of more than one.
    static func returnedID(from placementID: UUID, _ supply: Supply) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000003")!
        return uuidV5(namespace: namespace, name: placementID.uuidString + "/" + supply.rawValue)
    }
}

/// Something that was used up. The other half of `FarshoreGather`, and the same in
/// everything.
@Model
public final class FarshoreSpend {
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// `Supply.rawValue`.
    public var kind: String = ""
    public var amount: Int = 0
    public var createdAt: Date = Date.now
    public var authorID: String?

    public init(worldID: UUID, supply: Supply, amount: Int, createdAt: Date) {
        self.id = UUID()
        self.worldID = worldID
        self.kind = supply.rawValue
        self.amount = amount
        self.createdAt = createdAt
    }
}

/// What somebody has done to one square metre of the ground: see `Earthwork`.
///
/// **There is one for every square metre that anybody has dug in, and it is never taken away** (F6). A hole that has been
/// filled is as high again as the island was there, and that is what its record says then. So nobody ever has to find out
/// whether there never was one, or whether it was deleted on another phone.
///
/// The same CloudKit rules as the rest: defaults everywhere and nothing unique.
@Model
public final class FarshoreTerrainEdit {
    /// Names the square metre and not the row, as on a placement: two phones can each write one before either has heard of
    /// the other. The later one counts then.
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// Which one it is, as in `CellIndex`.
    public var cellX: Int = 0
    public var cellZ: Int = 0
    /// How many millimetres each of its sixteen points is higher than the island was, two bytes for each, the lower one first.
    public var points: Data = Data()
    public var updatedAt: Date = Date.now
    /// Nil until slice 6, as on a placement.
    public var authorID: String?

    init(worldID: UUID, cell: CellIndex, plot: Earthwork.Plot, updatedAt: Date) {
        self.id = Self.derivedID(of: cell, worldID: worldID)
        self.worldID = worldID
        (cellX, cellZ) = (cell.x, cell.z)
        self.points = Self.points(of: plot)
        self.updatedAt = updatedAt
    }

    static func points(of plot: Earthwork.Plot) -> Data { withUnsafeBytes(of: (0..<16).reduce(into: Earthwork.Plot()) { $0[$1] = plot[$1].littleEndian }) { Data($0) } }

    /// `nil` if that is not what is in it.
    var plot: Earthwork.Plot? {
        guard points.count == MemoryLayout<Earthwork.Plot>.size else { return nil }
        let bytes = [UInt8](points), plot = (0..<16).reduce(into: Earthwork.Plot()) { $0[$1] = Int16(bitPattern: UInt16(bytes[2 * $1]) | UInt16(bytes[2 * $1 + 1]) << 8) }
        return (0..<16).allSatisfy { plot[$0] == Earthwork.untouched || abs(Int(plot[$0])) <= Earthwork.most } ? plot : nil
    }

    /// **Derived from where it is, because there is one of every square metre** (F14), as there is of every tree.
    static func derivedID(of cell: CellIndex, worldID: UUID) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-000000000008")!
        return uuidV5(namespace: namespace, name: worldID.uuidString + "/" + String(cell.x) + "/" + String(cell.z))
    }
}

/// What somebody has planted in one square metre of the ground: see `Crop`.
///
/// **There is one for every square metre that anybody has planted anything in, and it is never taken away**, as with what has been dug there. When the plant
/// has been pulled up it says so, and when there is another one it says when that was planted. How far it has grown it does not say.
///
/// The same CloudKit rules as the rest: defaults everywhere and nothing unique.
@Model
public final class FarshoreCrop {
    /// Names the square metre and not the row: two phones can each plant something there before either has heard of the other. The later one counts then.
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// Which one it is, as in `CellIndex`.
    public var cellX: Int = 0
    public var cellZ: Int = 0
    /// What was put into the ground: `Supply.rawValue`. One that this build has never heard of stays in the store and is not seen.
    public var kind: String = ""
    public var plantedAt: Date = Date.now
    /// Nil for as long as it stands there.
    public var pulledAt: Date?
    /// For as long as it does that is when somebody has planted it: see `Crop.since`.
    public var updatedAt: Date = Date.now
    /// Nil until slice 6, as on a placement.
    public var authorID: String?

    init(worldID: UUID, crop: Crop) {
        self.id = Self.derivedID(of: crop.cell, worldID: worldID)
        self.worldID = worldID
        (cellX, cellZ) = (crop.cell.x, crop.cell.z)
        self.kind = Supply.root.rawValue
        self.plantedAt = crop.plantedAt
        self.updatedAt = crop.since
    }

    /// **Derived from where it is, because there is one of every square metre** (F14).
    static func derivedID(of cell: CellIndex, worldID: UUID) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-00000000000A")!
        return uuidV5(namespace: namespace, name: worldID.uuidString + "/" + String(cell.x) + "/" + String(cell.z))
    }
}

/// How many of one kind of thing one phone has put into a rack, and how many it has taken out.
///
/// **Two sums that only ever go up, and nobody but that phone changes them** (F7). What is in the rack is what everybody has put in less what everybody has taken out. A
/// total would be changed on two phones at once and be wrong on one of them, and one record for everything that anybody ever did there would never come to an end: each of
/// them goes to iCloud.
///
/// Of two versions of one of these the one with the higher sums is the newer one.
///
/// The same CloudKit rules as the rest: defaults everywhere and nothing unique.
@Model
public final class FarshoreTally {
    public var id: UUID = UUID()
    public var worldID: UUID = UUID()
    /// Which rack, by the id of its placement.
    public var rackID: UUID = UUID()
    /// `Supply.rawValue`. One that this build has never heard of stays in the store and is counted as nothing.
    public var kind: String = ""
    public var put: Int = 0
    public var took: Int = 0
    /// So much more had been taken out by everybody than had been put in, when somebody last put some in here after that. It does not count any more. Two can have found the same
    /// missing, so of all that there is of this in one rack only the largest counts.
    public var writtenOff: Int = 0
    /// How much was left of what was put in when somebody last looked into the rack on this phone. It stays here: nobody else hears of it.
    public var seen: Int = 0

    init(id: UUID, worldID: UUID, rackID: UUID, kind: String) { (self.id, self.worldID, self.rackID, self.kind) = (id, worldID, rackID, kind) }

    /// **Derived from which rack it is, which phone, and what** (F14). Which phone that is cannot be told from it.
    static func derivedID(rack: UUID, phone: UUID, _ supply: Supply) -> UUID {
        let namespace = UUID(uuidString: "F0A25000-0000-4000-8000-00000000000E")!
        return uuidV5(namespace: namespace, name: rack.uuidString + "/" + phone.uuidString + "/" + supply.rawValue)
    }
}

/// What this package persists — **all of it**.
///
/// The newest version of the store has to be made of these, and says so itself: see
/// `FarshoreSchemaV1`. The F3 tripwire test asserts against them.
public enum FarshoreStore {
    public static let models: [any PersistentModel.Type] = [
        FarshoreWorld.self, FarshorePlacement.self, FarshoreGather.self, FarshoreSpend.self, FarshoreTerrainEdit.self, FarshoreCrop.self, FarshoreTally.self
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
