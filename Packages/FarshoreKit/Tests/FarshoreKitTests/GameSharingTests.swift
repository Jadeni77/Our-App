import Foundation
import SceneKit
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import FarshoreKit

/// The game and an island that is somebody else's: how they get there and back again, and what goes on between the two while they play.
@MainActor
@Suite(.fewAtATime)
struct GameSharingTests {
    private static let asset = IslandDefinition.farshore02.assetName

    /// Somebody with an island of their own who has invited others to it. There is no game on that phone, only the island.
    @MainActor private final class Host {
        let server = PretendServer(), sharing: Sharing, stored: StoredIsland, link: URL
        init(fires: [Double]) async throws {
            let islands = Islands(in: try TemporaryStores.newStoreURL().deletingLastPathComponent())
            sharing = Sharing(islands, with: PretendAccount(server: server, name: "_Mei"), defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), asset: asset,
                              Sharing.Rhythm(together: 0.05, alone: 0.05, soon: 0.02))
            sharing.name = "Mei"
            stored = try StoredIsland(at: islands.first.store, asset: asset)
            sharing.open(stored)
            for x in fires { _ = try WorldStore(context: ModelContext(stored.container)).place(kind: .campfire, x: x, z: 262, worldID: stored.worldID, now: Date(timeIntervalSinceNow: x - 1_000)) }
            link = try #require(await sharing.invite())
        }
        func fires() throws -> [Double] { try WorldStore(context: ModelContext(stored.container)).livePlacements(worldID: stored.worldID, of: [.campfire]).map(\.x).sorted() }
    }

    /// The other phone, with all of the game on it.
    @MainActor private final class Guest {
        let islands: Islands, game: Game
        private let renderer = SCNRenderer(device: nil, options: nil)
        private var time = 100.0
        private let defaults: UserDefaults
        init(_ server: PretendServer, pace: Double = 0.005) throws {
            islands = Islands(in: try TemporaryStores.newStoreURL().deletingLastPathComponent())
            defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
            var settings = Settings()
            settings.who = .woman
            settings.save(to: defaults)
            game = Game(islands: islands, account: PretendAccount(server: server, name: "_Jade"), defaults: defaults, pace: pace)
            game.sharing.name = "Jade"
        }
        /// The same phone another day.
        init(again other: Guest, _ account: PretendAccount?) {
            (islands, defaults) = (other.islands, other.defaults)
            game = Game(islands: islands, account: account, defaults: defaults, pace: 0.005)
        }
        /// So many seconds of the island, and everything it had to say about them.
        func go(_ seconds: Double, _ engine: IslandEngine? = nil) async {
            for _ in 0..<max(Int((seconds * 30).rounded()), 1) {
                time += 1.0 / 30
                (engine ?? game.engine)?.draw(renderer, at: time)
            }
            await landed()
        }
        func landed() async { await withCheckedContinuation { (landed: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { landed.resume() } } }
        func open() async {
            await game.load()
            await go(0.5)
        }
        func play() async {
            game.begin()
            await go(Cinema.arrival + 0.2)
        }
        var fires: [Double] { game.engine?.fires.map(\.x).sorted() ?? [] }
    }

    /// **There and back again.** Each of the islands is as it was left, and there is never more than one of them in the phone's memory: two are more than it has.
    @Test func theyGoToAnotherIslandAndBack() async throws {
        let host = try await Host(fires: [230, 236]), guest = try Guest(host.server), game = guest.game
        await guest.open()
        #expect(game.phase == .title && game.sharing.isPossible)
        weak var own = game.engine
        let camp = guest.fires
        #expect(camp.count == 1)
        game.turn(to: .sharing)
        await game.sharing.look(at: host.link)
        let way = Task { await game.join() }
        #expect(await eventually { game.phase == .loading })
        #expect(own == nil, "the other one is still there while this one is being built")
        await way.value
        #expect(game.phase == .loading && game.pages.isEmpty && !game.isDark)
        await guest.go(0.5)
        #expect(game.phase == .title && game.sharing.share?.host == "Mei")
        #expect(guest.fires == [230, 236])
        #expect(await eventually { game.sharing.others.map(\.name) == ["Mei"] })
        weak var other = game.engine
        await game.go(to: guest.islands.first)
        #expect(other == nil)
        await guest.go(0.5)
        #expect(game.phase == .title && guest.fires == camp && game.sharing.island.isFirst && game.sharing.others.isEmpty)
    }

    /// The last pictures of an island are still on their way when the next one is being built, and something that was on its way to it has just got there.
    @Test func whatTheLastIslandHasToSayIsOver() async throws {
        let host = try await Host(fires: [230]), guest = try Guest(host.server), game = guest.game
        await guest.open()
        let own = try #require(game.engine)
        await game.sharing.look(at: host.link)
        let there = try #require(await game.sharing.join())
        await game.go(to: there)
        #expect(game.phase == .loading)
        let fire = SharedRecord.Placement(kind: "campfire", x: 232, z: 262, yaw: 0, createdAt: Date(), updatedAt: Date())
        try own.hear([SharedRecord(id: UUID(), worldID: FarshoreWorld.derivedID(islandAsset: Self.asset), content: .placement(fire))])
        await guest.go(0.5, own)
        #expect(game.phase == .loading, "there is nothing to be seen of this one yet")
    }

    /// They were on somebody else's island last, and it is not to be had any more: its file does not open, or the game has nothing to do with iCloud now. **Their own is still there, and they get to it.**
    @Test(arguments: [true, false]) func theyGetBackFromThereWhateverIsTheMatter(isBroken: Bool) async throws {
        let host = try await Host(fires: [230]), first = try Guest(host.server)
        await first.open()
        let camp = first.fires
        await first.game.sharing.look(at: host.link)
        await first.game.join()
        let there = first.game.sharing.island
        first.game.sharing.close()
        if isBroken {
            for end in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(at: URL(fileURLWithPath: there.store.path + end)) }
            try FileManager.default.createDirectory(at: there.store, withIntermediateDirectories: false)
        }
        let guest = Guest(again: first, isBroken ? PretendAccount(server: host.server, name: "_Jade") : nil), game = guest.game
        await guest.open()
        #expect(game.phase == .title && !game.sharing.island.isFirst && !game.sharing.isPossible && game.sharing.isOffered)
        #expect(game.sharing.islands.map(\.id) == ["", there.id])
        await game.go(to: guest.islands.first)
        await guest.go(0.5)
        #expect(game.phase == .title && game.sharing.island.isFirst && guest.fires == camp)
    }

    /// They are on the island, and in the messenger they tap the link that has brought them there. **That is where they are,** and they go on with what they were doing.
    @Test func theLinkToWhereTheyAreDisturbsNobody() async throws {
        let host = try await Host(fires: [230]), guest = try Guest(host.server), game = guest.game
        await guest.open()
        await game.sharing.look(at: host.link)
        await game.join()
        let invitation = try await PretendAccount(server: host.server, name: "_Jade").invitation(at: host.link)
        // It is not even there yet.
        game.invited(invitation)
        await guest.go(0.5)
        #expect(game.phase == .title && game.pages.isEmpty && game.sharing.problem == nil)
        await guest.play()
        game.invited(invitation)
        try await Task.sleep(for: .milliseconds(100))
        await guest.go(0.5)
        #expect(game.phase == .playing && game.pages.isEmpty && game.sharing.problem == nil)
        // On the title nobody is disturbed by being told.
        await game.leave()
        #expect(game.phase == .title && game.pages.isEmpty)
        game.invited(invitation)
        #expect(game.pages == [.sharing] && game.sharing.problem == .alreadyThere)
    }

    /// Somebody plays on the island of somebody else, and the other one knows that. There are two fires, and they put one of them out.
    private func playing(pace: Double = 0.005) async throws -> (host: Host, guest: Guest) {
        let host = try await Host(fires: [240, 254]), guest = try Guest(host.server, pace: pace), game = guest.game
        await guest.open()
        await game.sharing.look(at: host.link)
        await game.join()
        await guest.go(0.5)
        await guest.play()
        #expect(game.phase == .playing)
        #expect(await eventually { host.sharing.others.first?.isHere == true })
        let engine = try #require(game.engine), fire = try #require(engine.fires.last)
        engine.player.place(x: fire.x, z: fire.z - 1.6, facing: 0, on: engine.heap.terrain)
        await guest.go(0.2)
        engine.ask(.putOut(fire.id))
        await guest.go(0.2)
        return (host, guest)
    }

    /// What somebody does is there for the other one a moment later, and the other way round. Nobody has to stop playing for it.
    @Test func whatIsBuiltWhilePlayingIsThereForBoth() async throws {
        let (host, guest) = try await playing(), game = guest.game
        #expect(await eventually { (try? host.fires()) == [240] })
        _ = try WorldStore(context: ModelContext(host.stored.container)).place(kind: .campfire, x: 226, z: 262, worldID: host.stored.worldID, now: Date())
        host.sharing.noticeChange()
        // As soon as they have their hands free.
        for _ in 0..<200 where guest.fires.count < 2 {
            await guest.go(0.1)
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(guest.fires == [226, 240])
        await game.leave()
        #expect(await eventually { host.sharing.others.first?.isHere == false })
    }

    /// **What the other one has left in a rack is from them,** all the way from their phone to the line on this one.
    @Test func whatTheyHaveLeftIsFromThem() async throws {
        let (host, guest) = try await playing(pace: 0.2), engine = try #require(guest.game.engine), player = engine.player
        // Beside the one fire that still burns there, and in front of whoever plays here.
        let place = Rack.Place(x: 240, z: 258.6, yaw: .pi), world = host.stored.worldID, store = WorldStore(context: ModelContext(host.stored.container))
        player.place(x: place.x, z: place.z - 1.4, facing: 0, on: engine.heap.terrain)
        try store.put(Stock(wood: 3, meat: 1), into: try store.build(rackAt: place, worldID: world, now: Date()), by: UUID(), worldID: world, now: Date())
        host.sharing.noticeChange()
        for _ in 0..<200 where guest.game.gift == nil {
            await guest.go(0.1)
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(guest.game.gift == Game.Gift(Stock(wood: 3, meat: 1), others: host.sharing.others.map { _ in .init(author: "", name: "Mei", isHost: true, isHere: true, seenAt: Date()) }))
        #expect(guest.game.gift?.from == "Mei")
        await guest.game.leave()
    }

    /// It goes there soon after that, and does not wait until it is time to ask again what is new: that is every nine seconds here, as the other one is not playing.
    @Test func whatIsBuiltGoesThereSoon() async throws {
        let (host, guest) = try await playing(pace: 0.2)
        #expect(await eventually { (try? host.fires()) == [240] })
        #expect(guest.game.phase == .playing)
    }

    /// The link is opened in some messenger, whatever the game is doing just then. It is answered on the title.
    @Test func anInvitationIsWaitingForThemOnTheTitle() async throws {
        let host = try await Host(fires: [230]), guest = try Guest(host.server), game = guest.game
        let invitation = try await PretendAccount(server: host.server, name: "_Jade").invitation(at: host.link)
        // The game was not even there.
        game.invited(invitation)
        await guest.open()
        #expect(game.phase == .title && game.pages == [.sharing] && game.sharing.invitation != nil)
        // They would rather go on with their own, and are not asked again.
        await guest.play()
        try await Task.sleep(for: .milliseconds(50))
        #expect(game.phase == .playing && game.sharing.invitation == nil)
        game.invited(invitation)
        #expect(await eventually { game.phase == .title && !game.isDark })
        #expect(game.pages == [.sharing] && game.sharing.invitation != nil)
        game.putSheetAway()
        #expect(game.sharing.invitation == nil)
        await guest.go(0.2)
        // On the way there it waits until they are.
        game.begin()
        game.invited(invitation)
        #expect(game.phase == .arriving)
        await guest.go(Cinema.arrival + 0.2)
        #expect(await eventually { game.phase == .title && game.pages == [.sharing] })
        // What is wrong with a link is said there as well, and once.
        game.putSheetAway()
        game.invited(Invitation(place: .new(for: "farshore99"), link: host.link, host: "Mei", ticket: ""))
        #expect(game.pages == [.sharing] && game.sharing.problem == .newerGame)
        game.putSheetAway()
        #expect(game.sharing.problem == nil)
    }

    /// Whoever sends it sees whose island it is. What goes out is the link and nothing else, whatever it goes out with.
    @Test func onlyTheLinkGoesOut() throws {
        let link = try #require(URL(string: "https://www.icloud.com/share/abc")), letter = Letter(link, to: KeptIsland.title(of: "Mei")), page = UIActivityViewController(activityItems: [letter], applicationActivities: nil)
        #expect(letter.activityViewControllerPlaceholderItem(page) as? URL == link)
        for app in [nil, UIActivity.ActivityType.message, .copyToPasteboard] { #expect(letter.activityViewController(page, itemForActivityType: app) as? URL == link) }
        let paper = try #require(letter.activityViewControllerLinkMetadata(page))
        #expect(paper.title == "Mei's island" && paper.originalURL == link)
    }

    /// The app is put away and comes back: the others are told that, and hear what was built last.
    @Test func theGameIsPutAwayAndComesBack() async throws {
        let host = try await Host(fires: [230]), guest = try Guest(host.server), game = guest.game, center = NotificationCenter()
        game.heed(center)
        await guest.open()
        await game.sharing.look(at: host.link)
        await game.join()
        await guest.go(0.5)
        await guest.play()
        #expect(await eventually { host.sharing.others.first?.isHere == true })
        var works = 0
        game.finish = { work in works += 1; Task { await work() } }
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(works == 1, "the phone has to be asked for the time that this takes")
        #expect(await eventually { host.sharing.others.first?.isHere == false })
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        #expect(await eventually { host.sharing.others.first?.isHere == true })
    }

    /// **Whoever rubs out their name on the page and writes no other one has it again,** and that is what the others read. This is the line itself, with somebody at its keys.
    @Test func theirNameComesBack() async throws {
        let guest = try Guest(PretendServer()), sharing = guest.game.sharing, window = UIWindow(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
        sharing.open(try StoredIsland(at: guest.islands.first.store, asset: Self.asset))
        window.rootViewController = UIHostingController(rootView: SharingList(game: guest.game))
        window.isHidden = false
        window.layoutIfNeeded()
        func line(in view: UIView) -> UITextField? { view as? UITextField ?? view.subviews.lazy.compactMap(line).first }
        let line = try #require(line(in: window))
        /// The key that takes a letter away. There is no app here that would pass it on to whoever wants to know.
        func rubOut() {
            line.deleteBackward()
            for target in line.allTargets { for action in line.actions(forTarget: target, forControlEvent: .editingChanged) ?? [] { (target as AnyObject).perform(Selector(action), with: line) } }
        }
        try #require(line.becomeFirstResponder())
        try #require(await eventually { sharing.isNaming }, "nobody hears that they are at it")
        for left in ["Jad", "Ja", "J", ""] {
            rubOut()
            try #require(await eventually { sharing.name == left })
        }
        line.resignFirstResponder()
        #expect(await eventually { sharing.name == "Jade" && line.text == "Jade" }, "they are called \(sharing.name)")
        // And if the page is closed meanwhile.
        line.becomeFirstResponder()
        try #require(await eventually { sharing.isNaming })
        for _ in 0..<4 { rubOut() }
        try #require(await eventually { sharing.name.isEmpty })
        window.rootViewController = nil
        #expect(await eventually { sharing.name == "Jade" }, "they are called \(sharing.name)")
    }
}
