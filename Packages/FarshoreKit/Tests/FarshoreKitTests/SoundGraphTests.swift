import AVFoundation
import os
import Testing
@testable import FarshoreKit

/// The mixer, listened to with a ruler: the sound is drawn out of it by hand,
/// far faster than it could be played, and measured. Nothing comes out of a
/// loudspeaker.
@Suite(.serialized) struct SoundGraphTests {
    /// What came out: both ears.
    private struct Heard {
        var left: [Float] = []
        var right: [Float] = []

        static func decibels(_ power: Double) -> Double { 10 * log10(max(power, 1e-12)) }
        private static func power(_ side: ArraySlice<Float>) -> Double {
            side.isEmpty ? 0 : side.reduce(0) { $0 + Double($1) * Double($1) } / Double(side.count)
        }

        var loud: Double { Self.decibels((Self.power(left[...]) + Self.power(right[...])) / 2) }
        var leftLoud: Double { Self.decibels(Self.power(left[...])) }
        var rightLoud: Double { Self.decibels(Self.power(right[...])) }
        var peak: Float { max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0) }
        /// To an ear, and not to a ruler.
        var loudness: Double { Loudness.of([left, right]) }

        /// The hiss of it and nothing else, which is the first thing a wall takes
        /// away: how each sample differs from the one before.
        var hiss: Heard {
            func edges(_ side: [Float]) -> [Float] { zip(side, side.dropFirst()).map { $1 - $0 } }
            return Heard(left: edges(edges(left)), right: edges(edges(right)))
        }

        /// Cut up into pieces this long.
        func pieces(_ seconds: Double) -> [Heard] {
            let size = Int(seconds * SoundGraph.rate)
            return stride(from: 0, to: left.count - size + 1, by: size).map { Heard(left: Array(left[$0..<($0 + size)]), right: Array(right[$0..<($0 + size)])) }
        }
    }

    private func graph(seed: UInt64 = 5) throws -> SoundGraph {
        let graph = SoundGraph(seed: seed, isDrawnByHand: true)
        try graph.start()
        return graph
    }

    /// Goes on for so long and hands back what there was to hear.
    @discardableResult
    private func listen(_ graph: SoundGraph, for seconds: Double, _ ear: SoundMix.Ear) throws -> Heard {
        var heard = Heard()
        let frames = AVAudioFrameCount(SoundGraph.rate / 30)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: graph.engine.manualRenderingFormat, frameCapacity: frames))
        for _ in 0..<Int((seconds * 30).rounded()) {
            graph.advance(by: 1.0 / 30, for: ear)
            #expect(try graph.engine.renderOffline(frames, to: buffer) == .success)
            let sides = try #require(buffer.floatChannelData)
            heard.left += UnsafeBufferPointer(start: sides[0], count: Int(buffer.frameLength))
            heard.right += UnsafeBufferPointer(start: sides[1], count: Int(buffer.frameLength))
        }
        return heard
    }

    /// Nowhere near anything, in the middle of the night, with nothing about.
    private var nowhere: SoundMix.Ear { SoundMix.Ear(hour: 0.4, wood: 0) }

    // MARK: - The files

    /// **Whatever was recorded is there to be heard.** A noise that is missing from the list of all of them is not read, and says nothing
    /// for good: nobody but an ear would ever notice.
    @Test func everyRecordingThereIsBelongsToSomethingThatIsPlayed() throws {
        let folder = try #require(Bundle.module.resourceURL), all = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let files = Set(all.filter { $0.hasPrefix("sound-") }.map { $0.replacingOccurrences(of: ".m4a", with: "") })
        let played = Set(SoundGraph.everyNoise.map(\.file) + SoundMix.Bed.allCases.map { "sound-\($0.rawValue)" })
        #expect(files.count > 30)
        #expect(files == played, "\(files.symmetricDifference(played).sorted())")
    }

    /// A long recording has eight footsteps in it, one after another in slots of
    /// one length. Counted wrong, each would begin in the middle of another.
    @Test(arguments: SoundGraph.everyNoise) func everyTakeBeginsWithItsSoundAndEndsInSilence(_ noise: Noise) throws {
        let takes = SoundGraph.takes(of: noise)
        #expect(takes.count == noise.takes)
        for samples in try samples(of: takes) {
            let peak = samples.map(abs).max() ?? 0
            #expect(peak > 0.2)
            let begins = Double(samples.firstIndex { abs($0) > peak * 0.2 } ?? 0) / SoundGraph.rate
            // Wood creaks before it breaks, and leaves are in the air before they are on the ground.
            #expect(begins < ([.crack, .crown].contains(noise) ? 0.45 : 0.2), "\(noise) begins after \(begins) s")
            #expect(samples.prefix(40).allSatisfy { abs($0) < peak * 0.2 }, "\(noise) begins in the middle")
            #expect(samples.suffix(200).allSatisfy { abs($0) < peak * 0.05 }, "\(noise) is cut off")
        }
    }

    private func samples(of takes: [AVAudioPCMBuffer]) throws -> [[Float]] {
        try takes.map { Array(UnsafeBufferPointer(start: try #require($0.floatChannelData)[0], count: Int($0.frameLength))) }
    }

    /// **As loud as each other in the file**, all of them, so that how loud a thing
    /// is can be decided in `SoundMix` and nowhere else. A step on rock is one hard
    /// knock, and has to be let down lower than sand before it is as loud.
    @Test func everyShortSoundIsCutToOneLoudness() throws {
        var all: [(noise: Noise, loudness: Double)] = []
        for noise in SoundGraph.everyNoise {
            for take in try samples(of: SoundGraph.takes(of: noise)) { all.append((noise, Loudness.of([take], window: 0.1))) }
        }
        let usual = all.map(\.loudness).sorted()[all.count / 2]
        for (noise, loudness) in all { #expect(abs(loudness - usual) < 1, "\(noise): \(loudness), and \(usual) is usual") }
    }

    /// Sticks, stones, berries, one stick after the other on a fire, a dozen stones round one, and stroke after
    /// stroke at a tree: with one recording of it, that would soon be all there is to hear.
    @Test(arguments: [Noise.stick, .stone, .feed, .pick, .clack, .chop, .crack, .cord, .swish, .thunk, .stab, .clatter, .pull, .sizzle, .bite, .plop, .nibble, .gulp, .thrash, .flap, .creak]) func whatIsDoneOverAndOverSoundsDifferentEachTime(_ noise: Noise) throws {
        let takes = try samples(of: SoundGraph.takes(of: noise)), graph = try graph()
        #expect(takes.count > 1 && Set(takes).count == takes.count)
        let heard = try (0..<60).map { _ in try #require(graph.play(noise)) }
        #expect(zip(heard, heard.dropFirst()).allSatisfy { $0 != $1 } && Set(heard).count == takes.count, "\(heard)")
    }

    /// **It is heard when it is seen.** A stick lands on the others and a stone in the sack a good
    /// while after they were taken off the ground, and both are in the one recording.
    @Test(arguments: [(Noise.stick, Person.Act.stick), (.stone, .stone)]) func whatTheyPutAwayIsHeardWhenItGetsThere(_ noise: Noise, _ act: Person.Act) throws {
        let there = try #require(Hands.away(for: act)), hundredth = Int(SoundGraph.rate / 100)
        for take in try samples(of: SoundGraph.takes(of: noise)) {
            let loud = stride(from: 0, to: take.count - hundredth, by: hundredth).map { from in take[from..<(from + hundredth)].map(abs).max() ?? 0 }, most = loud.max() ?? 0
            let before = Int(there * 100) - 25, lands = try #require(loud.indices.first { $0 >= before && loud[$0] > most * 0.25 })
            #expect(abs(Double(lands) / 100 - there) < 0.06, "it is there after \(there) s, and heard after \(Double(lands) / 100)")
        }
    }

    /// **A stone is heard when it is down**, and has gone quiet before the next one is.
    @Test func aStoneIsHeardThereAndThen() throws {
        for take in try samples(of: SoundGraph.takes(of: .clack)) {
            let peak = take.map(abs).max() ?? 0, begins = try #require(take.firstIndex { abs($0) > peak * 0.2 }), ends = try #require(take.lastIndex { abs($0) > peak * 0.05 })
            #expect(Double(begins) / SoundGraph.rate < 0.02 && Double(ends) / SoundGraph.rate < Laying.stones[1] - Laying.stones[0], "from \(begins) to \(ends)")
        }
    }

    /// **An axe is heard when it hits**, and has gone quiet before the next stroke comes down. And so is a spear, whatever that hits.
    @Test(arguments: [Noise.chop, .thunk, .stab, .clatter, .struck]) func aStrokeIsHeardThereAndThen(_ noise: Noise) throws {
        for take in try samples(of: SoundGraph.takes(of: noise)) {
            let peak = take.map(abs).max() ?? 0, begins = try #require(take.firstIndex { abs($0) > peak * 0.5 }), ends = try #require(take.lastIndex { abs($0) > peak * 0.05 })
            #expect(Double(begins) / SoundGraph.rate < 0.015 && Double(ends) / SoundGraph.rate < 0.4, "from \(begins) to \(ends)")
        }
    }

    /// **A bite is loudest when the piece comes off**, a tenth of a second after it begins, and it is over before the next one.
    @Test func aBiteIsLoudestWhenThePieceComesOff() throws {
        let part = Int(SoundGraph.rate / 50)
        for take in try samples(of: SoundGraph.takes(of: .bite)) {
            let loud = stride(from: 0, to: take.count - part, by: part).map { from in (take[from..<(from + part)].reduce(0) { $0 + $1 * $1 } / Float(part)).squareRoot() }, most = loud.max() ?? 0
            let high = loud.indices.filter { loud[$0] > most * 0.6 }, middle = Double(high.reduce(0, +)) / Double(high.count) / 50 + 0.01, ends = try #require(loud.lastIndex { $0 > most * 0.1 })
            #expect(abs(middle - 0.1) < 0.045 && Double(ends) / 50 < 0.3, "it is loudest after \(middle) s, and over after \(Double(ends) / 50)")
        }
    }

    /// Fat goes on hissing until the next drop of it, and nothing of that begins or ends all at once.
    @Test func theFatHissesUntilTheNextOfIt() throws {
        let part = Int(SoundGraph.rate / 50), next = zip(Roasting.drips.dropFirst(), Roasting.drips).map { $0 - $1 }.max()!
        for take in try samples(of: SoundGraph.takes(of: .sizzle)) {
            let loud = stride(from: 0, to: take.count - part, by: part).map { from in (take[from..<(from + part)].reduce(0) { $0 + $1 * $1 } / Float(part)).squareRoot() }, usual = loud.sorted()[loud.count / 2]
            #expect(loud[0] < usual * 0.3 && loud[Int(next * 50)] > usual * 0.3 && loud.last! < usual * 0.3, "\(loud.map { ($0 / usual * 100).rounded() })")
        }
    }

    /// **A spear through the air is loudest as it leaves their hand**, and comes up until then: it is played as their arm sets off.
    @Test func aSpearIsLoudestAsItLeavesTheirHand() throws {
        var cast = Cast(), begins: Double?, leaves: Double?
        for n in 0..<600 where leaves == nil {
            if cast.isReady { cast.letGo() }
            let news = cast.go(on: 1.0 / 120)
            if news.noise == .swish { begins = Double(n) / 120 }
            if news.hasThrown { leaves = Double(n) / 120 }
        }
        let after = try #require(leaves) - (try #require(begins)), part = Int(SoundGraph.rate / 50)
        for take in try samples(of: SoundGraph.takes(of: .swish)) {
            let loud = stride(from: 0, to: take.count - part, by: part).map { from in (take[from..<(from + part)].reduce(0) { $0 + $1 * $1 } / Float(part)).squareRoot() }, most = loud.max() ?? 0
            let high = loud.indices.filter { loud[$0] > most * 0.8 }, middle = Double(high.reduce(0, +)) / Double(high.count) / 50
            #expect(abs(middle - after) < 0.05 && loud[0] < most * 0.35, "it is off after \(after) s, and that is loudest after \(middle)")
        }
    }

    /// **The leaves hit the ground when they are seen to.** They are in the air for a while before that, and it is
    /// one recording: see `Fall`.
    @Test func theCrownIsDownWhenItIsSeenToBe() throws {
        let take = try #require(try samples(of: SoundGraph.takes(of: .crown)).first), most = try #require(take.indices.max { abs(take[$0]) < abs(take[$1]) })
        // From its first leaf on the ground to its trunk there it takes a fifth of a second.
        #expect((0.55...0.85).contains(Double(most) / SoundGraph.rate), "after \(Double(most) / SoundGraph.rate) s")
    }

    /// **A fish on the cord is heard to flap when it is seen to.** One fit of it is one recording, and the loudest of that is in the middle of it.
    @Test func itIsHeardToFlapWhenItIsSeenTo() throws {
        let part = Int(SoundGraph.rate / 50)
        for take in try samples(of: SoundGraph.takes(of: .flap)) {
            let loud = stride(from: 0, to: take.count - part, by: part).map { from in (take[from..<(from + part)].reduce(0) { $0 + $1 * $1 } / Float(part)).squareRoot() }
            let most = try #require(loud.indices.max { loud[$0] < loud[$1] })
            #expect(abs(Double(most) / 50 + 0.01 - Hooking.slaps) < 0.05, "it is loudest after \(Double(most) / 50) s")
        }
    }

    /// A float that is gone is gone at once, and so is one that is only tried: whoever hears that has a second and a half to do something about it.
    @Test(arguments: [Noise.plop, .nibble, .gulp, .thrash, .leap(isDown: true), .creak]) func whatTheyWaitForIsHeardAtOnce(_ noise: Noise) throws {
        for take in try samples(of: SoundGraph.takes(of: noise)) {
            let peak = take.map(abs).max() ?? 0, begins = try #require(take.firstIndex { abs($0) > peak * 0.35 })
            #expect(Double(begins) / SoundGraph.rate < 0.11, "\(noise) after \(Double(begins) / SoundGraph.rate) s")
        }
    }

    /// A heart is lower than a phone's own loudspeaker goes, which is to about two
    /// hundred hertz. Some of it has to be higher than that, or it is only heard by
    /// whoever has headphones. And so it is with what goes under in the sea.
    @Test(arguments: [Noise.heartOne, .heartTwo, .plop, .gulp]) func aPhoneCanSoundTheHeart(_ half: Noise) throws {
        for take in try samples(of: SoundGraph.takes(of: half)) {
            let left = Loudness.above(200, in: take)
            #expect(left > -8, "\(left) dB of it is left")
        }
    }

    // MARK: - The island

    @Test func theSeaIsHeardFromWhereItIs() throws {
        let graph = try graph()
        func loud(_ away: Double, _ side: Double) throws -> Heard {
            let ear = SoundMix.Ear(hour: 0.4, sea: .init(away: away, side: side))
            try listen(graph, for: 4, ear)
            return try listen(graph, for: 6, ear)
        }
        let here = try loud(0, 0), far = try loud(60, 0), right = try loud(20, 0.64), left = try loud(20, -0.64)
        #expect(here.loud > -30)
        #expect(here.loud > far.loud + 8)
        #expect(right.rightLoud > right.leftLoud + 3)
        #expect(left.leftLoud > left.rightLoud + 3)
    }

    /// Turned round, the sea has to be in the other ear by the time the picture has
    /// got there, or it seems to be coming along with them. In a moment, though, and
    /// not from one instant to the next.
    @Test func turningRoundTheSoundTurnsWithThePicture() throws {
        /// How much more there is on the right than on the left, in decibels, at
        /// the moment they turn and then for each quarter of a second.
        func balance(from before: Double, to after: Double) throws -> [Double] {
            let graph = try graph()
            func sea(_ side: Double) -> SoundMix.Ear { SoundMix.Ear(hour: 0.4, sea: .init(away: 20, side: side)) }
            try listen(graph, for: 5, sea(before))
            return try [1.0 / 30, 0.25, 0.25].map { seconds in
                let heard = try listen(graph, for: seconds, sea(after))
                return heard.rightLoud - heard.leftLoud
            }
        }
        // A wave breaks at one end or the other. What is asked is how much of it
        // is the turning, so it is held against the same waves straight ahead.
        let turned = try balance(from: 1, to: -1), ahead = try balance(from: 0, to: 0)
        #expect(turned[0] > ahead[0] + 3, "\(turned) turned, \(ahead) straight ahead")
        #expect(turned[2] < ahead[2] - 5, "\(turned) turned, \(ahead) straight ahead")
    }

    /// The air and the trees between take the hiss out of it before they take the
    /// roar.
    @Test func fromInlandTheSeaHasLostItsTop() throws {
        /// The sea and nothing else, which is everything less the same moment
        /// without it.
        func sea(from away: Double) throws -> Heard {
            func heard(_ away: Double) throws -> Heard {
                let graph = try graph(), ear = SoundMix.Ear(hour: 0.4, sea: .init(away: away))
                try listen(graph, for: 4, ear)
                return try listen(graph, for: 5, ear)
            }
            let all = try heard(away), rest = try heard(.infinity)
            return Heard(left: zip(all.left, rest.left).map { $0 - $1 }, right: zip(all.right, rest.right).map { $0 - $1 })
        }
        let here = try sea(from: 0), far = try sea(from: 60)
        #expect(far.loud > -60, "or there is nothing to compare")
        #expect(here.hiss.loud - here.loud > far.hiss.loud - far.loud + 6)
    }

    /// Round the end of a recording and back to its beginning, with nothing to
    /// hear there: no hole, and no bump.
    @Test func whatGoesRoundHasNoSeam() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.86, wood: 1)
        try listen(graph, for: 5, ear)
        let pieces = try listen(graph, for: 36, ear).hiss.pieces(0.1).map(\.loud)
        let usual = pieces.sorted()[pieces.count / 2]
        #expect(usual > -70, "or there are no crickets")
        #expect((pieces.min() ?? 0) > usual - 9, "a hole: \(pieces.min() ?? 0) where \(usual) is usual")
        #expect((pieces.max() ?? 0) < usual + 9)
    }

    /// Nobody pays for crickets at noon.
    @Test func whatCannotBeHeardIsNotRead() throws {
        let graph = try graph()
        try listen(graph, for: 1, SoundMix.Ear(hour: 0.4, sea: .init(away: 10)))
        #expect(graph.going == [.surf, .wind, .birds])
        try listen(graph, for: 9, SoundMix.Ear(hour: 0.86, fire: .init(away: 2)))
        #expect(graph.going == [.wind, .crickets, .fire])
        try listen(graph, for: 9, SoundMix.Ear(hour: 0.4, sea: .init(away: 10)))
        #expect(graph.going == [.surf, .wind, .birds])
    }

    /// An owl is somewhere in the wood without anybody asking for one, now on this
    /// side and now on that, and as far away as it is.
    @Test func anOwlIsHeardWithoutBeingAskedFor() throws {
        let graph = try graph(seed: 5), ear = SoundMix.Ear(hour: 0.86, wood: 1)
        // The same one, watched by somebody else.
        var owl = Owl(seed: 5), calls = 0
        for _ in 0..<(300 * 30) {
            graph.advance(by: 1.0 / 30, for: ear)
            guard let call = owl.next(after: 1.0 / 30, for: ear) else { continue }
            calls += 1
            let heard = try #require(graph.sounding.first), meant = SoundMix.level(of: .owl) * call.loud
            #expect(graph.sounding.count == 1)
            #expect(abs(heard.pan - call.side) < 1e-6)
            // Nobody does anything twice quite as loud.
            #expect(abs(20 * log10(heard.loud / meant)) < 1.6)
        }
        #expect((2...9).contains(calls), "\(calls)")
    }

    // MARK: - Things that happen

    @Test func aFootstepIsHeardAtOnce() throws {
        let graph = try graph()
        let before = try listen(graph, for: 1, nowhere)
        graph.play(.step(.rock, hurry: 1))
        let after = try listen(graph, for: 0.15, nowhere)
        #expect(after.loud > before.loud + 12)
    }

    /// As loud as it was mixed, and not merely louder than nothing. Water on hot
    /// stones, because there is one take of it and so no luck in it.
    @Test func whatHappensIsAsLoudAsItWasMixed() throws {
        let graph = try graph(), made = try #require(SoundGraph.takes(of: .hiss).first)
        try listen(graph, for: 4, nowhere)
        graph.play(.hiss)
        let heard = try listen(graph, for: 1, nowhere)
        let recorded = Array(try samples(of: [made])[0].prefix(Int(SoundGraph.rate)))
        // In the middle, each ear gets half of it.
        let meant = Heard(left: recorded, right: recorded).loud + 20 * log10(SoundMix.level(of: .hiss)) + SoundMix.lift - 3
        #expect(abs(heard.loud - meant) < 1.5, "\(heard.loud) for \(meant)")
    }

    /// A gull is somewhere, and not in the middle of everybody's head.
    @Test(arguments: [Noise.gull, .owl]) func whatCallsIsHeardFromItsSide(_ noise: Noise) throws {
        for side in [-0.85, 0.85] {
            let graph = try graph()
            graph.play(noise, side: side)
            let heard = try listen(graph, for: 2, nowhere)
            let near = side < 0 ? heard.leftLoud : heard.rightLoud, far = side < 0 ? heard.rightLoud : heard.leftLoud
            #expect(near > far + 6, "\(near) on its side, \(far) on the other")
        }
    }

    @Test func theSameFootstepIsNotHeardTwiceRunning() throws {
        let graph = try graph()
        var last: Int?, all: Set<Int> = []
        for _ in 0..<60 {
            let take = try #require(graph.play(.step(.sand, hurry: 0)))
            #expect(take != last)
            last = take
            all.insert(take)
            try listen(graph, for: 0.1, nowhere)
        }
        #expect(all.count == Noise.step(.sand, hurry: 0).takes)
    }

    /// More at once than there are voices for: whatever is nearest its end gives
    /// way, and not something that has only just begun.
    @Test func thereIsAlwaysRoomForOneMore() throws {
        let graph = try graph()
        for noise in [Noise.hiss, .hiss, .step(.rock, hurry: 0), .hiss, .hiss, .hiss, .hiss, .hiss] { #expect(graph.play(noise) != nil) }
        #expect(graph.sounding.count == 8)
        #expect(graph.play(.hiss) != nil)
        // Longer than a footstep, and not as long as any of the others.
        #expect(try listen(graph, for: 1, nowhere).loud > -40)
        #expect(graph.sounding.count == 8)
    }

    // MARK: - What is in between

    @Test func behindAMenuTheIslandIsMuffledAndTheMenuIsNot() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.4, sea: .init(away: 0))
        try listen(graph, for: 4, ear)
        let open = try listen(graph, for: 3, ear)
        graph.cover = .muffled
        try listen(graph, for: 1.5, ear)
        let muffled = try listen(graph, for: 3, ear)
        #expect(muffled.loud < open.loud - 6)
        #expect(muffled.loud > open.loud - 24, "it is still there")
        #expect(muffled.hiss.loud < open.hiss.loud - 20)
        graph.play(.tap)
        #expect(try listen(graph, for: 0.1, ear).hiss.loud > muffled.hiss.loud + 10)
        graph.cover = .open
        try listen(graph, for: 3, ear)
        #expect(abs(try listen(graph, for: 3, ear).loud - open.loud) < 3)
    }

    /// Going out, it all goes, and slowly. What is left is a heart.
    @Test func goingOutTheIslandFadesAndTheHeartDoesNot() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.4, sea: .init(away: 0))
        try listen(graph, for: 4, ear)
        let open = try listen(graph, for: 2, ear)
        graph.cover = .shut
        let going = try #require(try listen(graph, for: 0.5, ear).pieces(0.1).last)
        #expect(going.loud > open.loud - 14, "not like a switch")
        try listen(graph, for: 7, ear)
        #expect(try listen(graph, for: 1, ear).loud < -70)
        graph.play(.heartOne)
        #expect(try listen(graph, for: 0.3, ear).loud > -50)
    }

    @Test func aboutToGoOutItIsHeardThroughWater() throws {
        let graph = try graph()
        var ear = SoundMix.Ear(hour: 0.4, sea: .init(away: 0))
        try listen(graph, for: 4, ear)
        let clear = try listen(graph, for: 3, ear)
        ear.swimming = 1
        try listen(graph, for: 3, ear)
        let swimming = try listen(graph, for: 3, ear)
        #expect(swimming.hiss.loud < clear.hiss.loud - 15)
        #expect(swimming.loud > clear.loud - 18)
    }

    // MARK: - How loud

    /// With the slider where it is to begin with, an ordinary moment is about as
    /// loud as a game on a phone is meant to be. Much less, and the phone is turned
    /// up for this one and shouts with the next thing it is asked to play.
    @Test func anOrdinaryMomentIsLoudEnough() throws {
        for (place, ear) in [("on the beach", SoundMix.Ear(hour: 0.36, sea: .init(away: 12), height: 2)),
                             ("by the fire at night", SoundMix.Ear(hour: 0.86, sea: .init(away: 25), fire: .init(away: 1.5), height: 4)),
                             ("in the wood", SoundMix.Ear(hour: 0.36, sea: .init(away: 120), wood: 1, height: 12))] {
            let graph = try graph()
            graph.volume = Settings().volume
            try listen(graph, for: 4, ear)
            // Long enough for a wave or two, and for the birds to have drawn breath.
            let loudness = try listen(graph, for: 20, ear).loudness
            #expect((-28 ... -18).contains(loudness), "\(loudness) \(place)")
        }
    }

    @Test func turnedAllTheWayDownThereIsNothing() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.4, sea: .init(away: 0))
        graph.volume = 0
        try listen(graph, for: 1, ear)
        graph.play(.tap)
        graph.play(.hiss)
        #expect(try listen(graph, for: 2, ear).peak == 0)
    }

    /// Standing in the surf at first light between a fire and a spring, with
    /// everything happening at once, at full volume.
    @Test func theLoudestMomentThereCouldBeIsNotTooLoud() throws {
        let graph = try graph()
        graph.volume = 1
        let ear = SoundMix.Ear(hour: 0, sea: .init(away: 0), spring: .init(away: 0), fire: .init(away: 0), wood: 1, height: 40)
        // The odd sample gets past the limiter by less than a thousandth.
        let most: Float = 1.001
        #expect(try listen(graph, for: 12, ear).peak < most, "before anything has happened")
        for noise in SoundGraph.everyNoise.prefix(12) { graph.play(noise) }
        #expect(try listen(graph, for: 4, ear).peak < most)
        // Far more than there could be, and all of it in the same instant.
        for _ in 0..<8 { graph.play(.hiss) }
        #expect(try listen(graph, for: 2, ear).peak < most)
    }

    /// **The sound does not bring the game down.** What a filter is told by way of its
    /// `bands` is looked up in a list, and once its type has been set the system makes that
    /// list again, on a thread of its own. Twice, in the simulator, it was swapping the two
    /// just as the next line was reading, and the game was gone.
    ///
    /// That cannot be waited for here. So this counts how often anybody goes that way.
    @Test func noFilterIsToldByWayOfItsBands() throws {
        let asking = #selector(getter: AVAudioUnitEQ.bands), way = try #require(class_getInstanceMethod(AVAudioUnitEQ.self, asking))
        let asked = OSAllocatedUnfairLock(initialState: 0)
        typealias Bands = @convention(c) (AVAudioUnitEQ, Selector) -> NSArray
        let before = method_getImplementation(way), bands = unsafeBitCast(before, to: Bands.self)
        let counted: @convention(block) (AVAudioUnitEQ) -> NSArray = { filter in
            asked.withLock { $0 += 1 }
            return bands(filter, asking)
        }
        method_setImplementation(way, imp_implementationWithBlock(counted))
        defer { method_setImplementation(way, before) }
        try listen(graph(), for: 1, SoundMix.Ear(hour: 0.4, sea: .init(away: 20)))
        #expect(asked.withLock { $0 } == 0)
        _ = AVAudioUnitEQ(numberOfBands: 1).bands
        #expect(asked.withLock { $0 } == 1, "or it does not count at all")
    }

    /// Stopped in the middle of everything and started again, it begins from
    /// silence: whatever was in the air then is not still in it.
    @Test func itStartsAgainFromSilence() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.86, sea: .init(away: 0), fire: .init(away: 0), wood: 1)
        try listen(graph, for: 5, ear)
        graph.play(.hiss)
        let before = try listen(graph, for: 0.5, ear)
        graph.stop()
        try graph.start()
        // The phone draws the first of it by itself, before anybody has said how loud.
        let frames = AVAudioFrameCount(SoundGraph.rate / 100), buffer = try #require(AVAudioPCMBuffer(pcmFormat: graph.engine.manualRenderingFormat, frameCapacity: frames))
        #expect(try graph.engine.renderOffline(frames, to: buffer) == .success)
        let sides = try #require(buffer.floatChannelData)
        #expect((0..<2).allSatisfy { side in (0..<Int(frames)).allSatisfy { sides[side][$0] == 0 } })
        // And from there it comes up, and is not simply there.
        let first = try listen(graph, for: 0.1, ear)
        #expect(first.loud < before.loud - 12, "\(first.loud), and it was \(before.loud)")
    }

    /// Headphones pulled out while everything is dark, and it has to begin again. It
    /// is as dark as it was, and there is still nothing to hear.
    @Test func startedAgainBehindClosedEyesItStaysSilent() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.86, sea: .init(away: 0), fire: .init(away: 0), wood: 1)
        let open = try listen(graph, for: 5, ear)
        graph.stop()
        graph.cover = .shut
        try graph.start()
        let shut = try listen(graph, for: 1.5, ear)
        #expect(open.loud > -30 && shut.peak == 0, "\(shut.peak), \(shut.loud) LUFS")
    }

    /// The phone rang, and then it stopped ringing.
    @Test func itGoesOnAfterBeingStopped() throws {
        let graph = try graph(), ear = SoundMix.Ear(hour: 0.4, sea: .init(away: 0))
        try listen(graph, for: 4, ear)
        graph.stop()
        #expect(graph.play(.tap) == nil, "nobody is listening")
        graph.advance(by: 1, for: ear)
        try graph.start()
        try listen(graph, for: 4, ear)
        #expect(try listen(graph, for: 2, ear).loud > -30)
        graph.play(.hiss)
        #expect(graph.sounding.count == 1)
    }
}
