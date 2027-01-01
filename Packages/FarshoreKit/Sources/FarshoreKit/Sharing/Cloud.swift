import Foundation

/// Where a shared island is kept, so that both of them get at it. In the game that is iCloud (`ICloud`).
///
/// **It only keeps what it is given.** What it means, and which of two versions counts, is decided on the phones. So all of that can be tried without iCloud, which nobody
/// can have in a test: see `PretendCloud`.
protocol Cloud: Sendable {
    /// What iCloud calls whoever has this phone.
    func me() async throws -> String

    /// What has been changed there since then, or all there is. It may take more than one time of asking.
    /// - Parameter bookmark: what came with the last answer.
    func news(since bookmark: Data?) async throws -> CloudNews

    /// Puts those there. **Each of them only if nobody else has changed it since,** and each for itself: one can be refused and the next one kept.
    func put(_ changes: [CloudChange]) async throws -> [UUID: CloudAnswer]
}

/// A version of something that is there. Whoever puts another one in its place has to say which one they mean.
struct CloudVersion: Equatable, Sendable {
    let data: Data
}

struct CloudNews: Sendable {
    var parcels: [(parcel: Parcel, version: CloudVersion)]
    var bookmark: Data
    /// There is more. It comes when it is asked again, with that bookmark.
    var isMore: Bool
}

struct CloudChange: Sendable {
    let parcel: Parcel
    /// `nil` if nothing like that is known to be there.
    let version: CloudVersion?
}

enum CloudAnswer: Sendable {
    case kept(CloudVersion)
    /// Somebody was faster. That is what is there.
    case other(Parcel, CloudVersion)
    /// It does not take this one, and that is what it has to say about it.
    case refused(String)
}

/// Why there is no exchange, for now or for good.
enum CloudTrouble: Error, Equatable, Sendable {
    /// Nobody is signed in to iCloud on this phone, or somebody else than before.
    case noAccount, otherAccount
    case offline
    /// Asked too often. It says for how many seconds not to.
    case busy(TimeInterval)
    /// There is no room in the iCloud of whoever keeps the island.
    case full
    /// The island is not there any more, or not for this one.
    case gone
    /// It does not know that bookmark any more.
    case forgotten
    /// Too many at once.
    case tooMany
    case other(String)
}
