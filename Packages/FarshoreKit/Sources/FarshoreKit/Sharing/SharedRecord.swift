import CryptoKit
import Foundation

/// One thing about an island, as it goes from one phone to another: something that stands or lies there, a square metre of its ground, something planted, what somebody
/// has put into a rack, or somebody who is on it.
///
/// **It says how that is and not what somebody did.** So nothing is wrong if it arrives twice, or late, or after a newer one: see `counts(over:)`.
struct SharedRecord: Equatable, Sendable {
    /// What it is called on every phone. Two that have the same one are two versions of the same thing.
    let id: UUID
    let worldID: UUID
    let content: Content

    enum Content: Equatable, Sendable {
        case placement(Placement), ground(Ground), crop(Plant), tally(Tally), member(Member)
    }

    /// See `FarshorePlacement`.
    struct Placement: Codable, Equatable, Sendable {
        var kind: String
        var x: Double, z: Double, yaw: Double
        var createdAt: Date, updatedAt: Date
        var deletedAt: Date?
    }

    /// See `FarshoreTerrainEdit`.
    struct Ground: Codable, Equatable, Sendable {
        var x: Int, z: Int
        var points: Data
        var updatedAt: Date
    }

    /// See `FarshoreCrop`.
    struct Plant: Codable, Equatable, Sendable {
        var x: Int, z: Int
        var kind: String
        var plantedAt: Date, updatedAt: Date
        var pulledAt: Date?
    }

    /// See `FarshoreTally`. Every phone writes only its own.
    struct Tally: Codable, Equatable, Sendable {
        var rack: UUID
        var kind: String
        var put: Int, took: Int
        var writtenOff: Int
    }

    /// Somebody who is on the island. Everybody writes only their own (F7).
    struct Member: Codable, Equatable, Sendable {
        /// What iCloud calls them. That is not a name, and nobody ever sees it.
        var author: String
        /// What they call themselves.
        var name: String
        var isHost: Bool
        /// Whether they are there now, or were when anybody last heard of them, and when that was.
        var isHere: Bool
        var seenAt: Date
        /// Whether they do not want to be on it any more.
        var hasLeft = false

        static let longestName = 24
        static func id(_ author: String, worldID: UUID) -> UUID {
            uuidV5(namespace: UUID(uuidString: "F0A25000-0000-4000-8000-00000000000D")!, name: worldID.uuidString + "/" + author)
        }
    }

    // MARK: - Which of two counts

    /// Whether this is the version of it that counts, and not that one.
    ///
    /// **It is decided by nothing but what the two of them say,** and never by which of them was here first. Then it does not matter who was out of touch, and for how
    /// long, or in which order the news comes: two phones that have heard the same have the same island, and need not ask each other. Of two that are not the same it is
    /// always exactly one.
    ///
    /// - What was taken down is down for good (P21), and it was at the first time that somebody did it.
    /// - A log is where somebody put it last. Nothing else goes from one place to another.
    /// - A trap is set or shut, whichever it was last.
    /// - What both of them made, the first fire or the same stump, is as it was made first.
    /// - The ground is as it was dug last.
    /// - The plant that was planted last is the one that stands there, unless somebody has pulled up that one.
    /// - What somebody has put into a rack and taken out of it only ever gets more.
    func counts(over other: SharedRecord) -> Bool {
        let order: Order
        switch (content, other.content) {
        case (.placement(let one), .placement(let two)):
            order = Self.first(one.deletedAt ?? .distantFuture, two.deletedAt ?? .distantFuture) || Self.last(one.movedAt, two.movedAt) || Self.first(one.createdAt, two.createdAt)
        case (.ground(let one), .ground(let two)): order = Self.last(one.updatedAt, two.updatedAt)
        case (.crop(let one), .crop(let two)):
            order = Self.last(one.plantedAt, two.plantedAt) || Self.first(one.pulledAt ?? .distantFuture, two.pulledAt ?? .distantFuture)
        case (.member(let one), .member(let two)): order = Self.last(one.seenAt, two.seenAt)
        default: order = .same
        }
        return order == .same ? other.rest.isBefore(rest) : order == .counts
    }

    private enum Order {
        case counts, same, loses
        static func || (one: Order, two: @autoclosure () -> Order) -> Order { one == .same ? two() : one }
    }
    private static func first(_ one: Date, _ two: Date) -> Order { one == two ? .same : one < two ? .counts : .loses }
    private static func last(_ one: Date, _ two: Date) -> Order { first(two, one) }

    /// What decides if nothing else does: all the rest of what it says. It is compared as numbers and words, and not as it is written into iCloud, because
    /// that depends on the version of iOS.
    private struct Rest {
        let numbers: [Double], words: [String]
        var bytes = Data()

        func isBefore(_ other: Rest) -> Bool {
            for (one, two) in zip(numbers, other.numbers) where one.bitPattern != two.bitPattern { return one.isTotallyOrdered(belowOrEqualTo: two) }
            for (one, two) in zip(words, other.words) where !one.utf8.elementsEqual(two.utf8) { return one.utf8.lexicographicallyPrecedes(two.utf8) }
            return bytes.lexicographicallyPrecedes(other.bytes)
        }
    }
    private var rest: Rest {
        // What kind of thing it is comes first.
        func seconds(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
        let world = worldID.uuidString
        switch content {
        // Of a fire or a shelter, and of a log that nobody has moved, the one that comes first.
        case .placement(let it): return Rest(numbers: [0, -seconds(it.updatedAt), -it.x, -it.z, -it.yaw], words: [it.kind, world])
        case .ground(let it): return Rest(numbers: [1, Double(it.x), Double(it.z)], words: [world], bytes: it.points)
        case .crop(let it): return Rest(numbers: [2, Double(it.x), Double(it.z), seconds(it.updatedAt)], words: [it.kind, world])
        // None of them ever gets less, so of two the later one is not behind in any.
        case .tally(let it): return Rest(numbers: [4, Double(it.put), Double(it.took), Double(it.writtenOff)], words: [it.kind, it.rack.uuidString, world])
        case .member(let it): return Rest(numbers: [3, it.isHost ? 1 : 0, it.isHere ? 1 : 0, it.hasLeft ? 1 : 0], words: [it.name, it.author, world])
        }
    }
}

extension SharedRecord.Placement {
    /// When something last became of it, if anything has: a log is somewhere else, or a trap is set again or has shut.
    fileprivate var movedAt: Date { updatedAt != createdAt ? updatedAt : .distantPast }
}

/// A record as it is kept in iCloud, where nobody but the game knows what is in it.
struct Parcel: Equatable, Sendable {
    let id: UUID
    let kind: String
    /// Which version of the game's records it is: see `SharedRecord.format`.
    let format: Int
    let body: Data

    /// Another one whenever anything about it is different. What has to be sent is told by that.
    var print: String { SHA256.hash(data: Data(kind.utf8) + body).prefix(9).map { String(format: "%02x", $0) }.joined() }
}

extension SharedRecord {
    /// **To be raised with everything that is new in a record,** and with every new kind of one. A phone with the version before leaves all of those alone, instead of
    /// sending them back without what it has never heard of, and reads them when it has the new version: see `Exchange`. What is new has to be optional: whatever was
    /// written before that is without it.
    static let format = 4

    /// **Which version somebody needs to read it,** and not which one has written it: with that, a phone that has not had the next version of the game yet would not hear of
    /// anything any more. What there was from the beginning is 1. A rack is 2, and what is in it, a trap is 3, and fish in a rack are 4.
    var format: Int {
        switch content {
        case .placement(let it):
            switch PlacementKind(storing: it.kind) {
            case .rack: return 2
            case .trap, .sprung: return 3
            case .campfire, .felled, .log, .shelter, .built, .bed, .unknown: return 1
            }
        case .tally(let it): return it.kind == Supply.fish.rawValue ? 4 : 2
        case .ground, .crop, .member: return 1
        }
    }

    /// All of it but its id. The keys are in the order of the alphabet: written twice it is the same twice.
    func packed() throws -> Parcel {
        func write(_ kind: String, _ content: some Encodable) throws -> Parcel {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return Parcel(id: id, kind: kind, format: format, body: try encoder.encode(OnIsland(world: worldID, content: content)))
        }
        switch content {
        case .placement(let content): return try write("placement", content)
        case .ground(let content): return try write("ground", content)
        case .crop(let content): return try write("crop", content)
        case .tally(let content): return try write("tally", content)
        case .member(let content): return try write("member", content)
        }
    }

    /// `nil` if this version of the game does not know what that is, or if it makes no sense.
    init?(_ parcel: Parcel) {
        guard parcel.format <= Self.format else { return nil }
        func read<Content: Decodable>(_ make: (Content) -> SharedRecord.Content) -> (UUID, SharedRecord.Content)? {
            (try? JSONDecoder().decode(OnIsland<Content>.self, from: parcel.body)).map { ($0.world, make($0.content)) }
        }
        let known: (world: UUID, content: Content)?
        switch parcel.kind {
        case "placement": known = read(Content.placement)
        case "ground": known = read(Content.ground)
        case "crop": known = read(Content.crop)
        case "tally": known = read(Content.tally)
        case "member": known = read(Content.member)
        default: known = nil
        }
        guard let known, known.content.makesSense else { return nil }
        self.init(id: parcel.id, worldID: known.world, content: known.content.shortened)
    }

    /// What it says, and beside that on which island that is.
    fileprivate struct OnIsland<Content> {
        let world: UUID, content: Content
        enum Key: String, CodingKey { case world }
    }
}

extension SharedRecord.OnIsland: Encodable where Content: Encodable {
    func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Key.self)
        try fields.encode(world, forKey: .world)
        try content.encode(to: encoder)
    }
}
extension SharedRecord.OnIsland: Decodable where Content: Decodable {
    init(from decoder: any Decoder) throws {
        world = try decoder.container(keyedBy: Key.self).decode(UUID.self, forKey: .world)
        content = try Content(from: decoder)
    }
}

private extension SharedRecord.Content {
    /// Whether the game can go on with that. Nobody writes such numbers, but if one was ever there it would end the game each time that it is started, and on both
    /// phones.
    var makesSense: Bool {
        func isNear(_ places: Double...) -> Bool { places.allSatisfy { abs($0) < 10_000 } }
        func isSometime(_ moments: Date?...) -> Bool { moments.allSatisfy { $0.map { abs($0.timeIntervalSinceReferenceDate) < 1e10 } ?? true } }
        switch self {
        case .placement(let it): return PlacementKind.shared.contains(.init(storing: it.kind)) && isNear(it.x, it.z, it.yaw) && isSometime(it.createdAt, it.updatedAt, it.deletedAt)
        case .ground(let it): return (0..<10_000).contains(it.x) && (0..<10_000).contains(it.z) && it.points.count == 32 && isSometime(it.updatedAt)
        case .crop(let it): return (0..<10_000).contains(it.x) && (0..<10_000).contains(it.z) && isSometime(it.plantedAt, it.updatedAt, it.pulledAt)
        case .tally(let it): return [it.put, it.took, it.writtenOff].allSatisfy { (0..<1_000_000_000).contains($0) }
        case .member(let it): return isSometime(it.seenAt)
        }
    }

    var shortened: Self {
        guard case .member(var member) = self else { return self }
        member.name = String(member.name.prefix(SharedRecord.Member.longestName))
        return .member(member)
    }
}
