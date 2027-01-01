import Foundation

/// Something you cannot walk through: a trunk, a rock, a ring of hot stones.
/// Round, because everything on the island that stops you more or less is.
public struct Obstacle: Equatable, Sendable {
    public let x: Double
    public let z: Double
    public let radius: Double
    /// Metres from the ground to the top of it. Trunks are endless: the camera
    /// never looks over one, and does not need to — leaves and bark thin out in
    /// front of it instead.
    public let top: Double
    /// Whether that is what lies round a fire, and not of wood. One can hear that when a spear gets there.
    public let isStone: Bool

    public init(x: Double, z: Double, radius: Double, top: Double = .infinity, isStone: Bool = false) {
        self.x = x
        self.z = z
        self.radius = radius
        self.top = top
        self.isStone = isStone
    }
}

/// Everything solid on the island, and where that leaves you.
public struct Obstacles: Sendable {
    public static let none = Obstacles([])
    /// How much room somebody takes up, from the middle.
    public static let body = 0.30

    /// Metres to a side. Each obstacle is listed in every square it reaches
    /// into, so finding out what is near a spot is one look-up.
    private static let square = 4.0
    private var standing: [SIMD2<Int>: [Obstacle]] = [:]
    /// What somebody has built and can take away again: the stones round a fire, the feet of a rack, and a trap. There are never more than three of each.
    public var built: [Obstacle] = []
    /// Whoever else is about. For somebody those are the animals that are near, and for an animal it is them.
    public var others: [Obstacle] = []

    public init(_ all: [Obstacle]) { all.forEach { add($0) } }

    /// Something has come to be there, such as what is left of a tree.
    public mutating func add(_ obstacle: Obstacle) {
        for square in Self.squares(obstacle) { standing[square, default: []].append(obstacle) }
    }

    /// Something that was there is not any more.
    public mutating func remove(_ obstacle: Obstacle) {
        for square in Self.squares(obstacle) {
            if let i = standing[square]?.firstIndex(of: obstacle) { standing[square]?.remove(at: i) }
        }
    }

    private static func squares(_ obstacle: Obstacle) -> [SIMD2<Int>] {
        guard obstacle.radius > 0 else { return [] }
        let reach = obstacle.radius + square / 2
        let low = cell(obstacle.x - reach, obstacle.z - reach), high = cell(obstacle.x + reach, obstacle.z + reach)
        return (low.x...high.x).flatMap { i in (low.y...high.y).map { SIMD2(i, $0) } }
    }

    /// Where a step from one spot to another really ends: beside whatever was
    /// in the way, having slid along it. Wedged between two things, you stay
    /// where you were.
    /// - Parameter above: for something that is so far off the ground, and goes over whatever is not that high.
    public func step(from start: SIMD2<Double>, to goal: SIMD2<Double>, body: Double = Obstacles.body, above: Double = 0) -> SIMD2<Double> {
        var at = goal
        for _ in 0..<4 {
            guard let hit = blocking(at, body, above) else { return at }
            let off = SIMD2(at.x - hit.x, at.y - hit.z)
            let away = (off.x * off.x + off.y * off.y).squareRoot()
            // Just past touching, or rounding would call it a hit again.
            let clear = hit.radius + body + 1e-6
            at = away > 1e-9 ? SIMD2(hit.x, hit.z) + off / away * clear : SIMD2(hit.x + clear, hit.z)
        }
        return blocking(at, body, above) == nil ? at : start
    }

    /// Whether there is room for something this wide.
    public func isClear(x: Double, z: Double, radius: Double) -> Bool {
        blocking(SIMD2(x, z), radius) == nil
    }

    /// What there is at that spot, so far off the ground.
    func things(atX x: Double, z: Double, above: Double) -> [Obstacle] {
        ((standing[Self.cell(x, z)] ?? []) + built).filter { $0.top > above && hypot(x - $0.x, z - $0.z) < $0.radius }
    }

    /// Whether that one is still there.
    func has(_ obstacle: Obstacle) -> Bool { standing[Self.cell(obstacle.x, obstacle.z)]?.contains(obstacle) == true }

    /// Every one of them that reaches as near as that to a spot, and what somebody has built. Not whoever else is about: they walk off again.
    func near(_ spot: SIMD2<Double>, within far: Double) -> [Obstacle] {
        let low = Self.cell(spot.x - far - Self.square, spot.y - far - Self.square), high = Self.cell(spot.x + far + Self.square, spot.y + far + Self.square)
        var all = built
        for i in low.x...high.x {
            // One that reaches into several squares is in each of them, and here it counts once.
            for j in low.y...high.y { all += (standing[SIMD2(i, j)] ?? []).filter { Self.cell($0.x, $0.z) == SIMD2(i, j) } }
        }
        return all.filter { hypot($0.x - spot.x, $0.z - spot.y) - $0.radius < far }
    }

    /// All that nobody looks over who has their eyes that high, as far as that from there.
    func higher(than eyes: Double, within far: Double, of spot: SIMD2<Double>) -> [Obstacle] {
        // One that reaches into several squares is in each of them, and here it counts once.
        standing.flatMap { square, all in all.filter { $0.top > eyes && Self.cell($0.x, $0.z) == square && hypot($0.x - spot.x, $0.z - spot.y) < far } }
    }

    /// Whether a camera `above` the ground here would be inside a stone.
    public func isInStone(x: Double, z: Double, above: Double, margin: Double) -> Bool {
        (standing[Self.cell(x, z)] ?? []).contains {
            $0.top.isFinite && above < $0.top + margin && hypot(x - $0.x, z - $0.z) < $0.radius + margin
        }
    }

    /// The one it is deepest inside, so that sorting out the worst of them
    /// comes first.
    private func blocking(_ at: SIMD2<Double>, _ body: Double, _ above: Double = 0) -> Obstacle? {
        let near = (standing[Self.cell(at.x, at.y)] ?? []) + built + others
        return near
            .map { ($0, $0.radius + body - hypot(at.x - $0.x, at.y - $0.z)) }
            .filter { $0.1 > 0 && $0.0.top > above }
            .max { $0.1 < $1.1 }?.0
    }

    private static func cell(_ x: Double, _ z: Double) -> SIMD2<Int> {
        SIMD2(Int((x / square).rounded(.down)), Int((z / square).rounded(.down)))
    }
}
