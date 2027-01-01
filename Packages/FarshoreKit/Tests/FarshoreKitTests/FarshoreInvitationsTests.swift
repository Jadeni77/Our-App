import Foundation
import Testing
@testable import FarshoreKit

/// A link can be what starts the app, and then it is opened before there is a game that could take it.
@MainActor
struct FarshoreInvitationsTests {
    private func invitation(from host: String) throws -> Invitation {
        Invitation(place: .new(for: IslandDefinition.farshore02.assetName), link: try #require(URL(string: "https://www.icloud.com/share/" + host)), host: host, ticket: "")
    }

    @Test func aLinkWaitsForTheGameAndIsTakenOnce() throws {
        let (first, second, third) = (try invitation(from: "Mei"), try invitation(from: "Jade"), try invitation(from: "Kim"))
        var one: [String] = [], other: [String] = []
        FarshoreInvitations.receive(first)
        FarshoreInvitations.receive(second)
        FarshoreInvitations.deliver { one.append($0.host) }
        #expect(one == ["Jade"], "somebody can only answer one, and that is the last they have opened")
        FarshoreInvitations.receive(third)
        #expect(one == ["Jade", "Kim"])
        // The screen can be built again, and hears of none that was taken.
        FarshoreInvitations.deliver { other.append($0.host) }
        #expect(other.isEmpty)
        FarshoreInvitations.receive(first)
        #expect(one == ["Jade", "Kim"] && other == ["Mei"])
    }
}
