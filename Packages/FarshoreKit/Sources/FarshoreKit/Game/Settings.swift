import Foundation

/// What the player has decided about the game, as opposed to in it. Kept on
/// this phone and never with the island: how fast *your* thumb turns the world
/// is nothing to do with whoever you share it with.
struct Settings: Codable, Equatable, Sendable {
    /// How the island is drawn.
    enum Picture: String, Codable, CaseIterable, Sendable {
        /// As finely as it can be and still keep up.
        case automatic
        /// Twice as often, and as finely as that leaves room for.
        case smooth
        /// Every point the screen has, whatever it costs.
        case sharp

        var framesPerSecond: Int { self == .smooth ? 60 : 30 }
    }

    /// Nobody, until they have been asked.
    var who: Person.Who?
    /// Times the usual rate.
    var lookSpeed = 1.0
    var isLookInverted = false
    var isLeftHanded = false
    var hasHaptics = true
    var volume = 0.8
    var picture = Picture.automatic
    var learned: Set<Lesson> = []

    static let lookSpeeds = 0.4...2.2

    init() {}

    /// **Whatever is missing or makes no sense is what it would have been.** A
    /// build that adds a setting reads what the last one wrote, and one word it
    /// does not know must not cost the player all the others.
    init(from decoder: Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ otherwise: Value) -> Value {
            ((try? kept.decodeIfPresent(Value.self, forKey: key)) ?? nil) ?? otherwise
        }
        who = read(.who, who)
        lookSpeed = min(max(read(.lookSpeed, lookSpeed), Self.lookSpeeds.lowerBound), Self.lookSpeeds.upperBound)
        isLookInverted = read(.isLookInverted, isLookInverted)
        isLeftHanded = read(.isLeftHanded, isLeftHanded)
        hasHaptics = read(.hasHaptics, hasHaptics)
        volume = min(max(read(.volume, volume), 0), 1)
        picture = read(.picture, picture)
        // One by one, so that a lesson this build has never heard of is not all
        // of them forgotten.
        learned = Set(read(.learned, [String]()).compactMap(Lesson.init))
    }

    // MARK: - On the phone

    private static let key = "farshore.settings"

    static func load(from defaults: UserDefaults) -> Settings {
        guard let data = defaults.data(forKey: key) else { return Settings() }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
