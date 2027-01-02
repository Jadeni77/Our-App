import Observation
import SceneKit
import UIKit

/// The game around the island: what is on the screen, what the player has
/// decided, and the two threads' worth of news that go between a thumb and the
/// engine.
///
/// Everything a view shows is read from here, and every button calls one thing
/// here. The views hold no state that outlasts their own animation.
@MainActor
@Observable
final class Game {
    enum Phase: Equatable {
        case loading
        /// Fail soft, never a dead end (principle 7).
        case failed
        case title
        /// The first time only: which of the two to play.
        case choosing
        /// The camera is on its way to the player's shoulder, by way of a night.
        case arriving
        case playing
    }

    /// Screens that lie over the game, and over each other. A stack and not a
    /// set of flags: "back" is always the one underneath.
    enum Page: Equatable { case pause, settings, guide, credits, licences, sharing }

    private(set) var phase = Phase.loading {
        didSet {
            sound?.put(cover)
            sharing.isHere = phase == .arriving || phase == .playing
            if phase == .title { answer() }
        }
    }
    private(set) var engine: IslandEngine?
    private(set) var island = IslandReport()
    private(set) var pages: [Page] = [] {
        didSet {
            sound?.put(cover)
            // Whoever puts it away has nothing more to do with what it was about.
            if oldValue.last == .sharing, pages.last != .sharing { sharing.turnAway() }
        }
    }
    /// The lesson whose card is on the screen, **latched**: the card that appears
    /// is the card that gets put away. A second need running out while the first
    /// is being read gets a card of its own afterwards.
    private(set) var card: Lesson? {
        didSet { sound?.put(cover) }
    }
    private(set) var hint: Lesson?
    private(set) var moment: Moment?
    /// Whether the player has gone out and not come round yet.
    private(set) var isOut = false {
        didSet { sound?.put(cover) }
    }
    /// Whether they are on their way back: the eyes are shut still, and it is
    /// morning.
    @ObservationIgnored private var isComingRound = false {
        didSet { sound?.put(cover) }
    }
    /// Whether everything is dark, while the scene behind it is changed.
    private(set) var isDark = false
    /// What they are leaning on a button for, once they have been for long enough to mean it.
    private(set) var heldFor: ContextualAction?
    var isHolding: Bool { heldFor != nil }
    /// Whether it is the button with that on it.
    func isHolding(_ offer: Offer) -> Bool { heldFor != nil && heldFor == offer.hold }
    /// A finger on one of the buttons. There can be one on each of them, and only the one that came last counts: whatever the other one had begun is
    /// over by then, and it has nothing to say about this one when it leaves.
    struct Finger: Equatable { fileprivate let n: Int }
    /// The last one.
    @ObservationIgnored private(set) var finger: Finger?
    /// Whether a finger is on their spear: see `aim`.
    private(set) var isAiming = false
    /// What somebody else has left for them in the rack, for a moment.
    private(set) var gift: Gift?
    struct Gift: Equatable {
        /// Whoever that was. `nil` if it can have been more than one, or nobody knows.
        let from: String?, what: Stock

        init(_ what: Stock, others: [SharedRecord.Member]) { (self.what, from) = (what, others.count == 1 ? others[0].name : nil) }
        @MainActor var said: String { from.map { SharingList.line("farshore.gift.from \($0)") } ?? SharingList.line("farshore.gift.new") }
    }
    @ObservationIgnored private var giftTask: Task<Void, Never>?

    /// What the button has to say for itself, for a moment after a press that did nothing.
    private(set) var reply: Reply?
    enum Reply: Hashable {
        /// They were to aim their spear, and it was let go of before they had drawn back.
        case aim
        /// It has to be held, and was let go of.
        case hold
        /// The same for the button of their spade, if they were to make the ground level. Or why it cannot be done there.
        case level(DiggingRules.NotLevelled?)
        /// There is too little of something for it.
        case missing(Missing)
        /// They would only lie awake.
        case awake(SleepRules.Awake)
        /// Nothing of what they have goes into the rack any more.
        case full
        /// It takes a while to take as many out of it as they can carry, and it was let go of before that. Or they cannot carry one more.
        case lots, noRoom

        /// Whether it is said beside one of the small buttons, and not beside the big one.
        var isBesideASmallOne: Bool {
            switch self {
            case .aim, .level, .lots, .noRoom: return true
            case .hold, .missing, .awake, .full: return false
            }
        }

        /// What there is to be said to whoever has let go of that too soon.
        init(tooSoonFor held: ContextualAction?) {
            switch held {
            case .level: self = .level(nil)
            case .takeLots: self = .lots
            default: self = .hold
            }
        }

        enum Missing: String, CaseIterable {
            case wood, stone, both

            /// `nil` if there is enough of everything.
            init?(for price: Stock, of carried: Stock) {
                switch (carried.wood < price.wood, carried.stone < price.stone) {
                case (true, true): self = .both
                case (true, false): self = .wood
                case (false, true): self = .stone
                case (false, false): return nil
                }
            }
        }
    }
    /// Whether what they carry is on the screen: for a moment after there is more of it, and
    /// for as long as they stand at something there is no room for. Not if all of it is beside the big button already.
    var isPackShown: Bool {
        if case .putIn(_, island.carried)? = island.offer.tap { return false }
        return hasMore || island.noRoomFor != nil
    }
    private var hasMore = false
    /// Whether this island has been played before: the title offers to go on
    /// with it, and nobody is told twice what the game is about.
    private(set) var hasPlayed: Bool {
        didSet { defaults.set(hasPlayed, forKey: Self.playedKey) }
    }

    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            settings.save(to: defaults)
            haptics.isOn = settings.hasHaptics
            sound?.turn(to: settings.volume)
            if let who = settings.who, who != oldValue.who { engine?.become(who) }
            passOn()
        }
    }

    /// Whether the player has asked the phone to move nothing for the look of it.
    @ObservationIgnored var isStill = false {
        didSet { passOn() }
    }

    /// Which island they are on, and who else is.
    let sharing: Sharing
    @ObservationIgnored let haptics = Haptics()
    @ObservationIgnored let sound: Loudspeaker?
    @ObservationIgnored private let defaults: UserDefaults
    /// Whether anything is kept. A test may want none of that.
    @ObservationIgnored private let isKept: Bool
    /// Times as long as everything takes. Only a test is in a hurry.
    @ObservationIgnored private let pace: Double
    @ObservationIgnored private(set) var look = (heading: 0.0, pitch: FollowCamera.restingPitch)
    @ObservationIgnored private var practice = Practice()
    @ObservationIgnored private var hintTask: Task<Void, Never>?
    @ObservationIgnored private var momentTask: Task<Void, Never>?
    @ObservationIgnored private var heartTask: Task<Void, Never>?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var replyTask: Task<Void, Never>?
    @ObservationIgnored private var packTask: Task<Void, Never>?
    /// What the finger on the button will have done if it leaves now, and if it stays.
    @ObservationIgnored private var tapped: ContextualAction?
    @ObservationIgnored private var held: ContextualAction?
    /// Whether that finger is still there. It can be when there is nothing any more for it to do.
    @ObservationIgnored private var isDown = false
    /// Where presses go: to the island, once there is one.
    @ObservationIgnored var ask: (IslandEngine.Request) -> Void = { _ in }
    /// Whether the app is the one in front, and not behind a call.
    @ObservationIgnored private var isInFront = true
    /// How many islands there have been so far.
    @ObservationIgnored private var loads = 0
    /// Whether somebody has opened a link and has not been told yet where it leads.
    @ObservationIgnored private var isAsked = false
    /// Does what takes longer than the phone gives an app that is put away.
    @ObservationIgnored var finish: (@escaping @MainActor () async -> Void) -> Void = { work in Task { await work() } }
    @ObservationIgnored private var pushed: (stick: SIMD2<Double>, since: Date)?
    /// Whether a script is choosing what is on the screen (`Stage`), in which
    /// case nothing else gets to.
    @ObservationIgnored private var isRehearsing = false

    private static let playedKey = "farshore.landed"
    private static let asset = IslandDefinition.farshore02

    /// - Parameters:
    ///   - islands: `nil` if nothing is to be kept.
    ///   - account: `nil` if there is nothing to be shared.
    init(islands: Islands?, account: (any CloudAccount)? = nil, defaults: UserDefaults = .standard, pace: Double = 1, sound: Loudspeaker? = nil) {
        isKept = islands != nil
        sharing = Sharing(islands ?? Islands(in: .temporaryDirectory.appending(path: "nowhere")), with: account, defaults: defaults, asset: Self.asset.assetName, Sharing.Rhythm().at(pace))
        self.pace = pace
        self.defaults = defaults
        self.sound = sound
        settings = Settings.load(from: defaults)
        hasPlayed = defaults.bool(forKey: Self.playedKey)
        haptics.isOn = settings.hasHaptics
        sound?.turn(to: settings.volume)
        sound?.put(cover)
    }

    // MARK: - Getting there

    /// Reads and builds the island, which takes the better part of a second and
    /// is therefore done somewhere the loading screen is not.
    func load() async {
        guard engine == nil, phase == .loading else { return }
        if loads == 0 {
            sound?.begin()
            heed(.default)
        }
        loads += 1
        let number = loads, file = isKept ? sharing.island.store : nil, who = settings.who ?? .woman, sound = sound, definition = Self.asset, phone = UIDevice.current.identifierForVendor ?? UUID()
        let built = await Task.detached(priority: .userInitiated) { [weak self] () -> IslandEngine? in
            guard let field = try? HeightFieldLoader.load(definition, from: .module) else { return nil }
            // One world, named by the same definition the ground came from. No
            // store is not an error: the island can still be walked, there is
            // just nowhere to keep what is built on it.
            let kept = file.flatMap(FarshoreStore.openContainer).flatMap { WorldStore.resolve(in: $0, islandAsset: definition.assetName) }
            return SCNTransaction.workedOff {
                IslandEngine(terrain: Terrain(field: field, definition: definition), store: kept?.store, worldID: kept?.worldID, phone: phone,
                             who: who, opening: .title, dawn: Date(), sound: sound) { news in
                    // The last pictures of an island can still be on their way when there is another one.
                    if let self, self.loads == number { self.hear(news) }
                }
            }
        }.value
        guard let built else { phase = .failed; return }
        adopt(built)
    }

    /// The island is there.
    func adopt(_ built: IslandEngine) {
        engine = built
        ask = built.ask
        look = (built.outlook, FollowCamera.restingPitch)
        passOn()
        if built.isKept { sharing.open(IslandOnScreen(engine: built)) }
        #if DEBUG
        rehearse()
        #endif
    }

    /// Whether the island should be moving. Everything that covers it stops it,
    /// except on the way in, when it is the background.
    var isRunning: Bool {
        guard phase == .playing else { return true }
        return pages.isEmpty && card == nil
    }

    /// What lies between the player and the island, to the ear. The settings do not,
    /// though the island stands still behind them: one of them is how loud it is. Sleep does.
    private var cover: SoundMix.Cover {
        if phase == .loading || phase == .failed || (isOut && !isComingRound) { return .shut }
        let isAsleep = phase == .playing && island.isAsleep
        return isRunning && !isAsleep || pages.last == .settings ? .open : .muffled
    }

    /// Whether the phone has to stay awake for them. A night by the fire is five
    /// minutes without a touch, which to a phone is nobody being there.
    var isKeptAwake: Bool { phase == .playing && isRunning && !isOut }

    /// A call, or a swipe down from the top of the screen. Coming back to a game
    /// that has been running without you is how you find yourself dead.
    ///
    /// And when it is put away altogether, whoever else is on the island hears of it.
    func heed(_ center: NotificationCenter) {
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish { [sharing = self?.sharing] in await sharing?.goAway() } }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.sharing.comeBack() }
        }
        for (name, isInFront) in [(UIApplication.willResignActiveNotification, false), (UIApplication.didBecomeActiveNotification, true)] {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isInFront = isInFront
                    if !isInFront { self?.pause() }
                }
            }
        }
    }

    /// The engine has news.
    func hear(_ news: IslandReport) {
        let before = island
        island = news
        if news.edition != before.edition { sharing.noticeChange() }
        Haptics.felt(from: before, to: news).forEach(haptics.play)
        if phase == .loading, news.isDrawn { phase = .title }
        if phase == .arriving, news.isPlaying { settle() }
        guard phase == .playing else { return }

        if news.needs.isDead, !isOut {
            isOut = true
            // A card armed now would be waiting behind the blackout, telling a
            // player who has just woken rested that their mouth is dry. Left
            // untaught, so the need still gets a card the next time it bites.
            card = nil
            letGo()
        }
        if news.isAsleep != before.isAsleep {
            sound?.put(cover)
            // When they get up they look straight ahead, wherever they looked when they lay down.
            look.pitch = FollowCamera.restingPitch
            send(isLooking: false)
        }
        // Whoever is asleep is not told that it gets dark.
        if let passed = Moment.passed(from: (before.day, before.hour), to: (news.day, news.hour)), before.isPlaying, !news.isAsleep || passed == .survived { say(passed) }
        if let need = news.wokenBy, before.wokenBy == nil { say(.woken(by: need)) }
        if card == nil, !isOut, !news.isAsleep, !news.isDim, !isRehearsing, let lesson = LessonRules.card(needs: news.needs, isFireLow: news.isFireLow, offer: news.offer, carried: news.carried, learned: settings.learned) {
            card = lesson
            letGo()
        }
        // What it says is about what is on it. Their tools have buttons of their own.
        if news.offer != before.offer, reply?.isBesideASmallOne != true, !isRehearsing { reply = nil }
        goOnHolding(for: news)
        if !before.shelf.isEmpty, news.shelf.isEmpty { toolsFrom = .now + .seconds(0.6 * pace) }
        if before.isPlaying, Supply.allCases.contains(where: { news.carried[$0] > before.carried[$0] }) { showThePack() }
        if news.isPlaying, let gift = news.gift, gift != before.gift { show(Gift(gift.what, others: sharing.others)) }
        listenToHeart()
    }

    // MARK: - From the title to the island

    func begin() {
        guard phase == .title else { return }
        tap(.done)
        // The settings can be open beside the button.
        pages = []
        guard settings.who != nil else {
            phase = .choosing
            frame(.portrait, over: Cinema.turn)
            return
        }
        arrive()
    }

    /// Whoever is standing there on the page that asks, it is them.
    func choose() {
        guard phase == .choosing else { return }
        tap(.done)
        if settings.who == nil { settings.who = .woman }
        arrive()
    }

    private func arrive() {
        phase = .arriving
        frame(.follow, over: Cinema.arrival)
    }

    private func settle() {
        phase = .playing
        look = (engine?.outlook ?? 0, FollowCamera.restingPitch)
        passOn()
        say(hasPlayed ? .morning : .first)
        hasPlayed = true
        practice = Practice()
        nextHint(after: 4)
        // They were called away while the camera was on its way here.
        if !isInFront { pause() }
        if isAsked { Task { await leave() } }
    }

    /// Back to the title. The session is over, the way it is when the app is
    /// closed: the next one begins at home, at dawn.
    ///
    /// By way of the dark, because it is another hour there and maybe another
    /// place, and there is no way to walk from one to the other.
    func leave() async {
        guard phase == .playing, !isDark else { return }
        letGo()
        tap()
        isDark = true
        try? await Task.sleep(for: .seconds(Self.darkening * pace))
        pages = []
        card = nil
        moment = nil
        gift = nil
        hint = nil
        reply = nil
        hasMore = false
        hintTask?.cancel()
        momentTask?.cancel()
        giftTask?.cancel()
        isOut = false
        isComingRound = false
        phase = .title
        listenToHeart()
        frame(.title, over: 0)
        // Long enough for the island to have been drawn from over there.
        try? await Task.sleep(for: .seconds(0.25 * pace))
        isDark = false
    }

    // MARK: - From one island to another

    /// Somebody has opened a link. Where it leads is said on the title, so that is where they have to be.
    func invited(_ invitation: Invitation) {
        sharing.receive(invitation)
        // That is where they are, and maybe in the middle of something.
        if sharing.problem == .alreadyThere, phase != .title { return sharing.turnAway() }
        isAsked = true
        switch phase {
        case .title: answer()
        case .playing: Task { await leave() }
        case .choosing:
            phase = .title
            frame(.title, over: Cinema.turn)
        // As soon as they are there.
        case .loading, .arriving, .failed: break
        }
    }

    private func answer() {
        guard isAsked else { return }
        isAsked = false
        pages = [.sharing]
    }

    /// They have said yes to it.
    func join() async { if let there = await sharing.join() { await go(to: there) } }

    /// To another one of their islands, by way of the dark. The one that they were on is let go of before that: a phone has no room for two.
    func go(to there: KeptIsland) async {
        guard phase == .title, !isDark else { return }
        guard there.id != sharing.island.id else { return pages = [] }
        isDark = true
        try? await Task.sleep(for: .seconds(Self.darkening * pace))
        pages = []
        sharing.close()
        (ask, engine, island) = ({ _ in }, nil, IslandReport())
        phase = .loading
        sharing.use(there)
        isDark = false
        await load()
    }

    /// Seconds.
    static let darkening = 0.45

    private func frame(_ framing: Cinema.Framing, over seconds: Double) {
        let isStill = isStill
        engine?.write {
            $0.framing = framing
            $0.glide = isStill ? 0 : seconds
        }
    }

    // MARK: - Pages

    /// A press on anything that is not on the island: felt, and just about heard.
    func tap(_ feel: Haptics.Tap = .light) {
        haptics.play(feel)
        sound?.play(.tap)
    }

    func open(_ page: Page) {
        guard pages.last != page else { return }
        letGo()
        tap()
        pages.append(page)
    }

    func back() {
        guard !pages.isEmpty else { return }
        tap()
        pages.removeLast()
    }

    /// The whole sheet away, however deep in it they were.
    func putSheetAway() {
        tap()
        pages = pages.first == .pause ? [.pause] : []
    }

    /// Straight from whatever is open to whatever else: the menu stays where it
    /// is, and only what is beside it changes.
    func turn(to page: Page) {
        tap()
        pages = pages.first == .pause ? [.pause, page] : [page]
    }

    func pause() {
        guard phase == .playing, pages.isEmpty, !isOut else { return }
        letGo()
        pages = [.pause]
    }

    func resume() {
        tap()
        pages = []
    }

    // MARK: - Thumbs

    /// Where the walking thumb is. `(x: right, y: forward)`, each −1…1.
    func push(_ stick: SIMD2<Double>) {
        note(stick)
        engine?.write { $0.input = stick }
    }

    /// The looking finger has moved this far, in points.
    func turn(by moved: SIMD2<Double>) {
        practice.turned += look(by: moved)
        send(isLooking: true)
        learn()
    }

    /// It has let go, at this many points a second. The view goes on turning for
    /// a moment, the way anything with weight does.
    func stopTurning(at speed: SIMD2<Double>) {
        if !isStill { look(by: speed * 0.11, atMost: 0.7) }
        send(isLooking: false)
    }

    /// - Parameter most: no farther to a side than that, in radians.
    /// - Returns: how far a finger has turned it that has moved so far.
    @discardableResult private func look(by moved: SIMD2<Double>, atMost most: Double = .infinity) -> Double {
        let turned = LookFinger.turn(moved * steadiness, speed: settings.lookSpeed, isInverted: settings.isLookInverted)
        // While they draw back the view comes up that far by itself. Held up any sooner it would be there all at once.
        let isReady = if case .aims(isReady: true, _) = island.aim { true } else { false }
        look.heading += min(max(turned.heading, -most), most)
        look.pitch = min(max(look.pitch + turned.pitch, FollowCamera.pitchRange.lowerBound), isReady ? FollowCamera.lowestAim : FollowCamera.pitchRange.upperBound)
        return abs(turned.heading) + abs(turned.pitch)
    }

    /// How far the view turns under a finger, of how far it does as a rule. Whoever aims wants to hit something small, and least of all to get past it
    /// once it is in the middle.
    private var steadiness: Double {
        guard case .aims(_, let isOnQuarry) = island.aim else { return 1 }
        return isOnQuarry ? 0.3 : 0.5
    }

    private func send(isLooking: Bool) {
        let look = look
        engine?.write {
            $0.heading = look.heading
            $0.pitch = look.pitch
            $0.isLooking = isLooking
        }
    }

    /// Everything off the glass.
    private func letGo() {
        push(.zero)
        isDown = false
        letGoOfTheButton()
        putItAway()
    }

    // MARK: - Their spear

    /// From when on a finger on their tools is meant for them. They lie where the last of what was on the rack was, and whoever taps once more than there was does not want to dig.
    @ObservationIgnored private var toolsFrom = ContinuousClock.now

    /// A finger comes down on it. As long as that stays on the glass they aim, and wherever it goes it turns the view.
    func aim() {
        guard .now >= toolsFrom else { return }
        letGoOfTheButton()
        reply = nil
        isAiming = true
        haptics.play(.light)
        ask(.aim)
    }

    /// It leaves the glass, and they throw. If they have not drawn back by then they do not.
    func throwIt() {
        guard isAiming else { return }
        isAiming = false
        send(isLooking: false)
        if case .aims(isReady: true, _) = island.aim { haptics.play(.done) } else if island.aim != .none { answer(.aim) }
        ask(.letGo)
    }

    /// It was taken off the glass. Nobody has let go of anything.
    func putItAway() {
        guard isAiming else { return }
        isAiming = false
        send(isLooking: false)
        ask(.lower)
    }

    /// Seconds that something has to be held for.
    static let holding = 0.75
    /// Seconds a finger can be on the button and still have meant a tap, where it could have
    /// meant either.
    static let tapping = 0.3

    /// A finger comes down on the button. What is taken is taken at once; what
    /// has to be meant has to be held for a moment — see `ContextualAction.isHeld`.
    ///
    /// Where there is one of each, nobody can know yet which of them it is. The tap waits for
    /// the finger to leave, and nothing begins to count until it has been there for too long
    /// to have been one.
    ///
    /// - Returns: which finger that is, for when it leaves.
    @discardableResult
    func lean(on offer: Offer) -> Finger {
        letGoOfTheButton()
        reply = nil
        let finger = Finger(n: (self.finger?.n ?? 0) + 1)
        (self.finger, isDown) = (finger, true)
        guard offer != island.spade || .now >= toolsFrom else { return finger }
        guard offer.hold != nil || offer.tap?.waits == true else { offer.tap.map(press); return finger }
        tapped = offer.tap
        if let held = offer.hold { count(held) } else { haptics.play(.light) }
        return finger
    }

    /// With the finger on it something else has come to be on the button. What is not there any more is not held for, and what can be held for only
    /// now begins to count. And whoever has pulled up a fish goes on and pulls it in, with the same finger.
    private func goOnHolding(for news: IslandReport) {
        guard let offer = (held ?? tapped).map(news.offer) else {
            if isDown, let more = news.offer.hold, more.goesOn { count(more) }
            return
        }
        if let held, offer.hold != held {
            let tapped = tapped
            letGoOfTheButton()
            self.tapped = tapped
        }
        if held == nil, let tapped, offer.tap == tapped, let held = offer.hold { count(held) }
    }

    /// The finger has to stay for a moment for that.
    private func count(_ held: ContextualAction) {
        if tapped == nil {
            guard !refuses(held) else { return }
            hold(for: held)
        }
        haptics.play(.light)
        self.held = held
        guard !held.goesOn else { return }
        holdTask = Task { [weak self, pace, tapped] in
            if tapped != nil {
                try? await Task.sleep(for: .seconds(Self.tapping * pace))
                guard let self, !Task.isCancelled else { return }
                self.tapped = nil
                guard !refuses(held) else { (holdTask, self.held) = (nil, nil); return }
                haptics.play(.light)
                hold(for: held)
            }
            try? await Task.sleep(for: .seconds(Self.holding * pace))
            guard let self, !Task.isCancelled else { return }
            (holdTask, self.held) = (nil, nil)
            press(held)
            hold(for: nil)
        }
    }

    /// It leaves again. That was a tap, if it could have been one and was as short as one;
    /// if not, it was too soon for anything to have been done. What goes on for as long as it is there is only over.
    func lift(_ finger: Finger) {
        let tapped = tapped, held = held
        guard finger == self.finger else { return }
        isDown = false
        guard letGoOfTheButton() else { return }
        if let tapped { press(tapped) } else if held?.goesOn != true { answer(Reply(tooSoonFor: held)) }
    }
    /// It was taken off the glass, or slid off the button. Whatever it had begun is not done.
    func takeOff(_ finger: Finger) {
        guard finger == self.finger else { return }
        isDown = false
        letGoOfTheButton()
    }

    /// Whatever a finger had begun is not done, whichever it is.
    ///
    /// - Returns: whether there was anything.
    @discardableResult
    private func letGoOfTheButton() -> Bool {
        guard held != nil || tapped != nil else { return false }
        holdTask?.cancel()
        (holdTask, tapped, held) = (nil, nil, nil)
        hold(for: nil)
        return true
    }

    private func hold(for held: ContextualAction?) {
        heldFor = held
        engine?.write { $0.held = held }
    }

    /// The button. **What was on it goes with the press** — see
    /// `IslandEngine.Request`.
    func press(_ action: ContextualAction) {
        guard !refuses(action) else { return }
        switch action {
        case .take(let point):
            haptics.play(.done)
            ask(.take(point))
        case .buildFire:
            haptics.play(.heavy)
            ask(.build)
        case .putOut(let fire, _):
            haptics.play(.heavy)
            ask(.putOut(fire))
        case .takeBack:
            haptics.play(.done)
            ask(.takeBack)
        case .takeSpear:
            haptics.play(.done)
            ask(.takeSpear)
        case .takeMeat(let deer):
            haptics.play(.done)
            ask(.takeMeat(deer))
        case .takeWhole(let whole):
            haptics.play(.done)
            ask(.takeWhole(whole))
        case .feed(let fire, _):
            haptics.play(.done)
            ask(.feed(fire))
        case .roast(let fire, let food):
            haptics.play(.done)
            ask(.roast(fire, food))
        case .make(let tool):
            haptics.play(.heavy)
            ask(.make(tool))
        case .cutDown(let tree):
            haptics.play(.done)
            ask(.cutDown(tree))
        case .stop:
            haptics.play(.light)
            ask(.stop)
        case .lift(let log):
            haptics.play(.done)
            ask(.lift(log))
        case .putDown:
            haptics.play(.light)
            ask(.putDown)
        case .burn(let fire, _):
            haptics.play(.done)
            ask(.burn(fire))
        case .buildShelter:
            haptics.play(.heavy)
            ask(.buildShelter)
        case .placeLog(let shelter):
            haptics.play(.done)
            ask(.placeLog(shelter))
        case .takeLog(let shelter):
            haptics.play(.heavy)
            ask(.takeLog(shelter))
        case .buildRack:
            haptics.play(.heavy)
            ask(.buildRack)
        case .putIn(let rack, _):
            haptics.play(.done)
            ask(.putIn(rack))
        case .takeOut(let rack, let supply):
            haptics.play(.done)
            ask(.takeOut(rack, supply, isAll: false))
        case .takeLots(let rack, let supply):
            haptics.play(.heavy)
            ask(.takeOut(rack, supply, isAll: true))
        case .takeDown(let rack):
            haptics.play(.heavy)
            ask(.takeDown(rack))
        case .buildTrap:
            haptics.play(.heavy)
            ask(.buildTrap)
        case .takeFromTrap(let trap):
            haptics.play(.done)
            ask(.takeFromTrap(trap))
        case .takeTrapDown(let trap):
            haptics.play(.heavy)
            ask(.takeTrapDown(trap))
        case .sleep(let shelter):
            haptics.play(.done)
            ask(.sleep(shelter))
        case .getUp:
            haptics.play(.light)
            ask(.getUp)
        case .dig:
            haptics.play(.done)
            ask(.dig)
        case .level:
            haptics.play(.heavy)
            ask(.level)
        case .plant:
            haptics.play(.done)
            ask(.plant)
        case .uproot(let point):
            haptics.play(.heavy)
            ask(.take(point))
        case .fish:
            haptics.play(.done)
            ask(.fish)
        case .strike:
            haptics.play(.done)
            ask(.strike)
        case .haul:
            // Whoever has the screen read to them can press a button and not stay on it: once to pull, and once more to let go.
            if held == .haul { letGoOfTheButton() } else { count(.haul) }
        }
    }

    /// Whether it cannot be done now, and if so, it is said why.
    private func refuses(_ action: ContextualAction) -> Bool {
        guard let why = whyNot(action) else { return false }
        haptics.play(.light)
        answer(why)
        return true
    }
    private func whyNot(_ action: ContextualAction) -> Reply? {
        switch action {
        case .sleep: if let awake = island.awake { return .awake(awake) }
        case .level: if let why = island.notLevelled { return .level(why) }
        case .putIn(_, let load): if load == .none { return .full }
        case .takeOut(_, let supply), .takeLots(_, let supply): if !PackRules.hasRoom(for: supply, beside: island.carried) { return .noRoom }
        default: break
        }
        return Reply.Missing(for: action.price, of: island.carried).map(Reply.missing)
    }

    private func answer(_ reply: Reply) {
        replyTask?.cancel()
        self.reply = reply
        replyTask = Task { [weak self] in
            await self?.wait(2)
            guard !Task.isCancelled else { return }
            self?.reply = nil
        }
    }

    private func showThePack() {
        packTask?.cancel()
        hasMore = true
        packTask = Task { [weak self] in
            await self?.wait(2.4)
            guard !Task.isCancelled else { return }
            self?.hasMore = false
        }
    }

    // MARK: - Going out, and coming round

    /// The eyes are shut. Everything the island does about it happens now, where
    /// it cannot be seen.
    func wake() {
        look = (look.heading, FollowCamera.restingPitch)
        send(isLooking: false)
        ask(.wake)
        isComingRound = true
        listenToHeart()
    }

    /// And open again.
    func cameRound() {
        isOut = false
        isComingRound = false
        say(.morning)
    }

    // MARK: - Being told things

    func putCardAway() {
        guard let card else { return }
        // Learned HERE and never when it appears: a lesson that was shown and
        // not put away may not have been seen at all (Moonshot M38).
        settings.learned.insert(card)
        tap()
        self.card = nil
    }

    func forgetLessons() {
        settings.learned = []
        practice = Practice()
        tap(.done)
        nextHint(after: 1)
    }

    private func note(_ stick: SIMD2<Double>) {
        let now = Date()
        if let last = pushed {
            let spent = min(now.timeIntervalSince(last.since), 0.5), length = (last.stick * last.stick).sum().squareRoot()
            if length >= ThumbStick.running { practice.ran += spent } else if length > 0 { practice.walked += spent }
        }
        pushed = stick == .zero ? nil : (stick, now)
        learn()
    }

    private func learn() {
        guard phase == .playing else { return }
        let new = LessonRules.newlyLearned(practice, learned: settings.learned)
        guard !new.isEmpty else { return }
        settings.learned.formUnion(new)
        if let shown = hint, settings.learned.contains(shown) {
            hint = nil
            nextHint(after: 1.6)
        }
    }

    private func nextHint(after seconds: Double) {
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            await self?.wait(seconds)
            guard let self, !Task.isCancelled, phase == .playing else { return }
            hint = LessonRules.hint(learned: settings.learned, practice: practice)
            // A thumb held perfectly still says nothing, and is walking all the
            // same.
            while hint != nil, !Task.isCancelled {
                await wait(0.3)
                if let pushed, !Task.isCancelled { note(pushed.stick) }
            }
        }
    }

    /// So many seconds of the game, and not of a menu lying over it: what is said
    /// must not be over before there was anybody to read it.
    private func wait(_ seconds: Double) async {
        var left = seconds
        while left > 0, !Task.isCancelled {
            let part = min(left, 0.1)
            try? await Task.sleep(for: .seconds(part * pace))
            if isRunning { left -= part }
        }
    }

    private func say(_ moment: Moment) {
        momentTask?.cancel()
        self.moment = moment
        momentTask = Task { [weak self] in
            await self?.wait(4.6)
            guard !Task.isCancelled else { return }
            self?.moment = nil
        }
    }

    private func show(_ gift: Gift) {
        giftTask?.cancel()
        self.gift = gift
        haptics.play(.light)
        giftTask = Task { [weak self] in
            await self?.wait(5)
            guard !Task.isCancelled else { return }
            self?.gift = nil
        }
    }

    var isHeartFelt: Bool { heartTask != nil }

    /// Near the end it can be felt, and heard. Going out, it is the last thing to
    /// go: two beats more, further and further apart, and then none.
    private func listenToHeart() {
        guard phase == .playing, !isComingRound, NeedSignalRules.sight(island.needs).swimming > 0 else {
            heartTask?.cancel()
            heartTask = nil
            return
        }
        guard heartTask == nil, !isOut else { return }
        heartTask = Task { [weak self, pace] in
            var rest = 1.05, left = 2
            while !Task.isCancelled, left > 0 {
                guard let self else { return }
                if isOut { (left, rest) = (left - 1, rest * 1.5) }
                if isRunning {
                    beat(.heartOne)
                    try? await Task.sleep(for: .seconds(0.19 * pace))
                    // Better in between, and there is no more of it to hear.
                    guard !Task.isCancelled else { return }
                    beat(.heartTwo)
                }
                try? await Task.sleep(for: .seconds(rest * pace))
            }
            if !Task.isCancelled { self?.heartTask = nil }
        }
    }

    private func beat(_ half: Noise) {
        haptics.play(.beat)
        sound?.play(half)
    }

    private func passOn() {
        let look = look, framesPerSecond = settings.picture.framesPerSecond, isStill = isStill
        engine?.write {
            $0.heading = look.heading
            $0.pitch = look.pitch
            $0.framesPerSecond = framesPerSecond
            $0.isStill = isStill
        }
    }

    #if DEBUG
    /// Goes straight to whatever screen a script wants a picture of.
    private func rehearse() {
        guard Stage.current != nil, !isRehearsing else { return }
        isRehearsing = true
        Task { [weak self] in
            // A pose at a time, for as long as the script goes on.
            var shown = 0
            while let self, let stage = Stage.current {
                if stage.number != shown, island.isDrawn {
                    shown = stage.number
                    show(stage)
                    Task { await share(stage) }
                    Task { await press(for: stage) }
                    await fish(for: stage)
                    // Long enough for whatever it brought up to have faded in.
                    try? await Task.sleep(for: .seconds(stage["wait"] ?? (phase == .title ? 2.6 : 1.1)))
                    Stage.sayReady()
                }
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    /// A finger on one of the buttons, once the island has said what there is on them: `press tap`, `press hold`, or `press wood` for the sticks on a rack.
    private func press(for stage: Stage) async {
        guard let what = stage.word("press") else { return }
        try? await Task.sleep(for: .seconds(0.7))
        let offer = Supply(rawValue: what).flatMap { island.shelf[$0] } ?? island.offer
        (what == "hold" ? offer.hold : offer.main).map(press)
    }

    /// A whole catch, as far as a picture needs it: the same button and the same finger, and somebody who never makes a mistake unless the picture is of one.
    private func fish(for stage: Stage) async {
        guard let there = stage.word("line") else { return }
        func until(_ isThere: (IslandReport) -> Bool) async { while !isThere(island) { try? await Task.sleep(for: .milliseconds(15)) } }
        await until { $0.offer.tap == .fish }
        press(.fish)
        await until { $0.line.state == .waits(isUnder: false) }
        guard there != "waits" else { return }
        await until { $0.line.state == .waits(isUnder: true) }
        guard there != "bites" else { return }
        var finger: Finger? = lean(on: island.offer)
        while island.line.catches == 0 {
            try? await Task.sleep(for: .milliseconds(15))
            guard case .fights(let isDashing, let note) = island.line.state else { continue }
            if there == "pulls", !isDashing, note == nil { return }
            if there == "dashes", isDashing, finger == nil { return }
            if there == "strains" ? note == .letGo : there == "slackens" && note == .hold { return }
            let isToPull = there == "strains" || (there != "slackens" && !isDashing)
            if isToPull, finger == nil { finger = lean(on: island.offer) } else if !isToPull, let down = finger { lift(down); finger = nil }
        }
    }

    /// What they do on the page about sharing.
    private func share(_ stage: Stage) async {
        if let name = stage.word("name") { sharing.name = name }
        if stage["invite"] == 1 { _ = await sharing.invite() }
        if stage["link"] == 1, let link = PretendAccount.staged()?.server.all({ $0.values.compactMap(\.link).first }).flatMap(URL.init) { await sharing.look(at: link) }
        if stage["join"] == 1 { await join() }
        if stage["end"] == 1 { await sharing.end() }
    }

    private func show(_ stage: Stage) {
        let screen = stage.word("screen") ?? "play"
        if let left = stage["left"] { settings.isLeftHanded = left == 1 }
        pages = []
        card = nil
        hint = nil
        moment = nil
        reply = nil
        isOut = false
        hintTask?.cancel()
        momentTask?.cancel()
        switch screen {
        case "title", "choose", "titlesettings", "titlecredits", "titlelicences", "sharing":
            phase = screen == "choose" ? .choosing : .title
            frame(screen == "choose" ? .portrait : .title, over: 0)
            if screen == "titlesettings" { pages = [.settings] }
            if screen == "sharing" { pages = [.sharing] }
            if screen == "titlecredits" { pages = [.settings, .credits] }
            if screen == "titlelicences" { pages = [.settings, .credits, .licences] }
        case "bare":
            // On the way in there is nothing over the island at all.
            phase = .arriving
            frame(.title, over: 0)
        case "arrive":
            phase = .title
            frame(.title, over: 0)
            settings.who = settings.who ?? .woman
            arrive()
        default:
            phase = .playing
            frame(.follow, over: 0)
            switch screen {
            case "pause": pages = [.pause]
            case "settings": pages = [.pause, .settings]
            case "guide": pages = [.pause, .guide]
            case "credits": pages = [.pause, .settings, .credits]
            case "licences": pages = [.pause, .settings, .credits, .licences]
            case "water": card = .water
            case "food": card = .food
            case "warmth": card = .warmth
            case "fire": card = .fire
            case "axe": card = .axe
            case "spade": card = .spade
            case "rod": card = .rod
            case "fishing": card = .fishing
            case "shelter": card = .shelter
            case "rack": card = .rack
            case "trap": card = .trap
            case "out": isOut = true
            default: break
            }
            if let said = stage.word("reply") {
                reply = ["full": Reply.full, "lots": .lots, "noRoom": .noRoom][said] ?? Reply.Missing(rawValue: said).map(Reply.missing) ?? DiggingRules.NotLevelled(rawValue: said).map(Reply.level) ?? .hold
            }
            hint = stage.word("hint").flatMap(Lesson.init)
            moment = stage.word("moment").flatMap(Moment.init)
            gift = stage.word("gift").map { Gift(stage["much"] == 1 ? RackRules.room : Stock(wood: 3, meat: 2), others: [.init(author: "", name: $0, isHost: false, isHere: false, seenAt: Date())]) }
        }
    }
    #endif
}
