import Foundation
import Testing
@testable import FarshoreKit

/// The islands on this phone, and where they lie.
struct KeptIslandsTests {
    private static let day = Date(timeIntervalSinceReferenceDate: 820_000_000.5)
    /// The same name is the same island and the same time.
    private static func place(_ name: String, of host: String? = "Jade") -> Place { Place(zone: "farshore02-" + name.padding(toLength: 36, withPad: "0", startingAt: 0) + "-" + UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)).uuidString, owner: host.map { "_" + $0 }) }
    private static func share(_ zone: String, of host: String? = "Jade", since: Double? = 0) -> Share {
        Share(place: place(zone, of: host), host: host, link: URL(string: "https://example.org/" + zone), since: since.map { day + $0 })
    }
    private func islands() throws -> Islands { Islands(in: try TemporaryStores.newStoreURL().deletingLastPathComponent()) }

    /// Everybody who has the game already has an island, and it lies where it always has.
    @Test func theOneThatWasHereFirstStaysWhereItIs() throws {
        let islands = try islands(), all = islands.all()
        #expect(all.map(\.store) == [islands.home.appending(path: "Farshore.store")])
        #expect(all.first?.isFirst == true && all.first?.share == nil)
        #expect(Islands.onThisPhone.first.store == URL.applicationSupportDirectory.appending(path: "Farshore.store"))
    }

    /// Nothing of one of them lies where something of another one does.
    @Test func everyOtherOneHasAFolderOfItsOwn() throws {
        let islands = try islands()
        var (one, two) = (try islands.new(), try islands.new())
        try one.keep(Self.share("a"))
        try two.keep(Self.share("b", since: 1))
        let files = [islands.first, one, two].flatMap { [$0.store, $0.notes] }
        #expect(Set(files).count == 6)
        #expect(!one.isFirst && FileManager.default.fileExists(atPath: one.folder.path))
        // Whatever else lies there is none.
        try Data().write(to: one.folder.deletingLastPathComponent().appending(path: ".DS_Store"))
        #expect(islands.all() == [islands.first, one, two])
    }

    /// Their own first, and then as they came to them. What was known of how one is shared is known the next time.
    @Test func theyAreThereTheNextTime() throws {
        let islands = try islands()
        var own = islands.first, late = try islands.new(), early = try islands.new(), ended = Self.share("c", since: 5)
        try own.keep(Self.share("mine", of: nil, since: 90))
        (ended.link, ended.endedAt) = (nil, Self.day + 70)
        try late.keep(ended)
        try early.keep(Self.share("b", since: 2))
        let again = Islands(in: islands.home)
        #expect(again.all().map(\.share) == [Self.share("mine", of: nil, since: 90), Self.share("b", since: 2), ended])
        #expect(again.named(late.id) == late && again.named(early.id).share?.isOn == true && again.named(late.id).share?.isOn == false)
    }

    /// Somebody was on the way to it, and it has not all come yet. It is there as soon as it has.
    @Test func whereNobodyCanGoYetIsNotAmongThem() throws {
        let islands = try islands()
        var one = try islands.new()
        try one.keep(Self.share("a", since: nil))
        #expect(islands.all() == [islands.first])
        for place in [Self.place("a"), Self.place("a").next] { #expect(islands.begun(at: place) == one, "and is gone on with, instead of beginning again") }
        for place in [Self.place("a", of: "Mei"), Self.place("b")] { #expect(islands.begun(at: place) == nil) }
        try one.keep(Self.share("a", since: 3))
        #expect(islands.all() == [islands.first, one] && islands.begun(at: one.share!.place) == nil)
    }

    /// It is shared once more. **What was remembered of iCloud is from another place or another time,** or maybe from somebody else, and is of no use for that.
    ///
    /// If this phone has not heard that it was over there is still the old link, which leads nowhere by now.
    @Test(arguments: [false, true], [false, true]) func itBeginsAnew(isSamePlace: Bool, hasHeard: Bool) throws {
        let islands = try islands(), old = Self.place("a"), new = isSamePlace ? old : old.next
        var one = try islands.new()
        try one.begin(at: old)
        #expect(one.share == Share(place: old) && islands.all() == [islands.first])
        var share = Self.share("a", since: 3)
        if hasHeard { (share.link, share.endedAt) = (nil, Self.day + 70) }
        try one.keep(share)
        #expect(one.share?.isOn == !hasHeard)
        try Data("?".utf8).write(to: one.notes)
        try Data("!".utf8).write(to: one.store)
        try one.begin(at: new)
        #expect(one.share == Share(place: new, host: "Jade", since: Self.day + 3) && one.share?.isOn == false)
        #expect(!FileManager.default.fileExists(atPath: one.notes.path))
        #expect(try Data(contentsOf: one.store) == Data("!".utf8), "what is on it stays")
        #expect(islands.all() == [islands.first, one])
    }

    /// What somebody has built is in the other file. So the island is there, even if nobody knows any more whose it was.
    @Test func oneIsNotLostWithWhatIsKnownOfIt() throws {
        let islands = try islands()
        var one = try islands.new()
        try one.keep(Self.share("a"))
        for file in try FileManager.default.contentsOfDirectory(at: one.folder, includingPropertiesForKeys: nil) { try Data("?".utf8).write(to: file) }
        #expect(islands.all().map(\.id) == ["", one.id])
        #expect(islands.named(one.id).share == nil)
    }

    /// The game has to be able to begin somewhere.
    @Test(arguments: [nil, "", "gone", "../Islands"]) func whereverThatIsItIsTheirOwnThen(_ name: String?) throws {
        let islands = try islands()
        _ = try islands.new()
        #expect(islands.named(name) == islands.first)
    }

    /// Two that were shared are never at the same place, not even on the same phone.
    @Test func everyPlaceIsAnotherOne() {
        let one = Place.new(for: "farshore02"), two = Place.new(for: "farshore02")
        #expect(one != two && one.owner == nil && !one.isSameIsland(as: two))
        // Nor is the same one a second time. Whoever was there knows it again all the same, if it is from the same person.
        let next = one.next, theirs = Place(zone: one.zone, owner: "_Jade")
        #expect(next != one && next.isSameIsland(as: one) && next.next.isSameIsland(as: one) && !theirs.isSameIsland(as: one) && theirs.next.owner == "_Jade")
        #expect([one, next, next.next].allSatisfy { $0.asset == "farshore02" } && Place(zone: "somewhere").asset != "farshore02")
        #expect(one.zone.allSatisfy { $0.isASCII && $0 != "_" } && one.zone.count < 100, "iCloud takes no others")
    }
}
