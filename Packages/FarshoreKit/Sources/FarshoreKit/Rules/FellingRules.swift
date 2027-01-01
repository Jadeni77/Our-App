import Foundation

/// A tree that can be cut down.
///
/// **It is called what its place in the island's file is.** That is the same on every phone and in
/// every build, so it can be written down which trees are gone.
public struct Tree: Equatable, Sendable {
    public let name: Int
    public let thing: IslandThing
}

/// A tree that was cut down: what is written down of it, and enough to have it lie there again.
public struct FelledTree: Equatable, Sendable {
    /// `Tree.name`.
    public let tree: Int
    /// Where the notch was that it broke behind (`Felling.mark`), and which way it fell, as a heading.
    public let mark: SIMD2<Double>, way: Double
    /// Where its logs are, from the stump on. `nil` is one that is not there any more.
    ///
    /// There are as many as there were in it. That depends on how high up they struck it, and of two who have cut down the same one it is the one with more that counts:
    /// somebody may have built something with the last of them.
    public let logs: [Log?]

    /// Where the middle of a log is, and which way its thinner end points.
    public struct Log: Equatable, Sendable {
        public let x: Double, z: Double, yaw: Double

        public init(x: Double, z: Double, yaw: Double) { (self.x, self.z, self.yaw) = (x, z, yaw) }
    }

    /// The biggest tree there is comes to so many.
    static let mostLogs = 3

    public init(tree: Int, mark: SIMD2<Double>, way: Double, logs: [Log?]) { (self.tree, self.mark, self.way, self.logs) = (tree, mark, way, logs) }
}

/// Cutting down trees: which ones, how long it takes, and which way they fall.
public enum FellingRules {
    /// The slim ones. Those at the coast that the wind has bent are nearly a metre thick, and a stone
    /// axe is not enough for them.
    static func trees(among things: [IslandThing], besides food: [ForagePoint]) -> [Tree] {
        let springs = food.filter { $0.kind == .spring }
        return things.enumerated().filter { $1.kind == .tall && !ForageField.isWhereWaterIs($1, springs) }.map { Tree(name: $0, thing: $1) }
    }

    /// The one they are at.
    static func tree(atX x: Double, z: Double, among trees: [Tree]) -> Tree? {
        ProximityRules.nearestInReach(from: (x: x, z: z), among: trees) { (x: $0.thing.x, z: $0.thing.z) }
    }

    /// From the slimmest to the thickest there is on the island.
    private static let sizes = 1.55...2.45, few = 6.0, many = 10.0

    /// How many strokes it takes.
    static func strokes(for scale: Double) -> Int {
        let share = (scale - sizes.lowerBound) / (sizes.upperBound - sizes.lowerBound)
        return Int((few + min(max(share, 0), 1) * (many - few)).rounded())
    }

    // MARK: - Which way it falls

    /// How far up it is a trunk, and how high the whole of it is, for every one of its size.
    static let trunk = 2.35
    private static let crown = 3.9
    /// How far to either side of where its trunk goes it comes down on something.
    private static let wide = 1.7
    /// How far to either side it may fall from straight away from them, and in which steps that is
    /// tried, in degrees.
    private static let widest = 75, step = 15
    /// How far to the right of the middle of the picture it falls if there is nothing in the way. They
    /// stand to the left of that themselves: the camera is behind their right shoulder.
    private static let beside = 0.2

    /// Which way a tree falls, as a heading: to where they look, or as near to that as is still away from
    /// them, and where it does the least harm.
    ///
    /// - Parameters:
    ///   - player: where they stand.
    ///   - heading: which way they look.
    ///   - spared: what it does not come down on. A fire, or what they left behind.
    ///   - food: what it rather does not come down on.
    static func way(of tree: IslandThing, from player: SIMD2<Double>, looking heading: Double, on terrain: Terrain, among obstacles: Obstacles,
                    sparing spared: [SIMD2<Double>] = [], rather food: [SIMD2<Double>] = []) -> Double {
        let foot = SIMD2(tree.x, tree.z), away = atan2(foot.x - player.x, foot.y - player.y)
        // As a heading, what is to the right is less.
        let turned = away - heading + beside, best = min(max(atan2(sin(turned), cos(turned)) * 180 / .pi, -Double(widest)), Double(widest))
        let near = (spared + food).map { (spot: $0, isTheirs: spared.contains($0)) }
        func harm(_ right: Int) -> Double {
            let way = away - Double(right) * .pi / 180, along = SIMD2(sin(way), cos(way)), long = trunk * tree.scale
            var harm = 0.1 * abs(Double(right) - best) / Double(step), before = terrain.height(atX: foot.x, z: foot.y)
            for far in stride(from: 1, through: crown * tree.scale, by: 0.5) {
                let at = foot + along * far, isTrunk = far < long + 0.3
                // Leaves slide off another tree. A trunk does not go through one.
                if !obstacles.isClear(x: at.x, z: at.y, radius: 0.35) { harm += isTrunk ? 3 : 0.3 }
                guard isTrunk else { continue }
                // It lies where somebody can get to it.
                let height = terrain.height(atX: at.x, z: at.y)
                if height < terrain.definition.seaLevel - 0.1 { harm += 4 }
                if !LocomotionRules.canStand(atX: at.x, z: at.y, on: terrain) || abs(height - before) > 0.5 { harm += 2 }
                before = height
            }
            for (spot, isTheirs) in near {
                guard let hit = hit(spot, by: tree, toward: way) else { continue }
                // Right behind the tree there is no way past it, and the farther off the better.
                harm += hit.isTrunk ? (isTheirs ? 100 : 4) * (2 - hit.off / wide) : isTheirs ? 20 : 0.5
            }
            return harm
        }
        let right = stride(from: -widest, through: widest, by: step).map { (right: $0, harm: harm($0)) }.min { $0.harm < $1.harm }!.right
        return away - Double(right) * .pi / 180
    }

    /// Whether some of a tree comes down there that falls that way: its trunk, or what is farther out than that.
    static func comesDown(_ tree: IslandThing, toward way: Double, on spot: SIMD2<Double>) -> Bool { hit(spot, by: tree, toward: way) != nil }

    /// What of it comes down there, if anything does, and how far that is from the middle of it.
    private static func hit(_ spot: SIMD2<Double>, by tree: IslandThing, toward way: Double) -> (isTrunk: Bool, off: Double)? {
        let x = spot.x - tree.x, z = spot.y - tree.z, far = x * sin(way) + z * cos(way), off = abs(x * cos(way) - z * sin(way))
        guard far > -0.5, off < wide, hypot(x, z) < crown * tree.scale + 2 else { return nil }
        return (far < trunk * tree.scale + 1.2, off)
    }
}
