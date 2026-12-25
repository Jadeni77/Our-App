import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// **The chain three sign bugs have already lived in**, driven end to end:
///
///     input -> LocomotionRules.displacement -> atan2 argument order
///           -> FacingRules.face -> the body's own turn -> which way it faces
///
/// None of these use a hardcoded angle. They walk the player, measure which way
/// they actually went, and check that the body points that way — so a flipped
/// sign anywhere in the chain, a clean 180° included, fails here.
@MainActor
struct PlayerNodeStepFacingTests {
    private let dt = 1.0 / 30.0

    private func player(on terrain: Terrain, x: Double = 32, z: Double = 32) throws -> (player: PlayerNode, person: Person) {
        let player = PlayerNode(), person = try #require(Person(.woman, in: .module))
        player.wear(person)
        player.place(x: x, z: z, facing: 0, on: terrain)
        return (player, person)
    }

    /// Which way the body faces, in the `(x, z)` terms `LocomotionRules` works
    /// in. Both figures are modelled looking along +z.
    private func front(of person: Person) -> SIMD2<Double> {
        let front = person.node.simdWorldTransform * SIMD4<Float>(0, 0, 1, 0)
        return simd_normalize(SIMD2(Double(front.x), Double(front.z)))
    }

    private func walk(_ player: PlayerNode, _ terrain: Terrain, input: SIMD2<Double>, heading: Double = 0, seconds: Double,
                      obstacles: Obstacles = .none) -> SIMD2<Double> {
        let start = SIMD2(player.worldX, player.worldZ)
        for _ in 0..<Int(seconds / dt) { player.step(input: input, heading: heading, dt: dt, terrain: terrain, obstacles: obstacles) }
        return SIMD2(player.worldX, player.worldZ) - start
    }

    /// **The one that matters.** Whatever the stick and the camera are doing,
    /// the body ends up pointing the way the player went.
    @Test(arguments: [
        (SIMD2<Double>(0, 1), 0.0),        // forward
        (SIMD2<Double>(0, 1), 1.3),        // forward, camera turned
        (SIMD2<Double>(0, 1), -2.4),       // …and turned the other way
        (SIMD2<Double>(1, 0), 0.0),        // sideways
        (SIMD2<Double>(-1, 0), 2.0),       // …and the other, camera turned
        (SIMD2<Double>(0, -1), 0.6),       // back toward the camera
        (SIMD2<Double>(0.7, 0.7), 3.0),    // across, near where angles wrap
        (SIMD2<Double>(-0.6, -0.8), -3.0), // …and from the far side of it
    ])
    func theBodyEndsUpFacingTheWayItWalked(input: SIMD2<Double>, heading: Double) throws {
        let terrain = Ground.flat(), (player, person) = try player(on: terrain)
        let went = walk(player, terrain, input: input, heading: heading, seconds: 5)
        #expect(simd_length(went) > 5)
        #expect(simd_dot(front(of: person), simd_normalize(went)) > 0.999, "faced \(front(of: person)), went \(went)")
    }

    /// Let go, and they stop — within a step, facing the way they were, and
    /// then not one millimetre further.
    @Test func lettingGoStopsThemWhereTheyAre() throws {
        let terrain = Ground.flat(), (player, person) = try player(on: terrain)
        _ = walk(player, terrain, input: SIMD2(1, 0), heading: 1.1, seconds: 4)
        let was = front(of: person)
        #expect(simd_length(walk(player, terrain, input: .zero, heading: 1.1, seconds: 0.6)) < 0.4)
        #expect(walk(player, terrain, input: .zero, heading: 1.1, seconds: 2) == .zero)
        #expect(simd_dot(front(of: person), was) > 0.9999)
    }

    /// Turning round is something you see happen.
    @Test func theTurnIsGradualRatherThanASnap() throws {
        let terrain = Ground.flat(), (player, _) = try player(on: terrain)
        player.step(input: SIMD2(0, -1), heading: 0, dt: dt, terrain: terrain)
        #expect(abs(player.facing) <= FacingRules.turnRatePerSecond * dt + 0.0001)
        #expect(abs(player.facing) > 0)
    }

    /// The old body has to leave the scene, or it stands at the player's feet
    /// for the rest of the session.
    @Test func changingBodiesLeavesOnlyOne() throws {
        let (player, first) = try player(on: Ground.flat()), second = try #require(Person(.man, in: .module))
        player.wear(second)
        #expect(first.node.parent == nil)
        #expect(second.node.parent === player)
        #expect(player.childNodes.count == 1)
        player.wear(nil)
        #expect(player.childNodes.isEmpty)
    }

    // MARK: - What stops them

    @Test func aTreeIsWalkedRoundAndNotThrough() throws {
        let terrain = Ground.flat(), (player, _) = try player(on: terrain)
        let trunk = Obstacle(x: 32.05, z: 36, radius: 0.4)
        var nearest = Double.infinity
        for _ in 0..<150 {
            player.step(input: SIMD2(0, 1), heading: 0, dt: dt, terrain: terrain, obstacles: Obstacles([trunk]))
            nearest = min(nearest, hypot(player.worldX - trunk.x, player.worldZ - trunk.z))
        }
        #expect(nearest >= trunk.radius + Obstacles.body - 1e-9)
        #expect(player.worldZ > 38)
    }

    /// You can walk into the sea to your chest. After that you are walking
    /// along it.
    @Test func theSeaStopsYouAtTheChest() throws {
        let terrain = Ground.drawn(seaLevel: 20) { _, z in 22 - max(z - 32, 0) * 0.25 }
        let (player, _) = try player(on: terrain)
        _ = walk(player, terrain, input: SIMD2(0, 1), seconds: 20)
        let depth = 20 - terrain.height(atX: player.worldX, z: player.worldZ)
        #expect(depth <= LocomotionRules.wadingDepth + 1e-6)
        #expect(depth > LocomotionRules.wadingDepth - 0.1)
        // Pushed at a slant, they still make way along the shore…
        #expect(abs(walk(player, terrain, input: SIMD2(0.7, 0.7), seconds: 3).x) > 1)
        // …and they can always come back out.
        #expect(walk(player, terrain, input: SIMD2(0, -1), seconds: 6).y < -4)
    }

    // MARK: - What the body does

    private func height(_ person: Person, of bone: String) throws -> Float {
        try #require(person.node.childNode(withName: "Bip01 " + bone, recursively: true)).simdWorldPosition.y - person.node.simdWorldPosition.y
    }

    /// Down on one knee, at it for a moment, and up again.
    @Test func gatheringGoesDownAndComesBackUp() throws {
        let terrain = Ground.flat(), (player, person) = try player(on: terrain)
        _ = walk(player, terrain, input: .zero, seconds: 1)
        let standing = try height(person, of: "Head")
        player.see(to: Errand(act: .gather, spot: SIMD2(34, 32), edge: 5))
        _ = walk(player, terrain, input: .zero, seconds: 1.3)
        #expect(try height(person, of: "Head") < standing - 0.3)
        // Turned to what they are reaching for.
        #expect(simd_dot(front(of: person), SIMD2(1, 0)) > 0.99)
        _ = walk(player, terrain, input: .zero, seconds: 3)
        #expect(!person.isBusy)
        #expect(abs(try height(person, of: "Head") - standing) < 0.05)
    }

    /// Nobody is ever stuck on one knee: walking off is always allowed.
    @Test func walkingOffLeavesItUnfinished() throws {
        let terrain = Ground.flat(), (player, person) = try player(on: terrain)
        player.see(to: Errand(act: .tend, spot: SIMD2(32, 34), edge: 5))
        _ = walk(player, terrain, input: .zero, seconds: 1.2)
        #expect(person.isBusy)
        let went = walk(player, terrain, input: SIMD2(1, 0), seconds: 1)
        #expect(!person.isBusy)
        #expect(simd_length(went) > 2)
        #expect(simd_dot(front(of: person), simd_normalize(went)) > 0.99)
    }

    /// Cold shows in the hands, with nothing on the screen to say so.
    @Test func theColdMakesThemShiver() throws {
        func restlessness(_ chill: Double) throws -> Float {
            let terrain = Ground.flat(), (player, person) = try player(on: terrain)
            person.chill = chill
            let hand = try #require(person.node.childNode(withName: "Bip01 L Hand", recursively: true))
            var moved: Float = 0, last = hand.simdWorldPosition
            for _ in 0..<90 {
                player.step(input: .zero, heading: 0, dt: dt, terrain: terrain)
                moved += simd_distance(hand.simdWorldPosition, last)
                last = hand.simdWorldPosition
            }
            return moved
        }
        #expect(try restlessness(1) > restlessness(0) * 3)
    }
}
