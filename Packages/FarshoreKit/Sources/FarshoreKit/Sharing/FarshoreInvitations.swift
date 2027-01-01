import CloudKit

/// Where the app puts an invitation that somebody has opened, until there is a game to take it: the link may be what has started it.
@MainActor
public enum FarshoreInvitations {
    private static var waiting: Invitation?
    private static var taker: ((Invitation) -> Void)?

    /// Somebody has tapped a link to an island.
    public static func receive(_ paper: CKShare.Metadata) { receive(ICloudAccount.invitation(paper)) }

    static func receive(_ invitation: Invitation) { if let taker { taker(invitation) } else { waiting = invitation } }

    /// Whoever takes them from here on, and the one that has been waiting. If there were more than one it is the last.
    static func deliver(to taker: @escaping (Invitation) -> Void) {
        self.taker = taker
        guard let waiting else { return }
        self.waiting = nil
        taker(waiting)
    }
}
