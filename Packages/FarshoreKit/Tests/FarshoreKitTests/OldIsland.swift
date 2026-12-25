import Foundation
import Testing

/// An island somebody has played on, exactly as the version before wood and stone left it
/// on the phone.
///
/// **Not made here, but by that version** (2026-12-25, the last one that knew only worlds
/// and placements), through the same door the app uses. A store that today's code writes
/// and calls an old one would agree with today's code about what an old one is.
///
/// On it: the fire at the landing, a second one built at (251.5, 270.25), and a third
/// that was put out again.
enum OldIsland {
    static let landing = (x: 240.0, z: 262.0), second = (x: 251.5, z: 270.25)
    static let secondID = UUID(uuidString: "9429B3FB-EF76-43F8-82DF-70595EC733AB")!
    static let putOutID = UUID(uuidString: "8C7A6BFE-633C-414E-B4F5-2CFDC1F0787D")!
    /// When the world on it was made, in seconds since 1970.
    static let began = 1_798_222_910.238515

    /// A copy of the file, for a test to open and write in.
    static func copy() throws -> URL { try unpacked(file) }

    static func unpacked(_ file: String) throws -> URL {
        let packed = try #require(Data(base64Encoded: file, options: .ignoreUnknownCharacters))
        let url = try TemporaryStores.newStoreURL()
        try (packed as NSData).decompressed(using: .zlib).write(to: url)
        return url
    }

    private static let file = """
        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
        ==
        """
}
