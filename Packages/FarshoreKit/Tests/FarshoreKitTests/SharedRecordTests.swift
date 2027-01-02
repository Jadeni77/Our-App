import Foundation
import Testing
@testable import FarshoreKit

/// What goes from one phone to another about an island.
struct SharedRecordTests {
    private static let world = UUID(uuidString: "157BC339-F56B-5B46-82D1-01BB3CBED99D")!, id = UUID(uuidString: "E7138DD5-D74E-523D-A6CB-525BE9D4382D")!
    private static let began = Date(timeIntervalSinceReferenceDate: 820_000_000.123_456_7)

    /// One of every kind, with everything in it that there can be.
    static func one(_ kind: String, at moment: Date = began) -> SharedRecord {
        let content: SharedRecord.Content
        switch kind {
        case "placement": content = .placement(.init(kind: "log", x: 241.700_000_000_000_3, z: 0.1 + 0.2, yaw: -1.25, createdAt: moment, updatedAt: moment + 1.0 / 3, deletedAt: moment + 7))
        case "ground": content = .ground(.init(x: 255, z: 262, points: Data((0..<32).map { UInt8($0 * 7) }), updatedAt: moment))
        case "crop": content = .crop(.init(x: 255, z: 262, kind: "sweetpotato", plantedAt: moment + 2, updatedAt: moment, pulledAt: moment + 130_000))
        case "tally": content = .tally(.init(rack: id, kind: "wood", put: 37, took: 12, writtenOff: 5))
        case "fish": content = .tally(.init(rack: id, kind: kind, put: 6, took: 2, writtenOff: 1))
        case "rack", "trap", "sprung": content = .placement(.init(kind: kind, x: 241.5, z: 262.25, yaw: 0.5, createdAt: moment, updatedAt: moment))
        default: content = .member(.init(author: "_8c1f", name: "小美 \"M\" 🌱", isHost: true, isHere: true, seenAt: moment))
        }
        return SharedRecord(id: id, worldID: world, content: content)
    }
    static let kinds = ["placement", "ground", "crop", "tally", "member"]

    /// **Exactly as it was, to the last bit.** Which of two counts is decided by moments that can lie a thousandth of a second apart, and a log is part of a
    /// shelter because it is in the very same place.
    @Test(arguments: kinds) func itArrivesAsItWasSent(_ kind: String) throws {
        for n in 0..<200 {
            let record = Self.one(kind, at: Self.began + Double(n) * 1_234.567_89), parcel = try record.packed()
            #expect(parcel.id == record.id && parcel.kind == kind && parcel.format == record.format && record.format <= SharedRecord.format)
            let arrived = SharedRecord(parcel)
            #expect(arrived == record)
            #expect(try arrived?.packed() == parcel, "and is the same again when it is sent on")
        }
    }

    /// What does not say when it was taken down has not been.
    @Test func whatIsNotThereStaysAway() throws {
        guard case .placement(var log) = Self.one("placement").content, case .crop(var plant) = Self.one("crop").content else { return }
        (log.deletedAt, plant.pulledAt) = (nil, nil)
        for content in [SharedRecord.Content.placement(log), .crop(plant)] {
            let record = SharedRecord(id: Self.id, worldID: Self.world, content: content)
            #expect(SharedRecord(try record.packed()) == record)
        }
    }

    /// **Those words are in iCloud, and another phone reads them,** maybe one that has not had the next version of the game yet. If this fails, it is not the
    /// words here that are to be changed: raise `SharedRecord.format`.
    @Test func whatIsWrittenThereIsWhatItWasFromTheBeginning() throws {
        #expect(SharedRecord.format == 4)
        let words = try Dictionary(uniqueKeysWithValues: Self.kinds.map { ($0, String(decoding: try Self.one($0, at: Date(timeIntervalSinceReferenceDate: 820_000_000.5)).packed().body, as: UTF8.self)) })
        #expect(words["placement"] == #"{"createdAt":820000000.5,"deletedAt":820000007.5,"kind":"log","updatedAt":820000000.8333334,"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":241.7000000000003,"yaw":-1.25,"z":0.30000000000000004}"#)
        #expect(words["ground"] == #"{"points":"AAcOFRwjKjE4P0ZNVFtiaXB3foWMk5qhqK+2vcTL0tk=","updatedAt":820000000.5,"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":255,"z":262}"#)
        #expect(words["crop"] == #"{"kind":"sweetpotato","plantedAt":820000002.5,"pulledAt":820130000.5,"updatedAt":820000000.5,"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":255,"z":262}"#)
        #expect(words["tally"] == #"{"kind":"wood","put":37,"rack":"E7138DD5-D74E-523D-A6CB-525BE9D4382D","took":12,"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","writtenOff":5}"#)
        #expect(words["member"] == #"{"author":"_8c1f","hasLeft":false,"isHere":true,"isHost":true,"name":"小美 \"M\" 🌱","seenAt":820000000.5,"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D"}"#)
    }

    /// **Whoever has not had the next version of the game yet still hears of everything that they know.** A phone with the first one reads what is marked as 1, and nothing else.
    @Test func whatWasThereFromTheBeginningIsForEverybody() throws {
        #expect(try ["placement", "ground", "crop", "member"].allSatisfy { try Self.one($0).packed().format == 1 })
        #expect(try ["rack", "tally"].allSatisfy { try Self.one($0).packed().format == 2 })
        #expect(try ["trap", "sprung"].allSatisfy { try Self.one($0).packed().format == 3 })
        // The version before would show a rack with fish in it as one with an empty place, and take it for whole.
        #expect(try Self.one("fish").packed().format == 4)
        for kind in ["rack", "trap", "sprung", "fish"] { #expect(SharedRecord(try Self.one(kind).packed()) == Self.one(kind)) }
    }

    /// **What this version does not understand it leaves alone,** and what nobody can have written as well: a number that is far too big would end the game each time
    /// it is started, and for both of them.
    @Test(arguments: [
        ("raft", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D"}"#),
        ("placement", 5, ""),
        ("tally", 2, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","rack":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"wood","put":-1,"took":0,"writtenOff":0}"#),
        ("tally", 2, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","rack":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"wood","put":1,"took":9000000000000000000,"writtenOff":0}"#),
        ("tally", 2, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","rack":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"wood","put":1,"took":0,"writtenOff":-3}"#),
        ("tally", 2, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"wood","put":1,"took":0,"writtenOff":0}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"raft","x":1,"z":2,"yaw":0,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"bed","x":1,"z":2,"yaw":0,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"kind":"log","x":1,"z":2,"yaw":0,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1e300,"z":2,"yaw":0,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1,"z":-20000,"yaw":0,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1,"z":2,"yaw":1e40,"createdAt":5,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1,"z":2,"yaw":0,"createdAt":1e30,"updatedAt":5}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1,"z":2,"yaw":0,"createdAt":5,"updatedAt":-1e30}"#),
        ("placement", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","kind":"log","x":1,"z":2,"yaw":0,"createdAt":5,"updatedAt":5,"deletedAt":1e30}"#),
        ("ground", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":9223372036854775807,"z":2,"points":"AAcOFRwjKjE4P0ZNVFtiaXB3foWMk5qhqK+2vcTL0tk=","updatedAt":5}"#),
        ("ground", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":1,"z":2,"points":"AAcO","updatedAt":5}"#),
        ("ground", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":1,"z":2,"points":"AAcOFRwjKjE4P0ZNVFtiaXB3foWMk5qhqK+2vcTL0tk=","updatedAt":1e30}"#),
        ("crop", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":1,"z":-2,"kind":"sweetpotato","plantedAt":5,"updatedAt":5}"#),
        ("crop", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":1,"z":2,"kind":"sweetpotato","plantedAt":-1e30,"updatedAt":5}"#),
        ("crop", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","x":1,"z":2,"kind":"sweetpotato","plantedAt":5,"updatedAt":1e30}"#),
        ("member", 1, #"{"world":"157BC339-F56B-5B46-82D1-01BB3CBED99D","author":"a","name":"b","isHost":true,"isHere":true,"hasLeft":false,"seenAt":1e30}"#),
        ("member", 1, "not even JSON"), ("member", 1, "")
    ]) func whatItCannotMakeSenseOfItLeavesAlone(_ kind: String, _ format: Int, _ body: String) throws {
        let good = try Self.one("placement").packed().body
        #expect(SharedRecord(Parcel(id: Self.id, kind: kind, format: format, body: body.isEmpty && kind == "placement" ? good : Data(body.utf8))) == nil)
    }

    /// A name that somebody has typed goes on as many a screen as there are people. It is not a page of text.
    @Test func aNameIsNotAPageOfText() throws {
        let long = SharedRecord(id: Self.id, worldID: Self.world, content: .member(.init(author: "a", name: String(repeating: "ab ", count: 4_000), isHost: false, isHere: false, seenAt: Self.began)))
        guard case .member(let member) = SharedRecord(try long.packed())?.content else { Issue.record("it cannot be read"); return }
        #expect(member.name.count == SharedRecord.Member.longestName)
    }

    /// **Whatever is different about it, its print is another one.** What has to be sent is told by that alone.
    @Test func everyThingAboutItIsInItsPrint() throws {
        var all = try Self.kinds.map { try Self.one($0).packed().print }
        func add(_ content: SharedRecord.Content, id: UUID = Self.id, worldID: UUID = Self.world) throws { all.append(try SharedRecord(id: id, worldID: worldID, content: content).packed().print) }
        guard case .placement(let log) = Self.one("placement").content, case .ground(let earth) = Self.one("ground").content, case .crop(let plant) = Self.one("crop").content, case .member(let member) = Self.one("member").content else { return }
        try add(.placement(log), worldID: UUID())
        for change: (inout SharedRecord.Placement) -> Void in [{ $0.kind = "built" }, { $0.x += 1e-9 }, { $0.z += 1e-9 }, { $0.yaw = 0 }, { $0.createdAt += 0.001 }, { $0.updatedAt += 0.001 }, { $0.deletedAt = nil }] {
            var other = log
            change(&other)
            try add(.placement(other))
        }
        for change: (inout SharedRecord.Ground) -> Void in [{ $0.x += 1 }, { $0.z += 1 }, { $0.points[31] = 0 }, { $0.updatedAt += 0.001 }] {
            var other = earth
            change(&other)
            try add(.ground(other))
        }
        for change: (inout SharedRecord.Plant) -> Void in [{ $0.x += 1 }, { $0.z += 1 }, { $0.kind = "taro" }, { $0.plantedAt += 0.001 }, { $0.updatedAt += 0.001 }, { $0.pulledAt = nil }] {
            var other = plant
            change(&other)
            try add(.crop(other))
        }
        guard case .tally(let sums) = Self.one("tally").content else { return }
        for change: (inout SharedRecord.Tally) -> Void in [{ $0.rack = Self.world }, { $0.kind = "stone" }, { $0.put += 1 }, { $0.took += 1 }, { $0.writtenOff += 1 }] {
            var other = sums
            change(&other)
            try add(.tally(other))
        }
        for change: (inout SharedRecord.Member) -> Void in [{ $0.author = "_9" }, { $0.name = "M" }, { $0.isHost = false }, { $0.isHere = false }, { $0.hasLeft = true }, { $0.seenAt += 1 }] {
            var other = member
            change(&other)
            try add(.member(other))
        }
        #expect(Set(all).count == all.count)
        #expect(all.count == 34)
        // And it is the same one tomorrow, and after the game was closed.
        #expect(try Self.one("crop", at: Date(timeIntervalSinceReferenceDate: 820_000_000.5)).packed().print == "6c19f30b94fb5bcee5", "that is what Python's hashlib makes of it")
    }

    /// The id of somebody is the same on every phone, and another one for everybody else and on every other island.
    @Test func everybodyHasANameOfTheirOwnThere() {
        let mine = SharedRecord.Member.id("_8c1f", worldID: Self.world)
        #expect(mine == SharedRecord.Member.id("_8c1f", worldID: Self.world))
        #expect(Set([mine, SharedRecord.Member.id("_8c1e", worldID: Self.world), SharedRecord.Member.id("_8c1f", worldID: Self.id), Self.world]).count == 4)
    }
}
