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
        #expect(Home.among([shelter], bed: nil, used: [shelter.id: Self.then], fires: fires, on: Self.flat) == .shelter(shelter))
        #expect(Home.among([], bed: nil, used: [:], fires: fires, on: Self.flat) == .fire(fires[0]))
        #expect(Home.among([], bed: nil, used: [:], fires: [], on: Self.flat) == .landing(SIMD2(Self.flat.landing.x, Self.flat.landing.z)))
    }

    /// Not before it is done.
    @Test func whatHasNoRoofYetIsNoHome() {
        let fire = fire(10, 10), whole = shelter(30, 20)
        #expect(whole.isDone)
        for logs in 0..<whole.logs.count {
            var part = whole
            part.logs = Array(whole.logs.prefix(logs))
            guard !part.isDone else { continue }
            #expect(Home.among([part], bed: nil, used: [part.id: Self.then], fires: [fire], on: Self.flat) == .fire(fire), "\(logs) logs")
        }
    }

    /// **It is the one that they slept in last themselves, or finished,** whatever anybody has done at the others since. As long as it stands, and is done.
    @Test func theirOwnBedComesFirst() {
        let three = [shelter(12, 12), shelter(40, 12), shelter(12, 40)], fires = [fire(50, 50)]
        for own in 0..<3 {
            let used = Dictionary(uniqueKeysWithValues: three.enumerated().map { n, one in (one.id, n == own ? Self.then : Self.then + 60 + Double(n)) })
            #expect(Home.among(three, bed: three[own].id, used: used, fires: fires, on: Self.flat) == .shelter(three[own]))
            var apart = three
            let last = three.indices.filter { $0 != own }.max()!
            apart[own].logs.removeLast(3)
            #expect(Home.among(apart, bed: three[own].id, used: used, fires: fires, on: Self.flat) == .shelter(three[last]))
            apart.remove(at: own)
            #expect(Home.among(apart, bed: three[own].id, used: used, fires: fires, on: Self.flat) == .shelter(three[last]))
        }
        #expect(Home.among([], bed: three[0].id, used: [:], fires: fires, on: Self.flat) == .fire(fires[0]))
    }

    /// Whoever has no bed of their own yet is where somebody was last. If nobody knows when that was, it was long ago.
    @Test func itIsTheOneThatWasUsedLast() {
        let three = [shelter(12, 12), shelter(40, 12), shelter(12, 40)]
        for last in 0..<3 {
            var used: [UUID: Date] = [:]
            for (n, one) in three.enumerated() { used[one.id] = Self.then + (n == last ? 500 : Double(n)) }
            #expect(Home.among(three, bed: nil, used: used, fires: [], on: Self.flat) == .shelter(three[last]))
            #expect(Home.among(three, bed: nil, used: [three[last].id: Self.then], fires: [], on: Self.flat) == .shelter(three[last]))
        }
        // And one that they have only begun since then does not count.
        let begun = shelter(40, 40, logs: 3)
        #expect(Home.among([three[0], begun], bed: nil, used: [three[0].id: Self.then, begun.id: Self.then + 9], fires: [], on: Self.flat) == .shelter(three[0]))
    }

    /// **Nobody is at home where there is no way off,** neither at a shelter nor at a fire: whoever woke up there would be shut in for good.
    @Test func nobodyIsAtHomeOnALedge() {
        let ledge = Ground.drawn { x, z in abs(x - 32) < 4 && abs(z - 32) < 4 ? 70 : 40 }
        let up = shelter(32, 32), down = shelter(12, 12), fires = [fire(33, 33), fire(50, 50)], used = [up.id: Self.then + 9, down.id: Self.then]
        #expect(Home.among([up, down], bed: nil, used: used, fires: fires, on: ledge) == .shelter(down))
        #expect(Home.among([up, down], bed: up.id, used: used, fires: fires, on: ledge) == .shelter(down))
        #expect(Home.among([up], bed: up.id, used: used, fires: fires, on: ledge) == .fire(fires[1]))
        #expect(Home.among([up], bed: nil, used: used, fires: [fires[0]], on: ledge) == .landing(SIMD2(ledge.landing.x, ledge.landing.z)))
    }

    /// Its middle, whatever it is.
    @Test func whereItIs() {
        #expect(Home.shelter(shelter(30, 20)).spot == SIMD2(30, 20) && Home.fire(fire(4, 7)).spot == SIMD2(4, 7) && Home.landing(SIMD2(1, 2)).spot == SIMD2(1, 2))
    }
}
