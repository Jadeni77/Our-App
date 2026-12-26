import CryptoKit
import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What stands on the island, as the shipped files have it.
struct IslandThingsTests {
    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
    }

    @Test func theIslandIsWoodedAndNothingStandsInTheSea() throws {
        let terrain = try island(), things = IslandThings.load(.farshore02, from: .module)
        #expect(things.filter { $0.kind == .tall }.count > 400)
        #expect(Set(things.map(\.kind)) == Set(IslandThing.Kind.allCases))
        for thing in things where [.tall, .windbent, .bush, .shrub, .fern].contains(thing.kind) {
            #expect(terrain.height(atX: thing.x, z: thing.z) > terrain.definition.seaLevel)
        }
    }

    /// **What stood there stands there still.** Whoever has played knows the woods, and may have
    /// built among them. What is added to the island goes to the end of the list, and nothing
    /// that was in it before has moved.
    @Test func addingToTheIslandHasMovedNothing() throws {
        let url = try #require(Bundle.module.url(forResource: "farshore-02", withExtension: "things"))
        let data = try Data(contentsOf: url)
        #expect(data.count > 6801 * 12)
        let digest = SHA256.hash(data: data.prefix(6801 * 12)).map { String(format: "%02x", $0) }.joined()
        #expect(digest == "fa77c91ecd29718c61767e1d4526e2fbd7050808cbf1d59f10a1904a3eddcdf0")
    }

    /// Twelve bytes each, written by a script in another language. If the two
    /// ever disagree about the order of them, this is where it shows.
    @Test func aRecordIsReadTheWayItIsWritten() {
        var data = Data([UInt8(5), 128, 96, 3])
        for value in [Float32(120.5), 88.25] { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        let things = IslandThings.read(data + Data([1, 2, 3]))
        #expect(things.count == 1)
        #expect(things[0].kind == .rock)
        #expect(things[0].x == 120.5)
        #expect(things[0].z == 88.25)
        #expect(abs(things[0].turn - .pi) < 0.02)
        #expect(things[0].scale == 1.5)
        #expect(things[0].variant == 3)
    }

    @Test func aKindFromALaterVersionIsLeftOutAndNotGuessedAt() {
        #expect(IslandThings.read(Data([200, 0, 64, 0] + [UInt8](repeating: 0, count: 8))).isEmpty)
    }

    /// Where you wash ashore is somewhere you can stand, and walk away from.
    @Test func theLandingIsOpenGround() throws {
        let terrain = try island(), landing = terrain.landing
        let obstacles = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle))
        #expect(terrain.height(atX: landing.x, z: landing.z) > terrain.definition.seaLevel + 1)
        #expect(obstacles.isClear(x: landing.x, z: landing.z, radius: FireKit.radius + 1))
    }

    // MARK: - Level ground for water

    /// A pool lies flat, so the ground under one has to.
    @Test func aSpringIsGivenLevelGroundAndTheRestOfTheIslandIsLeftAlone() throws {
        let terrain = try island()
        let spot = SIMD2(300.0, 250.0), level = terrain.levelled(at: [spot])
        let middle = level.height(atX: spot.x, z: spot.y)
        #expect(abs(middle - terrain.height(atX: spot.x, z: spot.y)) < 0.05)
        for i in 0..<16 {
            let around = Double(i) / 16 * 2 * .pi
            #expect(abs(level.height(atX: spot.x + cos(around) * 1.1, z: spot.y + sin(around) * 1.1) - middle) < 0.02)
            let far = SIMD2(spot.x + cos(around) * 7, spot.y + sin(around) * 7)
            #expect(level.height(atX: far.x, z: far.y) == terrain.height(atX: far.x, z: far.y))
        }
        // It was not level to begin with, or this tested nothing.
        #expect((0..<16).contains { i in
            let around = Double(i) / 16 * 2 * .pi
            return abs(terrain.height(atX: spot.x + cos(around) * 1.1, z: spot.y + sin(around) * 1.1) - middle) > 0.05
        })
    }

    // MARK: - The models

    /// Every shape the woods, the fires and the springs ask for by name.
    @Test func everyModelTheGameNamesIsInThePack() throws {
        let pack = try #require(MeshPack(in: .module))
        let trees = ["tall", "windbent", "bush", "shrub"].flatMap { ["\($0)-wood", "\($0)-wood-mid", "\($0)-leaves", "\($0)-leaves-mid"] }
        let rest = (0..<6).flatMap { ["rock\($0)", "rock\($0)-mid"] } + (0..<4).flatMap { ["fern\($0)", "fern\($0)-mid"] }
        for name in trees + rest + ["pit", "brancha", "branchb", "branchc", "log", "log-mid", "shell"] {
            let mesh = try #require(pack.mesh(name), "\(name)")
            #expect(!mesh.points.isEmpty && mesh.indices.allSatisfy { Int($0) < mesh.points.count }, "\(name)")
            #expect(mesh.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(name)")
        }
        // A tree with no far picture is a gap in the hillside.
        for name in ["tall", "windbent", "bush", "shrub"] { #expect(pack.entries["\(name)-leaves-mid"]?.far?.count == 4) }
    }

    /// A model arrives cut open wherever its picture has an edge. Made simpler as it
    /// is, each side of a cut goes its own way, and the sand shines through the tree.
    @Test func nothingSolidHasCracksInIt() throws {
        let pack = try #require(MeshPack(in: .module))
        let wood = ["tall", "windbent", "bush", "shrub"].flatMap { ["\($0)-wood", "\($0)-wood-mid"] }
        let stone = (0..<6).flatMap { ["rock\($0)", "rock\($0)-mid"] }
        for name in wood + stone + ["pit", "brancha", "branchb", "branchc", "log", "log-mid", "shell"] {
            let mesh = try #require(pack.mesh(name), "\(name)")
            // Two points in one place are one point, whichever part of the picture each is for.
            let places = mesh.points.map { SIMD3<Int32>(($0 * 1000).rounded(.toNearestOrAwayFromZero)) }
            var sharing: [Set<SIMD3<Int32>>: Int] = [:]
            for corner in stride(from: 0, to: mesh.indices.count, by: 3) {
                let sides = (0..<3).map { Set([places[Int(mesh.indices[corner + $0])], places[Int(mesh.indices[corner + ($0 + 1) % 3])]]) }
                guard sides.allSatisfy({ $0.count == 2 }) else { continue }
                for side in sides { sharing[side, default: 0] += 1 }
            }
            func metres(_ sides: [Set<SIMD3<Int32>>]) -> Float {
                sides.reduce(0) { sum, side in
                    let ends = side.map { SIMD3<Float>($0) / 1000 }
                    return sum + simd_distance(ends[0], ends[1])
                }
            }
            // What is left is where a branch really ends.
            let open = metres(sharing.filter { $0.value == 1 }.map(\.key)) / metres(Array(sharing.keys))
            #expect(open < 0.05, "\(name)")
        }
    }
}
