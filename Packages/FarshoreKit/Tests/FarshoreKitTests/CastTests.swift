import Foundation
import Testing
@testable import FarshoreKit

/// How far somebody gets with throwing their spear, whatever they are asked for and whenever.
struct CastTests {
    private static let picture = 1.0 / 60

    /// - Returns: how long it took until that, if it came to it.
    private func live(_ cast: inout Cast, for seconds: Double, until: (Cast) -> Bool = { _ in false }) -> (after: Double?, taken: Int, thrown: Int) {
        var taken = 0, thrown = 0
        for n in 0..<Int((seconds / Self.picture).rounded()) {
            let news = cast.go(on: Self.picture)
            if news.hasTaken { taken += 1 }
            if news.hasThrown { thrown += 1 }
            if until(cast) { return (Double(n + 1) * Self.picture, taken, thrown) }
        }
        return (nil, taken, thrown)
    }

    /// It takes them a moment to get it off their back and over their shoulder. Then they stand like that for as long as somebody likes.
    @Test func theyDrawBackAndWait() throws {
        var cast = Cast()
        let ready = live(&cast, for: 3) { $0.isReady }
        #expect(try #require(ready.after) > 0.7 && ready.after! < 1.2 && ready.taken == 1, "\(ready)")
        var isStill = true
        let stood = live(&cast, for: 20) { cast in
            isStill = isStill && cast.isReady && cast.hand == 1 && cast.drawn == 1 && cast.isAtWork
            return false
        }
        #expect(isStill && stood.thrown == 0 && !cast.isOver)
    }

    /// Off it goes, once, and a moment after they are told to. Then they stand as they stood before.
    @Test(arguments: [0.0, 0.4, 1.3, 2.9]) func letGoTheyThrowIt(after wait: Double) throws {
        var cast = Cast()
        _ = live(&cast, for: 3) { $0.isReady }
        _ = live(&cast, for: wait)
        cast.letGo()
        #expect(!cast.isReady)
        let off = live(&cast, for: 1) { $0.isAway }
        #expect(try #require(off.after) > 0.2 && off.after! < 0.45 && off.thrown == 1, "\(off)")
        // As if they had been told once more.
        cast.letGo()
        let end = live(&cast, for: 3) { $0.isOver }
        #expect(try #require(end.after) < 1.8 && end.thrown == 0 && !cast.isAtWork, "\(end)")
    }

    /// Before they have drawn back there is nothing to let go of: it goes back to where it was.
    @Test(arguments: [0.05, 0.3, 0.6]) func letGoTooEarlyTheyPutItBack(after early: Double) throws {
        var cast = Cast()
        _ = live(&cast, for: early)
        #expect(!cast.isReady)
        cast.letGo()
        let end = live(&cast, for: 4) { $0.isOver }
        #expect(try #require(end.after) < 2 && end.thrown == 0 && cast.hand == 0 && cast.drawn == 0, "\(end)")
    }

    @Test func theyLowerIt() throws {
        var cast = Cast()
        _ = live(&cast, for: 2)
        cast.lower()
        #expect(!cast.isReady)
        // The hand stays on it until it is where it was.
        var isHeld = true
        let end = live(&cast, for: 4) { cast in
            isHeld = isHeld && (cast.drawn == 0 || cast.hand == 1)
            return cast.isOver
        }
        #expect(try #require(end.after) < 2.2 && end.thrown == 0 && isHeld, "\(end)")
    }

    /// Asked again on the way back they go on from there, and are there sooner than from the beginning.
    @Test func askedAgainTheyGoOnFromThere() throws {
        var cast = Cast()
        let first = live(&cast, for: 3) { $0.isReady }
        cast.lower()
        _ = live(&cast, for: 0.3)
        cast.again()
        let ready = live(&cast, for: 2) { $0.isReady }
        #expect(try #require(ready.after) < first.after! - 0.1 && ready.taken == 0, "\(ready), and \(first) from the beginning")
        cast.letGo()
        #expect(live(&cast, for: 2).thrown == 1)
    }

    /// What they have fetched is on their back before they aim it again. On its way there it does not go where it is thrown from.
    @Test func whatTheyHaveFetchedIsOnTheirBackFirst() throws {
        var cast = Cast(fetching: false, in: 0.5)
        _ = try #require(live(&cast, for: 4) { $0.isSwung && $0.drawn < 0.7 }.after)
        cast.again()
        let ready = live(&cast, for: 4) { $0.isReady }
        #expect(ready.after == nil && cast.isOver)
    }

    /// Nobody stands there like a statue while they aim, and nobody sways either: some pictures of the recording, back and forth.
    @Test func theyBreatheAsTheyWait() {
        var cast = Cast()
        _ = live(&cast, for: 3) { $0.isReady }
        var pictures: [Double] = []
        _ = live(&cast, for: 4) { pictures.append($0.picture); return false }
        #expect((1.0...4.0).contains(pictures.max()! - pictures.min()!), "\(pictures.max()! - pictures.min()!)")
    }

    /// Told to stop in the middle of it, they do for as long as anybody could. After that it is off.
    @Test func atTheLastMomentItIsOff() {
        var ends: [Int] = []
        for n in 0..<24 {
            var cast = Cast()
            _ = live(&cast, for: 2)
            cast.letGo()
            var thrown = live(&cast, for: Double(n) * Self.picture).thrown
            cast.lower()
            thrown += live(&cast, for: 4).thrown
            ends.append(thrown)
            #expect(cast.isOver, "\(n) pictures after they let go")
        }
        #expect(ends.first == 0 && ends.last == 1 && ends == ends.sorted(), "\(ends)")
    }

    /// Whoever walks off does not come back to it, and is done with it sooner.
    @Test func whoeverWalksOffIsDoneWithIt() throws {
        var thrown = Cast()
        _ = live(&thrown, for: 2)
        thrown.letGo()
        _ = live(&thrown, for: 1) { $0.isAway }
        thrown.leave()
        #expect(try #require(live(&thrown, for: 2) { $0.isOver }.after) < 0.7)
        var drawn = Cast()
        _ = live(&drawn, for: 2)
        drawn.leave()
        let end = live(&drawn, for: 3) { $0.isOver }
        #expect(try #require(end.after) < 2.2 && end.thrown == 0)
    }

    /// **It is heard as it comes off their back and as it goes back there, and through the air with the arm that throws it**: that is before they
    /// have let go of it, and not at all if they never do.
    @Test func itIsHeardAsItGoes() throws {
        func heard(_ cast: inout Cast, for seconds: Double) -> [(what: Noise, at: Double)] {
            var all: [(Noise, Double)] = []
            for n in 0..<Int((seconds / Self.picture).rounded()) { if let noise = cast.go(on: Self.picture).noise { all.append((noise, Double(n + 1) * Self.picture)) } }
            return all
        }
        var thrown = Cast(), hand = Cast()
        let first = heard(&thrown, for: 2), taken = try #require(live(&hand, for: 2) { $0.hand == 1 }.after)
        #expect(first.map(\.what) == [.cord] && abs(first[0].at - taken) < 0.001, "\(first), and their hand is on it after \(taken) s")
        var other = thrown
        thrown.letGo()
        other.letGo()
        let off = try #require(live(&other, for: 1) { $0.isAway }.after), swish = heard(&thrown, for: 3)
        #expect(swish.map(\.what) == [.swish] && (0.07...0.16).contains(off - swish[0].at), "\(swish), and it is off after \(off) s")

        var lowered = Cast()
        _ = live(&lowered, for: 2)
        lowered.lower()
        var same = lowered
        let there = try #require(live(&same, for: 3) { $0.drawn == 0 }.after), back = heard(&lowered, for: 3)
        #expect(back.map(\.what) == [.cord] && abs(back[0].at - there) < 0.001, "\(back)")
        // On the way from where it was it is not off their back, and what they pull it out of is heard elsewhere.
        var fetched = Cast(fetching: false, in: 0.8)
        let hung = heard(&fetched, for: 6)
        #expect(hung.map(\.what) == [.cord] && hung[0].at > 1.6, "\(hung)")
    }

    /// Nothing of it goes from one place to another at once, whatever they are asked for.
    @Test func nothingOfItJumps() {
        var random = SeededRandom(seed: 11), worst = (hand: Float(0), drawn: Float(0), body: Float(0), picture: 0.0), starts = 0.0
        for _ in 0..<60 {
            var cast = Cast(), last = 0.0
            for _ in 0..<600 {
                let was = cast
                switch random.nextDouble() {
                case ..<0.012: cast.letGo()
                case ..<0.020: cast.lower()
                case ..<0.030: cast.again()
                default: break
                }
                _ = cast.go(on: Self.picture)
                if cast.isOver { break }
                worst.hand = max(worst.hand, abs(cast.hand - was.hand))
                worst.drawn = max(worst.drawn, abs(cast.drawn - was.drawn))
                worst.body = max(worst.body, abs(cast.body - was.body))
                let on = cast.picture - was.picture
                worst.picture = max(worst.picture, abs(on))
                starts = max(starts, abs(on - last))
                last = on
            }
        }
        #expect(worst.hand < 0.14 && worst.drawn < 0.09 && worst.body < 0.12, "\(worst)")
        // Where they are drawn back, and where they stand again, they are as still as that anyway.
        #expect(worst.picture < 4.5 && starts < 1.6, "\(worst.picture) pictures at once, and \(starts) more than the one before")
    }

    /// One that they have just made is in nothing that they would have to get it out of: whoever walks off with it does so at once.
    @Test func whatTheyHaveMadeIsNotStuck() {
        var cast = Cast.made, stuck = 0
        #expect(!cast.isStuck && cast.hand == 1)
        _ = live(&cast, for: 2) { cast in
            stuck += cast.isStuck ? 1 : 0
            return false
        }
        #expect(stuck == 0 && cast.isOver)
    }

    /// Half as many pictures a second, and it takes as long.
    @Test func atThirtyPicturesASecondItIsTheSame() {
        func times(_ picture: Double) -> [Double] {
            var cast = Cast(), long = 0.0, times: [Double] = []
            func live(until: () -> Bool) { while !until(), long < 9 { _ = cast.go(on: picture); long += picture }; times.append(long) }
            live { cast.isReady }
            cast.letGo()
            live { cast.isAway }
            live { cast.isOver }
            return times
        }
        for (one, other) in zip(times(1.0 / 60), times(1.0 / 30)) { #expect(abs(one - other) < 0.09, "\(one) s and \(other) s") }
    }
}
