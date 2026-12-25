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
        func note(_ offer: Offer, _ reply: Game.Reply? = nil, isDown: Bool = false) -> String? {
            ActionButton.note(for: offer, reply: reply, isDown: isDown).map { ($0.isLoud ? "!" : "") + $0.name }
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
}
