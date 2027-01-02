import simd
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
        // How many there are left to be planted.
        let roots = StockRow(about: .plant, carried: Stock(wood: 5, root: 3))
        #expect(roots?.have.root == 3 && roots?.places == Stock(root: 3))
        #expect(StockRow(Stock(wood: 3, stone: 40)).places == Stock(wood: 3, stone: PackRules.most))
        // What a rack is built from. And what goes into it, which need not be all that they carry.
        #expect(row(.buildRack, 3, 7) == [Stock(wood: 3, stone: 7), RackRules.price])
        #expect(row(.putIn(fire, Stock(wood: 2, meat: 1)), 5, 7) == [Stock(wood: 2, meat: 1), Stock(wood: 2, meat: 1)])
        #expect(row(.buildTrap, 7, 2) == [Stock(wood: 7, stone: 2), TrapRules.price] && row(.takeFromTrap(fire), 5, 7) == nil && row(.takeTrapDown(fire), 5, 7) == nil)
        #expect(row(.make(.rod), 3, 7) == [Stock(wood: 3, stone: 7), Tool.rod.price] && row(.fish, 5, 7) == nil && row(.strike, 5, 7) == nil && row(.haul, 5, 7) == nil)
        #expect(row(.putIn(fire, .none), 5, 7) == nil && row(.takeOut(fire, .wood), 5, 7) == nil && row(.takeDown(fire), 5, 7) == nil)
    }

    /// **However much it is, there is room for it on the smallest phone:** what somebody has left does not get under the small buttons, and what goes in stays on the side of the button.
    @Test(arguments: [Stock(wood: 3, meat: 2), Stock(stone: 2, meat: 8), Stock(wood: 1, stone: 2, meat: 8), Stock(meat: 16, root: 16), Stock(wood: 2, fish: 8), Stock(fish: 16, root: 16), Stock(meat: 7, fish: 4),
                      Stock(meat: 16, fish: 16), Stock(meat: 5, fish: 5, root: 5), RackRules.room]) func howeverMuchItIsThereIsRoomForIt(what: Stock) throws {
        func width(_ row: StockRow) -> CGFloat { UIHostingController(rootView: row.fixedSize()).sizeThatFits(in: CGSize(width: 2_000, height: 400)).width }
        let phone: CGFloat = 667, buttons = 22 + (ActionButton.size + ShelfButtons.one) / 2 + ShelfButtons.between + ShelfButtons.one, (gift, scale) = GiftView.row(what)
        #expect(width(gift) * scale < phone - 2 * buttons, "\(width(gift)) times \(scale)")
        #expect(scale > 1)
        let all = Supply.allCases.reduce(into: Stock.none) { $0[$1] = min(what[$1], PackRules.most) }, load = try #require(StockRow(about: .putIn(fire, all), carried: all)).inLines(from: .trailing)
        #expect(width(load) < phone / 2 - 30, "\(width(load))")
        for row in [gift, load] {
            #expect(row.lines.flatMap { $0 } == Supply.allCases.filter { what[$0] > 0 }, "something is left out, or is there twice")
            // What one eats is not in a line with what one builds with, unless it is not much.
            let many = Supply.allCases.reduce(0) { $0 + row.places[$1] }, mixed = row.lines.filter { line in line.contains { $0.isFood } && line.contains { !$0.isFood } }
            #expect(many > 10 ? mixed.isEmpty : row.lines.count == 1, "\(row.lines)")
            #expect(row.lines.count <= 3, "\(row.lines)")
        }
        #expect(StockRow(what).lines.count == 1)
    }

    /// **All that they have fits beside one another on the page that they stop at**, on the smallest phone too, and as far from that edge as from the other one: what has no room there is not
    /// to be seen at all.
    @Test func whatTheyHaveHasRoomWhereTheyStop() {
        func size(_ tools: Set<Tool>, _ carried: Stock, isSmall: Bool = false) -> CGSize { UIHostingController(rootView: HavingsRow(tools: tools, carried: carried, isSmall: isSmall)).sizeThatFits(in: CGSize(width: 2_000, height: 375)) }
        let all = Supply.allCases.reduce(into: Stock.none) { $0[$1] = PackRules.most }, most = size(Set(Tool.allCases), all, isSmall: true), little = size([.axe], Stock(wood: 3, stone: 2))
        #expect(most.width <= 667 - 2 * 34 && most.width > 500 && most.height < 30, "\(most)")
        #expect(little.width > 60 && little.width < 130, "\(little)")
        // Each of the tools is in it.
        for tool in Tool.allCases { #expect(size(Set(Tool.allCases).subtracting([tool]), Stock(wood: 3)).width < size(Set(Tool.allCases), Stock(wood: 3)).width - 4, "\(tool)") }
    }

    /// For whoever has the screen read to them there is no way round a number.
    @Test func theRowCanBeReadOut() {
        #expect(StockRow(about: .buildFire, carried: Stock(wood: 2, stone: 5))?.said == "Sticks: 2 of 4, Stones: 5")
        #expect(StockRow(Stock(wood: 1)).said == "Sticks: 1")
    }

    @Test func theSmallLineSaysWhyNotOrWhatElse() {
        func note(_ offer: Offer, _ reply: Game.Reply? = nil, isDown: Bool = false, carried: Stock = .none, line: Hooking.State = .none) -> String? {
            ActionButton.note(for: offer, IslandReport(carried: carried, line: .init(state: line)), reply: reply, isDown: isDown).map { ($0.isLoud ? "!" : "") + $0.name }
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
        // One that is not ripe can only be pulled up by somebody who means it. That says why, and who has a finger on it knows what to do.
        let young = Offer(hold: .uproot(ForagePoint(id: -1, x: 0, z: 0, kind: .crop(isRipe: false))))
        #expect(note(young) == "farshore.unripe" && note(young, isDown: true) == "!farshore.action.hold" && note(young, .hold) == "!farshore.action.hold")
        // With room for another one beside it the button is about that one, and the line about the one that is there.
        #expect(note(Offer(tap: .plant, hold: young.hold)) == "farshore.action.pullUp.hold")
        // Except when they have too little for that.
        let both = Offer(tap: .make(.axe), hold: .buildFire)
        #expect(note(both, carried: FireRules.price) == "farshore.action.buildFire.hold" && note(both, isDown: true, carried: FireRules.price) == "!farshore.action.buildFire.hold")
        #expect(note(both, carried: Tool.axe.price) == nil && note(both, isDown: true, carried: Tool.axe.price) == nil)
        // A rack that has no room for what they carry says so, and aloud to whoever tries.
        let full = Offer(tap: .putIn(fire, .none)), store = Offer(tap: .putIn(fire, Stock(wood: 1)), hold: .takeDown(fire))
        #expect(note(full) == "farshore.rack.full" && note(full, isDown: true) == "!farshore.rack.full" && note(full, .full) == "!farshore.rack.full")
        #expect(note(store) == "farshore.action.takeDown.hold" && note(Offer(tap: store.tap)) == nil)
        // Only whoever does the wrong thing with a fish on the hook is told something. That it has to be held they know by then, or are told just that.
        let haul = Offer(hold: .haul)
        for isDown in [false, true] {
            #expect(note(haul, isDown: isDown, line: .fights(isDashing: isDown, note: nil)) == nil)
            #expect(note(haul, isDown: isDown, line: .fights(isDashing: true, note: .letGo)) == "!farshore.fishing.letGo" && note(haul, isDown: isDown, line: .fights(isDashing: false, note: .hold)) == "!farshore.fishing.hold")
        }
        #expect(note(Offer(tap: .strike), line: .waits(isUnder: true)) == nil && note(Offer(tap: .fish), line: .isIdle) == nil)
        // What is said beside the small buttons is not said here too.
        #expect(note(store, .noRoom) == "farshore.action.takeDown.hold" && note(store, .lots) == "farshore.action.takeDown.hold" && note(build, .noRoom) == nil)
    }

    /// A fire can go down almost anywhere. By day the offer is only there, and what one of their tools has to say for itself is no reason to say more.
    @Test func aFireIsOfferedWithoutAWord() throws {
        func isQuiet(_ reply: Game.Reply?, hour: Double = 0.3, warmth: Double = 1, isDown: Bool = false, carried: Stock = .none, _ offer: Offer = Offer(hold: .buildFire)) -> Bool {
            ActionButton.isQuiet(offer, IslandReport(needs: SurvivalState(warmth: warmth, water: 1, food: 1), carried: carried, hour: hour), reply: reply, isDown: isDown)
        }
        #expect(isQuiet(nil) && isQuiet(.aim) && isQuiet(.level(nil)) && isQuiet(.level(.already)))
        #expect(!isQuiet(.hold) && !isQuiet(.missing(.wood)))
        #expect(!isQuiet(nil, hour: 0.8) && !isQuiet(nil, warmth: 0.5) && !isQuiet(nil, isDown: true) && !isQuiet(nil, Offer(tap: .takeBack, hold: .buildFire)))
        // Nor does a rack at every fire that has none, as long as they could not build it. At any hour.
        let rack = Offer(hold: .buildRack)
        #expect(isQuiet(nil, rack) && isQuiet(nil, hour: 0.8, warmth: 0.5, rack) && isQuiet(.noRoom, rack) && isQuiet(.lots, rack))
        #expect(!isQuiet(nil, carried: RackRules.price, rack) && !isQuiet(.missing(.wood), rack) && !isQuiet(nil, isDown: true, rack))
    }

    /// **While they wait there is nothing beside the float that asks to be looked at.** The button is there, small, and says what it does when there is something to pull up.
    @Test func aFloatIsWatchedInPeace() {
        func island(_ line: Hooking.State) -> IslandReport { IslandReport(line: .init(state: line)) }
        func isQuiet(_ line: Hooking.State, _ offer: Offer = Offer(tap: .strike), isDown: Bool = false) -> Bool { ActionButton.isQuiet(offer, island(line), reply: nil, isDown: isDown) }
        #expect(isQuiet(.waits(isUnder: false)) && !isQuiet(.waits(isUnder: true)) && !isQuiet(.waits(isUnder: false), isDown: true))
        #expect(!isQuiet(.fights(isDashing: false, note: nil), Offer(hold: .haul)) && !isQuiet(.isIdle, Offer(tap: .fish)) && !isQuiet(.none, Offer(tap: .fish)))
        // And it is lit for as long as there is one on it that they have to pull up.
        #expect(ActionButton.isCalling(island(.waits(isUnder: true))))
        for line in [Hooking.State.none, .isBusy, .waits(isUnder: false), .fights(isDashing: true, note: nil), .isIdle] { #expect(!ActionButton.isCalling(island(line)), "\(line)") }
    }

    /// A fish that is off to one side is not to be pulled at, and the button looks like that.
    @Test func whatWouldBeWrongLooksLikeIt() {
        func isWithinReach(_ action: ContextualAction, carried: Stock = .none, line: Hooking.State = .none) -> Bool { ActionButton.isWithinReach(action, IslandReport(carried: carried, line: .init(state: line))) }
        #expect(isWithinReach(.haul, line: .fights(isDashing: false, note: nil)) && !isWithinReach(.haul, line: .fights(isDashing: true, note: nil)))
        #expect(isWithinReach(.fish) && isWithinReach(.strike, line: .waits(isUnder: false)))
        #expect(isWithinReach(.buildFire, carried: FireRules.price) && !isWithinReach(.buildFire, carried: Stock(wood: 1)))
        #expect(isWithinReach(.putIn(fire, .one(.wood))) && !isWithinReach(.putIn(fire, .none)))
    }

    // MARK: - A finger on it

    /// The button on a screen of its own, and everything it goes on to ask of the island.
    @MainActor private final class Screen {
        let game: Game
        private(set) var asked: [IslandEngine.Request] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))

        init(_ offer: Offer) throws {
            game = Game(islands: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), pace: 1)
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
        let window: UIWindow

        /// - Parameters:
        ///   - pace: how many times as long as in the game whatever has to be held has to be held. It has to be for longer than a button takes to go.
        ///   - bar: what the bar at the lower edge takes of it. There is nothing at the upper one while a phone is on its side; the one that the tests run on stands upright,
        ///     and has its clock there.
        init(_ offer: Offer, pace: Double, size: CGSize = CGSize(width: 844, height: 390), bar: CGFloat = 21) throws {
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
            game = Game(islands: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")), pace: pace)
            (game.settings.who, game.settings.learned) = (.woman, Set(Lesson.allCases))
            // There is a picture, they go to the island, and they are there.
            show(offer)
            game.begin()
            show(offer)
            let host = UIHostingController(rootView: PlayView(game: game).safeAreaPadding(.bottom, bar))
            host.safeAreaRegions = []
            window.rootViewController = host
            window.isHidden = false
            window.layoutIfNeeded()
            game.ask = { [unowned self] in asked.append($0) }
        }

        /// It is there at once. Whoever waited for the next picture would let all the other tests
        /// go first that are waiting for the main thread, and the button before it would be gone.
        func show(_ offer: Offer, _ aim: IslandReport.Aim = .none, spade: Offer = .nothing, shelf: [Supply: Offer] = [:], line: Hooking.State = .none, carried: Stock = Stock(wood: 8, stone: 8)) {
            game.hear(IslandReport(offer: offer, carried: carried, spade: spade, shelf: shelf, aim: aim, line: .init(state: line), isPlaying: true, isDrawn: true))
            window.rootViewController?.view.setNeedsLayout()
            window.layoutIfNeeded()
        }

        /// Those that are there, and those that are still on their way out.
        var pads: [PressPad.Pad] {
            func find(_ view: UIView) -> [PressPad.Pad] { (view as? PressPad.Pad).map { [$0] } ?? view.subviews.flatMap(find) }
            return find(window)
        }

        @discardableResult func press(_ pad: PressPad.Pad) -> Finger {
            let finger = Finger()
            finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
            pad.touchesBegan([finger], with: nil)
            return finger
        }

        func place(_ pad: PressPad.Pad) -> CGRect { pad.convert(pad.bounds, to: window) }

        /// Where they are when nothing moves any more, from left to right.
        func places(_ many: Int) async -> [CGRect] {
            var last: [CGRect] = []
            for _ in 0..<80 {
                let now = pads.map(place).sorted { ($0.midX, $0.midY) < ($1.midX, $1.midY) }
                // They come in smaller than they are.
                if now.count == many, now == last, now.allSatisfy({ $0.width >= Theme.touch }) { break }
                last = now
                try? await Task.sleep(for: .milliseconds(50))
            }
            return last
        }

        /// Whether all of them can be seen, can be hit, and are not taken for another one.
        func areApart(_ places: [CGRect]) -> Bool {
            places.enumerated().allSatisfy { n, place in
                window.bounds.contains(place) && place.width >= Theme.touch && places.dropFirst(n + 1).allSatisfy { !place.insetBy(dx: -8, dy: -8).intersects($0) }
            }
        }
    }

    /// **How much goes in makes it no other button.** It would go out and come in again with every stick that they take, right beside the finger.
    @Test func theButtonOfTheRackStaysWhileTheyTakeThingsOut() throws {
        let rack = UUID(), glass = try Glass(Offer(tap: .putIn(rack, .none)), pace: 1), pad = try #require(glass.pads.first)
        for n in 1...4 {
            glass.show(Offer(tap: .putIn(rack, Stock(wood: n))), carried: Stock(wood: n))
            #expect(glass.pads.count == 1 && glass.pads.first === pad)
        }
        glass.show(Offer(tap: .putIn(UUID(), Stock(wood: 4))), carried: Stock(wood: 4))
        #expect(glass.pads.contains { $0 !== pad }, "that is another rack")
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

    /// **With a fish on the hook it is the same button as before that**, and the finger that has pulled up the rod is still on it.
    @Test func whatPullsUpPullsInAsWell() async throws {
        let glass = try Glass(Offer(tap: .strike), pace: 0.05), pad = try #require(glass.pads.first)
        glass.show(Offer(tap: .strike), line: .waits(isUnder: true))
        #expect(glass.pads.count == 1 && glass.pads.first === pad)
        let finger = glass.press(pad)
        #expect(glass.asked == [.strike])
        glass.show(Offer(hold: .haul), line: .fights(isDashing: false, note: nil))
        #expect(glass.pads.count == 1 && glass.pads.first === pad && glass.game.heldFor == .haul)
        // It can go on for much longer than any other button has to be held.
        try? await Task.sleep(for: .milliseconds(250))
        glass.show(Offer(hold: .haul), line: .fights(isDashing: true, note: nil))
        #expect(glass.pads.count == 1 && glass.pads.first === pad && glass.game.heldFor == .haul && glass.asked == [.strike])
        pad.touchesEnded([finger], with: nil)
        #expect(!glass.game.isHolding && glass.game.reply == nil)
        // It is out of the water. The button goes, and the next one is another one.
        glass.show(.nothing, line: .isBusy)
        glass.show(Offer(tap: .fish), line: .isIdle)
        #expect(glass.pads.contains { $0 !== pad })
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

    // MARK: - Their spade

    /// **Three buttons, and each has its place.** The one of their spade is where it is whether they have a spear or not, and on the side of the thumb.
    @Test func theirSpadeHasAPlaceOfItsOwn() async throws {
        let onSoil = Offer(tap: .dig, hold: .level)
        for isLeftHanded in [false, true] {
            let glass = try Glass(Offer(hold: .buildFire), pace: 5000)
            glass.game.settings.isLeftHanded = isLeftHanded
            glass.show(Offer(hold: .buildFire), .atHand, spade: onSoil)
            let all = await glass.places(3)
            try #require(all.count == 3, "\(all)")
            #expect(glass.areApart(all), "\(all)")
            let spade = try #require(isLeftHanded ? all.last : all.first)
            glass.show(Offer(hold: .buildFire), spade: onSoil)
            let two = await glass.places(2), alone = try #require(isLeftHanded ? two.last : two.first)
            #expect(simd_distance(SIMD2(alone.midX, alone.midY), SIMD2(spade.midX, spade.midY)) < 1, "\(spade), and without a spear \(alone)")
        }
    }

    /// A finger that leaves it has asked for a hole, and one that is taken away for nothing.
    @Test func aFingerOnTheirSpade() async throws {
        let onSoil = Offer(tap: .dig, hold: .level)
        for isTaken in [false, true] {
            let glass = try Glass(.nothing, pace: 5000)
            glass.show(.nothing, spade: onSoil)
            let pad = try #require(glass.pads.first), finger = Finger()
            finger.at = CGPoint(x: pad.bounds.midX, y: pad.bounds.midY)
            pad.touchesBegan([finger], with: nil)
            #expect(glass.asked.isEmpty)
            isTaken ? pad.touchesCancelled([finger], with: nil) : pad.touchesEnded([finger], with: nil)
            #expect(glass.asked == (isTaken ? [] : [.dig]))
        }
        // They walk off with a finger on it.
        let glass = try Glass(.nothing, pace: 0.2)
        glass.show(.nothing, spade: onSoil)
        glass.press(try #require(glass.pads.first))
        #expect(await eventually { glass.game.isHolding })
        glass.show(.nothing)
        #expect(await eventually { glass.pads.isEmpty })
        #expect(!glass.game.isHolding && glass.asked.isEmpty)
    }

    /// **There can be a finger on each of them.** The one that came last counts, and whether the other one leaves or is taken away makes no difference to it.
    @Test(arguments: [false, true]) func aFingerOnTheOtherButtonIsNotThisOne(isTaken: Bool) async throws {
        for isTheSpadeFirst in [false, true] {
            let glass = try Glass(atAFire, pace: 0.4)
            glass.show(atAFire, spade: Offer(tap: .dig, hold: .level))
            let pads = glass.pads.sorted { $0.bounds.width < $1.bounds.width }
            try #require(pads.count == 2)
            let (first, last) = isTheSpadeFirst ? (pads[0], pads[1]) : (pads[1], pads[0]), finger = Finger()
            finger.at = CGPoint(x: first.bounds.midX, y: first.bounds.midY)
            first.touchesBegan([finger], with: nil)
            glass.press(last)
            isTaken ? first.touchesCancelled([finger], with: nil) : first.touchesEnded([finger], with: nil)
            #expect(glass.asked.isEmpty)
            #expect(await eventually { !glass.asked.isEmpty }, "it was let go of for them")
            #expect(glass.asked == [isTheSpadeFirst ? .putOut(fire) : .level])
        }
    }

    /// Beside their tools there is nothing to be read until there is a finger on one of them.
    @Test func whatIsSaidBesideTheirTools() {
        func note(_ reply: Game.Reply? = nil, isOnTheSpade: Bool = false) -> String? { ToolButtons.note(reply: reply, isOnTheSpade: isOnTheSpade) }
        #expect(note() == nil && note(.hold) == nil && note(.missing(.wood)) == nil)
        #expect(note(.aim) == "farshore.action.hold" && note(.level(nil)) == "farshore.action.hold")
        #expect(note(isOnTheSpade: true) == "farshore.action.level.hold")
        #expect(note(.level(.already), isOnTheSpade: true) == "farshore.level.already" && note(.level(.impossible)) == "farshore.level.impossible")
    }

    // MARK: - What is on the rack

    private func shelf(_ kinds: [Supply] = Supply.allCases) -> [Supply: Offer] {
        Dictionary(uniqueKeysWithValues: kinds.map { ($0, Offer(tap: .takeOut(fire, $0), hold: .takeLots(fire, $0))) })
    }

    /// **Every kind has its own place**, whether the others are there or not: nobody has to look for the button that they have just pressed. They are beside the big one and in
    /// the place of their tools, on the smallest phones too: one of them has no bar at its lower edge, and one that is no higher has.
    @Test(arguments: [(CGSize(width: 844, height: 390), 21), (CGSize(width: 812, height: 375), 21), (CGSize(width: 667, height: 375), 0)] as [(CGSize, CGFloat)])
    func everyKindHasItsPlace(size: CGSize, bar: CGFloat) async throws {
        let store = Offer(tap: .putIn(fire, Stock(wood: 1)), hold: .takeDown(fire))
        for isLeftHanded in [false, true] {
            let glass = try Glass(store, pace: 5000, size: size, bar: bar)
            glass.game.settings.isLeftHanded = isLeftHanded
            glass.show(store, .atHand, spade: Offer(tap: .dig, hold: .level), shelf: shelf(), carried: .none)
            let all = await glass.places(6)
            try #require(all.count == 6, "\(all)")
            #expect(glass.areApart(all), "\(all)")
            // And none of them is under the one that stops the game, nor right below it.
            let stop = CGRect(x: isLeftHanded ? 12 : size.width - 12 - 54, y: 10, width: 54, height: 54)
            #expect(all.allSatisfy { !$0.insetBy(dx: -6, dy: -6).intersects(stop) }, "\(all)")
            /// By what a tap on it asks for.
            var own: [Supply: CGRect] = [:]
            for pad in glass.pads {
                pad.touchesEnded([glass.press(pad)], with: nil)
                if case .takeOut(fire, let supply, isAll: false)? = glass.asked.last { own[supply] = glass.place(pad) }
            }
            let (wood, stone, meat, root, fish) = (try #require(own[.wood]), try #require(own[.stone]), try #require(own[.meat]), try #require(own[.root]), try #require(own[.fish]))
            #expect(wood.midY == stone.midY && meat.midY == root.midY && meat.maxY < wood.minY && wood.midX == meat.midX && stone.midX == root.midX)
            #expect(fish.midX == meat.midX && fish.maxY < meat.minY)
            #expect((wood.midX < stone.midX) != isLeftHanded)
            for kind in Supply.allCases {
                glass.show(store, .atHand, shelf: shelf([kind]), carried: .none)
                let two = await glass.places(2), alone = try #require(two.min { $0.width < $1.width }), there = try #require(own[kind])
                #expect(simd_distance(SIMD2(alone.midX, alone.midY), SIMD2(there.midX, there.midY)) < 1, "\(kind): \(there), and alone \(alone)")
            }
            // Nothing there to take: their tools are back, in the very same place. A finger that comes down there now was meant for the last stone.
            glass.show(store, .atHand, carried: .none)
            let back = await glass.places(2), spear = try #require(back.min { $0.width < $1.width }), count = glass.asked.count
            #expect(simd_distance(SIMD2(spear.midX, spear.midY), SIMD2(stone.midX, stone.midY)) < 1, "\(stone), and the spear \(spear)")
            glass.press(try #require(glass.pads.min { $0.bounds.width < $1.bounds.width }))
            #expect(glass.asked.count == count)
        }
    }

    /// **The word over them is right over those that there are,** and not where the food would be if there was any.
    @Test func theWordIsWhereTheButtonsAre() throws {
        let glass = try Glass(.nothing, pace: 5000)
        func height(_ kinds: [Supply]) -> CGFloat {
            glass.show(.nothing, shelf: shelf(kinds))
            return UIHostingController(rootView: ShelfButtons(game: glass.game, isLeftHanded: false)).sizeThatFits(in: CGSize(width: 1_000, height: 1_000)).height
        }
        let (all, low, meat, root, fish) = (height(Supply.allCases), height([.wood, .stone]), height([.meat]), height([.wood, .root]), height([.fish])), step = ShelfButtons.one + ShelfButtons.between
        #expect(abs(meat - low - step) < 0.5 && root == meat && abs(fish - low - 2 * step) < 0.5 && all == fish, "\(all), \(low), \(meat), \(root), \(fish)")
    }

    /// A tap takes one. A finger that stays takes as many as they can carry, and whoever walks off with a finger on it has taken nothing.
    @Test func aFingerOnWhatIsOnTheRack() async throws {
        let glass = try Glass(.nothing, pace: 5000)
        glass.show(.nothing, shelf: shelf([.meat]))
        let pad = try #require(glass.pads.first), finger = glass.press(pad)
        #expect(glass.asked.isEmpty)
        pad.touchesEnded([finger], with: nil)
        #expect(glass.asked == [.takeOut(fire, .meat, isAll: false)])

        for isGone in [false, true] {
            let glass = try Glass(.nothing, pace: 0.2)
            glass.show(.nothing, shelf: shelf([.meat]))
            glass.press(try #require(glass.pads.first))
            #expect(await eventually { glass.game.isHolding })
            if isGone {
                glass.show(.nothing)
                #expect(await eventually { glass.pads.isEmpty })
                #expect(!glass.game.isHolding && glass.asked.isEmpty)
            } else {
                #expect(await eventually { !glass.asked.isEmpty })
                #expect(glass.asked == [.takeOut(fire, .meat, isAll: true)])
            }
        }
    }

    /// Beside them it says what they are for. With a finger on one of them, what it has to stay there for.
    @Test func whatIsSaidBesideTheRack() {
        func note(_ reply: Game.Reply? = nil, isDown: Bool = false) -> String {
            let note = ShelfButtons.note(reply: reply, isDown: isDown)
            return (note.isLoud ? "!" : "") + note.name
        }
        #expect(note() == "farshore.action.takeOut" && note(isDown: true) == "!farshore.action.takeLots.hold" && note(.lots) == "!farshore.action.takeLots.hold")
        #expect(note(.noRoom) == "!farshore.pack.full" && note(.noRoom, isDown: true) == "!farshore.pack.full")
        // What the big button has to say is said beside that one.
        for reply in [Game.Reply.hold, .full, .missing(.wood), .awake(.early)] where !reply.isBesideASmallOne { #expect(note(reply) == "farshore.action.takeOut") }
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
