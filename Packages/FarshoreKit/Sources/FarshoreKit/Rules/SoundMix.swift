import Foundation
import simd

/// Something that happened and could be heard.
enum Noise: Hashable, Sendable {
    /// A foot coming down. `hurry` is 0 walking and 1 running.
    case step(GroundCover.Kind, hurry: Double)
    /// Berries off a bush; a mouthful from a spring.
    case pick, drink
    /// A stick off the ground and over the shoulder, a stone into the sack, a stick on a fire,
    /// and as much wood as they have in their arms.
    case stick, stone, feed, wood
    /// One of the stones round a fire, put down beside the others or taken from there.
    case clack
    /// A fire catching, and one put out.
    case light, hiss
    /// An axe into a tree, another bit of it giving way, its leaves and twigs on their way down, and the
    /// trunk on the ground.
    case chop, crack, crown, thud
    /// One log of it, let go of, on the ground or on a fire.
    case log
    /// One end of it into the ground, and one of them against another one.
    case ram, knock
    /// A cord pulled round a stick and a stone.
    case cord
    /// Fat that drips into the flames from a piece of meat, and their teeth in that.
    case sizzle, bite
    /// A deer that blows the air out of its nose, so that all the others know. And one stride of it, running.
    case snort, hooves
    /// Their spear through the air. Its point into a trunk, into the ground, on a rock, into the sea and into a deer. All of it flat on the
    /// ground. And out of whatever it was in.
    case swish, thunk, stab, clatter, splash, struck, pole, pull
    /// The blade of a spade that goes into the ground, and a load of earth or of sand that comes down.
    case dig(isSand: Bool), earth(isSand: Bool)
    /// A deer that comes down on its side.
    case collapse
    /// A float that comes down on the sea, a fish that tries what is on its hook, and one that takes it down with it. That one as it fights, and at the end of the cord in the air.
    case plop, nibble, gulp, thrash, flap
    /// One that breaks the water, or is back in it.
    case leap(isDown: Bool)
    /// Their rod, when it has to bend.
    case creak
    case gull, owl
    /// A gull that takes off.
    case wings
    /// A finger on the glass, and the two halves of a heartbeat. These are nearer
    /// than the island is, and nothing muffles them.
    case tap, heartOne, heartTwo

    /// How many times over it was recorded. They are one after another in the
    /// file, in slots of one length.
    var takes: Int {
        switch self {
        case .step: return 8
        case .stick, .cord, .hooves, .earth: return 4
        case .clack, .chop, .snort, .dig: return 6
        case .feed, .crack, .ram, .knock, .swish, .thunk, .stab, .clatter, .sizzle, .bite, .wings, .plop, .nibble, .thrash, .creak: return 3
        case .pick, .stone, .gull, .log, .splash, .struck, .pole, .pull, .gulp, .leap, .flap: return 2
        default: return 1
        }
    }
}

/// What is heard from where the player stands, and how loudly.
///
/// **All the balance in the game is in this file.** Every recording was cut to
/// one loudness, the ones that go round for ever to one and the short ones to
/// another (`Tools/farshore-assets/sound.py`), so nothing is turned up in the
/// tool to make up for something here, or the other way about.
enum SoundMix {
    /// What goes on for ever.
    enum Bed: String, CaseIterable, Sendable { case surf, wind, birds, crickets, spring, fire }

    /// Where something is heard from.
    struct Source: Equatable, Sendable {
        /// Metres.
        var away: Double
        /// −1 is all the way to the left of where the player is looking, 1 all the
        /// way to the right.
        var side = 0.0
    }

    /// Everything about where the player is that can be heard.
    struct Ear: Equatable, Sendable {
        /// As `SessionClock` has it.
        var hour = 0.0
        var sea = Source(away: .infinity)
        /// The nearest spring and the nearest fire that burns, if there are any.
        var spring: Source?
        var fire: Source?
        /// How high that fire burns, as `FireRules.strength` has it.
        var blaze = 1.0
        /// 0 in the open, 1 under the trees.
        var wood = 0.0
        /// Metres above the sea.
        var height = 0.0
        /// How near they are to going out, as `NeedSignalRules.Sight` has it.
        var swimming = 0.0
    }

    struct Level: Equatable, Sendable {
        /// Times as loud as it was cut.
        var loud: Double
        /// −1 left, 1 right.
        var pan = 0.0
        /// Hertz. Nothing higher gets through.
        var top = SoundMix.everything
    }

    /// Hertz: higher than anybody hears.
    static let everything = 18_000.0

    /// Decibels that all of it together is turned up by, last of all. The recordings
    /// are cut with room above them for their peaks, and played like that the island
    /// would be the quietest thing on the phone. What goes over the top now and then,
    /// a crackle of the fire or a gust on the summit, is bent back by the limiter.
    static let lift = 9.0

    static func level(of bed: Bed, for ear: Ear) -> Level {
        switch bed {
        case .surf:
            guard ear.sea.away < .infinity else { return Level(loud: 0) }
            // Three decibels for every doubling, which is what a line loses, and
            // then what the air and the trees between take out of it, the top
            // first.
            return Level(loud: times(-10 * log10(1 + ear.sea.away / 6) - ear.sea.away * 0.045), pan: pan(ear.sea),
                         top: max(16_000 * exp(-ear.sea.away / 50), 1_100))
        case .wind:
            return Level(loud: times(-16 + 11 * simd_smoothstep(3, 40, ear.height) - 5 * ear.wood - 2 * night(ear.hour)))
        case .birds:
            return Level(loud: chorus(ear.hour) * times(-10 + 10 * ear.wood))
        case .crickets:
            return Level(loud: night(ear.hour) * times(-14 + 6 * ear.wood))
        case .spring:
            return nearby(ear.spring, times(-5))
        case .fire:
            return nearby(ear.fire, times(-3) * ear.blaze)
        }
    }

    /// What lies between the player and the island.
    enum Cover: Equatable, Sendable {
        case open
        /// A menu, or something to read. The island is behind it and standing still.
        case muffled
        /// Closed eyes.
        case shut
    }

    /// What is left of the island behind that. The nearer the player is to going
    /// out, the more they hear it through water.
    static func through(_ cover: Cover, swimming: Double) -> Level {
        switch cover {
        case .open: return Level(loud: times(-5 * swimming), top: everything * pow(900 / everything, swimming))
        case .muffled: return Level(loud: times(-8), top: 600)
        case .shut: return Level(loud: 0, top: 300)
        }
    }

    /// Decibels that an owl's call has lost on its way here, from the farthest to
    /// the nearest.
    static let calling = -14.0 ... -2.0

    static func level(of noise: Noise) -> Double {
        switch noise {
        case .step(_, let hurry): return times(-10 + 4 * hurry)
        case .pick, .stick, .stone, .feed, .wood: return times(-6)
        // One after the other, with the wood on top of the last of them.
        case .clack: return times(-9)
        case .drink, .light, .hiss: return times(-4)
        // A tree that comes down is the loudest thing there is on the island, from the first of it to the last.
        case .chop: return times(-5)
        case .crack, .log, .ram: return times(-4)
        case .knock: return times(-6)
        case .crown: return times(-3)
        case .thud: return times(-2)
        case .cord: return times(-10)
        // The fire itself is as loud as this, and it has to be heard over that.
        case .sizzle: return times(-7)
        case .bite: return times(-12)
        // As loud as that from a few steps away, and they are never as near as that for long.
        case .snort: return times(-4)
        case .hooves: return times(-7)
        // Nobody hears much of a spear before it is there.
        case .swish: return times(-12)
        case .thunk, .struck: return times(-6)
        case .stab, .clatter, .splash: return times(-8)
        // It is right in front of them, and what comes off it comes down softly.
        case .dig: return times(-6)
        case .earth: return times(-9)
        case .pole, .pull: return times(-9)
        case .collapse: return times(-5)
        // All of that is heard with the sea right in front of them, which is as loud as a spear into it. Nobody has to keep their eyes on the float: that one has it is louder than
        // that one has tried it.
        case .nibble: return times(-9)
        case .gulp, .thrash: return times(-4)
        case .plop: return times(-6)
        case .flap: return times(-7)
        case .leap(let isDown): return times(isDown ? -5 : -12)
        case .creak: return times(-9)
        case .gull, .owl: return times(-7)
        case .wings: return times(-8)
        case .tap: return times(-15)
        case .heartOne, .heartTwo: return times(-3)
        }
    }

    /// Metres from which a short sound can be heard at all. From farther off it is lost in the wind, and takes no voice from one that is not.
    static func carries(_ noise: Noise) -> Double {
        switch noise {
        case .gull: return 160
        case .snort: return 90
        default: return 45
        }
    }

    /// How much of a short sound gets here from over there, and in which ear: up to a few steps away all of it, and half of it from twice as far. What a
    /// gull has to say is for all of the bay.
    static func reaching(_ noise: Noise, from source: Source) -> Level {
        let near = noise == .gull ? 20.0 : 8
        return Level(loud: near / max(source.away, near), pan: pan(source))
    }

    /// Decibels, the way ears count, as something to multiply by.
    static func times(_ decibels: Double) -> Double { pow(10, decibels / 20) }

    // MARK: - The hours

    /// How many of the birds are singing, 0 to 1: all of them at first light, half
    /// by the middle of the morning, more again toward evening, and none once it is
    /// dark.
    private static func chorus(_ hour: Double) -> Double {
        let evening = 0.5 + 0.25 * simd_smoothstep(0.50, 0.62, hour), dawn = 0.5 + 0.5 * (1 - simd_smoothstep(0.05, 0.20, hour))
        let light = simd_smoothstep(0.950, 0.995, hour)
        return hour > 0.9 ? light * (0.5 + 0.5 * light) : max(dawn, evening) * day(hour)
    }

    /// 1 while it is light, 0 once it is not.
    static func day(_ hour: Double) -> Double {
        hour > 0.9 ? simd_smoothstep(0.950, 0.995, hour) : 1 - simd_smoothstep(SessionClock.duskFraction - 0.02, SessionClock.duskFraction + 0.04, hour)
    }

    /// And the other way about. The two overlap, so that the last bird is still
    /// there when the first cricket starts.
    static func night(_ hour: Double) -> Double {
        simd_smoothstep(SessionClock.duskFraction - 0.03, SessionClock.duskFraction + 0.04, hour) * (1 - simd_smoothstep(0.94, 1, hour))
    }

    // MARK: - Places

    /// A small sound, that is loud beside you and gone twenty metres off.
    private static func nearby(_ source: Source?, _ loudest: Double) -> Level {
        guard let source else { return Level(loud: 0) }
        let near = 1.4, far = 20.0
        return Level(loud: loudest * max(near / max(source.away, near) - near / far, 0) / (1 - near / far), pan: pan(source))
    }

    /// Never quite all the way over, and in the middle when it is underfoot: a
    /// sound in one ear only is something wrong with the headphones.
    private static func pan(_ source: Source) -> Double { source.side * min(source.away / 3, 1) * 0.8 }
}
