import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What the hour does to the light. All of it is one pure function, so all of
/// it can be asked about at any moment of the day.
struct SkyStateTests {
    /// A thousand moments, dawn to dawn.
    private let day = (0..<1000).map { Double($0) / 1000 }

    /// **The sun goes down when the clock says night.** The rules double your
    /// cold after dark; a sky that was still light then would make that
    /// unexplainable, on an island with no meters to explain it.
    @Test func theSunIsUpExactlyWhileTheClockSaysDay() {
        let clock = SessionClock(startedAt: Date(timeIntervalSince1970: 0))
        for time in day where abs(time - SessionClock.duskFraction) > 0.002 && time > 0.002 {
            let now = clock.startedAt.addingTimeInterval(time * SessionClock.dayLength)
            #expect((SkyState(timeOfDay: time).sun.y > 0) == !clock.isNight(at: now), "at \(time)")
        }
    }

    @Test func itRisesInTheEastAndSetsInTheWest() {
        #expect(SkyState(timeOfDay: 0.02).sun.x > 0.5)
        #expect(SkyState(timeOfDay: 0.70).sun.x < -0.5)
    }

    /// Nothing jumps. The day is a list of moments with mixing in between, and
    /// one mistyped time in that list is a flash.
    @Test func noMomentIsFarFromTheOneBefore() {
        let states = day.map(SkyState.init)
        for (i, (a, b)) in zip(states, states.dropFirst() + [states[0]]).enumerated() {
            #expect(simd_distance(a.zenith, b.zenith) < 0.03, "zenith at \(day[i])")
            #expect(simd_distance(a.horizon, b.horizon) < 0.06, "horizon at \(day[i])")
            #expect(abs(a.exposure - b.exposure) < 0.03, "exposure at \(day[i])")
            #expect(abs(a.keyIntensity - b.keyIntensity) < 130, "key light at \(day[i])")
            #expect(abs(a.ambientIntensity - b.ambientIntensity) < 12, "ambient at \(day[i])")
        }
    }

    /// One light throws every shadow, and it is the sun by day and the moon by
    /// night. The moment it changes hands has to be a moment when it is off, or
    /// every shadow on the island swings round at once.
    @Test func theShadowsChangeSidesInTheDark() {
        let states = day.map(SkyState.init)
        for (i, (a, b)) in zip(states, states.dropFirst()).enumerated() where simd_dot(a.key, b.key) < 0.95 {
            #expect(max(a.keyIntensity, b.keyIntensity) < 1, "at \(day[i])")
        }
        // …and it does change hands, twice, or this tested nothing.
        #expect(zip(states, states.dropFirst()).filter { simd_dot($0.key, $1.key) < 0.95 }.count == 2)
    }

    @Test func theLightAlwaysComesFromAbove() {
        for state in day.map(SkyState.init) where state.keyIntensity > 1 { #expect(state.key.y > 0) }
    }

    /// Most of the light at noon is from the sun, some of it early in the morning, and none of it when the sun has gone and the moon is not up.
    @Test func someOfTheLightIsFromTheSun() {
        #expect((0.65...0.8).contains(SkyState(timeOfDay: 0.36).sunshine))
        #expect((0.2...0.45).contains(SkyState(timeOfDay: 0.05).sunshine))
        #expect(SkyState(timeOfDay: SkyState.handover).sunshine < 0.01 && SkyState(timeOfDay: 0.86).sunshine > 0.5)
        for state in day.map(SkyState.init) { #expect((0...1).contains(state.sunshine)) }
    }

    /// Night is darker than day by a long way, and never black: an island you
    /// cannot see is one you put down.
    @Test func nightIsDarkAndNeverBlack() {
        let noon = SkyState(timeOfDay: 0.36), midnight = SkyState(timeOfDay: 0.86)
        #expect(midnight.keyIntensity < noon.keyIntensity * 0.2)
        #expect(midnight.keyIntensity + midnight.ambientIntensity > 100)
        #expect(midnight.stars == 1)
        #expect(noon.stars == 0)
    }

    /// How much of what you see is by firelight follows the same clock.
    @Test func firelightTakesOverAsTheSkyGoesOut() {
        #expect(FireKit.darkness(SkyState(timeOfDay: 0.36)) == 0)
        #expect(FireKit.darkness(SkyState(timeOfDay: 0.86)) == 1)
        let dusk = FireKit.darkness(SkyState(timeOfDay: 0.745))
        #expect(dusk > 0.2 && dusk < 1)
    }

    @Test func aDayLaterItIsTheSame() {
        #expect(SkyState(timeOfDay: 0.31) == SkyState(timeOfDay: 1.31 - 1))
        #expect(simd_distance(SkyState(timeOfDay: 0.31).zenith, SkyState(timeOfDay: 7.31).zenith) < 1e-5)
    }
}
