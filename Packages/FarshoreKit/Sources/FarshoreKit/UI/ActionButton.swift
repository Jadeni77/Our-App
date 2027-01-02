import SwiftUI

/// The one button. It turns "there is a spring in reach" into "you drank from
/// it", and "there is room for a fire here" into a fire.
///
/// Some of what it offers has to be held (`ContextualAction.isHeld`), and shows
/// on the ground what it is about to do for as long as it is. At a fire it is two things
/// at once: a tap puts a stick on it, and holding puts it out.
///
/// It does not assume it worked: `SurvivalDriver` and the engine's build
/// and put-out are the only authority on that (Moonshot M45).
struct ActionButton: View {
    static let size: CGFloat = 84

    let game: Game
    let offer: Offer
    let isLeftHanded: Bool

    @State private var finger: Game.Finger?
    private var isDown: Bool { finger != nil }

    /// Whether it is this one that they lean on. Their spade has another.
    private var isHolding: Bool { game.isHolding(offer) }
    /// What it is about: what a tap does, and once it is being held, what that does.
    private var action: ContextualAction? { isHolding ? offer.hold : offer.main }

    /// A fire can go down almost anywhere, almost always. The offer is there and
    /// does not insist, or say a word, until the light goes or the cold gets in. Nor does the one
    /// to build a rack beside it, until they have what it takes.
    static func isQuiet(_ offer: Offer, _ island: IslandReport, reply: Game.Reply?, isDown: Bool) -> Bool {
        guard !isDown, reply?.isBesideASmallOne ?? true else { return false }
        switch offer.main {
        case .buildFire: return island.hour < Moment.lowSunHour && island.needs.warmth > 0.6
        case .buildRack: return !island.carried.covers(RackRules.price)
        // They watch the float, and not this.
        case .strike: return !isCalling(island)
        default: return false
        }
    }
    private var isQuiet: Bool { Self.isQuiet(offer, game.island, reply: game.reply, isDown: isDown) }
    /// Whether there is a fish on the line that has to be pulled up before it lets go. That is over in a moment, and nothing else here is.
    static func isCalling(_ island: IslandReport) -> Bool { island.line.state == .waits(isUnder: true) }
    private var isCalling: Bool { Self.isCalling(game.island) }
    /// Whether they have what it takes. The button is there all the same, or it could not say
    /// what is missing. And whether it is right to go on with it: not while a fish is off to one side.
    static func isWithinReach(_ action: ContextualAction?, _ island: IslandReport) -> Bool {
        if case .putIn(_, let load) = action, load == .none { return false }
        if action == .haul, case .fights(isDashing: true, _) = island.line.state { return false }
        return action.map { island.carried.covers($0.price) } ?? true
    }
    private var size: CGFloat { isQuiet ? 62 : 78 }

    var body: some View {
        HStack(spacing: 14) {
            if !isLeftHanded { words }
            ZStack {
                GlassDisc(isPressed: isDown)
                // Nothing fills up where there is nothing to wait for.
                HoldRing(isHeld: isHolding && offer.hold?.goesOn != true)
                Circle().strokeBorder(Theme.ember, lineWidth: 3.5).opacity(isCalling ? 1 : 0)
                if let action {
                    ActionGlyph(action: action)
                        .foregroundStyle(isDown || isCalling ? Theme.ember : Theme.bone)
                        .opacity(Self.isWithinReach(action, game.island) ? 1 : 0.5)
                        .frame(width: size * 0.42, height: size * 0.42)
                        .id(action.button)
                        .transition(.opacity)
                }
            }
            .frame(width: size, height: size)
            .opacity(isQuiet ? 0.72 : 1)
            .scaleEffect(isDown ? 0.92 : isCalling ? 1.06 : 1)
            .frame(width: Self.size, height: Self.size)
            .overlay { PressPad(isDown: { finger = game.lean(on: offer) }, isLifted: { finger.map(game.lift); finger = nil }, isTaken: letGo) }
            if isLeftHanded { words }
        }
        .animation(.spring(duration: 0.25), value: isDown)
        .animation(isCalling ? .spring(duration: 0.18, bounce: 0.4) : .easeInOut(duration: 0.5), value: isQuiet)
        .animation(.easeInOut(duration: 0.18), value: isHolding)
        .animation(.easeInOut(duration: 0.12), value: game.island.line.state)
        // It takes a while to go, and by then they may be leaning on the next one.
        .onDisappear(perform: letGo)
        // Nobody finds it in time who has to look for it first.
        .onChange(of: calls) { _, calls in
            if let calls { AccessibilityNotification.Announcement(Bundle.module.localizedString(forKey: calls, value: nil, table: nil)).post() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(named: "farshore.action." + (offer.main?.name ?? "")))
        .accessibilityValue(Text(verbatim: offer.main.flatMap { StockRow(about: $0, carried: game.island.carried)?.said } ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { offer.main.map(game.press) }
        .accessibilityActions {
            if offer.tap != nil, let held = offer.hold { Button { game.press(held) } label: { Text(named: "farshore.action." + held.name) } }
        }
    }

    private func letGo() {
        finger.map(game.takeOff)
        finger = nil
    }

    /// What there is to be done at once, if anything.
    private var calls: String? { isCalling ? "farshore.action.strike" : Self.note(onTheLine: game.island.line.state) }

    private var words: some View {
        VStack(alignment: isLeftHanded ? .leading : .trailing, spacing: 6) {
            Text(named: "farshore.action." + (action?.name ?? "")).lettering(18, .medium, relativeTo: .headline).tracking(1)
                .contentTransition(.opacity)
            // It keeps its place while something else is said, or the words would jump.
            if let row = offer.main.flatMap({ StockRow(about: $0, carried: game.island.carried) }) { row.inLines(from: isLeftHanded ? .leading : .trailing).opacity(isHolding && offer.tap != nil ? 0 : 1) }
            if let note = Self.note(for: offer, game.island, reply: game.reply, isDown: isDown) {
                ButtonNote(name: note.name, isLoud: note.isLoud).id(note.name).transition(.opacity)
            }
        }
        .foregroundStyle(Theme.bone)
        .smoked()
        .opacity(isQuiet ? 0 : 1)
        .animation(.easeInOut(duration: 0.2), value: isDown)
        .animation(.easeInOut(duration: 0.2), value: game.reply)
        .allowsHitTesting(false)
    }

    /// What somebody is told who does the wrong thing with a fish on the hook.
    private static func note(onTheLine state: Hooking.State) -> String? {
        if case .fights(_, let note?) = state { "farshore.fishing." + note.rawValue } else { nil }
    }

    /// The small line under what it does: why it did not, or what else it can do.
    static func note(for offer: Offer, _ island: IslandReport, reply: Game.Reply?, isDown: Bool) -> (name: String, isLoud: Bool)? {
        switch reply {
        case .missing(let what): return ("farshore.missing." + what.rawValue, true)
        case .awake(let why): return ("farshore.awake." + why.rawValue, true)
        case .full: return ("farshore.rack.full", true)
        case .hold where offer.tap == nil: return ("farshore.action.hold", true)
        case .hold, .aim, .level, .lots, .noRoom, nil: break
        }
        if case .putIn(_, let load)? = offer.tap, load == .none { return ("farshore.rack.full", isDown) }
        guard let held = offer.hold else { return nil }
        if held == .haul { return note(onTheLine: island.line.state).map { ($0, true) } }
        // Nobody who is about to make an axe has to be told of a fire that they have too little for.
        if offer.tap != nil, !island.carried.covers(held.price) { return nil }
        if offer.tap != nil { return ("farshore.action.\(held.name).hold", isDown || reply == .hold) }
        if isDown { return ("farshore.action.hold", true) }
        // Why it takes more than a tap.
        if case .uproot = held { return ("farshore.unripe", false) }
        return nil
    }
}

/// How long a button has been held, round the edge of it.
struct HoldRing: View {
    let isHeld: Bool
    @State private var filled = 0.0

    var body: some View {
        Circle().trim(from: 0, to: filled)
            .stroke(Theme.ember, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .rotationEffect(.degrees(-90)).padding(1.5)
            .onChange(of: isHeld) { _, isHeld in
                withAnimation(isHeld ? .linear(duration: Game.holding) : .easeOut(duration: 0.22)) { filled = isHeld ? 1 : 0 }
            }
    }
}

/// The small line itself.
struct ButtonNote: View {
    let name: String, isLoud: Bool

    var body: some View { Text(named: name).font(.subheadline.weight(.semibold)).foregroundStyle(isLoud ? Theme.ember : Theme.bone.opacity(0.92)) }
}

extension ContextualAction {
    /// What the texts call it, after `farshore.action.`. Exhaustive, so that another verb is a
    /// compiler error here until it has a name.
    var name: String {
        switch self {
        case .take(let point):
            switch point.action {
            case .drink: return "drink"
            case .eat: return "eat"
            case .pullUp: return "pullUp"
            case .pickUp(.wood): return "stick"
            case .pickUp: return "stone"
            }
        case .takeBack: return "takeBack"
        case .takeSpear: return "takeSpear"
        case .takeMeat: return "takeMeat"
        case .takeWhole(.crab): return "takeCrab"
        case .takeWhole(.hare): return "takeHare"
        case .roast: return "roast"
        case .feed(_, let isOut): return isOut ? "light" : "feed"
        case .buildFire: return "buildFire"
        case .putOut(_, let isOut): return isOut ? "remove" : "putOut"
        case .make(.axe): return "makeAxe"
        case .make(.spear): return "makeSpear"
        case .make(.spade): return "makeSpade"
        case .make(.rod): return "makeRod"
        case .fish: return "fish"
        case .strike: return "strike"
        case .haul: return "haul"
        case .cutDown: return "cutDown"
        case .stop: return "stop"
        case .lift: return "lift"
        case .putDown: return "putDown"
        case .burn(_, let isOut): return isOut ? "light" : "burn"
        case .buildShelter: return "buildShelter"
        case .placeLog: return "placeLog"
        case .takeLog: return "takeLog"
        case .buildRack: return "buildRack"
        case .putIn: return "putIn"
        case .takeOut(_, let supply): return "takeOut." + supply.rawValue
        case .takeLots: return "takeLots"
        case .takeDown: return "takeDown"
        case .buildTrap: return "buildTrap"
        case .takeFromTrap: return "takeFromTrap"
        case .takeTrapDown: return "takeTrapDown"
        case .sleep: return "sleep"
        case .getUp: return "getUp"
        case .dig: return "dig"
        case .level: return "level"
        case .plant: return "plant"
        case .uproot: return "pullUp"
        }
    }
}

/// Where the finger is, told apart from where it only was. A tap at a fire is not known to
/// have been one until the finger leaves (`Game.lean`), and a call that comes in is not the
/// finger leaving. SwiftUI's own gestures say that it is over, and not which of the two it was.
struct PressPad: UIViewRepresentable {
    let isDown: () -> Void, isLifted: () -> Void, isTaken: () -> Void
    /// The finger has gone that far, in points. Where that is what it is there for, it can leave the glass anywhere.
    var isMoved: ((SIMD2<Double>) -> Void)?

    func makeUIView(context: Context) -> Pad { Pad() }
    func updateUIView(_ pad: Pad, context: Context) { (pad.isDown, pad.isLifted, pad.isTaken, pad.isMoved) = (isDown, isLifted, isTaken, isMoved) }

    final class Pad: UIView {
        var isDown: () -> Void = {}, isLifted: () -> Void = {}, isTaken: () -> Void = {}, isMoved: ((SIMD2<Double>) -> Void)?
        /// How far off the button a finger can have slid and still have meant it, in points.
        static let slack: CGFloat = 40

        /// It is round.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { away(point) <= bounds.width / 2 }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { isDown() }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let isMoved, let touch = touches.first else { return }
            // Of the glass, and not of the button: that gives way a little under the finger.
            let at = touch.location(in: nil), was = touch.previousLocation(in: nil)
            isMoved(SIMD2(at.x - was.x, at.y - was.y))
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            let isOnIt = isMoved != nil || touches.first.map { away($0.location(in: self)) <= bounds.width / 2 + Self.slack } ?? false
            isOnIt ? isLifted() : isTaken()
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { isTaken() }

        private func away(_ point: CGPoint) -> CGFloat { hypot(point.x - bounds.midX, point.y - bounds.midY) }
    }
}

/// What they have on their back that has a button of its own, over the big one: their spear, and beside it their spade. Each has its place, and keeps it
/// whether the other one is there or not. They do not insist, and there is not a word beside them before there is a finger on one.
struct ToolButtons: View {
    static let size: CGFloat = 62, between: CGFloat = 14

    let game: Game
    let isLeftHanded: Bool

    @State private var onTheSpade: Game.Finger?
    private var isOnTheSpade: Bool { onTheSpade != nil }

    var body: some View {
        HStack(spacing: Self.between) {
            if !isLeftHanded { note }
            ForEach(isLeftHanded ? [Tool.spear, .spade] : [.spade, .spear], id: \.self) { tool in
                ZStack {
                    Color.clear
                    if tool == .spear, game.island.aim != .none { SpearButton(game: game).transition(.scale(scale: 0.7).combined(with: .opacity)) }
                    // While they stand where there is something to be dug. A tap digs a hole, and a finger that stays on it makes the ground level.
                    if tool == .spade, game.island.spade != .nothing { SmallButton(game: game, offer: game.island.spade, finger: $onTheSpade).transition(.opacity) }
                }
                .frame(width: Self.size, height: Self.size)
            }
            if isLeftHanded { note }
        }
        .animation(.spring(duration: 0.32, bounce: 0.25), value: game.island.aim == .none)
        // It comes whenever they stand still, and is not to catch the eye each time.
        .animation(.easeInOut(duration: 0.35), value: game.island.spade == .nothing)
        .animation(.easeInOut(duration: 0.2), value: game.reply)
        .animation(.easeInOut(duration: 0.2), value: isOnTheSpade)
    }

    @ViewBuilder private var note: some View {
        if let name = Self.note(reply: game.reply, isOnTheSpade: isOnTheSpade && game.island.spade.hold != nil) {
            ButtonNote(name: name, isLoud: true).smoked().id(name).transition(.opacity).allowsHitTesting(false)
        }
    }

    /// The small line beside them: what a finger has to stay there for, or why that cannot be done.
    static func note(reply: Game.Reply?, isOnTheSpade: Bool) -> String? {
        switch reply {
        case .aim, .level(nil): return "farshore.action.hold"
        case .level(let why?): return "farshore.level." + why.rawValue
        case .hold, .missing, .awake, .full, .lots, .noRoom, nil: return isOnTheSpade ? "farshore.action.level.hold" : nil
        }
    }
}

/// Their spear, for as long as it is on their back or over their shoulder. A finger that stays on it aims, and one that leaves it throws.
struct SpearButton: View {
    let game: Game

    var body: some View {
        ZStack {
            GlassDisc(isPressed: game.isAiming)
            SpearAcross().foregroundStyle(game.isAiming ? Theme.ember : Theme.bone).frame(width: ToolButtons.size * 0.46, height: ToolButtons.size * 0.46)
        }
        .opacity(game.isAiming ? 1 : 0.72)
        .scaleEffect(game.isAiming ? 0.92 : 1)
        .overlay { PressPad(isDown: game.aim, isLifted: game.throwIt, isTaken: game.putItAway, isMoved: game.turn) }
        .animation(.spring(duration: 0.25), value: game.isAiming)
        .onDisappear(perform: game.putItAway)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("farshore.action.throwSpear", bundle: .module))
        // Whoever has the screen read to them has to be able to leave a finger on it, too.
        .accessibilityDirectTouch()
    }
}

/// What can be had out of the rack that they stand at, over the big button that puts everything into it. Each kind has its place and keeps it, whether there is any of the
/// others or not. A tap takes one of them, and a finger that stays on it as many as they can carry.
struct ShelfButtons: View {
    let game: Game
    let isLeftHanded: Bool

    @State private var fingers: [Supply: Game.Finger] = [:]

    /// How large each of them is, and how far from the next one. They are smaller than those of their tools: on the smallest phone three of them have to go on top of one another
    /// between the big one and the one that stops the game.
    static let one: CGFloat = 54, between: CGFloat = 10
    /// From the top down, and from the middle of the picture to the thumb. Over the topmost is the one that stops the game.
    private static let places: [[Supply?]] = [[.fish, nil], [.meat, .root], [.wood, .stone]]
    /// Without the upper ones while there is nothing there, or the word over them would be far from the buttons that it belongs to.
    private var rows: ArraySlice<[Supply?]> {
        let first = Self.places.firstIndex { $0.contains { $0.map { game.island.shelf[$0] != nil } ?? false } }
        return Self.places[(first ?? Self.places.count - 1)...]
    }

    var body: some View {
        // What they have on them is shown beside these: see `PlayView`.
        VStack(alignment: isLeftHanded ? .leading : .trailing, spacing: 8) {
            note.padding(isLeftHanded ? .leading : .trailing, rows.first?.contains(nil) == true ? Self.one + Self.between : 0)
            VStack(spacing: Self.between) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: Self.between) {
                        ForEach(isLeftHanded ? row.reversed() : row, id: \.self) { supply in
                            ZStack {
                                Color.clear
                                if let supply, let offer = game.island.shelf[supply] {
                                    SmallButton(game: game, offer: offer, isWithinReach: PackRules.hasRoom(for: supply, beside: game.island.carried), size: Self.one, finger: $fingers[supply]).transition(.opacity)
                                }
                            }
                            .frame(width: Self.one, height: Self.one)
                        }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: Set(game.island.shelf.keys))
        .animation(.easeInOut(duration: 0.2), value: game.reply)
        .animation(.easeInOut(duration: 0.2), value: fingers.isEmpty)
    }

    private var note: some View {
        let note = Self.note(reply: game.reply, isDown: !fingers.isEmpty)
        // One fades into the other in the same place.
        return ZStack(alignment: isLeftHanded ? .leading : .trailing) { ButtonNote(name: note.name, isLoud: note.isLoud).smoked().id(note.name).transition(.opacity) }.allowsHitTesting(false)
    }

    /// The small line over them: what they are for, and with a finger on one of them what it has to stay there for, or why that cannot be done.
    static func note(reply: Game.Reply?, isDown: Bool) -> (name: String, isLoud: Bool) {
        switch reply {
        case .noRoom: return ("farshore.pack.full", true)
        case .lots: return ("farshore.action.takeLots.hold", true)
        case .hold, .aim, .level, .missing, .awake, .full, nil: return isDown ? ("farshore.action.takeLots.hold", true) : ("farshore.action.takeOut", false)
        }
    }
}

/// One of those over the big one, with what a tap does on it, and what holding it does once it is being held.
struct SmallButton: View {
    let game: Game
    let offer: Offer
    /// Whether it can be done. It is there all the same, or it could not say why not.
    var isWithinReach = true
    var size = ToolButtons.size
    @Binding var finger: Game.Finger?
    private var isDown: Bool { finger != nil }

    private var isHolding: Bool { game.isHolding(offer) }

    var body: some View {
        ZStack {
            GlassDisc(isPressed: isDown)
            HoldRing(isHeld: isHolding)
            if let action = isHolding ? offer.hold : offer.main {
                ActionGlyph(action: action).foregroundStyle(isDown ? Theme.ember : Theme.bone).opacity(isWithinReach ? 1 : 0.5)
                    .frame(width: size * 0.46, height: size * 0.46).id(action).transition(.opacity)
            }
        }
        .opacity(isDown ? 1 : 0.72)
        .scaleEffect(isDown ? 0.92 : 1)
        .overlay { PressPad(isDown: { finger = game.lean(on: offer) }, isLifted: { finger.map(game.lift); finger = nil }, isTaken: letGo) }
        .animation(.spring(duration: 0.25), value: isDown)
        .animation(.easeInOut(duration: 0.18), value: isHolding)
        .onDisappear(perform: letGo)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(named: "farshore.action." + (offer.main?.name ?? "")))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { offer.main.map(game.press) }
        .accessibilityActions {
            if offer.tap != nil, let held = offer.hold { Button { game.press(held) } label: { Text(named: "farshore.action." + held.name) } }
        }
    }

    private func letGo() {
        finger.map(game.takeOff)
        finger = nil
    }
}

/// Where the spear goes: the middle of the picture. It is faint until they have drawn back, and lights up on an animal that it can hit.
struct AimDot: View {
    let isReady: Bool, isOnQuarry: Bool

    var body: some View {
        Circle()
            .fill(isOnQuarry ? Theme.ember : Theme.bone)
            .frame(width: 6, height: 6)
            .shadow(color: .black.opacity(0.7), radius: 2)
            .scaleEffect(isOnQuarry ? 1.4 : 1)
            .opacity(isReady ? 1 : 0.4)
            .animation(.easeOut(duration: 0.15), value: isOnQuarry)
            .animation(.easeOut(duration: 0.2), value: isReady)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }
}

struct ActionGlyph: View {
    let action: ContextualAction

    var body: some View {
        switch action {
        case .take(let point):
            switch point.action {
            case .drink: Image(systemName: "drop.fill").resizable().scaledToFit()
            case .eat: Berries()
            case .pullUp: RootWithLeaves()
            case .pickUp(.wood): Stick().aspectRatio(0.42, contentMode: .fit).rotationEffect(.degrees(38))
            case .pickUp: Stone(hasEdge: true).aspectRatio(1.18, contentMode: .fit)
            }
        case .takeBack: SticksInABundle()
        case .takeSpear: SpearBelow()
        case .takeMeat: Haunch().aspectRatio(Haunch.shape, contentMode: .fit).scaleEffect(1.14).rotationEffect(.degrees(32))
        case .takeWhole(.crab): CrabAbove().aspectRatio(CrabAbove.shape, contentMode: .fit)
        case .takeWhole(.hare): Image(systemName: "hare.fill").resizable().scaledToFit()
        case .roast(_, let food): OverAFire(food: food)
        case .feed(_, let isOut): isOut ? AnyView(Image(systemName: "flame.fill").resizable().scaledToFit()) : AnyView(Campfire(sticks: 1))
        case .buildFire: Campfire()
        case .putOut(_, let isOut):
            Group { if isOut { Campfire(hasFlame: false) } else { Image(systemName: "flame").resizable().scaledToFit() } }
                .overlay { Capsule().frame(width: 2.5).rotationEffect(.degrees(45)).scaleEffect(1.12) }
        case .make(.axe): StoneAxe().aspectRatio(StoneAxe.shape, contentMode: .fit).rotationEffect(.degrees(24))
        case .make(.spear): SpearAcross()
        case .make(.spade), .dig: SpadeAcross()
        case .make(.rod), .fish: FishingRod()
        case .strike: RodPulledUp()
        case .haul: FishingRod(end: .fish)
        case .level: SpadeOnALine()
        case .plant: RootInTheEarth()
        case .uproot: RootWithLeaves()
        case .cutDown: FallingTree()
        case .stop: Image(systemName: "xmark").resizable().fontWeight(.semibold).scaledToFit().scaleEffect(0.72)
        case .lift: CutLog().aspectRatio(CutLog.shape, contentMode: .fit).rotationEffect(.degrees(-22))
        case .putDown: LogBelow(symbol: "arrow.down", weight: .bold, high: 0.42)
        case .burn(_, let isOut): isOut ? AnyView(Image(systemName: "flame.fill").resizable().scaledToFit()) : AnyView(LogBelow(symbol: "flame.fill", high: 0.56))
        case .buildShelter: LeanTo()
        case .placeLog: LogBelow(symbol: "plus", weight: .bold, high: 0.40)
        case .takeLog: LogBelow(symbol: "arrow.up", weight: .bold, high: 0.42)
        case .buildRack: StorageRack()
        case .putIn: IntoTheRack()
        case .takeOut(_, let supply): FromTheRack(supply: supply, isAll: false)
        case .takeLots(_, let supply): FromTheRack(supply: supply, isAll: true)
        case .takeDown: StorageRack(look: .gone)
        case .buildTrap: HareTrap()
        case .takeTrapDown: HareTrap(isGone: true)
        case .takeFromTrap: Image(systemName: "hare.fill").resizable().scaledToFit()
        case .sleep: Image(systemName: "moon.zzz.fill").resizable().scaledToFit()
        case .getUp: Image(systemName: "sun.horizon.fill").resizable().scaledToFit()
        }
    }
}

/// Three berries and a leaf. There is no symbol for what grows here.
struct Berries: Shape {
    func path(in box: CGRect) -> Path {
        var path = Path()
        let r = min(box.width, box.height)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.midX + (x - 0.5) * r, y: box.midY + (y - 0.5) * r) }
        for (x, y, size) in [(0.27, 0.66, 0.40), (0.70, 0.76, 0.40), (0.60, 0.38, 0.36)] as [(CGFloat, CGFloat, CGFloat)] {
            let middle = at(x, y), half = size * r / 2
            path.addEllipse(in: CGRect(x: middle.x - half, y: middle.y - half, width: half * 2, height: half * 2))
        }
        path.move(to: at(0.40, 0.30))
        path.addQuadCurve(to: at(0.02, 0.06), control: at(0.08, 0.34))
        path.addQuadCurve(to: at(0.40, 0.30), control: at(0.36, 0.02))
        return path
    }
}
