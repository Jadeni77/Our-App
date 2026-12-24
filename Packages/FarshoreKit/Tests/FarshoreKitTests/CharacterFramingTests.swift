import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Where the camera stands and what it is aimed at.
@MainActor
struct CharacterFramingTests {
    /// Follows a player standing at the middle of that ground.
    private func framed(on terrain: Terrain, heading: Double, pitch: Double = FollowCamera.restingPitch,
                        around obstacles: Obstacles = .none) -> (camera: FollowCamera, player: PlayerNode, aim: SIMD3<Float>) {
        let player = PlayerNode(), camera = FollowCamera()
        player.place(x: 32, z: 32, facing: heading, on: terrain)
        camera.follow(player, heading: heading, pitch: pitch, over: terrain, around: obstacles)
        let right = SIMD3<Float>(Float(-cos(heading)), 0, Float(sin(heading)))
        return (camera, player, player.simdPosition + SIMD3(0, Float(FollowCamera.lookAtHeight), 0) + right * Float(FollowCamera.shoulder))
    }

    /// **The number the camera aims by is about a body, so it is checked against
    /// the bodies.** Aimed at the head, the figure sinks into the bottom third
    /// of the picture and the rest is sky; aimed at the hips, the island goes.
    @Test(arguments: Person.Who.allCases)
    func theCameraAimsBetweenTheHipsAndTheHeadOfWhoeverIsThere(who: Person.Who) throws {
        let figure = try #require(Figure(named: "person-\(who.rawValue)", in: .module))
        let places = figure.joints(of: try #require(figure.clips["idle"]).pose(at: 0)).places
        let aim = Float(FollowCamera.lookAtHeight)
        #expect(aim < places[try #require(figure.bone("Head"))].y + 0.05)
        #expect(aim > places[try #require(figure.bone("Pelvis"))].y + 0.25)
        #expect(FollowCamera.lookAtHeight < figure.height)
    }

    /// End to end: the node really is pointed at that spot.
    @Test(arguments: [0.0, 0.7, 2.6, -1.9])
    func theCameraPointsWhereItSaysItDoes(heading: Double) {
        let (camera, _, aim) = framed(on: Ground.flat(), heading: heading)
        let intended = simd_normalize(aim - camera.simdPosition)
        #expect(simd_distance(camera.simdWorldFront, intended) < 0.001)
        #expect(abs(Double(simd_distance(aim, camera.simdPosition)) - FollowCamera.distance) < 0.01)
    }

    /// A camera is made looking along -z, and SceneKit turns it to face exactly the
    /// other way by leaving it as it is.
    @Test(arguments: [0.0, 1e-7, .pi, -.pi / 2], [0.0, 0.3]) func theCameraTurnsAllTheWayRound(heading: Double, pitch: Double) {
        let camera = FollowCamera(), way = SIMD3(sin(heading) * cos(pitch), -sin(pitch), cos(heading) * cos(pitch))
        camera.show(Shot(eye: SIMD3(240, 14, 262), aim: SIMD3(240, 14, 262) + way * 4))
        #expect(simd_distance(camera.simdWorldFront, SIMD3<Float>(way)) < 1e-3)
        #expect(simd_distance(camera.simdWorldRight, SIMD3(Float(-cos(heading)), 0, Float(sin(heading)))) < 1e-3)
        #expect(camera.simdWorldUp.y > 0.9)
    }

    /// The player stands to the left of what they are looking at, from every
    /// side. Flip one sign and they are on the right at some headings and in
    /// the way at others.
    @Test(arguments: [0.0, 1.2, 3.0, -2.2])
    func thePlayerStandsToTheLeftOfTheMiddle(heading: Double) {
        let (camera, player, _) = framed(on: Ground.flat(), heading: heading)
        let across = simd_dot(player.simdPosition - camera.simdPosition, camera.simdWorldRight)
        #expect(across < -0.3 && across > -0.6)
    }

    /// Up to the waist in the sea and looking up at the shore: the camera
    /// swings down behind them, and has to stop at the water.
    @Test(arguments: [-0.42, -0.2, 0.0, 0.16])
    func theCameraStaysOutOfTheSea(pitch: Double) {
        let sea = 12.0, terrain = Ground.drawn(seaLevel: sea) { _, _ in sea - 1.1 }
        let (camera, player, _) = framed(on: terrain, heading: 0.4, pitch: pitch)
        #expect(Double(player.position.y) < sea - 1)
        #expect(Double(camera.simdPosition.y) >= sea + FollowCamera.clearance - 0.001)
        // The same goes for a shot that somebody set up beforehand.
        let staged = Shot(eye: SIMD3(32, sea - 0.5, 32), aim: SIMD3(32, 20, 40)).clear(of: terrain)
        #expect(staged.eye.y >= sea + FollowCamera.clearance - 0.001)
    }

    /// Looking up from the shallows brings the camera in. Lifted out of the
    /// water instead, it would be looking somewhere else.
    @Test func wadingTheViewTiltsAsFarAsItWasAsked() {
        let sea = 12.0, terrain = Ground.drawn(seaLevel: sea) { _, _ in sea - 0.5 }
        let (camera, _, aim) = framed(on: terrain, heading: 0.4, pitch: -0.2)
        let back = camera.simdPosition - aim
        #expect(abs(Double(back.y / simd_length(back)) - sin(-0.2)) < 0.001)
        #expect(Double(camera.simdPosition.y) >= sea + FollowCamera.clearance - 0.001)
    }

    /// With a hill at the player's back the camera comes in, rather than
    /// looking at the island from inside it.
    @Test func aHillBehindBringsTheCameraIn() {
        // Facing +z with the ground climbing steeply behind.
        let terrain = Ground.drawn { _, z in 20 + max(31 - z, 0) * 1.6 }
        let (camera, _, aim) = framed(on: terrain, heading: 0)
        #expect(Double(simd_distance(aim, camera.simdPosition)) < FollowCamera.distance - 0.5)
        let ground = terrain.height(atX: Double(camera.simdPosition.x), z: Double(camera.simdPosition.z))
        #expect(Double(camera.simdPosition.y) - ground > FollowCamera.clearance - 0.01)
    }

    /// Looking up from low down, the camera would be under the grass.
    @Test func theCameraIsNeverUnderTheGround() {
        for pitch in stride(from: FollowCamera.pitchRange.lowerBound, through: FollowCamera.pitchRange.upperBound, by: 0.1) {
            for heading in stride(from: 0.0, to: 6.2, by: 0.5) {
                let terrain = Ground.drawn { x, z in 30 + sin(x * 0.4) * 2 + cos(z * 0.3) * 2 }
                let camera = framed(on: terrain, heading: heading, pitch: pitch).camera
                let ground = terrain.height(atX: Double(camera.simdPosition.x), z: Double(camera.simdPosition.z))
                #expect(Double(camera.simdPosition.y) - ground > FollowCamera.clearance - 0.01, "pitch \(pitch), heading \(heading)")
            }
        }
    }

    /// A boulder does the same as a hill. A trunk does not: it is told apart by
    /// having no top, and it thins out in front of the camera instead.
    @Test func aBoulderBehindBringsTheCameraInAndATrunkDoesNot() {
        let boulder = Obstacles([Obstacle(x: 32, z: 28.4, radius: 1.4, top: 3)])
        let trunk = Obstacles([Obstacle(x: 32, z: 28.4, radius: 1.4)])
        func reach(_ obstacles: Obstacles) -> Double {
            let (camera, _, aim) = framed(on: Ground.flat(), heading: 0, around: obstacles)
            return Double(simd_distance(aim, camera.simdPosition))
        }
        #expect(reach(boulder) < FollowCamera.distance - 0.5)
        #expect(abs(reach(trunk) - FollowCamera.distance) < 0.01)
    }

    /// A step up is a rise of the picture and not a jolt in it, and it is over
    /// inside a second.
    @Test func aStepIsSmoothedAndThenCaughtUpWith() {
        let player = PlayerNode(), camera = FollowCamera(), terrain = Ground.drawn { x, _ in x < 40 ? 20 : 21 }
        player.place(x: 32, z: 32, on: terrain)
        camera.follow(player, heading: 0)
        let low = camera.simdPosition.y
        player.place(x: 44, z: 32, on: terrain)
        camera.follow(player, heading: 0, dt: 1.0 / 30)
        #expect(camera.simdPosition.y - low < 0.5)
        for _ in 0..<30 { camera.follow(player, heading: 0, dt: 1.0 / 30) }
        #expect(abs(camera.simdPosition.y - low - 1) < 0.01)
        // …and a cut goes there at once.
        player.place(x: 32, z: 32, on: terrain)
        camera.follow(player, heading: 0)
        #expect(abs(camera.simdPosition.y - low) < 0.001)
    }
}
