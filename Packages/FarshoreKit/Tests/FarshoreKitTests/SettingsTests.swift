import Foundation
import Testing
@testable import FarshoreKit

struct SettingsTests {
    private func read(_ json: String) throws -> Settings { try JSONDecoder().decode(Settings.self, from: Data(json.utf8)) }

    @Test func whatIsKeptIsWhatComesBack() throws {
        let defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
        var settings = Settings()
        settings.who = .man
        settings.lookSpeed = 1.7
        settings.isLookInverted = true
        settings.isLeftHanded = true
        settings.hasHaptics = false
        settings.volume = 0.25
        settings.picture = .smooth
        settings.learned = [.walk, .water]
        settings.save(to: defaults)
        #expect(Settings.load(from: defaults) == settings)
    }

    @Test func aPhoneThatHasNeverRunItGetsTheOrdinaryOnes() throws {
        let defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
        #expect(Settings.load(from: defaults) == Settings())
        #expect(Settings().who == nil, "nobody has been asked yet")
        defaults.set(Data("not json".utf8), forKey: "farshore.settings")
        #expect(Settings.load(from: defaults) == Settings())
    }

    /// **One word it does not know costs the player that word and no other.** A
    /// later build adds a setting or a lesson; the player goes back a version, or
    /// their old phone reads it. Losing the whole of it would hand a left-handed
    /// player a right-handed game.
    @Test func whateverItCannotReadIsWhatItWouldHaveBeen() throws {
        let read = try read("""
        {"isLeftHanded": true, "picture": "hologram", "learned": ["walk", "swim"], "who": "nobody", "lookSpeed": "fast", "weather": 3}
        """)
        #expect(read.isLeftHanded)
        #expect(read.picture == .automatic)
        #expect(read.learned == [.walk])
        #expect(read.who == nil)
        #expect(read.lookSpeed == 1)
        #expect(read.hasHaptics)
    }

    /// A number out of range is a game that cannot be turned round in, or one
    /// that spins, with the slider that would fix it off the end of its track.
    @Test func numbersAreKeptWhereTheSlidersCanReachThem() throws {
        let wild = try read(#"{"lookSpeed": 900, "volume": -3}"#)
        #expect(wild.lookSpeed == Settings.lookSpeeds.upperBound)
        #expect(wild.volume == 0)
    }
}
