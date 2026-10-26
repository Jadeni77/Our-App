import SwiftUI
import FarshoreKit

/// **The boundary between OurApp and game #2** (P39), which is three adapter
/// files and not one. This is the first.
///
/// `FarshoreKit` is a package, so it cannot import this target — every
/// forbidden dependency is a compile error rather than a review note. This file
/// is the translation layer for the shell: point a new app at the same package
/// and `FarshoreRootView` is unchanged. Deleting it is where extraction starts,
/// not where it ends; `FarshoreSchema.swift` says what a store already written
/// under V8 still needs.
///
/// The second adapter, `FarshoreSchema.swift`, brings the package's models into
/// the app's container. The third, `FarshoreSyncAdapter`, is slice 6's and is
/// deliberately NOT here yet.
enum FarshoreModule {
    @MainActor static var descriptor: ModuleDescriptor {
        ModuleDescriptor(
            id: FarshoreModuleInfo.id,
            name: FarshoreModuleInfo.title,
            emoji: FarshoreModuleInfo.emoji,
            orientation: orientation(FarshoreModuleInfo.orientation),
            makeEntryView: { AnyView(FarshoreRootView()) }
        )
    }

    /// The package declares its own orientation enum on purpose — reaching for
    /// the shell's `ModuleOrientation` is exactly the dependency P39 forbids,
    /// so the mapping lives here, in the file extraction deletes.
    private static func orientation(_ preference: FarshoreOrientation) -> ModuleOrientation {
        switch preference {
        case .portrait: return .portrait
        case .landscape: return .landscape
        }
    }
}
