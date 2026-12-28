import os
@testable import FarshoreKit

/// Somebody who writes down everything the game wants heard, and plays none of it.
final class Recorder: Loudspeaker {
    private struct Tape {
        var noises: [Noise] = [], sources: [SoundMix.Source?] = []
        var times: [ContinuousClock.Instant] = []
        var ears: [SoundMix.Ear] = []
        var volumes: [Double] = []
        var covers: [SoundMix.Cover] = []
        var hasBegun = false
    }
    private let tape = OSAllocatedUnfairLock(initialState: Tape())

    func begin() { tape.withLock { $0.hasBegun = true } }
    func play(_ noise: Noise, from source: SoundMix.Source?) {
        tape.withLock {
            $0.noises.append(noise)
            $0.sources.append(source)
            $0.times.append(.now)
        }
    }
    func hear(_ ear: SoundMix.Ear) { tape.withLock { $0.ears.append(ear) } }
    func turn(to volume: Double) { tape.withLock { $0.volumes.append(volume) } }
    func put(_ cover: SoundMix.Cover) { tape.withLock { $0.covers.append(cover) } }

    var noises: [Noise] { tape.withLock { $0.noises } }
    /// Only what whoever plays does. The animals are heard from somewhere, and when they are is up to them.
    var own: [Noise] { tape.withLock { tape in zip(tape.noises, tape.sources).filter { $0.1 == nil }.map(\.0) } }
    /// Where that was heard from, each time.
    func sources(of noise: Noise) -> [SoundMix.Source?] { tape.withLock { tape in zip(tape.noises, tape.sources).filter { $0.0 == noise }.map(\.1) } }
    func times(of noise: Noise) -> [ContinuousClock.Instant] { tape.withLock { tape in zip(tape.noises, tape.times).filter { $0.0 == noise }.map(\.1) } }
    var ears: [SoundMix.Ear] { tape.withLock { $0.ears } }
    var volume: Double? { tape.withLock { $0.volumes.last } }
    var cover: SoundMix.Cover? { tape.withLock { $0.covers.last } }
    var hasBegun: Bool { tape.withLock { $0.hasBegun } }

    /// From here on.
    func rewind() { tape.withLock { $0 = Tape() } }
}
