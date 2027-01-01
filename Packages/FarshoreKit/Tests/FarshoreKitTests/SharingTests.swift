import Foundation
import os
import SwiftData
import Testing
@testable import FarshoreKit

/// How somebody gets to somebody else's island, who is on it, and how that ends. The islands here are real files. Only iCloud is not.
@MainActor
struct SharingTests {
    nonisolated private static let asset = "farshore02"
    /// Nothing happens by itself but what a test is about.
    private static let still = Sharing.Rhythm(together: 1_000, alone: 1_000, soon: 1_000, offline: 1_000, trouble: 1_000, knocking: 0.001)
    private static let brisk = Sharing.Rhythm(together: 0.02, alone: 0.02, soon: 0.01, offline: 0.02, trouble: 0.02, knocking: 0.001)

    /// What goes wrong, as long as it does.
    private final class Weather: Sendable {
        private let rule = OSAllocatedUnfairLock<(@Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble?)?>(initialState: nil)
        func turn(_ new: (@Sendable (PretendServer.Call, PretendServer.Moment) -> CloudTrouble?)?) { rule.withLock { $0 = new } }
        func trouble(_ call: PretendServer.Call, _ moment: PretendServer.Moment) -> CloudTrouble? { rule.withLock { $0 }?(call, moment) }
    }

    /// One phone with the game on it.
    @MainActor private final class Handset {
        let islands: Islands, defaults: UserDefaults, account: PretendAccount, weather = Weather(), rhythm: Sharing.Rhythm
        private(set) var sharing: Sharing, stored: StoredIsland!

        init(_ name: String, _ server: PretendServer, as account: String? = nil, asset: String = SharingTests.asset, _ rhythm: Sharing.Rhythm = SharingTests.still) throws {
            islands = Islands(in: try TemporaryStores.newStoreURL().deletingLastPathComponent())
            defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
            self.account = PretendAccount(server: server, name: "_" + (account ?? name), trouble: { [weather] in weather.trouble($0, $1) })
            self.rhythm = rhythm
            sharing = Sharing(islands, with: self.account, defaults: defaults, asset: asset, rhythm)
            sharing.name = name
            try go()
        }
        /// The game was closed, and is there again.
        func reopen(as other: String? = nil) throws {
            sharing.close()
            sharing = Sharing(islands, with: other.map { PretendAccount(server: account.server, name: $0) } ?? account, defaults: defaults, asset: SharingTests.asset, rhythm)
            try go()
        }
        func go(to island: KeptIsland? = nil) throws {
            if let island { sharing.close(); sharing.use(island) }
            stored = try StoredIsland(at: sharing.island.store, asset: SharingTests.asset)
            sharing.open(stored)
        }
        func build(_ x: Double) throws {
            _ = try WorldStore(context: ModelContext(stored.container)).place(kind: .campfire, x: x, z: 7, worldID: stored.worldID, now: Date())
            sharing.noticeChange()
        }
        func sees() async throws -> [String] { try await stored.shared().map(\.print).sorted() }
        func fires() throws -> [Double] { try WorldStore(context: ModelContext(stored.container)).livePlacements(worldID: stored.worldID).map(\.x).sorted() }
    }

    /// Two of them on the same island.
    private func both(_ rhythm: Sharing.Rhythm = brisk) async throws -> (host: Handset, guest: Handset) {
        let server = PretendServer(), host = try Handset("Mei", server, rhythm), guest = try Handset("Jade", server, rhythm)
        try host.build(5)
        try await bring(guest, to: host)
        return (host, guest)
    }
    @discardableResult private func bring(_ guest: Handset, to host: Handset) async throws -> KeptIsland {
        let link = try #require(await host.sharing.invite())
        await guest.sharing.look(at: link)
        let there = try #require(await guest.sharing.join())
        try guest.go(to: there)
        return there
    }

    /// Waits for something that comes by itself, and not for ever.
    private func soon(_ isSo: () async throws -> Bool) async rethrows -> Bool {
        for _ in 0..<2_000 {
            if try await isSo() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return try await isSo()
    }
    private func areAlike(_ one: Handset, _ two: Handset) async throws -> Bool {
        let (a, b) = (try await one.sees(), try await two.sees())
        return a == b
    }

    // MARK: - How somebody gets there

    /// **What is on that island is there for both of them then.** The one that they had stays on their phone as it is.
    @Test func whoeverIsInvitedComesToThatIsland() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server)
        for x in [5.0, 9] { try host.build(x) }
        try guest.build(70)
        let own = try await guest.sees(), link = try #require(await host.sharing.invite())
        #expect(host.sharing.share?.isOn == true && host.sharing.step == nil && host.sharing.problem == nil)
        await guest.sharing.look(at: link)
        #expect(guest.sharing.invitation?.host == "Mei" && guest.sharing.step == nil)
        let there = try #require(await guest.sharing.join())
        #expect(guest.sharing.island.isFirst, "nobody is taken anywhere yet")
        #expect(guest.sharing.invitation == nil)
        #expect(there.share?.host == "Mei" && there.share?.isOn == true)
        #expect(guest.sharing.islands.map(\.id) == ["", there.id])
        let untouched = try await guest.sees()
        #expect(untouched == own)
        try guest.go(to: there)
        #expect(try guest.fires() == [5, 9])
        #expect(try await areAlike(host, guest))
        #expect(host.sharing.islands.count == 1)
    }

    /// Somebody who opens the link finds everything there. So there is none before that, and if something goes wrong it is gone on with in the same place.
    @Test(arguments: [PretendServer.Call.me, .makeRoom, .news, .put, .open], [PretendServer.Moment.before, .after])
    func thereIsNoLinkToHalfAnIsland(_ call: PretendServer.Call, _ moment: PretendServer.Moment) async throws {
        let server = PretendServer(), host = try Handset("Mei", server)
        for x in 0..<4 { try host.build(Double(x)) }
        host.weather.turn { $0 == call && $1 == moment ? .offline : nil }
        #expect(await host.sharing.invite() == nil)
        #expect(host.sharing.problem == .trouble(.offline) && host.sharing.step == nil && host.sharing.share?.isOn != true)
        #expect(server.all { $0.values.allSatisfy { $0.link == nil || $0.kept.count == 5 } })
        host.weather.turn(nil)
        try host.reopen()
        let link = await host.sharing.invite()
        #expect(link != nil && host.sharing.problem == nil)
        #expect(server.all { $0.values.compactMap(\.link) } == [link?.absoluteString])
        #expect(server.all { $0.count } == 2, "that one, and the one without a name")
        #expect(await host.sharing.invite() == link, "and it is the same one each time")
    }

    /// Nor does anybody get to an island that is only there in part. Whoever says yes again goes on where it was broken off.
    @Test(arguments: [PretendServer.Call.me, .accept, .news], [PretendServer.Moment.before, .after])
    func nobodyGetsToHalfAnIsland(_ call: PretendServer.Call, _ moment: PretendServer.Moment) async throws {
        let server = PretendServer(page: 2), host = try Handset("Mei", server), guest = try Handset("Jade", server), asked = OSAllocatedUnfairLock(initialState: 0)
        for x in 0..<5 { try host.build(Double(x)) }
        let link = try #require(await host.sharing.invite())
        await guest.sharing.look(at: link)
        // The second time that it is asked, if it is asked more than once.
        guest.weather.turn { now, when in now == call && when == moment && asked.withLock { $0 += 1; return call != .news || $0 > 1 } ? .offline : nil }
        #expect(await guest.sharing.join() == nil)
        #expect(guest.sharing.problem == .trouble(.offline) && guest.sharing.step == nil)
        #expect(guest.sharing.islands.count == 1 && guest.sharing.invitation != nil, "it can be tried again")
        guest.weather.turn(nil)
        let there = try #require(await guest.sharing.join())
        #expect(guest.sharing.problem == nil)
        try guest.go(to: there)
        #expect(try guest.fires() == [0, 1, 2, 3, 4])
        #expect(try FileManager.default.contentsOfDirectory(atPath: there.folder.deletingLastPathComponent().path).count == 1, "nothing is left of the first time")
    }

    /// It is all here. That iCloud has not heard who they are can wait.
    @Test func whoeverHasEverythingIsThere() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server)
        try host.build(5)
        let link = try #require(await host.sharing.invite())
        await guest.sharing.look(at: link)
        guest.weather.turn { call, _ in call == .put ? .offline : nil }
        #expect(await guest.sharing.join() != nil)
        #expect(guest.sharing.problem == nil)
    }

    /// They have said yes, and iCloud needs a moment until it lets them in.
    @Test func theDoorIsNotAlwaysOpenAtOnce() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server), knocks = OSAllocatedUnfairLock(initialState: 0)
        try host.build(5)
        let link = try #require(await host.sharing.invite())
        await guest.sharing.look(at: link)
        guest.weather.turn { call, when in call == .news && when == .before && knocks.withLock { $0 += 1; return $0 < 4 } ? .gone : nil }
        #expect(await guest.sharing.join() != nil)
        #expect(knocks.withLock { $0 } == 4)
    }

    /// Somebody tries their own link, or taps the one that brought them here.
    @Test func aLinkCanLeadToWhereTheyAre() async throws {
        let (host, guest) = try await both(Self.still)
        for one in [host, guest] {
            await one.sharing.look(at: try #require(one.sharing.share?.link))
            #expect(one.sharing.problem == .alreadyThere && one.sharing.invitation == nil)
        }
    }

    /// It is their own there as well, and they are one person and not two.
    @Test func thePersonWhoInvitesCanHaveAnotherPhone() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), other = try Handset("Mei", server, as: "Mei")
        try host.build(5)
        let there = try await bring(other, to: host)
        #expect(there.share?.place.owner == nil && !there.isFirst)
        #expect(try other.fires() == [5])
        #expect(await soon { other.sharing.others.isEmpty && host.sharing.others.isEmpty })
        #expect(server.all { shelves in shelves.values.flatMap { $0.kept.values.filter { $0.kind == "member" } }.count } == 1)
    }

    /// Somebody taps the link a second time a week later.
    @Test func theSameLinkLeadsToTheSameIsland() async throws {
        let (host, guest) = try await both(Self.still), there = guest.sharing.island
        try guest.go(to: guest.islands.first)
        await guest.sharing.look(at: try #require(host.sharing.share?.link))
        #expect(guest.sharing.invitation != nil)
        // It is on this phone, so that takes no connection.
        guest.weather.turn { _, _ in .offline }
        #expect(await guest.sharing.join()?.id == there.id)
        #expect(guest.sharing.islands.count == 2)
    }

    /// Every link leads somewhere, and that need not be an island. Nor need it be there still.
    @Test func aLinkCanBeOfNoUse() async throws {
        let server = PretendServer(), guest = try Handset("Jade", server), newer = try Handset("Mei", server, asset: "farshore03")
        await guest.sharing.look(at: try #require(URL(string: "https://www.icloud.com/share/somebody-elses")))
        #expect(guest.sharing.problem == .noInvitation && guest.sharing.invitation == nil)
        guest.weather.turn { _, _ in .offline }
        await guest.sharing.look(at: try #require(URL(string: "https://www.icloud.com/share/somebody-elses")))
        #expect(guest.sharing.problem == .trouble(.offline), "nobody knows whether it is good")
        guest.weather.turn(nil)
        await guest.sharing.look(at: try #require(await newer.sharing.invite()))
        #expect(guest.sharing.problem == .newerGame && guest.sharing.invitation == nil)
        await guest.sharing.look(in: "that is no link")
        #expect(guest.sharing.problem == .noInvitation)
    }

    /// **What went wrong is said where they asked for it.** The button for an invitation and the one for a link are on the same page.
    @Test func whatWentWrongIsAboutWhatTheyAskedFor() async throws {
        let server = PretendServer(), phone = try Handset("Mei", server), nowhere = try #require(URL(string: "https://www.icloud.com/share/somebody-elses"))
        func invite() async {
            _ = await phone.sharing.invite()
            #expect(phone.sharing.problem != nil && phone.sharing.asked == .inviting)
        }
        phone.weather.turn { _, _ in .offline }
        await invite()
        await phone.sharing.look(at: nowhere)
        #expect(phone.sharing.problem != nil && phone.sharing.asked == .looking)
        await invite()
        await phone.sharing.look(in: "that is no link")
        #expect(phone.sharing.problem != nil && phone.sharing.asked == .looking)
        // They tap one, in some messenger.
        await invite()
        phone.sharing.receive(Invitation(place: .new(for: "farshore03"), link: nowhere, host: "Jade", ticket: ""))
        #expect(phone.sharing.problem != nil && phone.sharing.asked == .looking)
    }

    /// Whoever pastes it has maybe copied the whole message.
    @Test func theLinkCanBeInTheMiddleOfAMessage() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server), link = try #require(await host.sharing.invite())
        await guest.sharing.look(in: "Come over! \(link.absoluteString) – M.")
        #expect(guest.sharing.invitation?.host == "Mei")
    }

    /// Whatever went wrong before is not true for ever.
    @Test func aProblemIsForgottenWithTheNextThingThatIsDone() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server)
        await guest.sharing.look(at: try #require(URL(string: "https://www.icloud.com/share/no")))
        #expect(guest.sharing.problem != nil)
        await guest.sharing.look(at: try #require(await host.sharing.invite()))
        #expect(guest.sharing.problem == nil && guest.sharing.invitation != nil)
        guest.sharing.turnAway()
        #expect(guest.sharing.invitation == nil)
        #expect(await guest.sharing.join() == nil, "to where?")
    }

    /// There has to be a place on the phone for it.
    @Test func thePhoneCanBeFull() async throws {
        let server = PretendServer(), host = try Handset("Mei", server), guest = try Handset("Jade", server)
        try Data().write(to: guest.islands.home.appending(path: "Islands"))
        await guest.sharing.look(at: try #require(await host.sharing.invite()))
        #expect(await guest.sharing.join() == nil)
        #expect(guest.sharing.problem == .notKept)
    }

    /// Without iCloud nothing is offered, and neither is it before there is an island, or if there is no file for it.
    @Test func itIsOnlyOfferedWhereItCanBeDone() throws {
        let one = try Handset("Mei", PretendServer())
        #expect(one.sharing.isPossible)
        one.sharing.close()
        #expect(!one.sharing.isPossible)
        let without = Sharing(one.islands, with: nil, defaults: one.defaults, asset: Self.asset)
        without.open(one.stored)
        #expect(!without.isPossible)
    }

    /// The next time the game is opened they are where they were.
    @Test func itBeginsWhereTheyWereLast() async throws {
        let (_, guest) = try await both(Self.still), there = guest.sharing.island
        try guest.reopen()
        #expect(guest.sharing.island.id == there.id && guest.sharing.name == "Jade")
        try guest.go(to: guest.islands.first)
        try guest.reopen()
        #expect(guest.sharing.island.isFirst)
    }

    // MARK: - While they are there

    /// Nobody has to do anything for it.
    @Test func whatOneOfThemBuildsIsThereForTheOther() async throws {
        let (host, guest) = try await both()
        try host.build(44)
        #expect(try await soon { try guest.fires() == [5, 44] })
        try guest.build(45)
        #expect(try await soon { try host.fires() == [5, 44, 45] })
        try guest.reopen()
        try host.build(46)
        #expect(try await soon { try guest.fires() == [5, 44, 45, 46] })
    }

    /// Two ways to notice, and either of them is enough: what is built here goes there soon, and what is new there is asked for once in a while.
    @Test func itGoesThereSoonAndComesHereInTime() async throws {
        var quick = Self.still, regular = Self.still
        (quick.soon, regular.together) = (0.01, 0.02)
        let server = PretendServer(), host = try Handset("Mei", server, quick), guest = try Handset("Jade", server, regular)
        try host.build(5)
        host.sharing.isHere = true
        try await bring(guest, to: host)
        #expect(await soon { guest.sharing.others.first?.isHere == true })
        try host.build(44)
        #expect(try await soon { try guest.fires() == [5, 44] })
    }

    /// What somebody has only put into their sack is no reason to ask iCloud.
    @Test func nobodyIsAskedAboutTheirSack() async throws {
        var quick = Self.still
        quick.soon = 0.01
        let host = try Handset("Mei", PretendServer(), quick), asked = OSAllocatedUnfairLock(initialState: 0)
        _ = try #require(await host.sharing.invite())
        host.weather.turn { call, when in if call == .news, when == .before { asked.withLock { $0 += 1 } }; return nil }
        // The first one comes with the link.
        #expect(await soon { asked.withLock { $0 } == 1 })
        for _ in 0..<5 {
            try WorldStore(context: ModelContext(host.stored.container)).gather(Stock(wood: 1), worldID: host.stored.worldID, now: Date())
            host.sharing.noticeChange()
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(asked.withLock { $0 } == 1)
        try host.build(4)
        #expect(await soon { asked.withLock { $0 } == 2 })
    }

    /// Each of them sees who else is on it, by the name that they have given themselves, and whether they are there now.
    @Test func everybodySeesWhoElseIsThere() async throws {
        let (host, guest) = try await both()
        #expect(await soon { host.sharing.others.map(\.name) == ["Jade"] && guest.sharing.others.map(\.name) == ["Mei"] })
        #expect(guest.sharing.others[0].isHost && !host.sharing.others[0].isHost && !host.sharing.others[0].isHere)
        guest.sharing.isHere = true
        #expect(await soon { host.sharing.others.first?.isHere == true })
        guest.sharing.isHere = false
        #expect(await soon { host.sharing.others.first?.isHere == false })
        guest.sharing.name = "  Jade the 2nd "
        #expect(await soon { host.sharing.others.first?.name == "Jade the 2nd" })
    }

    /// Who is known to be on it is known at once the next time, also without a connection.
    @Test func whoIsThereIsRemembered() async throws {
        let (_, guest) = try await both()
        #expect(await soon { !guest.sharing.others.isEmpty })
        guest.weather.turn { _, _ in .offline }
        try guest.reopen()
        #expect(await soon { guest.sharing.others.map(\.name) == ["Mei"] && guest.sharing.trouble == .offline })
    }

    /// The game is put away: the other one is told, and then it is quiet until they are back.
    @Test func nothingGoesOnBehindTheirBack() async throws {
        let (host, guest) = try await both(), asked = OSAllocatedUnfairLock(initialState: 0)
        guest.sharing.isHere = true
        #expect(await soon { host.sharing.others.first?.isHere == true })
        try guest.build(8)
        await guest.sharing.goAway()
        #expect(try await soon { try host.fires() == [5, 8] && host.sharing.others.first?.isHere == false })
        guest.weather.turn { _, _ in asked.withLock { $0 += 1 }; return nil }
        try await Task.sleep(for: .milliseconds(150))
        #expect(asked.withLock { $0 } == 0)
        guest.sharing.comeBack()
        #expect(await soon { host.sharing.others.first?.isHere == true })
    }

    /// On the title nobody hears of the last island any more.
    @Test func whatIsClosedIsClosed() async throws {
        let (host, guest) = try await both(), asked = OSAllocatedUnfairLock(initialState: 0)
        guest.sharing.close()
        // One round may still have been on its way.
        try await Task.sleep(for: .milliseconds(60))
        guest.weather.turn { _, _ in asked.withLock { $0 += 1 }; return nil }
        try host.build(44)
        try await Task.sleep(for: .milliseconds(150))
        #expect(asked.withLock { $0 } == 0)
        #expect(guest.sharing.others.isEmpty)
    }

    /// Without a connection the game goes on, and what was built in the meantime is there as soon as there is one.
    @Test(arguments: [CloudTrouble.offline, .busy(0.01), .full, .noAccount, .other("?")]) func whatGoesWrongIsTriedAgain(_ trouble: CloudTrouble) async throws {
        let (host, guest) = try await both()
        guest.weather.turn { _, _ in trouble }
        #expect(await soon { guest.sharing.trouble == trouble })
        try guest.build(8)
        try host.build(9)
        #expect(guest.sharing.share?.isOn == true)
        guest.weather.turn(nil)
        #expect(try await soon { try host.fires() == [5, 8, 9] && guest.fires() == [5, 8, 9] && guest.sharing.trouble == nil })
    }

    /// Somebody else is signed in on this phone now. Nothing of theirs goes there, and nothing comes from there.
    @Test func anotherAccountIsSomebodyElse() async throws {
        let (host, guest) = try await both()
        try guest.reopen(as: "_Sam")
        #expect(await soon { guest.sharing.trouble == .otherAccount })
        try guest.build(8)
        try host.build(9)
        try await Task.sleep(for: .milliseconds(100))
        #expect(try guest.fires() == [5, 8] && host.fires() == [5, 9])
        try guest.reopen()
        #expect(try await soon { try host.fires() == [5, 8, 9] && guest.fires() == [5, 8, 9] })
    }

    /// The other one has the next version of the game, with things that this one has never heard of.
    @Test func theOtherOneCanHaveANewerGame() async throws {
        let (_, guest) = try await both(), place = try #require(guest.sharing.share?.place), raft = Parcel(id: UUID(), kind: "raft", format: SharedRecord.format + 1, body: Data())
        #expect(!guest.sharing.isBehind)
        _ = try await PretendAccount(server: guest.account.server, name: "_Mei").cloud(at: Place(zone: place.zone)).put([CloudChange(parcel: raft, version: nil)])
        #expect(await soon { guest.sharing.isBehind })
    }

    @Test(arguments: [(Double, Bool, Bool)]([(0, true, true), (170, true, true), (200, true, false), (0, false, false), (-30, true, true)]))
    func somebodyIsThereAsLongAsTheySaySo(_ ago: Double, _ isHere: Bool, _ isThere: Bool) {
        let now = Date(), member = SharedRecord.Member(author: "a", name: "Mei", isHost: true, isHere: isHere, seenAt: now - ago)
        #expect(Sharing.isThere(member, at: now) == isThere)
    }

    /// Two who are there at the same time hear of each other sooner. Whoever is asked not to come so often does not.
    @Test func howLongItIsUntilTheNextTime() {
        let rhythm = Sharing.Rhythm()
        #expect(rhythm.next(after: nil, isAnybodyThere: true) == 15 && rhythm.next(after: nil, isAnybodyThere: false) == 45)
        #expect(rhythm.next(after: .busy(90), isAnybodyThere: true) == 90 && rhythm.next(after: .busy(2), isAnybodyThere: true) == 15)
        #expect(rhythm.next(after: .offline, isAnybodyThere: true) == 20 && rhythm.next(after: .full, isAnybodyThere: true) == 60)
        #expect(rhythm.soon == 4)
    }

    // MARK: - How it ends

    /// Whoever leaves keeps the island as it is then, and the others see that they have. What they built last has got there.
    @Test func whoeverLeavesKeepsWhatIsThere() async throws {
        let (host, guest) = try await both()
        #expect(await soon { host.sharing.others.count == 1 })
        try guest.build(8)
        await guest.sharing.end()
        #expect(guest.sharing.share?.isOn == false && guest.sharing.problem == nil && guest.sharing.step == nil)
        #expect(guest.sharing.others.isEmpty)
        #expect(try await soon { try host.fires() == [5, 8] && host.sharing.others.isEmpty })
        try host.build(9)
        try guest.build(10)
        try await Task.sleep(for: .milliseconds(120))
        #expect(try guest.fires() == [5, 8, 10] && host.fires() == [5, 8, 9])
        try guest.reopen()
        #expect(guest.sharing.islands.count == 2 && guest.sharing.share?.isOn == false && guest.sharing.share?.host == "Mei")
        #expect(host.sharing.share?.isOn == true, "that is only over for one of them")
    }

    /// Whoever keeps the island lets nobody else in any more. Everybody has it as it was then, and the link leads nowhere.
    @Test func whoeverStopsTakesNothingAwayFromAnybody() async throws {
        let (host, guest) = try await both(), link = try #require(host.sharing.share?.link)
        try host.build(8)
        #expect(try await soon { try guest.fires() == [5, 8] })
        await host.sharing.end()
        #expect(host.sharing.share?.isOn == false && host.sharing.problem == nil)
        #expect(await soon { guest.sharing.share?.isOn == false })
        #expect(guest.sharing.trouble == nil && guest.sharing.others.isEmpty)
        #expect(try guest.fires() == [5, 8] && host.fires() == [5, 8])
        await guest.sharing.look(at: link)
        #expect(guest.sharing.problem == .noInvitation)
    }

    /// It is not over before iCloud says so.
    @Test func itGoesOnIfItCannotBeEnded() async throws {
        let (host, guest) = try await both()
        guest.weather.turn { call, _ in call == .close ? .offline : nil }
        await guest.sharing.end()
        #expect(guest.sharing.problem == .trouble(.offline) && guest.sharing.share?.isOn == true && guest.sharing.step == nil)
        try host.build(9)
        #expect(try await soon { try guest.fires() == [5, 9] })
        #expect(await soon { host.sharing.others.map(\.name) == ["Jade"] }, "they have not left")
        // It was, and they have not heard of it.
        guest.weather.turn { call, when in call == .close && when == .after ? .offline : nil }
        await guest.sharing.end()
        guest.weather.turn(nil)
        await guest.sharing.end()
        #expect(guest.sharing.share?.isOn == false && guest.sharing.problem == nil)
    }

    /// **iCloud can say for a while that there is nothing, and it is not true.** If that were the end of it somebody would be alone from then on, and nobody would know why.
    @Test func itIsOnlyOverWhenTheLinkIsNoGoodEither() async throws {
        let (host, guest) = try await both(), asked = OSAllocatedUnfairLock(initialState: 0)
        guest.weather.turn { call, when in call == .news && when == .before ? asked.withLock { $0 += 1; return .gone } : nil }
        #expect(await soon { asked.withLock { $0 } > 3 })
        #expect(guest.sharing.share?.isOn == true && guest.sharing.trouble != nil)
        guest.weather.turn(nil)
        try host.build(9)
        #expect(try await soon { try guest.fires() == [5, 9] && guest.sharing.trouble == nil })
        // Nobody can be asked about the link: then it is not over either.
        guest.weather.turn { call, _ in call == .news ? .gone : call == .look ? .offline : nil }
        try await Task.sleep(for: .milliseconds(100))
        #expect(guest.sharing.share?.isOn == true)
    }

    /// Whoever keeps it has cleared it out of their iCloud. They still have it here, and can share it again.
    @Test func itCanBeSharedAgain() async throws {
        let (host, guest) = try await both(), first = try #require(host.sharing.share?.link)
        host.account.server.all { shelves in for key in shelves.keys { shelves[key]!.isGone = true } }
        #expect(await soon { host.sharing.share?.isOn == false && guest.sharing.share?.isOn == false })
        try host.build(9)
        let link = try #require(await host.sharing.invite())
        #expect(link != first)
        await guest.sharing.look(at: link)
        try guest.go(to: try #require(await guest.sharing.join()))
        #expect(try guest.fires() == [5, 9])
    }

    /// Somebody comes back. If they have built nothing since they left they go on where they were. **Otherwise that stays theirs, and they get the island as it is now
    /// beside it:** whoever took down a shelter in their own copy would have taken it from the other one as well.
    @Test(arguments: [false, true], [false, true]) func somebodyCanComeBack(hasBuilt: Bool, isElsewhere: Bool) async throws {
        let (host, guest) = try await both(), before = guest.sharing.island
        await guest.sharing.end()
        if hasBuilt { try guest.build(99) }
        if isElsewhere { try guest.go(to: guest.islands.first) }
        try host.build(12)
        let after = try await bring(guest, to: host)
        #expect((after.id == before.id) == !hasBuilt)
        #expect(guest.sharing.islands.count == (hasBuilt ? 3 : 2))
        #expect(try await soon { try guest.fires() == [5, 12] })
        try host.build(13)
        #expect(try await soon { try guest.fires() == [5, 12, 13] })
        #expect(await soon { host.sharing.others.map(\.name) == ["Jade"] })
        #expect(try host.fires() == [5, 12, 13])
        if hasBuilt {
            try guest.go(to: guest.islands.named(before.id))
            #expect(try guest.fires() == [5, 99] && guest.sharing.share?.isOn == false)
        }
    }
}
