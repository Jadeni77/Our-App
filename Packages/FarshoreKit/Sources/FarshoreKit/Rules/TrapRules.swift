import Foundation
import simd

/// A cage of sticks, layer on layer, with its front propped up by one more of them. A hare that goes in knocks that over, and the cage comes down over it.
///
/// In its own space the middle of it is 0, and +z is out of its mouth, where whoever set it up was on their knee.
public struct Trap: Equatable, Sendable {
    public typealias Place = Shelter.Place
    public let id: UUID, place: Place
    /// When somebody set it last. If there is a hare in it, since when.
    public internal(set) var since: Date
    /// Whether it is down, and there is a hare in it.
    public internal(set) var isShut: Bool

    public init(id: UUID, place: Place, since: Date, isShut: Bool) { (self.id, self.place, self.since, self.isShut) = (id, place, since, isShut) }

    /// How far each of its four sides is from the middle.
    static let half = 0.42
    var middle: SIMD2<Double> { SIMD2(place.x, place.z) }
    /// How far before the middle of it somebody is on their knee who does anything with it. His boot and his other knee are 70 cm ahead of where he stands then.
    static let front = 1.15

    /// Whether that spot is under it.
    func covers(_ spot: SIMD2<Double>) -> Bool { let own = own(spot); return abs(own.x) < Self.half && abs(own.y) < Self.half }

    /// What of it is in the way. Nobody walks through it, and nobody trips over its corners.
    var obstacles: [Obstacle] {
        [SIMD2(1.0, 1.0), SIMD2(-1, 1), SIMD2(1, -1), SIMD2(-1, -1)].map { let at = spot($0.x * 0.2, $0.y * 0.2); return Obstacle(x: at.x, z: at.y, radius: 0.27, top: 0.4) }
    }
}

extension Trap: Built {
    func nearest(to spot: SIMD2<Double>) -> SIMD2<Double> {
        let own = own(spot)
        return self.spot(min(max(own.x, -Self.half), Self.half), min(max(own.y, -Self.half), Self.half))
    }
}

/// What a trap costs, where it can stand, how many of them there are, and when something goes into one.
///
/// **It catches the hares that there are, and does not make more of them.** So nobody is better off with a row of traps: there is one for each place where hares live.
public enum TrapRules {
    public static let most = 3
    /// Each of them makes four of the pieces that it is put together from.
    public static let price = Stock(wood: 6)

    /// What they get of it when they take it down.
    static func comesBack(beside carried: Stock) -> Stock { Supply.allCases.reduce(into: .none) { $0[$1] = max(min(price[$1], PackRules.most - carried[$1]), 0) } }

    // MARK: - When

    /// Seconds from when it was set until something goes in: about half a day on the island. They go by on the real clock, also while nobody plays.
    static let wait = 420.0...780.0

    /// From when on there is something in it, or is going to be as soon as its hares are about.
    ///
    /// **Worked out from nothing but which one it is and when it was set,** because both phones have to come to the same without asking each other. And so must the next version
    /// of the game: what is worked out here may not change.
    static func due(_ trap: Trap) -> Date {
        guard !trap.isShut else { return trap.since }
        var seed = UInt64(bitPattern: Int64(trap.since.timeIntervalSinceReferenceDate.rounded(.down)))
        withUnsafeBytes(of: trap.id.uuid) { for byte in $0 { seed = (seed ^ UInt64(byte)) &* 0x100_0000_01B3 } }
        var random = SeededRandom(seed: seed)
        // The first few numbers of two seeds that are alike are alike as well.
        for _ in 0..<8 { _ = random.next() }
        return trap.since.addingTimeInterval(wait.lowerBound + (wait.upperBound - wait.lowerBound) * random.nextDouble())
    }

    // MARK: - Where one can stand

    /// Metres from its middle within which a hare has to live for it to come there, and that two of them keep from each other: more than that on either side.
    static let range = 8.0
    /// How far all of it is from the middle of a hare's place at the most: where the grass is short, and a little inside of that.
    private static let onTheLawn = HareRules.wide - 0.1

    /// Where a hare goes on its way in there: past one of its sides, and then to the front of it.
    static func beside(_ trap: Trap, _ side: Double) -> SIMD2<Double> { trap.spot(1.3 * side, 0.35) }
    static func before(_ trap: Trap) -> SIMD2<Double> { trap.spot(0, Trap.half + 0.55) }

    /// Whether hares come to it: not where somebody lives.
    static func isWild(_ trap: Trap, on ground: DeerGround) -> Bool { ground.isWild(trap.middle, for: HareRules.shy) }

    /// How far ahead of them the middle of it is: on their knee they reach it from there. And how much farther than that, and how far to either side it is tried, the best first.
    private static let ahead = 1.3
    private static let tries: [(turn: Double, farther: Double)] = {
        let degree = Double.pi / 180
        var all: [(turn: Double, farther: Double, worse: Double)] = []
        for turn in stride(from: -60.0, through: 60, by: 15) {
            for farther in [0, 0.3, 0.6] { all.append((turn * degree, farther, abs(turn) / 15 + farther * 4)) }
        }
        all.sort { $0.worse < $1.worse }
        return all.map { (turn: $0.turn, farther: $0.farther) }
    }()
    /// How much room there is round it, and where that is looked at: all over it.
    private static let space = 0.2, spots: [SIMD2<Double>] = [-1, 0, 1].flatMap { x in [-1, 0, 1].map { SIMD2(x * Trap.half, $0 * Trap.half) } }
    /// How far the ground may be from flat under it, in metres, and how steep it may be.
    private static let uneven = 0.06, steepest = 0.45

    /// Where somebody sets one up: in front of them and open toward them, or as near to that as there is room for it. `nil` if there is none, if no hare lives there or one of
    /// them has a trap already, or if there are as many as there can be.
    ///
    /// - Parameters:
    ///   - ground: as a hare knows it: `DeerGround.forAHare`.
    ///   - homes: where they live.
    ///   - food: what it does not stand on, unless that only lies about.
    ///   - isOpen: whether nothing else is about to be there.
    static func place(from player: SIMD2<Double>, facing: Double, on ground: DeerGround, homes: [SIMD2<Double>], traps: [Trap], clearOf food: [ForagePoint] = [],
                      where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Trap.Place? {
        let near = homes.filter { simd_distance($0, player) < range }
        guard traps.count < most, !near.isEmpty else { return nil }
        let terrain = ground.terrain, grows = food.filter { !$0.makesWay && hypot($0.x - player.x, $0.z - player.y) < 5 }
        func height(_ spot: SIMD2<Double>) -> Double { terrain.height(atX: spot.x, z: spot.y) }
        func isFree(_ trap: Trap) -> Bool {
            let middle = trap.middle, edge = spots.map { trap.spot($0.x, $0.y) }
            guard near.contains(where: { home in edge.allSatisfy { simd_distance($0, home) < onTheLawn } }), isWild(trap, on: ground),
                  traps.allSatisfy({ simd_distance($0.middle, middle) > 2 * range }) else { return false }
            guard edge.allSatisfy({ ground.isDry($0) && ground.isGrass($0) && ground.isClear($0, space) && isOpen($0) }), ground.canStand(middle, steepest: steepest) else { return false }
            guard grows.allSatisfy({ trap.away(from: SIMD2($0.x, $0.z)) > $0.ground + space }) else { return false }
            // Past either side of it, because a hare takes the one that is nearer.
            guard [-1, 1].allSatisfy({ ground.isOpen(from: beside(trap, $0), to: before(trap)) }) else { return false }
            // Opposite sides of it are as high together as the two others, and as twice the middle. Or it would stand on one foot.
            func across(_ x: Double, _ z: Double) -> Double { (height(trap.spot(x, z)) + height(trap.spot(-x, -z))) / 2 }
            let level = height(middle), half = Trap.half
            guard [across(half, half), across(half, -half), across(half, 0), across(0, half)].allSatisfy({ abs($0 - level) < uneven }) else { return false }
            return Shelter.shut(from: player, to: trap.spot(0, ahead)) { ShelterRules.canBe($0, on: terrain, among: ground.obstacles) } == 0
        }
        for (turn, farther) in tries {
            let way = facing + turn, at = player + SIMD2(sin(way), cos(way)) * (ahead + farther), place = Trap.Place(x: at.x, z: at.y, yaw: way + .pi)
            if isFree(Trap(id: UUID(), place: place, since: .distantPast, isShut: false)) { return place }
        }
        return nil
    }
}
