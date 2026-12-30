import SwiftUI
import Testing
import UIKit
@testable import FarshoreKit

/// What stands beside the button, and what a finger on it does.
@MainActor
struct ActionButtonTests {
    private let fire = UUID()
    private var atAFire: Offer { Offer(tap: .feed(fire, isOut: false), hold: .putOut(fire, isOut: false)) }

    // MARK: - What it says

    /// A row of what a fire is built from, with as many of them filled in as there are. For a
    /// stick on a fire, every stick there is to put on it, or the one that is missing.
    @Test func whatItUsesUpIsDrawn() {
        func row(_ action: ContextualAction, _ wood: Int, _ stone: Int) -> [Stock]? { StockRow(about: action, carried: Stock(wood: wood, stone: stone)).map { [$0.have, $0.places] } }
        #expect(row(.buildFire, 2, 7) == [Stock(wood: 2, stone: 7), FireRules.price])
        #expect(row(.feed(fire, isOut: false), 5, 7) == [Stock(wood: 5), Stock(wood: 5)])
        #expect(row(.feed(fire, isOut: true), 0, 7) == [.none, Stock(wood: 1)])
        #expect(row(.feed(fire, isOut: false), 40, 0) == [Stock(wood: 40), Stock(wood: PackRules.most)])
        #expect(row(.takeBack, 5, 5) == nil && row(.putOut(fire, isOut: false), 5, 5) == nil)
        #expect(StockRow(Stock(wood: 3, stone: 40)).places == Stock(wood: 3, stone: PackRules.most))
    }

    /// For whoever has the screen read to them there is no way round a number.
    @Test func theRowCanBeReadOut() {
        #expect(StockRow(about: .buildFire, carried: Stock(wood: 2, stone: 5))?.said == "Sticks: 2 of 4, Stones: 5")
        #expect(StockRow(Stock(wood: 1)).said == "Sticks: 1")
    }

    @Test func theSmallLineSaysWhyNotOrWhatElse() {
        func note(_ offer: Offer, _ reply: Game.Reply? = nil, isDown: Bool = false, carried: Stock = .none) -> String? {
            ActionButton.note(for: offer, reply: reply, isDown: isDown, carried: carried).map { ($0.isLoud ? "!" : "") + $0.name }
        }
        let build = Offer(hold: .buildFire)
        #expect(note(build) == nil)
        #expect(note(build, isDown: true) == "!farshore.action.hold")
        #expect(note(build, .hold) == "!farshore.action.hold")
        #expect(note(build, .missing(.both), isDown: true) == "!farshore.missing.both")
        // Where a tap does something, it always says what holding does.
        #expect(note(atAFire) == "farshore.action.putOut.hold")
        #expect(note(atAFire, isDown: true) == "!farshore.action.putOut.hold")
        #expect(note(atAFire, .hold) == "!farshore.action.putOut.hold")
        #expect(note(atAFire, .missing(.wood)) == "!farshore.missing.wood")
        #expect(note(Offer(tap: .takeBack)) == nil && note(Offer(tap: .takeBack), isDown: true) == nil)
        // Except when they have too little for that.
        let both = Offer(tap: .make(.axe), hold: .buildFire)
        #expect(note(both, carried: FireRules.price) == "farshore.action.buildFire.hold" && note(both, isDown: true, carried: FireRules.price) == "!farshore.action.buildFire.hold")
        #expect(note(both, carried: Tool.axe.price) == nil && note(both, isDown: true, carried: Tool.axe.price) == nil)
    }

    // MARK: - A finger on it

    /// The button on a screen of its own, and everything it goes on to ask of the island.
    @MainActor private final class Screen {
        let game: Game
        private(set) var asked: [IslandEngine.Request] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))

        init(_ offer: Offer) throws {
            game = Game(container: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), pace: 1)
            game.hear(IslandReport(offer: offer, carried: Stock(wood: 8, stone: 8), isPlaying: true, isDrawn: true))
            window.rootViewController = UIHostingController(rootView: ActionButton(game: game, offer: offer, isLeftHanded: false))
            window.isHidden = false
            window.layoutIfNeeded()
            game.ask = { [unowned self] in asked.append($0) }
        }

        func pad() throws -> PressPad.Pad {
            func find(_ view: UIView) -> PressPad.Pad? { view as? PressPad.Pad ?? view.subviews.lazy.compactMap(find).first }
            return try #require(find(window))
        }
    }

    @Test func aFingerThatLeavesHasTapped() throws {
        let screen = try Screen(atAFire), pad = try screen.pad(), finger = Finger()
        finger.at = CGPoint(x: pad.bounds.midX + 10, y: pad.bounds.midY)
        pad.touchesBegan([finger], with: nil)
        #expect(screen.asked.isEmpty)
        // It has rolled a little.
        finger.at.x += 50
        pad.touchesEnded([finger], with: nil)
        #expect(screen.asked == [.feed(fire)])
    }

    /// A call that comes in takes the finger away, and it has not tapped. Nor has one that
    /// slides off to the side before it leaves, which is how everybody takes a press back.
    @Test func aFingerThatIsTakenAwayHasNot() throws {
        for isACall in [true, false] {
            let screen = try Screen(atAFire), pad = try screen.pad(), finger = Finger()
            finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
            pad.touchesBegan([finger], with: nil)
            finger.at.x += isACall ? 0 : 200
            isACall ? pad.touchesCancelled([finger], with: nil) : pad.touchesEnded([finger], with: nil)
            #expect(screen.asked.isEmpty)
            screen.game.lift()
            #expect(screen.asked.isEmpty, "and there is nothing left of it")
        }
    }

    /// The corners of the square it is drawn in are the island's.
    @Test func theButtonIsRound() throws {
        let pad = try Screen(atAFire).pad(), size = pad.bounds.width
        #expect(size >= Theme.touch && abs(size - pad.bounds.height) < 0.5)
        #expect(pad.point(inside: CGPoint(x: size / 2, y: 2), with: nil))
        #expect(!pad.point(inside: CGPoint(x: 3, y: 3), with: nil))
    }

    // MARK: - One button after another

    /// All there is on the glass while they play, where one button goes and the next one comes.
    @MainActor private final class Glass {
        let game: Game
        private(set) var asked: [IslandEngine.Request] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 844, height: 390))

        /// - Parameter pace: how many times as long as in the game whatever has to be held has to
        ///   be held. It has to be for longer than a button takes to go.
        init(_ offer: Offer, pace: Double) throws {
            game = Game(container: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), pace: pace)
            (game.settings.who, game.settings.learned) = (.woman, Set(Lesson.allCases))
            // There is a picture, they go to the island, and they are there.
            show(offer)
            game.begin()
            show(offer)
            window.rootViewController = UIHostingController(rootView: PlayView(game: game))
            window.isHidden = false
            window.layoutIfNeeded()
            game.ask = { [unowned self] in asked.append($0) }
        }

        /// It is there at once. Whoever waited for the next picture would let all the other tests
        /// go first that are waiting for the main thread, and the button before it would be gone.
        func show(_ offer: Offer, _ aim: IslandReport.Aim = .none) {
            game.hear(IslandReport(offer: offer, carried: Stock(wood: 8, stone: 8), aim: aim, isPlaying: true, isDrawn: true))
            window.rootViewController?.view.setNeedsLayout()
            window.layoutIfNeeded()
        }

        /// Those that are there, and those that are still on their way out.
        var pads: [PressPad.Pad] {
            func find(_ view: UIView) -> [PressPad.Pad] { (view as? PressPad.Pad).map { [$0] } ?? view.subviews.flatMap(find) }
            return find(window)
        }

        func press(_ pad: PressPad.Pad) {
            let finger = Finger()
            finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
            pad.touchesBegan([finger], with: nil)
        }
    }

    /// **The last button takes half a second to go**, and does not take with it what they have
    /// begun on the next one by then. Whoever picks up the last stick for a fire goes straight on
    /// to lay it.
    @Test func whoGoesStraightOnToTheNextButtonIsLeftAlone() async throws {
        let glass = try Glass(Offer(tap: .take(ForagePoint(id: 7, x: 1, z: 1, kind: .loose(.wood)))), pace: 2), old = try #require(glass.pads.first)
        glass.show(Offer(hold: .buildFire))
        glass.press(try #require(glass.pads.first { $0 !== old }))
        #expect(glass.game.isHolding && glass.pads.contains { $0 === old }, "or this is about something else")
        #expect(await eventually { !glass.pads.contains { $0 === old } })
        #expect(await eventually { !glass.asked.isEmpty }, "it was let go of for them")
        #expect(glass.asked == [.build])
    }

    /// **One more thing to do with it is the same button.** Whoever comes to a stop with a log on their shoulder has a finger on it already.
    @Test func whatCanBeHeldAsWellIsTheSameButton() async throws {
        let glass = try Glass(Offer(tap: .putDown), pace: 0.1), pad = try #require(glass.pads.first)
        glass.press(pad)
        glass.show(Offer(tap: .putDown, hold: .buildShelter))
        #expect(glass.pads.count == 1 && glass.pads.first === pad)
        #expect(await eventually { !glass.asked.isEmpty })
        #expect(glass.asked == [.buildShelter])
        glass.show(Offer(tap: .putDown))
        #expect(glass.pads.count == 1 && glass.pads.first === pad)
    }

    // MARK: - Their spear

    /// **A finger on their spear turns the view, and can leave the glass anywhere:** it is there to aim with, and not to be kept still.
    @Test func aFingerOnTheirSpearGoesWhereItLikes() async throws {
        let glass = try Glass(.nothing, pace: 1), ready = IslandReport.Aim.aims(isReady: true, isOnQuarry: false)
        glass.show(.nothing, .atHand)
        let pad = try #require(glass.pads.first), finger = Finger()
        #expect(glass.pads.count == 1 && pad.bounds.width >= Theme.touch)
        finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
        pad.touchesBegan([finger], with: nil)
        glass.show(.nothing, ready)
        #expect(glass.asked == [.aim] && glass.pads.count == 1 && glass.pads.first === pad)
        let heading = glass.game.look.heading
        (finger.was, finger.at.x) = (finger.at, finger.at.x - 260)
        pad.touchesMoved([finger], with: nil)
        #expect(glass.game.look.heading != heading, "the view stands still")
        pad.touchesEnded([finger], with: nil)
        #expect(glass.asked == [.aim, .letGo])
    }

    /// A call takes the finger away, and the spear is not thrown.
    @Test func aFingerThatIsTakenOffTheirSpearDoesNotThrowIt() async throws {
        let glass = try Glass(.nothing, pace: 1)
        glass.show(.nothing, .atHand)
        let pad = try #require(glass.pads.first), finger = Finger()
        finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
        pad.touchesBegan([finger], with: nil)
        glass.show(.nothing, .aims(isReady: true, isOnQuarry: false))
        pad.touchesCancelled([finger], with: nil)
        #expect(glass.asked == [.aim, .lower])
    }

    /// Nor is it when the button goes, because they have a log on their shoulder all at once or are asleep. And both buttons can be there, neither on top of the other.
    @Test func theirSpearIsBesideTheOtherButton() async throws {
        let glass = try Glass(Offer(hold: .buildFire), pace: 5000)
        #expect(glass.pads.count == 1)
        glass.show(Offer(hold: .buildFire), .atHand)
        let places = glass.pads.map { $0.convert($0.bounds, to: glass.window) }
        try #require(places.count == 2)
        #expect(!places[0].intersects(places[1]), "\(places)")
        #expect(places.allSatisfy { glass.window.bounds.contains($0) }, "\(places)")
        let smaller = try #require(glass.pads.min { $0.bounds.width < $1.bounds.width })
        glass.press(smaller)
        #expect(glass.asked == [.aim])
        glass.show(Offer(hold: .buildFire))
        #expect(await eventually { glass.asked == [.aim, .lower] })
        #expect(!glass.game.isAiming)
    }

    /// A button that goes while they lean on it lets go. What they had begun is not done after it
    /// is no longer there to be done.
    @Test func aButtonThatGoesLetsGo() async throws {
        // So long that all the other tests are over before it is.
        let glass = try Glass(Offer(hold: .buildFire), pace: 5000)
        glass.press(try #require(glass.pads.first))
        #expect(glass.game.isHolding)
        glass.show(.nothing)
        #expect(await eventually { glass.pads.isEmpty })
        #expect(await eventually { !glass.game.isHolding })
        #expect(glass.asked.isEmpty)
    }
}
