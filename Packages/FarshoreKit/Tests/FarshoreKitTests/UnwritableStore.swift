import Foundation
import SwiftData
@testable import FarshoreKit

/// Where on-disk test stores live.
///
/// **A test never deletes the store it made.** Unlinking a SQLite file under a
/// connection that is still open is reported by the system as an API
/// violation, loudly, once per test — and SwiftData closes its connections in
/// its own time, not when the container goes out of scope, so there is no
/// point at which a test can be sure it is safe. The first store of a run
/// instead clears out the leavings of earlier ones, and only that one: after a
/// day of tests there are twenty thousand to look through. It never takes one of
/// its own run, however old it is: on a slow Mac a run takes a quarter of an hour.
/// Another run may be going on in the same simulator, and so what is not a few
/// hours old stays too.
enum TemporaryStores {
    private static let prefix = "farshore-store-"
    private static let ours = "\(prefix)\(ProcessInfo.processInfo.processIdentifier)-"

    /// A fresh, empty directory's worth of store file URL.
    static func newStoreURL() throws -> URL {
        _ = swept
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(ours)\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("farshore.store")
    }

    private static let swept: Void = sweepStale()

    static func sweepStale() {
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: manager.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        for entry in entries where entry.lastPathComponent.hasPrefix(prefix) && !entry.lastPathComponent.hasPrefix(ours) {
            let modified = try? entry.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            if let modified, Date().timeIntervalSince(modified) > 4 * 3600 {
                try? manager.removeItem(at: entry)
            }
        }
    }
}

/// A store with one fire in it, and enough to build another, that has stopped accepting writes. There may be
/// an axe in it, and a tree that was cut down.
///
/// Seeded through an ordinary container, then reopened `allowsSave: false` —
/// which, to `save()`, is what a full disk or a locked file looks like: it
/// throws `NSCocoaErrorDomain` 513. On disk rather than in memory, because a
/// read-only in-memory store has nothing to be read-only about.
///
/// Shared by the store's own failure tests and the engine's, because a
/// failed save is decided in one place and has to be *seen* in another: the
/// store must not keep what it was refused, and the scene must not draw it.
struct UnwritableStore {
    let store: WorldStore
    let worldID: UUID
    /// The one fire that really is in the store.
    let seededID: UUID

    /// One that there may be in it.
    static let felled = FelledTree(tree: 7, mark: SIMD2(41, 40), way: 0.4, logs: [.init(x: 42, z: 42, yaw: 0.4)])

    init(fireAtX x: Double, z: Double, with stock: Stock = Stock(wood: 5, stone: 5), tools: Set<Tool> = [], felled: FelledTree? = nil, dug earth: Earthwork = Earthwork(), crops: [Crop] = [], rack: (place: Rack.Place, holds: Stock)? = nil, trap: (place: Trap.Place, isShut: Bool)? = nil) throws {
        let url = try TemporaryStores.newStoreURL()
        let schema = Schema(FarshoreStore.models)

        var worldID = UUID()
        var seededID = UUID()
        do {
            let writable = try oneAtATime { try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]) }
            let seeding = WorldStore(context: ModelContext(writable))
            let world = try seeding.world(islandAsset: IslandDefinition.farshore02.assetName)
            worldID = world.id
            seededID = try seeding.place(kind: .campfire, x: x, z: z,
                                         worldID: world.id, now: Date()).id
            try seeding.gather(stock, worldID: world.id, now: Date())
            for tool in tools { try seeding.make(tool, for: .none, worldID: world.id, now: Date()) }
            if let felled { try seeding.fell(felled, worldID: world.id, now: Date()) }
            if !earth.plots.isEmpty { try seeding.dig(earth, at: Set(earth.plots.keys), worldID: world.id, now: Date()) }
            for crop in crops { try seeding.plant(crop, worldID: world.id, now: Date()) }
            if let rack {
                try seeding.gather(RackRules.price + rack.holds, worldID: world.id, now: Date())
                try seeding.put(rack.holds, into: try seeding.build(rackAt: rack.place, worldID: world.id, now: Date()), by: UUID(), worldID: world.id, now: Date())
            }
            if let trap {
                try seeding.gather(TrapRules.price, worldID: world.id, now: Date())
                let id = try seeding.set(trapAt: trap.place, worldID: world.id, now: Date(timeIntervalSinceNow: -60))
                if trap.isShut { try seeding.shut(trap: id, since: Date(timeIntervalSinceNow: -30), worldID: world.id) }
            }
        }

        let readOnly = try oneAtATime { try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)]) }
        self.store = WorldStore(context: ModelContext(readOnly))
        self.worldID = worldID
        self.seededID = seededID
    }
}
