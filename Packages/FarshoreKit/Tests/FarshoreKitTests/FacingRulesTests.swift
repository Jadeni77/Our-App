import Foundation
import Testing
@testable import FarshoreKit

/// Which way the character is pointing. Pure, because "it spun the wrong way
/// round" is not a thing you want to debug by walking in circles on a phone.
struct FacingRulesTests {
    nonisolated static let all = [FacingRules.Haste.steered, .unhurried, .laden, .aiming]

    /// Turning from rest, until so many seconds are over: which way they look and how fast that changes, in every picture.
    private func turn(from start: Double = 0, to bearing: Double, _ haste: FacingRules.Haste, every dt: Double = 1.0 / 30, seconds: Double = 4) -> [(facing: Double, speed: Double)] {
        var now = (facing: start, speed: 0.0), all = [now]
        for _ in 0..<Int((seconds / dt).rounded()) {
            now = FacingRules.turn(now.facing, at: now.speed, to: bearing, haste, dt: dt)
            all.append(now)
        }
        return all
    }
    /// When they look there but for a few degrees.
    private func time(for much: Double, _ haste: FacingRules.Haste, every dt: Double = 1.0 / 30) throws -> Double {
        Double(try #require(turn(to: much, haste, every: dt).firstIndex { abs(much - $0.facing) < 0.1 })) * dt
    }

    /// The same numbers that `LocomotionRules` walks by: `x` is the sine.
    @Test func theWayIsAnAngle() {
        #expect(FacingRules.bearing(of: SIMD2(0, 2)) == 0)
        #expect(abs(FacingRules.bearing(of: SIMD2(3, 0)) - .pi / 2) < 1e-12)
        #expect(abs(FacingRules.bearing(of: SIMD2(-1, 0)) + .pi / 2) < 1e-12)
    }

    @Test(arguments: all) func theyGetThere(_ haste: FacingRules.Haste) throws {
        for much in [0.05, 1.0, -2.0, 3.0] {
            let last = try #require(turn(to: much, haste).last)
            #expect(abs(last.facing - much) < 0.001 && abs(last.speed) < 0.001, "\(much): \(last)")
        }
    }

    /// **The bug this test exists for.** Turning from just-under +pi to
    /// just-over -pi is a hair's turn the short way and almost a full circle
    /// the long way. Naive interpolation takes the long way, and the character
    /// visibly spins on the spot.
    @Test(arguments: all) func theyTakeTheShortWayAcrossTheWrapPoint(_ haste: FacingRules.Haste) {
        // From just under +pi to just over -pi: up through pi, and not down through nought.
        let up = turn(from: 3, to: -3, haste), down = turn(from: -3, to: 3, haste)
        #expect(up.allSatisfy { $0.facing >= 3 && $0.facing <= 2 * .pi - 3 + 1e-9 })
        #expect(down.allSatisfy { $0.facing <= -3 && $0.facing >= 3 - 2 * .pi - 1e-9 })
        // And also for somebody who has gone round and round.
        #expect(abs(FacingRules.left(from: 20 * .pi + 0.1, to: 0.3) - 0.2) < 1e-9)
    }

    /// Not even when a picture takes long.
    @Test(arguments: all, [1.0 / 60, 1.0 / 30, 0.1, 2]) func theyDoNotTurnPastIt(_ haste: FacingRules.Haste, every dt: Double) {
        let facings = turn(to: 2, haste, every: dt, seconds: max(4, dt * 9)).map(\.facing)
        #expect(facings.allSatisfy { $0 <= 2 + 1e-9 })
        #expect(zip(facings, facings.dropFirst()).allSatisfy { $0 <= $1 + 1e-12 })
    }

    /// **What looked like a robot.** They turned at one and the same speed, from the first picture to the last one: from nothing
    /// to all of it at once, and back to nothing.
    @Test(arguments: all) func nobodyIsAtFullSpeedAtOnceOrStopsDead(_ haste: FacingRules.Haste) throws {
        let speeds = turn(to: 2.4, haste).map(\.speed), top = try #require(speeds.max())
        #expect(top > haste.most * 0.6 && top <= haste.most)
        let changes = zip(speeds, speeds.dropFirst()).map { $1 - $0 }, start = try #require(changes.max()), stop = try -#require(changes.min())
        #expect(start < top * 0.7 && stop < top * 0.25, "\(start / top), \(stop / top)")
        // They slow down for longer than they take to get going.
        let fast = speeds.indices.filter { speeds[$0] > top * 0.9 }, first = try #require(fast.first), last = try #require(fast.last), over = try #require(speeds.lastIndex { $0 > top * 0.05 })
        #expect(over - last > first)
    }

    /// Whoever holds the stick does not want to wait. On their own nobody is in a hurry, and with a log on their shoulder nobody can be.
    @Test func theyTakeTheTimeThatItTakes() throws {
        #expect(try time(for: .pi / 2, .steered) < 0.4 && time(for: 3, .steered) < 0.55)
        #expect(try (0.55..<1.0).contains(time(for: 2.1, .unhurried)))
        #expect(try time(for: 2.1, .laden) > time(for: 2.1, .unhurried) * 1.2)
        // Nor does anybody swing a spear round with its point first.
        #expect(try time(for: 2.1, .aiming) > time(for: 2.1, .steered) * 1.5)
        #expect(try time(for: 2.1, .laden) < 1.5)
    }

    /// **And then it is over.** For seconds they went on turning by less than anybody could see, and whatever depends on where they look was never settled: how
    /// a tree falls is worked out as soon as they strike it from the same side as in the picture before.
    @Test(arguments: all) func itComesToAnEnd(_ haste: FacingRules.Haste) {
        var (facing, speed) = (0.0, 0.0), before = 1.0, pictures = 0
        while facing != before, pictures < 600 {
            before = facing
            (facing, speed) = FacingRules.turn(facing, at: speed, to: 2, haste, dt: 1.0 / 60)
            pictures += 1
        }
        #expect(Double(pictures) / 60 < 1.6 && abs(facing - 2) < 1e-9 && speed == 0, "after \(Double(pictures) / 60) s they are at \(facing)")
    }

    @Test(arguments: all) func itTakesAsLongHoweverManyPicturesThereAre(_ haste: FacingRules.Haste) throws {
        let (few, many) = (try time(for: 2.1, haste), try time(for: 2.1, haste, every: 1.0 / 120))
        #expect(abs(few - many) < 0.09, "\(few), \(many)")
    }
}
