import CloudKit
import Foundation

/// iCloud, and in it the zone that one island is kept in.
///
/// **There is no more in here than there has to be.** It is the only part of all this that nobody can try alone: that takes two people, and an account for each of them.
/// Whatever has to be decided is decided in `Exchange`, where it can be tried. What is said of iCloud here is from Apple's documentation.
struct ICloud: Cloud {
    let container: CKContainer, place: Place

    /// What everything is called there, whatever it is.
    static let kind = "Thing"

    /// Whoever keeps the island has it among their own things, and everybody else among what was shared with them.
    private var database: CKDatabase { place.owner == nil ? container.privateCloudDatabase : container.sharedCloudDatabase }

    func me() async throws -> String { try await Self.asking { try await container.userRecordID().recordName } }

    func news(since bookmark: Data?) async throws -> CloudNews {
        let token = bookmark.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        return try await Self.asking {
            let news = try await Self.soon(database) { try await $0.recordZoneChanges(inZoneWith: place.zoneID, since: token) }
            // Nothing is ever deleted there. Whatever somebody has taken down says so itself. And if there is one that it cannot tell us it is all asked for again: past the
            // bookmark nobody would ever come back to it.
            let parcels = try news.modificationResultsByID.values.map { try $0.get().record }.compactMap(Self.read)
            return CloudNews(parcels: parcels, bookmark: try NSKeyedArchiver.archivedData(withRootObject: news.changeToken, requiringSecureCoding: true), isMore: news.moreComing)
        }
    }

    func put(_ changes: [CloudChange]) async throws -> [UUID: CloudAnswer] {
        let records = changes.map { Self.record(for: $0, in: place) }
        let results = try await Self.asking {
            try await Self.soon(database) { try await $0.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false) }
        }
        return try Self.answers(to: changes, results.saveResults)
    }

    /// Somebody may be waiting for it. **Left alone iCloud takes its time:** what nobody has said is urgent is done when it suits the battery, and may take a week.
    fileprivate static func soon<Answer>(_ database: CKDatabase, _ question: (CKDatabase) async throws -> Answer) async rethrows -> Answer {
        let patience = CKOperation.Configuration()
        patience.qualityOfService = .userInitiated
        patience.timeoutIntervalForRequest = 20
        patience.timeoutIntervalForResource = 60
        return try await database.configuredWith(configuration: patience, body: question)
    }

    fileprivate static func asking<Answer>(_ question: () async throws -> Answer) async throws -> Answer {
        do { return try await question() } catch { throw CloudTrouble(error) }
    }

    // MARK: - As it is written there

    static func record(for change: CloudChange, in place: Place) -> CKRecord {
        let parcel = change.parcel, record = change.version.flatMap(known) ?? CKRecord(recordType: kind, recordID: CKRecord.ID(recordName: parcel.id.uuidString, zoneID: place.zoneID))
        (record["kind"], record["format"], record["body"]) = (parcel.kind, parcel.format, parcel.body)
        return record
    }

    /// `nil` if it is nothing of the island: the invitation lies there as well.
    static func read(_ record: CKRecord) -> (parcel: Parcel, version: CloudVersion)? {
        guard let id = UUID(uuidString: record.recordID.recordName), let kind = record["kind"] as? String, let format = record["format"] as? Int, let body = record["body"] as? Data else { return nil }
        return (Parcel(id: id, kind: kind, format: format, body: body), version(of: record))
    }

    /// Which version it is only iCloud understands. It wants to see all of that again when it is given another one.
    private static func version(of record: CKRecord) -> CloudVersion {
        let archive = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archive)
        archive.finishEncoding()
        return CloudVersion(data: archive.encodedData)
    }
    private static func known(_ version: CloudVersion) -> CKRecord? {
        guard let archive = try? NSKeyedUnarchiver(forReadingFrom: version.data) else { return nil }
        archive.requiresSecureCoding = true
        defer { archive.finishDecoding() }
        return CKRecord(coder: archive)
    }

    /// What it says about each of them. If something is wrong with all of them it is thrown.
    static func answers(to changes: [CloudChange], _ results: [CKRecord.ID: Result<CKRecord, any Error>]) throws -> [UUID: CloudAnswer] {
        let byName = Dictionary(results.map { ($0.key.recordName, $0.value) }, uniquingKeysWith: { one, _ in one })
        var answers: [UUID: CloudAnswer] = [:]
        for id in changes.map(\.parcel.id) {
            switch byName[id.uuidString] {
            case .success(let record): answers[id] = .kept(version(of: record))
            case .failure(let error as CKError) where error.code == .serverRecordChanged:
                answers[id] = error.serverRecord.flatMap(read).map { .other($0.parcel, $0.version) } ?? .refused(error.localizedDescription)
            // Only this one is gone.
            case .failure(let error as CKError) where error.code == .unknownItem: answers[id] = .refused(error.localizedDescription)
            case .failure(let error):
                let trouble = CloudTrouble(error)
                guard case .other = trouble else { throw trouble }
                answers[id] = .refused(error.localizedDescription)
            case nil: answers[id] = .refused("no answer")
            }
        }
        return answers
    }
}

/// iCloud, and what whoever has this phone can do there with whole islands.
struct ICloudAccount: CloudAccount {
    let container: CKContainer
    /// What a messenger shows beside the link.
    var picture: Data?

    /// `nil` if this build of the game has no storage in iCloud: to ask for that all the same is the end of the process. It is written into the app when it is built.
    static func ofThisGame(_ bundle: Bundle = .main, picture: Data? = nil) -> ICloudAccount? {
        guard let name = bundle.object(forInfoDictionaryKey: "FarshoreCloud") as? String, !name.isEmpty else { return nil }
        return ICloudAccount(container: CKContainer(identifier: name), picture: picture)
    }

    func cloud(at place: Place) -> any Cloud { ICloud(container: container, place: place) }

    func makeRoom(at place: Place) async throws {
        try await ICloud.asking { try await ICloud.soon(container.privateCloudDatabase) { _ = try await $0.save(CKRecordZone(zoneID: place.zoneID)) } }
    }

    /// Everybody who has the link can come, and build. Somebody can only be invited by name if their account knows that address, and not everybody who plays writes to each
    /// other through Apple.
    func open(_ place: Place, as host: String) async throws -> URL {
        try await ICloud.asking {
            try await ICloud.soon(container.privateCloudDatabase) { database in
                var share = CKShare(recordZoneID: place.zoneID)
                do { if let there = try await database.record(for: share.recordID) as? CKShare { share = there } } catch let error as CKError where error.code == .unknownItem {}
                share[CKShare.SystemFieldKey.title] = Self.title(for: host)
                share[CKShare.SystemFieldKey.thumbnailImageData] = picture
                share.publicPermission = .readWrite
                let saved = try await database.modifyRecords(saving: [share], deleting: []).saveResults[share.recordID]?.get() as? CKShare
                guard let link = saved?.url ?? share.url else { throw CloudTrouble.other("no link") }
                return link
            }
        }
    }

    func invitation(at link: URL) async throws -> Invitation {
        // Whatever is not from there iCloud knows nothing about.
        guard Self.isOurs(link) else { throw CloudTrouble.gone }
        let paper = try await ICloud.asking { try await container.shareMetadata(for: link) }
        guard paper.containerIdentifier == container.containerIdentifier else { throw CloudTrouble.gone }
        return Self.invitation(paper, link)
    }

    func accept(_ invitation: Invitation) async throws {
        guard !invitation.isIn else { return }
        guard let paper = invitation.ticket as? CKShare.Metadata else { throw CloudTrouble.other("no invitation") }
        try await ICloud.asking {
            do { _ = try await container.accept(paper) } catch {
                // They may have said so before, and the answer was lost.
                guard try await container.shareMetadata(for: invitation.link).participantStatus == .accepted else { throw error }
            }
        }
    }

    /// With the zone the share is gone as well. Somebody who was invited takes themselves off it by deleting the share from what was shared with them.
    func close(_ place: Place) async throws {
        try await ICloud.asking {
            if place.owner == nil {
                try await ICloud.soon(container.privateCloudDatabase) { _ = try await $0.deleteRecordZone(withID: place.zoneID) }
            } else {
                try await ICloud.soon(container.sharedCloudDatabase) { _ = try await $0.deleteRecord(withID: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: place.zoneID)) }
            }
        }
    }

    // MARK: - The link

    static func invitation(_ paper: CKShare.Metadata, _ link: URL? = nil) -> Invitation {
        let zone = paper.share.recordID.zoneID
        return Invitation(place: Place(zone: zone.zoneName, owner: paper.participantRole == .owner ? nil : zone.ownerName), link: link ?? paper.share.url ?? URL(string: "https://www.icloud.com/share")!,
                          host: host(in: paper.share[CKShare.SystemFieldKey.title] as? String), isIn: paper.participantRole == .owner || paper.participantStatus == .accepted, ticket: paper)
    }

    private static let rest = " · Farshore"
    /// What whoever gets the link sees of it, also before they have the game.
    static func title(for host: String) -> String { host + rest }
    static func host(in title: String?) -> String { title.map { $0.hasSuffix(rest) ? String($0.dropLast(rest.count)) : $0 } ?? "" }

    /// The link in whatever somebody has copied. A messenger can put more round it than they see.
    static func link(in text: String) -> URL? {
        let all = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return all?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first(where: isOurs)
    }
    private static func isOurs(_ link: URL) -> Bool {
        guard let host = link.host()?.lowercased() else { return false }
        return ["icloud.com", "icloud.com.cn"].contains { host == $0 || host.hasSuffix("." + $0) } && link.path().hasPrefix("/share")
    }
}

extension Place {
    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zone, ownerName: owner ?? CKCurrentUserDefaultName) }
}

extension CloudTrouble {
    /// What it means for the island that iCloud has said that.
    init(_ error: any Error) {
        if let known = error as? CloudTrouble { self = known; return }
        if (error as? URLError)?.code == .notConnectedToInternet { self = .offline; return }
        guard let error = error as? CKError else { self = .other(error.localizedDescription); return }
        switch error.code {
        case .notAuthenticated, .accountTemporarilyUnavailable: self = .noAccount
        case .networkUnavailable, .networkFailure, .serverResponseLost: self = .offline
        case .requestRateLimited, .zoneBusy, .serviceUnavailable: self = .busy(error.retryAfterSeconds ?? 30)
        case .quotaExceeded: self = .full
        case .zoneNotFound, .userDeletedZone, .unknownItem: self = .gone
        case .changeTokenExpired: self = .forgotten
        case .limitExceeded: self = .tooMany
        case .partialFailure where error.partialErrorsByItemID?.isEmpty == false: self.init(error.partialErrorsByItemID!.values.first!)
        default: self = .other(String(error.code.rawValue))
        }
    }
}
