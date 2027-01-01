import SwiftUI

/// The game's one view. The app gives it nothing, and it reads nothing from the
/// app: no environment, no app state (P39).
public struct FarshoreRootView: View {
    @State private var game: Game
    @Environment(\.accessibilityReduceMotion) private var isStill

    public init() { _game = State(initialValue: Self.game()) }

    static func game() -> Game {
        #if DEBUG
        // A script is taking pictures, and nobody asked to hear them.
        if Stage.current != nil {
            let home = UserDefaults.standard.string(forKey: "home").map { Islands(in: URL(fileURLWithPath: $0)) }
            return Game(islands: home ?? .onThisPhone, account: PretendAccount.staged() ?? ICloudAccount.ofThisGame(), sound: nil)
        }
        #endif
        return Game(islands: .onThisPhone, account: ICloudAccount.ofThisGame(picture: UIImage.gameIcon?.pngData()), sound: Soundscape())
    }

    public var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            if let engine = game.engine {
                IslandSceneView(engine: engine, isRunning: game.isRunning, picture: game.settings.picture, sharpness: game.island.sharpness)
                    .id(ObjectIdentifier(engine))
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
        .task {
            game.finish = Self.finish
            FarshoreInvitations.deliver { [game] in game.invited($0) }
            await game.load()
        }
        .onChange(of: isStill, initial: true) { game.isStill = isStill }
        .onChange(of: game.isKeptAwake, initial: true) { UIApplication.shared.isIdleTimerDisabled = game.isKeptAwake }
    }

    /// An app that is put away has a few seconds, unless it asks for more. The phone says when that is over as well.
    private static func finish(_ work: @escaping @MainActor () async -> Void) {
        let app = UIApplication.shared
        var pass = UIBackgroundTaskIdentifier.invalid
        func giveBack() {
            guard pass != .invalid else { return }
            app.endBackgroundTask(pass)
            pass = .invalid
        }
        pass = app.beginBackgroundTask { giveBack() }
        Task {
            await work()
            giveBack()
        }
    }
}
