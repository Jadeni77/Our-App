import SwiftUI
import UniformTypeIdentifiers

/// Who else is on the island, how somebody gets there, and to which island they go themselves.
struct SharingList: View {
    let game: Game
    /// Whether they were asked if they mean it.
    @State private var isAsking = false
    /// The link that is on its way to somebody.
    @State private var letter: Letter?
    @FocusState private var isNaming: Bool

    private var sharing: Sharing { game.sharing }
    private var isShared: Bool { sharing.share?.isOn == true }
    private var isHost: Bool { sharing.share?.place.owner == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if sharing.isPossible {
                if let invitation = sharing.invitation { invited(invitation) } else {
                    if isShared { together } else { alone }
                    pasting
                }
            }
            if sharing.islands.count > 1 { islands }
        }
        .animation(.easeInOut(duration: 0.25), value: sharing.step)
        .animation(.easeInOut(duration: 0.25), value: sharing.problem)
        .animation(.easeInOut(duration: 0.25), value: isAsking)
        .sheet(item: $letter) { Sending(letter: $0).presentationDetents([.medium, .large]).ignoresSafeArea() }
        #if DEBUG
        .onAppear {
            isAsking = Stage.current?["ask"] == 1
            if Stage.current?["send"] == 1 { send() }
        }
        #endif
    }

    // MARK: - Nobody else is on it

    private var alone: some View {
        VStack(alignment: .leading, spacing: 16) {
            line(sharing.share?.since == nil ? "farshore.share.about" : "farshore.share.ended")
            nameRow
            Button { if hasName() { send() } } label: { Text("farshore.share.invite", bundle: .module) }
                .buttonStyle(OutlinePress()).disabled(sharing.step != nil).padding(.top, 4)
            outcome(ofLooking: false)
        }
    }

    // MARK: - Somebody has invited them

    /// Not every messenger opens the game with the link.
    private var pasting: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("farshore.share.invited")
            line("farshore.share.paste")
            PasteButton(supportedContentTypes: [.url, .plainText]) { take($0) }
                // It is the phone's own button, white on whatever colour it gets. It has to be easy to read, or the phone asks once more whether they mean it.
                .labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(Color(red: 0.36, green: 0.33, blue: 0.3)).disabled(sharing.step != nil)
            outcome(ofLooking: true)
        }
    }

    private func invited(_ invitation: Invitation) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: Self.invited(by: invitation.host)).font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            line("farshore.share.from.about")
            nameRow
            HStack(spacing: 8) {
                Button { if hasName() { game.finish { await game.join() } } } label: { Text("farshore.share.join", bundle: .module) }.buttonStyle(OutlinePress())
                quiet("farshore.share.notNow") {
                    game.tap()
                    sharing.turnAway()
                }
            }
            .disabled(sharing.step != nil).padding(.top, 4)
            outcome(ofLooking: false)
        }
    }

    // MARK: - Somebody else is on it

    private var together: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 6) {
                heading("farshore.share.people").padding(.bottom, 4)
                if sharing.others.isEmpty { line("farshore.share.nobody") }
                ForEach(sharing.others, id: \.author) { somebody($0) }
                nameRow
                if sharing.isBehind { line("farshore.share.behind").padding(.top, 8) }
                if let trouble = sharing.trouble { warning(trouble.waiting(isHost: isHost)).padding(.top, 8) }
            }
            VStack(alignment: .leading, spacing: 12) {
                if isAsking { question } else {
                    Button { send() } label: { Text("farshore.share.again", bundle: .module) }.buttonStyle(OutlinePress()).disabled(sharing.step != nil || isOutOfReach)
                    SheetRow(key: isHost ? "farshore.share.stop" : "farshore.share.leave", symbol: "chevron.right") {
                        game.tap()
                        isAsking = true
                    }
                    .disabled(sharing.step != nil)
                    outcome(ofLooking: false)
                }
            }
        }
    }

    /// It is shared with another account than the one that is on this phone now. Nobody here can do anything about that any more.
    private var isOutOfReach: Bool { sharing.trouble == .otherAccount }

    private func somebody(_ one: SharedRecord.Member) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: one.name).font(.body.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            if Sharing.isThere(one, at: Date()) {
                Text("farshore.share.now", bundle: .module).foregroundStyle(Theme.ember)
            } else {
                Text(verbatim: Self.ago(one.seenAt)).foregroundStyle(Theme.bone.opacity(0.62))
            }
        }
        .font(.callout)
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }

    /// Both of them keep the island, but they cannot take it back.
    private var question: some View {
        VStack(alignment: .leading, spacing: 18) {
            line(!isHost ? "farshore.share.leave.ask" : isOutOfReach ? "farshore.share.stop.ask.otherAccount" : "farshore.share.stop.ask")
            HStack(spacing: 8) {
                Button {
                    game.tap(.done)
                    isAsking = false
                    game.finish { await sharing.end() }
                } label: { Text(isHost ? "farshore.share.stop" : "farshore.share.leave", bundle: .module) }.buttonStyle(OutlinePress())
                quiet("farshore.share.keep") {
                    game.tap()
                    isAsking = false
                }
            }
        }
    }

    // MARK: - Where they can go

    private var islands: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("farshore.share.islands").padding(.bottom, 4)
            ForEach(sharing.islands) { one in
                let isHere = one.id == sharing.island.id
                Button {
                    game.tap()
                    Task { await game.go(to: one) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: one.title).font(.body)
                        if !one.isFirst, one.share?.isOn != true { Text("farshore.island.ended", bundle: .module).font(.footnote).foregroundStyle(Theme.bone.opacity(0.62)) }
                        Spacer(minLength: 8)
                        Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ember).opacity(isHere ? 1 : 0)
                    }
                    .frame(minHeight: 42).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isHere || sharing.step != nil)
                .accessibilityAddTraits(isHere ? .isSelected : [])
            }
        }
    }

    // MARK: - What it is made of

    private var nameRow: some View {
        HStack(spacing: 18) {
            Text("farshore.share.name", bundle: .module).font(.body).fixedSize()
            TextField(text: Binding(get: { sharing.name }, set: { sharing.name = String($0.prefix(SharedRecord.Member.longestName)) }), prompt: Text("farshore.share.name.none", bundle: .module)) {
                Text("farshore.share.name", bundle: .module)
            }
            .font(.body.weight(.medium)).multilineTextAlignment(.trailing).focused($isNaming)
            .submitLabel(.done).textInputAutocapitalization(.words).autocorrectionDisabled()
            .onChange(of: isNaming) { sharing.isNaming = isNaming }
            .onDisappear { sharing.isNaming = false }
        }
        .frame(minHeight: 42)
        .contentShape(Rectangle())
        .onTapGesture { isNaming = true }
        .overlay(alignment: .bottom) { Rectangle().fill(isNaming ? Theme.ember : Theme.bone.opacity(0.24)).frame(height: 0.7) }
    }

    /// The others see it, so there has to be one. If there is none, that is where they are taken.
    private func hasName() -> Bool {
        isNaming = sharing.name.allSatisfy(\.isWhitespace)
        return !isNaming
    }

    private func send() {
        game.tap(.done)
        game.finish { if let link = await sharing.invite() { letter = Letter(link, to: KeptIsland.title(of: sharing.keeper)) } }
    }

    /// Some apps copy the link as a link, and others as a piece of text with the link in it.
    private func take(_ copied: [NSItemProvider]) {
        guard let one = copied.first else { return }
        let look: @Sendable (String) -> Void = { text in Task { @MainActor in await sharing.look(in: text) } }
        if one.canLoadObject(ofClass: URL.self) {
            _ = one.loadObject(ofClass: URL.self) { link, _ in look(link?.absoluteString ?? "") }
        } else {
            _ = one.loadObject(ofClass: String.self) { text, _ in look(text ?? "") }
        }
    }

    private func heading(_ key: LocalizedStringKey) -> some View {
        Text(key, bundle: .module).font(.footnote.weight(.semibold)).tracking(1).foregroundStyle(Theme.ember.opacity(0.95)).accessibilityAddTraits(.isHeader)
    }

    private func line(_ key: LocalizedStringKey) -> some View {
        Text(key, bundle: .module).font(.body).foregroundStyle(Theme.bone.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
    }

    private func quiet(_ key: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(key, bundle: .module).font(.body).padding(.horizontal, 16).frame(minHeight: Theme.touch).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.bone.opacity(0.8))
    }

    /// What is going on, or what has gone wrong, where they have asked for it: there is more than one button on the page.
    @ViewBuilder private func outcome(ofLooking isLooking: Bool) -> some View {
        if (sharing.asked == .looking) == isLooking { if sharing.step == nil { problem } else { working } }
    }

    private var working: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(Theme.bone)
            if let step = sharing.step { Text(named: step.line).font(.callout).foregroundStyle(Theme.bone.opacity(0.8)) }
        }
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }

    @ViewBuilder private var problem: some View {
        if let problem = sharing.problem { warning(problem.line(isHost: isHost && sharing.invitation?.place.owner == nil)).transition(.opacity) }
    }

    private func warning(_ name: String) -> some View {
        Text(named: name).font(.callout).foregroundStyle(Theme.ember).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - In words

    /// A line that somebody's name is put into. The words have a space beside it, which is right for "Jade" in the middle of Chinese, and a hole beside a Chinese name.
    static func line(_ words: String.LocalizationValue, from bundle: Bundle = .module) -> String {
        String(localized: words, bundle: bundle).replacingOccurrences(of: "(?<=\\p{Han}) (?=\\p{Han})", with: "", options: .regularExpression)
    }

    static func invited(by host: String) -> String { line("farshore.share.from \(host)") }

    /// How long ago that was, in the language that the rest is in.
    static func ago(_ then: Date, now: Date = Date(), in language: Locale = .ofTheGame) -> String {
        let words = RelativeDateTimeFormatter()
        words.locale = language
        words.dateTimeStyle = .named
        // Nobody is told of seconds, nor of a time that has not come yet by this phone's clock.
        return words.localizedString(for: min(then, now - 60), relativeTo: now)
    }
}

extension Locale {
    /// The language that the rest of the game is in. The phone's own may be one that the game does not have.
    static var ofTheGame: Locale { Bundle.module.preferredLocalizations.first.map(Locale.init(identifier:)) ?? .current }
}

extension KeptIsland {
    /// What it is called where somebody can choose.
    var title: String {
        if isFirst { return String(localized: "farshore.island.own", bundle: .module) }
        guard let host = share?.host, !host.isEmpty else { return String(localized: "farshore.island.other", bundle: .module) }
        return Self.title(of: host)
    }
    static func title(of host: String) -> String { SharingList.line("farshore.island.of \(host)") }
}

// The names of the lines in which it is said what is going on.
extension Sharing.Step {
    var line: String { "farshore.share.step.\(self)" }
}

extension Sharing.Problem {
    /// - Parameter isHost: whether it is in their own iCloud.
    func line(isHost: Bool) -> String {
        switch self {
        case .trouble(let trouble): return trouble.line(isHost: isHost)
        case .alreadyThere: return "farshore.share.problem.alreadyThere"
        case .noInvitation: return "farshore.share.problem.noInvitation"
        case .newerGame: return "farshore.share.problem.newerGame"
        case .notKept: return "farshore.share.problem.notKept"
        }
    }
}

extension CloudTrouble {
    func line(isHost: Bool) -> String {
        switch self {
        case .noAccount: return "farshore.share.problem.noAccount"
        case .otherAccount: return "farshore.share.problem.otherAccount"
        case .offline: return "farshore.share.problem.offline"
        case .busy: return "farshore.share.problem.busy"
        case .full: return isHost ? "farshore.share.problem.full" : "farshore.share.problem.full.theirs"
        case .gone, .forgotten, .tooMany, .other: return "farshore.share.problem.other"
        }
    }

    /// Nobody has asked for anything, and it is tried again.
    func waiting(isHost: Bool) -> String {
        switch self {
        case .offline, .busy, .gone, .forgotten, .tooMany, .other: return "farshore.share.waiting"
        case .noAccount, .otherAccount, .full: return line(isHost: isHost)
        }
    }
}
