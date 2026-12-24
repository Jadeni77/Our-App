import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Where the island is too steep to walk on, and what happens there.
@MainActor
struct CliffTests {
    private let dt = 1.0 / 30

    /// Somebody who has walked that way for so long, in so many pictures a second.
    private func walked(_ terrain: Terrain, among things: Obstacles = .none, from start: SIMD2<Double> = SIMD2(32, 32), toward heading: Double,
                        seconds: Double, pictures: Double = 30) -> PlayerNode {
        let player = PlayerNode()
        player.place(x: start.x, z: start.y, facing: heading, on: terrain)
        for _ in 0..<Int(seconds * pictures) {
            player.step(input: SIMD2(0, 1), heading: heading, dt: 1 / pictures, terrain: terrain, obstacles: things)
        }
        return player
    }

    /// The real island, and what is in the way on it.
    private func island() throws -> (terrain: Terrain, things: Obstacles) {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        return (terrain, Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle)))
    }

    /// A wall stops them at its foot, however long they push. They used to walk straight up it.
    @Test(arguments: [1.5, 3.0, 8.0]) func aWallIsNotWalkedUp(_ steep: Double) {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * steep }
        let player = walked(terrain, toward: .pi / 2, seconds: 20)
        #expect(player.worldX > 39 && player.worldX < 40.2, "\(player.worldX)")
        // All of them, and not only the middle: there is no wall in their legs.
        #expect(terrain.height(atX: player.worldX + Obstacles.body, z: 32) < 20.6)
    }

    /// And an edge stops them at the top. Nobody glides down a wall.
    @Test(arguments: [1.5, 3.0, 8.0]) func nobodyWalksOverAnEdge(_ steep: Double) {
        let terrain = Ground.drawn { x, _ in 60 - max(x - 40, 0) * steep }
        let player = walked(terrain, toward: .pi / 2, seconds: 20)
        #expect(player.worldX > 39 && player.worldX < 40.2, "\(player.worldX)")
        #expect(terrain.height(atX: player.worldX + Obstacles.body, z: 32) > 59.4)
    }

    /// What is only steep is a climb, from the level on. Up it is slow, down it is not.
    @Test func aSteepSlopeIsWalkedUpAndDown() {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 34, 0) }
        let up = walked(terrain, toward: .pi / 2, seconds: 10).worldX
        #expect(up > 35.5 && up < 38, "\(up)")
        #expect(walked(terrain, from: SIMD2(46, 32), toward: -.pi / 2, seconds: 5).worldX < 34)
    }

    /// Pushed at a slant they go on along the foot of a wall, or along an edge, whichever way
    /// it runs. Stuck to it, nobody would find the way round.
    @Test(arguments: [0.0, 0.5, 1.1, 2.0, -0.7], [3.0, -3.0]) func alongAWallTheyKeepGoing(_ turn: Double, _ steep: Double) {
        let into = SIMD2(sin(turn), cos(turn)), along = SIMD2(into.y, -into.x)
        let terrain = Ground.drawn { x, z in 50 + max((SIMD2(x, z) - 32 - into).dot(into), 0) * steep }
        for side in [1.0, -1.0] {
            let start = SIMD2(32.0, 32) - along * side * 9, way = into + along * side
            let player = walked(terrain, from: start, toward: atan2(way.x, way.y), seconds: 5)
            let went = SIMD2(player.worldX, player.worldZ) - start
            // Half of what they push goes into the wall, and nothing comes back from it.
            let share = went.dot(along) * side / (LocomotionRules.walkSpeed * 5)
            #expect(share > 0.4 && share < 0.72, "\(share)")
            #expect(abs(terrain.height(atX: player.worldX, z: player.worldZ) - 50) < 0.8)
        }
    }

    /// And they face the way they really go. Pushed into the wall and looking at it, they
    /// would slide along it sideways.
    @Test(arguments: [0.3, 0.6, 0.8, 0.95, 1.2], [1.0, -1.0]) func theyFaceTheWayTheyGoAlongAWall(_ slant: Double, _ side: Double) {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * 3 }
        let heading = atan2(sin(slant), cos(slant) * side)
        let player = walked(terrain, from: SIMD2(39, 32 - side * 12), toward: heading, seconds: 2)
        var least = 1.0, twitch = 0.0, wobble = 0.0
        for _ in 0..<60 {
            let was = (facing: player.facing, x: player.worldX)
            player.step(input: SIMD2(0, 1), heading: heading, dt: dt, terrain: terrain)
            least = min(least, cos(player.facing) * side)
            twitch = max(twitch, abs(player.facing - was.facing))
            wobble = max(wobble, abs(player.worldX - was.x))
        }
        #expect(least > 0.99, "\(least)")
        // Steadily, too: every step finds its own way along the wall, and none of that shows.
        #expect(twitch < 0.015, "\(twitch)")
        #expect(wobble < 0.005, "\(wobble)")
    }

    /// Walked straight at a wall they stand there and look at it.
    @Test func headOnTheyKeepLookingAtTheWall() {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * 3 }
        let player = walked(terrain, toward: .pi / 2, seconds: 8)
        #expect(player.worldX > 39)
        #expect(abs(player.facing - .pi / 2) < 0.02, "\(player.facing)")
    }

    /// **What stands at the foot of a wall pushes nobody onto it.** Going round a trunk they
    /// come out to one side of where they were going, and that is where they have to be able
    /// to stand.
    @Test func aTrunkAtTheFootOfAWallPushesNobodyOntoIt() {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * 3 }, trunk = Obstacles([Obstacle(x: 39.45, z: 36, radius: 0.4)])
        let player = PlayerNode()
        player.place(x: 39.5, z: 33, on: terrain)
        #expect(LocomotionRules.canStand(atX: 39.5, z: 33, on: terrain))
        for _ in 0..<150 {
            player.step(input: SIMD2(0, 1), heading: 0, dt: dt, terrain: terrain, obstacles: trunk)
            #expect(LocomotionRules.canStand(atX: player.worldX, z: player.worldZ, on: terrain), "(\(player.worldX), \(player.worldZ))")
        }
    }

    /// **Between a tree and a cliff they come to rest.** Turned into the trunk they came out of
    /// it behind where they had been, went forward again in the next picture, and trembled
    /// there for as long as anybody pushed.
    @Test func betweenATreeAndACliffTheyComeToRest() throws {
        let (terrain, things) = try island()
        let player = walked(terrain, among: things, from: SIMD2(257, 113), toward: 3.665, seconds: 4)
        var went = 0.0
        for _ in 0..<60 {
            let was = SIMD2(player.worldX, player.worldZ)
            player.step(input: SIMD2(0, 1), heading: 3.665, dt: dt, terrain: terrain, obstacles: things)
            went += simd_distance(was, SIMD2(player.worldX, player.worldZ))
        }
        #expect(went < 0.01, "\(went) m in two seconds")
    }

    /// **A picture that takes long carries nobody over a cliff.** In a tenth of a second they go
    /// nearly thirty centimetres, and only where that ends is looked at: here it was beyond the
    /// last bit of a wall, on a ledge with no way off it.
    @Test(arguments: [1.047, 1.309]) func aLongPictureCarriesNobodyOverACliff(_ heading: Double) throws {
        let (terrain, things) = try island()
        func end(pictures: Double) -> SIMD2<Double> {
            let player = walked(terrain, among: things, from: SIMD2(453, 165), toward: heading, seconds: 6, pictures: pictures)
            return SIMD2(player.worldX, player.worldZ)
        }
        let slow = end(pictures: 10), steady = end(pictures: 30)
        #expect(simd_distance(slow, steady) < 0.5, "\(slow), and \(steady) in many short ones")
    }

    /// Put down somewhere else they start afresh.
    @Test func putDownSomewhereElseTheyForgetTheWall() {
        let terrain = Ground.drawn { x, _ in 20 + max(x - 40, 0) * 3 }
        let player = walked(terrain, from: SIMD2(39, 20), toward: 0.8, seconds: 2)
        #expect(player.facing < 0.1)
        player.place(x: 20, z: 32, facing: 0.8, on: terrain)
        player.step(input: SIMD2(0, 1), heading: 0.8, dt: dt, terrain: terrain)
        #expect(abs(player.facing - 0.8) < 1e-6, "\(player.facing)")
    }

    /// Somebody who is on a cliff all the same is not stuck there.
    @Test func whoeverIsOnACliffGetsOffIt() {
        let terrain = Ground.drawn { x, _ in 20 + min(max(x - 28, 0), 8) * 4 }
        #expect(!LocomotionRules.canStand(atX: 32, z: 32, on: terrain))
        #expect(walked(terrain, toward: -.pi / 2, seconds: 3).worldX < 27)
    }

    /// The steepest they walk on is nearly all rock to look at, and what is steeper is
    /// nothing else. What stops them can be seen.
    @Test func whatStopsThemLooksLikeRock() {
        let steep = 1 - 1 / (1 + LocomotionRules.steepest * LocomotionRules.steepest).squareRoot()
        #expect(steep > GroundCover.rock.all && steep < GroundCover.rock.all + 0.05, "\(steep)")
    }
}

private extension SIMD2<Double> {
    func dot(_ other: SIMD2<Double>) -> Double { simd_dot(self, other) }
}
