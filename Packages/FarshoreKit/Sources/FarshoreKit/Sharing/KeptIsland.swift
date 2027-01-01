import Foundation

/// How an island is shared, or was. It lies beside the island.
struct Share: Codable, Equatable, Sendable {
    var place: Place
    /// What whoever has invited them calls themselves. `nil` on the phone of whoever that is.
    var host: String?
    /// Whoever has this gets to it. There is one from when all of it is there until it is over.
    var link: URL?
    /// When it was all there for the first time. Before that nobody can go there.
    var since: Date?
    /// From then on it is an island like any other. Nothing if it is shared, or on the way to that.
    var endedAt: Date?

    var isOn: Bool { link != nil }
}

/// One of the islands on this phone, and where everything lies that belongs to it.
struct KeptIsland: Identifiable, Equatable, Sendable {
    /// What its folder is called. That of the one that was here first has no name.
    let id: String
    let folder: URL
    /// `nil` if it never was, or if nobody knows any more.
    private(set) var share: Share?

    init(id: String, folder: URL) {
        (self.id, self.folder) = (id, folder)
        share = (try? Data(contentsOf: paper)).flatMap { try? PropertyListDecoder().decode(Share.self, from: $0) }
    }

    /// Whether it is the one that everybody has, and nobody has invited them to.
    var isFirst: Bool { id.isEmpty }

    var store: URL { folder.appending(path: "Farshore.store") }
    /// What is remembered of iCloud: see `ExchangeNotes`.
    var notes: URL { folder.appending(path: "Farshore.notes") }
    private var paper: URL { folder.appending(path: "Farshore.share") }

    /// It is going to be shared, there. If that is broken off it is gone on with in the same place the next time.
    ///
    /// Nothing that is remembered of iCloud is of any use for that: it can be another place, or somebody else can be signed in by now.
    mutating func begin(at place: Place) throws {
        var share = share ?? Share(place: place)
        (share.place, share.link, share.endedAt) = (place, nil, nil)
        try keep(share)
        if FileManager.default.fileExists(atPath: notes.path) { try FileManager.default.removeItem(at: notes) }
    }

    mutating func keep(_ share: Share) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(share).write(to: paper, options: .atomic)
        self.share = share
    }
}

/// The islands on this phone: their own, and those that somebody has invited them to.
///
/// **Each of them has a folder of its own, and there is no list of them anywhere.** A list can be lost, or say something else than what is there, and then an island is
/// gone although it is not.
struct Islands: Sendable {
    let home: URL
    private var others: URL { home.appending(path: "Islands", directoryHint: .isDirectory) }

    init(in home: URL) { self.home = home }
    static let onThisPhone = Islands(in: .applicationSupportDirectory)

    /// Everybody has this one. It lies where it did when there was only one.
    var first: KeptIsland { KeptIsland(id: "", folder: home) }

    /// Wherever somebody can go: their own one first, and then the others as they came to them.
    func all() -> [KeptIsland] {
        // Somebody may have been on the way to one when the game was closed.
        [first] + folders().filter { $0.share == nil || $0.share?.since != nil }.sorted { ($0.share?.since ?? .distantPast, $0.id) < ($1.share?.since ?? .distantPast, $1.id) }
    }

    /// The first one, if there is none that is called that.
    func named(_ id: String?) -> KeptIsland { all().first { $0.id == id } ?? first }

    /// One that somebody was on the way to when it was broken off.
    func begun(at place: Place) -> KeptIsland? { folders().first { $0.share?.place.isSameIsland(as: place) == true && $0.share?.since == nil } }

    func new() throws -> KeptIsland {
        let id = UUID().uuidString, folder = others.appending(path: id, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return KeptIsland(id: id, folder: folder)
    }

    private func folders() -> [KeptIsland] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: others.path)) ?? []
        return names.filter { UUID(uuidString: $0) != nil }.map { KeptIsland(id: $0, folder: others.appending(path: $0, directoryHint: .isDirectory)) }
    }
}
