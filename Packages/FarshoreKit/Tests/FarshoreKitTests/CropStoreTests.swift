import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What is written down of what somebody has planted.
struct CropStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000), world = UUID()
    private static let home = CellIndex(x: 255, z: 262), next = CellIndex(x: 256, z: 262)

    private func container() throws -> ModelContainer {
        try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
    }
    /// Somebody who has got so many of them.
    private func store(_ container: ModelContainer, having roots: Int = 0) throws -> WorldStore {
        let store = WorldStore(context: ModelContext(container))
        if roots > 0 { try store.gather(Stock(root: roots), worldID: Self.world, now: Self.now - 900) }
        return store
    }
    private func rows(_ container: ModelContainer) throws -> [FarshoreCrop] { try ModelContext(container).fetch(FetchDescriptor<FarshoreCrop>()) }

    /// **It is there tomorrow,** planted when it was planted, and there is one less in their sack.
    @Test func aPlantIsStillThereForWhoeverOpensTheIslandNext() throws {
        let container = try container(), crops = [Crop(Self.home, plantedAt: Self.now), Crop(Self.next, plantedAt: Self.now + 60)]
        #expect(try store(container).crops(worldID: Self.world, within: 512).isEmpty)
        let store = try store(container, having: 5)
        for crop in crops { try store.plant(crop, worldID: Self.world, now: crop.plantedAt) }
        #expect(try self.store(container).crops(worldID: Self.world, within: 512) == crops)
        #expect(try self.store(container).stock(worldID: Self.world) == Stock(root: 3))
        #expect(try self.store(container).crops(worldID: UUID(), within: 512).isEmpty, "each island has its own")
    }

    /// Out of the ground it is gone, and what was on it is theirs. The one beside it stays.
    @Test func whatIsPulledUpIsTheirs() throws {
        let container = try container(), store = try store(container, having: 2), (one, other) = (Crop(Self.home, plantedAt: Self.now), Crop(Self.next, plantedAt: Self.now))
        for crop in [one, other] { try store.plant(crop, worldID: Self.world, now: Self.now) }
        try store.pullUp(one, for: Stock(root: 3), worldID: Self.world, now: Self.now + 150_000)
        #expect(try self.store(container).crops(worldID: Self.world, within: 512) == [other])
        #expect(try self.store(container).stock(worldID: Self.world) == Stock(root: 3))
    }

    /// **However often somebody plants in a place, there is one record of it,** and each time there is something to be had from it once.
    @Test func everySquareMetreIsOneRecord() throws {
        let container = try container(), store = try store(container, having: 1)
        for n in 0..<4 {
            let crop = Crop(Self.home, plantedAt: Self.now + 200_000 * Double(n))
            try store.plant(crop, worldID: Self.world, now: crop.plantedAt)
            #expect(try self.store(container).crops(worldID: Self.world, within: 512) == [crop])
            try store.pullUp(crop, for: Stock(root: 3), worldID: Self.world, now: crop.plantedAt + 150_000)
            #expect(try self.store(container).crops(worldID: Self.world, within: 512).isEmpty)
        }
        #expect(try rows(container).count == 1)
        #expect(try self.store(container).stock(worldID: Self.world) == Stock(root: 1 + 4 * 2))
    }

    /// Two phones pull up the same plant, and neither has heard of the other. There were three roots on it.
    @Test func twoWhoPullUpTheSameOneHaveItOnce() throws {
        let container = try container(), crop = Crop(Self.home, plantedAt: Self.now)
        try store(container, having: 1).plant(crop, worldID: Self.world, now: Self.now)
        for n in 1...2 { try store(container).pullUp(crop, for: Stock(root: 3), worldID: Self.world, now: Self.now + 150_000 + Double(n)) }
        #expect(try store(container).stock(worldID: Self.world) == Stock(root: 3))
    }

    /// One record, off two phones: the later one counts, whichever of them comes first out of the store. What is written then goes for both.
    @Test(arguments: [0.0, 5], [true, false]) func theLatestCounts(later: Double, isPulled: Bool) throws {
        var counted: Set<Date?> = []
        for isFirst in [true, false] {
            let container = try container(), context = ModelContext(container)
            let two = [0.0, later].enumerated().map { n, more in FarshoreCrop(worldID: Self.world, crop: Crop(Self.home, plantedAt: Self.now - 500 + Double(n), since: Self.now + more)) }
            if isPulled { two[1].pulledAt = Self.now + later }
            for row in isFirst ? two : two.reversed() { context.insert(row); try context.save() }
            let crops = try store(container).crops(worldID: Self.world, within: 512)
            counted.insert(crops.first?.plantedAt)
            if later > 0 { #expect(crops.map(\.plantedAt) == (isPulled ? [] : [Self.now - 499])) }

            // By a clock that has been set back since. The one that was planted last counts, and so this one was.
            let another = try store(container).plant(Crop(Self.home, plantedAt: Self.now - 900), worldID: Self.world, now: Self.now - 900)
            #expect(another == Crop(Self.home, plantedAt: Self.now - 497, since: Self.now - 900))
            #expect(try store(container).crops(worldID: Self.world, within: 512) == [another])
            try store(container).pullUp(another, for: Stock(root: 1), worldID: Self.world, now: Self.now - 800)
            #expect(try store(container).crops(worldID: Self.world, within: 512).isEmpty)
        }
        #expect(counted.count == 1, "it depends on which of them came first")
    }

    /// They had their clock ten days ahead when they planted one there, and have set it back. Nothing comes of that one for as long. **What they plant in its place
    /// grows like anything else.**
    @Test func aClockThatWasAheadSpoilsNoPlace() throws {
        let container = try container(), store = try store(container, having: 1), ahead = Crop(Self.home, plantedAt: Self.now + 864_000)
        try store.plant(ahead, worldID: Self.world, now: ahead.plantedAt)
        try store.pullUp(ahead, for: Stock(root: 1), worldID: Self.world, now: Self.now)
        let planted = try store.plant(Crop(Self.home, plantedAt: Self.now + 60), worldID: Self.world, now: Self.now + 60)
        #expect(planted.grown(at: Self.now + 60) == 0 && !planted.isRipe(at: Self.now + 50 + CropRules.ripe) && planted.isRipe(at: Self.now + 60 + CropRules.ripe))
        #expect(try self.store(container).crops(worldID: Self.world, within: 512) == [planted])
    }

    /// The ids are what makes it one record on both, and what comes of it one harvest.
    @Test func eachHasANameOfItsOwn() {
        func id(_ x: Int, _ z: Int, _ world: UUID = Self.world) -> UUID { FarshoreCrop.derivedID(of: CellIndex(x: x, z: z), worldID: world) }
        #expect(id(12, 3) == id(12, 3))
        #expect(Set([id(12, 3), id(1, 23), id(3, 12), id(12, 3, UUID()), FarshoreTerrainEdit.derivedID(of: CellIndex(x: 12, z: 3), worldID: Self.world)]).count == 5)
        #expect(FarshoreCrop(worldID: Self.world, crop: Crop(CellIndex(x: 12, z: 3), plantedAt: Self.now)).id == id(12, 3))
        let harvests = [(id(12, 3), 0.0), (id(12, 3), 90), (id(3, 12), 0)].map { FarshoreGather.harvestID(from: $0.0, plantedAt: Self.now + $0.1) }
        #expect(Set(harvests).count == 3 && FarshoreGather.harvestID(from: id(12, 3), plantedAt: Self.now) == harvests[0])
    }

    /// What nobody can have written is as if it was not there, and so is what this build has never heard of. Both stay in the store.
    @Test(arguments: [(512, 3, "sweetpotato"), (3, -1, "sweetpotato"), (Int.max, 40, "sweetpotato"), (40, 40, "taro"), (40, 40, "")]) func aRecordThatMakesNoSenseCountsForNothing(_ record: (x: Int, z: Int, kind: String)) throws {
        let container = try container(), crop = Crop(Self.home, plantedAt: Self.now), context = ModelContext(container)
        try store(container, having: 1).plant(crop, worldID: Self.world, now: Self.now)
        let odd = FarshoreCrop(worldID: Self.world, crop: Crop(CellIndex(x: record.x, z: record.z), plantedAt: Self.now))
        odd.kind = record.kind
        context.insert(odd)
        try context.save()
        #expect(try store(container).crops(worldID: Self.world, within: 512) == [crop])
        #expect(try rows(container).count == 2)
    }

    /// Nothing is left behind of what could not be written: no plant, and the root is still theirs.
    @Test func whatIsRefusedIsNotThere() throws {
        let full = try UnwritableStore(fireAtX: 40, z: 40), crop = Crop(Self.home, plantedAt: Self.now), before = try full.store.stock(worldID: full.worldID)
        #expect(throws: (any Error).self) { try full.store.plant(crop, worldID: full.worldID, now: Self.now) }
        #expect(try full.store.crops(worldID: full.worldID, within: 512).isEmpty)
        #expect(throws: (any Error).self) { try full.store.pullUp(crop, for: Stock(root: 3), worldID: full.worldID, now: Self.now) }
        #expect(try full.store.stock(worldID: full.worldID) == before)
    }
}
