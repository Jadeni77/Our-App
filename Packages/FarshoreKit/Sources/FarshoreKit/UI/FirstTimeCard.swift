import SwiftUI

/// Blocks the screen the first time a need crosses
/// `SurvivalRules.criticalThreshold`, names the need, and says plainly what
/// to do about it — the one piece of teaching this island does that is not
/// left to the player to infer from a vignette.
///
/// **Marked seen on dismissal only.** `FarshoreRootView` decides *whether*
/// to show this view from `NeedSignalRules.needForFirstTimeCard`, and must
/// only add `need` to its `taught` set from `onDismiss` — never from
/// `.onAppear` on this view. This is Moonshot M38, learned the hard way
/// there: a lesson that was never actually on screen (a card that appeared
/// and was torn down by some other state change before the player read it)
/// has not been taught, and marking it taught on appear would let that
/// exact failure hide itself. The reverse also has to hold, which is why
/// the flag is not flipped optimistically the instant the card is
/// constructed: shown-but-not-dismissed is not taught either.
///
/// **In-memory, on purpose — and not "until slice 3".** `taught` lives in
/// `FarshoreRootView`'s `@State` and is gone the moment the app relaunches.
/// Slice 3 was once expected to persist it. It does not, and nor does anything
/// else on this island that decays: `SurvivalState`, the day and which bushes
/// are picked stay session-scoped (F3), and what is kept is the world itself
/// and what has been built in it.
///
/// This flag is not one of those things, because it is **per person, not per
/// world**. On a shared island, whether *I* have been taught is mine, and the
/// place that fits is `WorldMember`, keyed `(worldID, authorID)` — which does
/// not exist until slice 6. Putting it on the world row now would freeze
/// per-person state into a record every member shares, and a CloudKit schema
/// is additive-only once deployed, so it could never be taken back out. Until
/// then a relaunch teaches again, which costs one card.
struct FirstTimeCard: View {
    let need: Need
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 24) {
                Text(messageKey, bundle: .module)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                Button(action: onDismiss) {
                    Text("farshore.card.dismiss", bundle: .module)
                        .font(.headline)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(32)
        }
    }

    private var messageKey: LocalizedStringKey {
        switch need {
        case .water: return "farshore.need.water.first"
        case .food: return "farshore.need.food.first"
        case .warmth: return "farshore.need.warmth.first"
        }
    }
}
