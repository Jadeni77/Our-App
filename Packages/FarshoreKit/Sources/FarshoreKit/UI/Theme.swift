import CoreText
import SwiftUI

/// What the interface is made of, which is as little as possible.
///
/// The island is the picture. Everything laid over it is type and thin line in
/// one warm white, with one colour — a fire's — for the thing being asked of
/// you. Nothing has a box round it that does not have to be pressed.
enum Theme {
    /// The dark before anything is lit: the launch screen, and behind the eyes.
    /// The same colour as `LaunchBackground` in the app.
    static let ink = Color(red: 0.035, green: 0.055, blue: 0.085)
    static let bone = Color(red: 0.972, green: 0.945, blue: 0.898)
    static let ember = Color(red: 1.0, green: 0.698, blue: 0.424)

    /// The least a finger can be asked to hit.
    static let touch: CGFloat = 46

    /// As large as the reader has asked for, up to where it still fits a phone
    /// on its side. A sheet can be scrolled, so it goes on growing for longer.
    static let largestText = DynamicTypeSize.xxxLarge
    static let largestInASheet = DynamicTypeSize.accessibility2
}

/// One serif in two weights, cut down to the characters the game says — see
/// `Tools/farshore-assets/type.py`, which has to be run again when it says new
/// ones. `WordsTests` notices when it was not.
enum Typeface: String, CaseIterable {
    case light = "FarshoreSerif-Light"
    case medium = "FarshoreSerif-Medium"

    func register() { _ = Self.registered }

    /// Once, for the life of the process, whoever asks first.
    private static let registered: Bool = {
        for face in allCases {
            guard let url = Bundle.module.url(forResource: face.rawValue, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()
}

extension Font {
    /// The game's own voice: names, menus, the line across the sky. Everything
    /// that has to be read quickly or adjusted is in the system's.
    static func lettering(_ size: CGFloat, _ weight: Typeface = .light, relativeTo style: Font.TextStyle = .title) -> Font {
        weight.register()
        return .custom(weight.rawValue, size: size, relativeTo: style)
    }
}

extension Text {
    /// A line of the game's, by the name it has in the catalogue. For names that
    /// are put together: written straight into a `LocalizedStringKey`, the part
    /// that varies would be taken for something to be printed and not for part
    /// of the name.
    init(named name: String) { self.init(LocalizedStringKey(name), bundle: .module) }

    /// In the game's own voice, and set the way English is, in every language.
    ///
    /// Told that a line is Chinese, the system puts half a character more after
    /// every comma and stop, which this font has no need of and which reads as a
    /// hole in the line. It has to be the text itself that says otherwise: a line
    /// out of the catalogue knows what language it is in, and takes no notice of
    /// what is said about the view round it.
    func lettering(_ size: CGFloat, _ weight: Typeface = .light, relativeTo style: Font.TextStyle = .title) -> Text {
        font(.lettering(size, weight, relativeTo: style)).typesettingLanguage(Locale.Language(identifier: "en"))
    }
}

/// A name, letter by letter, so that they can draw together as it appears.
/// Animating a text's own tracking lays it out again in pieces, and on the way
/// there the pieces lie over each other.
struct Letters: View {
    let word: String
    let gap: CGFloat

    init(named name: String, gap: CGFloat) {
        word = Bundle.module.localizedString(forKey: name, value: nil, table: nil)
        self.gap = gap
    }

    var body: some View {
        HStack(spacing: gap) {
            ForEach(Array(word.enumerated()), id: \.offset) { Text(verbatim: String($0.element)) }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: word))
    }
}

extension View {
    /// For light letters that stand on the picture itself: dark close round each of
    /// them, and next to nothing taken from the rest, which is what the player is
    /// looking at. Small ones have to be readable on dry sand at noon. Large ones can
    /// do with less.
    func smoked(_ strength: Double = 1) -> some View {
        shadow(color: .black.opacity(strength), radius: 1.6)
            .shadow(color: .black.opacity(strength), radius: 3)
            .shadow(color: .black.opacity(strength * 0.9), radius: 6)
    }

    /// Keeps light type readable over a bright beach without a box behind it.
    func liftedOffTheScene(_ strength: Double = 1) -> some View {
        shadow(color: .black.opacity(0.42 * strength), radius: 9, y: 1)
            .shadow(color: .black.opacity(0.30 * strength), radius: 2, y: 1)
    }
}

/// The glass a button on the island is made of: a breath of dark so that a white
/// mark reads on white sand, and a line of light round the edge.
struct GlassDisc: View {
    var isPressed = false

    var body: some View {
        Circle()
            .fill(.black.opacity(isPressed ? 0.42 : 0.26))
            .background(.ultraThinMaterial.opacity(0.55), in: Circle())
            .overlay(Circle().strokeBorder(Theme.bone.opacity(isPressed ? 0.75 : 0.34), lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}

/// A line of a menu. Large, bare, and lit when it is the one that is open.
struct MenuItem: View {
    let key: LocalizedStringKey
    var isChosen = false
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Capsule()
                    .fill(Theme.ember)
                    .frame(width: isChosen ? 18 : 0, height: 2)
                Text(key, bundle: .module)
                    .lettering(isMain ? 27 : 20, isMain ? .light : .medium, relativeTo: .title2)
                    .tracking(isMain ? 3 : 1.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.leading, isChosen ? 0 : -12)
            .frame(minHeight: Theme.touch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuPress(isChosen: isChosen || isMain))
        .animation(.spring(duration: 0.35), value: isChosen)
    }
}

private struct MenuPress: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Theme.ember : Theme.bone.opacity(isChosen ? 1 : 0.78))
            .liftedOffTheScene()
            .offset(x: configuration.isPressed ? 5 : 0)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// A button that stands on its own: an outline, filled by the press.
struct OutlinePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Outline(button: configuration) }

    /// A view of its own, because only a view hears whether the button can be pressed at the moment.
    private struct Outline: View {
        let button: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            button.label
                .font(.lettering(17, .medium, relativeTo: .body))
                .tracking(1.5)
                .foregroundStyle(button.isPressed ? Theme.ink : Theme.bone)
                .padding(.horizontal, 30)
                .frame(minWidth: 128, minHeight: Theme.touch)
                .background(button.isPressed ? Theme.bone : .black.opacity(0.22), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.bone.opacity(0.6), lineWidth: 1))
                .opacity(isEnabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.15), value: button.isPressed)
                .animation(.easeOut(duration: 0.15), value: isEnabled)
        }
    }
}
