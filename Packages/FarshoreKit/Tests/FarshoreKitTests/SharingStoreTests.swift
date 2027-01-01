import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What the store hands on to the other phone, and what it makes of what comes from there.
struct SharingStoreTests {
    private static let now = Date(timeIntervalSinceReferenceDate: 820_000_000), all = 0..<1_000
    private static let world = FarshoreWorld.derivedID(islandAsset: IslandDefinition.farshore02.assetName)
    private static let place = Shelter.Place(x: 244.3, z: 266.1, yaw: 2.4), cell = CellIndex(x: 255, z: 262)
    private static let tree = FelledTree(tree: 7, mark: SIMD2(30, 31), way: 0.8, logs: [.init(x: 31, z: 34, yaw: 0.2), .init(x: 32, z: 34, yaw: 0.3), .init(x: 34, z: 34, yaw: 0.4)])
    private static func log(_ n: Int, isThinUp: Bool = false) -> BuiltShelter.Log { BuiltShelter.Log(name: LogName(tree: 7, n: n), isThinUp: isThinUp) }

    private func phone() throws -> Phone { try Phone(world: Self.world) }

    /// Somebody has done everything there that can be done.
    private func livedOn() throws -> Phone {
        let phone = try phone(), store = phone.store, world = Self.world
        try store.gather(Stock(wood: 9, stone: 9, root: 4), worldID: world, now: Self.now)
        try store.place(kind: .campfire, x: 240, z: 262, worldID: world, now: Self.now + 1)
        try store.remove(try store.place(kind: .campfire, x: 230, z: 250, worldID: world, for: Stock(wood: 4, stone: 5), now: Self.now + 2), givingBack: Stock(stone: 5), now: Self.now + 3)
        try store.make(.axe, for: Stock(wood: 1, stone: 1), worldID: world, now: Self.now + 4)
        try store.fell(Self.tree, worldID: world, now: Self.now + 5)
        let id = try store.begin(Self.place, with: Self.log(1), worldID: world, now: Self.now + 6)
        try store.build(Self.log(0, isThinUp: true), into: id, worldID: world, now: Self.now + 7)
        try store.sleep(in: id, worldID: world, now: Self.now + 8)
        try store.burn(LogName(tree: 7, n: 2), worldID: world, now: Self.now + 9)
        try store.dig(phone.hole(0.4, at: Self.cell), at: [Self.cell], worldID: world, now: Self.now + 10)
        for (n, x) in [250, 251].enumerated() { try store.plant(Crop(CellIndex(x: x, z: 260), plantedAt: Self.now + 11 + Double(n)), worldID: world, now: Self.now + 11 + Double(n)) }
        try store.pullUp(Crop(CellIndex(x: 250, z: 260), plantedAt: Self.now + 11), for: Stock(root: 3), worldID: world, now: Self.now + 200_000)
        try store.take(Stock(meat: 4), ofDeer: 3, worldID: world, now: Self.now + 14)
        let rack = try store.build(rackAt: Rack.Place(x: 242, z: 259, yaw: 0.6), worldID: world, now: Self.now + 15)
        try store.put(Stock(wood: 1, meat: 3), into: rack, by: phone.name, worldID: world, now: Self.now + 16)
        try store.take(Stock(meat: 1), outOf: rack, by: phone.name, worldID: world, now: Self.now + 17)
        for (x, after) in [(284.0, 18.0), (224, 19)] { try store.shut(trap: try store.set(trapAt: Trap.Place(x: x, z: 266, yaw: 1.1), worldID: world, now: Self.now + after), since: Self.now + 620, worldID: world) }
        try store.empty(trap: try #require(try store.traps(worldID: world).first { $0.place.x == 224 }).id, for: Stock(meat: 2), worldID: world, now: Self.now + 700)
        return phone
    }

    /// **What is on the island belongs to both of them, and what is on somebody to them.** A sack for two would lose somebody's sticks off their back.
    @Test func whatIsOnTheIslandTravelsAndWhatIsOnThemDoesNot() throws {
        let phone = try livedOn(), sent = try phone.store.shared(worldID: Self.world)
        let kinds = sent.map { record -> String in
            switch record.content {
            case .placement(let it): return it.kind + (it.deletedAt == nil ? "" : ", gone")
            case .ground: return "ground"
            case .crop(let it): return it.kind + (it.pulledAt == nil ? "" : ", gone")
            case .tally(let it): return "\(it.kind): \(it.put) in, \(it.took) out"
            case .member: return "member"
            }
        }
        #expect(kinds.sorted() == ["built", "built", "campfire", "campfire, gone", "felled", "ground", "log, gone", "meat: 3 in, 1 out", "rack", "shelter", "sprung", "sweetpotato", "sweetpotato, gone", "trap", "wood: 1 in, 0 out"])
        #expect(Set(sent.map(\.id)).count == sent.count && sent.allSatisfy { $0.worldID == Self.world })
        #expect(try phone.store.shared(worldID: UUID()).isEmpty, "each island has its own")
    }

    /// **And the other phone has the same island then,** with everything in the same place and in the same order. Their sack is what it was, and nobody has made them an axe.
    @Test func whoeverTakesItAllInHasTheSameIsland() throws {
        let one = try livedOn(), two = try phone(), sent = try one.store.shared(worldID: Self.world)
        #expect(try two.store.take(in: sent.shuffled()))
        #expect(try two.sees() == one.sees())
        #expect(try two.sees().shelters.map(\.logs) == [[Self.log(1), Self.log(0, isThinUp: true)]])
        #expect(try two.sees().fires.count == 1 && two.sees().crops.count == 1 && two.sees().felled.map(\.logs) == [[nil, nil, nil]])
        #expect(try two.sees().racks.map(\.holds) == [Stock(wood: 1, meat: 2)])
        #expect(try two.sees().traps.map { $0.isShut ? Self.now + 620 == $0.since : Self.now + 700 == $0.since } == [true, true] && Set(two.sees().traps.map(\.isShut)).count == 2)
        #expect(try two.store.stock(worldID: Self.world) == .none && two.store.tools(worldID: Self.world).isEmpty && two.store.takenDeer(worldID: Self.world).isEmpty)
        #expect(try Set(two.store.shared(worldID: Self.world).map(\.print)) == Set(sent.map(\.print)), "to the last bit")
        // They have not slept there.
        #expect(try one.store.bed(worldID: Self.world) != nil && two.store.bed(worldID: Self.world) == nil)
    }

    /// Whoever has it already has nothing to do. The loop asks only what is different if there is anything.
    @Test func whatIsKnownAlreadyChangesNothing() throws {
        let one = try livedOn(), two = try phone(), sent = try one.store.shared(worldID: Self.world), saved = one.saves()
        #expect(try !one.store.take(in: sent) && saved.count == 0)
        for record in sent { #expect(try two.store.take(in: [record])) }
        #expect(try !two.store.take(in: sent + sent.reversed()))
        #expect(try !two.store.take(in: []))
        #expect(try two.rows() == sent.count)
    }

    /// One save for all of it, and that is what makes it safe to say that it has arrived.
    @Test func whatCannotBeWrittenDownHasNotArrived() throws {
        let full = try UnwritableStore(fireAtX: 40, z: 40), before = try full.store.shared(worldID: full.worldID), sent = try livedOn().store.shared(worldID: Self.world)
        #expect(full.worldID == Self.world)
        for _ in 0..<2 { #expect(throws: (any Error).self) { try full.store.take(in: sent) } }
        #expect(try full.store.shared(worldID: full.worldID) == before)
        let two = try phone(), saved = two.saves()
        try two.store.take(in: sent)
        #expect(saved.count == 1)
    }

    /// Every copy that there is of something says the same afterwards.
    @Test func everyCopySaysSo() throws {
        let one = try phone(), two = try phone(), id = UUID()
        for (phone, later) in [(one, 5.0), (one, 0), (two, 9)] { try phone.store.place(kind: .campfire, x: 1 + later, z: 2, worldID: Self.world, id: id, now: Self.now + later) }
        let fire = try #require(try two.store.livePlacements(worldID: Self.world).first)
        try two.store.remove(fire, now: Self.now + 20)
        #expect(try one.sees().fires.map(\.x) == [1])
        #expect(try one.store.take(in: two.store.shared(worldID: Self.world)))
        #expect(try one.sees().fires.isEmpty)
        #expect(try one.store.shared(worldID: Self.world) == two.store.shared(worldID: Self.world))
    }

    /// Two copies of one thing are one thing, and it is the one that counts: when they are told, and when they are heard of together. Which of them comes first is up to nobody.
    @Test(arguments: [[0.0, 5], [5, 0]]) func twoCopiesAreOneThing(_ order: [Double]) throws {
        let phones = try [phone(), phone(), phone()], id = UUID()
        for later in order {
            for phone in [phones[0], later == 0 ? phones[1] : phones[2]] { try phone.store.place(kind: .campfire, x: 1 + later, z: 2, worldID: Self.world, id: id, now: Self.now + later) }
        }
        let older = try phones[1].store.shared(worldID: Self.world), newer = try phones[2].store.shared(worldID: Self.world), heard = try phone()
        #expect(older.count == 1 && newer.count == 1 && older != newer)
        #expect(try phones[0].store.shared(worldID: Self.world) == older)
        try heard.store.take(in: order[0] == 0 ? older + newer : newer + older)
        #expect(try heard.store.shared(worldID: Self.world) == older && heard.rows() == 1)
    }

    // MARK: - Two clocks

    /// **Whoever changes something that they have seen is later than what they saw,** whatever their clock says. The clock of the first phone is a day ahead here. Otherwise
    /// the other one would put a log down, or fill a hole, and a moment later it would be as it was.
    @Test(arguments: [0.0, -86_400]) func aClockThatIsBehindTakesNothingBack(_ behind: Double) throws {
        let one = try phone(), two = try phone(), world = Self.world, name = LogName(tree: 7, n: 0), later = Self.now + behind
        try one.store.fell(Self.tree, worldID: world, now: Self.now)
        try one.store.move(name, to: .init(x: 1, z: 2, yaw: 0), worldID: world, now: Self.now + 1)
        try one.store.dig(one.hole(0.4, at: Self.cell), at: [Self.cell], worldID: world, now: Self.now + 2)
        let crop = Crop(CellIndex(x: 250, z: 260), plantedAt: Self.now + 3)
        try one.store.plant(crop, worldID: world, now: crop.plantedAt)
        func exchange() throws {
            try two.store.take(in: one.store.shared(worldID: world))
            try one.store.take(in: two.store.shared(worldID: world))
            #expect(try one.sees() == two.sees())
        }
        try exchange()

        try two.store.move(name, to: .init(x: 5, z: 6, yaw: 0), worldID: world, now: later + 10)
        try two.store.dig(two.hole(0.7, at: Self.cell), at: [Self.cell], worldID: world, now: later + 11)
        try two.store.pullUp(crop, for: Stock(root: 1), worldID: world, now: later + 12)
        let planted = try two.store.plant(Crop(crop.cell, plantedAt: later + 14), worldID: world, now: later + 14)
        #expect(planted.plantedAt > crop.plantedAt && planted.plantedAt >= later + 14)
        try exchange()
        #expect(try one.sees().felled.first?.logs.first == .init(x: 5, z: 6, yaw: 0))
        #expect(try one.sees().earth == two.hole(0.7, at: Self.cell))
        #expect(try one.sees().crops == [planted])
        // What comes of it is another harvest than the one before.
        #expect(FarshoreGather.harvestID(from: world, plantedAt: planted.plantedAt) != FarshoreGather.harvestID(from: world, plantedAt: crop.plantedAt))

        let id = try two.store.begin(Self.place, with: Self.log(0), worldID: world, now: later + 20)
        try exchange()
        for (phone, n) in [(one, 1), (two, 2)] {
            try phone.store.build(Self.log(n), into: id, worldID: world, now: phone === one ? Self.now + 30 : later + 31)
            try exchange()
        }
        #expect(try one.sees().shelters.map(\.logs) == [[0, 1, 2].map { Self.log($0) }])
        try two.store.move(LogName(tree: 7, n: 2), to: .init(x: 8, z: 9, yaw: 0), worldID: world, now: later + 40)
        try exchange()
        #expect(try one.sees().shelters.map(\.logs) == [[0, 1].map { Self.log($0) }])
        // By that clock somebody can also have moved it long after everything that is in there.
        try one.store.move(LogName(tree: 7, n: 2), to: .init(x: 3, z: 4, yaw: 0), worldID: world, now: Self.now + 100_000)
        try exchange()
        try two.store.build(Self.log(2), into: id, worldID: world, now: later + 50)
        try exchange()
        #expect(try one.sees().shelters.map(\.logs) == [[0, 1, 2].map { Self.log($0) }])
    }

    /// The other one has pulled it up in the meantime and planted another one. Theirs stays where it is.
    @Test func nobodyPullsUpWhatTheyHaveNotSeen() throws {
        let phone = try phone(), old = Crop(Self.cell, plantedAt: Self.now), new = Crop(Self.cell, plantedAt: Self.now + 200_000)
        for crop in [old, new] { try phone.store.plant(crop, worldID: Self.world, now: crop.plantedAt) }
        try phone.store.pullUp(old, for: Stock(root: 3), worldID: Self.world, now: Self.now + 200_100)
        #expect(try phone.sees().crops == [new])
        try phone.store.pullUp(new, for: Stock(root: 3), worldID: Self.world, now: Self.now + 400_000)
        #expect(try phone.sees().crops.isEmpty)
        // And what is out of the ground already has been out since somebody pulled it up first.
        let told = try phone.store.shared(worldID: Self.world)
        try phone.store.pullUp(new, for: Stock(root: 3), worldID: Self.world, now: Self.now + 400_005)
        #expect(try phone.store.shared(worldID: Self.world) == told)
    }

    /// **How many logs there were in a tree is known for good,** whatever has become of them. What is left of it looks as it does because of that.
    @Test func itStaysATreeOfThree() throws {
        let phone = try phone(), name = { LogName(tree: 7, n: $0) }
        try phone.store.fell(Self.tree, worldID: Self.world, now: Self.now)
        try phone.store.burn(name(2), worldID: Self.world, now: Self.now + 1)
        #expect(try phone.sees().felled.map(\.logs) == [[Self.tree.logs[0], Self.tree.logs[1], nil]])
        _ = try phone.store.begin(Self.place, with: Self.log(1), worldID: Self.world, now: Self.now + 2)
        #expect(try phone.sees().felled.map(\.logs) == [[Self.tree.logs[0], nil, nil]])
        try phone.store.burn(name(0), worldID: Self.world, now: Self.now + 3)
        #expect(try phone.sees().felled.map(\.logs) == [[nil, nil, nil]])
    }

    /// The other one has cut down that tree already, and has burnt a log of it. It is their tree then, and that log does not come back.
    @Test func aTreeThatIsDownAlreadyIsNotCutDownAgain() throws {
        let one = try phone(), two = try phone(), other = FelledTree(tree: 7, mark: SIMD2(30, 31), way: -2, logs: [.init(x: 21, z: 24, yaw: 1), .init(x: 22, z: 24, yaw: 1)])
        try one.store.fell(Self.tree, worldID: Self.world, now: Self.now)
        try one.store.burn(LogName(tree: 7, n: 0), worldID: Self.world, now: Self.now + 5)
        try two.store.take(in: one.store.shared(worldID: Self.world))
        try two.store.fell(other, worldID: Self.world, now: Self.now + 60)
        #expect(try two.sees() == one.sees())
        #expect(try two.sees().felled.map(\.logs) == [[nil, Self.tree.logs[1], Self.tree.logs[2]]])
    }

    // MARK: - The first fire

    /// **There is always one to wake up at.** Each of them puts out one of the last two while they are out of touch, and both light the same one again: there is one, and not two.
    @Test func whenEveryFireIsOutBothLightTheSameOneAgain() throws {
        let one = try phone(), two = try phone(), landing = SIMD2(240.0, 262)
        var ids: Set<UUID> = []
        for round in 0..<3 {
            let now = Self.now + 1_000 * Double(round)
            try one.store.lightTheFirstFire(at: landing, worldID: Self.world, now: now)
            try two.store.lightTheFirstFire(at: landing, worldID: Self.world, now: now + 5)
            #expect(try one.store.take(in: two.store.shared(worldID: Self.world)) == false, "it is theirs, and older")
            try two.store.take(in: one.store.shared(worldID: Self.world))
            let fires = try two.sees().fires
            #expect(try fires.count == 1 && fires == one.sees().fires && fires.map(\.x) == [landing.x] && fires.map(\.z) == [landing.y])
            ids.insert(fires[0].id)
            // While one burns there is no need of another one.
            try one.store.lightTheFirstFire(at: landing, worldID: Self.world, now: now + 6)
            #expect(try one.sees().fires == fires)
            for phone in [one, two] { try phone.store.remove(try #require(try phone.store.livePlacements(worldID: Self.world, of: [.campfire]).first), now: now + 20) }
            #expect(try one.sees().fires.isEmpty && two.sees().fires.isEmpty)
        }
        #expect(ids.count == 3)
        #expect(ids.contains(FarshorePlacement.spawnFireID(worldID: Self.world)))
        #expect(FarshorePlacement.spawnFireID(worldID: Self.world, after: 0) == FarshorePlacement.spawnFireID(worldID: Self.world))
        // By another implementation: Python's uuid5 of that world's id and "/1", in the namespace of the first fire.
        #expect(FarshorePlacement.spawnFireID(worldID: UUID(uuidString: "157BC339-F56B-5B46-82D1-01BB3CBED99D")!, after: 1).uuidString == "0349BDDA-1F46-5B74-8890-8536D1BE839A")
    }

    // MARK: - Where they sleep

    /// It is theirs alone, and it is there tomorrow. The shelter itself says nothing of it: that is as much the other one's.
    @Test func whereTheySleepIsKeptOnThisPhone() throws {
        let phone = try phone(), store = phone.store, world = Self.world, other = Shelter.Place(x: 100, z: 90, yaw: 0)
        try store.fell(Self.tree, worldID: world, now: Self.now)
        let ids = try [store.begin(Self.place, with: Self.log(0), worldID: world, now: Self.now + 1), store.begin(other, with: Self.log(1), worldID: world, now: Self.now + 2)]
        #expect(try store.bed(worldID: world) == nil)
        let before = try store.shared(worldID: world)
        for id in [ids[0], ids[1], ids[0]] {
            try store.sleep(in: id, worldID: world, now: Self.now - 900)
            #expect(try phone.again().bed(worldID: world) == id)
        }
        #expect(try store.shared(worldID: world) == before)
        #expect(try store.bed(worldID: UUID()) == nil)
        #expect(throws: WorldStoreError.self) { try store.sleep(in: UUID(), worldID: world, now: Self.now) }
        // With the last log that it takes they are at home there as well.
        for isDone in [false, true] {
            try store.build(Self.log(2), into: ids[1], isDone: isDone, worldID: world, now: Self.now + 4)
            #expect(try store.bed(worldID: world) == ids[isDone ? 1 : 0])
        }
        try store.sleep(in: ids[0], worldID: world, now: Self.now + 4)
        // Somebody has taken it apart. There is nothing left to sleep in.
        try store.move(LogName(tree: 7, n: 0), to: .init(x: 1, z: 2, yaw: 0), worldID: world, now: Self.now + 5)
        #expect(try store.bed(worldID: world) == nil)
    }

    // MARK: - Out of touch

    /// **Three phones, and whatever anybody does on them.** Now and then one of them hears something of what another one has done, in any order, and often only half of it. Once
    /// everybody has heard everything it is the same island on all of them, and nothing is there that somebody has taken down. Their clocks are minutes apart.
    @Test(arguments: 0..<24) func howeverTheyDriftApartTheyComeTogetherAgain(_ seed: Int) throws {
        var chance = Chance(seed: seed + 900)
        let phones = try (0..<3).map { _ in try phone() }, ahead = (0..<3).map { _ in Double.random(in: -300...300, using: &chance) }
        var clock = Self.now, down: Set<UUID> = [], done: [String: Int] = [:]
        try phones[0].begin(at: clock)
        for i in 1...2 { try phones[i].store.take(in: phones[0].store.shared(worldID: Self.world)) }
        for _ in 0..<70 {
            clock += Double.random(in: 0.2...40, using: &chance)
            let i = Int.random(in: 0..<3, using: &chance)
            if Int.random(in: 0..<5, using: &chance) == 0 {
                let news = try phones[(i + 1) % 3].store.shared(worldID: Self.world).shuffled(using: &chance)
                try phones[i].store.take(in: Array(news.prefix(Int.random(in: 0...max(1, news.count), using: &chance))))
            } else {
                done[try phones[i].doSomething(at: clock + ahead[i], &chance), default: 0] += 1
            }
            for record in try phones[i].store.shared(worldID: Self.world) { if case .placement(let it) = record.content, it.deletedAt != nil { down.insert(record.id) } }
            #expect(try phones[i].isOfOneMind())
        }
        for _ in 0..<2 { for i in 0..<3 { for j in 0..<3 where i != j { try phones[i].store.take(in: phones[j].store.shared(worldID: Self.world).shuffled(using: &chance)) } } }
        let last = try phones.map { try $0.sees() }
        #expect(last[0] == last[1] && last[1] == last[2])
        #expect(try Set(phones.map { try Set($0.store.shared(worldID: Self.world).map(\.print)) }).count == 1)
        #expect(try phones[0].store.livePlacements(worldID: Self.world).allSatisfy { !down.contains($0.id) })
        #expect(last[0].racks.allSatisfy { !down.contains($0.id) || $0.holds != .none })
        #expect(done.count > 7, "\(done)")
    }
}

extension SharedRecord {
    /// What it comes to when it is written into iCloud.
    var print: String { (try? packed().print) ?? "" }
}

/// A phone with an island on it.
final class Phone {
    let container: ModelContainer, store: WorldStore, world: UUID
    /// What it is called where every phone writes down something of its own.
    let name = UUID()

    init(world: UUID) throws {
        container = try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
        (store, self.world) = (WorldStore(context: ModelContext(container)), world)
    }
    /// As it is when the game is opened again.
    func again() -> WorldStore { WorldStore(context: ModelContext(container)) }

    /// All that somebody can see there, as it comes out of the store when the island is opened.
    struct Seen: Equatable {
        var fires: [FirePosition], felled: [FelledTree], shelters: [BuiltShelter], earth: Earthwork, crops: [Crop], racks: [Rack], traps: [Trap]
    }
    func sees() throws -> Seen {
        let store = again(), trees = 0..<1_000
        let fires = WorldStore.collapsingDuplicates(try store.livePlacements(worldID: world, of: [.campfire])).map { FirePosition(id: $0.id, x: $0.x, z: $0.z) }
        return Seen(fires: fires, felled: try store.felled(among: trees, worldID: world), shelters: try store.shelters(among: trees, worldID: world), earth: try store.earth(worldID: world, within: 512), crops: try store.crops(worldID: world, within: 512),
                    racks: try store.racks(worldID: world), traps: try store.traps(worldID: world))
    }

    func rows() throws -> Int {
        let context = ModelContext(container)
        return try context.fetchCount(FetchDescriptor<FarshorePlacement>()) + context.fetchCount(FetchDescriptor<FarshoreTerrainEdit>()) + context.fetchCount(FetchDescriptor<FarshoreCrop>()) + context.fetchCount(FetchDescriptor<FarshoreTally>())
    }

    /// Whether everything that is written down more than once says the same each time about whether it is there. The store asks for what is there, and would find the one copy.
    func isOfOneMind() throws -> Bool {
        try Dictionary(grouping: ModelContext(container).fetch(FetchDescriptor<FarshorePlacement>()), by: \.id).values.allSatisfy { Set($0.map { $0.deletedAt == nil }).count == 1 }
    }

    final class Saves { fileprivate(set) var count = 0; fileprivate var token: (any NSObjectProtocol)?; deinit { token.map(NotificationCenter.default.removeObserver) } }
    /// How often something is saved from now on.
    func saves() -> Saves {
        let saves = Saves(), container = container
        nonisolated(unsafe) let counted = saves
        saves.token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak counted] note in
            if let context = note.object as? ModelContext, context.container === container { counted?.count += 1 }
        }
        return saves
    }

    func hole(_ deep: Double, at cell: CellIndex) -> Earthwork {
        var earth = Earthwork()
        for i in 0..<16 { earth[4 * cell.x + i % 4, 4 * cell.z + i / 4] = -deep }
        return earth
    }

    /// What they get at there: those trees, whatever is so far from that place, and those square metres of the ground.
    struct Reach {
        var trees = [7, 40, 41, 90].map { (name: $0, at: SIMD2(Double($0), 30)) }, middle = SIMD2(250.0, 250), far = 150.0, cells = [CellIndex(x: 250, z: 260), CellIndex(x: 251, z: 260)]
    }

    /// A tree that is down, a rack and a trap, to begin with. Where nobody happens to cut one down most of what follows has nothing to do anything with.
    func begin(at now: Date, within reach: Reach = Reach()) throws {
        let tree = reach.trees[0], at = reach.middle, logs = (0..<FelledTree.mostLogs).map { FelledTree.Log(x: at.x + Double($0), z: at.y, yaw: 0.4) }
        try store.fell(FelledTree(tree: tree.name, mark: tree.at + SIMD2(0, 1), way: 0.3, logs: logs), worldID: world, now: now)
        _ = try store.build(rackAt: Rack.Place(x: at.x, z: at.y + 4, yaw: 0.2), worldID: world, now: now)
        _ = try store.set(trapAt: Trap.Place(x: at.x + 9, z: at.y, yaw: 0.2), worldID: world, now: now)
    }

    /// Whatever can be done there now, and what that was.
    func doSomething(at now: Date, within reach: Reach = Reach(), _ chance: inout Chance) throws -> String {
        let seen = try sees(), standing = reach.trees.filter { tree in !seen.felled.contains { $0.tree == tree.name } }
        let lying = seen.felled.flatMap { tree in tree.logs.enumerated().compactMap { n, log in log.map { _ in LogName(tree: tree.tree, n: n) } } }
        func anywhere() -> FelledTree.Log {
            func off() -> Double { Double.random(in: -reach.far...reach.far, using: &chance) }
            return .init(x: reach.middle.x + off(), z: reach.middle.y + off(), yaw: Double.random(in: -3...3, using: &chance))
        }
        let cell = reach.cells.randomElement(using: &chance)!, isThinUp = Bool.random(using: &chance)
        let load = Stock(wood: Int.random(in: 0...4, using: &chance), stone: Int.random(in: 0...2, using: &chance), meat: Int.random(in: 0...1, using: &chance))
        switch Int.random(in: 0..<20, using: &chance) {
        case 0: let place = anywhere(); try store.place(kind: .campfire, x: place.x, z: place.z, worldID: world, now: now); return "fire"
        case 1: guard let fire = try store.livePlacements(worldID: world, of: [.campfire]).randomElement(using: &chance) else { try store.lightTheFirstFire(at: SIMD2(240, 262), worldID: world, now: now); return "first fire" }
            try store.remove(fire, now: now); return "out"
        case 2: guard let tree = standing.randomElement(using: &chance) else { return "nothing" }
            let from = anywhere().yaw
            try store.fell(FelledTree(tree: tree.name, mark: tree.at + SIMD2(sin(from), cos(from)), way: anywhere().yaw, logs: (0..<Int.random(in: 1...FelledTree.mostLogs, using: &chance)).map { _ in anywhere() }), worldID: world, now: now); return "fell"
        case 3, 4: guard let log = lying.randomElement(using: &chance) else { return "nothing" }
            try store.move(log, to: anywhere(), worldID: world, now: now); return "move"
        case 5: guard let log = lying.randomElement(using: &chance) else { return "nothing" }
            try store.burn(log, worldID: world, now: now); return "burn"
        case 6: guard let log = lying.randomElement(using: &chance) else { return "nothing" }
            let place = anywhere(); _ = try store.begin(Shelter.Place(x: place.x, z: place.z, yaw: place.yaw), with: .init(name: log, isThinUp: isThinUp), worldID: world, now: now); return "begin"
        case 7: guard let log = lying.randomElement(using: &chance), let shelter = seen.shelters.randomElement(using: &chance) else { return "nothing" }
            try store.build(.init(name: log, isThinUp: isThinUp), into: shelter.id, worldID: world, now: now); return "build"
        case 8: guard let log = seen.shelters.randomElement(using: &chance)?.logs.last?.name else { return "nothing" }
            try store.move(log, to: anywhere(), worldID: world, now: now); return "take apart"
        case 9: try store.dig(hole(Double(Int.random(in: 0...9, using: &chance)) / 10, at: cell), at: [cell], worldID: world, now: now); return "dig"
        case 10: let place = anywhere(); _ = try store.build(rackAt: Rack.Place(x: place.x, z: place.z, yaw: place.yaw), worldID: world, now: now); return "rack"
        case 11, 12: guard let rack = seen.racks.randomElement(using: &chance) else { return "nothing" }
            try store.put(load, into: rack.id, by: name, worldID: world, now: now); return "put in"
        case 13: guard let rack = seen.racks.randomElement(using: &chance) else { return "nothing" }
            let some = Supply.allCases.reduce(into: Stock.none) { $0[$1] = min(load[$1], rack.holds[$1]) }
            try store.take(some, outOf: rack.id, by: name, worldID: world, now: now); return "take out"
        case 14: guard let rack = seen.racks.first(where: { $0.holds == .none }) else { return "nothing" }
            _ = try store.takeDown(rack: rack.id, givingBack: .none, worldID: world, now: now); return "take down"
        case 15: let place = anywhere(); _ = try store.set(trapAt: Trap.Place(x: place.x, z: place.z, yaw: place.yaw), worldID: world, now: now); return "trap"
        // By itself when it is due, or overnight.
        case 16, 17: guard let trap = seen.traps.filter({ !$0.isShut }).randomElement(using: &chance) else { return "nothing" }
            let due = TrapRules.due(trap)
            try store.shut(trap: trap.id, since: due < now ? due : max(now, trap.since + 0.001), worldID: world); return "shut"
        case 18: guard let trap = seen.traps.filter(\.isShut).randomElement(using: &chance) else { return "nothing" }
            try store.empty(trap: trap.id, for: Stock(meat: 2), worldID: world, now: now); return "empty"
        case 19: guard let trap = seen.traps.first(where: { !$0.isShut }), Bool.random(using: &chance) else { return "nothing" }
            _ = try store.takeDown(trap: trap.id, givingBack: .none, worldID: world, now: now); return "trap down"
        default: guard let crop = seen.crops.first(where: { $0.cell == cell }) else { try store.plant(Crop(cell, plantedAt: now), worldID: world, now: now); return "plant" }
            try store.pullUp(crop, for: Stock(root: 1), worldID: world, now: now); return "pull up"
        }
    }
}
