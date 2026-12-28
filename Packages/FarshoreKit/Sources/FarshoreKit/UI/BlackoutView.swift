import SwiftUI

/// Going out, and coming round at home.
///
/// The beat matters more than the words. A death screen that appears the instant
/// a need hits zero reads as a failure dialog — the game telling you off. Eyes
/// that close, a pause in the dark, and only then anything said reads as *losing
/// consciousness*, which is what happened, and gives the player a second to work
/// out what they did wrong. That second does real work: this island has no
/// meters, so the only account they ever get of what killed them is this.
///
/// It covers everything and swallows every touch from its first frame. You are
/// already out; a stick that still worked for a second and a half would say
/// otherwise.
struct BlackoutView: View {
    let game: Game

    /// 0 open, 1 shut.
    @State private var shut = 0.0
    @State private var isSpeaking = false
    @State private var isWaking = false
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        ZStack {
            Eyelids(shut: isStill ? 0 : shut).fill(.black).blur(radius: 26).scaleEffect(1.12)
            Color.black.opacity(isStill ? shut : max(shut - 0.75, 0) * 4)
            if isSpeaking {
                VStack(spacing: 18) {
                    Text("farshore.death.title", bundle: .module).lettering(34, .light, relativeTo: .largeTitle).tracking(6)
                    Text(named: Self.body(game.island)).lettering(17, .medium, relativeTo: .body).tracking(1)
                        .foregroundStyle(Theme.bone.opacity(0.8))
                    // Only to somebody who had something to lose, and it is not lost.
                    if game.island.hasDropped {
                        Text("farshore.death.dropped", bundle: .module).lettering(17, .medium, relativeTo: .body).tracking(1)
                            .foregroundStyle(Theme.bone.opacity(0.8)).padding(.top, -8)
                    }
                    Text("farshore.death.continue", bundle: .module).font(.footnote).foregroundStyle(Theme.ember.opacity(0.9))
                        .padding(.top, 22)
                        .phaseAnimator([0.45, 1.0]) { text, seen in text.opacity(seen) } animation: { _ in .easeInOut(duration: 1.4) }
                }
                .foregroundStyle(Theme.bone)
                .multilineTextAlignment(.center)
                .padding(40)
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        // Nothing until there is something to answer, so a tap already in flight
        // cannot skip the one explanation of what happened.
        .onTapGesture { if isSpeaking, !isWaking { comeRound() } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isModal, .isButton])
        .task { await goOut() }
    }

    /// Where they are about to wake up.
    nonisolated static func body(_ island: IslandReport) -> String { island.isHomeAShelter ? "farshore.death.body.shelter" : "farshore.death.body" }

    private func goOut() async {
        // Down, up again halfway, and then down for good.
        if !isStill {
            await close(to: 0.72, in: 0.9)
            await close(to: 0.35, in: 0.5)
        }
        await close(to: 1, in: 1.1)
        try? await Task.sleep(for: .seconds(0.8))
        withAnimation(.easeIn(duration: 0.9)) { isSpeaking = true }
    }

    private func comeRound() {
        isWaking = true
        game.haptics.play(.done)
        withAnimation(.easeOut(duration: 0.6)) { isSpeaking = false }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            game.wake()
            // The world moves while the eyes are shut.
            try? await Task.sleep(for: .seconds(0.5))
            if !isStill {
                await close(to: 0.62, in: 0.9)
                await close(to: 0.85, in: 0.4)
            }
            await close(to: 0, in: 1.2)
            game.cameRound()
        }
    }

    private func close(to amount: Double, in seconds: Double) async {
        withAnimation(.easeInOut(duration: seconds)) { shut = amount }
        try? await Task.sleep(for: .seconds(seconds))
    }
}

/// Everything but the opening between two lids.
struct Eyelids: Shape {
    var shut: Double
    var animatableData: Double {
        get { shut }
        set { shut = newValue }
    }

    func path(in box: CGRect) -> Path {
        var path = Path(box.insetBy(dx: -box.width, dy: -box.height))
        // From wider than the screen to nothing.
        let open = max(1 - shut, 0), high = box.height * 1.9 * open, wide = box.width * (0.9 + 0.9 * open)
        guard high > 1 else { return path }
        var gap = Path()
        gap.move(to: CGPoint(x: box.midX - wide, y: box.midY))
        gap.addQuadCurve(to: CGPoint(x: box.midX + wide, y: box.midY), control: CGPoint(x: box.midX, y: box.midY - high))
        gap.addQuadCurve(to: CGPoint(x: box.midX - wide, y: box.midY), control: CGPoint(x: box.midX, y: box.midY + high))
        path = path.subtracting(gap)
        return path
    }
}
