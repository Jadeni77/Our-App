import AVFAudio
import Foundation
import os
import Testing
import UIKit
@testable import FarshoreKit

/// The sound kept going, on a phone that takes it away whenever it likes. Drawn
/// by hand and ticked by hand: nothing comes out of a loudspeaker.
@Suite(.serialized) struct SoundscapeTests {
    /// How often it was asked for, and whether the phone says yes.
    private final class Phone: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (asked: 0, isBusy: false))
        var asked: Int { state.withLock { $0.asked } }
        func set(isBusy: Bool) { state.withLock { $0.isBusy = isBusy } }
        func ask() throws {
            let isBusy = state.withLock { $0.asked += 1; return $0.isBusy }
            if isBusy { throw CocoaError(.featureUnsupported) }
        }
    }

    private func scape(_ phone: Phone = Phone()) -> Soundscape {
        Soundscape(make: { SoundGraph(seed: 5, isDrawnByHand: true) }, ask: { try phone.ask() })
    }

    private func go(_ scape: Soundscape, _ seconds: Double = 1.0 / 30) {
        for _ in 0..<max(Int((seconds * 30).rounded()), 1) { scape.tick(after: 1.0 / 30) }
    }

    private func isHeard(_ scape: Soundscape) -> Bool { scape.graph?.engine.isRunning == true }

    // MARK: - What is wanted

    /// A deer that snorts over there on the left is heard over there on the left.
    @Test func whatHappensSomewhereElseIsHeardFromThere() throws {
        func level(from source: SoundMix.Source?) throws -> SoundMix.Level {
            let scape = scape()
            scape.turn(to: 1)
            go(scape)
            scape.play(.snort, from: source)
            go(scape)
            return try #require(scape.graph?.sounding.first)
        }
        let here = try level(from: nil), there = try level(from: .init(away: 40, side: -1))
        #expect(here.pan == 0 && there.pan < -0.3)
        #expect(there.loud < here.loud * 0.5 && there.loud > 0, "\(there.loud) of \(here.loud)")
    }

    /// There are only so many voices, and what nobody would hear does not get one.
    @Test func whatIsTooFarAwayTakesNoVoice() {
        func isHeard(_ noise: Noise, from away: Double) -> Bool {
            let scape = scape()
            scape.turn(to: 1)
            go(scape)
            scape.play(noise, from: .init(away: away))
            go(scape)
            return scape.graph?.sounding.isEmpty == false
        }
        #expect(isHeard(.hooves, from: 30) && !isHeard(.hooves, from: 70))
        // The one is a warning to everybody, and the other is not.
        #expect(isHeard(.snort, from: 70) && !isHeard(.snort, from: 140))
    }

    /// Turned all the way down it costs nothing, and not only sounds of nothing.
    @Test func thereIsNoSoundUntilSomebodyWantsIt() {
        let scape = scape()
        go(scape, 1)
        #expect(scape.graph == nil)
        scape.turn(to: 0.5)
        go(scape)
        #expect(isHeard(scape) && scape.graph?.volume == 0.5)
        scape.turn(to: 0)
        go(scape)
        #expect(!isHeard(scape))
        scape.turn(to: 0.7)
        go(scape)
        #expect(isHeard(scape) && scape.graph?.volume == 0.7)
    }

    @Test func whatItIsToldIsWhatIsHeard() {
        let scape = scape()
        scape.turn(to: 1)
        scape.hear(SoundMix.Ear(hour: 0.86, fire: .init(away: 2)))
        scape.put(.muffled)
        go(scape, 1)
        #expect(scape.graph?.cover == .muffled)
        #expect(scape.graph?.going == [.wind, .crickets, .fire])
        scape.hear(SoundMix.Ear(hour: 0.86))
        scape.put(.open)
        go(scape, 9)
        #expect(scape.graph?.cover == .open)
        #expect(scape.graph?.going == [.wind, .crickets])
    }

    @Test func whatHappensIsHeardOnce() {
        let scape = scape()
        scape.turn(to: 1)
        go(scape)
        scape.play(.tap)
        scape.play(.hiss)
        go(scape)
        #expect(scape.graph?.sounding.count == 2)
        go(scape, 6)
        #expect(scape.graph?.sounding.count == 0)
    }

    /// Whatever happened while it was off is over by the time it is on again.
    @Test func nothingIsSavedUpForLater() {
        let scape = scape()
        for _ in 0..<5 { scape.play(.hiss) }
        go(scape)
        scape.turn(to: 1)
        go(scape)
        #expect(isHeard(scape) && scape.graph?.sounding.count == 0)
    }

    // MARK: - What the phone does

    /// Headphones pulled out stop the engine, and say so to nobody who would mind.
    @Test func stoppedByThePhoneItStartsAgain() {
        let scape = scape()
        scape.turn(to: 1)
        go(scape)
        scape.graph?.stop()
        #expect(!isHeard(scape))
        go(scape)
        #expect(isHeard(scape))
    }

    /// Refused, it asks again: now and then, and not thirty times a second.
    @Test func refusedItAsksAgainInAWhile() {
        let phone = Phone(), scape = scape(phone)
        phone.set(isBusy: true)
        scape.turn(to: 1)
        go(scape, 5)
        #expect(!isHeard(scape))
        #expect((3...7).contains(phone.asked), "\(phone.asked)")
        phone.set(isBusy: false)
        go(scape, 1.2)
        #expect(isHeard(scape))
        go(scape, 5)
        #expect(phone.asked <= 8, "it has it, and goes on asking")
    }

    @Test func behindAnotherAppItIsSilent() {
        let scape = scape(), center = NotificationCenter()
        scape.heed(center)
        scape.turn(to: 1)
        go(scape)
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        go(scape, 3)
        #expect(!isHeard(scape))
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        go(scape)
        #expect(isHeard(scape))
    }

    /// The sea is not for whoever is on the telephone.
    @Test func duringACallItIsSilent() {
        let scape = scape(), center = NotificationCenter()
        scape.heed(center)
        scape.turn(to: 1)
        go(scape)
        func interruption(_ type: AVAudioSession.InterruptionType) {
            center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
        }
        interruption(.began)
        go(scape, 3)
        #expect(!isHeard(scape))
        interruption(.ended)
        go(scape)
        #expect(isHeard(scape))

        // Nobody always says that it is over. Coming back to the game does.
        interruption(.began)
        go(scape)
        #expect(!isHeard(scape))
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        go(scape)
        #expect(isHeard(scape))
    }

    /// Now and then everything on the phone that has to do with sound starts over,
    /// and what was made before that is good for nothing.
    @Test func whenThePhoneStartsOverSoDoesThis() async {
        let scape = scape(), center = NotificationCenter()
        scape.heed(center)
        scape.turn(to: 1)
        go(scape)
        let before = scape.graph
        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        go(scape)
        #expect(before != nil && scape.graph !== before)
        #expect(isHeard(scape))
    }

    /// Under whatever music the player has on already, and not at all when the
    /// switch on the side of the phone says so. That is what "ambient" means to a
    /// phone, and a game that starts out as anything else stops the music.
    @Test func itGoesUnderTheirMusicAndMindsTheSwitch() throws {
        try Soundscape.askThePhone()
        #expect(AVAudioSession.sharedInstance().category == .ambient)
    }

    // MARK: - By itself

    /// Left alone it goes on by itself, and when nobody has it any more it is gone.
    @Test func itGoesOnByItself() async {
        let phone = Phone()
        var scape: Soundscape? = scape(phone)
        weak var held = scape
        scape?.turn(to: 1)
        scape?.begin()
        #expect(await eventually { phone.asked > 0 })
        scape = nil
        #expect(await eventually { held == nil })
    }

    /// Many times a second, so that a foot is heard when it comes down. How often
    /// shows in how soon it asks again: it counts what it has waited in looks, and
    /// no look counts for more than a tenth of a second.
    @Test func itLooksRoundAllTheTime() async {
        let phone = Phone(), scape = scape(phone)
        phone.set(isBusy: true)
        scape.turn(to: 1)
        scape.begin()
        #expect(await eventually { phone.asked > 1 })
    }
}
