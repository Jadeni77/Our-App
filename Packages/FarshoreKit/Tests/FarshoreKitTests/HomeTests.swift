import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Where somebody is at home. What comes of that is in `IslandHomeTests`.
struct HomeTests {
    private static let flat = Ground.flat(), then = Date(timeIntervalSince1970: 1_800_000_000)
    private func shelter(_ x: Double, _ z: Double, logs: Int = 10) -> Shelter {
        Shelter(id: UUID(), place: Shelter.Place(x: x, z: z, yaw: 0), logs: Array(repeating: LogSize(long: 1.53, thick: 0.135), count: logs))
    }
    private func fire(_ x: Double, _ z: Double) -> FirePosition { FirePosition(id: UUID(), x: x, z: z) }

    /// **A roof of their own is home,** however long they have had a fire. Without one it is the oldest fire, and there always is somewhere.
    @Test func aShelterIsHomeBeforeAnyFire() {
        let fires = [fire(10, 10), fire(45, 45)], shelter = shelter(30, 20)
        #expect(Home.among([shelter], used: [shelter.id: Self.then], fires: fires, on: Self.flat) == .shelter(shelter))
        #expect(Home.among([], used: [:], fires: fires, on: Self.flat) == .fire(fires[0]))
        #expect(Home.among([], used: [:], fires: [], on: Self.flat) == .landing(SIMD2(Self.flat.landing.x, Self.flat.landing.z)))
    }

    /// Not before it is done.
    @Test func whatHasNoRoofYetIsNoHome() {
        let fire = fire(10, 10), whole = shelter(30, 20)
        #expect(whole.isDone)
        for logs in 0..<whole.logs.count {
            var part = whole
            part.logs = Array(whole.logs.prefix(logs))
            guard !part.isDone else { continue }
            #expect(Home.among([part], used: [part.id: Self.then], fires: [fire], on: Self.flat) == .fire(fire), "\(logs) logs")
        }
    }

    /// Of several it is the one that they built at or slept in last, whichever came first. If nobody knows when that was, it was long ago.
    @Test func itIsTheOneThatWasUsedLast() {
        let three = [shelter(12, 12), shelter(40, 12), shelter(12, 40)]
        for last in 0..<3 {
            var used: [UUID: Date] = [:]
            for (n, one) in three.enumerated() { used[one.id] = Self.then + (n == last ? 500 : Double(n)) }
            #expect(Home.among(three, used: used, fires: [], on: Self.flat) == .shelter(three[last]))
            #expect(Home.among(three, used: [three[last].id: Self.then], fires: [], on: Self.flat) == .shelter(three[last]))
        }
        // And one that they have only begun since then does not count.
        let begun = shelter(40, 40, logs: 3)
        #expect(Home.among([three[0], begun], used: [three[0].id: Self.then, begun.id: Self.then + 9], fires: [], on: Self.flat) == .shelter(three[0]))
    }

    /// Whoever is at one of them now is there after they were at any other, whatever the clock says.
    @Test func whatIsLastIsLast() {
        let used = [UUID(): Self.then, UUID(): Self.then - 50]
        #expect(Home.next(after: used, now: Self.then + 60) == Self.then + 60)
        for back in [0.0, 1, 40, 90_000] {
            let next = Home.next(after: used, now: Self.then - back)
            #expect(next > Self.then && next < Self.then + 1, "\(next)")
        }
        #expect(Home.next(after: [:], now: Self.then) == Self.then)
    }

    /// **Nobody is at home where there is no way off,** neither at a shelter nor at a fire: whoever woke up there would be shut in for good.
    @Test func nobodyIsAtHomeOnALedge() {
        let ledge = Ground.drawn { x, z in abs(x - 32) < 4 && abs(z - 32) < 4 ? 70 : 40 }
        let up = shelter(32, 32), down = shelter(12, 12), fires = [fire(33, 33), fire(50, 50)], used = [up.id: Self.then + 9, down.id: Self.then]
        #expect(Home.among([up, down], used: used, fires: fires, on: ledge) == .shelter(down))
        #expect(Home.among([up], used: used, fires: fires, on: ledge) == .fire(fires[1]))
        #expect(Home.among([up], used: used, fires: [fires[0]], on: ledge) == .landing(SIMD2(ledge.landing.x, ledge.landing.z)))
    }

    /// Its middle, whatever it is.
    @Test func whereItIs() {
        #expect(Home.shelter(shelter(30, 20)).spot == SIMD2(30, 20) && Home.fire(fire(4, 7)).spot == SIMD2(4, 7) && Home.landing(SIMD2(1, 2)).spot == SIMD2(1, 2))
    }
}
