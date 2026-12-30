import Foundation
import Testing
@testable import FarshoreKit

/// What is under a foot, which has to be what is painted there.
struct GroundCoverTests {
    /// Covered the same all over, sixty-four metres of it.
    private func cover(wood: UInt8 = 0, rock: UInt8 = 0) -> GroundCover {
        GroundCover(width: 2, reach: 64, wood: [UInt8](repeating: wood, count: 4), rock: [UInt8](repeating: rock, count: 4))
    }

    private func kind(_ cover: GroundCover, height: Double, slope: Double = 0) -> GroundCover.Kind {
        cover.kind(atX: 32, z: 32, on: Ground.drawn(seaLevel: 20) { x, _ in 20 + height + (x - 32) * slope })
    }

    @Test func aboveTheBeachItIsGrassAndUnderTreesLeaves() {
        #expect(kind(cover(), height: 6) == .grass)
        #expect(kind(cover(wood: 255), height: 6) == .leaves)
    }

    /// Whatever grows there, the beach is sand and what the sea covers is water.
    @Test func byTheSeaItIsSandAndInItItIsWater() {
        for cover in [cover(), cover(wood: 255)] {
            #expect(kind(cover, height: 1) == .sand)
            #expect(kind(cover, height: -0.4) == .water)
        }
    }

    @Test func nothingGrowsOnACliff() {
        for height in [1.0, 6] { #expect(kind(cover(wood: 255), height: height, slope: 1.3) == .rock) }
        #expect(kind(cover(), height: 6, slope: 0.4) == .grass)
    }

    /// A hole in a meadow is no beach, however deep it is, and has no rock for its sides. What it is dug in is what grew there.
    @Test func aHoleChangesNothingOfThat() {
        for (height, kind) in [(1.9, GroundCover.Kind.sand), (3.0, .grass)] {
            var terrain = Ground.drawn(seaLevel: 20) { _, _ in 20 + height }
            terrain.dig(SIMD2(32, 32), deep: 1.1)
            for away in stride(from: 0.0, through: 1.5, by: 0.1) { #expect(cover().kind(atX: 32 + away, z: 32, on: terrain) == kind, "\(away) m from the middle of it") }
        }
    }

    /// **The ground is painted by these numbers and heard by them.** Written into
    /// the shader a second time, they would drift apart, and somebody would walk
    /// on sand that sounds of leaves.
    @Test func theShaderIsWrittenWithTheSameNumbers() {
        for edge in [GroundCover.sand, GroundCover.rock, GroundCover.wood] {
            #expect(Shaders.ground.contains("smoothstep(\(edge.none), \(edge.all), "), "\(edge)")
        }
        #expect(Shaders.ground.contains("(cover.g - 0.5) * \(GroundCover.bare)"))
    }

    // MARK: - The island

    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
    }

    @Test func theIslandHasSomeOfEverything() throws {
        let terrain = try island(), cover = try #require(GroundCover.load(for: terrain, from: .module))
        var found: [GroundCover.Kind: Int] = [:]
        for x in stride(from: 40.0, to: 480, by: 4) { for z in stride(from: 40.0, to: 480, by: 4) { found[cover.kind(atX: x, z: z, on: terrain), default: 0] += 1 } }
        for kind in GroundCover.Kind.allCases { #expect(found[kind, default: 0] > 300, "\(kind): \(found[kind, default: 0])") }
        #expect(cover.kind(atX: terrain.landing.x, z: terrain.landing.z, on: terrain) == .sand)
    }

    /// Read the right way up and the right way round: the tall trees stand where
    /// it says there is wood.
    @Test func theTreesStandInTheWood() throws {
        let terrain = try island(), cover = try #require(GroundCover.load(for: terrain, from: .module))
        let trees = IslandThings.load(.farshore02, from: .module).filter { $0.kind == .tall }
        let under = trees.map { cover.wood(atX: $0.x, z: $0.z) }.reduce(0, +) / Double(trees.count)
        let mirrored = trees.map { cover.wood(atX: terrain.extent - $0.x, z: $0.z) }.reduce(0, +) / Double(trees.count)
        let flipped = trees.map { cover.wood(atX: $0.x, z: terrain.extent - $0.z) }.reduce(0, +) / Double(trees.count)
        #expect(under > 0.5)
        #expect(under > mirrored * 1.5 && under > flipped * 1.5, "\(under), \(mirrored), \(flipped)")
    }
}
