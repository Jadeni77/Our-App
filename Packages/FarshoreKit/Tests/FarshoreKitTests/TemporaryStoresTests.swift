import Foundation
import Testing

/// A run of all tests can take longer than anybody expects of it: seventeen minutes on GitHub's Mac.
struct TemporaryStoresTests {
    private let files = FileManager.default

    private func folder(_ name: String, minutesOld: Double) throws -> URL {
        let folder = files.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try age(folder, minutes: minutesOld)
        return folder
    }

    private func age(_ folder: URL, minutes: Double) throws {
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60 * minutes)], ofItemAtPath: folder.path)
    }

    /// Some test may still be using it.
    @Test func noStoreOfThisRunIsTakenAway() throws {
        let mine = try TemporaryStores.newStoreURL().deletingLastPathComponent()
        try age(mine, minutes: 24 * 60)
        _ = try TemporaryStores.newStoreURL()
        #expect(files.fileExists(atPath: mine.path))
    }

    /// And if it is not old, whoever made it may be running at the same time.
    @Test func whatAnEarlierRunLeftIsClearedAway() throws {
        let left = try folder("farshore-store-0-\(UUID())", minutesOld: 24 * 60), recent = try folder("farshore-store-0-\(UUID())", minutesOld: 30)
        defer { try? files.removeItem(at: recent) }
        _ = try TemporaryStores.newStoreURL()
        #expect(!files.fileExists(atPath: left.path))
        #expect(files.fileExists(atPath: recent.path))
    }
}
