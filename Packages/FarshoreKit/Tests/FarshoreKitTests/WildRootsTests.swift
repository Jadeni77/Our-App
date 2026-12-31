import Foundation
import Testing
@testable import FarshoreKit

/// Sweet potatoes that have come up by themselves. Whoever finds one has something to roast, or something to plant.
struct WildRootsTests {
    /// The island, everything that stands and lies on it, what else there is to be had from it, and those.
    private func grown() throws -> (terrain: Terrain, things: [IslandThing], rest: [ForagePoint], wild: [ForagePoint]) {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), things = IslandThings.load(.farshore02, from: .module)
        let all = ForageField.everything(in: terrain, among: things)
        return (terrain, things, all.food + all.loose.map(\.point), all.wild)
    }

    /// Two of them are where somebody comes by on the first day, and none is so near another that whoever has found one has found them all.
    @Test func thereAreNineAndTwoOfThemAreCloseToTheLanding() throws {
        let (terrain, _, _, wild) = try grown(), landing = terrain.landing
        let away = wild.map { hypot($0.x - landing.x, $0.z - landing.z) }.sorted()
        #expect(wild.count == 9 && wild.allSatisfy { $0.kind == .vine })
        #expect(away[0] > ForageField.clearing && away[1] < 65 && away[2] > 65, "\(away)")
        let apart = wild.flatMap { a in wild.filter { $0 != a }.map { hypot($0.x - a.x, $0.z - a.z) } }.min()
        #expect(try #require(apart) > 30)
    }

    /// **They have room for their leaves, and the sun on them.** No tree, no fern and nothing that lies about is that near, and none of them grows on bare rock.
    /// Where there is tall grass it is short round them: see `IslandRootsTests`.
    @Test func theyGrowInTheOpenOnGentleGround() throws {
        let (terrain, things, rest, wild) = try grown(), cover = try #require(GroundCover.load(for: terrain, from: .module)), trunks = Obstacles(things.map(\.obstacle))
        #expect(wild.allSatisfy { trunks.isClear(x: $0.x, z: $0.z, radius: 1.5) })
        let close = wild.filter { vine in things.contains { hypot($0.x - vine.x, $0.z - vine.z) < 1.1 } }
        #expect(close.isEmpty, "\(close)")
        let crowded = wild.filter { vine in rest.contains { hypot($0.x - vine.x, $0.z - vine.z) <= ProximityRules.reachDistance } }
        #expect(crowded.isEmpty, "\(crowded)")
        let kinds = wild.map { cover.kind(atX: $0.x, z: $0.z, on: terrain) }
        #expect(kinds.allSatisfy { $0 == .grass || $0 == .leaves } && Set(kinds).count == 2, "\(kinds)")
        #expect(wild.allSatisfy { terrain.height(atX: $0.x, z: $0.z) > terrain.definition.seaLevel + 1.5 && terrain.steepness(atX: $0.x, z: $0.z, within: 1) < 0.35 })
        #expect(wild.allSatisfy { LocomotionRules.leadsAnywhere(fromX: $0.x, z: $0.z, on: terrain, trying: 1) })
    }

    /// **Nobody's island changes because of them.** Whoever has played before knows their way to a bush and to a spring, and what is written down goes by its number.
    @Test func everythingElseIsWhereItWas() throws {
        let (terrain, things, rest, wild) = try grown(), food = ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle)))
        #expect(rest == food + ForageField.loose(among: things, besides: food).map(\.point))
        #expect((rest + wild).map(\.id) == Array(0..<(rest.count + wild.count)))
        #expect(try grown().wild == wild)
    }

    /// The first two, one of the others and the last: from here on they stay where they are, too.
    @Test func theyStayWhereTheyAre() throws {
        let wild = try grown().wild, known: [(n: Int, x: Double, z: Double)] = [(0, 258.4245, 248.5357), (1, 252.0223, 307.5766), (5, 107.0714, 126.1490), (8, 286.7426, 154.6491)]
        for (n, x, z) in known { #expect(hypot(wild[n].x - x, wild[n].z - z) < 0.01, "\(wild[n])") }
    }

    private let vine = ForagePoint(id: 0, x: 20, z: 30, kind: .vine)

    /// There is one root on it. It is something to carry, and not to eat there and then.
    @Test func oneIsPulledUpForItsRoot() {
        #expect(vine.gain == .supply(.root) && vine.supply == .root && vine.action == .pullUp)
    }

    /// Whoever lays a fire does not burn it, and whoever digs does not cut it in two.
    @Test func aFireKeepsClearOfIt() {
        #expect(!vine.makesWay)
        #expect(vine.isUnder(fireAtX: 20 + FireKit.radius + 0.45, z: 30) && !vine.isUnder(fireAtX: 20, z: 30 - FireKit.radius - 0.6))
    }

    @Test func thereIsAnotherOneAfterMostOfADay() {
        let now = Date()
        #expect(!ForageField.isAvailable(.vine, pickedAt: now, now: now.addingTimeInterval(ForageField.regrowthSeconds - 1)))
        #expect(ForageField.isAvailable(.vine, pickedAt: now, now: now.addingTimeInterval(ForageField.regrowthSeconds + 1)))
    }
}
