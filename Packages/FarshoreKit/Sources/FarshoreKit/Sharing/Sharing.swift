import Foundation
import Observation
import os

/// Who else is on the island, how somebody gets there, and how that ends.
///
/// What goes there and comes back is the business of `Exchange`. Here it is about when, and about what whoever has this phone is told of it.
@MainActor
@Observable
final class Sharing {
    /// What is being done at the moment. It is one thing at a time.
    enum Step: CaseIterable { case inviting, looking, joining, ending }

    /// Why what somebody has asked for has come to nothing.
    enum Problem: Equatable {
        case trouble(CloudTrouble)
        /// The link leads to where they are.
        case alreadyThere
        /// There is nothing behind it, or not any more.
        case noInvitation
        /// It is an island that only a newer version of the game has.
        case newerGame
        /// There is no room on this phone.
        case notKept
    }

    /// How many seconds it is until the next round.
    struct Rhythm: Sendable {
        /// While somebody else is there as well, and while nobody is.
        var together = 15.0, alone = 45.0
        /// Once something was built here. What else is built in the meantime goes along with it.
        var soon = 4.0
        var offline = 20.0, trouble = 60.0
        /// iCloud may need a moment until it lets somebody in who has just said yes.
        var knocking = 1.5

        /// Times as long. Only a test is in a hurry.
        func at(_ pace: Double) -> Rhythm {
            Rhythm(together: together * pace, alone: alone * pace, soon: soon * pace, offline: offline * pace, trouble: trouble * pace, knocking: knocking * pace)
        }

        func next(after trouble: CloudTrouble?, isAnybodyThere: Bool) -> Double {
            switch trouble {
            case nil: return isAnybodyThere ? together : alone
            case .busy(let seconds): return max(seconds, together)
            case .offline: return offline
            default: return self.trouble
            }
        }
    }

    /// Wherever they can go, and where they are.
    private(set) var islands: [KeptIsland]
    private(set) var island: KeptIsland
    var share: Share? { island.share }
    /// What the island is called after, for whoever is sent the link.
    var keeper: String { share?.place.owner == nil ? called : share?.host ?? "" }
    /// Who else is on it.
    private(set) var others: [SharedRecord.Member] = []
    /// Whether one of them has a newer version of the game.
    private(set) var isBehind = false
    /// Why nothing goes there or comes back at the moment. It is tried again without anybody doing anything.
    private(set) var trouble: CloudTrouble?
    /// Somebody has opened a link, and has not said yes yet.
    private(set) var invitation: Invitation?
    private(set) var step: Step?
    private(set) var problem: Problem?
    /// What they have asked for last. That is what `problem` is about, and where it is to be said.
    private(set) var asked: Step?

    /// What they want to be called, as they write it.
    var name: String {
        didSet {
            let written = Self.trimmed(name), new = written.isEmpty ? before : written
            guard new != called else { return }
            called = new
            defaults.set(new, forKey: Self.nameKey)
            hurry(in: rhythm.soon)
        }
    }
    /// Whether they are at the line in which they write it.
    @ObservationIgnored var isNaming = false {
        didSet { if isNaming { before = called } else { name = called } }
    }
    /// What the others call them.
    private var called: String
    /// And what that was when they came to the line. **Whoever has emptied that is called what they were:** on the way there each letter that was left of their name was one.
    @ObservationIgnored private var before: String
    private static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Whether they are walking about on it.
    @ObservationIgnored var isHere = false {
        didSet { if isHere != oldValue { hurry(in: 0) } }
    }
    /// Without iCloud there is nothing to be shared, and neither is there without a file for the island.
    var isPossible: Bool { account != nil && isOpen }
    /// Whether there is a page for all of this. Somebody who is on another island has to get back from it, whatever is the matter with that one.
    var isOffered: Bool { isPossible || islands.count > 1 }
    private var isOpen = false

    private let kept: Islands, account: (any CloudAccount)?, defaults: UserDefaults, asset: String, rhythm: Rhythm
    @ObservationIgnored private var stored: (any SharedIsland)?
    @ObservationIgnored private var exchange: Exchange?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var nap: Task<Void, Never>?
    /// When there is a round in any case, and when somebody looks whether there is a reason for one before that.
    @ObservationIgnored private var due = ContinuousClock.now
    @ObservationIgnored private var glance: ContinuousClock.Instant?
    @ObservationIgnored private var isAway = false

    private static let nameKey = "farshore.name", islandKey = "farshore.island"
    private static let log = Logger(subsystem: "FarshoreKit", category: "Sharing")

    /// - Parameters:
    ///   - account: `nil` if this build of the game has nothing to do with iCloud.
    ///   - asset: which of the game's islands it is.
    init(_ kept: Islands, with account: (any CloudAccount)?, defaults: UserDefaults, asset: String, _ rhythm: Rhythm = Rhythm()) {
        (self.kept, self.account, self.defaults, self.asset, self.rhythm) = (kept, account, defaults, asset, rhythm)
        (islands, island) = (kept.all(), kept.named(defaults.string(forKey: Self.islandKey)))
        let name = Self.trimmed(defaults.string(forKey: Self.nameKey) ?? "")
        (self.name, called, before) = (name, name, name)
    }

    // MARK: - Where they are

    /// Where they go next. It has to be closed where they were.
    func use(_ island: KeptIsland) {
        self.island = island
        defaults.set(island.id, forKey: Self.islandKey)
    }

    /// The island is on the screen. From here on it is kept the same as everywhere else, if it is shared.
    func open(_ stored: any SharedIsland) {
        (self.stored, isOpen) = (stored, true)
        keepUp()
    }

    func close() {
        rest()
        (stored, exchange, isOpen, others, isBehind, trouble) = (nil, nil, false, [], false, nil)
    }

    /// Something was written down. Maybe it is something that the others are to have.
    func noticeChange() {
        guard loop != nil, glance == nil else { return }
        glance = .now + .seconds(rhythm.soon)
        nap?.cancel()
    }

    /// The game is put away. Whoever else is there hears of it, and what was built last gets there. After that it is quiet.
    func goAway() async {
        isAway = true
        guard loop != nil, let exchange else { return }
        rest()
        try? await exchange.round(presence(isHere: false))
    }

    func comeBack() {
        isAway = false
        keepUp()
    }

    // MARK: - One round after another

    private func keepUp() {
        rest()
        // Whoever is saying goodbye does not come back.
        guard let account, let stored, let share, share.isOn, !isAway, step != .ending else { return }
        let exchange = exchange ?? self.exchange(at: share.place, of: island, stored, account)
        self.exchange = exchange
        (due, glance) = (.now, nil)
        // It holds on to nothing while it sleeps.
        loop = Task { [weak self] in
            await self?.see(exchange, nil)
            while !Task.isCancelled, let nap = await self?.turn(exchange) { await nap.value }
        }
    }

    private func rest() {
        loop?.cancel()
        nap?.cancel()
        (loop, nap) = (nil, nil)
    }

    private func hurry(in seconds: Double) {
        due = min(due, .now + .seconds(seconds))
        nap?.cancel()
    }

    private func exchange(at place: Place, of island: KeptIsland, _ stored: any SharedIsland, _ account: any CloudAccount) -> Exchange {
        Exchange(with: account.cloud(at: place), at: place, worldID: FarshoreWorld.derivedID(islandAsset: asset), island: stored, notes: island.notes)
    }

    private func presence(isHere: Bool, hasLeft: Bool = false, isHost: Bool? = nil) -> Presence {
        Presence(name: called, isHost: isHost ?? (share?.place.owner == nil), isHere: isHere, at: Date(), hasLeft: hasLeft)
    }

    /// One round, if it is time for one.
    /// - Returns: the time until the next.
    private func turn(_ exchange: Exchange) async -> Task<Void, Never>? {
        var isDue = due <= .now
        if !isDue, let glance, glance <= .now {
            self.glance = nil
            isDue = (try? await exchange.isOwing()) ?? false
        }
        if isDue {
            // Whatever comes up from here on is for the one after this.
            (due, glance) = (.now + .seconds(1_000_000), nil)
            var failed: CloudTrouble?
            do { try await exchange.round(presence(isHere: isHere)) } catch { failed = error as? CloudTrouble ?? .other(error.localizedDescription) }
            // They can have gone somewhere else in the meantime.
            guard self.exchange === exchange, loop != nil else { return nil }
            if failed == .gone, await isOver() {
                await finish(exchange)
                return nil
            }
            await see(exchange, failed)
            due = min(due, .now + .seconds(rhythm.next(after: failed, isAnybodyThere: others.contains { Self.isThere($0, at: Date()) })))
        }
        let nap = Task { [next = min(due, glance ?? due)] in _ = try? await Task.sleep(until: next, clock: .continuous) }
        self.nap = nap
        return nap
    }

    /// What is known of the others after that.
    private func see(_ exchange: Exchange, _ failed: CloudTrouble?) async {
        let (others, isBehind) = (await exchange.others, await exchange.isBehind)
        guard self.exchange === exchange else { return }
        (self.others, self.isBehind, trouble) = (others, isBehind, failed)
    }

    /// iCloud has no such island. It can say so for a while although it is not true, and they would be alone from then on, and nobody would know why. So it is asked about the
    /// link as well, and whether they are still in.
    private func isOver() async -> Bool {
        guard let account, let link = share?.link else { return true }
        do { return try await !account.invitation(at: link).isIn } catch { return error as? CloudTrouble == .gone }
    }

    /// That was so until not long ago. Phones do not agree about the time to the second, and a game that was ended has said nothing any more.
    static func isThere(_ member: SharedRecord.Member, at now: Date) -> Bool { member.isHere && now.timeIntervalSince(member.seenAt) < 180 }

    // MARK: - How somebody gets there

    /// - Returns: what they send to whoever is to come. `nil` if there is nothing that could be sent: see `problem`.
    func invite() async -> URL? {
        guard let account, let stored, begin(.inviting) else { return nil }
        defer { step = nil }
        if let share, share.isOn { return share.link }
        // They may be somewhere else before this is over.
        let here = island
        do {
            var place = Place.new(for: asset)
            // One that was broken off is gone on with. And if it has been shared before, whoever was there knows it again.
            if let before = here.share, before.place.owner == nil { place = before.endedAt == nil ? before.place : before.place.next }
            let there = try begin(at: place, here)
            try await account.makeRoom(at: place)
            // All of it is there before anybody can come.
            try await exchange(at: place, of: there, stored, account).round(presence(isHere: isHere, isHost: true))
            let link = try await account.open(place, as: presence(isHere: isHere).name)
            try complete(there, by: link)
            return link
        } catch {
            problem = Self.problem(error)
            return nil
        }
    }

    /// Somebody has copied something. There may be a link in it.
    func look(in text: String) async {
        guard step == nil else { return }
        if let link = ICloudAccount.link(in: text) { await look(at: link) } else { (asked, problem) = (.looking, .noInvitation) }
    }

    /// Somebody has a link and wants to know where it leads.
    func look(at link: URL) async {
        guard let account, begin(.looking) else { return }
        defer { step = nil }
        invitation = nil
        do { receive(try await account.invitation(at: link)) } catch { problem = error as? CloudTrouble == .gone ? .noInvitation : Self.problem(error) }
    }

    /// Somebody has opened a link.
    func receive(_ invitation: Invitation) {
        (self.invitation, asked, problem) = (nil, .looking, nil)
        if invitation.place.asset != asset { problem = .newerGame } else if known(invitation)?.id == island.id { problem = .alreadyThere } else { self.invitation = invitation }
    }

    /// They would rather not.
    func turnAway() { (invitation, problem) = (nil, nil) }

    /// They have said yes.
    /// - Returns: where they can go now. `nil` if there is nowhere to go yet: see `problem`.
    func join() async -> KeptIsland? {
        guard let account, let invitation, begin(.joining) else { return nil }
        defer { step = nil }
        if let known = known(invitation) {
            self.invitation = nil
            return known
        }
        do {
            try await account.accept(invitation)
            let place = invitation.place, there = try begin(at: place, try await room(for: place, account)), exchange = exchange(at: place, of: there, try stored(there), account)
            try await fetchAll(with: exchange, isHost: place.owner == nil)
            let host = await exchange.others.first { $0.isHost }?.name ?? invitation.host, kept = try complete(there, by: invitation.link, of: host)
            self.invitation = nil
            return kept
        } catch {
            problem = Self.problem(error)
            return nil
        }
    }

    /// The island on this phone that is the same as the one there, and is kept the same. They may have left it without this phone having heard of that: then it is not.
    private func known(_ invitation: Invitation) -> KeptIsland? { invitation.isIn ? islands.first { $0.share?.place == invitation.place && $0.share?.isOn == true } : nil }

    /// Where it is put on this phone.
    ///
    /// Somebody may have been on it before. If they have built nothing since that was over they go on there. **Otherwise it stays as it is, and there is another one beside
    /// it:** whoever has taken down a shelter in a copy that was only theirs would have taken it from the others as well.
    private func room(for place: Place, _ account: any CloudAccount) async throws -> KeptIsland {
        guard let before = kept.begun(at: place) ?? islands.last(where: { $0.share?.place.isSameIsland(as: place) == true }), let share = before.share else { return try kept.new() }
        // As long as nobody has told them that it is over it was not.
        guard share.endedAt != nil, try await exchange(at: share.place, of: before, stored(before), account).isOwing() else { return before }
        return try kept.new()
    }

    /// The one on the screen is open already.
    private func stored(_ island: KeptIsland) throws -> any SharedIsland {
        if island.id == self.island.id, let stored { return stored }
        return try StoredIsland(at: island.store, asset: asset)
    }

    /// Everything that is there comes here. What there is to be said of them can wait.
    private func fetchAll(with exchange: Exchange, isHost: Bool) async throws {
        var knocks = 0
        while true {
            do { return try await exchange.round(presence(isHere: false, isHost: isHost)) } catch CloudTrouble.gone where knocks < 6 {
                knocks += 1
                try await Task.sleep(for: .seconds(rhythm.knocking))
            } catch {
                guard await exchange.isComplete else { throw error }
                return
            }
        }
    }

    // MARK: - How it ends

    /// Whoever keeps the island lets nobody else in from here on. Anybody else leaves. All of them keep it as it is then.
    func end() async {
        guard let account, let share, share.isOn, let exchange, begin(.ending) else { return }
        defer { step = nil }
        rest()
        // What was built last still gets there, if it can.
        try? await exchange.round(presence(isHere: false, hasLeft: true))
        do {
            // With another account than it was shared with there is no such island, and nothing that could be done about it.
            do { try await account.close(share.place) } catch CloudTrouble.gone {}
            await finish(exchange)
        } catch {
            (problem, step) = (Self.problem(error), nil)
            keepUp()
        }
    }

    /// It is over, and the island is one like any other.
    private func finish(_ exchange: Exchange) async {
        await exchange.end()
        // They can have gone somewhere else in the meantime. Then it is found out again the next time.
        guard self.exchange === exchange, var share else { return }
        rest()
        (self.exchange, others, isBehind, trouble) = (nil, [], false, nil)
        if asked == .ending { problem = nil }
        (share.link, share.endedAt) = (nil, Date())
        // And so it is if it cannot be written down.
        do { try change(island) { try $0.keep(share) } } catch { Self.log.error("could not keep that it is over: \(error.localizedDescription)") }
    }

    // MARK: - What is known of it

    private func begin(_ step: Step) -> Bool {
        guard self.step == nil else { return false }
        (self.step, asked, problem) = (step, step, nil)
        return true
    }

    /// It is going to be shared, there. If it was before, nobody asks for it where that was any more.
    private func begin(at place: Place, _ island: KeptIsland) throws -> KeptIsland {
        if island.id == self.island.id {
            rest()
            exchange = nil
        }
        return try change(island) { try $0.begin(at: place) }
    }

    /// All of it is there. From now on it is kept the same.
    @discardableResult
    private func complete(_ island: KeptIsland, by link: URL, of host: String? = nil) throws -> KeptIsland {
        guard var share = island.share else { return island }
        (share.link, share.since, share.host) = (link, share.since ?? Date(), host ?? share.host)
        let kept = try change(island) { try $0.keep(share) }
        if kept.id == self.island.id { keepUp() }
        return kept
    }

    @discardableResult
    private func change(_ island: KeptIsland, _ change: (inout KeptIsland) throws -> Void) throws -> KeptIsland {
        var island = island
        try change(&island)
        islands = kept.all()
        if island.id == self.island.id { self.island = island }
        return island
    }

    private static func problem(_ error: any Error) -> Problem {
        if let trouble = error as? CloudTrouble { return .trouble(trouble) }
        log.error("could not be kept: \(error.localizedDescription)")
        return .notKept
    }
}
