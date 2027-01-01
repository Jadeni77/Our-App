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
/// there".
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

    /// The same one, for somebody on another thread. It has a context of its own, and finds what has been saved by now.
    func beside() -> WorldStore { WorldStore(context: ModelContext(container)) }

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

    /// **One row per id: the one that counts** (`SharedRecord.counts`), which is the oldest of anything but a log or a trap.
    ///
    /// What sync does to a placement that two devices wrote before either had
    /// heard of the other — the spawn fire, whose id is derived so that they
    /// agree on it — is keep both rows, because `id` cannot be unique (see
    /// `FarshorePlacement.id`). Read as they are, one fire is two: it counts
    /// twice against the cap, and a put-out that tombstones one copy leaves
    /// the other burning.
    ///
    /// **Both devices must keep the same row**, because each does this alone,
    /// from the same rows, with no one to ask. So it is settled by what the rows
    /// say and never by anything local to one store, such as the order a fetch
    /// happened to return them in.
    ///
    /// **Only removes; never reorders.** What is left comes back in the order
    /// it was handed, so the oldest-first guarantee of `livePlacements` — the
    /// thing that makes `PlacementRules.homeFire` mean "your own camp" —
    /// still holds for the result.
    static func collapsingDuplicates<Row: SharedRow>(_ rows: [Row]) -> [Row] {
        var kept: [UUID: (row: Row, says: SharedRecord)] = [:]
        return rows.map { row in (row, says: row.shared) }.filter { row, says in
            if let held = kept[says.id], !says.counts(over: held.says) { return false }
            kept[says.id] = (row, says)
            return true
        }.filter { kept[$1.id]?.row === $0 }.map(\.0)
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
    public func place(kind: PlacementKind, x: Double, z: Double, yaw: Double = 0,
                      worldID: UUID, id: UUID = UUID(), for price: Stock = .none, now: Date) throws -> FarshorePlacement {
        let placement = FarshorePlacement(id: id, worldID: worldID, kind: kind, x: x, z: z, yaw: yaw,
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
    ///
    /// The other one may have done so already, and the news of that is here, but not on the island yet. Then it is their tree, and what they have burnt of it does not
    /// come back.
    public func fell(_ tree: FelledTree, worldID: UUID, now: Date) throws {
        let id = FarshorePlacement.treeID(tree.tree, worldID: worldID)
        var rows = [FarshorePlacement(id: id, worldID: worldID, kind: .felled, x: tree.mark.x, z: tree.mark.y, yaw: tree.way, createdAt: now)]
        for (n, log) in tree.logs.enumerated() {
            guard let log else { continue }
            rows.append(FarshorePlacement(id: FarshorePlacement.logID(n, of: id), worldID: worldID, kind: .log, x: log.x, z: log.z, yaw: log.yaw, createdAt: now))
        }
        try note(rows.map(\.shared))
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
        let kinds = [PlacementKind.log, .built].map(\.rawValue), ever = try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.worldID == worldID && kinds.contains($0.kind) }))
        let logs = Self.collapsingDuplicates(ever.filter { $0.deletedAt == nil }).filter { $0.placementKind == .log || !shelters.contains($0.spot) }
        let known = Dictionary(uniqueKeysWithValues: (rows + logs).map { ($0.id, $0) }), names = Set(ever.map(\.id))
        return trees.compactMap { tree in
            let id = FarshorePlacement.treeID(tree, worldID: worldID)
            guard let row = known[id] else { return nil }
            let its = (0..<FelledTree.mostLogs).map { FarshorePlacement.logID($0, of: id) }, many = its.lastIndex(where: names.contains).map { $0 + 1 } ?? 0
            return FelledTree(tree: tree, mark: SIMD2(row.x, row.z), way: row.yaw, logs: its.prefix(many).map { known[$0].map { .init(x: $0.x, z: $0.z, yaw: $0.yaw) } })
        }
    }

    /// One of its logs has been put down somewhere else. Nobody has heard of it as long as they had it on their
    /// shoulder: closed then, the island is opened again with it lying where they took it from.
    ///
    /// The same goes for one that they took out of a shelter: it is in there until it is somewhere else.
    ///
    /// `placementNotFound` if it is not to be had any more.
    public func move(_ log: LogName, to place: FelledTree.Log, worldID: UUID, now: Date) throws {
        let (rows, emptied) = try free(log, worldID), moved = Self.next(after: rows.map(\.updatedAt), now)
        for row in rows { (row.kind, row.x, row.z, row.yaw, row.updatedAt) = (PlacementKind.log.rawValue, place.x, place.z, place.yaw, moved) }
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
    private func logs(_ worldID: UUID) throws -> [FarshorePlacement] { Self.collapsingDuplicates(try livePlacements(worldID: worldID, of: [.log, .built])) }

    /// When something is changed that somebody changed before. **It is later than that, whatever this clock says:** the other phone has a clock of its own, and with one
    /// that is behind it nothing could ever be changed again that was changed there.
    private static func next(after dates: [Date], _ now: Date) -> Date { dates.max().map { max(now, $0 + 0.001) } ?? now }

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
        guard let row = Self.collapsingDuplicates(rows).first else { throw WorldStoreError.placementNotFound(id) }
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
        put(rows, log, into: shelter, Self.next(after: rows.map(\.updatedAt), now))
        tearDown(emptied, now: now)
        try commit()
        return id
    }

    /// Another log is part of that one.
    ///
    /// Which of its logs came first is all there is to say what each of them is in it. So the last one is the
    /// newest, whatever became of the clock in between.
    /// - Parameter isDone: whether nothing is missing from it with that one. Then they are at home there: see `sleep`.
    public func build(_ log: BuiltShelter.Log, into shelter: UUID, isDone: Bool = false, worldID: UUID, now: Date) throws {
        let (rows, emptied) = try free(log.name, worldID)
        guard let shelter = Self.collapsingDuplicates(try standing(shelter)).first else { return }
        put(rows, log, into: shelter, Self.next(after: (rows + (try built(into: shelter.spot, worldID))).map(\.updatedAt), now))
        // It may have come out of that very one.
        tearDown(emptied.filter { $0.id != shelter.id }, now: now)
        if isDone { try makeTheBed(in: shelter, now) }
        try commit()
    }

    /// Part of a shelter it is where that is. It has no place of its own in there: see `Shelter.part`.
    private func put(_ rows: [FarshorePlacement], _ log: BuiltShelter.Log, into shelter: FarshorePlacement, _ now: Date) {
        for row in rows { (row.kind, row.x, row.z, row.yaw, row.updatedAt) = (PlacementKind.built.rawValue, shelter.x, shelter.z, log.isThinUp ? 0 : .pi, now) }
    }

    /// All of them, oldest first, and which logs of those trees they are made of. One that another phone has taken the last log out of is none.
    public func shelters(among trees: some Sequence<Int>, worldID: UUID) throws -> [BuiltShelter] {
        let shelters = Self.collapsingDuplicates(try livePlacements(worldID: worldID, of: [.shelter]))
        guard !shelters.isEmpty else { return [] }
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
                                used: max(shelter.updatedAt, its.last?.updatedAt ?? .distantPast))
        }.filter { !$0.logs.isEmpty }
    }

    /// They have slept in that one, or finished it, and are at home there from now on: see `Home`. The other one may be at home somewhere else, and so that stays on this
    /// phone.
    public func sleep(in shelter: UUID, worldID: UUID, now: Date) throws {
        guard let shelter = Self.collapsingDuplicates(try standing(shelter)).first else { return }
        try makeTheBed(in: shelter, now)
        try commit()
    }
    private func makeTheBed(in shelter: FarshorePlacement, _ now: Date) throws {
        let world = shelter.worldID, id = FarshorePlacement.bedID(worldID: world), beds = try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id }))
        if beds.isEmpty { context.insert(FarshorePlacement(id: id, worldID: world, kind: .bed, x: shelter.x, z: shelter.z, yaw: shelter.yaw, createdAt: now)) }
        for bed in beds { (bed.x, bed.z, bed.yaw, bed.updatedAt) = (shelter.x, shelter.z, shelter.yaw, now) }
    }

    /// Which shelter that is, if it still stands.
    public func bed(worldID: UUID) throws -> UUID? {
        guard let bed = try livePlacements(worldID: worldID, of: [.bed]).first else { return nil }
        return try livePlacements(worldID: worldID, of: [.shelter]).first { $0.spot == bed.spot }?.id
    }

    // MARK: - Racks

    /// They have built one there, and it has cost what one costs.
    public func build(rackAt place: Rack.Place, worldID: UUID, now: Date) throws -> UUID {
        try self.place(kind: .rack, x: place.x, z: place.z, yaw: place.yaw, worldID: worldID, for: RackRules.price, now: now).id
    }

    /// All of them, oldest first, and what is in them. One that somebody has taken down while somebody else was putting something into it stands for as long as there is
    /// anything in it.
    ///
    /// - Parameter phone: whoever asks. What others have put in is new there until they have looked: see `look`.
    public func racks(worldID: UUID, for phone: UUID? = nil) throws -> [Rack] {
        let word = PlacementKind.rack.rawValue, rows = Self.collapsingDuplicates(try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.worldID == worldID && $0.kind == word })))
        guard !rows.isEmpty else { return [] }
        let held = try held(worldID), new = try phone.map { try unseen(on: $0, worldID) } ?? [:]
        return rows.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.compactMap { row -> Rack? in
            let holds = (held[row.id] ?? .none).atLeastNothing
            guard row.deletedAt == nil || holds != .none else { return nil }
            var rack = Rack(id: row.id, place: Rack.Place(x: row.x, z: row.z, yaw: row.yaw), holds: holds)
            for supply in Supply.allCases { rack.new[supply] = min((new[row.id] ?? .none)[supply], holds[supply]) }
            return rack
        }
    }

    /// So much of what they carry is in there now. **It and what is gone from their back are one save,** and so it is when they take something out.
    ///
    /// Two people can each have taken the last of something while they were out of touch, and then there is less than nothing of it. Whoever puts some in next writes that
    /// off, or they would put three sticks in and see two.
    public func put(_ stock: Stock, into rack: UUID, by phone: UUID, worldID: UUID, now: Date) throws {
        for supply in Supply.allCases where stock[supply] > 0 {
            let row = try tally(supply, rack, phone, worldID), all = try tallies(worldID).filter { $0.rackID == rack && $0.kind == supply.rawValue }
            if Self.left(all) < 0 { row.writtenOff = all.reduce(0) { $0 + $1.took - $1.put } }
            row.put += stock[supply]
            row.seen = row.put - row.took
        }
        write(spent: stock, worldID: worldID, now: now)
        try commit()
    }
    /// - Returns: what they have got. There can be less of it than they believe: somebody has taken some on another phone, and that is not to be seen here yet.
    @discardableResult public func take(_ stock: Stock, outOf rack: UUID, by phone: UUID, worldID: UUID, now: Date) throws -> Stock {
        let held = try held(worldID)[rack] ?? .none, taken = Supply.allCases.reduce(into: Stock.none) { $0[$1] = min(stock[$1], max(held[$1], 0)) }
        for supply in Supply.allCases where taken[supply] > 0 { try tally(supply, rack, phone, worldID).took += taken[supply] }
        write(gathered: taken, worldID: worldID, now: now)
        try commit()
        return taken
    }

    /// - Returns: whether it is down. It is not if there is something in it, also if that has come from the other phone and nobody has seen it here yet.
    public func takeDown(rack: UUID, givingBack stock: Stock, worldID: UUID, now: Date) throws -> Bool {
        guard try racks(worldID: worldID).first(where: { $0.id == rack })?.holds == Stock.none, let row = try standing(rack).first else { return false }
        try remove(row, givingBack: stock, now: now)
        return true
    }

    /// Somebody has looked into that one on this phone. Nothing that is in there now is new to them any more.
    public func look(into rack: UUID, worldID: UUID) throws {
        for row in try context.fetch(FetchDescriptor<FarshoreTally>(predicate: #Predicate { $0.worldID == worldID && $0.rackID == rack })) { row.seen = row.put - row.took }
        try commit()
    }

    private func tallies(_ worldID: UUID) throws -> [FarshoreTally] {
        Self.collapsingDuplicates(try context.fetch(FetchDescriptor<FarshoreTally>(predicate: #Predicate { $0.worldID == worldID })))
    }

    /// What everybody has put into each of them, less what everybody has taken out. That can be less than nothing.
    private func held(_ worldID: UUID) throws -> [UUID: Stock] {
        try Dictionary(grouping: tallies(worldID), by: \.rackID).mapValues { rows in
            Supply.allCases.reduce(into: .none) { held, supply in held[supply] = Self.left(rows.filter { $0.kind == supply.rawValue }) }
        }
    }
    /// And that for one kind of thing in one of them.
    private static func left(_ rows: [FarshoreTally]) -> Int { rows.reduce(rows.map(\.writtenOff).max() ?? 0) { $0 + $1.put - $1.took } }

    /// What everybody but that phone has put into each of them since somebody looked. Whoever has taken all of theirs out again has left nothing.
    private func unseen(on phone: UUID, _ worldID: UUID) throws -> [UUID: Stock] {
        try tallies(worldID).reduce(into: [:]) { unseen, row in
            guard let supply = Supply(rawValue: row.kind), row.id != FarshoreTally.derivedID(rack: row.rackID, phone: phone, supply) else { return }
            unseen[row.rackID, default: .none][supply] += max(row.put - row.took - row.seen, 0)
        }
    }

    /// Where that phone writes down what it does with that. Not saved yet.
    private func tally(_ supply: Supply, _ rack: UUID, _ phone: UUID, _ worldID: UUID) throws -> FarshoreTally {
        let id = FarshoreTally.derivedID(rack: rack, phone: phone, supply)
        if let row = Self.collapsingDuplicates(try context.fetch(FetchDescriptor<FarshoreTally>(predicate: #Predicate { $0.id == id }))).first { return row }
        let row = FarshoreTally(id: id, worldID: worldID, rackID: rack, kind: supply.rawValue)
        context.insert(row)
        return row
    }

    // MARK: - Traps

    /// They have set one up there, and it has cost what one costs.
    public func set(trapAt place: Trap.Place, worldID: UUID, now: Date) throws -> UUID {
        try self.place(kind: .trap, x: place.x, z: place.z, yaw: place.yaw, worldID: worldID, for: TrapRules.price, now: now).id
    }

    /// All of them, oldest first.
    public func traps(worldID: UUID) throws -> [Trap] {
        Self.collapsingDuplicates(try livePlacements(worldID: worldID, of: [.trap, .sprung])).map { row in
            Trap(id: row.id, place: Trap.Place(x: row.x, z: row.z, yaw: row.yaw), since: row.updatedAt, isShut: row.placementKind == .sprung)
        }
    }

    /// There has been a hare in that one since then. **Both phones write that down,** each by itself, and the same. If somebody was at it later than that nothing is written: they
    /// have taken that hare out on the other phone, and that is not to be seen here yet.
    public func shut(trap id: UUID, since: Date, worldID: UUID) throws {
        let rows = try standing(id)
        guard let row = Self.collapsingDuplicates(rows).first, row.placementKind == .trap, row.updatedAt < since else { return }
        for row in rows { (row.kind, row.updatedAt) = (PlacementKind.sprung.rawValue, since) }
        try commit()
    }

    /// They have taken it out. That much meat is theirs, and the trap is set again, in one and the same save.
    ///
    /// **Whoever sees one in there gets it.** The other one may have had it already, out of touch or a moment ago. Then both of them have the meat.
    public func empty(trap id: UUID, for meat: Stock, worldID: UUID, now: Date) throws {
        let rows = try standing(id), since = Self.next(after: rows.map(\.updatedAt), now)
        for row in rows { (row.kind, row.updatedAt) = (PlacementKind.trap.rawValue, since) }
        write(gathered: meat, worldID: worldID, now: now)
        try commit()
    }

    /// - Returns: whether it is down. It is not if there is a hare in it, also if that has come from the other phone and nobody has seen it here yet.
    public func takeDown(trap id: UUID, givingBack stock: Stock, worldID: UUID, now: Date) throws -> Bool {
        guard let row = Self.collapsingDuplicates(try standing(id)).first, row.placementKind == .trap else { return false }
        try remove(row, givingBack: stock, now: now)
        return true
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
            let later = Self.next(after: rows.map(\.updatedAt), now)
            for row in rows { (row.points, row.updatedAt) = (FarshoreTerrainEdit.points(of: plot), later) }
        }
        try commit()
    }

    /// All that has been done to the ground. A record that makes no sense counts for nothing: the ground there is as the island was made.
    /// - Parameter far: how many square metres the island is long each way.
    public func earth(worldID: UUID, within far: Int) throws -> Earthwork {
        var latest: [CellIndex: (row: FarshoreTerrainEdit, plot: Earthwork.Plot)] = [:]
        for row in try context.fetch(FetchDescriptor<FarshoreTerrainEdit>(predicate: #Predicate { $0.worldID == worldID })) {
            let cell = CellIndex(x: row.cellX, z: row.cellZ)
            guard let plot = row.plot, min(cell.x, cell.z) >= 0, max(cell.x, cell.z) < far, latest[cell].map({ row.shared.counts(over: $0.row.shared) }) != false else { continue }
            latest[cell] = (row, plot)
        }
        return Earthwork(latest.mapValues(\.plot))
    }

    // MARK: - What is planted

    /// One of those is in the ground there, and what they put in is gone. One save: there is no plant for nothing, and nobody loses anything for no plant.
    ///
    /// - Returns: that one. If there was another one by a clock that is ahead of this it goes by a moment after that one: of two in one place the newer one counts. It
    ///   grows from now on all the same.
    @discardableResult
    public func plant(_ crop: Crop, worldID: UUID, now: Date) throws -> Crop {
        let rows = try self.rows(of: crop.cell, worldID: worldID)
        // More than a second, so that what comes of it is not taken for the harvest of the other one: see `FarshoreGather.harvestID`.
        let crop = Crop(crop.cell, plantedAt: max(crop.plantedAt, rows.map { $0.plantedAt + 2 }.max() ?? crop.plantedAt), since: crop.since)
        if rows.isEmpty { context.insert(FarshoreCrop(worldID: worldID, crop: crop)) }
        // Whatever was there before is over with that.
        for row in rows { (row.kind, row.plantedAt, row.pulledAt, row.updatedAt) = (Supply.root.rawValue, crop.plantedAt, nil, crop.since) }
        write(spent: CropRules.price, worldID: worldID, now: now)
        try commit()
        return crop
    }

    /// And that one is out of it again, for so much. The same if two phones both do it: what comes of it is counted once. If the other one has planted another one there in
    /// the meantime that stays where it is.
    public func pullUp(_ crop: Crop, for stock: Stock, worldID: UUID, now: Date) throws {
        for row in try rows(of: crop.cell, worldID: worldID) where row.plantedAt == crop.plantedAt && row.pulledAt == nil { (row.pulledAt, row.updatedAt) = (now, now) }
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
            guard row.kind == Supply.root.rawValue, min(cell.x, cell.z) >= 0, max(cell.x, cell.z) < far, latest[cell].map({ row.shared.counts(over: $0.shared) }) != false else { continue }
            latest[cell] = row
        }
        return latest.filter { $0.value.pulledAt == nil }.map { Crop($0.key, plantedAt: $0.value.plantedAt, since: $0.value.updatedAt) }.sorted { ($0.cell.x, $0.cell.z) < ($1.cell.x, $1.cell.z) }
    }

    private func rows(of cell: CellIndex, worldID: UUID) throws -> [FarshoreCrop] {
        let id = FarshoreCrop.derivedID(of: cell, worldID: worldID)
        return try context.fetch(FetchDescriptor<FarshoreCrop>(predicate: #Predicate { $0.id == id }))
    }

    // MARK: - What both of them have

    /// Everything on the island that both of them have, each thing once: what was put down, what was taken down, what somebody has done to the ground, what is planted, and
    /// what is in the racks.
    ///
    /// **What somebody carries is not in that,** nor what they have made, or eaten, or where they sleep. With one sack for two the sticks would be gone from somebody's back.
    func shared(worldID: UUID) throws -> [SharedRecord] {
        var counting: [UUID: SharedRecord] = [:]
        func add(_ record: SharedRecord) { if counting[record.id].map(record.counts) != false { counting[record.id] = record } }
        let words = PlacementKind.shared.map(\.rawValue)
        for row in try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.worldID == worldID && words.contains($0.kind) })) { add(row.shared) }
        for row in try context.fetch(FetchDescriptor<FarshoreTerrainEdit>(predicate: #Predicate { $0.worldID == worldID })) { add(row.shared) }
        for row in try context.fetch(FetchDescriptor<FarshoreCrop>(predicate: #Predicate { $0.worldID == worldID })) { add(row.shared) }
        for row in try context.fetch(FetchDescriptor<FarshoreTally>(predicate: #Predicate { $0.worldID == worldID })) { add(row.shared) }
        return counting.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// News from the other phone. Whatever of it counts is how it is here as well from now on. One save for all of it: if that fails nothing of it has arrived.
    /// - Returns: whether anything is different.
    @discardableResult
    func take(in news: [SharedRecord]) throws -> Bool {
        guard try note(news) else { return false }
        try commit()
        return true
    }

    /// Not saved yet. Every copy that there is of something says the same afterwards.
    @discardableResult
    private func note(_ records: [SharedRecord]) throws -> Bool {
        let ids = records.map(\.id)
        var known: [UUID: [any SharedRow]] = [:]
        for row in try context.fetch(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { ids.contains($0.id) })) { known[row.id, default: []].append(row) }
        for row in try context.fetch(FetchDescriptor<FarshoreTerrainEdit>(predicate: #Predicate { ids.contains($0.id) })) { known[row.id, default: []].append(row) }
        for row in try context.fetch(FetchDescriptor<FarshoreCrop>(predicate: #Predicate { ids.contains($0.id) })) { known[row.id, default: []].append(row) }
        for row in try context.fetch(FetchDescriptor<FarshoreTally>(predicate: #Predicate { ids.contains($0.id) })) { known[row.id, default: []].append(row) }
        // The same thing twice among the news is one thing.
        var counting: [UUID: SharedRecord] = [:], isNew = false
        for record in records where counting[record.id].map(record.counts) != false { counting[record.id] = record }
        for record in counting.values {
            guard let rows = known[record.id] else {
                guard let row = record.row else { continue }
                context.insert(row)
                isNew = true
                continue
            }
            let counts = rows.map(\.shared).reduce(record) { $1.counts(over: $0) ? $1 : $0 }
            for row in rows where row.shared != counts {
                row.say(counts)
                isNew = true
            }
        }
        return isNew
    }

    /// The fire that everybody finds at the landing, unless there is one burning. It is the first one again, or, once that was put out, the next one:
    /// see `FarshorePlacement.spawnFireID`.
    func lightTheFirstFire(at landing: SIMD2<Double>, worldID: UUID, now: Date) throws {
        guard try livePlacements(worldID: worldID, of: [.campfire]).isEmpty else { return }
        var gone = 0, id = FarshorePlacement.spawnFireID(worldID: worldID)
        while try context.fetchCount(FetchDescriptor<FarshorePlacement>(predicate: #Predicate { $0.id == id })) > 0 {
            gone += 1
            id = FarshorePlacement.spawnFireID(worldID: worldID, after: gone)
        }
        try place(kind: .campfire, x: landing.x, z: landing.y, worldID: worldID, id: id, now: now)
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

private extension FarshorePlacement {
    /// Where it is. A log in a shelter is exactly where that is, and no two shelters are in one place.
    var spot: SIMD2<Double> { SIMD2(x, z) }
}
