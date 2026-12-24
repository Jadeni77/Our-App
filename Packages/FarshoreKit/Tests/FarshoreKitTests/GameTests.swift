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

/// The game around the island, with no island: it is told what one would have
/// said, and asked what would be on the screen.
@MainActor
struct GameTests {
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")) }

    /// Everything that takes a while takes a fiftieth of it.
    private func game(who: Person.Who? = .woman, pace: Double = 0.02) -> Game {
        var settings = Settings.load(from: defaults)
        settings.who = who
        settings.save(to: defaults)
        return Game(container: nil, defaults: defaults, pace: pace)
    }

    private func news(warmth: Double = 1, water: Double = 1, food: Double = 1, hour: Double = 0.2, day: Int = 0, isPlaying: Bool = true) -> IslandReport {
        IslandReport(needs: SurvivalState(warmth: warmth, water: water, food: food), hour: hour, day: day, isPlaying: isPlaying, isDrawn: true)
    }

    private func playing() -> Game {
        let game = game()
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
        first.arrive()
        #expect(first.phase == .arriving)

        let second = Game(container: nil, defaults: defaults)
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
        #expect(Game(container: nil, defaults: defaults).hasPlayed)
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

    // MARK: - Holding the button

    /// A finger on a fire has to mean it.
    @Test func aFireIsHeldForAndNotTapped() async {
        let game = playing()
        game.lean(on: .buildFire)
        #expect(game.isHolding)
        #expect(game.letGoOfTheButton(), "too soon")
        #expect(!game.isHolding)
        #expect(!game.letGoOfTheButton(), "there is nothing left to let go of")

        game.lean(on: .buildFire)
        #expect(await eventually { !game.isHolding })
        #expect(!game.letGoOfTheButton(), "it was held for long enough")
    }

    /// The phone rings with a finger on the button, and nothing must be built by
    /// a hand that is answering it.
    @Test func pausingLetsGoOfTheButton() {
        let game = playing()
        game.lean(on: .buildFire)
        game.pause()
        #expect(!game.isHolding)
        #expect(!game.letGoOfTheButton())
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
