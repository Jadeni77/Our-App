import SwiftUI

/// What opens beside a menu.
struct Sheet: View {
    let game: Game
    let page: Game.Page

    static let width: CGFloat = 420

    private var title: LocalizedStringKey {
        switch page {
        case .guide: return "farshore.menu.guide"
        case .credits: return "farshore.settings.credits"
        case .licences: return "farshore.credits.licences"
        case .settings, .pause: return "farshore.menu.settings"
        case .sharing: return "farshore.menu.share"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 4) {
                    if game.pages.dropLast().contains(where: { $0 != .pause }) {
                        button("chevron.left", "farshore.menu.back") { game.back() }.padding(.leading, -14)
                    }
                    Text(title, bundle: .module)
                        .lettering(25, .light, relativeTo: .title)
                        .tracking(3)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    button("xmark", "farshore.menu.close") { game.putSheetAway() }.padding(.trailing, -14)
                }
                switch page {
                case .settings, .pause: SettingsList(game: game)
                case .guide: GuideList(isLeftHanded: game.settings.isLeftHanded)
                case .credits: CreditsList(game: game)
                case .licences: LicencesList()
                case .sharing: SharingList(game: game)
                }
            }
            .foregroundStyle(Theme.bone)
            .padding(.leading, 28)
            .padding(.trailing, 24)
            .padding(.vertical, 22)
        }
        .scrollIndicators(.hidden)
        .frame(width: Self.width)
        .background {
            Rectangle().fill(.regularMaterial).overlay(Theme.ink.opacity(0.46))
                .overlay(alignment: .leading) { Rectangle().fill(Theme.bone.opacity(0.16)).frame(width: 0.7) }
                .environment(\.colorScheme, .dark)
                .ignoresSafeArea()
        }
        .id(page)
        .transition(.opacity)
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: Theme.touch, height: Theme.touch).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.bone.opacity(0.8))
        .accessibilityLabel(Text(label, bundle: .module))
    }
}

struct SettingsList: View {
    @Bindable var game: Game
    @Environment(\.dynamicTypeSize) private var textSize
    /// The hints come back in the game and not on this page, so the row itself
    /// has to say that it was heard.
    @State private var hasForgotten = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("farshore.settings.you") {
                choice("farshore.who.title", Binding(get: { game.settings.who ?? .woman }, set: { game.settings.who = $0 }),
                       [(.woman, "farshore.who.woman"), (.man, "farshore.who.man")])
            }
            group("farshore.settings.sound") {
                slider("farshore.settings.volume", $game.settings.volume, 0...1)
            }
            group("farshore.settings.controls") {
                slider("farshore.settings.look", $game.settings.lookSpeed, Settings.lookSpeeds)
                toggle("farshore.settings.invert", $game.settings.isLookInverted)
                toggle("farshore.settings.left", $game.settings.isLeftHanded)
                toggle("farshore.settings.haptics", $game.settings.hasHaptics)
            }
            group("farshore.settings.picture") {
                choice("farshore.settings.picture", $game.settings.picture,
                       [(.automatic, "farshore.picture.automatic"), (.smooth, "farshore.picture.smooth"), (.sharp, "farshore.picture.sharp")])
                Text(named: "farshore.picture.\(game.settings.picture.rawValue).note")
                    .font(.footnote).foregroundStyle(Theme.bone.opacity(0.62))
            }
            group("farshore.settings.more") {
                SheetRow(key: "farshore.settings.hints", symbol: hasForgotten ? "checkmark" : "arrow.counterclockwise") {
                    game.forgetLessons()
                    hasForgotten = true
                }
                SheetRow(key: "farshore.settings.credits", symbol: "chevron.right") { game.open(.credits) }
            }
        }
    }

    private func group(_ key: LocalizedStringKey, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(key, bundle: .module).font(.footnote.weight(.semibold)).tracking(1).foregroundStyle(Theme.ember.opacity(0.95))
                .accessibilityAddTraits(.isHeader)
            rows()
        }
    }

    private func toggle(_ key: LocalizedStringKey, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(key, bundle: .module).font(.body) }
            .tint(Theme.ember.opacity(0.85)).frame(minHeight: 38)
    }

    private func slider(_ key: LocalizedStringKey, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        // Side by side until the words leave the slider no room.
        let row = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 18))
        return row {
            Text(key, bundle: .module).font(.body).fixedSize()
            Slider(value: value, in: range) { Text(key, bundle: .module) }.tint(Theme.ember.opacity(0.85))
        }
        .frame(minHeight: 38)
    }

    private func choice<Value: Hashable>(_ key: LocalizedStringKey, _ value: Binding<Value>, _ all: [(Value, LocalizedStringKey)]) -> some View {
        Picker(selection: value) {
            ForEach(all, id: \.0) { Text($0.1, bundle: .module).tag($0.0) }
        } label: { Text(key, bundle: .module) }
            .pickerStyle(.segmented)
    }
}

/// How to play, on one page.
struct GuideList: View {
    let isLeftHanded: Bool

    enum Mark: Equatable, Sendable {
        case symbol(String)
        /// The game's own, where there is no symbol for it.
        case supplies, campfire, wood, rack, trap, axe, spear, spade, rod, fish, meat, root, log, shelter, deer, crab
    }

    /// The first two say which side of the screen does what, so they are other
    /// lines when the sides are the other way round.
    nonisolated static func lines(isLeftHanded: Bool) -> [(mark: Mark, key: String)] {
        [(.symbol("figure.walk"), isLeftHanded ? "walk.mirrored" : "walk"), (.symbol("hand.draw"), isLeftHanded ? "look.mirrored" : "look"),
         (.symbol("drop.fill"), "water"), (.symbol("leaf.fill"), "food"), (.deer, "deer"), (.symbol("hare.fill"), "hare"), (.trap, "trap"), (.crab, "crab"), (.rod, "rod"), (.fish, "fish"), (.supplies, "supplies"), (.campfire, "fire"), (.wood, "feed"), (.rack, "rack"), (.axe, "axe"), (.spear, "spear"), (.meat, "meat"), (.root, "root"), (.log, "logs"), (.shelter, "shelter"), (.spade, "spade"),
         (.symbol("moon.zzz.fill"), "sleep"), (.symbol("moon.stars.fill"), "night"), (.symbol("sunrise.fill"), "out")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Self.lines(isLeftHanded: isLeftHanded), id: \.key) { line in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    // Every one of them is in line with the first row of its text.
                    ZStack {
                        Text(verbatim: "0").font(.body).hidden()
                        mark(line.mark).foregroundStyle(Theme.ember)
                    }
                    .frame(width: 26)
                    Text(named: "farshore.guide." + line.key).font(.body).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func mark(_ mark: Mark) -> some View {
        switch mark {
        case .symbol(let name): Image(systemName: name).font(.body)
        case .supplies:
            HStack(alignment: .bottom, spacing: 2) {
                Stick().frame(width: 8, height: 19)
                Stone().frame(width: 14, height: 12)
            }
        case .campfire: Campfire().frame(width: 24, height: 24)
        case .wood: Campfire(sticks: 1).frame(width: 24, height: 24)
        case .axe: StoneAxe().aspectRatio(StoneAxe.shape, contentMode: .fit).frame(height: 23).rotationEffect(.degrees(24))
        case .spear: SpearAcross().frame(width: 22, height: 22)
        case .spade: SpadeAcross().frame(width: 22, height: 22)
        case .rod: FishingRod().frame(width: 23, height: 23)
        case .fish: Bass().frame(width: 28, height: 28 / Bass.shape)
        case .meat: Haunch().frame(width: 15 * Haunch.shape, height: 15)
        case .root: RootWithLeaves().frame(width: 25, height: 25)
        case .log: CutLog().aspectRatio(CutLog.shape, contentMode: .fit).frame(width: 25).rotationEffect(.degrees(-16))
        case .rack: StorageRack().frame(width: 23, height: 23)
        case .trap: HareTrap().frame(width: 25, height: 25)
        case .shelter: LeanTo().frame(width: 23, height: 23)
        case .deer: Buck().frame(width: 25, height: 25)
        case .crab: CrabAbove().frame(width: 20 * CrabAbove.shape, height: 20)
        }
    }
}

/// Whose work the game is made of.
struct CreditsList: View {
    let game: Game

    /// Where the sounds were found.
    nonisolated static let archives = ["Freesound", "Radio Aporee", "Internet Archive", "National Park Service", "Wikimedia Commons"]
    /// Everybody who recorded something the game plays and put a name to it, in the
    /// order it is written down in `ASSETS.md`.
    nonisolated static let recordists = ["felix.blume", "floft", "squashy555", "Sclolex", "chrov_", "samarobryn", "Nox_Sound", "spenceomatic", "ryansitz",
                                         "giddster", "ZoshP", "morganveilleux", "seenms", "vibe_crc", "EpicSoundEffects", "martinpufin", "Peter Cusack", "alas23/sala",
                                         "Nicholas A. Judy", "Matthes", "soma611", "Sounding Lines", "dlee", "nataliatsouloucha",
                                         "thomasmartinnutt", "dymrec", "Canardo55", "daandraait", "natalie"]
    /// Whose animals they are, and whose pictures showed how those move.
    nonisolated static let animals = ["TheCaitasaurus", "Andre Bond Sr.", "Innovation Studio", "Julian Johnson-Mortimer", "FFish.asia", "Eadweard Muybridge"]
    /// What Carnegie Mellon asks everybody to say who uses its recordings, word for word.
    nonisolated static let strokes = "The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            credit("farshore.credits.nature", "Poly Haven", "polyhaven.com")
            credit("farshore.credits.people", "Microsoft Rocketbox", "github.com/microsoft/Microsoft-Rocketbox")
            credit("farshore.credits.animals", Self.animals.joined(separator: ", "), "sketchfab.com, wellcomecollection.org")
            credit("farshore.credits.motion", "CMU Graphics Lab Motion Capture Database", Self.strokes)
            credit("farshore.credits.sound", Self.archives.joined(separator: ", "), Self.recordists.joined(separator: ", "))
            credit("farshore.credits.type", "Noto Serif SC", "fonts.google.com/noto")
            SheetRow(key: "farshore.credits.licences", symbol: "chevron.right") { game.open(.licences) }
        }
    }

    /// - Parameter more: where to find them, or their names.
    private func credit(_ key: LocalizedStringKey, _ who: String, _ more: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(key, bundle: .module).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ember)
            Text(verbatim: who).font(.body).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: more).font(.footnote).foregroundStyle(Theme.bone.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// MIT and the font's licence both ask for their own words to go wherever the
/// work goes, so they are here in full — a page further in than anybody has to
/// look. So is what has to be said of the animals.
struct LicencesList: View {
    nonisolated static let texts = [(name: "Microsoft Rocketbox — MIT License", file: "Rocketbox-LICENSE"),
                        (name: "Animals — Creative Commons Attribution 4.0", file: "Animals-LICENSE"),
                        (name: "Noto Serif SC — SIL Open Font License 1.1", file: "NotoSerif-LICENSE")]

    nonisolated static func text(_ file: String) -> String? {
        Bundle.module.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Self.texts, id: \.file) { licence in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: licence.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ember)
                    Text(verbatim: Self.text(licence.file) ?? "").font(.caption2.monospaced()).foregroundStyle(Theme.bone.opacity(0.6))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// A line of a sheet that leads somewhere or does something.
struct SheetRow: View {
    let key: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(key, bundle: .module).font(.body)
                Spacer()
                Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.bone.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(minHeight: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
