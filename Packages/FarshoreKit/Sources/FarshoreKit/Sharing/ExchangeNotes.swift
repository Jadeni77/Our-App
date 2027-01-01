import Foundation

/// What a phone remembers of the last time that it heard from iCloud. It lies beside the island's file.
///
/// **Nothing in here says more than what was seen.** How far it has read is only written down once all of that is safe on this phone, and what iCloud has of the island is
/// written down of each thing as it was there. What has to be sent is worked out from that every time and never remembered. So if this file is lost, or does not fit any more,
/// everything is read again, and that is all that happens.
struct ExchangeNotes: Codable, Equatable {
    /// Which version of the game's records it could read: see `SharedRecord.format`.
    var format = SharedRecord.format
    /// Where all of this is so. Of another place nothing is known by it.
    var place: Place?
    /// What iCloud calls whoever has this phone.
    var account: String?
    var bookmark: Data?
    /// Whether it has ever come to the end. Until then it is only a part of the island.
    var isComplete = false
    /// What iCloud has of everything, by its print: see `Parcel.print`.
    var confirmed: [String: String] = [:]
    /// What is there and cannot be read here, because it takes a newer version of the game. This one does not write over it.
    var unread: Set<String> = []
    /// Everybody who is on the island, and also whoever has this phone.
    var members: [String: SharedRecord.Member] = [:]

    init() {}
    /// Throws if there are none that can be read.
    init(at url: URL) throws { self = try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: url)) }
    func write(to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Everything is read again from the beginning. What iCloud has is what comes then, and not what it once had.
    mutating func startOver() { (format, bookmark, confirmed, unread) = (SharedRecord.format, nil, [:], []) }
}
