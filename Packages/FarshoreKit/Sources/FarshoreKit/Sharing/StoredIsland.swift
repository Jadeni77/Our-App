import Foundation
import SwiftData

/// An island that is not on the screen. What is heard of it goes into its file, and that is all.
struct StoredIsland: SharedIsland {
    let container: ModelContainer, worldID: UUID

    /// Throws if there is no place for it on this phone.
    init(at url: URL, asset: String) throws {
        guard let container = FarshoreStore.openContainer(at: url), let world = WorldStore.resolve(in: container, islandAsset: asset) else { throw CocoaError(.fileWriteUnknown) }
        (self.container, worldID) = (container, world.worldID)
    }

    // Each time as it is written down now, whoever has written it.
    private var store: WorldStore { WorldStore(context: ModelContext(container)) }
    func shared() async throws -> [SharedRecord] { try store.shared(worldID: worldID) }
    func take(in news: [SharedRecord]) async throws { try store.take(in: news) }
}
