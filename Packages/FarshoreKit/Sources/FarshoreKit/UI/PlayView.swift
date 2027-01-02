import SwiftUI

/// Everything on the screen while the island is being played: two thumbs, one
/// button when there is something to press it for, and a way out.
struct PlayView: View {
    let game: Game

    private var isLeftHanded: Bool { game.settings.isLeftHanded }
    /// With something in it that they could take.
    private var isAtARack: Bool { !game.island.shelf.isEmpty }

    var body: some View {
        ZStack {
            TouchLayer(game: game, isLeftHanded: isLeftHanded).ignoresSafeArea().accessibilityHidden(true)
            FailingView(needs: game.island.needs)

            // A card is read, and nothing else is there to be read or pressed under it.
            onTheGlass.opacity(game.card == nil ? 1 : 0).accessibilityHidden(game.card != nil)

            if let lesson = game.card { LessonCard(lesson: lesson) { game.putCardAway() }.transition(.opacity) }
            if game.isOut { BlackoutView(game: game) }
        }
        .animation(.easeInOut(duration: 0.6), value: game.hint)
        .animation(.easeInOut(duration: 0.9), value: game.moment)
        .animation(.easeInOut(duration: 0.6), value: game.gift)
        .animation(.easeInOut(duration: 0.45), value: game.card)
        .animation(.easeOut(duration: 0.2), value: game.island.aim)
    }

    /// Everything that comes and goes while they play.
    private var onTheGlass: some View {
        ZStack {
            ZStack(alignment: isLeftHanded ? .bottomLeading : .bottomTrailing) {
                Color.clear
                if game.island.offer != .nothing {
                    ActionButton(game: game, offer: game.island.offer, isLeftHanded: isLeftHanded)
                        // A new thing to do is a new button: it comes in as one,
                        // and a press begun on the last one is not a press on it.
                        // One more that can be held for is not: a finger may be there already.
                        .id(game.island.offer.main?.button)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
            .animation(.spring(duration: 0.32, bounce: 0.25), value: game.island.offer)

            ZStack(alignment: isLeftHanded ? .bottomLeading : .bottomTrailing) {
                Color.clear
                if game.isPackShown {
                    PackView(carried: game.island.carried, isFull: game.island.noRoomFor != nil, isLeftHanded: isLeftHanded).transition(.opacity)
                }
            }
            .padding(.horizontal, isAtARack ? 22 + (ActionButton.size + ShelfButtons.one) / 2 + ShelfButtons.between + ShelfButtons.one + 11 : 30)
            // Over whatever there can be under it. The button of their spade comes and goes with every step. At a rack there is no room over the buttons.
            .padding(.bottom, 20 + ActionButton.size + 18 + (isAtARack || game.island.aim == .none && !game.island.tools.contains(.spade) ? 0 : ToolButtons.size + 14))
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.35), value: game.isPackShown)

            ZStack(alignment: isLeftHanded ? .bottomLeading : .bottomTrailing) {
                Color.clear
                // The middle of the last stone is where the middle of their spear is.
                if isAtARack { ShelfButtons(game: game, isLeftHanded: isLeftHanded).padding((ToolButtons.size - ShelfButtons.one) / 2).transition(.opacity) } else {
                    ToolButtons(game: game, isLeftHanded: isLeftHanded).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: isAtARack)
            // The middle of the outer one is over the middle of the big one.
            .padding(.horizontal, 22 + (ActionButton.size - ToolButtons.size) / 2)
            .padding(.bottom, 20 + ActionButton.size + 12)

            if case .aims(let isReady, let isOnQuarry) = game.island.aim {
                AimDot(isReady: isReady, isOnQuarry: isOnQuarry).ignoresSafeArea().transition(.opacity).allowsHitTesting(false)
            }

            if let hint = game.hint {
                HintView(lesson: hint, isLeftHanded: isLeftHanded).transition(.opacity).allowsHitTesting(false)
            }
            if let gift = game.gift {
                GiftView(gift: gift).transition(.opacity).allowsHitTesting(false)
            } else if let moment = game.moment {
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
        }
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

/// What somebody else has left for them, where the hours are announced.
struct GiftView: View {
    let gift: Game.Gift

    /// What it is, larger than beside the buttons, but not so large that it gets under them on the smallest phone.
    static func row(_ what: Stock) -> (row: StockRow, scale: CGFloat) {
        let row = StockRow(what).inLines(from: .center)
        return (row, row.isLong ? 1.1 : 1.3)
    }

    var body: some View {
        let (row, scale) = Self.row(gift.what)
        VStack(spacing: 12) {
            // A name can be in any letters, and the font of the game has only those that the game itself needs.
            Text(verbatim: gift.said).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            row.scaleEffect(scale, anchor: .top)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .foregroundStyle(Theme.bone)
        .smoked(0.8)
        .padding(.horizontal, 72)
        .padding(.top, 50)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { AccessibilityNotification.Announcement(gift.said + ". " + row.said).post() }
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

/// The first time a need runs low, or a fire does: what is wrong, and what to do about it.
///
/// The one piece of teaching here that stops the game, and it *does* stop it: a
/// lesson you could die of while reading would teach something else.
struct LessonCard: View {
    let lesson: Lesson
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.ink.opacity(0.66), Theme.ink.opacity(0.88)], center: .center, startRadius: 40, endRadius: 460)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                mark.foregroundStyle(Theme.ember).frame(height: 44).accessibilityHidden(true)
                Text(named: "farshore.need.\(lesson.rawValue).first")
                    .lettering(23, .light, relativeTo: .title2)
                    .tracking(0.5)
                    .lineSpacing(9)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.bone)
                    // With the largest letters the longest of them has no room on a small phone, and what to do about it is its last line.
                    .minimumScaleFactor(0.7)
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

    @ViewBuilder private var mark: some View {
        switch lesson {
        case .food: symbol("leaf")
        case .warmth: symbol("flame")
        case .fire: Campfire(isLine: true).frame(width: 46)
        case .axe: StoneAxe().stroke(lineWidth: 1).aspectRatio(StoneAxe.shape, contentMode: .fit).rotationEffect(.degrees(24))
        case .spear: StoneSpear().stroke(lineWidth: 1).aspectRatio(StoneSpear.shape, contentMode: .fit).frame(height: 62).rotationEffect(.degrees(42))
        case .spade: StoneSpade().stroke(lineWidth: 1).aspectRatio(StoneSpade.shape, contentMode: .fit).frame(height: 56).rotationEffect(.degrees(28))
        case .rod: FishingRod().stroke(lineWidth: 1).frame(width: 52, height: 52)
        case .fishing: Bass(hasMarks: true).stroke(lineWidth: 1).aspectRatio(Bass.shape, contentMode: .fit).frame(width: 76)
        case .meat: Haunch().stroke(lineWidth: 1).aspectRatio(Haunch.shape, contentMode: .fit).frame(width: 54).rotationEffect(.degrees(32))
        case .root: RootWithLeaves().stroke(lineWidth: 1).frame(width: 50)
        case .shelter: LeanTo().stroke(lineWidth: 1).frame(width: 46)
        case .rack: StorageRack().stroke(lineWidth: 1).frame(width: 46)
        case .trap: HareTrap().stroke(lineWidth: 1).frame(width: 50)
        default: symbol("drop")
        }
    }

    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.system(size: 34, weight: .ultraLight)) }
}
