import Foundation
import SwiftData

/// Opens a save file while no other test is opening one.
///
/// Tests run side by side, and Core Data keeps what it has worked out about our
/// models in one place for every file that is opened with them. Two opened at the
/// same moment both write there, and now and then that ends the whole run with
/// nothing failed and a tenth of the tests never begun. The game opens one file and
/// cannot meet this.
func oneAtATime(_ open: () throws -> ModelContainer) rethrows -> ModelContainer {
    try door.withLock { try open() }
}

private let door = NSLock()
