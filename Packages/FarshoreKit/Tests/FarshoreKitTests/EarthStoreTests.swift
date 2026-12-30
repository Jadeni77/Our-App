import Foundation
import SwiftData
import Testing
@testable import FarshoreKit

/// What is written down of the ground that somebody has dug in.
struct EarthStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000), world = UUID()

    private func container() throws -> ModelContainer {
        try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
    }
    private func store(_ container: ModelContainer) -> WorldStore { WorldStore(context: ModelContext(container)) }
    private func rows(_ container: ModelContainer) throws -> [FarshoreTerrainEdit] { try ModelContext(container).fetch(FetchDescriptor<FarshoreTerrainEdit>()) }

    /// A hole and the heap beside it, across the edges of some square metres.
    private static let hole: Earthwork = {
        var earth = Earthwork()
        for i in 0..<9 { for j in 0..<6 { earth[1_020 + i, 1_050 + j] = i < 5 ? -0.05 * Double(j + 1) : 0.031 * Double(i) } }
        earth[1_024, 1_052] = 0
        return earth
    }()

    /// **It is there tomorrow**, to the millimetre. And so is that somebody has been at a place that is as high again as it was.
    @Test func aHoleIsStillThereForWhoeverOpensTheIslandNext() throws {
        let container = try container(), hole = Self.hole
        #expect(try store(container).earth(worldID: Self.world, within: 512) == Earthwork())
        try store(container).dig(hole, at: Set(hole.plots.keys), worldID: Self.world, now: Self.now)
        let earth = try store(container).earth(worldID: Self.world, within: 512)
        #expect(earth == hole && hole.plots.count == 6 && earth[1_024, 1_052] == 0 && earth[1_019, 1_052] == nil)
        #expect(try store(container).earth(worldID: UUID(), within: 512) == Earthwork(), "each island has its own")
    }

    /// However often somebody digs in a place, there is one record for every square metre, and it says how the ground is now. Only those that they say are written.
    @Test func everySquareMetreIsOneRecord() throws {
        let container = try container(), store = store(container)
        var earth = Self.hole
        try store.dig(earth, at: Set(earth.plots.keys), worldID: Self.world, now: Self.now)
        let home = CellIndex(x: 255, z: 262)
        for n in 1...3 {
            earth[1_021, 1_051] = -0.3 - 0.1 * Double(n)
            earth[1_028, 1_051] = 0.5
            try store.dig(earth, at: [home], worldID: Self.world, now: Self.now + Double(n))
        }
        #expect(try rows(container).count == Self.hole.plots.count)
        let kept = try self.store(container).earth(worldID: Self.world, within: 512)
        #expect(kept[1_021, 1_051] == -0.6)
        #expect(kept[1_028, 1_051] == Self.hole[1_028, 1_051], "nobody has said anything about that one")
        #expect(kept.changed(from: Self.hole) == [home])
    }

    /// One record, off two phones: the later one counts, whichever of them comes first out of the store. What is written then goes for both.
    @Test(arguments: [0.0, 5]) func theLatestCounts(later: Double) throws {
        let home = CellIndex(x: 3, z: 9)
        func plot(_ much: Int16) -> Earthwork.Plot { Earthwork.Plot(repeating: much) }
        var counted: Set<Int16> = []
        for isFirst in [true, false] {
            let container = try container(), context = ModelContext(container)
            let two = [(-200, 0.0), (-350, later)].map { FarshoreTerrainEdit(worldID: Self.world, cell: home, plot: plot($0.0), updatedAt: Self.now + $0.1) }
            for row in isFirst ? two : two.reversed() { context.insert(row); try context.save() }
            let much = try #require(try store(container).earth(worldID: Self.world, within: 512).plots[home]?[7])
            counted.insert(much)
            if later > 0 { #expect(much == -350) }

            var earth = Earthwork()
            earth[12, 36] = -0.1
            // By a clock that has been set back since.
            try store(container).dig(earth, at: [home], worldID: Self.world, now: Self.now - 900)
            #expect(try store(container).earth(worldID: Self.world, within: 512) == earth)
        }
        #expect(counted.count == 1, "it depends on which of them came first")
    }

    /// The ids are what makes it one record on both.
    @Test func everySquareMetreHasANameOfItsOwn() {
        func id(_ x: Int, _ z: Int, _ world: UUID = Self.world) -> UUID { FarshoreTerrainEdit.derivedID(of: CellIndex(x: x, z: z), worldID: world) }
        #expect(id(12, 3) == id(12, 3))
        #expect(Set([id(12, 3), id(1, 23), id(3, 12), id(12, 3, UUID())]).count == 4)
        #expect(FarshoreTerrainEdit(worldID: Self.world, cell: CellIndex(x: 12, z: 3), plot: Earthwork.Plot(), updatedAt: Self.now).id == id(12, 3))
    }

    /// What cannot be read is as if nobody had been there, and so is what nobody can have written: deeper than anybody digs, or not on the island. All the rest is as it was.
    @Test(arguments: [(40, 40, 0, 0), (40, 40, 31, 7), (40, 40, 64, 7), (40, 40, 32, 0x75), (40, 40, 32, 0x8A), (Int.max, 40, 32, 0), (40, Int.min, 32, 0), (512, 3, 32, 0), (3, -1, 32, 0)])
    func aRecordThatMakesNoSenseCountsForNothing(_ record: (x: Int, z: Int, long: Int, byte: UInt8)) throws {
        let container = try container(), hole = Self.hole
        try store(container).dig(hole, at: Set(hole.plots.keys), worldID: Self.world, now: Self.now)
        let context = ModelContext(container), broken = FarshoreTerrainEdit(worldID: Self.world, cell: CellIndex(x: record.x, z: record.z), plot: Earthwork.Plot(), updatedAt: Self.now)
        broken.points = Data(repeating: record.byte, count: record.long)
        context.insert(broken)
        try context.save()
        #expect(try store(container).earth(worldID: Self.world, within: 512) == hole)
    }

    /// And one that does counts, right up to the edge of the island, and as deep as anybody digs.
    @Test func whatIsAtTheVeryEdgeCounts() throws {
        let container = try container()
        var hole = Earthwork()
        for (i, j) in [(0, 0), (2_047, 0), (0, 2_047), (2_047, 2_047)] { hole[i, j] = i == 0 ? -1.2 : 1.2 }
        try store(container).dig(hole, at: Set(hole.plots.keys), worldID: Self.world, now: Self.now)
        #expect(try store(container).earth(worldID: Self.world, within: 512) == hole && hole.plots.count == 4)
    }

    /// Nothing is left behind of what could not be written, to be written with the next thing that can.
    @Test func whatIsRefusedIsNotThere() throws {
        let full = try UnwritableStore(fireAtX: 40, z: 40), hole = Self.hole
        #expect(throws: (any Error).self) { try full.store.dig(hole, at: Set(hole.plots.keys), worldID: full.worldID, now: Self.now) }
        #expect(try full.store.earth(worldID: full.worldID, within: 512) == Earthwork())
    }
}
