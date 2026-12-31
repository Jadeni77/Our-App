import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What somebody plants: where that can be done, how it grows, and what comes of it.
struct CropRulesTests {
    private static let hour = 3600.0

    /// Open earth from there to there, as high as it was.
    private static func field(_ x: ClosedRange<Double>, _ z: ClosedRange<Double>, on terrain: Terrain = Ground.flat(), high: (Double, Double) -> Double = { _, _ in 0 }) -> Terrain {
        var terrain = terrain
        let fine = Double(Earthwork.fine)
        for i in Int((x.lowerBound * fine).rounded(.up))...Int(x.upperBound * fine) {
            for j in Int((z.lowerBound * fine).rounded(.up))...Int(z.upperBound * fine) { terrain.earth[i, j] = high(Double(i) / fine, Double(j) / fine) }
        }
        return terrain
    }
    private static let here = SIMD2(20.5, 18.6)

    private static func next(_ terrain: Terrain, from place: SIMD2<Double> = here, facing: Double = 0, beside crops: Set<CellIndex> = [], among obstacles: Obstacles = .none, besides others: [Obstacle] = []) -> CellIndex? {
        CropRules.place(from: place, facing: facing, on: terrain, beside: crops, among: obstacles, besides: others)
    }

    // MARK: - How it grows

    /// **By the clock on the wall.** Planted on one evening, half of it is there on the next, and on the third it is ripe.
    @Test(arguments: [(-5.0, 0.0), (0, 0), (18, 0.5), (24, 2.0 / 3), (36, 1), (2_000, 1)] as [(Double, Double)]) func itGrowsWithTime(_ hours: Double, _ much: Double) {
        let now = Date(timeIntervalSince1970: 1_800_000_000), crop = Crop(CellIndex(x: 20, z: 19), plantedAt: now.addingTimeInterval(-hours * Self.hour)), grown = crop.grown(at: now)
        #expect(abs(grown - much) < 1e-9 && crop.isRipe(at: now) == (hours >= 36), "after \(hours) h it is \(grown)")
    }

    /// One goes in, and three come out. Whoever does not wait for that has the one again.
    @Test func itIsWorthWaitingFor() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), cell = CellIndex(x: 20, z: 19)
        let ripe = Crop(cell, plantedAt: now.addingTimeInterval(-40 * Self.hour)).point(at: now), young = Crop(cell, plantedAt: now.addingTimeInterval(-35 * Self.hour)).point(at: now)
        #expect(CropRules.price == Stock(root: 1) && ripe.stock == Stock(root: 3) && young.stock == Stock(root: 1))
        #expect(ripe.id == young.id && ripe.kind == .crop(isRipe: true) && young.kind == .crop(isRipe: false))
    }

    /// Nothing else on the island is called what they are called.
    @Test func eachHasANameOfItsOwn() {
        let names = (0..<512).flatMap { x in [0, 1, 255, 511].map { CropRules.name(of: CellIndex(x: x, z: $0)) } }
        #expect(Set(names).count == names.count && names.allSatisfy { $0 < 0 })
    }

    // MARK: - Where one goes

    /// **One to a square metre, and a little off the middle of it.** In straight lines they would stand there like something out of a box, and any farther off two of them
    /// would be one.
    @Test func noTwoStandInALine() {
        let cells = (0..<12).flatMap { x in (0..<12).map { CellIndex(x: x, z: $0) } }, off = cells.map { CropRules.spot(in: $0) - SIMD2(Double($0.x) + 0.5, Double($0.z) + 0.5) }
        #expect(off.allSatisfy { max(abs($0.x), abs($0.y)) <= CropRules.off })
        let sum = off.reduce(.zero, +) / Double(off.count), wide = off.map { simd_length($0) }.reduce(0, +) / Double(off.count)
        #expect(simd_length(sum) < 0.02 && wide > 0.05, "\(sum) off on the average, and \(wide) m")
        #expect(cells.allSatisfy { CropRules.spot(in: $0) == CropRules.spot(in: $0) })
    }

    /// **Only in earth that somebody has dug,** and with some of it to every side.
    @Test func itNeedsOpenEarth() {
        #expect(Self.next(Ground.flat()) == nil)
        #expect(Self.next(Self.field(18...23, 17...22)) == CellIndex(x: 20, z: 19))
        // A strip of it as wide as a spade is no bed.
        #expect(Self.next(Self.field(20.4...20.6, 17...22)) == nil)
    }

    /// The nearest one to what they have in front of them is meant, whichever way they look.
    @Test(arguments: [(0.0, CellIndex(x: 20, z: 19)), (.pi / 2, CellIndex(x: 21, z: 18)), (.pi, CellIndex(x: 20, z: 17)), (-.pi / 2, CellIndex(x: 19, z: 18))]) func itGoesWhereTheyLook(_ facing: Double, _ cell: CellIndex) {
        #expect(Self.next(Self.field(15...26, 13...24), from: SIMD2(20.5, 18.5), facing: facing) == cell)
    }

    /// And when that one is taken the next one to it, for as long as there is one that they can get to in a step.
    @Test func oneAfterTheOther() {
        let bed = Self.field(18...23, 17...22)
        var taken: [CellIndex] = []
        while let next = Self.next(bed, beside: Set(taken)), taken.count < 40 { taken.append(next) }
        let away = taken.map { simd_distance(CropRules.spot(in: $0), Self.here) }
        #expect(Set(taken).count == taken.count && taken.count >= 9, "\(taken.count) of them")
        #expect(away.allSatisfy { $0 <= 2 }, "\(away.max() ?? 0) m off")
        // All of them that are near enough, and not only what they look at.
        #expect(taken.contains(CellIndex(x: 20, z: 17)))
    }

    /// What stands there or keeps its ground has it for itself.
    @Test func notOnTopOfAnythingElse() {
        let bed = Self.field(18...23, 17...22), first = CropRules.spot(in: CellIndex(x: 20, z: 19)), stone = Obstacle(x: first.x + 0.45, z: first.y, radius: 0.2)
        #expect(Self.next(bed, among: Obstacles([stone])) != CellIndex(x: 20, z: 19))
        #expect(Self.next(bed, besides: [stone]) != CellIndex(x: 20, z: 19))
        let farther = Obstacle(x: first.x + 0.55, z: first.y, radius: 0.2)
        #expect(Self.next(bed, among: Obstacles([farther]), besides: [farther]) == CellIndex(x: 20, z: 19))
    }

    /// The side of a hole is no place for it, and neither is what the sea gets to.
    @Test func notOnASlopeAndNotInTheSea() {
        #expect(Self.next(Self.field(15...26, 13...24) { x, _ in (x - 20) * 0.6 }) == nil)
        #expect(Self.next(Self.field(15...26, 13...24) { x, _ in (x - 20) * 0.3 }) != nil)
        let sea = Ground.flat().definition.seaLevel
        #expect(Self.next(Self.field(15...26, 13...24, on: Ground.flat(at: sea + 0.5)) { _, _ in -0.3 }) == nil)
        #expect(Self.next(Self.field(15...26, 13...24, on: Ground.flat(at: sea + 0.7)) { _, _ in -0.3 }) != nil)
    }

    // MARK: - The earth over it

    /// **They heap it up over the root,** and when that is pulled out the ground is as it was. What nobody has dug stays as it is.
    @Test func thereIsAMoundOverIt() {
        let bed = Self.field(18...23, 17...20), cell = CellIndex(x: 20, z: 19), spot = CropRules.spot(in: cell), heaped = CropRules.heaped(bed.earth, over: cell)
        var after = bed
        after.earth = heaped
        let high = after.height(atX: spot.x, z: spot.y) - bed.height(atX: spot.x, z: spot.y)
        #expect((0.04...0.10).contains(high), "it is \(high) m high")
        let changed = heaped.changed(from: bed.earth)
        #expect(changed.isSubset(of: [cell, CellIndex(x: 19, z: 19), CellIndex(x: 21, z: 19), CellIndex(x: 20, z: 18), CellIndex(x: 20, z: 20)]))
        #expect(CropRules.heaped(heaped, over: cell, from: 1, to: 0) == bed.earth)
        // Right at the edge of a bed as well: there is grass where the heap would go on.
        var grass = 0, dug = 0
        for cell in (18...22).flatMap({ x in (17...19).map { CellIndex(x: x, z: $0) } }) {
            let spot = CropRules.spot(in: cell), narrow = Self.field(16...25, 15...spot.y + 0.2).earth, edge = CropRules.heaped(narrow, over: cell)
            for x in 64...100 {
                for z in 60...88 where narrow[x, z] == nil && simd_distance(SIMD2(Double(x), Double(z)) / Double(Earthwork.fine), spot) < 0.4 { (grass, dug) = (grass + 1, dug + (edge[x, z] == nil ? 0 : 1)) }
            }
        }
        #expect(grass > 15 && dug == 0, "\(dug) of \(grass)")
    }
}
