import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Logs that lie there: which one they are at, where one can be put down, and how long it burns.
struct LogRulesTests {
    private func log(_ x: Double, _ z: Double, _ yaw: Double, long: Double = 1.6, thick: Double = 0.13, n: Int = 0) -> LyingLog {
        LyingLog(name: LogName(tree: 7, n: n), place: FelledTree.Log(x: x, z: z, yaw: yaw), long: long, thick: thick)
    }
    /// How far it is from there to the nearest of the wood of a log.
    private func away(_ spot: SIMD2<Double>, from log: LyingLog) -> Double {
        stride(from: -0.5, through: 0.5, by: 0.01).map { simd_distance(spot, SIMD2(log.place.x + sin(log.place.yaw) * log.long * $0, log.place.z + cos(log.place.yaw) * log.long * $0)) }.min()!
    }

    /// How far something round is from a log, seen from above: that has its ends cut straight. Less than nothing
    /// is in it.
    private func gap(_ trunk: Obstacle, _ log: LyingLog) -> Double {
        let from = SIMD2(trunk.x - log.place.x, trunk.z - log.place.z), along = SIMD2(sin(log.place.yaw), cos(log.place.yaw))
        let far = abs(simd_dot(from, along)) - log.long / 2, off = abs(from.x * along.y - from.y * along.x) - log.thick
        return (far > 0 && off > 0 ? hypot(far, off) : max(far, off)) - trunk.radius
    }

    // MARK: - Which one

    /// **All along it.** One that lies there with its end at their feet is what they are standing at, however
    /// far off the middle of it is.
    @Test func aLogIsReachedAnywhereAlongIt() {
        for yaw in stride(from: 0.0, to: 6.2, by: 0.7) {
            let lying = log(30, 30, yaw)
            for i in 0..<40 {
                let spot = SIMD2(30 + 3 * sin(Double(i) * 2.4) * Double(i) / 40, 30 + 3 * cos(Double(i) * 2.4) * Double(i) / 40)
                #expect(abs(simd_distance(spot, lying.nearest(to: spot)) - away(spot, from: lying)) < 0.02)
            }
            let end = SIMD2(30 + sin(yaw) * 0.8, 30 + cos(yaw) * 0.8), out = SIMD2(sin(yaw), cos(yaw))
            #expect(LogRules.log(from: end + out * (ProximityRules.reachDistance - 0.01), among: [lying]) == lying)
            #expect(LogRules.log(from: end + out * (ProximityRules.reachDistance + 0.01), among: [lying]) == nil)
        }
    }

    /// Something small that has its middle under it, or right beside the bark. And as far as it goes, and no farther.
    @Test func itLiesOnWhatIsUnderIt() {
        let log = LyingLog(name: LogName(tree: 1, n: 0), place: .init(x: 10, z: 10, yaw: 0), long: 1.6, thick: 0.15)
        func isUnder(_ x: Double, _ z: Double, _ kind: ForagePoint.Kind = .loose(.stone)) -> Bool { log.covers(ForagePoint(id: 1, x: x, z: z, kind: kind)) }
        #expect(isUnder(10, 10) && isUnder(10.14, 9.4) && isUnder(9.86, 10.75, .loose(.wood)))
        #expect(!isUnder(10.3, 10) && !isUnder(10, 11.1) && !isUnder(9.7, 9.4))
        #expect(!isUnder(10, 10, .berries) && !isUnder(10, 10, .spring))
    }

    /// The nearest one that they can get at, as with everything else.
    @Test func theNearestLogIsMeant() {
        let logs = [log(30, 30, 0, n: 0), log(31, 30, 0, n: 1), log(33, 30, 0, n: 2)]
        #expect(LogRules.log(from: SIMD2(30.6, 30.5), among: logs) == logs[1])
        #expect(LogRules.log(from: SIMD2(30.6, 30.5), among: logs) { $0 != logs[1] } == logs[0])
        #expect(LogRules.log(from: SIMD2(30.6, 30.5), among: []) == nil)
    }

    /// **Beside the middle of it, on the side that they are on**: they do not climb over it. If there is
    /// something in the way there it cannot be lifted from that side.
    @Test func theyLiftItFromWhereTheyAre() throws {
        for yaw in stride(from: 0.0, to: 6.2, by: 0.7) {
            let lying = log(30, 30, yaw), out = SIMD2(cos(yaw), -sin(yaw)), along = SIMD2(sin(yaw), cos(yaw))
            for side in [-1.0, 1] {
                let there = SIMD2(30, 30) + out * side * 0.68
                for far in [-1.2, 0, 1.2] {
                    let stand = try #require(LogRules.stand(at: lying, from: SIMD2(30, 30) + out * side * 1.1 + along * far, reaching: 0.55, on: Ground.flat(), among: .none))
                    #expect(simd_distance(stand, there) < 1e-9, "\(stand) and not \(there)")
                }
                let trunk = Obstacles([Obstacle(x: there.x, z: there.y, radius: 0.1)])
                #expect(LogRules.stand(at: lying, from: there, reaching: 0.55, on: Ground.flat(), among: trunk) == nil)
                #expect(LogRules.stand(at: lying, from: SIMD2(30, 30) - out * side, reaching: 0.55, on: Ground.flat(), among: trunk) != nil)
            }
        }
        // On a cliff nobody lifts anything.
        let wall = Ground.drawn { x, _ in x < 30 ? 40 : 60 }
        #expect(LogRules.stand(at: log(29, 30, 0), from: SIMD2(30, 30), reaching: 0.55, on: wall, among: .none) == nil)
    }

    // MARK: - Putting it down

    private func put(_ facing: Double = 0, isThinRight: Bool = true, reaching arm: Double = 0.55, on terrain: Terrain = Ground.flat(), among obstacles: Obstacles = .none, clearOf food: [ForagePoint] = [],
                     where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> FelledTree.Log? {
        LogRules.place(long: 1.6, thick: 0.13, isThinRight: isThinRight, from: SIMD2(32, 32), reaching: arm, facing: facing, on: terrain, among: obstacles, clearOf: food, where: isOpen)
    }
    /// The one that somebody has put down there.
    private func lying(_ place: FelledTree.Log) -> LyingLog { log(place.x, place.z, place.yaw) }
    /// Its two ends and the middle of it, or nearly its ends.
    private func along(_ place: FelledTree.Log, to end: Double = 0.8) -> [SIMD2<Double>] {
        [-end, 0, end].map { SIMD2(place.x + sin(place.yaw) * $0, place.z + cos(place.yaw) * $0) }
    }

    /// **Straight across in front of them**, as far off as their hands are when they kneel: to lift it again they need not take a
    /// step. And with the end at their right hand that was there when they lifted it.
    @Test(arguments: [0.55, 0.71]) func itIsPutDownInFrontOfThem(_ arm: Double) throws {
        for facing in stride(from: -3.0, through: 3.0, by: 0.75) {
            for isThinRight in [false, true] {
                let place = try #require(put(facing, isThinRight: isThinRight, reaching: arm)), ahead = SIMD2(sin(facing), cos(facing)), right = SIMD2(-cos(facing), sin(facing))
                #expect(simd_distance(SIMD2(place.x, place.z), SIMD2(32, 32) + ahead * (arm + 0.13)) < 1e-9)
                let stand = try #require(LogRules.stand(at: lying(place), from: SIMD2(32, 32), reaching: arm, on: Ground.flat(), among: .none))
                #expect(simd_distance(stand, SIMD2(32, 32)) < 1e-9, "they would have to go to \(stand) for it")
                #expect(simd_dot(SIMD2(sin(place.yaw), cos(place.yaw)), right) * (isThinRight ? 1 : -1) > 0.9999)
            }
        }
    }

    /// **Where there is room for all of it.** They turn to where that is, and it is not on their own feet.
    @Test func nothingIsInTheWayOfIt() throws {
        var random = SeededRandom(seed: 11), found = 0, tight = 0
        for _ in 0..<300 {
            let trunks = (0..<14).map { _ in Obstacle(x: 32 + (random.nextDouble() - 0.5) * 6, z: 32 + (random.nextDouble() - 0.5) * 6, radius: 0.15) }.filter { hypot($0.x - 32, $0.z - 32) > 0.5 }
            guard let place = put(random.nextDouble() * 6, among: Obstacles(trunks)) else { tight += 1; continue }
            found += 1
            let lying = lying(place), nearest = trunks.map { gap($0, lying) }.min()!
            #expect(nearest > -0.03, "\(nearest) m from a trunk")
            #expect(away(SIMD2(32, 32), from: lying) > Obstacles.body + 0.13, "on their feet")
            #expect(simd_distance(SIMD2(32, 32), SIMD2(place.x, place.z)) < 1.1, "out of their hands")
        }
        #expect(found > 200 && tight < 60, "\(found) times there was room, and \(tight) times there was none")
    }

    /// **Whoever has put one down can lift it again from where they are**, however close the trunks are round them. They may be shut in
    /// by it.
    @Test(arguments: [0.55, 0.71]) func whatTheyHavePutDownTheyCanLiftAgain(_ arm: Double) {
        var random = SeededRandom(seed: 23), found = 0
        for _ in 0..<600 {
            let trunks = (0..<12).map { _ in Obstacle(x: 32 + (random.nextDouble() - 0.5) * 4.4, z: 32 + (random.nextDouble() - 0.5) * 4.4, radius: 0.15) }
            let solid = Obstacles(trunks.filter { hypot($0.x - 32, $0.z - 32) > $0.radius + Obstacles.body })
            guard let place = put(random.nextDouble() * 6, reaching: arm, among: solid) else { continue }
            found += 1
            #expect(LogRules.stand(at: lying(place), from: SIMD2(32, 32), reaching: arm, on: Ground.flat(), among: solid) != nil, "\(place)")
        }
        #expect(found > 150, "\(found) times there was room")
    }

    /// The nearer to where they look the better: nobody turns round who has room in front of them.
    @Test func theyDoNotTurnFartherThanTheyHaveTo() throws {
        // A trunk right in front of them.
        let place = try #require(put(among: Obstacles([Obstacle(x: 32, z: 32.72, radius: 0.15)])))
        let turned = atan2(place.x - 32, place.z - 32)
        #expect(abs(turned) < 1.2 && hypot(place.x - 32, place.z - 32) < 1.1, "\(turned) to the side")
    }

    /// **Not in the sea and not where nobody can stand**: it would be gone.
    @Test func itIsPutDownWhereItCanBeGotAt() throws {
        let shore = Ground.drawn(seaLevel: 50) { _, z in z > 32 ? 49 : 50.4 }
        for facing in stride(from: -3.0, through: 3.0, by: 0.5) {
            let place = try #require(put(facing, on: shore)), along = SIMD2(sin(place.yaw), cos(place.yaw))
            for far in [-0.8, 0, 0.8] { #expect(shore.height(atX: place.x + along.x * far, z: place.z + along.y * far) > 49.85, "in the sea, looking \(facing)") }
        }
        #expect(put(on: Ground.drawn(seaLevel: 50) { _, _ in 49 }) == nil, "in the middle of it there is no such place")
        // A step in front of them.
        let edge = Ground.drawn { _, z in z > 33 ? 30 : 50 }
        #expect(try #require(put(on: edge)).z < 32.5, "over the edge")
    }

    /// **None of it is over an edge.** With one end in the air it would hang there, and nobody could stand beside it.
    @Test func allOfItLiesOnTheGround() throws {
        let edge = Ground.drawn { x, _ in x > 33 ? 30 : 50 }
        for facing in stride(from: -3.0, through: 3.0, by: 0.5) {
            for spot in along(try #require(put(facing, on: edge))) { #expect(edge.height(atX: spot.x, z: spot.y) > 49.9, "\(spot) is over the edge, looking \(facing)") }
        }
    }

    /// They let go of it in front of them, so it does not lie on a bank that is up to their knees, nor below one.
    @Test func itLiesAboutAsHighAsTheyStand() throws {
        let slope = Ground.drawn { _, z in 20 + z }
        for facing in stride(from: -3.0, through: 3.0, by: 0.5) {
            let place = try #require(put(facing, on: slope))
            #expect(abs(slope.height(atX: place.x, z: place.z) - 52) < 0.61, "looking \(facing)")
        }
    }

    /// A tree that is on its way down is not in the way yet, and it would come down on it.
    @Test func itIsNotPutDownWhereSomethingIsAboutToLie() throws {
        for spot in along(try #require(put { $0.y < 32 }), to: 0.73) { #expect(spot.y < 32) }
        #expect(put { _ in false } == nil)
    }

    /// Not on what somebody lives on, either.
    @Test func itIsPutDownOnNothingToEatOrDrink() throws {
        for (kind, far) in [(.berries, 33.2), (.spring, 33.2), (.vine, 32.7), (.crop(isRipe: false), 32.7)] as [(ForagePoint.Kind, Double)] {
            let point = ForagePoint(id: 3, x: 32, z: far, kind: kind), place = try #require(put(clearOf: [point]))
            #expect(away(SIMD2(32, far), from: lying(place)) > max(point.edge, 0.4), "\(kind)")
        }
        // What only lies about makes way, as it does for a fire.
        let stick = ForagePoint(id: 3, x: 32, z: 32.7, kind: .loose(.wood))
        #expect(put(clearOf: [stick]) == put())
    }

    /// **There is next to always somewhere**, at every tree on the island and in every direction from it.
    @Test(arguments: [0.55, 0.71]) func thereIsRoomNextToEverywhere(_ arm: Double) throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), things = IslandThings.load(.farshore02, from: .module)
        let food = ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle))), obstacles = Obstacles(ForageField.cleared(things, for: food).map(\.obstacle))
        var tried = 0, without = 0
        for tree in FellingRules.trees(among: things, besides: food) {
            for i in 0..<3 {
                let round = Double(i) * 2.1 + Double(tree.name), spot = SIMD2(tree.thing.x + sin(round) * 1.4, tree.thing.z + cos(round) * 1.4)
                guard LocomotionRules.canStand(atX: spot.x, z: spot.y, on: terrain), obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body), terrain.height(atX: spot.x, z: spot.y) > terrain.definition.seaLevel else { continue }
                tried += 1
                if LogRules.place(long: 1.7, thick: 0.16, isThinRight: true, from: spot, reaching: arm, facing: round, on: terrain, among: obstacles, clearOf: food) == nil { without += 1 }
            }
        }
        #expect(tried > 1200 && without * 200 < tried, "\(without) of \(tried) without")
    }

    // MARK: - On a fire

    /// **As long as a night**, and a stick less would not be.
    @Test func itBurnsForANight() {
        let night = (1 - SessionClock.duskFraction) * SessionClock.dayLength
        #expect(LogRules.seconds > night && LogRules.seconds - FireRules.secondsPerStick < night)
        #expect(LogRules.seconds == 5 * FireRules.secondsPerStick)
    }

    /// All of it goes on, or none of it does.
    @Test func allOfItGoesOnOrNoneOfIt() {
        #expect(LogRules.hasRoom(0) && LogRules.hasRoom(FireRules.full - LogRules.seconds))
        #expect(!LogRules.hasRoom(FireRules.full - LogRules.seconds + 0.01) && !LogRules.hasRoom(FireRules.full))
    }
}
