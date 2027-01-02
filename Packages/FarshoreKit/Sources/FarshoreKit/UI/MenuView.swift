import SwiftUI

/// Everything that is said over the island when it is not being played: the
/// title, the character, the pause, and whatever is opened from either.
///
/// One shape for all of them: words down the left, and beside them, when
/// something has been opened, a sheet at the right. The words stay put, so
/// nothing is ever more than one press from where it was found.
struct MenuView: View {
    let game: Game

    private var isTitle: Bool { game.phase == .title }
    private var isPaused: Bool { game.pages.first == .pause }
    private var sheet: Game.Page? { game.pages.last.flatMap { $0 == .pause ? nil : $0 } }

    var body: some View {
        ZStack {
            if isPaused {
                Theme.ink.opacity(0.42).ignoresSafeArea().transition(.opacity)
            }
            if isTitle || isPaused {
                LinearGradient(colors: [Theme.ink.opacity(0.62), Theme.ink.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(maxWidth: 520).frame(maxWidth: .infinity, alignment: .leading)
                    .ignoresSafeArea().allowsHitTesting(false).transition(.opacity)
            }
            // Anywhere that is neither the words nor the sheet puts the sheet away.
            if sheet != nil {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { game.putSheetAway() }.accessibilityHidden(true)
            }
            Group {
                if isTitle { TitleView(game: game, open: sheet).transition(.opacity) }
                if game.phase == .choosing { WhoView(game: game).transition(.opacity) }
                if isPaused { PauseView(game: game, open: sheet).transition(.move(edge: .leading).combined(with: .opacity)) }
            }
            .dynamicTypeSize(...Theme.largestText)
            if let sheet {
                Sheet(game: game, page: sheet)
                    .dynamicTypeSize(...Theme.largestInASheet)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.08), value: game.pages)
    }
}

/// The name, and the way in.
struct TitleView: View {
    let game: Game
    var open: Game.Page?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Lockup()
                    // Their own needs no name.
                    if !game.sharing.island.isFirst { Text(verbatim: game.sharing.island.title).font(.callout.weight(.medium)).foregroundStyle(Theme.bone.opacity(0.9)).liftedOffTheScene() }
                }
                // A sheet comes in over the end of a long name.
                .opacity(open == nil ? 1 : 0)
                Spacer(minLength: 12)
                VStack(alignment: .leading, spacing: 2) {
                    MenuItem(key: game.hasPlayed ? "farshore.title.continue" : "farshore.title.begin", isMain: true) { game.begin() }
                    if game.sharing.isOffered { MenuItem(key: "farshore.menu.share", isChosen: open == .sharing) { game.turn(to: .sharing) } }
                    MenuItem(key: "farshore.menu.settings", isChosen: open != nil && open != .sharing) { game.turn(to: .settings) }
                }
            }
            .padding(.leading, 34)
            .padding(.vertical, 30)
            Spacer(minLength: 0)
        }
    }
}

/// The name in both its scripts: the one you read, large, and the other under it.
struct Lockup: View {
    @State private var isShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Letters(named: "farshore.title", gap: isShown ? 14 : 34).font(.lettering(66, .light, relativeTo: .largeTitle))
            Letters(named: "farshore.title.other", gap: isShown ? 9 : 16).font(.lettering(17, .medium, relativeTo: .title3)).opacity(0.86)
        }
        .foregroundStyle(Theme.bone)
        .liftedOffTheScene()
        .opacity(isShown ? 1 : 0)
        .blur(radius: isShown ? 0 : 8)
        .onAppear { withAnimation(.easeOut(duration: 2.4).delay(0.5)) { isShown = true } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Which of the two to play, the first time only. They stand there while it is
/// decided.
struct WhoView: View {
    let game: Game

    private var who: Person.Who { game.settings.who ?? .woman }

    var body: some View {
        ZStack(alignment: .trailing) {
            LinearGradient(colors: [.clear, Theme.ink.opacity(0.62)], startPoint: .leading, endPoint: .trailing)
                .frame(maxWidth: 560).frame(maxWidth: .infinity, alignment: .trailing)
                .ignoresSafeArea().allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                Text("farshore.who.title", bundle: .module)
                    .lettering(29, .light, relativeTo: .title)
                    .tracking(3)
                    .foregroundStyle(Theme.bone)
                    .liftedOffTheScene()
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 16)
                choice(.woman, "farshore.who.woman")
                choice(.man, "farshore.who.man")
                Button { game.choose() } label: { Text("farshore.who.confirm", bundle: .module) }
                    .buttonStyle(OutlinePress())
                    .padding(.top, 24)
            }
            .frame(width: 330, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private func choice(_ one: Person.Who, _ key: LocalizedStringKey) -> some View {
        MenuItem(key: key, isChosen: who == one) {
            game.tap()
            game.settings.who = one
        }
        .accessibilityAddTraits(who == one ? .isSelected : [])
    }
}

/// How things stand, and what can be done about it.
struct PauseView: View {
    let game: Game
    var open: Game.Page?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A small phone has no room for it beside a sheet, and half a word
            // is worse than none.
            ViewThatFits(in: .horizontal) {
                standing(isSmall: false)
                standing(isSmall: true)
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 0) {
                MenuItem(key: "farshore.pause.resume", isMain: true) { game.resume() }
                MenuItem(key: "farshore.menu.guide", isChosen: open == .guide) { game.turn(to: .guide) }
                MenuItem(key: "farshore.menu.settings", isChosen: open != nil && open != .guide) { game.turn(to: .settings) }
                MenuItem(key: "farshore.pause.leave") { Task { await game.leave() } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 34)
        .padding(.trailing, open == nil ? 0 : Sheet.width)
        .padding(.vertical, 26)
    }

    /// - Parameter isSmall: with what they have drawn smaller, or there is no room for all that it can be.
    private func standing(isSmall: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(named: "farshore.hour." + FeelingRules.Hour(timeOfDay: game.island.hour).rawValue)
                .lettering(38, .light, relativeTo: .largeTitle)
                .tracking(5)
            FeelingsLine(needs: game.island.needs)
            CompanyLine(others: game.sharing.others)
            if game.island.carried != .none || !game.island.tools.isEmpty { HavingsRow(tools: game.island.tools, carried: game.island.carried, isSmall: isSmall).opacity(0.9).padding(.top, 4) }
        }
        .foregroundStyle(Theme.bone)
        .liftedOffTheScene(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Their tools and everything that they carry, beside one another.
struct HavingsRow: View {
    let tools: Set<Tool>, carried: Stock
    /// So that all that anybody can have is in one line on the smallest phone.
    let isSmall: Bool

    var body: some View {
        let scale: CGFloat = isSmall ? 0.76 : 1
        InLessRoom(scale: scale) { row.scaleEffect(scale, anchor: .topLeading) }
    }

    private var row: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if tools.contains(.axe) {
                StoneAxe().aspectRatio(StoneAxe.shape, contentMode: .fit).frame(height: 21).rotationEffect(.degrees(24)).padding(.trailing, 2)
                    .accessibilityElement().accessibilityLabel(Text("farshore.pack.axe", bundle: .module))
            }
            if tools.contains(.spear) {
                StoneSpear().aspectRatio(StoneSpear.shape, contentMode: .fit).frame(height: 27).rotationEffect(.degrees(24)).padding(.trailing, 4)
                    .accessibilityElement().accessibilityLabel(Text("farshore.pack.spear", bundle: .module))
            }
            if tools.contains(.spade) {
                StoneSpade().aspectRatio(StoneSpade.shape, contentMode: .fit).frame(height: 25).rotationEffect(.degrees(24)).padding(.trailing, 4)
                    .accessibilityElement().accessibilityLabel(Text("farshore.pack.spade", bundle: .module))
            }
            if tools.contains(.rod) { FishingRod().frame(width: 23, height: 23).padding(.trailing, 2).accessibilityElement().accessibilityLabel(Text("farshore.pack.rod", bundle: .module)) }
            StockRow(carried)
        }
    }

    /// What is drawn smaller takes as much room as before, unless somebody says otherwise.
    private struct InLessRoom: Layout {
        let scale: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
            return CGSize(width: size.width * scale, height: size.height * scale)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: bounds.origin, proposal: .unspecified) }
    }
}

/// Who else is on the island, or when somebody was there last. Nothing if nobody ever was.
struct CompanyLine: View {
    let others: [SharedRecord.Member]

    var body: some View {
        if let words = Self.words(others) { Text(verbatim: words).font(.callout.weight(.medium)).foregroundStyle(Theme.bone.opacity(0.8)) }
    }

    static func words(_ others: [SharedRecord.Member], now: Date = Date()) -> String? {
        let there = others.filter { Sharing.isThere($0, at: now) }.map(\.name)
        if !there.isEmpty { return SharingList.line("farshore.pause.company \(there.formatted(.list(type: .and).locale(.ofTheGame)))") }
        return others.max { $0.seenAt < $1.seenAt }.map { SharingList.line("farshore.pause.company.last \($0.name) \(SharingList.ago($0.seenAt, now: now))") }
    }
}

/// "A little thirsty · hungry · warm." What a person says when you ask.
struct FeelingsLine: View {
    let needs: SurvivalState

    var body: some View {
        HStack(spacing: 10) {
            ForEach([Need.water, .food, .warmth], id: \.self) { need in
                let feeling = FeelingRules.feeling(needs.value(of: need))
                Text(named: "farshore.feeling.\(need.rawValue).\(feeling)")
                    .foregroundStyle(feeling <= .low ? Theme.ember : Theme.bone.opacity(0.8))
                if need != .warmth { Circle().fill(Theme.bone.opacity(0.4)).frame(width: 3, height: 3).accessibilityHidden(true) }
            }
        }
        .font(.callout.weight(.medium))
    }
}
