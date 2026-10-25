import SwiftUI

/// The one control: it turns "there is a spring in reach" into "you drank
/// from it", and "there is room for a fire here" into a fire.
/// `FarshoreRootView` only shows this when `PlacementRules.action` has a verb
/// to offer, so appearing/disappearing is SwiftUI's normal optional idiom —
/// this view carries no visibility state of its own.
///
/// Its tap does not assume it worked. `action` only asks the caller to try;
/// `SurvivalDriver.take` and the coordinator's build and put-out handlers are
/// the sole authority on whether anything actually happened (Moonshot M45,
/// documented on `take` itself) — this button would otherwise repeat the exact
/// mistake that cost days on game #1: a tap that looked like success whether
/// or not it was.
///
/// Visual idiom matches `MoveJoystick` on purpose rather than inventing a
/// second control language: an `.ultraThinMaterial` disc, plain, one
/// thumb-reachable tap, no chrome beyond what a real button would have.
struct ActionButton: View {
    let verb: ContextualAction
    let action: () -> Void

    /// The disc, and the width the label is held to inside it — derived from
    /// it, so the one cannot be retuned without the other. "Build a fire" is
    /// wider than the disc on a single line, which is why the label is held
    /// to a width at all: left to size itself it would run out past the edge.
    private static let diameter: CGFloat = 84
    private static let labelWidth: CGFloat = diameter - 16

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial).frame(width: Self.diameter, height: Self.diameter)
                Text(labelKey, bundle: .module)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.labelWidth)
                    .foregroundStyle(.white)
            }
        }
        .accessibilityLabel(Text(labelKey, bundle: .module))
    }

    /// Exhaustive over `ContextualAction`, so a fourth verb is a compiler
    /// error here until it is given a label. For a forage point the label
    /// comes from `point.action` — not `point.need`, which would need a third,
    /// unreachable case for `.warmth` (no `ForagePoint` ever carries it);
    /// `action` is exhaustive over the two verbs that actually exist, which is
    /// exactly what `ForageField.swift` documents as the reason it exists.
    private var labelKey: LocalizedStringKey {
        switch verb {
        case .take(let point):
            switch point.action {
            case .drink: return "farshore.action.drink"
            case .eat: return "farshore.action.eat"
            }
        case .buildFire: return "farshore.action.buildFire"
        case .putOut: return "farshore.action.putOut"
        }
    }
}
