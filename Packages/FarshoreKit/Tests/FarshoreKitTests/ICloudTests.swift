import CloudKit
import Foundation
import Testing
@testable import FarshoreKit

/// What goes to iCloud and comes from there. Nobody can ask it anything in a test: that takes an account. This is what can be known without one.
struct ICloudTests {
    private static let place = Place(zone: "farshore02-157BC339-F56B-5B46-82D1-01BB3CBED99D", owner: "_8c1f")
    private static let parcel = Parcel(id: UUID(uuidString: "157BC339-F56B-5B46-82D1-01BB3CBED99D")!, kind: "log", format: 1, body: Data((0...255).map { UInt8($0) }))

    /// It comes back as it was sent, and with what iCloud has to say of the version that it is.
    @Test func whatGoesThereComesBack() throws {
        let sent = ICloud.record(for: CloudChange(parcel: Self.parcel, version: nil), in: Self.place), (back, version) = try #require(ICloud.read(sent))
        #expect(back == Self.parcel)
        #expect(sent.recordID.zoneID == CKRecordZone.ID(zoneName: Self.place.zone, ownerName: "_8c1f"))
        #expect(sent.recordType == ICloud.kind && Set(sent.allKeys()) == ["kind", "format", "body"])
        let next = Parcel(id: Self.parcel.id, kind: "log", format: 2, body: Data([7]))
        // Another version of the same thing, and not another thing.
        let again = ICloud.record(for: CloudChange(parcel: next, version: version), in: Place(zone: "elsewhere"))
        #expect(again.recordID == sent.recordID && again.recordType == ICloud.kind)
        #expect(ICloud.read(again)?.parcel == next)
        // Whatever cannot be read says nothing.
        #expect(ICloud.record(for: CloudChange(parcel: next, version: CloudVersion(data: Data("?".utf8))), in: Self.place).recordID == sent.recordID)
    }

    /// The invitation itself lies between the things of the island, and somebody can have put something else there.
    @Test func whatIsNotOfTheIslandIsLeftOut() {
        let zone = CKRecordZone.ID(zoneName: "z", ownerName: CKCurrentUserDefaultName)
        #expect(ICloud.read(CKShare(recordZoneID: zone)) == nil)
        #expect(ICloud.read(CKRecord(recordType: ICloud.kind, recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))) == nil)
        let named = CKRecord(recordType: ICloud.kind, recordID: CKRecord.ID(recordName: "somebody", zoneID: zone))
        (named["kind"], named["format"], named["body"]) = ("log", 1, Data())
        #expect(ICloud.read(named) == nil)
    }

    /// **What it means decides what is done about it.** What is only so for a while must not look like the end of it.
    @Test(arguments: [
        (CKError.Code.notAuthenticated, CloudTrouble.noAccount), (.accountTemporarilyUnavailable, .noAccount),
        (.networkUnavailable, .offline), (.networkFailure, .offline), (.serverResponseLost, .offline),
        (.requestRateLimited, .busy(12)), (.zoneBusy, .busy(12)), (.serviceUnavailable, .busy(12)),
        (.quotaExceeded, .full), (.zoneNotFound, .gone), (.userDeletedZone, .gone), (.unknownItem, .gone),
        (.changeTokenExpired, .forgotten), (.limitExceeded, .tooMany),
        (.permissionFailure, .other("10")), (.internalError, .other("1")), (.badContainer, .other("5")),
    ]) func whatIsWrongWithIt(_ code: CKError.Code, _ trouble: CloudTrouble) {
        let error = CKError(code, userInfo: [CKErrorRetryAfterKey: 12.0])
        #expect(CloudTrouble(error) == trouble)
        // Said of one of many it is the same.
        #expect(CloudTrouble(CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [Self.place.zoneID: error as NSError]])) == trouble)
        #expect(CloudTrouble(trouble) == trouble)
    }

    @Test func itSaysNothingAboutWhatIsNotFromICloud() {
        #expect(CloudTrouble(CKError(.requestRateLimited)) == .busy(30), "it need not say for how long")
        #expect(CloudTrouble(CKError(.partialFailure)) == .other("2"))
        #expect(CloudTrouble(URLError(.notConnectedToInternet)) == .offline)
        guard case .other = CloudTrouble(CocoaError(.fileNoSuchFile)) else { return #expect(Bool(false)) }
    }

    /// Of many each is told for itself. If all of them are concerned that is what is said, or the same would be tried over and over.
    @Test func eachIsAnsweredForItself() throws {
        let ids = (0..<4).map { _ in UUID() }, changes = ids.map { CloudChange(parcel: Parcel(id: $0, kind: "log", format: 1, body: Data([1])), version: nil) }
        let there = ICloud.record(for: CloudChange(parcel: Parcel(id: ids[1], kind: "log", format: 1, body: Data([9])), version: nil), in: Self.place)
        func answers(_ last: CKError) throws -> [UUID: CloudAnswer] {
            let results: [Result<CKRecord, any Error>] = [.success(ICloud.record(for: changes[0], in: Self.place)), .failure(CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: there])), .failure(last)]
            return try ICloud.answers(to: changes, Dictionary(uniqueKeysWithValues: zip(ids.map { CKRecord.ID(recordName: $0.uuidString, zoneID: Self.place.zoneID) }, results)))
        }
        let all = try answers(CKError(.invalidArguments))
        if case .kept = all[ids[0]] {} else { Issue.record("\(all)") }
        if case .other(let parcel, _) = all[ids[1]] { #expect(parcel.body == Data([9])) } else { Issue.record("\(all)") }
        for id in ids[2...] { if case .refused = all[id] {} else { Issue.record("\(all)") } }
        #expect(throws: CloudTrouble.full) { try answers(CKError(.quotaExceeded)) }
        #expect(throws: CloudTrouble.gone) { try answers(CKError(.zoneNotFound)) }
        // Something that is not there any more is not the end of the island.
        if case .refused = try answers(CKError(.unknownItem))[ids[2]] {} else { Issue.record("not refused") }
    }

    /// Whoever gets the link sees who it is from before they have the game. The game says it in their own language.
    @Test(arguments: ["Mei", "小美", "A · B", ""]) func theLinkSaysWhoItIsFrom(_ name: String) {
        #expect(ICloudAccount.host(in: ICloudAccount.title(for: name)) == name)
        #expect(ICloudAccount.title(for: name).contains("Farshore"))
        #expect(ICloudAccount.host(in: "Something else") == "Something else" && ICloudAccount.host(in: nil) == "")
    }

    /// Whatever somebody pastes: the link on its own, or everything that was written round it.
    @Test(arguments: [
        ("https://www.icloud.com/share/0abCd_EF#Mei", "https://www.icloud.com/share/0abCd_EF#Mei"),
        ("来我的岛！https://www.icloud.com/share/0abCd_EF 快点", "https://www.icloud.com/share/0abCd_EF"),
        ("See https://example.org and then https://www.icloud.com/share/0abCd_EF.", "https://www.icloud.com/share/0abCd_EF"),
        ("https://www.icloud.com.cn/share/0abCd_EF", "https://www.icloud.com.cn/share/0abCd_EF"),
        ("https://share.icloud.com/share/0abCd_EF", "https://share.icloud.com/share/0abCd_EF"),
        ("https://example.org/share/0abCd_EF", nil), ("https://noticloud.com/share/0abCd_EF", nil), ("https://www.icloud.com/notes/0abCd_EF", nil), ("hello", nil), ("", nil),
    ] as [(String, String?)]) func theLinkIsFoundInWhatIsPasted(_ text: String, _ link: String?) {
        #expect(ICloudAccount.link(in: text)?.absoluteString == link)
    }
}
