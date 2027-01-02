import AudioToolbox
import AVFoundation
import os

/// Everything the game sounds of, mixed into one.
///
///     six recordings that go round for ever ─┐
///     eight short ones at a time ────────────┴─ the island ─ muffled, or not ─┐
///     a heartbeat, a finger on the glass ─────────────────────────────────────┴─ a limiter ─ the volume
///
/// How loud each of them is belongs to `SoundMix`. This only gets there,
/// gradually, because nothing outdoors starts or stops at once.
///
/// **One thread at a time.** `Soundscape` keeps one of these on a queue of its
/// own; a test draws the sound out of one by hand, faster than it could be heard.
final class SoundGraph {
    static let rate = 44_100.0
    /// One of each, for whoever has to go through them all.
    static let everyNoise: [Noise] = GroundCover.Kind.allCases.map { .step($0, hurry: 0) }
        + [.pick, .drink, .stick, .stone, .clack, .feed, .wood, .light, .hiss, .chop, .crack, .crown, .thud, .log, .ram, .knock, .cord, .sizzle, .bite,
           .snort, .hooves, .swish, .thunk, .stab, .clatter, .splash, .struck, .pole, .pull, .dig(isSand: false), .dig(isSand: true), .earth(isSand: false),
           .earth(isSand: true), .collapse, .plop, .nibble, .gulp, .thrash, .flap, .leap(isDown: true), .creak, .gull, .wings, .owl, .tap, .heartOne, .heartTwo]

    let engine = AVAudioEngine()
    var cover = SoundMix.Cover.open
    /// 0 to 1, as the slider in the settings has it.
    var volume = 1.0 {
        // Squared, because half way along a slider should be half as loud, and
        // half the size of a wave is not.
        didSet { if volume != oldValue { engine.mainMixerNode.outputVolume = Float(volume * volume) } }
    }

    private let island = AVAudioMixerNode()
    private let muffle = AVAudioUnitEQ(numberOfBands: 1)
    private let everything = AVAudioMixerNode()
    private let loops: [Loop]
    private let voices = (0..<8).map { _ in Voice() }
    /// For what is nearer than the island.
    private let close = (0..<2).map { _ in Voice() }
    private let takes: [String: [AVAudioPCMBuffer]]

    private var owl: Owl
    private var random: SeededRandom
    private var last: [String: Int] = [:]
    /// Seconds of sound made so far.
    private var clock = 0.0
    private var loud = 0.0
    private var top = SoundMix.everything

    private static let log = Logger(subsystem: "FarshoreKit", category: "Sound")
    private static let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    private static let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

    /// Reads every short sound there is, which takes a tenth of a second or so.
    init(seed: UInt64, isDrawnByHand: Bool = false) {
        owl = Owl(seed: seed)
        random = SeededRandom(seed: seed &+ 1)
        loops = SoundMix.Bed.allCases.compactMap(Loop.init)
        takes = Dictionary(uniqueKeysWithValues: Self.everyNoise.map { ($0.file, Self.takes(of: $0)) })
        if isDrawnByHand {
            do { try engine.enableManualRenderingMode(.offline, format: Self.stereo, maximumFrameCount: 4096) } catch {
                Self.log.error("cannot be drawn by hand: \(error.localizedDescription)")
            }
        }
        connect()
    }

    private func connect() {
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        for node in [island, muffle, everything, limiter] { engine.attach(node) }
        engine.connect(island, to: muffle, format: Self.stereo)
        engine.connect(muffle, to: everything, format: Self.stereo)
        engine.connect(everything, to: limiter, format: Self.stereo)
        engine.connect(limiter, to: engine.mainMixerNode, format: Self.stereo)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, Float(SoundMix.lift), 0)
        Self.lowPass(muffle)
        for loop in loops { loop.connect(in: engine, to: island) }
        for voice in voices { voice.connect(in: engine, to: island) }
        for voice in close { voice.connect(in: engine, to: everything) }
        island.outputVolume = 0
    }

    fileprivate static func lowPass(_ filter: AVAudioUnitEQ) {
        tell(filter, kAUNBandEQParam_FilterType, Float(kAUNBandEQFilterType_2ndOrderButterworthLowPass))
        lowPass(filter, over: SoundMix.everything)
        tell(filter, kAUNBandEQParam_BypassBand, 0)
    }

    /// What is higher than so many hertz it keeps to itself.
    fileprivate static func lowPass(_ filter: AVAudioUnitEQ, over top: Double) { tell(filter, kAUNBandEQParam_Frequency, Float(top)) }

    /// Straight to the filter, and not by way of its `bands`. What is set there is looked
    /// up in a list, and once a filter has been told its type the system makes that list
    /// again, on a thread of its own. Twice it was swapping the two just as the next line
    /// was reading, and that was the end of the game.
    private static func tell(_ filter: AVAudioUnitEQ, _ what: AudioUnitParameterID, _ value: Float) {
        AudioUnitSetParameter(filter.audioUnit, what, kAudioUnitScope_Global, 0, value, 0)
    }

    // MARK: - Starting and stopping

    /// From silence, and from somewhere else in every recording each time.
    func start() throws {
        guard !engine.isRunning else { return }
        // It has kept the end of what it was playing when it was stopped, and how loud
        // that was: told to be silent only afterwards, it would glide there.
        loud = 0
        island.outputVolume = 0
        engine.reset()
        try engine.start()
        for voice in voices + close { voice.start() }
        for loop in loops { loop.rewind(to: random.nextDouble()) }
    }

    func stop() { engine.stop() }

    // MARK: - From moment to moment

    /// How fast each thing gets to where it is going: two thirds of the way there in
    /// this many seconds.
    fileprivate enum Pace {
        static let island = 0.7
        /// From one ear to the other. A picture turns as fast as a finger does, and
        /// a sea that came after it would seem to be moving.
        static let turning = 0.1

        /// From behind one thing to behind another, or to nothing at all.
        static func putting(_ cover: SoundMix.Cover) -> Double {
            switch cover {
            case .open: return 0.5
            case .muffled: return 0.12
            case .shut: return 1.0
            }
        }

        /// How much of what is left of the way it goes in so many seconds.
        static func part(_ pace: Double, in seconds: Double) -> Double { 1 - exp(-seconds / pace) }
    }

    func advance(by seconds: Double, for ear: SoundMix.Ear) {
        guard engine.isRunning else { return }
        clock += seconds
        for loop in loops { loop.advance(by: seconds, toward: SoundMix.level(of: loop.bed, for: ear)) }
        if cover == .open, let call = owl.next(after: seconds, for: ear) { play(.owl, loud: call.loud, side: call.side) }

        let wanted = SoundMix.through(cover, swimming: ear.swimming), part = Pace.part(Pace.putting(cover), in: seconds)
        loud += (wanted.loud - loud) * part
        // In octaves, not in hertz.
        top *= pow(wanted.top / top, part)
        island.outputVolume = Float(loud)
        Self.lowPass(muffle, over: top)
    }

    // MARK: - Things that happen

    /// - Returns: which take of it was played, or `nil` if there is nobody to play
    ///   it to.
    @discardableResult
    func play(_ noise: Noise, loud: Double = 1, side: Double = 0) -> Int? {
        guard engine.isRunning, let all = takes[noise.file], !all.isEmpty else { return nil }
        var take = Int(random.nextDouble() * Double(all.count))
        // The same footstep twice running is what gives a recording away.
        if take == last[noise.file], all.count > 1 { take = (take + 1) % all.count }
        last[noise.file] = take
        let voices = noise.isClose ? close : voices
        let free = voices.min { $0.busyUntil < $1.busyUntil }!
        // Nor is anything ever done twice quite as fast or as loud.
        let isSame = noise.isClose || all.count == 1, change = isSame ? 1 : 0.94 + 0.12 * random.nextDouble()
        free.play(all[take], loud: SoundMix.level(of: noise) * loud * (isSame ? 1 : SoundMix.times(3 * random.nextDouble() - 1.5)), side: side, rate: change, at: clock)
        return take
    }

    static func takes(of noise: Noise) -> [AVAudioPCMBuffer] {
        guard let file = open(noise.file) else { return [] }
        let each = AVAudioFrameCount(file.length) / AVAudioFrameCount(noise.takes)
        return (0..<noise.takes).compactMap { _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: each) else { return nil }
            do { try file.read(into: buffer, frameCount: each) } catch {
                log.error("could not read \(noise.file, privacy: .public): \(error.localizedDescription)")
                return nil
            }
            return buffer
        }
    }

    /// A sound that is missing is not heard, and everything else is.
    fileprivate static func open(_ name: String) -> AVAudioFile? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "m4a"), let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == rate else {
            log.error("no sound called \(name, privacy: .public)")
            return nil
        }
        return file
    }

    // MARK: - What a test asks

    /// What is being read just now.
    var going: Set<SoundMix.Bed> { Set(loops.filter { $0.player.isPlaying }.map(\.bed)) }
    /// The short sounds that are in the air, each as loud as it is and from where
    /// it is.
    var sounding: [SoundMix.Level] { (voices + close).filter { $0.busyUntil > clock }.map(\.level) }
}

extension Noise {
    /// What its recordings are called.
    var file: String {
        switch self {
        case .step(let kind, _): return "sound-step-\(kind.rawValue)"
        case .pick: return "sound-pick"
        case .drink: return "sound-drink"
        case .stick: return "sound-stick"
        case .stone: return "sound-stone"
        case .clack: return "sound-clack"
        case .feed: return "sound-feed"
        case .wood: return "sound-wood"
        case .light: return "sound-light"
        case .hiss: return "sound-hiss"
        case .chop: return "sound-chop"
        case .crack: return "sound-crack"
        case .crown: return "sound-crown"
        case .thud: return "sound-thud"
        case .log: return "sound-log"
        case .ram: return "sound-ram"
        case .knock: return "sound-knock"
        case .cord: return "sound-cord"
        case .sizzle: return "sound-sizzle"
        case .bite: return "sound-bite"
        case .snort: return "sound-snort"
        case .hooves: return "sound-hooves"
        case .swish: return "sound-swish"
        case .thunk: return "sound-thunk"
        case .stab: return "sound-stab"
        case .clatter: return "sound-clatter"
        case .splash: return "sound-splash"
        case .struck: return "sound-struck"
        case .pole: return "sound-pole"
        case .pull: return "sound-pull"
        case .dig(let isSand): return isSand ? "sound-dig-sand" : "sound-dig-earth"
        case .earth(let isSand): return isSand ? "sound-load-sand" : "sound-load-earth"
        case .collapse: return "sound-collapse"
        case .plop: return "sound-plop"
        case .nibble: return "sound-nibble"
        case .gulp: return "sound-gulp"
        case .thrash: return "sound-thrash"
        case .flap: return "sound-flap"
        case .leap: return "sound-leap"
        case .creak: return "sound-creak"
        case .gull: return "sound-gull"
        case .wings: return "sound-wings"
        case .owl: return "sound-owl"
        case .tap: return "sound-tap"
        case .heartOne: return "sound-heart-one"
        case .heartTwo: return "sound-heart-two"
        }
    }

    /// Nearer than the island, and never muffled.
    fileprivate var isClose: Bool { [.tap, .heartOne, .heartTwo].contains(self) }
}

/// A recording that goes round for ever. Read from its file as it is played: six
/// of them unpacked would be a hundred megabytes.
private final class Loop {
    let bed: SoundMix.Bed
    let player = AVAudioPlayerNode()
    private let file: AVAudioFile
    /// The sea is the one thing heard from far enough away to lose its top on
    /// the way.
    private let air: (mixer: AVAudioMixerNode, filter: AVAudioUnitEQ)?
    private var level = SoundMix.Level(loud: 0)
    /// Samples given to the player so far.
    private var given: AVAudioFramePosition = 0

    /// Below this nobody hears it, and it is not read at all.
    private static let silence = 0.001
    /// How far ahead it is read, in samples.
    private static let ahead = AVAudioFramePosition(SoundGraph.rate * 20)

    init?(_ bed: SoundMix.Bed) {
        guard let file = SoundGraph.open("sound-\(bed.rawValue)") else { return nil }
        self.bed = bed
        self.file = file
        air = bed == .surf ? (AVAudioMixerNode(), AVAudioUnitEQ(numberOfBands: 1)) : nil
    }

    func connect(in engine: AVAudioEngine, to island: AVAudioMixerNode) {
        engine.attach(player)
        guard let air else { return engine.connect(player, to: island, format: file.processingFormat) }
        let stereo = AVAudioFormat(standardFormatWithSampleRate: SoundGraph.rate, channels: 2)
        engine.attach(air.mixer)
        engine.attach(air.filter)
        engine.connect(player, to: air.mixer, format: file.processingFormat)
        engine.connect(air.mixer, to: air.filter, format: stereo)
        engine.connect(air.filter, to: island, format: stereo)
        SoundGraph.lowPass(air.filter)
    }

    /// Silent, and `share` of the way through.
    func rewind(to share: Double) {
        player.stop()
        level.loud = 0
        let from = AVAudioFramePosition(Double(file.length) * min(max(share, 0), 0.9))
        given = file.length - from
        player.scheduleSegment(file, startingFrame: from, frameCount: AVAudioFrameCount(given), at: nil)
    }

    /// So many seconds nearer to what it should be.
    func advance(by seconds: Double, toward wanted: SoundMix.Level) {
        let part = SoundGraph.Pace.part(SoundGraph.Pace.island, in: seconds)
        level.loud += (wanted.loud - level.loud) * part
        level.pan += (wanted.pan - level.pan) * SoundGraph.Pace.part(SoundGraph.Pace.turning, in: seconds)
        level.top *= pow(wanted.top / level.top, part)
        let isHeard = max(level.loud, wanted.loud) > Self.silence
        if isHeard != player.isPlaying { isHeard ? player.play() : player.pause() }
        guard isHeard else { return }
        player.volume = Float(level.loud)
        player.pan = Float(level.pan)
        if let air { SoundGraph.lowPass(air.filter, over: level.top) }

        // Always the whole of it again before the last of it has been played. Asked
        // about a moment it has not got to yet, a player brings the app down.
        guard let now = player.lastRenderTime, now.isSampleTimeValid,
              let played = player.playerTime(forNodeTime: now)?.sampleTime, given - played < Self.ahead else { return }
        player.scheduleFile(file, at: nil)
        given += file.length
    }
}

/// Something for one short sound at a time to come out of.
private final class Voice {
    private let player = AVAudioPlayerNode()
    private let speed = AVAudioUnitVarispeed()
    private let place = AVAudioMixerNode()
    private(set) var busyUntil = 0.0
    var level: SoundMix.Level { SoundMix.Level(loud: Double(place.outputVolume), pan: Double(place.pan)) }

    func connect(in engine: AVAudioEngine, to mixer: AVAudioMixerNode) {
        let mono = AVAudioFormat(standardFormatWithSampleRate: SoundGraph.rate, channels: 1)
        for node in [player, speed, place] { engine.attach(node) }
        engine.connect(player, to: speed, format: mono)
        engine.connect(speed, to: place, format: mono)
        engine.connect(place, to: mixer, format: AVAudioFormat(standardFormatWithSampleRate: SoundGraph.rate, channels: 2))
    }

    /// Ready, with nothing to play yet.
    func start() {
        busyUntil = 0
        player.play()
    }

    func play(_ sound: AVAudioPCMBuffer, loud: Double, side: Double, rate: Double, at now: Double) {
        speed.rate = Float(rate)
        place.outputVolume = Float(loud)
        place.pan = Float(side)
        player.scheduleBuffer(sound, at: nil, options: .interrupts)
        busyUntil = now + Double(sound.frameLength) / SoundGraph.rate / rate
    }
}
