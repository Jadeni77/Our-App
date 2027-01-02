import Foundation
import Testing
@testable import FarshoreKit

/// What is heard from where, and how loudly.
struct SoundMixTests {
    private func ear(_ change: (inout SoundMix.Ear) -> Void) -> SoundMix.Ear {
        var ear = SoundMix.Ear()
        change(&ear)
        return ear
    }

    private func decibels(_ bed: SoundMix.Bed, _ change: (inout SoundMix.Ear) -> Void) -> Double {
        20 * log10(SoundMix.level(of: bed, for: ear(change)).loud)
    }

    private let hours = stride(from: 0.0, to: 1, by: 0.01)
    private let noon = 0.36, midnight = 0.86

    // MARK: - The sea

    @Test func theSeaIsLoudestAtTheWaterAndNeverQuiteGone() {
        let away = [0.0, 5, 20, 60, 150].map { away in decibels(.surf) { $0.sea = .init(away: away) } }
        #expect(abs(away[0]) < 0.5)
        #expect(zip(away, away.dropFirst()).allSatisfy { $0 > $1 + 1 })
        #expect((-26 ... -16).contains(away[4]), "\(away[4])")
        #expect(decibels(.surf) { _ in } == -.infinity, "where there is no sea")
    }

    /// From inland it is a roar, not a hiss heard through cotton wool.
    @Test func farFromTheWaterOnlyTheLowPartOfItArrives() {
        let near = SoundMix.level(of: .surf, for: ear { $0.sea = .init(away: 0) }), far = SoundMix.level(of: .surf, for: ear { $0.sea = .init(away: 120) })
        #expect(near.top > 10_000)
        #expect(far.top < 3_000)
    }

    // MARK: - The hours

    @Test func birdsAreForTheDayAndCricketsForTheNight() {
        #expect(decibels(.birds) { $0.hour = noon; $0.wood = 1 } > -20)
        #expect(decibels(.crickets) { $0.hour = noon; $0.wood = 1 } == -.infinity)
        #expect(decibels(.birds) { $0.hour = midnight; $0.wood = 1 } == -.infinity)
        #expect(decibels(.crickets) { $0.hour = midnight; $0.wood = 1 } > -20)
    }

    /// First light is when they all sing at once.
    @Test func theBirdsAreLoudestAtDawn() {
        let dawn = decibels(.birds) { $0.hour = 0.02; $0.wood = 1 }
        #expect(dawn > decibels(.birds) { $0.hour = noon; $0.wood = 1 } + 3)
    }

    /// Between the last bird and the first cricket there must be no hole.
    @Test func thereIsAlwaysSomethingAlive() {
        for hour in hours {
            let loudest = max(decibels(.birds) { $0.hour = hour; $0.wood = 1 }, decibels(.crickets) { $0.hour = hour; $0.wood = 1 })
            #expect(loudest > -26, "\(hour): \(loudest)")
        }
    }

    /// A day ends where the next begins, and nothing may jump there, nor at any
    /// other hour.
    @Test(arguments: SoundMix.Bed.allCases) func nothingJumpsAsTheHoursPass(_ bed: SoundMix.Bed) {
        let all = (0...1000).map { i in
            SoundMix.level(of: bed, for: ear { $0.hour = Double(i % 1000) / 1000; $0.wood = 0.5; $0.sea = .init(away: 20); $0.fire = .init(away: 3); $0.spring = .init(away: 3) }).loud
        }
        #expect(zip(all, all.dropFirst()).allSatisfy { abs($0 - $1) < 0.03 })
        #expect(all.contains { $0 > 0.01 })
    }

    // MARK: - Places

    @Test func birdsAreInTheWoods() {
        #expect(decibels(.birds) { $0.hour = noon; $0.wood = 1 } > decibels(.birds) { $0.hour = noon } + 5)
    }

    @Test func theWindIsStrongestOutInTheOpenHighUp() {
        let beach = decibels(.wind) { $0.height = 2 }, top = decibels(.wind) { $0.height = 45 }, under = decibels(.wind) { $0.height = 2; $0.wood = 1 }
        #expect(top > beach + 6)
        #expect(under < beach - 2)
        #expect(beach > -24, "it never stops altogether")
    }

    /// It can be heard to be running out, from beside it and with their back to it.
    @Test func aFireThatBurnsLowIsQuieter() {
        let loud = [1.0, 0.6, 0.3].map { blaze in decibels(.fire) { $0.fire = .init(away: 2); $0.blaze = blaze } }
        #expect(loud[1] < loud[0] - 3 && loud[2] < loud[1] - 3 && loud[2] > loud[0] - 14, "\(loud)")
        #expect(SoundMix.level(of: .fire, for: ear { $0.fire = .init(away: 2); $0.blaze = 0 }).loud == 0)
    }

    @Test(arguments: [SoundMix.Bed.fire, .spring]) func aSmallSoundIsOnlyHeardNearby(_ bed: SoundMix.Bed) {
        func loud(_ away: Double) -> Double {
            decibels(bed) { if bed == .fire { $0.fire = .init(away: away) } else { $0.spring = .init(away: away) } }
        }
        #expect(loud(1.5) > -9)
        #expect(loud(3) > loud(8) + 6)
        #expect(loud(8) > -30, "not heard until you are on top of it")
        #expect(loud(22) == -.infinity)
        #expect(decibels(bed) { _ in } == -.infinity)
    }

    // MARK: - What is in between

    @Test func openEyesAndNothingOverItIsAllOfIt() {
        #expect(SoundMix.through(.open, swimming: 0) == SoundMix.Level(loud: 1))
    }

    /// A menu takes the top off it and leaves it there; closed eyes leave nothing.
    @Test func aMenuMufflesItAndClosedEyesEndIt() {
        let muffled = SoundMix.through(.muffled, swimming: 0)
        #expect((-14 ... -5).contains(20 * log10(muffled.loud)) && muffled.top < 1_000)
        #expect(SoundMix.through(.shut, swimming: 0).loud == 0)
        #expect(SoundMix.through(.shut, swimming: 1).loud == 0)
    }

    /// The nearer to going out the less there is of it, a little at a time.
    @Test func goingUnderIsGradual() {
        let all = stride(from: 0.0, through: 1, by: 0.05).map { SoundMix.through(.open, swimming: $0) }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.loud > $1.loud && $0.top > $1.top && $0.top < $1.top * 1.25 })
        #expect(all.last!.loud > 0.4 && all.last!.top < 1_000)
    }

    // MARK: - Sides

    @Test(arguments: [SoundMix.Bed.fire, .spring, .surf]) func aThingOnTheRightIsHeardOnTheRight(_ bed: SoundMix.Bed) {
        func pan(_ side: Double, away: Double = 6) -> Double {
            let source = SoundMix.Source(away: away, side: side)
            return SoundMix.level(of: bed, for: ear { $0.fire = source; $0.spring = source; $0.sea = source }).pan
        }
        #expect(pan(1) > 0.3)
        #expect(pan(-1) < -0.3)
        #expect(pan(0) == 0)
        #expect((-1...1).contains(pan(1, away: 500)))
        #expect(abs(pan(1, away: 0.2)) < 0.15, "standing on it, it is on neither side")
    }

    // MARK: - Things that happen

    /// The farther away it happens the less of it gets here, without an end to it, and it is heard where it is.
    @Test func whatHappensFartherAwayIsSofter() {
        for noise in [Noise.thunk, .gull] {
            let levels = stride(from: 0.0, through: 160, by: 2).map { SoundMix.reaching(noise, from: .init(away: $0, side: 0.5)) }
            #expect(levels.first?.loud == 1 && zip(levels, levels.dropFirst()).allSatisfy { $0.loud >= $1.loud })
            let near = SoundMix.reaching(noise, from: .init(away: 20)).loud, far = SoundMix.reaching(noise, from: .init(away: 80)).loud
            #expect(far < near / 2 && far > 0.05, "\(near) and \(far)")
            #expect(SoundMix.reaching(noise, from: .init(away: 20, side: 1)).pan > 0.3 && SoundMix.reaching(noise, from: .init(away: 20, side: -1)).pan < -0.3)
        }
    }

    /// **A gull is heard all over the bay**, where nothing else that short is heard any more.
    @Test func aGullIsHeardFromFarAway() {
        #expect(SoundMix.carries(.gull) > 150 && SoundMix.carries(.wings) < 50)
        let gull = SoundMix.reaching(.gull, from: .init(away: 100)).loud, wings = SoundMix.reaching(.wings, from: .init(away: 100)).loud
        #expect(gull > 2 * wings && gull < 0.25, "\(gull) and \(wings)")
    }

    /// A mixer turns things down and never up, and asked to it says nothing.
    @Test func nothingHasToBeLouderThanItWasRecorded() {
        let luck = SoundMix.times(1.5)
        for noise in SoundGraph.everyNoise + [.step(.rock, hurry: 1)] { #expect(SoundMix.level(of: noise) * luck <= 1, "\(noise)") }
        for bed in SoundMix.Bed.allCases {
            for hour in hours {
                let most = SoundMix.level(of: bed, for: ear { $0.hour = hour; $0.sea = .init(away: 0); $0.spring = .init(away: 0); $0.fire = .init(away: 0); $0.wood = 1; $0.height = 60 })
                let open = SoundMix.level(of: bed, for: ear { $0.hour = hour; $0.sea = .init(away: 0); $0.height = 60 })
                #expect(max(most.loud, open.loud) <= 1, "\(bed) at \(hour)")
            }
        }
    }

    /// Running is heard over walking, and neither is louder than what is done
    /// with the hands, which is what the player pressed a button for.
    @Test func feetAreHeardAndDoNotDrownAnythingOut() {
        let walking = SoundMix.level(of: .step(.sand, hurry: 0)), running = SoundMix.level(of: .step(.sand, hurry: 1))
        #expect(running > walking * 1.3)
        #expect(running < SoundMix.level(of: .drink))
        #expect(walking > 0.05)
    }

    /// **Nobody has to keep their eyes on the float:** that one has taken it is heard over that one has tried it, and both over somebody who walks there. And whoever is back in the sea
    /// makes more of it than whoever leaves it.
    @Test func aBiteIsHeardOverANibble() {
        let level = SoundMix.level(of:) as (Noise) -> Double, nibble = level(.nibble), walks = level(.step(.sand, hurry: 0))
        #expect(level(.gulp) > nibble * 1.5 && level(.thrash) > nibble * 1.5 && level(.plop) > nibble && nibble > walks)
        #expect(level(.leap(isDown: true)) > level(.leap(isDown: false)) * 2)
    }

    /// **A tree that comes down is the loudest thing there is on the island**, and gets louder until its trunk is on the ground.
    /// As every recording is cut to one loudness, this is what decides it. Nobody but themselves hears their heart.
    @Test func nothingIsLouderThanATreeThatComesDown() {
        let fall: [Noise] = [.crack, .crown, .thud], levels = fall.map(SoundMix.level(of:))
        #expect(levels[0] < levels[1] && levels[1] < levels[2])
        for noise in SoundGraph.everyNoise where !(fall + [.heartOne, .heartTwo]).contains(noise) { #expect(SoundMix.level(of: noise) <= levels[0], "\(noise)") }
    }
}

/// The one bird that is heard and never seen.
struct OwlTests {
    /// Everything it called in so many minutes of standing in one place.
    private func heard(minutes: Double, seed: UInt64 = 7, _ ear: SoundMix.Ear = SoundMix.Ear(hour: 0.86, sea: .init(away: 10), wood: 1)) -> [(at: Double, call: Owl.Call)] {
        var owl = Owl(seed: seed), all: [(Double, Owl.Call)] = []
        for frame in 0..<Int(minutes * 60 * 30) {
            if let call = owl.next(after: 1.0 / 30, for: ear) { all.append((Double(frame) / 30, call)) }
        }
        return all
    }

    @Test func anOwlCallsByNightInTheWood() {
        let calls = heard(minutes: 20)
        #expect((6...40).contains(calls.count), "\(calls.count)")
        #expect(heard(minutes: 20, SoundMix.Ear(hour: 0.86, sea: .init(away: 10))).isEmpty, "out on the sand")
        #expect(heard(minutes: 20, SoundMix.Ear(hour: 0.4, wood: 1)).isEmpty, "by day")
    }

    /// Now and then, and never the same way twice: a call every minute
    /// from the same place would be a machine.
    @Test func noTwoCallsAreAlike() {
        let calls = heard(minutes: 60), waits = zip(calls, calls.dropFirst()).map { $1.at - $0.at }
        #expect(waits.allSatisfy { $0 > 30 })
        #expect((waits.max() ?? 0) > (waits.min() ?? 0) * 1.5)
        #expect(Set(calls.map { Int($0.call.side * 10) }).count > 5)
        #expect(Set(calls.map { Int($0.call.loud * 20) }).count > 5)
        #expect(calls.allSatisfy { (-1...1).contains($0.call.side) && (0.05...1).contains($0.call.loud) })
    }

    /// Not at once, every time the game is opened.
    @Test func theFirstIsNotRightAway() {
        for seed in 1...20 {
            let first = heard(minutes: 4, seed: UInt64(seed)).first
            #expect((first?.at ?? 0) > 12, "seed \(seed)")
        }
    }
}
