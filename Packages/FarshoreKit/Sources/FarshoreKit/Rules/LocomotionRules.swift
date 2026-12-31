import Foundation
import simd

/// How input becomes movement. Pure, so it can be tested without a scene.
public enum LocomotionRules {
    /// Metres per second. A 512 m island is then ~3 minutes corner to corner,
    /// which is the "crossable in a couple of minutes" the design asks for.
    public static let walkSpeed: Double = 2.8

    /// Input is `(x: strafe, y: forward)` in the range −1…1.
    ///
    /// **Clamped to a unit disc, never normalised unconditionally.** Normalising
    /// every input would turn a thumb half-over into a full-speed run; leaving
    /// it unclamped would make diagonal movement √2 times faster than straight,
    /// which quietly makes running diagonally the correct way to play.
    public static func displacement(input: SIMD2<Double>, heading: Double, dt: Double) -> SIMD2<Double> {
        let length = sqrt(input.x * input.x + input.y * input.y)
        guard length > 0 else { return SIMD2(0, 0) }
        let scaled = length > 1 ? input / length : input

        // `FollowCamera`'s forward is `(sin heading, cos heading)`, so
        // screen-right is `cross(forward, up) = (-cos heading, sin heading)`
        // for a right-handed world with `up = (0, 1, 0)` — strafe has to
        // point there, not at its negative, or the stick and the screen
        // disagree about which way is right at every heading.
        let cosine = cos(heading), sine = sin(heading)
        let worldX = -scaled.x * cosine + scaled.y * sine
        let worldZ = scaled.x * sine + scaled.y * cosine
        return SIMD2(worldX * walkSpeed * dt, worldZ * walkSpeed * dt)
    }

    /// How quickly a body answers the thumb, in seconds. A tenth of one or so: long
    /// enough that starting and stopping have some weight to them, short enough
    /// that nobody ever feels they are waiting. It is also how far they go on after they have
    /// let go, for every metre a second they were doing.
    static let answering = 0.085

    public static func velocity(_ current: SIMD2<Double>, toward wanted: SIMD2<Double>, dt: Double) -> SIMD2<Double> {
        let next = current + (wanted - current) * (1 - exp(-dt / answering))
        let isStopping = wanted == .zero && (next.x * next.x + next.y * next.y).squareRoot() < 0.05
        return isStopping ? .zero : next
    }

    /// How much of that speed they are ready for, 0 to 1. Nobody goes sideways, or backwards: whoever wants to go
    /// somewhere else turns there first. For less than half of a quarter turn they do not slow down.
    static func readiness(for way: SIMD2<Double>, facing: Double) -> Double {
        let far = simd_length(way)
        return far > 0 ? simd_smoothstep(-0.2, 0.7, simd_dot(way, SIMD2(sin(facing), cos(facing))) / far) : 0
    }

    /// Metres of water you will walk into. Chest-deep: this is a survival game
    /// about an island, and there is nothing out there yet to swim to.
    public static let wadingDepth: Double = 1.15

    /// Water is slow, and slower the more of you is in it.
    public static func wadingFactor(depth: Double) -> Double {
        1 - 0.55 * min(max(depth / wadingDepth, 0), 1)
    }

    /// The steepest ground anybody walks on, in metres up for every one along: fifty degrees.
    /// About there it is bare rock and nothing else to look at (`GroundCover.rock`), so what
    /// stops them can be seen.
    public static let steepest: Double = 1.2

    /// Whether somebody can stand there: not where any of the ground they take up is steeper
    /// than that. So there is no wall in their legs, and nothing of them is over an edge.
    static func canStand(atX x: Double, z: Double, on terrain: Terrain, steepest: Double = Self.steepest) -> Bool {
        underThem.allSatisfy { terrain.steepness(atX: x + $0.x, z: z + $0.y, within: 0.5) <= steepest }
    }

    /// Their middle, and eight spots round it.
    private static let underThem: [SIMD2<Double>] = [.zero] + (0..<8).map { spot in
        let way = Double(spot) * .pi / 4
        return SIMD2(sin(way), cos(way)) * Obstacles.body
    }

    /// Whether there is anywhere to go from there: two hundred square metres, wherever they are.
    /// A ledge in the cliffs has a hundred at the most, and so has a rock in the sea.
    ///
    /// - Parameters:
    ///   - obstacles: what else there is in their way.
    ///   - apart: how far apart the spots are that are tried. The closer, the longer it takes, and
    ///     the fewer narrow ways out are missed.
    static func leadsAnywhere(fromX x: Double, z: Double, on terrain: Terrain, among obstacles: Obstacles = .none, trying apart: Double) -> Bool {
        hole(aroundX: x, z: z, on: terrain, among: obstacles, trying: apart) == nil
    }

    /// All the spots that somebody gets to from there, if it leads nowhere, and `nil` if it does.
    static func hole(aroundX x: Double, z: Double, on terrain: Terrain, among obstacles: Obstacles, trying apart: Double, steepest: Double = Self.steepest) -> [SIMD2<Double>]? {
        let start = SIMD2(0, 0)
        var seen: Set = [start], edge = [start], all: [SIMD2<Double>] = []
        while let at = edge.popLast() {
            let there = SIMD2(x, z) + SIMD2<Double>(at) * apart
            guard at == start || canWalk(atX: there.x, z: there.y, on: terrain, among: obstacles, steepest: steepest) else { continue }
            all.append(there)
            if Double(all.count) * apart * apart > 200 { return nil }
            for way in [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 1), SIMD2(0, -1)] where seen.insert(at &+ way).inserted { edge.append(at &+ way) }
        }
        return all
    }

    /// Whether they can be there on foot: it is not too deep there, not too steep, and nothing stands there.
    static func canWalk(atX x: Double, z: Double, on terrain: Terrain, among obstacles: Obstacles, steepest: Double = Self.steepest) -> Bool {
        terrain.height(atX: x, z: z) >= terrain.definition.seaLevel - wadingDepth && canStand(atX: x, z: z, on: terrain, steepest: steepest)
            && obstacles.isClear(x: x, z: z, radius: Obstacles.body)
    }

    /// Where somebody comes to be at their camp: beside it and never in it, and as near as there is room. That is the first spot,
    /// going round it from behind and then round it again farther out, that is dry, about level with it, not on a cliff, and has
    /// nothing standing on it. And it has to lead somewhere: they may have put logs down all the way round their fire.
    static func beside(_ camp: SIMD2<Double>, looking heading: Double, on terrain: Terrain, among obstacles: Obstacles) -> SIMD2<Double>? {
        for far in [1.9, 2.5, 3.2, 4, 5, 6.2, 7.6, 9.2] {
            for around in [0.25, -0.25, 0.8, -0.8, 1.4, -1.4, 2.1, -2.1, 2.9] {
                let spot = spot(beside: camp, looking: heading, far: far, around: around)
                guard hasRoom(at: spot, beside: camp, on: terrain, among: obstacles), leadsAnywhere(fromX: spot.x, z: spot.y, on: terrain, among: obstacles, trying: 0.5) else { continue }
                return spot
            }
        }
        return nil
    }
    /// One of those spots. The first of them is where they are as a rule: a step before it, and a little to the right for whoever looks at both of them.
    static func spot(beside camp: SIMD2<Double>, looking heading: Double, far: Double = 1.9, around: Double = 0.25) -> SIMD2<Double> {
        camp - SIMD2(sin(heading + around), cos(heading + around)) * far
    }
    /// Whether somebody can stand there, wherever it leads.
    static func hasRoom(at spot: SIMD2<Double>, beside camp: SIMD2<Double>, on terrain: Terrain, among obstacles: Obstacles) -> Bool {
        let height = terrain.height(atX: spot.x, z: spot.y), level = terrain.height(atX: camp.x, z: camp.y), far = hypot(spot.x - camp.x, spot.y - camp.y)
        return height > terrain.definition.seaLevel + 0.2 && abs(height - level) < 0.47 * far && canStand(atX: spot.x, z: spot.y, on: terrain)
            && obstacles.isClear(x: spot.x, z: spot.y, radius: Obstacles.body)
    }

    /// Which ways are left to somebody when the way they want to go is barred: ever further to
    /// either side of it, and as much of the step as goes that way.
    static func ways(round move: SIMD2<Double>) -> some Sequence<(move: SIMD2<Double>, turn: Double)> {
        turns.lazy.map { (turned(move, by: $0) * cos($0), $0) }
    }

    /// The same step, in a heading that much larger.
    static func turned(_ move: SIMD2<Double>, by turn: Double) -> SIMD2<Double> {
        let (sine, cosine) = (sin(turn), cos(turn))
        return SIMD2(move.x * cosine + move.y * sine, move.y * cosine - move.x * sine)
    }

    /// Close together, or somebody going along a wall is seen to wobble.
    private static let turns: [Double] = [0] + (1...25).flatMap { step in
        let turn = Double(step) * 3 * .pi / 180
        return [turn, -turn]
    }

    /// Uphill costs speed; downhill is free but never a bonus.
    ///
    /// Downhill deliberately does not speed you up: it would make the fastest
    /// route across the island a series of descents, and reward a kind of
    /// movement nobody is trying to encourage.
    public static func slopeFactor(from: Double, to: Double, over distance: Double) -> Double {
        guard distance > 0 else { return 1 }
        let gradient = (to - from) / distance
        guard gradient > 0 else { return 1 }
        return max(0.1, 1 - gradient * 0.9)
    }
}
