import Foundation
import os
import SwiftData

/// Everything this package does to its store.
///
/// **The one place that knows a live placement is one with `deletedAt == nil`.**
/// Tombstones exist so a torn-down thing stays torn down (P21), which only
/// works if every reader honours them — and a rule enforced at three call
/// sites is a rule that will be missed at the fourth.
///
/// **It does not collapse duplicates, and a reader that counts must.** Two
/// devices can each write a row for the same placement, and `livePlacements`
/// returns both. `collapsingDuplicates` is the second half of "what is really
/// there"; today its one caller is the engine's `read`.
///
/// **Not thread-safe, because the `ModelContext` under it is not.** Give it a
/// context nobody else touches and use it from one thread at a time:
/// `resolve(in:islandAsset:)` makes one that way, and is how the render loop
/// gets its store. The app's own main context is the wrong thing to hand it —
/// SceneKit runs the render loop on a thread of its own, and a context shared
/// between two threads fails rarely and never in a test.
public final class WorldStore {
    private static let log = Logger(subsystem: "FarshoreKit", category: "WorldStore")

    private let container: ModelContainer
    /// A `var`, and only ever replaced by `commit()` — see there.
    private var context: ModelContext

    public init(context: ModelContext) {
        self.container = context.container
        self.context = context
    }

    /// The store this island is kept in and the world it is kept under — or
    /// `nil`, which is the answer for every way this can go wrong, and which
    /// callers treat as "playable, not placeable" (spec §8, principle 7).
    ///
    /// **There are two ways to go wrong, and only one of them throws.** The
    /// environment never hands over a nil context: with no container attached,
    /// `@Environment(\.modelContext)` is a context whose container holds no
    /// models at all. Ask a container like that for a world and it gives you
    /// one; place a fire in it and that succeeds too; read the fire back and it
    /// is not there. So the container is asked up front whether it knows this
    /// package's models. The same check catches a host whose schema forgot
    /// them — `FarshoreStore.models` exists so that cannot happen, and this is
    /// the runtime half of that promise.
    ///
    /// **Opens a context of its own** rather than using the caller's. The
    /// environment's context is the app's main one, which belongs to the main
    /// thread; this store is handed to the render loop, which does not run
    /// there. A context of its own also means that when `commit()` abandons it
    /// after a failed save, what it was holding goes with it, instead of
    /// staying behind in a context that autosaves.
    static func resolve(in container: ModelContainer, islandAsset: String)
        -> (store: WorldStore, worldID: UUID)? {
        let known = Set(container.schema.entitiesByName.keys)
        guard FarshoreStore.models.allSatisfy({ known.contains(String(describing: $0)) }) else {
            log.error("container does not hold Farshore's models; playable, not placeable")
            return nil
        }
        let store = WorldStore(context: ModelContext(container))
        do {
            // Not folded into the return: a `try` inside a tuple being returned
            // as a labelled optional tuple crashes this toolchain's compiler.
            let world = try store.world(islandAsset: islandAsset)
            return (store: store, worldID: world.id)
        } catch {
            log.error("world could not be opened: \(error.localizedDescription)")
            return nil
        }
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
        try commit()
        return world
    }

    /// Oldest first. `PlacementRules.homeFire` takes the first element, and
    /// "you wake at your camp" must not depend on whatever order the store
    /// happened to hand back.
    ///
    /// **Rows, not placements.** A placement two devices wrote is two rows
    /// here, and this returns both. Anything that counts, offers or draws
    /// placements reads them through `collapsingDuplicates`.
    ///
    /// - Parameter kinds: only those of them. All there are, if none is named.
    public func livePlacements(worldID: UUID, of kinds: [PlacementKind] = []) throws -> [FarshorePlacement] {
        let words = kinds.map(\.rawValue), isAny = kinds.isEmpty
        let descriptor = FetchDescriptor<FarshorePlacement>(
            predicate: #Predicate { $0.worldID == worldID && $0.deletedAt == nil && (isAny || words.contains($0.kind)) },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        return try context.fetch(descriptor)
    }

    /// **One row per id: the oldest.**
    ///
    /// What sync does to a placement that two devices wrote before either had
    /// heard of the other — the spawn fire, whose id is derived so that they
    /// agree on it — is keep both rows, because `id` cannot be unique (see
    /// `FarshorePlacement.id`). Read as they are, one fire is two: it counts
    /// twice against the cap, and a put-out that tombstones one copy leaves
    /// the other burning.
    ///
    /// **Both devices must keep the same row**, because each does this alone,
    /// from the same rows, with no one to ask. The oldest `createdAt` wins; a
    /// tie, two rows made at the same instant, is settled by what the rows say
    /// (`isOlder`) and never by anything local to one store, such as the order
    /// a fetch happened to return them in.
    ///
    /// **Only removes; never reorders.** What is left comes back in the order
    /// it was handed, so the oldest-first guarantee of `livePlacements` — the
    /// thing that makes `PlacementRules.homeFire` mean "your own camp" —
    /// still holds for the result.
    static func collapsingDuplicates(_ rows: [FarshorePlacement]) -> [FarshorePlacement] { once(rows) { $0.isOlder(than: $1) } }
    private static func once(_ rows: [FarshorePlacement], counts: (FarshorePlacement, FarshorePlacement) -> Bool) -> [FarshorePlacement] {
        var kept: [UUID: FarshorePlacement] = [:]
        for row in rows {
            if let held = kept[row.id], !counts(row, held) { continue }
            kept[row.id] = row
        }
        return rows.filter { kept[$0.id] === $0 }
    }

    /// What there is of everything: gathered, less used (F5).
    ///
    /// **It can be less than nothing.** Two people can each use the last of it while
    /// they are out of touch. What was built stays built, and the next that is gathered
    /// makes up for it. A kind this build does not know counts for nothing here and is
    /// left where it is.
    public func stock(worldID: UUID) throws -> Stock {
        let gathered = try context.fetch(FetchDescriptor<FarshoreGather>(predicate: #Predicate { $0.worldID == worldID }))
        let spent = try context.fetch(FetchDescriptor<FarshoreSpend>(predicate: #Predicate { $0.worldID == worldID }))
        return Self.sum(gathered) - Self.sum(spent)
    }

    /// Every record once, however many copies of it there are (F14): the oldest, and of two
    /// that are as old as each other the one for more. What both phones have to agree on is
    /// decided by what the records say, as it is for placements.
    private static func sum(_ rows: [some Counted]) -> Stock {
        var counted: [UUID: (at: Date, kind: String, amount: Int)] = [:]
        for row in rows {
            if let held = counted[row.id], (held.at, -held.amount) <= (row.createdAt, -row.amount) { continue }
            counted[row.id] = (row.createdAt, row.kind, row.amount)
        }
        var stock = Stock.none
        for row in counted.values { if let supply = Supply(rawValue: row.kind) { stock[supply] += row.amount } }
        return stock
    }

    public func gather(_ stock: Stock, worldID: UUID, now: Date) throws {
        write(gathered: stock, worldID: worldID, now: now)
        try commit()
    }

    public func spend(_ stock: Stock, worldID: UUID, now: Date) throws {
        write(spent: stock, worldID: worldID, now: now)
        try commit()
    }

    /// Not saved yet: what is gathered or used along with something else is saved along
    /// with it. `from` is what was taken down, if that is where it comes from.
    private func write(gathered: Stock = .none, from placementID: UUID? = nil, spent: Stock = .none, worldID: UUID, now: Date) {
        for supply in Supply.allCases where gathered[supply] > 0 {
            let id = placementID.map { FarshoreGather.returnedID(from: $0, supply) } ?? UUID()
            context.insert(FarshoreGather(id: id, worldID: worldID, supply: supply, amount: gathered[supply], createdAt: now))
        }
        for supply in Supply.allCases where spent[supply] > 0 {
            context.insert(FarshoreSpend(worldID: worldID, supply: supply, amount: spent[supply], createdAt: now))
        }
    }

    /// `id` is a fresh random one unless given, and **only the spawn fire is
    /// given one** (`FarshorePlacement.spawnFireID(worldID:)`): everything a
    /// player builds takes the default, because two builds are two fires.
    ///
    /// Nothing checks for a row that already has the id. Rows that share one
    /// are expected — see `collapsingDuplicates`.
    ///
    /// **It and what it cost are one save.** Between two there would be a moment in
    /// which the phone can go flat, and then there is a fire for nothing, or no fire
    /// and the wood gone.
    @discardableResult
    public func place(kind: PlacementKind, x: Double, z: Double,
                      worldID: UUID, id: UUID = UUID(), for price: Stock = .none, now: Date) throws -> FarshorePlacement {
        let placement = FarshorePlacement(id: id, worldID: worldID, kind: kind, x: x, z: z,
                                          createdAt: now)
        context.insert(placement)
        write(spent: price, worldID: worldID, now: now)
        try commit()
        return placement
    }

    // MARK: - Trees

    /// A tree, cut down.
    ///
    /// **It and its logs are one save**, for the same reason as a fire and what it cost. Two phones that
    /// cut down the same tree write the same records (`FarshorePlacement.treeID`), and the older ones count.
    public func fell(_ tree: FelledTree, worldID: UUID, now: Date) throws {
        let id = FarshorePlacement.treeID(tree.tree, worldID: worldID)
        context.insert(FarshorePlacement(id: id, worldID: worldID, kind: .felled, x: tree.mark.x, z: tree.mark.y, yaw: tree.way, createdAt: now))
        for (n, log) in tree.logs.enumerated() {
            guard let log else { continue }
            context.insert(FarshorePlacement(id: FarshorePlacement.logID(n, of: id), worldID: worldID, kind: .log, x: log.x, z: log.z, yaw: log.yaw, createdAt: now))
        }
        try commit()
    }

    /// Which of those trees have been cut down, in that order, and what there is left of them.
    ///
    /// Which tree a record is of can only be told by its id, and an id only by working out that of every
    /// tree. Where none has been cut down there is no need to.
    ///
    /// A log in a shelter is not there any more. One whose shelter is gone, and only another phone can have
    /// taken that apart without it, lies where that was.
    public func felled(among trees: some Sequence<Int>, worldID: UUID) throws -> [FelledTree] {
        let rows = Self.collapsingDuplicates(try livePlacements(worldID: worldID, of: [.felled]))
        guard !rows.isEmpty else { return [] }
        let shelters = Set(try livePlacements(worldID: worldID, of: [.shelter]).map(\.spot))
        let logs = try self.logs(worldID).filter { $0.placementKind == .log || !shelters.contains($0.spot) }
        let known = Dictionary(uniqueKeysWithValues: (rows + logs).map { ($0.id, $0) })
        return trees.compactMap { tree in
            let id = FarshorePlacement.treeID(tree, worldID: worldID)
            guard let row = known[id] else { return nil }
            var logs = (0..<FelledTree.mostLogs).map { n in known[FarshorePlacement.logID(n, of: id)].map { FelledTree.Log(x: $0.x, z: $0.z, yaw: $0.yaw) } }
            while logs.last == .some(nil) { logs.removeLast() }
            return FelledTree(tree: tree, mark: SIMD2(row.x, row.z), way: row.yaw, logs: logs)
        }
    }

    /// One of its logs has been put down somewhere else. Nobody has heard of it as long as they had it on their
    /// shoulder: closed then, the island is opened again with it lying where they took it from.
    ///
    /// The same goes for one that they took out of a shelter: it is in there until it is somewhere else.
    ///
    /// `placementNotFound` if it is not to be had any more.
    public func move(_ log: LogName, to place: FelledTree.Log, worldID: UUID, now: Date) throws {
        let (rows, emptied) = try free(log, worldID)
        for row in rows { (row.kind, row.x, row.z, row.yaw, row.updatedAt) = (PlacementKind.log.rawValue, place.x, place.z, place.yaw, now) }
        tearDown(emptied, now: now)
        try commit()
    }

    /// And has burnt.
    public func burn(_ log: LogName, worldID: UUID, now: Date) throws {
        let (rows, emptied) = try free(log, worldID)
        tearDown(rows + emptied, now: now)
        try commit()
    }

    /// Every log there is, once, whether it lies about or is part of a shelter.
    ///
    /// **It is where somebody put it last.** Nothing else on the island goes from one place to another. So with two copies of a log, off two
    /// phones that cut down the same tree, it is not the older one that counts, but the one that has been moved since.
    private func logs(_ worldID: UUID) throws -> [FarshorePlacement] { Self.latest(try livePlacements(worldID: worldID, of: [.log, .built])) }
    private static func latest(_ rows: [FarshorePlacement]) -> [FarshorePlacement] { once(rows) { $0.isLater(than: $1) } }

    private static func id(of log: LogName, worldID: UUID) -> UUID { FarshorePlacement.logID(log.n, of: FarshorePlacement.treeID(log.tree, worldID: worldID)) }

    /// Every copy that is live of the one placement with that id. There is at least one.
    private func standing(_ id: UUID) throws -> [FarshorePlacement] {
        let rows = try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id && $0.deletedAt == nil }))
        guard !rows.isEmpty else { throw WorldStoreError.placementNotFound(id) }
        return rows
    }

    /// Every copy of a log that can be on somebody's shoulder: it lies there, or it was the last to go into its shelter. None of
    /// the others comes out of there, or what they are in it would be something else. And the shelter that is no more without it.
    private func free(_ log: LogName, _ worldID: UUID) throws -> (rows: [FarshorePlacement], emptied: [FarshorePlacement]) {
        let id = Self.id(of: log, worldID: worldID), rows = try standing(id).filter { $0.placementKind == .log || $0.placementKind == .built }
        guard let row = Self.latest(rows).first else { throw WorldStoreError.placementNotFound(id) }
        let shelter = row.placementKind == .built ? try livePlacements(worldID: worldID, of: [.shelter]).filter { $0.spot == row.spot } : []
        guard !shelter.isEmpty else { return (rows, []) }
        let logs = try built(into: row.spot, worldID)
        guard logs.last?.id == id else { throw WorldStoreError.placementNotFound(id) }
        return (rows, logs.count > 1 ? [] : shelter)
    }

    /// The logs in the shelter there, in the order in which they went into it.
    private func built(into spot: SIMD2<Double>, _ worldID: UUID) throws -> [FarshorePlacement] {
        Self.inOrder(try logs(worldID).filter { $0.placementKind == .built && $0.spot == spot })
    }
    private static func inOrder(_ logs: [FarshorePlacement]) -> [FarshorePlacement] { logs.sorted { ($0.updatedAt, $0.id.uuidString) < ($1.updatedAt, $1.id.uuidString) } }

    private func tearDown(_ rows: [FarshorePlacement], now: Date) {
        for row in rows { (row.deletedAt, row.updatedAt) = (now, now) }
    }

    // MARK: - Shelters

    /// They have begun a shelter there, with that log. Both are one save, and so is every one of the others.
    ///
    /// Two that are begun are two, on however many phones: the id is a random one.
    public func begin(_ place: Shelter.Place, with log: BuiltShelter.Log, worldID: UUID, now: Date) throws -> UUID {
        let (rows, emptied) = try free(log.name, worldID), shelter = FarshorePlacement(worldID: worldID, kind: .shelter, x: place.x, z: place.z, yaw: place.yaw, createdAt: now), id = shelter.id
        context.insert(shelter)
        put(rows, log, into: shelter, now)
        tearDown(emptied, now: now)
        try commit()
        return id
    }

    /// Another log is part of that one.
    ///
    /// Which of its logs came first is all there is to say what each of them is in it. So the last one is the
    /// newest, whatever became of the clock in between.
    public func build(_ log: BuiltShelter.Log, into shelter: UUID, worldID: UUID, now: Date) throws {
        let (rows, emptied) = try free(log.name, worldID)
        guard let shelter = Self.collapsingDuplicates(try standing(shelter)).first else { return }
        let last = try built(into: shelter.spot, worldID).last?.updatedAt
        put(rows, log, into: shelter, last.map { max(now, $0 + 0.001) } ?? now)
        // It may have come out of that very one.
        tearDown(emptied.filter { $0.id != shelter.id }, now: now)
        try commit()
    }

    /// Part of a shelter it is where that is. It has no place of its own in there: see `Shelter.part`.
    private func put(_ rows: [FarshorePlacement], _ log: BuiltShelter.Log, into shelter: FarshorePlacement, _ now: Date) {
        for row in rows { (row.kind, row.x, row.z, row.yaw, row.updatedAt) = (PlacementKind.built.rawValue, shelter.x, shelter.z, log.isThinUp ? 0 : .pi, now) }
    }

    /// All of them, oldest first, and which logs of those trees they are made of. One that another phone has taken the last log out of is none.
    public func shelters(among trees: some Sequence<Int>, worldID: UUID) throws -> [BuiltShelter] {
        let rows = try livePlacements(worldID: worldID, of: [.shelter]), shelters = Self.collapsingDuplicates(rows)
        guard !shelters.isEmpty else { return [] }
        // Whichever copy of it they slept in: it is one shelter.
        let slept = Dictionary(rows.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: max)
        var names: [UUID: LogName] = [:]
        for tree in trees {
            let id = FarshorePlacement.treeID(tree, worldID: worldID)
            for n in 0..<FelledTree.mostLogs { names[FarshorePlacement.logID(n, of: id)] = LogName(tree: tree, n: n) }
        }
        let logs = Self.inOrder(try self.logs(worldID).filter { $0.placementKind == .built })
        return shelters.map { shelter in
            let its = logs.filter { $0.spot == shelter.spot }
            return BuiltShelter(id: shelter.id, place: Shelter.Place(x: shelter.x, z: shelter.z, yaw: shelter.yaw),
                                logs: its.compactMap { row in names[row.id].map { BuiltShelter.Log(name: $0, isThinUp: row.yaw == 0) } },
                                used: max(slept[shelter.id] ?? shelter.updatedAt, its.last?.updatedAt ?? .distantPast))
        }.filter { !$0.logs.isEmpty }
    }

    /// They have slept in that one, and are at home there from now on: see `Home`.
    public func sleep(in shelter: UUID, worldID: UUID, now: Date) throws {
        for row in try standing(shelter) { row.updatedAt = max(row.updatedAt, now) }
        try commit()
    }

    // MARK: - Tools

    /// They have made one of those, of that much. One save, like everything that costs something.
    public func make(_ tool: Tool, for price: Stock, worldID: UUID, now: Date) throws {
        context.insert(FarshoreGather(id: FarshoreGather.toolID(tool, worldID: worldID), worldID: worldID, kind: tool.rawValue, amount: 1, createdAt: now))
        write(spent: price, worldID: worldID, now: now)
        try commit()
    }

    /// What they have made of all that there is to be made.
    public func tools(worldID: UUID) throws -> Set<Tool> {
        try Set(Tool.allCases.filter { tool in
            let word = tool.rawValue
            return try context.fetchCount(FetchDescriptor<FarshoreGather>(predicate: #Predicate { $0.worldID == worldID && $0.kind == word })) > 0
        })
    }

    // MARK: - Deer

    /// They have taken so much meat from that deer, and it is not on the island any more. One save: neither is there without the other.
    public func take(_ meat: Stock, ofDeer id: Int, worldID: UUID, now: Date) throws {
        context.insert(FarshoreGather(id: UUID(), worldID: worldID, kind: FarshoreGather.deer + String(id), amount: 1, createdAt: now))
        write(gathered: meat, worldID: worldID, now: now)
        try commit()
    }

    /// Which deer somebody has taken, and when. How long another one takes to come in its place is not for the store to say.
    public func takenDeer(worldID: UUID) throws -> [Int: Date] {
        let word = FarshoreGather.deer
        let rows = try context.fetch(FetchDescriptor<FarshoreGather>(predicate: #Predicate { $0.worldID == worldID && $0.kind.starts(with: word) }))
        return rows.reduce(into: [:]) { taken, row in
            guard let id = Int(row.kind.dropFirst(word.count)) else { return }
            taken[id] = max(taken[id] ?? row.createdAt, row.createdAt)
        }
    }

    // MARK: - The ground

    /// Somebody has dug in those square metres, and that is how they are now. One save.
    ///
    /// Every copy of a record says so then, as with everything that two phones can both have written.
    public func dig(_ earth: Earthwork, at cells: Set<CellIndex>, worldID: UUID, now: Date) throws {
        let ids = Dictionary(uniqueKeysWithValues: cells.map { ($0, FarshoreTerrainEdit.derivedID(of: $0, worldID: worldID)) }), all = Array(ids.values)
        let known = Dictionary(grouping: try context.fetch(FetchDescriptor<FarshoreTerrainEdit>(predicate: #Predicate { all.contains($0.id) })), by: \.id)
        for (cell, id) in ids {
            guard let plot = earth.plots[cell] else { continue }
            guard let rows = known[id] else { context.insert(FarshoreTerrainEdit(worldID: worldID, cell: cell, plot: plot, updatedAt: now)); continue }
            for row in rows { (row.points, row.updatedAt) = (FarshoreTerrainEdit.points(of: plot), now) }
        }
        try commit()
    }

    /// All that has been done to the ground. A record that makes no sense counts for nothing: the ground there is as the island was made.
    /// - Parameter far: how many square metres the island is long each way.
    public func earth(worldID: UUID, within far: Int) throws -> Earthwork {
        var latest: [CellIndex: (row: FarshoreTerrainEdit, plot: Earthwork.Plot)] = [:]
        for row in try context.fetch(FetchDescriptor<FarshoreTerrainEdit>(predicate: #Predicate { $0.worldID == worldID })) {
            let cell = CellIndex(x: row.cellX, z: row.cellZ)
            guard let plot = row.plot, min(cell.x, cell.z) >= 0, max(cell.x, cell.z) < far, latest[cell].map({ row.isLater(than: $0.row) }) != false else { continue }
            latest[cell] = (row, plot)
        }
        return Earthwork(latest.mapValues(\.plot))
    }

    // MARK: - What is planted

    /// One of those is in the ground there, and what they put in is gone. One save: there is no plant for nothing, and nobody loses anything for no plant.
    public func plant(_ crop: Crop, worldID: UUID, now: Date) throws {
        let rows = try self.rows(of: crop.cell, worldID: worldID)
        if rows.isEmpty { context.insert(FarshoreCrop(worldID: worldID, crop: crop, updatedAt: now)) }
        // Whatever was there before is over with that.
        for row in rows { (row.kind, row.plantedAt, row.pulledAt, row.updatedAt) = (Supply.root.rawValue, crop.plantedAt, nil, now) }
        write(spent: CropRules.price, worldID: worldID, now: now)
        try commit()
    }

    /// And that one is out of it again, for so much. The same if two phones both do it: what comes of it is counted once.
    public func pullUp(_ crop: Crop, for stock: Stock, worldID: UUID, now: Date) throws {
        for row in try rows(of: crop.cell, worldID: worldID) { (row.pulledAt, row.updatedAt) = (now, now) }
        let id = FarshoreGather.harvestID(from: FarshoreCrop.derivedID(of: crop.cell, worldID: worldID), plantedAt: crop.plantedAt)
        context.insert(FarshoreGather(id: id, worldID: worldID, supply: .root, amount: stock.root, createdAt: now))
        try commit()
    }

    /// All that stands in the ground, one in a square metre. A record that makes no sense counts for nothing.
    /// - Parameter far: how many square metres the island is long each way.
    public func crops(worldID: UUID, within far: Int) throws -> [Crop] {
        var latest: [CellIndex: FarshoreCrop] = [:]
        for row in try context.fetch(FetchDescriptor<FarshoreCrop>(predicate: #Predicate { $0.worldID == worldID })) {
            let cell = CellIndex(x: row.cellX, z: row.cellZ)
            guard row.kind == Supply.root.rawValue, min(cell.x, cell.z) >= 0, max(cell.x, cell.z) < far, latest[cell].map({ row.isLater(than: $0) }) != false else { continue }
            latest[cell] = row
        }
        return latest.filter { $0.value.pulledAt == nil }.map { Crop($0.key, plantedAt: $0.value.plantedAt) }.sorted { ($0.cell.x, $0.cell.z) < ($1.cell.x, $1.cell.z) }
    }

    private func rows(of cell: CellIndex, worldID: UUID) throws -> [FarshoreCrop] {
        let id = FarshoreCrop.derivedID(of: cell, worldID: worldID)
        return try context.fetch(FetchDescriptor<FarshoreCrop>(predicate: #Predicate { $0.id == id }))
    }

    // MARK: - Taking down

    /// Tombstones, never deletes.
    ///
    /// Looks the rows up by id in **this store's current context** instead of
    /// trusting the object it was handed. After a failed save the context is
    /// replaced (see `commit()`), and an object fetched before that belongs to
    /// the one that was thrown away: tombstoning *it* and then saving the new,
    /// untouched context would succeed, and write nothing.
    ///
    /// **Every row that carries the id, not one of them.** A placement is its
    /// id, and sync can leave several rows with it (`collapsingDuplicates`):
    /// tombstone one and the next read finds another, so the fire that was put
    /// out is burning still. A row already tombstoned is left as it is, so the
    /// moment a thing was torn down stays the moment it was torn down.
    ///
    /// `givingBack` is what can be used again of it, in the same save, and only from what was
    /// still standing: what is taken down twice does not come back twice.
    public func remove(_ placement: FarshorePlacement, givingBack: Stock = .none, now: Date) throws {
        let id = placement.id, worldID = placement.worldID
        let rows = try context.fetch(
            FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id }))
        guard !rows.isEmpty else { throw WorldStoreError.placementNotFound(id) }
        let standing = rows.filter { $0.deletedAt == nil }
        guard !standing.isEmpty else { return }
        tearDown(standing, now: now)
        write(gathered: givingBack, from: id, worldID: worldID, now: now)
        try commit()
    }

    /// Saves — and when that fails, replaces the context before rethrowing.
    ///
    /// **A failed save is not a no-op.** It leaves the context holding exactly
    /// what it was asked to write, which is wrong in two different ways. A row
    /// that never reached disk stays *pending*: every fetch returns it as
    /// though it were a real fire (twice, as measured), and the next save to
    /// succeed would write it — one failed tap and one good one, two fires. A
    /// tombstone that never reached disk does the opposite: the row vanishes
    /// from every fetch while the store still has it live, and comes back on
    /// the next launch.
    ///
    /// The gentle ways of putting a context back were each tried against a
    /// store that refuses writes, and none held: `delete` on the failed insert
    /// worked once and not twice, and `rollback()` and `processPendingChanges()`
    /// left the phantom where it was. Replacing the context is the one that
    /// does, and it is cheap — which is why this store owns its context
    /// instead of borrowing a shared one it could not replace.
    private func commit() throws {
        do {
            try context.save()
        } catch {
            context = ModelContext(container)
            throw error
        }
    }
}

/// A record of how much of something there came to be, or went.
private protocol Counted {
    var id: UUID { get }
    var kind: String { get }
    var amount: Int { get }
    var createdAt: Date { get }
}
extension FarshoreGather: Counted {}
extension FarshoreSpend: Counted {}

public enum WorldStoreError: Error, Equatable {
    /// `remove` was handed a placement this store has no row for, or a log was to be moved that is gone.
    case placementNotFound(UUID)
}

private extension FarshoreTerrainEdit {
    /// Which of two that are about the same square metre counts. If they were written at the same moment, what they say decides, so that it is the same one on
    /// every phone.
    func isLater(than other: FarshoreTerrainEdit) -> Bool {
        updatedAt != other.updatedAt ? updatedAt > other.updatedAt : other.points.lexicographicallyPrecedes(points)
    }
}

private extension FarshoreCrop {
    /// Of two at the same moment the one that stands there counts, and of two that do the older one: what somebody has can be seen, and not what somebody else took.
    func isLater(than other: FarshoreCrop) -> Bool {
        if updatedAt != other.updatedAt { return updatedAt > other.updatedAt }
        if (pulledAt == nil) != (other.pulledAt == nil) { return pulledAt == nil }
        return plantedAt < other.plantedAt
    }
}

private extension FarshorePlacement {
    /// Where it is. A log in a shelter is exactly where that is, and no two shelters are in one place.
    var spot: SIMD2<Double> { SIMD2(x, z) }

    /// The order in which rows that share an id compete, for
    /// `WorldStore.collapsingDuplicates`.
    ///
    /// `createdAt` decides. Everything after it exists only so that two rows
    /// made at the same instant still have one answer, and the same one on
    /// every device — so it is all *content*, and nothing that belongs to a
    /// single store (fetch order, `persistentModelID`), because those differ
    /// from device to device and that is exactly what this must not do. Two rows
    /// equal in all of these are the same fire in the same place, so which
    /// copy is kept cannot be told apart.
    ///
    /// Not `authorID`: it is nil until slice 6, which owns what it means for
    /// two rows to disagree about who wrote them.
    func isOlder(than other: FarshorePlacement) -> Bool {
        (createdAt, updatedAt, x, z, yaw, kind)
            < (other.createdAt, other.updatedAt, other.x, other.z, other.yaw, other.kind)
    }

    /// The same for logs: see `WorldStore.logs`. Of two that nobody has moved the older one counts, as with the trees that they are of.
    func isLater(than other: FarshorePlacement) -> Bool {
        let isMoved = updatedAt != createdAt
        guard isMoved == (other.updatedAt != other.createdAt) else { return isMoved }
        return isMoved && updatedAt != other.updatedAt ? updatedAt > other.updatedAt : isOlder(than: other)
    }
}
