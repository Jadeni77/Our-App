import Foundation
import SceneKit
import Testing
@testable import FarshoreKit

/// What reaches the player's ears from where they stand.
@MainActor
struct ListenerTests {
    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
    }

    private func fire(_ at: SIMD2<Double>, left: Double = FireRules.full) -> Hearth { Hearth(FirePosition(id: UUID(), x: at.x, z: at.y), left: left) }

    /// Which way is right on the screen, as the camera itself has it.
    private func right(looking heading: Double) -> SIMD2<Double> {
        let camera = FollowCamera()
        camera.show(Shot(eye: .zero, aim: SIMD3(sin(heading), 0, cos(heading))))
        return SIMD2(Double(camera.simdWorldRight.x), Double(camera.simdWorldRight.z))
    }

    // MARK: - Left and right

    /// **What is on the right of the picture is in the right ear.** The other way
    /// round, everything still sounds lovely and nobody can find the sea.
    @Test(arguments: [-2.4, -0.7, 0, 0.9, 2.2]) func whatIsOnTheRightIsHeardOnTheRight(heading: Double) {
        let listener = Listener(on: Ground.flat(), springs: [], cover: nil), here = SIMD2(32.0, 32.0)
        let ahead = SIMD2(sin(heading), cos(heading)), right = right(looking: heading)
        func side(_ way: SIMD2<Double>) -> Double {
            listener.ear(at: here, looking: heading, hour: 0, hearths: [fire(here + way * 5)]).fire?.side ?? .nan
        }
        #expect(abs(side(right) - 1) < 1e-4)
        #expect(abs(side(-right) + 1) < 1e-4)
        #expect(abs(side(ahead)) < 1e-4)
        #expect(abs(side(-ahead)) < 1e-4)
        #expect(abs(side(ahead + right) - 0.5.squareRoot()) < 1e-4)
    }

    @Test func turningRoundTheSeaGoesTheOtherWay() throws {
        let terrain = try island(), listener = Listener(on: terrain, springs: [], cover: nil)
        let out = terrain.definition.outlook, here = SIMD2(terrain.landing.x, terrain.landing.z)
        func sea(_ heading: Double) -> SoundMix.Source { listener.ear(at: here, looking: heading, hour: 0, hearths: []).sea }
        #expect(sea(out).away < 40)
        #expect(abs(sea(out).side) < 0.35)
        #expect(sea(out + .pi / 2).side > 0.5, "turned to the left of it, it is on the right")
        #expect(sea(out - .pi / 2).side < -0.5)
        #expect(sea(out).away == sea(out + 2).away, "and no nearer for that")
    }

    /// From inland there is less of it, and from up on the hill less again.
    @Test func theSeaIsAsFarAwayAsItIs() throws {
        let terrain = try island(), listener = Listener(on: terrain, springs: [], cover: nil)
        func away(_ x: Double, _ z: Double) -> Double { listener.ear(at: SIMD2(x, z), looking: 0, hour: 0, hearths: []).sea.away }
        let landing = terrain.landing
        #expect(away(landing.x + 60, landing.z) > away(landing.x, landing.z) + 15)
    }

    // MARK: - The nearest of them

    @Test func onlyTheNearestSpringAndFireAreHeard() {
        let here = SIMD2(32.0, 32.0), near = here + SIMD2(0, 4), far = here + SIMD2(-9, 0)
        for order in [[near, far], [far, near]] {
            let ear = Listener(on: Ground.flat(), springs: order, cover: nil).ear(at: here, looking: 0, hour: 0, hearths: order.map { fire($0) })
            #expect(ear.spring?.away == 4)
            #expect(ear.fire?.away == 4)
        }
        let nothing = Listener(on: Ground.flat(), springs: [], cover: nil).ear(at: here, looking: 0, hour: 0, hearths: [])
        #expect(nothing.spring == nil && nothing.fire == nil)
        #expect(nothing.sea.away == .infinity)
    }

    /// The one that burns, though they are standing at the other; and one that burns low is
    /// heard to.
    @Test func aFireThatIsOutIsNotHeard() {
        let here = SIMD2(32.0, 32.0), listener = Listener(on: Ground.flat(), springs: [], cover: nil)
        func ear(_ hearths: [Hearth]) -> SoundMix.Ear { listener.ear(at: here, looking: 0, hour: 0, hearths: hearths) }
        let out = fire(here + SIMD2(0, 1), left: 0), low = fire(here + SIMD2(0, 6), left: 40)
        #expect(ear([out, low]).fire?.away == 6 && ear([low, out]).fire?.away == 6)
        #expect(ear([out, low]).blaze == FireRules.strength(40))
        #expect(ear([out]).fire == nil && ear([out]).blaze == 0)
        #expect(ear([low, fire(here + SIMD2(0, 3))]).blaze == 1, "of the one that is heard, and not of another")
    }

    /// Standing in it is nowhere to be to the left or the right of.
    @Test func whatIsUnderfootIsInTheMiddle() {
        let here = SIMD2(32.0, 32.0), ear = Listener(on: Ground.flat(), springs: [here], cover: nil).ear(at: here, looking: 1, hour: 0, hearths: [])
        #expect(ear.spring == SoundMix.Source(away: 0, side: 0))
    }

    // MARK: - The rest of it

    @Test func theHourTheHeightAndTheWoodAreAllThere() {
        let cover = GroundCover(width: 2, reach: 64, wood: [0, 255, 0, 255], rock: [0, 0, 0, 0])
        let listener = Listener(on: Ground.drawn(seaLevel: 20) { _, _ in 27 }, springs: [], cover: cover)
        let ear = listener.ear(at: SIMD2(50, 20), looking: 0, hour: 0.3, hearths: [], swimming: 0.4)
        #expect(ear.hour == 0.3)
        #expect(abs(ear.height - 7) < 0.01)
        #expect(ear.wood == 1)
        #expect(ear.swimming == 0.4)
        #expect(listener.ear(at: SIMD2(10, 20), looking: 0, hour: 0, hearths: []).wood == 0)
        #expect(listener.underfoot(at: SIMD2(50, 20)) == .leaves)
        #expect(listener.underfoot(at: SIMD2(10, 20)) == .grass)
    }

    /// A spring is water to a foot, whatever grows round it, as far as its water
    /// goes and no further.
    @Test func inASpringItIsWater() {
        let spring = SIMD2(32.0, 32.0), wooded = GroundCover(width: 1, reach: 64, wood: [255], rock: [128])
        let listener = Listener(on: Ground.drawn(seaLevel: 20) { _, _ in 27 }, springs: [SIMD2(8, 8), spring], cover: wooded)
        #expect(listener.underfoot(at: spring) == .water)
        #expect(listener.underfoot(at: spring + SIMD2(ForageField.pool - 0.1, 0)) == .water)
        #expect(listener.underfoot(at: spring - SIMD2(0, ForageField.pool + 0.1)) == .leaves)
    }

    /// Earth that somebody has turned over gives way under a foot, whatever grew there.
    @Test func dugEarthSoundsLikeSand() {
        let here = SIMD2(32.0, 32.0), wooded = GroundCover(width: 1, reach: 64, wood: [255], rock: [128])
        var terrain = Ground.drawn(seaLevel: 20) { _, _ in 27 }
        let listener = Listener(on: terrain, springs: [], cover: wooded)
        #expect(listener.underfoot(at: here) == .leaves)
        terrain.dig(here, deep: 0.3)
        listener.terrain = terrain
        #expect(listener.underfoot(at: here) == .sand && listener.underfoot(at: here + SIMD2(1, 0)) == .leaves)
    }

    /// With the picture of the ground missing there is still a beach, and a sea.
    @Test func withoutThePictureItIsSandAndGrass() throws {
        let terrain = try island(), listener = Listener(on: terrain, springs: [], cover: nil)
        #expect(listener.underfoot(at: SIMD2(terrain.landing.x, terrain.landing.z)) == .sand)
        var found: Set<GroundCover.Kind> = []
        for x in stride(from: 40.0, to: 480, by: 16) { for z in stride(from: 40.0, to: 480, by: 16) { found.insert(listener.underfoot(at: SIMD2(x, z))) } }
        #expect(found == [.sand, .grass, .rock, .water])
    }
}
