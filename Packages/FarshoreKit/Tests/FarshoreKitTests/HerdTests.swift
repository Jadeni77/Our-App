import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Where the deer live, on the island that ships.
struct HerdTests {
    private static let island: DeerGround = {
        let definition = IslandDefinition.farshore02
        let field = (try? HeightFieldLoader.load(definition, from: .module)) ?? HeightField(width: 1, depth: 1, samples: [UInt16(0)])
        let terrain = Terrain(field: field, definition: definition)
        return DeerGround(terrain: terrain, cover: GroundCover.load(for: terrain, from: .module), obstacles: Obstacles(IslandThings.load(definition, from: .module).map(\.obstacle)))
    }()
    private let herds = IslandDefinition.farshore02.herds

    @Test func thereAreSomeOnTheIsland() {
        let (wide, isPainted) = (Self.island.terrain.field.width, Self.island.cover != nil)
        #expect(wide > 100 && isPainted)
        #expect(herds.count >= 3 && herds.allSatisfy { !$0.members.isEmpty && !$0.open.isEmpty && !$0.shade.isEmpty })
        #expect(herds.flatMap(\.members).contains(.buck) && herds.flatMap(\.members).contains(.doe))
    }

    /// Grass to eat in the one, trees over them in the other, and in both of them room for all of a group.
    @Test func everyPlaceOfTheirsIsWhatItIsSaidToBe() throws {
        let cover = try #require(Self.island.cover)
        for (n, herd) in herds.enumerated() {
            for (at, isOpen) in herd.open.map({ ($0, true) }) + herd.shade.map({ ($0, false) }) {
                // Worked out before it is asked, or what is said of a wrong one is all of the island.
                let (isDry, isLevel, isGrass) = (Self.island.isDry(at), Self.island.canStand(at), Self.island.isGrass(at))
                #expect(isDry && isLevel, "herd \(n) at \(at)")
                var wood = 0.0
                for n in 0..<8 {
                    let way = Double(n) * .pi / 4, x: Double = at.x + 5 * sin(way), z: Double = at.y + 5 * cos(way)
                    wood += cover.wood(atX: x, z: z) / 8
                }
                #expect(isOpen ? wood < 0.35 : wood > 0.35, "herd \(n) at \(at): \(wood) of it is wood")
                if isOpen { #expect(isGrass, "herd \(n) at \(at) has nothing to eat") }
                let room = (0..<40).filter { n in
                    let way = Double(n) * 2.4, far = 1.5 + Double(n) * 0.14, spot = at + SIMD2(sin(way), cos(way)) * far
                    return Self.island.canStand(spot) && Self.island.isClear(spot, 0.5)
                }
                #expect(room.count >= 24, "herd \(n) at \(at) has room in \(room.count) of 40 spots")
            }
        }
    }

    /// Early and late they are out in the open, and in the middle of the day they are not.
    @Test func theyGoByTheHour() {
        for herd in herds {
            for hour in [0, 0.05, 0.1, 0.62, 0.72, 0.85, 0.99] { #expect(herd.open.contains(herd.place(at: hour)), "\(hour)") }
            for hour in [0.25, 0.35, 0.45] { #expect(herd.shade.contains(herd.place(at: hour)), "\(hour)") }
            #expect(herd.place(at: 0) == herd.open.first && herd.place(at: 0.999) == herd.open.first, "the night ends where the day begins")
        }
    }

    /// **The first thing that somebody sees who turns round from the sea.** One group is near enough to the landing at dawn to be seen, far enough
    /// off not to mind, and no hill stands in between.
    @Test func theyAreInSightOfWhereTheDayBegins() throws {
        let landing = try #require(IslandDefinition.farshore02.landing), terrain = Self.island.terrain
        let seen = herds.map { $0.place(at: 0) }.filter { at in
            guard (30.0...60).contains(simd_distance(at, landing)) else { return false }
            let from = terrain.height(atX: landing.x, z: landing.y) + 1.5, to = terrain.height(atX: at.x, z: at.y) + 0.8
            return (1..<40).allSatisfy { step in
                let t = Double(step) / 40, there = simd_mix(landing, at, SIMD2(repeating: t))
                return terrain.height(atX: there.x, z: there.y) < from + (to - from) * t
            }
        }
        #expect(seen.count >= 1)
    }

    @Test func noGroupIsOnTopOfAnother() {
        for hour in stride(from: 0.0, to: 1, by: 0.05) {
            for (i, one) in herds.enumerated() {
                for other in herds.dropFirst(i + 1) { #expect(simd_distance(one.place(at: hour), other.place(at: hour)) > 45, "at \(hour)") }
            }
        }
    }
}
