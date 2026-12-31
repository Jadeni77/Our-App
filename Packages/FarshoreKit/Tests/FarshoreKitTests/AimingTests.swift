import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How somebody aims their spear at something, throws it, or puts it away again: from what they were doing before to what they do after it.
/// How that looks is in `ThrowingTests`.
@MainActor
struct AimingTests {
    /// Somebody with a spear on their back, standing in a meadow and looking along +z, and something to throw it at.
    @MainActor private final class Hunter {
        static let start = SIMD2(32.0, 32.0), frame = 1.0 / 30
        let player = PlayerNode(), terrain = Ground.flat(), harness: Harness
        let mark: SIMD3<Double>
        /// How the spear lay in their hand as it left it, in the world, and after how many seconds.
        private(set) var thrown: [(lie: simd_float4x4, at: Double)] = []
        private(set) var time = 0.0
        var place: SIMD2<Double> { SIMD2(player.worldX, player.worldZ) }
        var hands: Hands { player.person!.hands! }
        /// Which way it is from them to what they aim at, and which way they look.
        var way: SIMD2<Double> { simd_normalize(SIMD2(mark.x, mark.z) - place) }
        var sight: SIMD2<Double> { SIMD2(sin(player.facing), cos(player.facing)) }
        /// Whether it hangs where it does when nobody needs it.
        var isOnTheirBack: Bool { !harness.spear.isHidden && simd_distance(harness.spear.simdTransform.columns.3, harness.slung.columns.3) < 1e-4 }

        /// - Parameters:
        ///   - away: how far off it is, and `turned` which way from where they look, to their left.
        init(_ who: Person.Who = .woman, away: Double = 10, turned: Double = 0, up: Double = 0.7) throws {
            let props = try #require(Handy.island), person = try #require(Person(who, in: .module))
            harness = try #require(Harness(props, on: person, in: .module))
            harness.show(Stock(wood: 3, stone: 2), tools: [.axe, .spear])
            person.harness = harness
            player.wear(person)
            player.place(x: Self.start.x, z: Self.start.y, facing: 0, on: terrain)
            mark = SIMD3(Self.start.x + sin(turned) * away, 50 + up, Self.start.y + cos(turned) * away)
            player.mark = mark
            go(0.5)
        }

        func go(_ seconds: Double, input: SIMD2<Double> = .zero) {
            for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
                time += Self.frame
                player.step(input: input, heading: 0, dt: Self.frame, terrain: terrain)
                guard player.heard.hasThrown, let lie = hands.aimed else { continue }
                thrown.append((lie, time))
                // Whoever owns them takes it from there.
                harness.show(Stock(wood: 3, stone: 2), tools: [.axe])
            }
        }
        /// Until they could throw it, for five seconds at the most.
        func draw() {
            player.aim()
            for _ in 0..<150 where !player.isReady { go(Self.frame) }
        }
    }

    // MARK: - Aiming

    /// **They stop, turn to it, and have their spear over their shoulder**, whichever way they looked before.
    @Test(arguments: Person.Who.allCases, [0.0, 1.2, -2.4]) func theyTurnToWhatTheyAimAt(who: Person.Who, way: Double) throws {
        let hunter = try Hunter(who, turned: way)
        hunter.player.aim()
        #expect(!hunter.player.isReady)
        hunter.draw()
        #expect(hunter.player.isReady && hunter.player.isAiming && (1.0...1.8).contains(hunter.time - 0.5), "after \(hunter.time - 0.5) s")
        #expect(simd_dot(hunter.sight, hunter.way) > 0.999, "they look \(hunter.sight), and it is \(hunter.way)")
        #expect(hunter.place == Hunter.start)
        let lie = try #require(hunter.hands.aimed), point = simd_make_float3(lie * SIMD4(0, Spear.long, 0, 1)), end = simd_make_float3(lie * SIMD4(0, 0, 0, 1))
        #expect(simd_dot(simd_normalize(SIMD3<Double>(point - end)), simd_normalize(hunter.mark - SIMD3<Double>(end))) > 0.99)
        hunter.go(3)
        #expect(hunter.player.isReady && hunter.thrown.isEmpty, "and they stand like that for as long as they are not told otherwise")
    }

    /// **Whoever runs stops first.** That takes them as long as ever, and they reach for it meanwhile.
    @Test func whoeverRunsStopsForIt() throws {
        let hunter = try Hunter(away: 24)
        hunter.go(1, input: SIMD2(0, 1))
        #expect(simd_length(hunter.player.velocity) > 2)
        let there = hunter.place
        hunter.draw()
        #expect(hunter.player.isReady && simd_length(hunter.player.velocity) < 0.01)
        #expect(simd_distance(hunter.place, there) < 0.9, "\(simd_distance(hunter.place, there)) m farther on")
    }

    /// What they have in their hands already they do not drop for it.
    @Test func whatTheyAreAtTheyDoFirst() throws {
        let hunter = try Hunter()
        hunter.player.see(to: Errand(act: .stick, spot: Hunter.start + SIMD2(0, 0.6), edge: 0.1, thing: 1))
        hunter.go(0.2)
        hunter.player.aim()
        hunter.go(0.4)
        #expect(!hunter.player.isAiming && hunter.player.errands.count == 2, "they are down on one knee for that stick")
        hunter.draw()
        #expect(hunter.player.isReady && hunter.player.errands.count == 1)
    }

    /// Where the thumb goes, what they aim at goes, and so do they.
    @Test func theyFollowWhatTheyAimAt() throws {
        let hunter = try Hunter()
        hunter.draw()
        hunter.player.mark = SIMD3(Hunter.start.x + 9, 50.7, Hunter.start.y + 4)
        hunter.go(0.8)
        #expect(simd_dot(hunter.sight, simd_normalize(SIMD2(9, 4))) > 0.999, "they look \(hunter.sight)")
    }

    // MARK: - Throwing

    /// **It goes off as they let go**: once, a third of a second later, from in front of them and at what they aimed at.
    @Test(arguments: Person.Who.allCases, [(10.0, 0.7), (3, 0.1), (25, 4)]) func itGoesOffAsTheyLetGo(who: Person.Who, to: (away: Double, up: Double)) throws {
        let hunter = try Hunter(who, away: to.away, up: to.up)
        hunter.draw()
        let begun = hunter.time
        hunter.player.letGo()
        #expect(hunter.player.isThrowing && !hunter.player.isAiming)
        hunter.go(2.5)
        try #require(hunter.thrown.count == 1)
        let thrown = hunter.thrown[0], point = simd_make_float3(thrown.lie * SIMD4(0, Spear.long, 0, 1)), end = simd_make_float3(thrown.lie * SIMD4(0, 0, 0, 1))
        #expect((0.2...0.45).contains(thrown.at - begun), "after \(thrown.at - begun) s")
        let off = SpearRules.Flight(from: SIMD3<Double>(point), toward: hunter.mark).velocity
        #expect(simd_dot(simd_normalize(SIMD3<Double>(point - end)), simd_normalize(off)) > 0.985, "it lies \(point - end), and goes off \(off)")
        #expect(Double(point.z) > Hunter.start.y + 0.5)
        #expect(hunter.player.errands.isEmpty && hunter.player.person?.isBusy == false && !hunter.player.isThrowing, "and they stand there as before")
    }

    /// Before they have drawn it back there is nothing to throw it with: they put it back, and nothing has happened.
    @Test(arguments: [0.05, 0.3, 0.7]) func lettingGoTooEarlyPutsItAway(after seconds: Double) throws {
        let hunter = try Hunter()
        hunter.player.aim()
        hunter.go(seconds)
        hunter.player.letGo()
        #expect(!hunter.player.isAiming && !hunter.player.isThrowing)
        hunter.go(2)
        #expect(hunter.thrown.isEmpty && hunter.isOnTheirBack && hunter.player.errands.isEmpty && hunter.player.person?.isBusy == false)
    }

    /// The same for whoever has drawn it back and thinks better of it.
    @Test func itCanBeLoweredAgain() throws {
        let hunter = try Hunter()
        hunter.draw()
        hunter.player.lower()
        #expect(!hunter.player.isAiming)
        hunter.go(2)
        #expect(hunter.thrown.isEmpty && hunter.isOnTheirBack && hunter.player.errands.isEmpty)
        // One that they have not taken off their back yet stays there.
        hunter.player.see(to: Errand(act: .stick, spot: Hunter.start + SIMD2(0, 0.6), edge: 0.1, thing: 1))
        hunter.go(0.2)
        hunter.player.aim()
        hunter.player.lower()
        #expect(hunter.player.errands.count == 1)
    }

    /// Nobody is kept from walking off, and what they have in their hand goes onto their back on the way.
    @Test func whoeverWalksOffPutsItAway() throws {
        let hunter = try Hunter()
        hunter.draw()
        hunter.go(0.7, input: SIMD2(1, 0))
        #expect(simd_length(hunter.player.velocity) > 2 && !hunter.player.isAiming)
        hunter.go(1.3, input: SIMD2(1, 0))
        #expect(hunter.thrown.isEmpty && hunter.isOnTheirBack && hunter.player.errands.isEmpty)
    }

    /// Asked again before it is back there they go on from where it is, and do not have to put it away first.
    @Test(arguments: [false, true]) func askedAgainTheyGoOnFromThere(walking: Bool) throws {
        let hunter = try Hunter()
        hunter.draw()
        hunter.player.lower()
        if walking { hunter.go(0.15, input: SIMD2(0, 1)) } else { hunter.go(0.15) }
        let from = hunter.time
        hunter.draw()
        #expect(hunter.player.isReady && hunter.time - from < 1, "after \(hunter.time - from) s")
        #expect(hunter.player.errands.count == 1)
    }

    /// Passing out they let go of it, and whoever is put somewhere else has it on their back there.
    @Test func whoeverGoesDownDoesNotThrowIt() throws {
        let hunter = try Hunter()
        hunter.draw()
        hunter.player.fall()
        #expect(!hunter.player.isAiming)
        hunter.go(2)
        #expect(hunter.thrown.isEmpty && hunter.isOnTheirBack)
        let another = try Hunter()
        another.draw()
        another.player.place(x: 20, z: 20, facing: 1, on: another.terrain)
        another.go(0.1)
        #expect(another.thrown.isEmpty && another.isOnTheirBack && another.player.errands.isEmpty && !another.player.isAiming)
    }
}
