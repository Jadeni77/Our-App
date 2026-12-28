import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How a night goes by before the eyes of whoever sleeps through it.
struct NightTests {
    private static let frame = 1.0 / 60
    private let shelter = Shelter(id: UUID(), place: .init(x: 32, z: 32, yaw: 0), logs: [])
    private func night() -> Night { Night(in: shelter, seen: Bedside(of: shelter, on: Ground.flat(), among: .none), from: shelter.spot(0, Shelter.front), day: 3) }

    private struct Picture { let dark: Double, change: Night.Change?, isAsleep: Bool, haste: Double, at: Double }
    /// Picture by picture, with somebody who is woken so long after it began, until it is over.
    private func pictures(_ night: inout Night, wokenAt: Double = 6, by need: Need? = nil, for seconds: Double = 20) -> [Picture] {
        var seen: [Picture] = []
        while !night.isOver, Double(seen.count) * Self.frame < seconds {
            let at = Double(seen.count) * Self.frame, change = night.step(Self.frame)
            if at >= wokenAt { night.wake(by: need) }
            seen.append(Picture(dark: night.dark, change: change, isAsleep: night.isAsleep, haste: night.haste(left: .infinity), at: at))
        }
        return seen
    }

    /// **Nobody sees somebody be somewhere else at once.** They lie down and get up while it is dark before their eyes, and it stays dark for a moment then.
    @Test func whatChangesDoesSoInTheDark() throws {
        var night = night()
        let seen = pictures(&night), changes = seen.indices.filter { seen[$0].change != nil }
        #expect(night.isOver)
        #expect(changes.map { seen[$0].change } == [.lies, .stands])
        for n in changes {
            #expect(seen[n - 1].dark > 0.9 && seen[n...].prefix(12).allSatisfy { $0.dark == 1 }, "\(seen[(n - 1)...].prefix(12).map(\.dark))")
        }
        #expect(seen.contains { $0.isAsleep && $0.dark == 0 } && seen.last?.dark == 0, "there is something to be seen while they sleep, and when they are up")
    }

    /// It takes about as long as eyes do that fall shut, and there is no picture in which it is dark all at once.
    @Test func itGetsDarkBitByBit() {
        var night = night()
        let darks = pictures(&night).map(\.dark)
        #expect(zip(darks, darks.dropFirst()).allSatisfy { abs($1 - $0) < 0.04 })
        #expect(darks.prefix(20).allSatisfy { $0 == 0 }, "they get down first")
        #expect(darks.first == 0 && darks.allSatisfy { (0...1).contains($0) })
    }

    /// They are asleep from the picture on in which they lie there, until the one in which they get up.
    @Test func theyAreAsleepWhileTheyLieThere() throws {
        var night = night()
        let seen = pictures(&night), lies = try #require(seen.firstIndex { $0.change == .lies }), stands = try #require(seen.firstIndex { $0.change == .stands })
        #expect(seen.indices.filter { seen[$0].isAsleep } == Array(lies..<stands))
    }

    /// **The hours go by while they sleep, and only then.**
    @Test func theHoursGoByWhileTheySleep() throws {
        var night = night()
        let seen = pictures(&night)
        #expect(seen.filter { !$0.isAsleep || $0.at > 6.1 }.allSatisfy { $0.haste == 1 }, "somebody who is awake, or about to be, lives as fast as anybody")
        #expect(seen.contains { $0.haste > 40 })
        let hastes = seen.filter { $0.at < 6 }.map(\.haste), steps = zip(hastes, hastes.dropFirst()).map { (one: Double, next: Double) -> Double in next - one }
        #expect(steps.allSatisfy { $0 > -1e-9 && $0 < 1.8 }, "it begins slowly: \(steps)")
        // They are seen lying there, a moment, before anything races.
        let first = try #require(seen.first { $0.isAsleep && $0.dark < 0.5 })
        #expect(first.haste < 25, "\(first.haste)")
    }

    /// Nobody is woken before they have had a look at it: a second tap on the same spot is not meant for that.
    @Test func nobodyIsWokenAtOnce() throws {
        var night = night()
        let seen = pictures(&night, wokenAt: 0), lies = try #require(seen.first { $0.change == .lies }), stands = try #require(seen.first { $0.change == .stands })
        #expect((1.6...2.6).contains(stands.at - lies.at), "\(stands.at - lies.at) s")
    }

    /// What woke them stays the reason, and not what comes after it.
    @Test func itIsTheFirstThingThatWokeThem() {
        var night = night()
        while !night.isSound { _ = night.step(Self.frame) }
        #expect(night.wokenBy == nil)
        night.wake(by: .warmth)
        night.wake(by: .water)
        night.wake()
        #expect(night.wokenBy == .warmth && !night.isSound)
        while !night.isOver { _ = night.step(Self.frame) }
        #expect(night.wokenBy == .warmth)
    }

    /// Whoever walks off before they are asleep has never been, however far their eyes were shut.
    @Test(arguments: [0.1, 0.5, 0.9]) func theyCanThinkBetterOfIt(after: Double) {
        var night = night(), darkest = 0.0, last = 0.0
        for _ in 0..<Int(after / Self.frame) { #expect(night.step(Self.frame) == nil) }
        last = night.dark
        for _ in 0..<120 where !night.isOver {
            night.leave()
            #expect(night.step(Self.frame) == nil && !night.isAsleep)
            #expect(abs(night.dark - last) < 0.04)
            (darkest, last) = (max(darkest, night.dark), night.dark)
        }
        #expect(night.isOver && night.dark == 0 && darkest < 1)
    }

    /// Nor does anybody leave who is asleep: they are woken.
    @Test func whoeverIsAsleepDoesNotWalkOff() {
        var night = night()
        while !night.isSound { _ = night.step(Self.frame) }
        night.leave()
        #expect(night.isAsleep && night.isSound)
    }

    /// The camera comes a little nearer, and nobody can tell when.
    @Test func itComesNearerBitByBit() {
        var night = night(), last = 0.0
        while !night.isAsleep { _ = night.step(Self.frame); #expect(night.creep == 0) }
        for _ in 0..<Int(8 / Self.frame) {
            _ = night.step(Self.frame)
            #expect(night.creep >= last && night.creep - last < 0.003 && night.creep < 1)
            last = night.creep
        }
        #expect(last > 0.3)
    }
}
