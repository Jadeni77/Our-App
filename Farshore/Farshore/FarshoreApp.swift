import CloudKit
import FarshoreKit
import SwiftUI

/// The game, on its own. Everything it is lives in `FarshoreKit`; this target
/// is the icon and the name, and it hears when somebody taps a link to an island.
@main
struct FarshoreApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            FarshoreRootView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                // Both thumbs live at the edges of the screen, which is where
                // iOS listens for its own swipes. Ask it to wait for a second.
                .defersSystemGestures(on: .all)
        }
    }
}

/// Says who hears of a tapped link. The system tells the scene, and not this one.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The game was there already.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { FarshoreInvitations.receive(metadata) }

    /// It was opened by the link.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { FarshoreInvitations.receive(metadata) }
    }
}
