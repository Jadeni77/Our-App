import SwiftUI

/// Everything on the screen while the island is being played: two thumbs, one
/// button when there is something to press it for, and a way out.
struct PlayView: View {
    let game: Game

    private var isLeftHanded: Bool { game.settings.isLeftHanded }

    var body: some View {
        ZStack {
            TouchLayer(game: game, isLeftHanded: isLeftHanded).ignoresSafeArea().accessibilityHidden(true)
            FailingView(needs: game.island.needs)

            ZStack(alignment: isLeftHanded ? .bottomLeading : .bottomTrailing) {
                Color.clear
                if let action = game.island.action {
                    ActionButton(game: game, action: action, isLeftHanded: isLeftHanded)
                        // A new thing to do is a new button: it comes in as one,
                        // and a press begun on the last one is not a press on it.
                        .id(action)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
            .animation(.spring(duration: 0.32, bounce: 0.25), value: game.island.action)

            if let hint = game.hint {
                HintView(lesson: hint, isLeftHanded: isLeftHanded).transition(.opacity).allowsHitTesting(false)
            }
            if let moment = game.moment {
                MomentView(moment: moment).transition(.opacity).allowsHitTesting(false)
            }

            Button {
                game.tap()
                game.pause()
            } label: {
                Image(systemName: "pause.fill").font(.footnote.weight(.semibold)).foregroundStyle(Theme.bone.opacity(0.85))
                    .frame(width: 34, height: 34).background(GlassDisc()).opacity(0.7)
                    .frame(width: 54, height: 54).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("farshore.pause", bundle: .module))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeftHanded ? .topLeading : .topTrailing)
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if let need = game.card { NeedCard(need: need) { game.putCardAway() }.transition(.opacity) }
            if game.isOut { BlackoutView(game: game) }
        }
        .animation(.easeInOut(duration: 0.6), value: game.hint)
        .animation(.easeInOut(duration: 0.9), value: game.moment)
        .animation(.easeInOut(duration: 0.45), value: game.card)
    }
}

/// The one button. It turns "there is a spring in reach" into "you drank from
/// it", and "there is room for a fire here" into a fire.
///
/// Some of what it offers has to be held (`ContextualAction.isHeld`), and shows
/// on the ground what it is about to do for as long as it is.
///
/// It does not assume it worked: `SurvivalDriver.take` and the engine's build
/// and put-out are the only authority on that (Moonshot M45).
struct ActionButton: View {
    let game: Game
    let action: ContextualAction
    let isLeftHanded: Bool

    @GestureState private var isDown = false
    @State private var filled = 0.0
    @State private var needsTelling = false

    /// A fire can go down almost anywhere, almost always. The offer is there and
    /// does not insist, or say a word, until the light goes or the cold gets in.
    private var isQuiet: Bool {
        guard case .buildFire = action else { return false }
        return game.island.hour < Moment.lowSunHour && game.island.needs.warmth > 0.6 && !isDown
    }
    private var size: CGFloat { isQuiet ? 62 : 78 }

    var body: some View {
        HStack(spacing: 14) {
            if !isLeftHanded { words }
            ZStack {
                GlassDisc(isPressed: isDown)
                Circle().trim(from: 0, to: filled)
                    .stroke(Theme.ember, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(1.5)
                ActionGlyph(action: action)
                    .foregroundStyle(isDown ? Theme.ember : Theme.bone)
                    .frame(width: size * 0.42, height: size * 0.42)
            }
            .frame(width: size, height: size)
            .opacity(isQuiet ? 0.72 : 1)
            .scaleEffect(isDown ? 0.92 : 1)
            .frame(width: 84, height: 84)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($isDown) { _, down, _ in down = true })
            if isLeftHanded { words }
        }
        .animation(.spring(duration: 0.25), value: isDown)
        .animation(.easeInOut(duration: 0.5), value: isQuiet)
        .onChange(of: isDown) { _, down in down ? press() : release() }
        .onDisappear { release() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label, bundle: .module))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { game.press(action) }
    }

    private var words: some View {
        VStack(alignment: isLeftHanded ? .leading : .trailing, spacing: 3) {
            Text(label, bundle: .module).lettering(18, .medium, relativeTo: .headline).tracking(1)
            if action.isHeld, needsTelling || isDown {
                Text("farshore.action.hold", bundle: .module).font(.footnote.weight(.medium)).foregroundStyle(Theme.ember)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(Theme.bone)
        .smoked()
        .opacity(isQuiet && !needsTelling ? 0 : 1)
        .animation(.easeInOut(duration: 0.2), value: needsTelling || isDown)
        .allowsHitTesting(false)
    }

    private func press() {
        game.lean(on: action)
        guard action.isHeld else { return }
        withAnimation(.linear(duration: Game.holding)) { filled = 1 }
    }

    private func release() {
        withAnimation(.easeOut(duration: 0.22)) { filled = 0 }
        // Let go too soon: say what it wants, once, and stop saying it.
        guard game.letGoOfTheButton() else { return }
        needsTelling = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            needsTelling = false
        }
    }

    /// Exhaustive over `ContextualAction`, so a fourth verb is a compiler error
    /// here until it is given a name.
    private var label: LocalizedStringKey {
        switch action {
        case .take(let point):
            switch point.action {
            case .drink: return "farshore.action.drink"
            case .eat: return "farshore.action.eat"
            case .pickUp(.wood): return "farshore.action.stick"
            case .pickUp(.stone): return "farshore.action.stone"
            }
        case .takeBack: return "farshore.action.takeBack"
        case .feed(_, let isOut): return isOut ? "farshore.action.light" : "farshore.action.feed"
        case .buildFire: return "farshore.action.buildFire"
        case .putOut(_, let isOut): return isOut ? "farshore.action.remove" : "farshore.action.putOut"
        }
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
            case .pickUp: Image(systemName: "hand.raised").resizable().scaledToFit()
            }
        case .takeBack: Image(systemName: "shippingbox").resizable().scaledToFit()
        case .feed: Image(systemName: "flame.fill").resizable().scaledToFit()
        case .buildFire: Image(systemName: "flame.fill").resizable().scaledToFit()
        case .putOut:
            Image(systemName: "flame").resizable().scaledToFit()
                .overlay { Capsule().frame(width: 2.5).rotationEffect(.degrees(45)).scaleEffect(1.12) }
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

/// A line across the sky, and gone again.
struct MomentView: View {
    let moment: Moment
    @State private var isShown = false

    var body: some View {
        MomentLine(moment: moment, isShown: isShown)
            .onAppear {
                withAnimation(.easeOut(duration: 1.6)) { isShown = true }
                // Gone again before anybody listening to the screen could have found it.
                AccessibilityNotification.Announcement(Bundle.module.localizedString(forKey: "farshore.moment." + moment.rawValue, value: nil, table: nil)).post()
            }
    }
}

/// The line itself. It is as large as the longest of them can be on the smallest phone. A
/// player who has asked for larger letters gets it no larger: it would break in the wrong
/// place, and leave one word on a row of its own.
struct MomentLine: View {
    let moment: Moment
    var isShown = true

    var body: some View {
        Text(named: "farshore.moment." + moment.rawValue)
            .lettering(27, .medium, relativeTo: .title)
            .tracking(2)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.bone)
            .smoked(0.8)
            .blur(radius: isShown ? 0 : 6)
            .scaleEffect(isShown ? 1 : 1.05)
            .opacity(isShown ? 1 : 0)
            // There is a button up there.
            .padding(.horizontal, 72)
            .padding(.top, 54)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// How to do something, shown where it is done: a ghost of the thumb, doing it.
struct HintView: View {
    let lesson: Lesson
    let isLeftHanded: Bool

    /// Walking is done with the thumb that is not looking.
    private var isOnTheLeft: Bool { (lesson == .look) == isLeftHanded }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                if lesson == .look {
                    Capsule().fill(.black.opacity(0.16)).strokeBorder(Theme.bone.opacity(0.6), lineWidth: 1.2).frame(width: 176, height: 46)
                } else {
                    Circle().fill(.black.opacity(0.16)).strokeBorder(Theme.bone.opacity(0.6), lineWidth: 1.2)
                        .frame(width: ThumbStick.reach * 2, height: ThumbStick.reach * 2)
                }
                Circle().fill(Theme.bone.opacity(0.9)).frame(width: 34, height: 34).shadow(color: .black.opacity(0.35), radius: 6)
                    .phaseAnimator([0.0, 1.0, 1.0, 0.0]) { thumb, t in
                        thumb.offset(x: lesson == .look ? (t - 0.5) * 118 : 0, y: lesson == .look ? 0 : -t * (lesson == .run ? ThumbStick.reach : 30))
                    } animation: { _ in .easeInOut(duration: 0.85) }
            }
            .frame(height: 112)
            Text(named: "farshore.hint." + lesson.rawValue)
                .lettering(17, .medium, relativeTo: .body)
                .tracking(1)
                .foregroundStyle(Theme.bone)
                .smoked()
        }
        .frame(width: 270)
        // Clear of the button, whose side of the screen looking is done on.
        .padding(.bottom, lesson == .look ? 112 : 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isOnTheLeft ? .bottomLeading : .bottomTrailing)
        .padding(.horizontal, lesson == .look ? 96 : 14)
        .accessibilityElement(children: .combine)
    }
}

/// The first time a need runs low: what it feels like, and what to do about it.
///
/// The one piece of teaching here that stops the game, and it *does* stop it: a
/// lesson you could die of while reading would teach something else.
struct NeedCard: View {
    let need: Need
    let onDismiss: () -> Void

    private var symbol: String {
        switch need {
        case .water: return "drop"
        case .food: return "leaf"
        case .warmth: return "flame"
        }
    }

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.ink.opacity(0.66), Theme.ink.opacity(0.88)], center: .center, startRadius: 40, endRadius: 460)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: symbol).font(.system(size: 34, weight: .ultraLight)).foregroundStyle(Theme.ember).accessibilityHidden(true)
                Text(named: "farshore.need.\(need.rawValue).first")
                    .lettering(23, .light, relativeTo: .title2)
                    .tracking(0.5)
                    .lineSpacing(9)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.bone)
                    .frame(maxWidth: 480)
                Button(action: onDismiss) { Text("farshore.card.dismiss", bundle: .module) }
                    .buttonStyle(OutlinePress())
                    .padding(.top, 6)
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isModal)
    }
}
