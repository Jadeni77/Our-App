import Foundation
import simd

/// How a spear flies, and what it comes down in.
///
/// **It gets to where it is aimed at.** The throw makes up for what the spear drops on the way, so nobody has to aim above
/// anything. What is left to whoever throws it is to get near, and to wait until a deer stands still: it takes a moment to
/// get there.
enum SpearRules {
    /// Metres a second, and how much faster it drops with every second.
    static let speed = 19.0, drop = 9.81
    /// Metres. What is farther off than that is not aimed at.
    static let reach = 30.0

    /// What it came down in.
    enum Hit: Equatable, Sendable { case ground, wood, stone, sea, deer(Int) }
    /// And where: on the outside of that, and which way is out of it there.
    struct Landing: Sendable { let what: Hit, at: SIMD3<Double>, out: SIMD3<Double> }

    /// All that it can come down in, but the deer.
    struct Ground {
        let terrain: Terrain
        /// What there is to walk into. Of the trees and the rocks among them `skins` knows better, and the others are as round as they are there.
        var obstacles: Obstacles
        var skins = Skins.none
        /// Where the ground itself is rock.
        var cover: GroundCover?
        /// Metres. Where the sea is not even that deep a spear gets to the ground.
        private static let shallow = 0.4

        /// Whether the sea is deeper than that there.
        func isSea(_ spot: SIMD2<Double>) -> Bool { terrain.height(atX: spot.x, z: spot.y) < terrain.definition.seaLevel - Self.shallow }

        /// Whether what that was the outside of is there still. Trees are cut down, and logs carried off.
        func isThere(_ into: Landing) -> Bool { hit(into.at + into.out * 0.05, into.at - into.out * 0.05)?.what == into.what }

        /// What it gets into on that short way, if it is anything that does not walk about.
        func hit(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Landing? {
            let before = from.y - terrain.height(atX: from.x, z: from.z), over = to.y - terrain.height(atX: to.x, z: to.z)
            let part = over <= 0 ? max(before, 0) / max(before - over, 1e-9) : .infinity
            if let (soon, into) = skins.hit(from, to, among: obstacles), soon <= part { return into }
            if let thing = obstacles.things(atX: to.x, z: to.z, above: over).first(where: { !skins.knows($0) }) {
                let what = obstacles.fires.contains(thing) ? Hit.stone : .wood, middle = SIMD2(thing.x, thing.z), off = SIMD2(from.x, from.z) - middle
                // From above onto a stump, or against the side of it.
                guard before < thing.top, simd_length(off) > 0 else { return Landing(what: what, at: SIMD3(to.x, to.y - over + thing.top, to.z), out: SIMD3(0, 1, 0)) }
                let out = simd_normalize(off), edge = middle + out * thing.radius
                return Landing(what: what, at: SIMD3(edge.x, to.y, edge.y), out: SIMD3(out.x, 0, out.y))
            }
            let sea = terrain.definition.seaLevel
            if from.y > sea, to.y <= sea, isSea(SIMD2(to.x, to.z)) {
                let at = from + (to - from) * ((from.y - sea) / (from.y - to.y))
                return Landing(what: .sea, at: SIMD3(at.x, sea, at.z), out: SIMD3(0, 1, 0))
            }
            guard over <= 0 else { return nil }
            let at = from + (to - from) * min(part, 1)
            return Landing(what: cover?.kind(atX: at.x, z: at.z, on: terrain) == .rock ? .stone : .ground, at: SIMD3(at.x, terrain.height(atX: at.x, z: at.z), at.z), out: SIMD3<Double>(terrain.up(atX: at.x, z: at.z)))
        }
    }

    // MARK: - In the air

    struct Flight: Sendable {
        /// Where its point is.
        private(set) var at: SIMD3<Double>
        private(set) var velocity: SIMD3<Double>

        init(from hand: SIMD3<Double>, toward spot: SIMD3<Double>) { (at, velocity) = (hand, SpearRules.thrown(from: hand, toward: spot)) }

        /// - Returns: what it has come down in, if it has.
        mutating func step(_ seconds: Double, on ground: Ground, among deer: [Deer]) -> Landing? {
            // As short that it is not through a deer or a trunk in one of them.
            let steps = max((seconds * 150).rounded(.up), 1), dt = seconds / steps
            for _ in 0..<Int(steps) {
                let was = at
                at += velocity * dt - SIMD3(0, drop * dt * dt / 2, 0)
                velocity.y -= drop * dt
                if let struck = deer.first(where: { SpearRules.isStruck($0, was, at, ground.terrain) }) { return Landing(what: .deer(struck.id), at: at, out: -simd_normalize(velocity)) }
                if let into = ground.hit(was, at) {
                    at = into.at
                    return into
                }
            }
            return nil
        }
    }

    /// How fast it leaves the hand, and which way, to come through that spot: the flatter one of the two ways there are. What is
    /// too far or too high for either gets it thrown straight that way.
    private static func thrown(from hand: SIMD3<Double>, toward spot: SIMD3<Double>) -> SIMD3<Double> {
        let way = spot - hand, along = SIMD2(way.x, way.z), far = simd_length(along), v = speed * speed
        let left = v * v - drop * (drop * far * far + 2 * way.y * v)
        guard far > 0.5, left >= 0 else { return simd_length(way) > 0 ? simd_normalize(way) * speed : SIMD3(0, -speed, 0) }
        let up = atan2(v - left.squareRoot(), drop * far), level = along / far * cos(up)
        return SIMD3(level.x, sin(up), level.y) * speed
    }

    // MARK: - A deer

    /// A part of it: everything as near as that to a line.
    private typealias Part = (from: SIMD3<Double>, to: SIMD3<Double>, round: Double)

    /// Its body from the rump to the chest, and its neck and head, as `DeerBody` holds them. Its legs are too thin to be hit.
    private static func parts(of deer: Deer, on terrain: Terrain) -> [Part] {
        let ahead = SIMD2(sin(deer.heading), cos(deer.heading))
        func spot(_ far: Double, _ up: Double) -> SIMD3<Double> {
            let at = deer.place + ahead * far
            return SIMD3(at.x, terrain.height(atX: at.x, z: at.y) + up, at.y)
        }
        // A little more than there is of it, for a thumb on a small screen.
        func whole(_ middle: Double, neck: Double, head: SIMD3<Double>) -> [Part] {
            [(spot(-0.24, middle), spot(0.26, middle), 0.24), (spot(0.42, neck), head, 0.16)]
        }
        switch deer.doing {
        case .grazes: return whole(0.64, neck: 0.55, head: spot(0.70, 0.14))
        case .walks, .flees: return whole(0.65, neck: 0.72, head: spot(0.79, 0.95))
        case .minds, .looks: return whole(0.72, neck: 0.80, head: spot(0.56, 1.17))
        case .falls: return []
        }
    }

    /// Where whoever wants to hit it looks.
    static func middle(of deer: Deer, on terrain: Terrain) -> SIMD3<Double> {
        guard let body = parts(of: deer, on: terrain).first else { return SIMD3(deer.place.x, terrain.height(atX: deer.place.x, z: deer.place.y), deer.place.y) }
        return (body.from + body.to) / 2
    }

    static func isStruck(_ deer: Deer, _ from: SIMD3<Double>, _ to: SIMD3<Double>, _ terrain: Terrain) -> Bool {
        guard simd_distance(deer.place, SIMD2(to.x, to.z)) < 1.5 else { return false }
        return parts(of: deer, on: terrain).contains { apart(from, to, $0.from, $0.to) < $0.round }
    }

    /// How far apart two lines are where they are nearest, from end to end.
    private static func apart(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>, _ d: SIMD3<Double>) -> Double {
        let one = b - a, two = d - c, off = a - c
        let aa = simd_dot(one, one), ee = simd_dot(two, two), f = simd_dot(two, off), cc = simd_dot(one, off), bb = simd_dot(one, two)
        let most = aa * ee - bb * bb
        var s = most > 1e-12 ? min(max((bb * f - cc * ee) / most, 0), 1) : 0
        let t = min(max((bb * s + f) / max(ee, 1e-12), 0), 1)
        s = min(max((bb * t - cc) / max(aa, 1e-12), 0), 1)
        return simd_distance(a + one * s, c + two * t)
    }

    // MARK: - Aiming

    /// What the dot in the middle of the picture is on, and where that is.
    /// - Parameters:
    ///   - eye: where the view is from: behind whoever throws. What is between the two of them is not aimed at.
    ///   - feet: where whoever throws stands.
    static func sight(from eye: SIMD3<Double>, along way: SIMD3<Double>, past feet: SIMD2<Double>, on ground: Ground, among deer: [Deer]) -> (at: SIMD3<Double>, on: Hit?) {
        let level = SIMD2(way.x, way.z), off = feet - SIMD2(eye.x, eye.z), step = 0.1
        var far = simd_length(level) > 0.1 ? max(simd_dot(off, level) / simd_dot(level, level), 0) + 0.5 : 0.5, was = eye + way * far
        while far < reach {
            far += step
            let at = eye + way * far
            if let seen = deer.first(where: { isStruck($0, was, at, ground.terrain) }) { return (at, .deer(seen.id)) }
            if let into = ground.hit(was, at) { return (into.at, into.what) }
            was = at
        }
        return (was, nil)
    }

    // MARK: - Where it lies

    /// Whether anybody who walks about on the island gets to what lies there: they can be there or right beside it, and get away from there again.
    static func isInReach(_ spot: SIMD2<Double>, on ground: Ground) -> Bool {
        var ways = Ways(ground: ground)
        return ways.lead(to: spot)
    }

    /// Where it is to be found that came down there: right there, if anybody gets to it. What the sea has got, or a hole between the cliffs, is found on the side that it was
    /// thrown from, as near to that as they get. Whoever threw it stands somewhere, so there is such a place.
    static func rest(_ at: SIMD2<Double>, from: SIMD2<Double>, on ground: Ground) -> SIMD2<Double> {
        let shore = ground.terrain.definition.seaLevel - 0.2, far = simd_distance(at, from)
        func isDry(_ spot: SIMD2<Double>) -> Bool { ground.terrain.height(atX: spot.x, z: spot.y) > shore }
        var ways = Ways(ground: ground)
        guard far > 0, !isDry(at) || !ways.lead(to: at) else { return at }
        for off in stride(from: 0.25, to: far, by: 0.25) {
            let spot = at + (from - at) * (off / far)
            if isDry(spot), ways.leadAway(from: spot) { return spot }
        }
        return from
    }

    /// Where people get to on foot. What has turned out to be a hole is one from wherever in it somebody sets out: tried again and again from other spots it would lead out of there
    /// sooner or later, through a gap that nobody finds. And it takes long to look: of 22,000 throws on the island the slowest took 35 ms on a Mac without this, and 2 with it.
    private struct Ways {
        let ground: Ground
        private var holes: [SIMD2<Double>] = []
        /// How far apart the spots are that are tried. And a little less steep than what they can just stand on, for the same reason.
        private static let apart = 0.5, steepest = 1.1

        init(ground: Ground) { self.ground = ground }

        mutating func leadAway(from spot: SIMD2<Double>) -> Bool {
            guard LocomotionRules.canWalk(atX: spot.x, z: spot.y, on: ground.terrain, among: ground.obstacles, steepest: Self.steepest),
                  !holes.contains(where: { simd_distance($0, spot) < Self.apart }) else { return false }
            guard let hole = LocomotionRules.hole(aroundX: spot.x, z: spot.y, on: ground.terrain, among: ground.obstacles, trying: Self.apart, steepest: Self.steepest) else { return true }
            holes += hole
            return false
        }
        /// Right there, or to a spot beside it.
        mutating func lead(to spot: SIMD2<Double>) -> Bool {
            for n in -1..<8 {
                let way = Double(n) * .pi / 4
                if leadAway(from: n < 0 ? spot : spot + SIMD2(sin(way), cos(way)) * 0.7) { return true }
            }
            return false
        }
    }
}
