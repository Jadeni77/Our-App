import FarshoreKit
import SwiftUI

/// The game, on its own. Everything it is lives in `FarshoreKit`; this target
/// is the icon, the name, and the place on the phone where the island is kept.
@main
struct FarshoreApp: App {
    /// Opened once, for the life of the process. `nil` when the phone would
    /// not open it, and the game still runs: you can walk the island, you just
    /// cannot leave anything on it (see `FarshoreStore.openContainer`).
    private let container = FarshoreStore.openContainer()

    var body: some Scene {
        WindowGroup {
            FarshoreRootView(container: container)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                // Both thumbs live at the edges of the screen, which is where
                // iOS listens for its own swipes. Ask it to wait for a second.
                .defersSystemGestures(on: .all)
        }
    }
}
