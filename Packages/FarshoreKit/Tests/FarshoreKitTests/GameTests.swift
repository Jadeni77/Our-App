import Foundation
import Testing
import UIKit
@testable import FarshoreKit

/// Waits for something that is on its way, and not for ever.
///
/// Counted in looks and not in seconds. Every test of the game shares one thread
/// with the others, some of which keep it for seconds at a time, and what is
/// being waited for gets no further in those than the waiting does.
@MainActor
func eventually(_ isSo: () -> Bool) async -> Bool {
    for _ in 0..<1200 {
        if isSo() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return isSo()
}

/// Where there is only one finger there is no need to say which.
@MainActor extension Game {
    func lift() { if let finger { lift(finger) } }
    func takeOff() { if let finger { takeOff(finger) } }
}

/// The game around the island, with no island: it is told what one would have
/// said, and asked what would be on the screen.
@MainActor
struct GameTests {
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")) }

    /// Everything that takes a while takes a fiftieth of it.
    private func game(who: Person.Who? = .woman, pace: Double = 0.02, sound: Recorder? = nil) -> Game {
        var settings = Settings.load(from: defaults)
        settings.who = who
        settings.save(to: defaults)
        return Game(islands: nil, defaults: defaults, pace: pace, sound: sound)
    }

    private func news(warmth: Double = 1, water: Double = 1, food: Double = 1, offer: Offer = .nothing, carried: Stock = .none, noRoomFor: Supply? = nil,
                      isFireLow: Bool = false, spade: Offer = .nothing, notLevelled: DiggingRules.NotLevelled? = nil, shelf: [Supply: Offer] = [:], gift: IslandReport.Gift? = nil, aim: IslandReport.Aim = .none, line: IslandReport.Line = .init(), hour: Double = 0.2,
                      day: Int = 0, isPlaying: Bool = true) -> IslandReport {
        IslandReport(needs: SurvivalState(warmth: warmth, water: water, food: food), offer: offer, carried: carried, noRoomFor: noRoomFor,
                     isFireLow: isFireLow, spade: spade, notLevelled: notLevelled, shelf: shelf, gift: gift, aim: aim, line: line, hour: hour, day: day, isPlaying: isPlaying, isDrawn: true)
    }

    private func playing(pace: Double = 0.02, sound: Recorder? = nil) -> Game {
        let game = game(pace: pace, sound: sound)
        game.hear(news(isPlaying: false))
        game.begin()
        game.hear(news(hour: 0))
        return game
    }

    // MARK: - Getting there

    @Test func theLoadingScreenStaysUntilThereIsAPicture() {
        let game = game()
        #expect(game.phase == .loading)
        game.hear(IslandReport())
        #expect(game.phase == .loading, "running, and nothing drawn yet")
        game.hear(news(isPlaying: false))
        #expect(game.phase == .title)
    }

    @Test func whoYouAreIsAskedOnce() {
        let first = game(who: nil)
        first.hear(news(isPlaying: false))
        first.begin()
        #expect(first.phase == .choosing)
        first.settings.who = .man
        first.choose()
        #expect(first.phase == .arriving)

        let second = Game(islands: nil, defaults: defaults)
        #expect(second.settings.who == .man)
        second.hear(news(isPlaying: false))
        second.begin()
        #expect(second.phase == .arriving)
    }

    /// The button is there and works from the frame it says so, and not before.
    @Test func itIsPlayedWhenTheIslandSaysSo() {
        let game = game()
        game.hear(news(isPlaying: false))
        game.begin()
        game.hear(news(hour: 0.8, isPlaying: false))
        #expect(game.phase == .arriving)
        game.hear(news(hour: 0))
        #expect(game.phase == .playing)
    }

    /// What the game is about is said once, and from then on the title goes on
    /// with the island instead of starting it.
    @Test func theFirstTimeIsTheFirstTimeOnly() {
        let first = game()
        first.hear(news(isPlaying: false))
        #expect(!first.hasPlayed)
        first.begin()
        #expect(!first.hasPlayed, "not until they are there")
        first.hear(news(hour: 0))
        #expect(first.moment == .first)
        #expect(first.hasPlayed)
        #expect(Game(islands: nil, defaults: defaults).hasPlayed)
        #expect(playing().moment == .morning)
    }

    // MARK: - Running out

    /// **It stops while it is being read.** A lesson you could die of while
    /// reading it would teach something else.
    @Test func aNeedRunningOutForTheFirstTimeStopsTheGame() {
        let game = playing()
        #expect(game.isRunning)
        game.hear(news(water: 0.2))
        #expect(game.card == .water)
        #expect(!game.isRunning)
        game.putCardAway()
        #expect(game.card == nil)
        #expect(game.isRunning)
        game.hear(news(water: 0.15))
        #expect(game.card == nil, "once")
    }

    /// The card on the screen is the card that is put away, whatever else has
    /// begun to run out behind it.
    @Test func aSecondNeedWaitsItsTurn() {
        let game = playing()
        game.hear(news(water: 0.2))
        game.hear(news(water: 0.2, food: 0.01))
        #expect(game.card == .water)
        game.putCardAway()
        #expect(game.settings.learned.contains(.water))
        #expect(!game.settings.learned.contains(.food))
        game.hear(news(water: 0.19, food: 0.01))
        #expect(game.card == .food)
    }

    /// **Shown is not taught.** The phone dies with the card up, and it has to be
    /// there again next time.
    @Test func aCardNobodyPutAwayComesBack() {
        let game = playing()
        game.hear(news(food: 0.2))
        #expect(game.card == .food)
        #expect(!Settings.load(from: defaults).learned.contains(.food))
        game.putCardAway()
        #expect(Settings.load(from: defaults).learned.contains(.food))
    }

    /// Whoever goes out with a card up wakes rested, and must not then be told
    /// that their mouth is dry.
    @Test func goingOutTakesTheCardWithIt() {
        let game = playing()
        game.hear(news(water: 0.2))
        game.hear(news(water: 0))
        #expect(game.isOut)
        #expect(game.card == nil)
        #expect(!game.settings.learned.contains(.water))
        game.hear(news(water: 0, food: 0.1))
        #expect(game.card == nil, "nothing is taught to somebody who is out")
        game.cameRound()
        #expect(!game.isOut)
        #expect(game.moment == .morning)
    }

    // MARK: - Moments

    @Test func theHoursAreAnnouncedAsTheyPass() {
        let game = playing()
        game.hear(news(hour: SessionClock.duskFraction - 0.01))
        game.hear(news(hour: SessionClock.duskFraction + 0.01))
        #expect(game.moment == .nightfall)
        game.hear(news(hour: 0.001, day: 1))
        #expect(game.moment == .survived)
    }

    // MARK: - Pages

    @Test func pagesLieOverEachOther() {
        let game = playing()
        game.pause()
        game.turn(to: .settings)
        game.open(.credits)
        game.open(.licences)
        #expect(game.pages == [.pause, .settings, .credits, .licences])
        game.back()
        game.back()
        #expect(game.pages == [.pause, .settings])
        game.turn(to: .guide)
        #expect(game.pages == [.pause, .guide], "beside the menu, and not on top of the last one")
        game.open(.guide)
        #expect(game.pages == [.pause, .guide], "a second press is not a second page")
        game.open(.credits)
        game.putSheetAway()
        #expect(game.pages == [.pause])
        game.resume()
        #expect(game.pages.isEmpty)
        game.back()
        #expect(game.pages.isEmpty)
    }

    /// Everything that covers the island stops it — but behind the title it is
    /// the picture, and a picture that freezes when you open the settings looks
    /// broken.
    @Test func theIslandStopsWhenItIsCoveredAndNotBehindTheTitle() {
        let game = game()
        game.hear(news(isPlaying: false))
        game.turn(to: .settings)
        #expect(game.isRunning)
        game.putSheetAway()
        game.begin()
        game.hear(news(hour: 0))
        game.pause()
        #expect(!game.isRunning)
        game.resume()
        #expect(game.isRunning)
    }

    /// A call that comes in on the title must not leave it paused, with no menu
    /// up to say so; and one that comes in during a blackout must not cover it.
    @Test func onlyAGameBeingPlayedCanBePaused() {
        let title = game()
        title.hear(news(isPlaying: false))
        title.pause()
        #expect(title.pages.isEmpty)
        let out = playing()
        out.hear(news(warmth: 0))
        out.pause()
        #expect(out.pages.isEmpty)
    }

    /// By way of the dark, and with nothing of the game left lying about.
    @Test func leavingGoesBackToTheTitle() async {
        let game = playing()
        game.pause()
        var wasPlaying = false
        let leaving = Task { await game.leave() }
        #expect(await eventually { wasPlaying = wasPlaying || game.phase == .playing; return game.isDark }, "it never gets dark")
        #expect(wasPlaying, "not until it cannot be seen")
        await leaving.value
        #expect(game.phase == .title)
        #expect(!game.isDark)
        #expect(game.pages.isEmpty)
        #expect(game.moment == nil && game.card == nil && game.hint == nil)
    }

    /// Play can be reached beside an open sheet, and what it starts is a game and
    /// not a game standing still behind the settings.
    @Test func playingPutsTheSettingsAway() {
        let game = game()
        game.hear(news(isPlaying: false))
        game.turn(to: .settings)
        game.begin()
        #expect(game.pages.isEmpty)
        game.hear(news(hour: 0))
        #expect(game.isRunning)

        let first = self.game(who: nil)
        first.hear(news(isPlaying: false))
        first.turn(to: .settings)
        first.begin()
        #expect(first.phase == .choosing)
        #expect(first.pages.isEmpty)
    }

    /// Paused in the very frame they went out in. The next session is somebody
    /// else's morning.
    @Test func leavingWhileOutIsNotStillBeingOutNextTime() async {
        let game = playing()
        game.pause()
        game.hear(news(water: 0))
        #expect(game.isOut)
        await game.leave()
        #expect(!game.isOut)
    }

    // MARK: - The phone

    /// The phone rings. Whoever answers it must not find they have starved.
    @Test func aCallPausesTheGame() {
        let game = playing(), center = NotificationCenter()
        game.heed(center)
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        #expect(game.pages == [.pause])
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        #expect(game.pages == [.pause], "and it is they who say when to go on")
    }

    /// It rings while the camera is still on its way. The day must not begin
    /// without them, and need not wait if they are back in time.
    @Test func aCallOnTheWayInPausesTheGameOnceItBegins() {
        for isBack in [false, true] {
            let game = game(), center = NotificationCenter()
            game.heed(center)
            game.hear(news(isPlaying: false))
            game.begin()
            center.post(name: UIApplication.willResignActiveNotification, object: nil)
            #expect(game.pages.isEmpty, "there is nothing to pause yet")
            if isBack { center.post(name: UIApplication.didBecomeActiveNotification, object: nil) }
            game.hear(news(hour: 0))
            #expect(game.phase == .playing)
            #expect(game.pages == (isBack ? [] : [.pause]))
        }
    }

    /// Sitting by a fire until morning needs no touch at all, and the phone must
    /// not take that for nobody being there.
    @Test func theScreenStaysOnForAsLongAsItIsPlayed() {
        let game = playing()
        #expect(game.isKeptAwake)
        game.pause()
        #expect(!game.isKeptAwake, "left on a table, paused")
        game.resume()
        #expect(game.isKeptAwake)
        game.hear(news(water: 0))
        #expect(!game.isKeptAwake, "nobody has answered")
        let title = self.game()
        title.hear(news(isPlaying: false))
        #expect(!title.isKeptAwake)
    }

    // MARK: - The heart

    @Test func theHeartIsFeltOnlyNearTheEndAndOnlyInTheGame() async {
        let game = playing()
        game.settings.learned = Set(Lesson.allCases)
        game.hear(news(water: 0.5))
        #expect(!game.isHeartFelt)
        game.hear(news(water: NeedSignalRules.faint / 2))
        #expect(game.isHeartFelt)
        game.pause()
        await game.leave()
        #expect(!game.isHeartFelt, "on the title")
    }

    /// Both halves of it, one after the other, and as well with the vibration
    /// turned off as on.
    @Test func theHeartIsHeardToo() async {
        let sound = Recorder(), game = playing(sound: sound)
        game.settings.learned = Set(Lesson.allCases)
        game.settings.hasHaptics = false
        sound.rewind()
        game.hear(news(water: NeedSignalRules.faint / 2))
        #expect(await eventually { sound.noises.count >= 6 })
        #expect(Array(sound.noises.prefix(6)) == [.heartOne, .heartTwo, .heartOne, .heartTwo, .heartOne, .heartTwo])
        game.pause()
        try? await Task.sleep(for: .milliseconds(60))
        sound.rewind()
        try? await Task.sleep(for: .milliseconds(120))
        #expect(!sound.noises.contains(.heartOne), "it stands still with everything else")
    }

    /// Going out, it is the last thing to go: two beats more, further apart than
    /// they were, and then none.
    @Test func goingOutTheHeartStopsLast() async throws {
        let pace = 0.1, sound = Recorder(), game = playing(pace: pace, sound: sound)
        game.settings.learned = Set(Lesson.allCases)
        game.hear(news(water: NeedSignalRules.faint / 2))
        #expect(await eventually { sound.noises.contains(.heartTwo) })
        sound.rewind()
        game.hear(news(water: 0))
        #expect(game.isOut)
        #expect(await eventually { !game.isHeartFelt })
        let beats = sound.times(of: .heartOne)
        try #require(beats.count == 2)
        // It was one and a quarter seconds. A wait is never shorter than it was
        // meant to be, however busy everybody is, and that is all that can be asked.
        let between: Duration = beats[1] - beats[0], least: Duration = .seconds(1.6 * pace)
        #expect(between > least)
        #expect(sound.noises.last == .heartTwo)
        sound.rewind()
        try? await Task.sleep(for: .milliseconds(120))
        #expect(sound.noises.isEmpty)
    }

    /// Better again between the two halves of a beat, there is no second half. It
    /// would come at once, on top of the first.
    @Test func gettingBetterStopsTheHeartWhereItIs() async {
        let sound = Recorder(), game = playing(pace: 0.5, sound: sound)
        game.settings.learned = Set(Lesson.allCases)
        game.hear(news(water: NeedSignalRules.faint / 2))
        #expect(await eventually { sound.noises.last == .heartOne })
        game.hear(news(water: 1))
        #expect(!game.isHeartFelt)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(sound.noises.last == .heartOne)
    }

    /// Come round before it has stopped, it does not go on into the morning.
    @Test func theHeartIsNotHeardInTheMorning() async {
        let sound = Recorder(), game = playing(sound: sound)
        game.settings.learned = Set(Lesson.allCases)
        game.hear(news(water: NeedSignalRules.faint / 2))
        game.hear(news(water: 0))
        game.wake()
        #expect(!game.isHeartFelt, "before there is any news of the morning")
        game.hear(news(hour: 0))
        #expect(!game.isHeartFelt)
        game.cameRound()
        #expect(!game.isHeartFelt)
    }

    // MARK: - What is heard

    /// The game as the app opens it, and not as a test does.
    @Test func theGameHasItsSound() {
        #expect(FarshoreRootView.game().sound is Soundscape)
    }

    /// Where it was left the last time, from the first title on.
    @Test func theSliderInTheSettingsIsTheVolume() {
        let sound = Recorder(), game = game(sound: sound)
        #expect(sound.volume == game.settings.volume)
        game.settings.volume = 0.3
        #expect(sound.volume == 0.3)
        let next = Recorder(), again = self.game(sound: next)
        #expect(again.settings.volume == 0.3 && next.volume == 0.3)
    }

    /// Whatever lies over the island lies over the sound of it. Not the settings,
    /// because one of them is how loud it is.
    @Test func whatCoversTheIslandMufflesIt() {
        let sound = Recorder(), game = game(sound: sound)
        #expect(sound.cover == .shut, "there is no island yet")
        game.hear(news(isPlaying: false))
        #expect(sound.cover == .open)
        game.turn(to: .settings)
        #expect(sound.cover == .open)
        game.begin()
        game.hear(news(hour: 0))
        #expect(sound.cover == .open)
        game.pause()
        #expect(sound.cover == .muffled)
        game.turn(to: .settings)
        #expect(sound.cover == .open)
        game.open(.credits)
        #expect(sound.cover == .muffled)
        game.back()
        #expect(sound.cover == .open)
        game.turn(to: .guide)
        #expect(sound.cover == .muffled)
        game.resume()
        #expect(sound.cover == .open)
        game.hear(news(water: 0.2))
        #expect(game.card == .water && sound.cover == .muffled)
        game.putCardAway()
        #expect(sound.cover == .open)
    }

    /// It is all gone before the eyes are shut, and back before they are open.
    @Test func hearingIsTheFirstThingToComeBack() {
        let sound = Recorder(), game = playing(sound: sound)
        game.hear(news(water: 0))
        #expect(game.isOut && sound.cover == .shut)
        game.wake()
        #expect(game.isOut && sound.cover == .open)
        game.hear(news(hour: 0))
        game.cameRound()
        #expect(sound.cover == .open)
        game.hear(news(water: 0))
        #expect(sound.cover == .shut, "and the next time")
    }

    /// Everything that is pressed on a menu, once each. What is done on the island
    /// has sounds of its own.
    @Test func aPressOnAMenuIsHeard() async {
        let sound = Recorder(), game = game(sound: sound)
        game.hear(news(isPlaying: false))
        func taps(_ press: () -> Void) -> Int {
            sound.rewind()
            press()
            return sound.noises.filter { $0 == .tap }.count
        }
        #expect(taps { game.turn(to: .settings) } == 1)
        #expect(taps { game.open(.credits) } == 1)
        #expect(taps { game.back() } == 1)
        #expect(taps { game.putSheetAway() } == 1)
        #expect(taps { game.begin() } == 1)
        game.hear(news(hour: 0))
        #expect(taps { game.pause() } == 0, "the phone does that as well")
        #expect(taps { game.resume() } == 1)
        game.hear(news(water: 0.2))
        #expect(taps { game.putCardAway() } == 1)
        #expect(taps { game.forgetLessons() } == 1)
        #expect(taps { game.press(.buildFire) } == 0)
        #expect(taps { game.lean(on: Offer(hold: .buildFire)) } == 0)
        game.takeOff()
        sound.rewind()
        await game.leave()
        #expect(sound.noises == [.tap])

        // The first time there is a page in between, with a button of its own.
        let first = self.game(who: nil, sound: sound)
        first.hear(news(isPlaying: false))
        #expect(taps { first.begin() } == 1)
        #expect(first.phase == .choosing)
        #expect(taps { first.choose() } == 1)
        #expect(first.phase == .arriving)
    }

    // MARK: - The button

    private nonisolated static let fire = UUID()
    /// What there is to do at a fire that burns: a stick on it, or an end to it.
    private static let atAFire = Offer(tap: .feed(fire, isOut: false), hold: .putOut(fire, isOut: false))
    private static let plenty = Stock(wood: 8, stone: 8)

    /// The game with that on its button, and everything it goes on to ask of the island.
    private func standing(at offer: Offer, with carried: Stock = plenty, pace: Double = 0.02) -> (game: Game, asked: Asked) {
        let game = playing(pace: pace), asked = Asked()
        game.settings.learned = Set(Lesson.allCases)
        game.ask = { asked.all.append($0) }
        game.hear(news(offer: offer, carried: carried, hour: 0))
        return (game, asked)
    }
    private final class Asked { var all: [IslandEngine.Request] = [] }

    /// A finger on a fire has to mean it.
    @Test func aFireIsHeldForAndNotTapped() async {
        let (game, asked) = standing(at: Offer(hold: .buildFire))
        game.lean(on: Offer(hold: .buildFire))
        #expect(game.isHolding)
        game.lift()
        #expect(!game.isHolding)
        #expect(game.reply == .hold, "let go too soon, and told so")
        #expect(asked.all.isEmpty)
        #expect(await eventually { game.reply == nil }, "it goes on saying it")

        game.lean(on: Offer(hold: .buildFire))
        #expect(await eventually { !game.isHolding })
        #expect(asked.all == [.build])
        game.lift()
        #expect(game.reply == nil && asked.all == [.build], "it was held for long enough")
    }

    /// What is taken is taken as the finger comes down, and not when it leaves.
    @Test func whatIsTakenIsTakenAtOnce() {
        let (game, asked) = standing(at: Offer(tap: .takeBack))
        game.lean(on: Offer(tap: .takeBack))
        #expect(asked.all == [.takeBack])
        #expect(!game.isHolding)
        game.lift()
        #expect(asked.all == [.takeBack], "once")
        #expect(game.reply == nil)
    }

    /// At a fire a tap puts a stick on it. It can only be known to have been one when the
    /// finger leaves, and until then nothing on the screen says otherwise.
    @Test func aTapAtAFirePutsAStickOnIt() async {
        // Slowly, so that a finger can be there for a moment on any machine.
        let (game, asked) = standing(at: Self.atAFire, pace: 10)
        game.lean(on: Self.atAFire)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(asked.all.isEmpty && !game.isHolding)
        game.lift()
        #expect(asked.all == [.feed(Self.fire)])
        #expect(!game.isHolding && game.reply == nil)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(asked.all.count == 1)
        // Longer than anybody taps, and no longer than anybody waits.
        #expect((0.25...0.4).contains(Game.tapping))
    }

    /// An axe is made with a tap, a tree is cut down with one, and with one they stop. Beside a tree
    /// there is still room for a fire, and for that one has to hold.
    @Test func oneTapIsEnoughForAnAxeAndForATree() async {
        for (tap, asks) in [(ContextualAction.make(.axe), IslandEngine.Request.make(.axe)), (.make(.spade), .make(.spade)), (.cutDown(7), .cutDown(7)), (.stop, .stop)] {
            let offer = Offer(tap: tap, hold: tap == .stop ? nil : .buildFire), (game, asked) = standing(at: offer, pace: 10)
            game.lean(on: offer)
            #expect(asked.all.isEmpty == (offer.hold != nil), "\(tap)")
            game.lift()
            #expect(asked.all == [asks] && game.reply == nil)
        }
        let offer = Offer(tap: .cutDown(7), hold: .buildFire), (game, asked) = standing(at: offer)
        game.lean(on: offer)
        #expect(await eventually { asked.all == [.build] })
    }

    /// Whatever they do with a log, it is what was on the button. With one on their shoulder they can put it
    /// down or begin a shelter with it, and only one of the two is for whoever holds the button.
    @Test func whatIsOnTheButtonIsWhatTheIslandIsAskedFor() async {
        let id = UUID(), log = LogName(tree: 3, n: 1)
        let taps: [(ContextualAction, IslandEngine.Request)] = [(.lift(log), .lift(log)), (.putDown, .putDown), (.burn(id, isOut: false), .burn(id)), (.placeLog(id), .placeLog(id)),
                                                                     (.sleep(id), .sleep(id)), (.getUp, .getUp), (.make(.spear), .make(.spear)), (.takeSpear, .takeSpear),
                                                                     (.takeMeat(4), .takeMeat(4)), (.takeWhole(.crab(1)), .takeWhole(.crab(1))), (.takeWhole(.hare(1)), .takeWhole(.hare(1))),
                                                                     (.roast(id, .meat), .roast(id, .meat)), (.roast(id, .root), .roast(id, .root)), (.plant, .plant), (.fish, .fish), (.strike, .strike),
                                                                     (.putIn(id, Stock(wood: 2)), .putIn(id)), (.takeOut(id, .meat), .takeOut(id, .meat, isAll: false))]
        for (tap, asks) in taps {
            for hold in [nil, ContextualAction.buildShelter] {
                let offer = Offer(tap: tap, hold: hold), (game, asked) = standing(at: offer, pace: 10)
                game.lean(on: offer)
                #expect(asked.all.isEmpty == (hold != nil || tap.waits), "\(tap)")
                game.lift()
                #expect(asked.all == [asks] && game.reply == nil, "\(tap)")
            }
        }
        // One that is not ripe comes out of the ground as every other one does, only not with a tap.
        let young = ForagePoint(id: -7, x: 0, z: 0, kind: .crop(isRipe: false))
        for (hold, asks) in [(ContextualAction.buildShelter, IslandEngine.Request.buildShelter), (.takeLog(id), .takeLog(id)), (.uproot(young), .take(young)),
                             (.buildRack, .buildRack), (.takeDown(id), .takeDown(id)), (.takeLots(id, .meat), .takeOut(id, .meat, isAll: true))] {
            for tap in [nil, ContextualAction.putDown] {
                let offer = Offer(tap: tap, hold: hold), (game, asked) = standing(at: offer)
                game.lean(on: offer)
                #expect(asked.all.isEmpty, "\(hold)")
                #expect(await eventually { asked.all == [asks] }, "\(hold)")
            }
        }
    }

    /// **As long as they walk with a log there is only a tap on the button**, and there is more on it as soon as they have stopped. Whoever has a finger
    /// on it by then has not put the log down with that: it is held for a shelter, and only if it leaves again was it a tap.
    @Test(arguments: [(ContextualAction.putDown, IslandEngine.Request.putDown), (.burn(Self.fire, isOut: false), .burn(Self.fire))])
    func whoPressesAMomentTooSoonMayStillHold(tap: ContextualAction, asks: IslandEngine.Request) async {
        let walking = Offer(tap: tap), stopped = Offer(tap: tap, hold: .buildShelter)
        let (game, asked) = standing(at: walking)
        game.lean(on: walking)
        #expect(asked.all.isEmpty && !game.isHolding)
        game.hear(news(offer: stopped))
        #expect(await eventually { !asked.all.isEmpty })
        #expect(asked.all == [.buildShelter])
        game.lift()
        #expect(asked.all == [.buildShelter] && game.reply == nil)

        for offer in [walking, stopped] {
            let (game, asked) = standing(at: walking, pace: 5000)
            game.lean(on: walking)
            game.hear(news(offer: offer))
            #expect(asked.all.isEmpty)
            game.lift()
            #expect(asked.all == [asks] && game.reply == nil)
        }
        // By then there is another button, and that is not the one that they have pressed.
        let (last, after) = standing(at: walking)
        last.lean(on: walking)
        last.hear(news(offer: Offer(tap: .placeLog(Self.fire), hold: .buildShelter)))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(!last.isHolding && after.all.isEmpty)
        last.lift()
        #expect(after.all == [asks])
    }

    /// They walk off with a finger on it, and what it was held for is not there any more. The button has something else to say at once.
    @Test func whatIsNotThereAnyMoreIsNotHeld() async {
        for after in [Offer.nothing, Offer(tap: .putDown), Offer(hold: .takeLog(UUID()))] {
            let (game, asked) = standing(at: Offer(hold: .buildFire), pace: 5000)
            game.lean(on: Offer(hold: .buildFire))
            #expect(game.isHolding)
            game.hear(news(offer: after, carried: Self.plenty))
            #expect(!game.isHolding, "\(after)")
            game.lift()
            #expect(asked.all.isEmpty && game.reply == nil)
        }
        // It could have been a tap still, and what that does is there.
        let (game, asked) = standing(at: Self.atAFire, pace: 5000)
        game.lean(on: Self.atAFire)
        game.hear(news(offer: Offer(tap: Self.atAFire.tap), carried: Self.plenty))
        #expect(asked.all.isEmpty)
        game.lift()
        #expect(asked.all == [.feed(Self.fire)])
    }

    // MARK: - Asleep

    /// Whoever would only lie awake is told why, and stays where they are.
    @Test(arguments: SleepRules.Awake.allCases) func whoeverWouldLieAwakeIsToldWhy(why: SleepRules.Awake) async {
        let id = UUID()
        for hold in [nil, ContextualAction.takeLog(id)] {
            let offer = Offer(tap: .sleep(id), hold: hold), (game, asked) = standing(at: offer, pace: 10)
            var island = game.island
            island.awake = why
            game.hear(island)
            game.lean(on: offer)
            game.lift()
            #expect(game.reply == .awake(why) && asked.all.isEmpty)
            island.awake = nil
            game.hear(island)
            game.lean(on: offer)
            game.lift()
            #expect(asked.all == [.sleep(id)])
        }
    }

    /// Taking a log out of it is possible at any hour, whatever keeps them awake.
    @Test func aLogComesOutOfItAtAnyHour() async {
        let id = UUID(), offer = Offer(tap: .sleep(id), hold: .takeLog(id)), (game, asked) = standing(at: offer)
        var island = game.island
        island.awake = .early
        game.hear(island)
        game.lean(on: offer)
        #expect(await eventually { asked.all == [.takeLog(id)] })
    }

    /// **Whoever sleeps hears little of the island**, and all of it again when they are up.
    @Test func sleepMufflesTheIsland() {
        let sound = Recorder(), game = playing(sound: sound)
        var island = news(hour: 0.75)
        game.hear(island)
        #expect(sound.cover == .open)
        island.isAsleep = true
        game.hear(island)
        #expect(sound.cover == .muffled)
        island.isAsleep = false
        game.hear(island)
        #expect(sound.cover == .open)
    }

    /// Whoever leaves in the middle of the night is not asleep on the title.
    @Test func nobodySleepsOnTheTitle() async {
        let sound = Recorder(), game = playing(sound: sound)
        var island = news(hour: 0.8)
        island.isAsleep = true
        game.hear(island)
        #expect(sound.cover == .muffled)
        await game.leave()
        #expect(game.phase == .title && sound.cover == .open)
    }

    /// Nobody is told in their sleep that it gets dark, and nothing is to be read then. But that a night is behind them is said, and what has woken them.
    @Test func nothingIsSaidInTheirSleep() {
        let game = playing()
        var island = news(hour: 0.62)
        game.hear(island)
        #expect(game.moment == .lowSun)
        island.isAsleep = true
        island.hour = 0.73
        game.hear(island)
        #expect(game.moment != .nightfall)
        island.needs = SurvivalState(warmth: 0.2, water: 1, food: 1)
        game.hear(island)
        #expect(game.card == nil)
        island.wokenBy = .warmth
        game.hear(island)
        #expect(game.moment == .woken(by: .warmth))
        (island.day, island.hour) = (1, 0)
        game.hear(island)
        #expect(game.moment == .survived)
        (island.isAsleep, island.wokenBy, island.isDim) = (false, nil, true)
        game.hear(island)
        #expect(game.card == nil, "their eyes are not open yet")
        island.isDim = false
        game.hear(island)
        #expect(game.card == .warmth, "and now there is time for it")
    }

    /// Each of them once, and nothing else that the island has to say.
    @Test func aBlowIsFeltAndSoIsAnythingHeavyThatLands() {
        func felt(_ before: (Int, Int), _ now: (Int, Int)) -> [Haptics.Tap] {
            Haptics.felt(from: IslandReport(strokes: before.0, falls: before.1), to: IslandReport(carried: .one(.wood), strokes: now.0, falls: now.1))
        }
        #expect(felt((2, 0), (3, 0)) == [.strike])
        #expect(felt((8, 0), (8, 1)) == [.crash])
        #expect(felt((8, 1), (8, 1)).isEmpty)
        #expect(felt((8, 1), (0, 0)).isEmpty, "another island")
        // A log that they let go of, on the ground or on a fire.
        #expect(Haptics.felt(from: IslandReport(falls: 1, thuds: 1), to: IslandReport(falls: 1, thuds: 2)) == [.heavy])
        #expect(Haptics.felt(from: IslandReport(hits: 1), to: IslandReport(hits: 2)) == [.heavy], "their spear has hit a deer")
        #expect(Haptics.felt(from: IslandReport(digs: 1), to: IslandReport(digs: 2)) == [.strike], "their spade is in the ground")
    }

    /// And leaning on it puts the fire out. The stick stays in their hand.
    @Test func holdingAtAFirePutsItOut() async {
        let (game, asked) = standing(at: Self.atAFire)
        game.lean(on: Self.atAFire)
        #expect(await eventually { game.isHolding }, "it never begins to count")
        #expect(asked.all.isEmpty)
        #expect(await eventually { !game.isHolding })
        #expect(asked.all == [.putOut(Self.fire)])
        game.lift()
        #expect(asked.all == [.putOut(Self.fire)])
    }

    /// Once the ring has begun to go round, letting go is a change of mind. It is neither
    /// what the ring was about nor what a tap would have been.
    @Test func lettingGoOfARingDoesNothing() async {
        let (game, asked) = standing(at: Self.atAFire, pace: 0.4)
        game.lean(on: Self.atAFire)
        #expect(await eventually { game.isHolding })
        game.lift()
        #expect(!game.isHolding && game.reply == .hold)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(asked.all.isEmpty)
    }

    // MARK: - Their rod

    private static let waiting = Offer(tap: .strike), withAFish = Offer(hold: .haul)

    /// **They pull for as long as there is a finger on it**, and not once it has been there for long enough. Letting go is half of it, and nobody is told that it was too soon.
    @Test func aFishIsPulledInForAsLongAsTheyHold() async {
        let (game, asked) = standing(at: Self.withAFish), (other, built) = standing(at: Offer(hold: .buildFire))
        for n in 1...2 {
            game.lean(on: Self.withAFish)
            #expect(game.heldFor == .haul && game.isHolding(Self.withAFish))
            // Somebody else who has held for a fire since then has held for long enough by now, and so would they have.
            other.lean(on: Offer(hold: .buildFire))
            let isBuilt = await eventually { built.all.count == n }
            #expect(isBuilt && game.heldFor == .haul && asked.all.isEmpty)
            other.lift()
            game.lift()
            #expect(!game.isHolding && game.reply == nil && asked.all.isEmpty)
        }
        // It is out of the water, or off. The finger is still there, and has nothing to hold.
        game.lean(on: Self.withAFish)
        game.hear(news(offer: .nothing))
        #expect(!game.isHolding)
        game.hear(news(offer: Offer(tap: .fish)))
        game.lift()
        #expect(asked.all.isEmpty && game.reply == nil)
    }

    /// **The finger that has pulled up the rod goes on and pulls the fish in.** Nobody has to take it off for that and put it there again, with a fish on the hook.
    @Test func whoeverPullsUpGoesOnPulling() {
        let (game, asked) = standing(at: Self.waiting)
        game.lean(on: Self.waiting)
        #expect(asked.all == [.strike] && !game.isHolding)
        game.hear(news(offer: Self.withAFish))
        #expect(game.heldFor == .haul && asked.all == [.strike])
        game.lift()
        #expect(!game.isHolding && game.reply == nil)
        // It is theirs to press again, and does not go on by itself.
        game.hear(news(offer: Self.withAFish, carried: .one(.wood)))
        #expect(!game.isHolding && asked.all == [.strike])
    }

    /// A finger that is not there any more pulls at nothing, whether it has left, slid off, or a call has come in.
    @Test func whoeverHasLetGoBeforeThatDoesNotPull() {
        for n in 0..<3 {
            let (game, asked) = standing(at: Self.waiting)
            game.lean(on: Self.waiting)
            if n == 0 { game.lift() } else if n == 1 { game.takeOff() } else { game.pause() }
            game.resume()
            game.hear(news(offer: Self.withAFish))
            #expect(!game.isHolding && asked.all == [.strike], "\(n)")
        }
    }

    /// Whoever has the screen read to them presses a button and cannot stay on it. The first press pulls, and the next one lets go.
    @Test func whoeverCannotHoldPressesTwice() {
        let (game, asked) = standing(at: Self.withAFish)
        game.press(.haul)
        #expect(game.heldFor == .haul)
        game.hear(news(offer: Self.withAFish, carried: .one(.wood)))
        #expect(game.heldFor == .haul)
        game.press(.haul)
        #expect(!game.isHolding && asked.all.isEmpty)
        game.press(.haul)
        game.hear(news(offer: .nothing))
        #expect(!game.isHolding)
    }

    /// Everything that the cord does in their hands is felt, each of it once.
    @Test func whatIsOnTheLineIsFelt() {
        func felt(_ change: (inout IslandReport.Line) -> Void) -> [Haptics.Tap] {
            let before = IslandReport.Line(state: .waits(isUnder: false), casts: 2, nibbles: 3, bites: 2, dashes: 1, losses: 1, catches: 1)
            var now = before
            change(&now)
            return Haptics.felt(from: IslandReport(line: before), to: IslandReport(line: now))
        }
        #expect(felt { $0.nibbles += 1 } == [.light] && felt { $0.bites += 1 } == [.heavy] && felt { $0.dashes += 1 } == [.tremble])
        #expect(felt { $0.losses += 1 } == [.strike] && felt { $0.catches += 1 } == [.heavy])
        #expect(felt { _ in }.isEmpty && felt { $0.state = .isIdle }.isEmpty)
        #expect(felt { $0 = .init() }.isEmpty, "another island")
    }

    /// The phone rings with a finger on the button, and nothing must be built by
    /// a hand that is answering it.
    @Test func pausingLetsGoOfTheButton() {
        for offer in [Offer(hold: .buildFire), Self.atAFire, Self.withAFish] {
            let (game, asked) = standing(at: offer)
            game.lean(on: offer)
            game.pause()
            #expect(!game.isHolding)
            game.lift()
            #expect(asked.all.isEmpty && game.reply == nil)
        }
    }

    /// Four sticks and five stones, or there is no fire. It says at once what there is too
    /// little of, and not after a second of holding.
    @Test func whatCannotBePaidForIsRefusedAndSaysWhy() async {
        for (carried, missing) in [(Stock.none, Game.Reply.Missing.both), (Stock(wood: 8, stone: 4), .stone), (Stock(wood: 3, stone: 8), .wood)] {
            let offer = Offer(hold: .buildFire), (game, asked) = standing(at: offer, with: carried)
            game.lean(on: offer)
            #expect(!game.isHolding, "with \(carried)")
            #expect(game.reply == .missing(missing), "with \(carried)")
            game.lift()
            #expect(game.reply == .missing(missing), "letting go is not what was wrong")
            #expect(asked.all.isEmpty)
            #expect(await eventually { game.reply == nil })
        }
        // Where a tap does something else, it is said as soon as it is no tap any more.
        let both = Offer(tap: .make(.axe), hold: .buildFire), (maker, asks) = standing(at: both, with: Tool.axe.price, pace: 0.2)
        maker.lean(on: both)
        #expect(await eventually { maker.reply != nil })
        #expect(maker.reply == .missing(.both) && !maker.isHolding && asks.all.isEmpty)
        // One of three ways to press it, and all of them ask the same.
        let (game, asked) = standing(at: Self.atAFire, with: Stock(stone: 8))
        game.lean(on: Self.atAFire)
        game.lift()
        #expect(game.reply == .missing(.wood) && asked.all.isEmpty)
        game.press(.buildFire)
        #expect(game.reply == .missing(.wood) && asked.all.isEmpty)
    }

    /// Without a stick to their name they can still put it out.
    @Test func puttingAFireOutCostsNothing() async {
        let (game, asked) = standing(at: Self.atAFire, with: .none)
        game.lean(on: Self.atAFire)
        #expect(await eventually { asked.all == [.putOut(Self.fire)] })
    }

    /// It is about one thing, and gone with it.
    @Test func whatTheButtonSaysGoesWithWhatItIsAbout() {
        let (game, _) = standing(at: Offer(hold: .buildFire), with: .none, pace: 1)
        game.lean(on: Offer(hold: .buildFire))
        #expect(game.reply != nil)
        game.hear(news(offer: Offer(hold: .buildFire), carried: Stock(wood: 1), hour: 0))
        #expect(game.reply != nil, "it is still the same button")
        game.hear(news(offer: Self.atAFire, hour: 0))
        #expect(game.reply == nil)
    }

    // MARK: - What they carry

    /// There is no number for it anywhere. It is shown when there is more of it than there
    /// was, and gone again.
    @Test func whatTheyCarryIsShownWhenItGrows() async {
        let game = playing()
        game.hear(news(carried: Stock(wood: 1), hour: 0))
        #expect(game.isPackShown)
        #expect(await eventually { !game.isPackShown }, "it stays")
        game.hear(news(carried: Stock(wood: 1, stone: 1), hour: 0))
        #expect(game.isPackShown)
        #expect(await eventually { !game.isPackShown })
        game.hear(news(carried: Stock(stone: 1), hour: 0))
        #expect(!game.isPackShown, "a stick on the fire is shown beside the button")
        game.hear(news(water: 0.9, carried: Stock(stone: 1), hour: 0))
        #expect(!game.isPackShown)
    }

    /// What they had on them from the last time is no news.
    @Test func whatTheyBeginWithIsNotNews() {
        let game = game()
        game.hear(news(carried: Stock(wood: 5), isPlaying: false))
        game.begin()
        game.hear(news(carried: Stock(wood: 8), hour: 0))
        #expect(game.phase == .playing && !game.isPackShown)
    }

    /// Standing at a stick with no button is a question, and it is answered for as long as
    /// they stand there.
    @Test func fullHandsAreShownForAsLongAsTheyStandAtOneMore() async {
        let game = playing()
        game.hear(news(carried: Stock(wood: 8), hour: 0))
        #expect(await eventually { !game.isPackShown }, "that they have more than before is another matter")
        game.hear(news(carried: Stock(wood: 8), noRoomFor: .wood, hour: 0))
        #expect(game.isPackShown)
        game.hear(news(carried: Stock(wood: 8), hour: 0))
        #expect(!game.isPackShown)
    }

    // MARK: - Their spear

    /// They aim for as long as a finger is on it, and throw when that leaves.
    @Test func aFingerOnTheirSpearAimsAndLettingGoThrows() {
        let (game, asked) = standing(at: .nothing)
        game.hear(news(aim: .atHand, hour: 0))
        game.aim()
        #expect(game.isAiming && asked.all == [.aim])
        game.hear(news(aim: .aims(isReady: true, isOnQuarry: true), hour: 0))
        #expect(asked.all == [.aim], "nobody has let go of anything")
        game.throwIt()
        #expect(!game.isAiming && asked.all == [.aim, .letGo] && game.reply == nil)
        game.throwIt()
        #expect(asked.all == [.aim, .letGo], "it is not on it any more")
    }

    /// Whoever only taps it is told that it has to be held, and that stays there for a while, whatever else is offered to them by then.
    @Test func whoOnlyTapsTheirSpearIsToldToHoldIt() async {
        let fire = Offer(hold: .buildFire), (game, asked) = standing(at: fire)
        game.hear(news(offer: fire, aim: .atHand, hour: 0))
        game.aim()
        game.hear(news(aim: .aims(isReady: false, isOnQuarry: false), hour: 0))
        game.throwIt()
        #expect(asked.all == [.aim, .letGo] && game.reply == .aim)
        // They lower it again, and the fire is back on the other button.
        game.hear(news(offer: fire, aim: .atHand, hour: 0))
        #expect(game.reply == .aim, "nobody can read that fast")
        #expect(await eventually { game.reply == nil })
        // It is not said to somebody who tries again.
        game.aim()
        game.hear(news(aim: .aims(isReady: false, isOnQuarry: false), hour: 0))
        game.throwIt()
        game.aim()
        #expect(game.reply == nil)
    }

    /// **A finger that is taken away has not let go.** Nobody throws their spear by answering the phone.
    @Test func whateverComesInBetweenDoesNotThrowIt() {
        let ready = IslandReport.Aim.aims(isReady: true, isOnQuarry: false)
        for what in ["a pause", "a need", "passing out"] {
            let (game, asked) = standing(at: .nothing)
            game.settings.learned = Set(Lesson.allCases).subtracting([.water])
            game.hear(news(aim: .atHand, hour: 0))
            game.aim()
            game.hear(news(aim: ready, hour: 0))
            switch what {
            case "a pause": game.pause()
            case "a need": game.hear(news(water: 0.1, aim: ready, hour: 0))
            default: game.hear(news(warmth: 0, aim: ready, hour: 0))
            }
            #expect(!game.isAiming && asked.all == [.aim, .lower], "\(what)")
            game.throwIt()
            #expect(asked.all == [.aim, .lower] && game.reply == nil, "\(what)")
        }
    }

    /// Whoever has begun to hold the other button and then takes their spear has let go of that.
    @Test func aimingLetsGoOfTheOtherButton() async {
        let fire = Offer(hold: .buildFire), (game, asked) = standing(at: fire)
        game.hear(news(offer: fire, carried: Self.plenty, aim: .atHand, hour: 0))
        game.lean(on: fire)
        #expect(game.isHolding)
        game.aim()
        #expect(!game.isHolding && game.isAiming)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(asked.all == [.aim])
    }

    // MARK: - Their spade

    /// A hole, and the ground round them made level.
    private static let onSoil = Offer(tap: .dig, hold: .level)

    /// The game with that on the button of their spade, and with a fire to be built on the other one.
    private func digging(_ offer: Offer = onSoil, notLevelled: DiggingRules.NotLevelled? = nil, pace: Double = 0.02) -> (game: Game, asked: Asked) {
        let (game, asked) = standing(at: Offer(hold: .buildFire), pace: pace)
        game.hear(news(offer: Offer(hold: .buildFire), carried: Self.plenty, spade: offer, notLevelled: notLevelled, hour: 0))
        return (game, asked)
    }

    /// Nothing is dug before the finger has left: it might have been there to stay.
    @Test func aTapOnTheirSpadeIsAHole() {
        let (game, asked) = digging(pace: 10)
        game.lean(on: Self.onSoil)
        #expect(asked.all.isEmpty && !game.isHolding)
        game.lift()
        #expect(asked.all == [.dig] && game.reply == nil)
    }

    /// And a finger that stays makes the ground level. It is only the one button that they lean on then.
    @Test func holdingTheirSpadeMakesItLevel() async {
        let (game, asked) = digging()
        game.lean(on: Self.onSoil)
        #expect(await eventually { game.isHolding }, "it never begins to count")
        #expect(game.heldFor == .level && game.isHolding(Self.onSoil) && !game.isHolding(Offer(hold: .buildFire)))
        #expect(await eventually { !game.isHolding })
        game.lift()
        #expect(asked.all == [.level])
    }

    /// **Whoever leans on it where the ground is level already does not mean a hole.** They are told, as soon as it could not have been a tap any more, and
    /// the button does not fill up for nothing.
    @Test func whereItCannotBeMadeLevelTheyAreToldWhy() async {
        for why in DiggingRules.NotLevelled.allCases {
            let (game, asked) = digging(notLevelled: why)
            game.lean(on: Self.onSoil)
            var hasCounted = false
            let isTold = await eventually { hasCounted = hasCounted || game.isHolding; return game.reply != nil }
            #expect(isTold && game.reply == .level(why) && !hasCounted, "\(why)")
            game.lift()
            #expect(game.reply == .level(why))
            try? await Task.sleep(for: .milliseconds(60))
            #expect(asked.all.isEmpty, "\(why)")
            // A hole they can have all the same.
            game.lean(on: Self.onSoil)
            game.lift()
            #expect(asked.all == [.dig])
        }
    }

    /// Where there is no room for a hole, a tap is too short for what is left. It is said beside that button and not beside the other one.
    @Test func whereItCanOnlyBeMadeLevelItHasToBeHeld() async {
        let (game, asked) = digging(Offer(hold: .level))
        game.lean(on: Offer(hold: .level))
        #expect(game.heldFor == .level)
        game.lift()
        #expect(game.reply == .level(nil) && asked.all.isEmpty)
        // What is on the other button has nothing to do with that.
        game.hear(news(offer: Offer(tap: .takeBack), carried: Self.plenty, spade: Offer(hold: .level), hour: 0))
        #expect(game.reply == .level(nil))
        #expect(ActionButton.note(for: Offer(hold: .buildFire), IslandReport(carried: Self.plenty), reply: .level(nil), isDown: false) == nil)
        #expect(await eventually { game.reply == nil }, "it goes on saying it")
    }

    /// **There can be a finger on each of them.** What the first one had begun is over when the second one comes, and it does not end that, however long
    /// it stays: neither before that begins to count nor after.
    @Test(arguments: [false, true]) func theFirstFingerDoesNotEndTheSecond(isTaken: Bool) async {
        for (one, other, asks) in [(Self.atAFire, Self.onSoil, [IslandEngine.Request.level]), (Self.onSoil, Self.atAFire, [.putOut(Self.fire)])] {
            for isCounting in [false, true] {
                let (game, asked) = digging(pace: 0.2), first = game.lean(on: one), second = game.lean(on: other)
                if isCounting { #expect(await eventually { game.isHolding }) }
                isTaken ? game.takeOff(first) : game.lift(first)
                #expect(asked.all.isEmpty && game.reply == nil && game.isHolding == isCounting)
                #expect(await eventually { !asked.all.isEmpty }, "it was let go of for them")
                game.lift(second)
                #expect(asked.all == asks)
            }
        }
        // It leaves before the other one comes, as it nearly always does.
        let (game, asked) = digging(pace: 10)
        game.lift(game.lean(on: Self.onSoil))
        game.lift(game.lean(on: Self.atAFire))
        #expect(asked.all == [.dig, .feed(Self.fire)])
    }

    /// Two buttons: what comes and goes on the one makes no difference to a finger on the other.
    @Test func theOtherButtonIsNotTheirSpades() async {
        let (game, asked) = digging(pace: 0.4)
        game.lean(on: Self.onSoil)
        #expect(await eventually { game.isHolding })
        game.hear(news(offer: Offer(tap: .cutDown(3)), carried: Self.plenty, spade: Self.onSoil, hour: 0))
        #expect(game.heldFor == .level, "a tree is no reason to let go of it")
        // They have been pushed off, or the ground has.
        game.hear(news(offer: Offer(tap: .cutDown(3)), carried: Self.plenty, hour: 0))
        #expect(!game.isHolding)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(asked.all.isEmpty)

        let (other, asks) = digging()
        other.lean(on: Offer(hold: .buildFire))
        other.hear(news(offer: Offer(hold: .buildFire), carried: Self.plenty, hour: 0))
        #expect(other.heldFor == .buildFire)
        #expect(await eventually { !asks.all.isEmpty })
        #expect(asks.all == [.build])
    }

    // MARK: - What is on the rack

    private static let sticks = Offer(tap: .takeOut(fire, .wood), hold: .takeLots(fire, .wood))

    /// The game at a rack with sticks on it, and with that on the big button.
    private func atTheRack(_ offer: Offer = Offer(tap: .putIn(fire, Stock(stone: 2))), with carried: Stock = Stock(stone: 2), pace: Double = 0.02) -> (game: Game, asked: Asked) {
        let (game, asked) = standing(at: offer, with: carried, pace: pace)
        game.hear(news(offer: offer, carried: carried, shelf: [.wood: Self.sticks], hour: 0))
        return (game, asked)
    }

    /// One with a tap, and for whoever stays on it as many as they can carry. That has to be held for like anything else, and whoever lets go before that is told.
    @Test func asManyAsTheyCanCarryHasToBeHeldFor() async {
        let (one, asks) = atTheRack(pace: 10)
        one.lift(one.lean(on: Self.sticks))
        #expect(asks.all == [.takeOut(Self.fire, .wood, isAll: false)] && one.reply == nil)

        let (game, asked) = atTheRack(pace: 0.4)
        game.lean(on: Self.sticks)
        #expect(await eventually { game.isHolding }, "it never begins to count")
        #expect(game.isHolding(Self.sticks) && !game.isHolding(game.island.offer))
        game.lift()
        #expect(game.reply == .lots && asked.all.isEmpty)
        // What is on the big button has nothing to do with that.
        game.hear(news(offer: Offer(tap: .takeBack), carried: Stock(stone: 2), shelf: [.wood: Self.sticks], hour: 0))
        #expect(game.reply == .lots)
        #expect(await eventually { game.reply == nil }, "it goes on saying it")
        game.lean(on: Self.sticks)
        #expect(await eventually { !asked.all.isEmpty })
        #expect(asked.all == [.takeOut(Self.fire, .wood, isAll: true)])
    }

    /// The other one has taken the last of them: there is nothing to be held for any more. What else there is on it makes no difference.
    @Test func whatIsGoneFromTheRackIsNotHeldFor() async {
        let (game, asked) = atTheRack(pace: 0.4), meat = Offer(tap: .takeOut(Self.fire, .meat), hold: .takeLots(Self.fire, .meat))
        game.lean(on: Self.sticks)
        #expect(await eventually { game.isHolding })
        game.hear(news(offer: game.island.offer, carried: Stock(stone: 2), shelf: [.wood: Self.sticks, .meat: meat], hour: 0))
        #expect(game.isHolding)
        game.hear(news(offer: game.island.offer, carried: Stock(stone: 2), shelf: [.meat: meat], hour: 0))
        #expect(!game.isHolding)
        try? await Task.sleep(for: .milliseconds(600))
        #expect(asked.all.isEmpty)
    }

    /// **They cannot carry one more of it, or nothing of what they carry goes in any more.** They are told, beside the button that it is about, and nothing is asked for.
    @Test func whereThereIsNoRoomTheyAreToldSo() async {
        let (game, asked) = atTheRack(Offer(tap: .putIn(Self.fire, .none)), with: Stock(wood: PackRules.most), pace: 0.2)
        for isHeld in [false, true] {
            let finger = game.lean(on: Self.sticks)
            // As soon as it is no tap any more, and not after a second.
            if isHeld { #expect(await eventually { game.reply != nil }) }
            #expect(!game.isHolding)
            game.lift(finger)
            #expect(game.reply == .noRoom && asked.all.isEmpty)
            #expect(await eventually { game.reply == nil })
        }
        game.lift(game.lean(on: game.island.offer))
        #expect(game.reply == .full && asked.all.isEmpty)
        // It is about what they had then.
        game.hear(news(offer: Offer(tap: .putIn(Self.fire, Stock(stone: 1))), carried: Stock(wood: PackRules.most, stone: 1), shelf: [.wood: Self.sticks], hour: 0))
        #expect(game.reply == nil)
    }

    /// **One tap more than there was is no hole in the ground.** Where the last stick was their spade is now, and where the last stone was, their spear. Nobody means those for a
    /// moment.
    @Test func whoTapsOnceTooOftenDoesNotDig() async {
        for isLater in [false, true] {
            let (game, asked) = atTheRack(pace: isLater ? 0.02 : 10)
            game.hear(news(offer: game.island.offer, carried: Self.plenty, spade: Self.onSoil, aim: .atHand, hour: 0))
            if isLater { try? await Task.sleep(for: .milliseconds(100)) }
            game.lift(game.lean(on: Self.onSoil))
            game.aim()
            game.throwIt()
            #expect(asked.all == (isLater ? [.dig, .aim, .letGo] : []) && (isLater || game.reply == nil))
            // The big one was there all the time.
            game.lift(game.lean(on: game.island.offer))
            #expect(asked.all.last == .putIn(Self.fire))
        }
    }

    /// **What somebody else has left there is shown for a moment.** Each time that there is something, also if it is as much as the last time.
    @Test func whatSomebodyHasLeftIsShown() async {
        let game = playing(), some = Stock(wood: 3, meat: 1)
        game.hear(news(gift: .init(n: 1, what: some), hour: 0))
        #expect(game.gift?.what == some)
        #expect(await eventually { game.gift == nil }, "it stays")
        game.hear(news(water: 0.9, gift: .init(n: 1, what: some), hour: 0))
        #expect(game.gift == nil)
        game.hear(news(water: 0.9, gift: .init(n: 2, what: some), hour: 0))
        #expect(game.gift?.what == some)
        await game.leave()
        #expect(game.gift == nil)
    }

    /// With one other person on the island it was them. Nobody is named who it need not have been.
    @Test func whoeverHasLeftItIsNamed() {
        func said(_ names: String...) -> String {
            Game.Gift(.one(.meat), others: names.map { SharedRecord.Member(author: "_" + $0, name: $0, isHost: false, isHere: false, seenAt: Date()) }).said
        }
        for name in ["Alex", "小王"] { #expect(said(name).contains(name) && !said(name).contains("farshore"), "\(said(name))") }
        #expect(said("Alex", "Kim") == said() && !said().isEmpty && !said().contains("farshore"))
    }

    /// All that they carry is beside the big button there, and not shown a second time when there is more of it. It is if some of it does not go in.
    @Test func whatTheyCarryIsNotShownTwice() {
        let (game, _) = atTheRack()
        game.hear(news(offer: Offer(tap: .putIn(Self.fire, Stock(wood: 1, stone: 2))), carried: Stock(wood: 1, stone: 2), hour: 0))
        #expect(!game.isPackShown)
        game.hear(news(offer: Offer(tap: .putIn(Self.fire, Stock(wood: 2))), carried: Stock(wood: 2, stone: 2), hour: 0))
        #expect(game.isPackShown)
    }

    // MARK: - A fire that wants wood

    /// It is the one thing here that has to be looked after, and it is said once, when there
    /// is a fire to look at that shows it.
    @Test func aFireRunningOutForTheFirstTimeStopsTheGame() {
        let game = playing()
        game.hear(news(isFireLow: true, hour: 0))
        #expect(game.card == .fire)
        #expect(!game.isRunning)
        game.putCardAway()
        #expect(game.settings.learned.contains(.fire))
        #expect(game.card == nil && game.isRunning)
        game.hear(news(water: 0.9, isFireLow: true, hour: 0))
        #expect(game.card == nil, "once")
    }

    /// Somebody who is dying of thirst hears about that first.
    @Test func theBodyComesBeforeTheFire() {
        let game = playing()
        game.hear(news(water: 0.2, isFireLow: true))
        #expect(game.card == .water)
        game.putCardAway()
        game.hear(news(water: 0.19, isFireLow: true))
        #expect(game.card == .fire)
    }

    /// The first time that they have what it takes, wherever that is. After that the button says it. And what to do with meat, at the first deer.
    @Test(arguments: [(Offer(tap: .make(.axe), hold: .buildFire), Lesson.axe), (Offer(tap: .make(.spear), hold: .buildFire), .spear), (Offer(tap: .make(.spade), hold: .buildFire), .spade), (Offer(tap: .make(.rod), hold: .buildFire), .rod), (Offer(tap: .strike), .fishing), (Offer(tap: .takeMeat(2)), .meat),
                      (Offer(tap: .putDown, hold: .buildShelter), .shelter), (Offer(hold: .buildRack), .rack), (Offer(tap: .buildTrap, hold: .buildFire), .trap)]) func whatCanBeMadeIsSaidOnce(_ offer: Offer, _ lesson: Lesson) {
        let game = playing()
        game.hear(news(offer: Offer(tap: .cutDown(1)), hour: 0))
        #expect(game.card == nil)
        game.hear(news(offer: offer, carried: Self.plenty, hour: 0))
        #expect(game.card == lesson && !game.isRunning)
        game.putCardAway()
        #expect(game.settings.learned.contains(lesson) && game.isRunning)
        game.hear(news(water: 0.9, offer: offer, carried: Self.plenty, hour: 0))
        #expect(game.card == nil)
    }

    /// Whoever runs after a crab has no time to read. What it is good for they are told when they have it.
    @Test func whatACrabIsGoodForIsSaidWhenTheyHaveIt() {
        let game = playing()
        game.hear(news(offer: Offer(tap: .takeWhole(.crab(1))), hour: 0))
        #expect(game.card == nil && game.isRunning)
        game.hear(news(carried: Stock(meat: 1), hour: 0))
        #expect(game.card == .meat && !game.isRunning)
        game.putCardAway()
        game.hear(news(carried: Stock(meat: 2), hour: 0.01))
        #expect(game.card == nil)
    }

    // MARK: - Being shown how

    /// One after another, as each of them is done.
    @Test func theHintsComeInTurnAndGoWhenTheyAreDone() async {
        let game = playing()
        #expect(game.hint == nil, "not on top of the first words of the game")
        #expect(await eventually { game.hint == .walk })
        // Held perfectly still, a thumb says nothing, and is walking all the same.
        game.push(SIMD2(0, 0.5))
        #expect(await eventually { game.hint == .look })
        game.push(.zero)
        #expect(game.settings.learned == [.walk])
        for _ in 0..<40 { game.turn(by: SIMD2(12, 0)) }
        #expect(await eventually { game.hint == .run })
        game.push(SIMD2(0, 1))
        #expect(await eventually { game.hint == nil })
        #expect(game.settings.learned == [.walk, .look, .run])
    }

    @Test func whatIsSaidGoesAwayAgain() async {
        let game = playing()
        #expect(game.moment == .first)
        #expect(await eventually { game.moment == nil })
    }

    /// Nobody can read it behind the menu, so it has to wait.
    @Test func whatIsSaidWaitsBehindTheMenu() async {
        let game = playing()
        game.pause()
        try? await Task.sleep(for: .milliseconds(250))
        #expect(game.moment == .first)
        game.resume()
        #expect(await eventually { game.moment == nil })
    }

    @Test func theHintsCanBeAskedForAgain() {
        let game = playing()
        game.settings.learned = Set(Lesson.allCases)
        game.forgetLessons()
        #expect(game.settings.learned.isEmpty)
        #expect(Settings.load(from: defaults).learned.isEmpty)
    }
}
