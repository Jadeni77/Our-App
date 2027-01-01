import SwiftData
@testable import FarshoreKit

/// Tests run side by side, and most of them open a file: see `FarshoreStore.oneAtATime`.
func oneAtATime(_ open: () throws -> ModelContainer) rethrows -> ModelContainer { try FarshoreStore.oneAtATime(open) }
