import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The one camera that is the title, and then the arrival, and then the game.
struct CinemaTests {
    private let there = Shot(eye: SIMD3(0, 2, 0), aim: SIMD3(0, 1, 10)), over = Shot(eye: SIMD3(10, 4, 0), aim: SIMD3(0, 1, 10), fov: 40)

    private func arriving(after seconds: Double) -> Cinema {
        var cinema = Cinema(.title)
        cinema.go(to: .follow, from: over, over: 4)
        for _ in 0..<Int((seconds * 30).rounded()) { cinema.advance(by: 1.0 / 30) }
        return cinema
    }

    @Test func nothingIsPlayedUntilTheCameraIsThere() {
        #expect(!Cinema(.title).isPlaying)
        #expect(!Cinema(.portrait).isPlaying)
        #expect(!arriving(after: 3.8).isPlaying)
        #expect(arriving(after: 4.1).isPlaying)
        #expect(Cinema(.follow).isPlaying)
    }

    /// No cut: it sets off from exactly what was on the screen and ends on
    /// exactly what the player will see.
    @Test func itLeavesFromWhereItWasAndArrivesWhereItIsGoing() {
        #expect(arriving(after: 0).shot(toward: there) == over)
        #expect(arriving(after: 5).shot(toward: there) == there)
        let last = arriving(after: 3.97).shot(toward: there)
        #expect(simd_distance(last.eye, there.eye) < 0.01, "and does not jump the last of it")
    }

    /// **The night ends as the camera lands.** Dawn is where every session's
    /// clock starts, so an arrival that ended at any other hour would be a jump
    /// in the light on the first frame of the game.
    @Test func theNightGoesByOnTheWayAndEndsAtDawn() throws {
        let hours = try stride(from: 0.0, through: 3.9, by: 0.1).map { try #require(arriving(after: $0).hour) }
        #expect(abs(hours[0] - Cinema.titleHour) < 0.000_001)
        #expect(zip(hours, hours.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(try #require(hours.last) > 0.999)
        #expect(arriving(after: 4.1).hour == nil, "and then the clock says")
        #expect(Cinema(.title).hour == Cinema.titleHour)
        #expect(Cinema.titleHour < SessionClock.duskFraction, "the title is sunset and not after it")
    }

    /// With nowhere to come from, or no time to do it in, it is simply there.
    @Test func aCutIsACut() {
        var cinema = Cinema(.title)
        cinema.go(to: .follow, from: nil, over: 4)
        #expect(cinema.isPlaying)
        cinema.go(to: .portrait, from: over, over: 0)
        #expect(cinema.isThere)
        #expect(cinema.shot(toward: there) == there)
    }

    @Test func theCloudsHurryOnlyOnTheWay() {
        #expect(Cinema(.title).haste == 1)
        #expect(arriving(after: 2).haste > 30)
        #expect(arriving(after: 5).haste == 1)
    }
}

struct StagingTests {
    /// The loading screen draws its line where the title's sea will end, so this
    /// has to be where it does.
    @Test func theHorizonIsWhereTheSeaEnds() {
        let level = Staging(eye: SIMD3(0, 0, 2), aim: SIMD3(10, 0, 2), fov: 40, drift: 0)
        #expect(abs(level.horizon - 0.5) < 0.000_001)
        // Half the picture is 20° here, so looking 20° up puts it at the bottom.
        let up = Staging(eye: .zero, aim: SIMD3(10, 0, 10 * tan(20 * .pi / 180)), fov: 40, drift: 0)
        #expect(abs(up.horizon - 1) < 0.000_001)
        #expect((0.4...0.8).contains(Staging.title.horizon))
    }

    /// The same picture from every camp: turn the outlook and the shot turns.
    @Test func aShotGoesWithTheWayTheCampLooks() {
        let fire = SIMD3(3.0, 1, 7), staging = Staging(eye: SIMD3(-6, 2, 1), aim: SIMD3(10, 0, 2), fov: 40, drift: 0)
        for heading in [0.0, 1, -2.4] {
            let shot = staging.shot(of: fire, looking: heading, drifting: 0)
            let ahead = SIMD3(sin(heading), 0, cos(heading))
            #expect(abs(simd_dot(shot.eye - fire, ahead) - -6) < 0.000_001)
            // To the right as the camera sees it, which is not the way x grows.
            #expect(abs(simd_dot(shot.eye - fire, SIMD3(-cos(heading), 0, sin(heading))) - 2) < 0.000_001)
            #expect(abs(simd_distance(shot.eye, fire) - (36 + 4 + 1).squareRoot()) < 0.000_001)
        }
    }

    /// Out to sea from a beach, and never into the hill behind it.
    @Test func aCampLooksTowardTheWater() {
        // Sea to the east, and a hill going up everywhere else. Far enough from
        // the landing to have to work it out.
        let beach = Ground.drawn(seaLevel: 20) { x, z in x > 14 ? 10 : 22 + z * 0.5 + max(6 - x, 0) }
        let heading = Outlook.best(from: .landing(SIMD2(4, 3)), on: beach)
        // East is +x. Left to itself it would look north, into the hill.
        #expect(sin(heading) > 0.5, "it looks \(heading)")
    }

    /// At the landing it is the way the bay was drawn to be seen.
    @Test func theLandingLooksTheWayItWasDrawnTo() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        #expect(Outlook.best(from: .landing(SIMD2(terrain.landing.x, terrain.landing.z)), on: terrain) == terrain.definition.outlook)
    }

    /// The camera is never underground, wherever the camp is.
    @Test func aShotIsLiftedOutOfTheGround() {
        let ground = Ground.flat(at: 50)
        let sunk = Shot(eye: SIMD3(32, 48, 32), aim: SIMD3(40, 51, 32))
        #expect(sunk.clear(of: ground).eye.y > 50.2)
        let high = Shot(eye: SIMD3(32, 60, 32), aim: SIMD3(40, 51, 32))
        #expect(high.clear(of: ground) == high)
    }
}

struct BreathTests {
    /// Seen on a cold night and just before sunrise, and never at noon.
    @Test func itIsSeenInTheColdAndNotByDay() {
        #expect(Breath.bite(at: 0.4) == 0)
        #expect(Breath.bite(at: SessionClock.duskFraction - 0.01) == 0)
        #expect(Breath.bite(at: 0.95) == 1)
        #expect(Breath.bite(at: 0.01) > 0.4, "the first minutes of a day are the coldest")
    }
}
