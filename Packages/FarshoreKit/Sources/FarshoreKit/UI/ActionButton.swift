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

    @State private var isDown = false
    @State private var filled = 0.0

    /// What it is about: what a tap does, and once it is being held, what that does.
    private var action: ContextualAction? { game.isHolding ? offer.hold : offer.main }

    /// A fire can go down almost anywhere, almost always. The offer is there and
    /// does not insist, or say a word, until the light goes or the cold gets in.
    private var isQuiet: Bool {
        guard offer.main == .buildFire else { return false }
        return game.island.hour < Moment.lowSunHour && game.island.needs.warmth > 0.6 && !isDown && game.reply == nil
    }
    /// Whether they have what it takes. The button is there all the same, or it could not say
    /// what is missing.
    private var isWithinReach: Bool { action.map { game.island.carried.covers($0.price) } ?? true }
    private var size: CGFloat { isQuiet ? 62 : 78 }

    var body: some View {
        HStack(spacing: 14) {
            if !isLeftHanded { words }
            ZStack {
                GlassDisc(isPressed: isDown)
                Circle().trim(from: 0, to: filled)
                    .stroke(Theme.ember, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(1.5)
                if let action {
                    ActionGlyph(action: action)
                        .foregroundStyle(isDown ? Theme.ember : Theme.bone)
                        .opacity(isWithinReach ? 1 : 0.5)
                        .frame(width: size * 0.42, height: size * 0.42)
                        .id(action)
                        .transition(.opacity)
                }
            }
            .frame(width: size, height: size)
            .opacity(isQuiet ? 0.72 : 1)
            .scaleEffect(isDown ? 0.92 : 1)
            .frame(width: Self.size, height: Self.size)
            .overlay { PressPad(isDown: { isDown = true; game.lean(on: offer) }, isLifted: { isDown = false; game.lift() }, isTaken: letGo) }
            if isLeftHanded { words }
        }
        .animation(.spring(duration: 0.25), value: isDown)
        .animation(.easeInOut(duration: 0.5), value: isQuiet)
        .animation(.easeInOut(duration: 0.18), value: game.isHolding)
        .onChange(of: game.isHolding) { _, isHolding in
            withAnimation(isHolding ? .linear(duration: Game.holding) : .easeOut(duration: 0.22)) { filled = isHolding ? 1 : 0 }
        }
        // It takes a while to go, and by then they may be leaning on the next one.
        .onDisappear { if isDown { letGo() } }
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
        isDown = false
        game.letGoOfTheButton()
    }

    private var words: some View {
        VStack(alignment: isLeftHanded ? .leading : .trailing, spacing: 6) {
            Text(named: "farshore.action." + (action?.name ?? "")).lettering(18, .medium, relativeTo: .headline).tracking(1)
                .contentTransition(.opacity)
            // It keeps its place while something else is said, or the words would jump.
            if let row = offer.main.flatMap({ StockRow(about: $0, carried: game.island.carried) }) { row.opacity(game.isHolding && offer.tap != nil ? 0 : 1) }
            if let note = Self.note(for: offer, reply: game.reply, isDown: isDown, carried: game.island.carried) {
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

    /// The small line under what it does: why it did not, or what else it can do.
    static func note(for offer: Offer, reply: Game.Reply?, isDown: Bool, carried: Stock) -> (name: String, isLoud: Bool)? {
        switch reply {
        case .missing(let what): return ("farshore.missing." + what.rawValue, true)
        case .awake(let why): return ("farshore.awake." + why.rawValue, true)
        case .hold where offer.tap == nil: return ("farshore.action.hold", true)
        case .hold, .aim, nil: break
        }
        guard let held = offer.hold else { return nil }
        // Nobody who is about to make an axe has to be told of a fire that they have too little for.
        if offer.tap != nil, !carried.covers(held.price) { return nil }
        if offer.tap != nil { return ("farshore.action.\(held.name).hold", isDown || reply == .hold) }
        return isDown ? ("farshore.action.hold", true) : nil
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
        case .cutDown: return "cutDown"
        case .stop: return "stop"
        case .lift: return "lift"
        case .putDown: return "putDown"
        case .burn(_, let isOut): return isOut ? "light" : "burn"
        case .buildShelter: return "buildShelter"
        case .placeLog: return "placeLog"
        case .takeLog: return "takeLog"
        case .sleep: return "sleep"
        case .getUp: return "getUp"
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

/// Their spear, for as long as it is on their back or over their shoulder. A finger that stays on it aims, and one that leaves it throws. It is there
/// nearly all of the time, so it does not insist, and does not say a word before somebody has only tapped it.
struct SpearButton: View {
    static let size: CGFloat = 62

    let game: Game
    let isLeftHanded: Bool

    var body: some View {
        HStack(spacing: 14) {
            if !isLeftHanded { note }
            ZStack {
                GlassDisc(isPressed: game.isAiming)
                SpearAcross().foregroundStyle(game.isAiming ? Theme.ember : Theme.bone).frame(width: Self.size * 0.46, height: Self.size * 0.46)
            }
            .frame(width: Self.size, height: Self.size)
            .opacity(game.isAiming ? 1 : 0.72)
            .scaleEffect(game.isAiming ? 0.92 : 1)
            .overlay { PressPad(isDown: game.aim, isLifted: game.throwIt, isTaken: game.putItAway, isMoved: game.turn) }
            if isLeftHanded { note }
        }
        .animation(.spring(duration: 0.25), value: game.isAiming)
        .animation(.easeInOut(duration: 0.2), value: game.reply)
        .onDisappear(perform: game.putItAway)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("farshore.action.throwSpear", bundle: .module))
        // Whoever has the screen read to them has to be able to leave a finger on it, too.
        .accessibilityDirectTouch()
    }

    @ViewBuilder private var note: some View {
        if game.reply == .aim { ButtonNote(name: "farshore.action.hold", isLoud: true).smoked().transition(.opacity).allowsHitTesting(false) }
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
            case .pickUp(.wood): Stick().aspectRatio(0.42, contentMode: .fit).rotationEffect(.degrees(38))
            case .pickUp: Stone(hasEdge: true).aspectRatio(1.18, contentMode: .fit)
            }
        case .takeBack: SticksInABundle()
        case .takeSpear: SpearBelow()
        case .takeMeat: Haunch().aspectRatio(Haunch.shape, contentMode: .fit).scaleEffect(1.14).rotationEffect(.degrees(32))
        case .takeWhole(.crab): CrabAbove().aspectRatio(CrabAbove.shape, contentMode: .fit)
        case .takeWhole(.hare): Image(systemName: "hare.fill").resizable().scaledToFit()
        case .roast: HaunchOverAFire()
        case .feed(_, let isOut): isOut ? AnyView(Image(systemName: "flame.fill").resizable().scaledToFit()) : AnyView(Campfire(sticks: 1))
        case .buildFire: Campfire()
        case .putOut(_, let isOut):
            Group { if isOut { Campfire(hasFlame: false) } else { Image(systemName: "flame").resizable().scaledToFit() } }
                .overlay { Capsule().frame(width: 2.5).rotationEffect(.degrees(45)).scaleEffect(1.12) }
        case .make(.axe): StoneAxe().aspectRatio(StoneAxe.shape, contentMode: .fit).rotationEffect(.degrees(24))
        case .make(.spear): SpearAcross()
        case .cutDown: FallingTree()
        case .stop: Image(systemName: "xmark").resizable().fontWeight(.semibold).scaledToFit().scaleEffect(0.72)
        case .lift: CutLog().aspectRatio(CutLog.shape, contentMode: .fit).rotationEffect(.degrees(-22))
        case .putDown: LogBelow(symbol: "arrow.down", weight: .bold, high: 0.42)
        case .burn(_, let isOut): isOut ? AnyView(Image(systemName: "flame.fill").resizable().scaledToFit()) : AnyView(LogBelow(symbol: "flame.fill", high: 0.56))
        case .buildShelter: LeanTo()
        case .placeLog: LogBelow(symbol: "plus", weight: .bold, high: 0.40)
        case .takeLog: LogBelow(symbol: "arrow.up", weight: .bold, high: 0.42)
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
