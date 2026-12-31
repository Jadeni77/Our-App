import Foundation
import simd

/// One of the logs of a tree that was cut down: of which tree (`Tree.name`), and the how many-eth it is,
/// counted from the stump.
public struct LogName: Hashable, Sendable {
    public let tree: Int, n: Int

    public init(tree: Int, n: Int) { (self.tree, self.n) = (tree, n) }
}

/// A log that lies there, and how big it is, in metres.
public struct LyingLog: Equatable, Sendable {
    public let name: LogName
    public let place: FelledTree.Log
    /// From end to end, and from the middle of it to the bark.
    public let long: Double, thick: Double

    var middle: SIMD2<Double> { SIMD2(place.x, place.z) }
    /// Which way its thinner end is.
    var along: SIMD2<Double> { SIMD2(sin(place.yaw), cos(place.yaw)) }

    /// The spot on it that is nearest to there.
    func nearest(to spot: SIMD2<Double>) -> SIMD2<Double> { middle + along * min(max(simd_dot(spot - middle, along), -long / 2), long / 2) }

    /// Whether it lies on that, and no hand gets at it. A bush and a spring are too big for that.
    func covers(_ point: ForagePoint) -> Bool {
        let spot = SIMD2(point.x, point.z)
        return point.supply != nil && simd_distance(nearest(to: spot), spot) < thick + 0.05
    }
}

/// What can be done with a log: it is carried on the shoulder, one at a time, put down somewhere else, or
/// burnt.
public enum LogRules {
    /// How long it burns: as long as so many sticks. That is a night, and what a tree is cut down for.
    private static let sticks = 5
    /// The same in seconds.
    public static let seconds = Double(sticks) * FireRules.secondsPerStick

    /// How fast somebody goes with one on their shoulder, at most, in metres a second: half as fast as without.
    static let pace = 1.4

    /// Whether another one would go on, all of it.
    public static func hasRoom(_ left: Double) -> Bool { left <= FireRules.full - seconds }

    /// The one they are at: the nearest of it counts, and not its middle.
    static func log(from player: SIMD2<Double>, among logs: [LyingLog], where isMeant: (LyingLog) -> Bool = { _ in true }) -> LyingLog? {
        ProximityRules.nearestInReach(from: (x: player.x, z: player.y), among: logs, at: { log in
            let near = log.nearest(to: player)
            return (x: near.x, z: near.y)
        }, where: isMeant)
    }

    /// Where they stand to lift it: beside the middle of it, on the side that they are on. `nil` if nobody
    /// can stand there.
    /// - Parameter arm: how far in front of them their hands are, down on one knee.
    static func stand(at log: LyingLog, from player: SIMD2<Double>, reaching arm: Double, on terrain: Terrain, among obstacles: Obstacles) -> SIMD2<Double>? {
        let out = SIMD2(log.along.y, -log.along.x), side = simd_dot(player - log.middle, out) < 0 ? -1.0 : 1
        let spot = log.middle + out * side * (log.thick + arm)
        // It is they who would be in the way of it, and not it in theirs.
        return obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body - 0.05) && LocomotionRules.canStand(atX: spot.x, z: spot.y, on: terrain) ? spot : nil
    }

    // MARK: - Putting it down

    /// Where that is tried, from the best to the worst: how far they turn for it, how much farther off it is than their
    /// hands are when they kneel, and by how much it does not lie straight across.
    private static let tries: [(turn: Double, farther: Double, slant: Double)] = {
        let degree = Double.pi / 180
        var all: [(turn: Double, farther: Double, slant: Double, worse: Double)] = []
        for turn in stride(from: -180.0, to: 180, by: 20) {
            for farther in [0, 0.16, 0.32] {
                for slant in stride(from: -45.0, through: 45, by: 15) {
                    var worse = abs(turn) / 20
                    worse += farther * 3
                    worse += abs(slant) / 30
                    all.append((turn * degree, farther, slant * degree, worse))
                }
            }
        }
        all.sort { $0.worse < $1.worse }
        return all.map { (turn: $0.turn, farther: $0.farther, slant: $0.slant) }
    }()

    /// How much higher or lower than their feet it may lie. They let go of it in front of them.
    private static let step = 0.6

    /// Where somebody puts one down that is so big: across in front of them, or as near to that as there is
    /// room for all of it. `nil` if there is none anywhere round them.
    ///
    /// They can lift it again from where they are: between trunks it may be what shuts them in.
    ///
    /// - Parameters:
    ///   - isThinRight: whether its thinner end is at their right hand.
    ///   - arm: how far in front of them their hands are, down on one knee.
    ///   - food: what it is not put down on, unless that only lies about.
    ///   - isOpen: whether nothing else is about to be there.
    static func place(long: Double, thick: Double, isThinRight: Bool, from player: SIMD2<Double>, reaching arm: Double, facing: Double, on terrain: Terrain, among obstacles: Obstacles,
                      clearOf food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> FelledTree.Log? {
        let height = terrain.height(atX: player.x, z: player.y), sea = terrain.definition.seaLevel
        let near = food.filter { !$0.makesWay && hypot($0.x - player.x, $0.z - player.y) < 4 }
        // Round spots all along it. Its ends are cut straight, and the last ones go a little beyond them for the
        // corners.
        let count = max(Int((long / 0.3).rounded(.up)), 1), room = long - thick
        let spots: [Double] = (0...count).map { n in
            let share = Double(n) / Double(count)
            return (share - 0.5) * room
        }
        func isDryAndClear(_ at: SIMD2<Double>) -> Bool { obstacles.isClear(x: at.x, z: at.y, radius: thick) && terrain.height(atX: at.x, z: at.y) > sea - 0.1 && isOpen(at) }
        func canStand(_ at: SIMD2<Double>) -> Bool { LocomotionRules.canStand(atX: at.x, z: at.y, on: terrain) }
        func isFree(_ log: LyingLog) -> Bool {
            let half = log.along * (long / 2)
            guard abs(terrain.height(atX: log.place.x, z: log.place.z) - height) < step, spots.allSatisfy({ isDryAndClear(log.middle + log.along * $0) }) else { return false }
            guard canStand(log.middle), canStand(log.middle - half), canStand(log.middle + half) else { return false }
            guard stand(at: log, from: player, reaching: arm, on: terrain, among: obstacles) != nil else { return false }
            return near.allSatisfy { point in
                let at = SIMD2(point.x, point.z)
                return simd_distance(log.nearest(to: at), at) > point.ground + thick
            }
        }
        // As a heading, what is to the right is less.
        let aside = isThinRight ? -Double.pi / 2 : Double.pi / 2
        for (turn, farther, slant) in tries {
            let way = facing + turn, at = player + SIMD2(sin(way), cos(way)) * (arm + thick + farther)
            let log = LyingLog(name: LogName(tree: 0, n: 0), place: FelledTree.Log(x: at.x, z: at.y, yaw: way + slant + aside), long: long, thick: thick)
            if isFree(log) { return log.place }
        }
        return nil
    }
}
