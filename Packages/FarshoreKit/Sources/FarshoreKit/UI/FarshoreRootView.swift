import SwiftData
import SwiftUI

/// The game's one view. The host gives it nothing, and it reads nothing from the
/// host: no environment, no app state (P39) — only the container the world is
/// kept in, which is passed because a package has no other way to reach it.
public struct FarshoreRootView: View {
    @State private var game: Game
    @Environment(\.accessibilityReduceMotion) private var isStill

    /// `nil` is fine: the island can be walked but not built on, and nothing is
    /// kept.
    public init(container: ModelContainer?) { _game = State(initialValue: Self.game(keptIn: container)) }

    static func game(keptIn container: ModelContainer?) -> Game {
        #if DEBUG
        // A script is taking pictures, and nobody asked to hear them.
        if Stage.current != nil { return Game(container: container, sound: nil) }
        #endif
        return Game(container: container, sound: Soundscape())
    }

    public var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            if let engine = game.engine {
                IslandSceneView(engine: engine, isRunning: game.isRunning, picture: game.settings.picture, sharpness: game.island.sharpness)
                    .blur(radius: game.pages.first == .pause ? 7 : 0, opaque: true)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                    .animation(.easeInOut(duration: 0.4), value: game.pages.isEmpty)
            }
            if game.phase == .playing {
                PlayView(game: game).dynamicTypeSize(...Theme.largestText).opacity(game.pages.isEmpty ? 1 : 0).transition(.opacity)
            }
            MenuView(game: game)
            if game.phase == .loading || game.phase == .failed {
                LoadingView(hasFailed: game.phase == .failed)
                    .transition(.opacity.animation(.easeInOut(duration: 1.6)))
            }
        }
        .animation(.easeInOut(duration: 0.7), value: game.phase)
        .overlay {
            Theme.ink.ignoresSafeArea().opacity(game.isDark ? 1 : 0).allowsHitTesting(game.isDark)
                .animation(.easeInOut(duration: Game.darkening), value: game.isDark)
        }
        .tint(Theme.ember)
        .task { await game.load() }
        .onChange(of: isStill, initial: true) { game.isStill = isStill }
        .onChange(of: game.isKeptAwake, initial: true) { UIApplication.shared.isIdleTimerDisabled = game.isKeptAwake }
    }
}
