import AVFAudio
import os
import UIKit

/// The game's sound, kept going.
///
/// **A phone takes the sound away whenever it likes**, for a call, for a pair of
/// headphones, for another app, and does not always say when it is over. So this
/// does not wait to be told. Thirty times a second it looks at what there should be
/// and at what there is, and puts right whatever is not.
final class Soundscape: Loudspeaker, @unchecked Sendable {
    /// What everybody else has said, on their threads. Read in one go, on this one's.
    private struct Wanted: Sendable {
        var ear = SoundMix.Ear()
        var volume = 0.0
        var cover = SoundMix.Cover.open
        /// Since the last time anybody looked.
        var noises: [(what: Noise, from: SoundMix.Source?)] = []
        /// Behind another app, or behind a call.
        var isAway = false, isInterrupted = false
        /// Whether everything made so far is good for nothing any more.
        var isStale = false

        var isHeard: Bool { volume > 0 && !isAway && !isInterrupted }
    }

    private let wanted = OSAllocatedUnfairLock(initialState: Wanted())
    private let queue = DispatchQueue(label: "farshore.sound", qos: .userInitiated)
    private let make: @Sendable () -> SoundGraph
    private let ask: @Sendable () throws -> Void
    private var timer: DispatchSourceTimer?
    /// Nothing is made before it is wanted. Belongs to the queue, once it has begun.
    private(set) var graph: SoundGraph?
    /// Seconds before the phone is asked again.
    private var patience = 0.0

    private static let log = Logger(subsystem: "FarshoreKit", category: "Sound")

    /// - Parameter ask: asks the phone whether it may be heard.
    init(make: @escaping @Sendable () -> SoundGraph = { SoundGraph(seed: .random(in: 0 ... .max)) },
         ask: @escaping @Sendable () throws -> Void = Soundscape.askThePhone) {
        self.make = make
        self.ask = ask
    }

    deinit { timer?.cancel() }

    /// **Ambient**: under whatever music the player has on already, and silent when
    /// the switch on the side of the phone says so.
    static func askThePhone() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.ambient)
        try session.setActive(true)
    }

    // MARK: - What it is told

    func play(_ noise: Noise, from source: SoundMix.Source?) { wanted.withLock { $0.noises.append((noise, source)) } }
    func hear(_ ear: SoundMix.Ear) { wanted.withLock { $0.ear = ear } }
    func turn(to volume: Double) { wanted.withLock { $0.volume = volume } }
    func put(_ cover: SoundMix.Cover) { wanted.withLock { $0.cover = cover } }

    /// What the phone does say.
    func heed(_ center: NotificationCenter) {
        func on(_ name: Notification.Name, _ change: @escaping @Sendable (inout Wanted, Notification) -> Void) {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] news in
                nonisolated(unsafe) let news = news
                self?.wanted.withLock { change(&$0, news) }
            }
        }
        on(UIApplication.didEnterBackgroundNotification) { wanted, _ in wanted.isAway = true }
        on(UIApplication.willEnterForegroundNotification) { wanted, _ in wanted.isAway = false }
        on(AVAudioSession.interruptionNotification) { wanted, news in
            let type = (news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            wanted.isInterrupted = type == .began
        }
        // Not every call says that it is over. The player coming back does.
        on(UIApplication.didBecomeActiveNotification) { wanted, _ in wanted.isInterrupted = false }
        on(AVAudioSession.mediaServicesWereResetNotification) { wanted, _ in wanted.isStale = true }
    }

    // MARK: - Going on

    /// From here on it looks after itself.
    func begin() {
        heed(.default)
        queue.async { [self] in
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            var last = DispatchTime.now()
            timer.schedule(deadline: last, repeating: .milliseconds(33), leeway: .milliseconds(4))
            timer.setEventHandler { [weak self] in
                let now = DispatchTime.now(), passed = Double(now.uptimeNanoseconds - last.uptimeNanoseconds) / 1e9
                last = now
                // Longer than that, and the app was asleep.
                self?.tick(after: min(passed, 0.1))
            }
            timer.resume()
            self.timer = timer
        }
    }

    func tick(after seconds: Double) {
        let wanted = self.wanted.withLock { wanted in
            defer { (wanted.noises, wanted.isStale) = ([], false) }
            return wanted
        }
        if wanted.isStale { graph = nil }
        guard wanted.isHeard else {
            patience = 0
            if graph?.engine.isRunning == true { graph?.stop() }
            return
        }
        let graph = self.graph ?? make()
        self.graph = graph
        guard graph.engine.isRunning || start(graph, after: seconds) else { return }
        graph.volume = wanted.volume
        graph.cover = wanted.cover
        graph.advance(by: seconds, for: wanted.ear)
        for noise in wanted.noises where noise.from.map({ $0.away <= SoundMix.carries(noise.what) }) ?? true {
            let there = noise.from.map { SoundMix.reaching(noise.what, from: $0) } ?? SoundMix.Level(loud: 1)
            graph.play(noise.what, loud: there.loud, side: there.pan)
        }
    }

    private func start(_ graph: SoundGraph, after seconds: Double) -> Bool {
        patience -= seconds
        guard patience <= 0 else { return false }
        do {
            try ask()
            try graph.start()
            return true
        } catch {
            Self.log.error("cannot be heard just now: \(error.localizedDescription)")
            patience = 1
            return false
        }
    }
}
