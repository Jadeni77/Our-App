import Foundation
import SceneKit
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import FarshoreKit

/// A finger, wherever it is told to be.
final class Finger: UITouch {
    var at = CGPoint.zero
    var when = 0.0
    /// Where it was before it went there.
    var was = CGPoint.zero
    override func location(in view: UIView?) -> CGPoint { at }
    override func previousLocation(in view: UIView?) -> CGPoint { was }
    override var timestamp: TimeInterval { when }
}

/// The game with a real island under it: what a thumb, a setting or a button
/// does out there, and what comes back.
///
/// Either side has its own tests, and passes them with nothing in between.
@MainActor
@Suite(.fewAtATime)
struct GameAndIslandTests {
    /// Both of them, and the hand that turns the pages of the island.
    @MainActor private final class Both {
        let game: Game
        let engine: IslandEngine
        private let renderer = SCNRenderer(device: nil, options: nil)
        private var time: TimeInterval = 100
        private var now: Date

        init(settings change: (inout Settings) -> Void = { _ in }, fires: [SIMD2<Double>] = [], with stock: Stock = Stock(wood: 40, stone: 40)) throws {
            let defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
            var settings = Settings()
            settings.who = .woman
            change(&settings)
            settings.save(to: defaults)
            let container = try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
            let store = WorldStore(context: ModelContext(container)), world = try store.world(islandAsset: IslandDefinition.farshore02.assetName)
            try store.gather(stock, worldID: world.id, now: Date())
            for tool in Tool.allCases { try store.make(tool, for: .none, worldID: world.id, now: Date()) }
            for (i, fire) in fires.enumerated() {
                try store.place(kind: .campfire, x: fire.x, z: fire.y, worldID: world.id, now: Date(timeIntervalSinceNow: Double(i) - 1000))
            }
            let game = Game(container: nil, defaults: defaults, pace: 0.02)
            let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
            engine = IslandEngine(terrain: terrain, store: store, worldID: world.id, isDressed: false, opening: .title) { [weak game] in game?.hear($0) }
            self.game = game
            // The camp's own fire is as old as the island, and what is done here comes after it.
            now = Date()
            engine.wallClock = { [unowned self] in now }
            game.adopt(engine)
        }

        /// So many seconds of the island, and everything it had to say about them.
        func go(_ seconds: Double) async {
            for _ in 0..<max(Int((seconds * 30).rounded()), 1) {
                time += 1.0 / 30
                now += 1.0 / 30
                engine.renderer(renderer, updateAtTime: time)
            }
            await withCheckedContinuation { (landed: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { landed.resume() } }
        }

        /// From the title to the player's shoulder.
        func play() async {
            await go(0.5)
            game.begin()
            await go(Cinema.arrival + 0.2)
        }

        /// Which way the camera is looking.
        var looking: Double {
            let front = engine.camera.simdWorldFront
            return atan2(Double(front.x), Double(front.z))
        }
    }

    /// The glass of a phone on its side, eight hundred points across.
    private func glass(over game: Game, isLeftHanded: Bool = false) -> TouchView {
        let glass = TouchView(game: game)
        glass.frame = CGRect(x: 0, y: 0, width: 800, height: 390)
        glass.isLeftHanded = isLeftHanded
        return glass
    }

    private func apart(_ a: Double, _ b: Double) -> Double { abs(atan2(sin(a - b), cos(a - b))) }

    /// They look straight ahead when they get up, wherever they had looked when they lay down.
    @Test func whoeverGetsUpLooksAhead() async throws {
        let both = try Both()
        await both.play()
        let glass = glass(over: both.game)
        var island = both.game.island
        // On their way there, and in their sleep.
        for isAsleep in [true, false] {
            let looking = Finger()
            looking.at = CGPoint(x: 700, y: 200)
            glass.touchesBegan([looking], with: nil)
            looking.at.y += 60
            glass.touchesMoved([looking], with: nil)
            glass.touchesEnded([looking], with: nil)
            #expect(both.engine.told.pitch != FollowCamera.restingPitch)
            island.isAsleep = isAsleep
            both.game.hear(island)
            #expect(both.engine.told.pitch == FollowCamera.restingPitch, "\(isAsleep)")
        }
    }

    @Test func fromTheTitleToTheIslandAndBack() async throws {
        let both = try Both()
        await both.go(0.5)
        #expect(both.game.phase == .title)
        both.game.begin()
        await both.go(1)
        #expect(both.game.phase == .arriving)
        await both.go(Cinema.arrival)
        #expect(both.game.phase == .playing)
        #expect(both.engine.cinema.isPlaying)
        await both.game.leave()
        await both.go(0.1)
        #expect(!both.engine.cinema.isPlaying)
    }

    /// The one the player is shown is the one they hear, and from the first title on.
    @Test func theIslandIsHeardFromTheFirstTitleOn() async throws {
        let sound = Recorder(), game = Game(container: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), sound: sound)
        #expect(!sound.hasBegun, "SwiftUI makes more of these than it keeps")
        await game.load()
        #expect(sound.hasBegun)
        let engine = try #require(game.engine)
        engine.renderer(SCNRenderer(device: nil, options: nil), updateAtTime: 1)
        #expect(sound.ears.count == 1)
        #expect(try #require(sound.ears.first).sea.away < 60)
    }

    /// The deer are not at the same places every time that the game is opened, but where they are on that day.
    @Test func theDeerAreWhereTheyAreToday() async throws {
        let game = Game(container: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))), before = SessionClock.number(of: Date())
        await game.load()
        let engine = try #require(game.engine), places = engine.fauna.life.deer.map(\.place), after = SessionClock.number(of: Date())
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let today = (before...after).map { IslandEngine(terrain: terrain, store: nil, worldID: nil, opening: .title, dawn: Date(timeIntervalSinceReferenceDate: Double($0))).fauna.life.deer.map(\.place) }
        #expect(places.count == 9 && today.contains(places))
    }

    // MARK: - Thumbs

    @Test func aThumbWalksThem() async throws {
        let both = try Both()
        await both.play()
        let stood = SIMD2(both.engine.player.worldX, both.engine.player.worldZ)
        both.game.push(SIMD2(0, 1))
        await both.go(1)
        let went = SIMD2(both.engine.player.worldX, both.engine.player.worldZ) - stood
        #expect((went * went).sum().squareRoot() > 1)
        both.game.push(.zero)
        #expect(both.engine.told.input == .zero)
    }

    /// One side of the glass walks and the other looks round, and which is which
    /// is the player's to say.
    @Test(arguments: [false, true])
    func eachThumbHasASideOfTheGlass(isLeftHanded: Bool) async throws {
        let both = try Both()
        await both.play()
        let glass = glass(over: both.game, isLeftHanded: isLeftHanded)
        let walking = Finger(), looking = Finger()
        walking.at = CGPoint(x: isLeftHanded ? 700 : 100, y: 300)
        looking.at = CGPoint(x: isLeftHanded ? 100 : 700, y: 200)
        glass.touchesBegan([walking], with: nil)
        glass.touchesBegan([looking], with: nil)

        walking.at.y -= ThumbStick.reach
        glass.touchesMoved([walking], with: nil)
        #expect(both.engine.told.input == SIMD2(0, 1))
        let heading = both.engine.told.heading
        looking.at.x += 40
        glass.touchesMoved([looking], with: nil)
        #expect(both.engine.told.heading < heading)
        #expect(both.engine.told.input == SIMD2(0, 1), "looking is not walking")

        glass.touchesEnded([walking, looking], with: nil)
        #expect(both.engine.told.input == .zero)
        #expect(!both.engine.told.isLooking)
    }

    /// A call comes in with both thumbs down. They do not walk on without anybody,
    /// and the view is not thrown round by a finger that was never lifted.
    @Test func aThumbThatIsTakenAwayDoesNothingMore() async throws {
        let both = try Both()
        await both.play()
        let glass = glass(over: both.game), walking = Finger(), looking = Finger()
        walking.at = CGPoint(x: 100, y: 300)
        looking.at = CGPoint(x: 500, y: 200)
        func swipe() {
            glass.touchesBegan([walking, looking], with: nil)
            for step in 1...4 {
                walking.at.y -= 15
                looking.at.x += 15
                looking.when += 1.0 / 60
                glass.touchesMoved([walking, looking], with: nil)
                #expect(both.engine.told.isLooking, "step \(step)")
            }
        }
        swipe()
        var heading = both.engine.told.heading
        glass.touchesCancelled([walking, looking], with: nil)
        #expect(both.engine.told.input == .zero)
        #expect(!both.engine.told.isLooking)
        #expect(both.engine.told.heading == heading)

        // Lifted in the middle of the same movement, it goes on turning a little.
        swipe()
        heading = both.engine.told.heading
        glass.touchesEnded([walking, looking], with: nil)
        #expect(both.engine.told.heading < heading - 0.1)
    }

    /// How far the view turns, and which way up, is the player's to say.
    @Test func theViewTurnsAsFastAsTheSettingsSay() async throws {
        func turned(_ change: @escaping (inout Settings) -> Void) async throws -> SIMD2<Double> {
            let both = try Both(settings: change)
            await both.play()
            let before = both.engine.told
            both.game.turn(by: SIMD2(30, 20))
            let after = both.engine.told
            return SIMD2(after.heading - before.heading, after.pitch - before.pitch)
        }
        let usual = try await turned { _ in }, fast = try await turned { $0.lookSpeed = 2 }, inverted = try await turned { $0.isLookInverted = true }
        #expect(abs(usual.x) > 0.05 && abs(usual.y) > 0.02)
        #expect(abs(fast.x - usual.x * 2) < 1e-9)
        #expect(abs(inverted.x - usual.x) < 1e-9)
        #expect(abs(inverted.y + usual.y) < 1e-9)
    }

    /// **Whoever aims turns more slowly**, and slowest of all with a deer in the middle of the picture: it is small, and a finger is not. And they cannot
    /// look so far down that they would throw it at their own feet.
    @Test func theViewTurnsSlowlyWhileTheyAim() async throws {
        let both = try Both()
        await both.play()
        func turned(_ aim: IslandReport.Aim) -> Double {
            var island = both.game.island
            island.aim = aim
            both.game.hear(island)
            let before = both.engine.told.heading
            both.game.turn(by: SIMD2(30, 0))
            return both.engine.told.heading - before
        }
        let usual = turned(.none), slow = turned(.aims(isReady: true, isOnADeer: false)), slowest = turned(.aims(isReady: true, isOnADeer: true))
        #expect(abs(usual) > 0.05 && abs(turned(.atHand) - usual) < 1e-9)
        #expect(abs(slow) < abs(usual) * 0.6 && abs(slowest) < abs(slow) * 0.7 && abs(slowest) > abs(usual) * 0.2, "\(usual), \(slow), \(slowest)")

        func lowest(_ aim: IslandReport.Aim) -> Double {
            var island = both.game.island
            island.aim = aim
            both.game.hear(island)
            for _ in 0..<60 { both.game.turn(by: SIMD2(0, 60)) }
            return both.engine.told.pitch
        }
        #expect(abs(lowest(.none) - FollowCamera.pitchRange.upperBound) < 1e-9)
        #expect(abs(lowest(.aims(isReady: true, isOnADeer: false)) - FollowCamera.lowestAim) < 1e-9)
    }

    /// And the view does not go on turning much when that finger lets go, or it would be past the deer again.
    @Test func theViewStopsSoonerWhileTheyAim() async throws {
        let both = try Both()
        await both.play()
        func goesOn(_ aim: IslandReport.Aim) -> Double {
            var island = both.game.island
            island.aim = aim
            both.game.hear(island)
            let before = both.engine.told.heading
            both.game.stopTurning(at: SIMD2(400, 0))
            return both.engine.told.heading - before
        }
        let usual = goesOn(.none), slow = goesOn(.aims(isReady: true, isOnADeer: false))
        #expect(abs(usual) > 0.1 && abs(slow) < abs(usual) * 0.6, "\(usual) and \(slow)")
    }

    /// Whoever looks at their own feet when they begin to aim has the view coming up from there. A finger that moves meanwhile does not have it up there all at once.
    @Test func theViewComesUpSmoothlyWhenTheyAim() async throws {
        let both = try Both()
        both.engine.player.wear(try #require(Person(.woman, in: .module)))
        await both.play()
        func down() -> Double { -asin(Double(both.engine.camera.simdWorldFront.y)) }
        for _ in 0..<60 { both.game.turn(by: SIMD2(0, 60)) }
        await both.go(1.5)
        #expect(down() > 1, "or this proves nothing")
        both.game.aim()
        var last = down(), most = 0.0
        for n in 0..<60 {
            both.game.turn(by: SIMD2(0, n.isMultiple(of: 2) ? 1 : -1))
            await both.go(1.0 / 30)
            most = max(most, abs(down() - last))
            last = down()
        }
        #expect(both.game.island.aim == .aims(isReady: true, isOnADeer: false) && abs(last - FollowCamera.lowestAim) < 0.03, "\(last)")
        #expect(most < 0.1, "it goes \(most) in one picture")
    }

    /// From a finger on their spear to where it lies in the end: what the button does is what happens on the island.
    @Test func aFingerThatLeavesTheirSpearThrowsIt() async throws {
        let both = try Both()
        both.engine.player.wear(try #require(Person(.woman, in: .module)))
        await both.play()
        #expect(both.game.island.aim == .atHand)

        // Too short a tap, and it is on their back again.
        both.game.aim()
        await both.go(0.1)
        #expect(both.game.island.aim == .aims(isReady: false, isOnADeer: false))
        both.game.throwIt()
        #expect(both.game.reply == .aim)
        await both.go(2)
        #expect(both.game.island.aim == .atHand && both.engine.driver.belongings.thrown == nil)

        both.game.aim()
        await both.go(2)
        #expect(both.game.island.aim == .aims(isReady: true, isOnADeer: false))
        both.game.throwIt()
        await both.go(1)
        #expect(both.engine.driver.belongings.thrown != nil && both.game.island.aim == .none, "it is not there any more")
    }

    /// **The second game of an evening begins the way the first one did.** What
    /// the player was looking at when they left is not where the camera comes in.
    @Test func theViewIsSteadyWhenTheNextGameBegins() async throws {
        let both = try Both()
        await both.play()
        for _ in 0..<20 { both.game.turn(by: SIMD2(40, 0)) }
        await both.go(1)
        #expect(apart(both.looking, both.engine.outlook) > 1, "or this proves nothing")

        await both.game.leave()
        await both.go(0.5)
        both.game.begin()
        await both.go(Cinema.arrival - 0.2)
        #expect(both.game.phase == .arriving)
        var last = both.looking, most = 0.0
        for _ in 0..<30 {
            await both.go(1.0 / 30)
            most = max(most, apart(both.looking, last))
            last = both.looking
        }
        #expect(both.game.phase == .playing)
        #expect(most < 0.03, "it swung \(most) in one frame")
        #expect(apart(both.looking, both.engine.outlook) < 0.05)
    }

    // MARK: - The button

    @Test func holdingForAFireBuildsOne() async throws {
        let both = try Both()
        await both.play()
        // Away from the one that is burning, facing open sand.
        let landing = IslandDefinition.farshore02.landing!
        both.engine.player.place(x: landing.x, z: landing.y + 14, facing: 0, on: Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02))
        await both.go(0.2)
        #expect(both.game.island.action == .buildFire)

        both.game.lean(on: both.game.island.offer)
        #expect(both.engine.told.isHolding, "or there is no ring on the ground to say where")
        both.game.lift()
        #expect(!both.engine.told.isHolding)
        // For longer than it would have had to be held.
        try await Task.sleep(for: .milliseconds(80))
        await both.go(0.2)
        #expect(both.engine.fires.count == 1, "let go too soon")

        both.game.lean(on: both.game.island.offer)
        #expect(await eventually { !both.game.isHolding })
        await both.go(0.2)
        #expect(both.engine.fires.count == 2)
        #expect(!both.engine.told.isHolding)
    }

    /// The same finger at the same fire: a tap is a stick on it, and leaning is an end to it.
    @Test func aTapAtAFireFeedsItAndHoldingPutsItOut() async throws {
        let landing = IslandDefinition.farshore02.landing!, both = try Both(fires: [landing, landing + SIMD2(14, 0)], with: Stock(wood: 6))
        await both.play()
        let fire = try #require(both.engine.fires.first)
        // It takes no more until some of it has burnt.
        await both.go(FireRules.secondsPerStick + 2)
        both.engine.player.place(x: fire.x, z: fire.z - 1.6, facing: 0, on: Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02))
        await both.go(0.2)
        #expect(both.game.island.offer == Offer(tap: .feed(fire.id, isOut: false), hold: .putOut(fire.id, isOut: false)))
        both.game.lean(on: both.game.island.offer)
        both.game.lift()
        await both.go(0.2)
        #expect(both.game.island.carried == Stock(wood: 5))
        #expect(try #require(both.engine.driver.hearths.first).left > FireRules.full - 5)

        // It is full again, and all there is left to do with it is to put it out.
        #expect(both.game.island.offer == Offer(hold: .putOut(fire.id, isOut: false)))
        both.game.lean(on: both.game.island.offer)
        #expect(await eventually { !both.game.isHolding })
        await both.go(0.2)
        #expect(both.engine.fires.map(\.id) != [fire.id] && both.engine.fires.count == 1)
    }

    /// What they went down with is on the button where they fell, and one press has it back.
    @Test func whatLiesWhereTheyFellIsTakenBackWithAPress() async throws {
        let both = try Both(with: Stock(wood: 6, stone: 2))
        await both.play()
        let spot = SIMD2(both.engine.player.worldX, both.engine.player.worldZ)
        both.engine.driver.goDown(atX: spot.x, z: spot.y)
        await both.go(0.2)
        #expect(both.game.island.carried == .none)
        #expect(both.game.island.offer.tap == .takeBack)
        both.game.lean(on: both.game.island.offer)
        both.game.lift()
        await both.go(0.2)
        #expect(both.game.island.carried == Stock(wood: 6, stone: 2))
        #expect(both.game.isPackShown)
    }

    /// A fire is one of three there will ever be, so where it is about to go is
    /// shown on the ground, and only for as long as it is about to.
    @Test func theGroundShowsWhereTheFireWouldGo() async throws {
        let both = try Both()
        await both.play()
        let landing = IslandDefinition.farshore02.landing!
        both.engine.player.place(x: landing.x, z: landing.y + 14, facing: 0, on: Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02))
        await both.go(0.2)
        let marks = try #require(both.engine.scene.rootNode.childNodes.lazy.compactMap { $0 as? Marks }.first)
        #expect(marks.ring.opacity < 0.01)
        both.engine.write { $0.isHolding = true }
        await both.go(0.7)
        #expect(marks.ring.opacity > 0.95)
        both.engine.ask(.build)
        await both.go(0.1)
        let fire = try #require(both.engine.fires.first { abs($0.z - landing.y) > 5 }), hoop = try #require(marks.ring.geometry).boundingBox
        #expect(abs(Double(hoop.min.x + hoop.max.x) / 2 - fire.x) < 0.05)
        #expect(abs(Double(hoop.min.z + hoop.max.z) / 2 - fire.z) < 0.05)
        both.engine.write { $0.isHolding = false }
        await both.go(1)
        #expect(marks.ring.opacity < 0.01)
    }

    // MARK: - The window

    @Test func theWindowShowsWhatItIsToldTo() async throws {
        let both = try Both()
        func window(isRunning: Bool = true, picture: Settings.Picture = .automatic, sharpness: Double = 1) -> IslandSceneView {
            IslandSceneView(engine: both.engine, isRunning: isRunning, picture: picture, sharpness: sharpness)
        }
        let host = UIHostingController(rootView: window()), pane = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        pane.rootViewController = host
        pane.isHidden = false
        func update(_ next: IslandSceneView) {
            host.rootView = next
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
        func scenery(in view: UIView) -> SCNView? { view as? SCNView ?? view.subviews.lazy.compactMap(scenery(in:)).first }
        update(window())
        let view = try #require(scenery(in: host.view))
        #expect(view.scene === both.engine.scene && view.pointOfView === both.engine.camera && view.delegate === both.engine)
        #expect(view.accessibilityElements?.isEmpty == true, "or SceneKit answers for itself, from the wrong thread")
        #expect(view.preferredFramesPerSecond == 30)
        update(window(picture: .smooth))
        #expect(view.preferredFramesPerSecond == 60)

        let finest = view.contentScaleFactor
        update(window(sharpness: 0.5))
        #expect(abs(view.contentScaleFactor - finest / 2) < 0.01)
        update(window(picture: .sharp, sharpness: 0.5))
        #expect(view.contentScaleFactor == finest, "as sharp as it goes, whatever it costs")

        #expect(await eventually { view.isPlaying && view.rendersContinuously })
        update(window(isRunning: false))
        #expect(!view.isPlaying && !view.rendersContinuously)
        update(window())
        #expect(view.isPlaying && view.rendersContinuously)
        pane.isHidden = true
        pane.rootViewController = nil
    }

    // MARK: - Settings

    @Test func theSettingsReachTheIsland() async throws {
        let both = try Both()
        #expect(both.engine.told.framesPerSecond == 30)
        both.game.settings.picture = .smooth
        #expect(both.engine.told.framesPerSecond == 60)
    }

    /// From the first title on, and not only once a camera has moved.
    @Test func whoeverIsMadeSickByMovementIsShownNone() async throws {
        let both = try Both()
        #expect(!both.engine.told.isStill)
        both.game.isStill = true
        #expect(both.engine.told.isStill)
        await both.go(0.5)
        let eye = both.engine.camera.simdWorldPosition
        await both.go(4)
        #expect(simd_distance(both.engine.camera.simdWorldPosition, eye) < 0.001, "the title drifts")
        both.game.begin()
        await both.go(0.1)
        #expect(both.engine.cinema.isPlaying, "and there is no flight to the island, only a cut")
    }

    /// Whoever was chosen is who is there: when it is opened, and as soon as they
    /// change their mind.
    @Test func whoWasChosenIsWhoIsThere() async throws {
        let defaults = try #require(UserDefaults(suiteName: "farshore.test.\(UUID())"))
        var settings = Settings()
        settings.who = .man
        settings.save(to: defaults)
        let game = Game(container: nil, defaults: defaults)
        await game.load()
        let engine = try #require(game.engine), renderer = SCNRenderer(device: nil, options: nil)
        #expect(engine.player.person?.who == .man)

        // And again before the first of them has had time to dress.
        for who in [Person.Who.woman, .man, .woman, .man, .woman] { game.settings.who = who }
        for frame in 0..<200 where frame < 60 || engine.player.person?.who != .woman {
            engine.renderer(renderer, updateAtTime: 100 + Double(frame) / 30)
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(engine.player.person?.who == .woman)
    }

    // MARK: - Camp

    /// The title is a picture of the camp, looking the best way there is to look
    /// from it. The camp has moved, so it is another way.
    @Test func theTitleLooksTheRightWayFromAMovedCamp() async throws {
        let landing = IslandDefinition.farshore02.landing!, other = SIMD2(330.0, 368.0)
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let best = Outlook.best(from: .landing(other), on: terrain)
        let both = try Both(fires: [landing, other])
        #expect(apart(both.engine.outlook, best) > 0.3, "or it is the same way from both")
        await both.play()
        both.engine.ask(.putOut(try #require(both.engine.fires.first?.id)))
        await both.go(0.1)
        #expect(both.engine.fires.count == 1)
        await both.game.leave()
        await both.go(0.1)
        #expect(apart(both.engine.outlook, best) < 0.001)
        both.game.begin()
        await both.go(Cinema.arrival + 0.2)
        #expect(both.game.phase == .playing)
        #expect(apart(both.looking, best) < 0.05)
    }
}
