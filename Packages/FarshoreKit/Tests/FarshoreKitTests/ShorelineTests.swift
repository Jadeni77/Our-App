import Foundation
import Testing
@testable import FarshoreKit

/// Where the surf is heard from.
struct ShorelineTests {
    /// Land for z above the shore, sea below it, on a gentle beach.
    private func beach(shore: Double) -> Shoreline {
        Shoreline(of: Ground.drawn(seaLevel: 20) { _, z in 20 + (z - shore) * 0.2 })
    }

    /// Along a straight shore it is as far away as the water is.
    @Test(arguments: [4.0, 8, 16]) func aStraightShoreIsAsFarAsItLooks(_ away: Double) {
        let heard = beach(shore: 10).heard(fromX: 32, z: 10 + away, height: 0)
        #expect(abs(heard.away - away) < away * 0.45 + 1, "\(heard.away)")
        #expect(heard.toward.y < -0.5, "it is that way")
        #expect(abs(heard.toward.x) < 0.1)
    }

    /// Drawn on squares, a shore that runs across them corner to corner is found on
    /// twice as many of their sides. There is no more of it for that.
    @Test func aShoreAcrossTheSquaresIsNoLouderThanOneAlongThem() {
        let half = 0.5.squareRoot(), across = Shoreline(of: Ground.drawn(seaLevel: 20) { x, z in 20 + ((x + z - 64) * half + 8) * 0.2 })
        let heard = across.heard(fromX: 32, z: 32, height: 0), along = beach(shore: 24).heard(fromX: 32, z: 32, height: 0)
        #expect(abs(heard.away - along.away) < 1.2, "\(heard.away), \(along.away)")
        #expect(abs(heard.toward.x - heard.toward.y) < 0.1 && heard.toward.x < -0.4)
    }

    @Test func standingInItItIsHere() {
        #expect(beach(shore: 30).heard(fromX: 32, z: 30, height: 0).away < 2)
    }

    @Test func upOnACliffItIsFartherOff() {
        let shore = beach(shore: 10)
        #expect(shore.heard(fromX: 32, z: 14, height: 30).away > shore.heard(fromX: 32, z: 14, height: 0).away + 15)
    }

    /// Water on both sides of you is louder than on one, and comes from neither.
    @Test func onASpitItIsAllAround() {
        let spit = Shoreline(of: Ground.drawn(seaLevel: 20) { _, z in 21.6 - abs(z - 32) * 0.2 })
        let heard = spit.heard(fromX: 32, z: 32, height: 0), one = beach(shore: 24).heard(fromX: 32, z: 32, height: 0)
        #expect(heard.away < one.away * 0.75)
        #expect(abs(heard.toward.y) < 0.1)
    }

    @Test func withNoSeaThereIsNoSurf() {
        let heard = Shoreline(of: Ground.flat()).heard(fromX: 32, z: 32, height: 0)
        #expect(heard.away == .infinity)
        #expect(heard.toward == .zero, "or it is heard from a direction that is not a number")
    }
}
