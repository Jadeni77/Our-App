import Foundation

/// Where an island is in iCloud.
///
/// **There is a new one each time that an island is shared,** and when that is over it is gone. So there is never anything there from before: not who was on it, not how far
/// a phone had read, and not, in the middle of the new one, the old island of somebody who has deleted the game and begun again.
struct Place: Codable, Hashable, Sendable {
    /// Which of the game's islands it is, and two words that nobody else has: one for the island, and one for this time.
    var zone: String
    /// What iCloud calls whoever keeps it. `nil` if that is whoever has this phone.
    var owner: String?

    static func new(for asset: String) -> Place { Place(zone: [asset, UUID().uuidString, UUID().uuidString].joined(separator: "-")) }
    /// Where the same island is the next time.
    var next: Place { Place(zone: island + "-" + UUID().uuidString, owner: owner) }
    func isSameIsland(as other: Place) -> Bool { (island, owner) == (other.island, other.owner) }

    private var island: String { String(zone.dropLast(37)) }
    /// Which of the game's islands it is.
    var asset: String { String(island.dropLast(37)) }
}

/// What a link leads to, before anybody has said yes to it.
struct Invitation: Sendable {
    let place: Place, link: URL
    /// What whoever has made it calls themselves.
    let host: String
    /// Whether they are on that island already, as far as iCloud knows.
    var isIn = false
    /// Whatever iCloud wants to see when they say yes.
    let ticket: any Sendable
}

/// What can be done in iCloud with an island as a whole. In the game that is `ICloudAccount`, and for tests there is `PretendAccount`.
protocol CloudAccount: Sendable {
    func cloud(at place: Place) -> any Cloud

    /// From then on there is room for an island. If there was already, nothing happens to what is there.
    func makeRoom(at place: Place) async throws

    /// Lets in everybody who has the link that comes back, and that is the same one until it is closed again.
    func open(_ place: Place, as host: String) async throws -> URL

    /// Whose island that is. Throws `gone` if there is none behind it, or not any more.
    func invitation(at link: URL) async throws -> Invitation

    /// They have said yes. To say so twice does no harm.
    func accept(_ invitation: Invitation) async throws

    /// Whoever keeps the island takes it out of iCloud, and everybody is out. Anybody else is out themselves, and nobody but them.
    func close(_ place: Place) async throws
}
