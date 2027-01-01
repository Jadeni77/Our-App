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

    /// What they want to be called.
    var name: String {
        didSet {
            guard name != oldValue else { return }
            defaults.set(name, forKey: Self.nameKey)
            hurry(in: rhythm.soon)
        }
    }
    /// Whether they are walking about on it.
    @ObservationIgnored var isHere = false {
        didSet { if isHere != oldValue { hurry(in: 0) } }
    }
    /// Without iCloud there is nothing to be shared, and neither is there without a file for the island.
    var isPossible: Bool { account != nil && isOpen }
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
        name = defaults.string(forKey: Self.nameKey) ?? ""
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
        guard let account, let stored, let share, share.isOn, !isAway else { return }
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
        Presence(name: name.trimmingCharacters(in: .whitespacesAndNewlines), isHost: isHost ?? (share?.place.owner == nil), isHere: isHere, at: Date(), hasLeft: hasLeft)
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
                if self.exchange === exchange { finish() }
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

    /// iCloud has no such island. Whoever keeps it there can be sure of that then. Anybody else asks about the link as well: iCloud can say so for a while although it is
    /// not true, and they would be alone from then on, and nobody would know why.
    private func isOver() async -> Bool {
        guard let account, let share, share.place.owner != nil, let link = share.link else { return true }
        do {
            _ = try await account.invitation(at: link)
            return false
        } catch { return error as? CloudTrouble == .gone }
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
            // It is known from the beginning where that is. If something goes wrong it is gone on with there.
            var share = here.share ?? Share(place: .new(for: asset))
            if share.place.owner != nil { share.place = .new(for: asset) }
            try keep(share, of: here)
            try await account.makeRoom(at: share.place)
            // All of it is there before anybody can come.
            let exchange = exchange(at: share.place, of: here, stored, account)
            try await exchange.round(presence(isHere: isHere, isHost: true))
            let link = try await account.open(share.place, as: presence(isHere: isHere).name)
            (share.link, share.since, share.endedAt) = (link, share.since ?? Date(), nil)
            try keep(share, of: here)
            if here.id == island.id { keepUp() }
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
        if invitation.place.asset != asset { problem = .newerGame } else if known(invitation.place)?.id == island.id { problem = .alreadyThere } else { self.invitation = invitation }
    }

    /// They would rather not.
    func turnAway() { (invitation, problem) = (nil, nil) }

    /// They have said yes.
    /// - Returns: where they can go now. `nil` if there is nowhere to go yet: see `problem`.
    func join() async -> KeptIsland? {
        guard let account, let invitation, begin(.joining) else { return nil }
        defer { step = nil }
        let place = invitation.place
        if let known = known(place) {
            self.invitation = nil
            return known
        }
        do {
            try await account.accept(invitation)
            let there = try await room(for: place, account)
            var share = there.share ?? Share(place: place)
            // If it is broken off from here on it is gone on with the next time.
            if there.share == nil { try keep(share, of: there) }
            let exchange = exchange(at: place, of: there, try stored(there), account)
            try await fetchAll(with: exchange, isHost: place.owner == nil)
            (share.link, share.since, share.endedAt) = (invitation.link, share.since ?? Date(), nil)
            share.host = await exchange.others.first { $0.isHost }?.name ?? invitation.host
            self.invitation = nil
            let kept = try keep(share, of: there)
            if kept.id == island.id { keepUp() }
            return kept
        } catch {
            problem = Self.problem(error)
            return nil
        }
    }

    /// The island on this phone that is the same as the one there, and is kept the same.
    private func known(_ place: Place) -> KeptIsland? { islands.first { $0.share?.place == place && $0.share?.isOn == true } }

    /// Where it is put on this phone.
    ///
    /// Somebody may have been on it before. If they have built nothing since then they go on there. **Otherwise it stays as it is, and there is another one beside it:**
    /// whoever has taken down a shelter in a copy that was only theirs would have taken it from the others as well.
    private func room(for place: Place, _ account: any CloudAccount) async throws -> KeptIsland {
        if let begun = kept.begun(at: place) { return begun }
        if let before = islands.last(where: { $0.share?.place == place }), try await !exchange(at: place, of: before, stored(before), account).isOwing() { return before }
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
        do {
            // What was built last still gets there, if it can.
            do { try await exchange.round(presence(isHere: false, hasLeft: share.place.owner != nil)) } catch CloudTrouble.otherAccount { throw CloudTrouble.otherAccount } catch {}
            do { try await account.close(share.place) } catch CloudTrouble.gone {}
            finish()
        } catch {
            problem = Self.problem(error)
            keepUp()
        }
    }

    /// It is over, and the island is one like any other.
    private func finish() {
        rest()
        (exchange, others, isBehind, trouble) = (nil, [], false, nil)
        guard var share else { return }
        (share.link, share.endedAt) = (nil, Date())
        // If that cannot be written down it is found out again the next time.
        do { try keep(share, of: island) } catch { Self.log.error("could not keep that it is over: \(error.localizedDescription)") }
    }

    // MARK: - What is known of it

    private func begin(_ step: Step) -> Bool {
        guard self.step == nil else { return false }
        (self.step, asked, problem) = (step, step, nil)
        return true
    }

    @discardableResult
    private func keep(_ share: Share, of island: KeptIsland) throws -> KeptIsland {
        var island = island
        try island.keep(share)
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
