import Foundation

/// Everything on the island that somebody can have changed, as it is written down at one moment.
///
/// **All of it, or nothing.** What could not be read is something else than what is not there: a shelter would be gone from the island because a file was busy.
struct Survey {
    /// The ones that burn, oldest first.
    let fires: [FirePosition]
    /// What somebody has done to the ground, without the heaps over what is planted.
    let earth: Earthwork
    let crops: [Crop], felled: [FelledTree], built: [BuiltShelter], racks: [Rack], traps: [Trap]
    /// The shelter that whoever plays on this phone sleeps in.
    let bed: UUID?

    /// - Parameters:
    ///   - trees: all those that can be cut down.
    ///   - far: how many metres it is from one side of the island to the other.
    ///   - phone: which one this is: see `WorldStore.racks`.
    init(_ store: WorldStore, _ worldID: UUID, among trees: [Int], within far: Int, for phone: UUID? = nil) throws {
        fires = try Self.fires(store, worldID)
        earth = try store.earth(worldID: worldID, within: far)
        crops = try store.crops(worldID: worldID, within: far)
        felled = try store.felled(among: trees, worldID: worldID)
        built = try store.shelters(among: trees, worldID: worldID)
        racks = try store.racks(worldID: worldID, for: phone)
        traps = try store.traps(worldID: worldID)
        bed = try store.bed(worldID: worldID)
    }

    /// Position zero is home. As plain values: a fetched model is only good while its context is.
    ///
    /// **One of each, because the store may hold two rows for one fire.** Two phones that each lit the first one before they heard of each other leave both behind. The cap, the button, the warmth and what is
    /// drawn all go through this, so they agree on how many fires there are. See `WorldStore.collapsingDuplicates` for which of the two is kept.
    static func fires(_ store: WorldStore, _ worldID: UUID) throws -> [FirePosition] {
        WorldStore.collapsingDuplicates(try store.livePlacements(worldID: worldID, of: [.campfire])).map { FirePosition(id: $0.id, x: $0.x, z: $0.z) }
    }

    /// The ground as it is, with those heaps on it.
    var ground: Earthwork { crops.reduce(earth) { CropRules.heaped($0, over: $1.cell) } }
    /// When somebody was at each of the shelters last.
    var used: [UUID: Date] { Dictionary(built.map { ($0.id, $0.used) }, uniquingKeysWith: max) }
}
