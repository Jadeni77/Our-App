import Foundation
import Testing
@testable import FarshoreKit

/// The game around the island, with no island: it is told what one would have
/// said, and asked what would be on the screen.
@MainActor
struct GameTests {
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")) }

    private func game(who: Person.Who? = .woman) -> Game {
        var settings = Settings.load(from: defaults)
        settings.who = who
        settings.save(to: defaults)
        return Game(container: nil, defaults: defaults)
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
        let leaving = Task { await game.leave() }
        while !game.isDark { await Task.yield() }
        #expect(game.phase == .playing, "not until it cannot be seen")
        await leaving.value
        #expect(game.phase == .title)
        #expect(!game.isDark)
        #expect(game.pages.isEmpty)
        #expect(game.moment == nil && game.card == nil && game.hint == nil)
    }

    // MARK: - Being shown how

    @Test func theHintsCanBeAskedForAgain() {
        let game = playing()
        game.settings.learned = Set(Lesson.allCases)
        game.forgetLessons()
        #expect(game.settings.learned.isEmpty)
        #expect(Settings.load(from: defaults).learned.isEmpty)
    }
}
