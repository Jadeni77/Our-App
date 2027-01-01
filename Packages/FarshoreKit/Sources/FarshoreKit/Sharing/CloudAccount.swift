import Foundation

/// Where an island is in iCloud.
///
/// **There is a new one for every island that is ever shared.** With one name for all of them, somebody who deletes the game and begins again would find their old
/// island in the middle of the new one as soon as they shared that.
struct Place: Codable, Hashable, Sendable {
    /// Which of the game's islands it is, and a word that nobody else has.
    var zone: String
    /// What iCloud calls whoever keeps it. `nil` if that is whoever has this phone.
    var owner: String?

    static func new(for asset: String) -> Place { Place(zone: asset + "-" + UUID().uuidString) }
    /// Which of the game's islands it is.
    var asset: String { String(zone.dropLast(37)) }
}

/// What a link leads to, before anybody has said yes to it.
struct Invitation: Sendable {
    let place: Place, link: URL
    /// What whoever has made it calls themselves.
    let host: String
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

    /// Whoever keeps the island lets in nobody else any more, and who had come is out. Anybody else is out themselves, and nobody but them.
    func close(_ place: Place) async throws
}
