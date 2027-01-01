import Foundation
import simd

/// Something that somebody has planted.
///
/// **How far it has grown is written down nowhere.** It is how long it has been there by the clock on the wall, so it goes on while nobody plays, and two phones
/// that know since when that is see the same plant (F2).
public struct Crop: Equatable, Sendable {
    /// The square metre that it has for itself.
    public let cell: CellIndex
    /// What tells it from the one before it in the same place, and which of the two counts: it is the later one. It can be later than it was: see `WorldStore.plant`.
    public let plantedAt: Date
    /// When somebody has planted it, by the clock that they had.
    public let since: Date

    public init(_ cell: CellIndex, plantedAt: Date, since: Date? = nil) { (self.cell, self.plantedAt, self.since) = (cell, plantedAt, since ?? plantedAt) }

    var spot: SIMD2<Double> { CropRules.spot(in: cell) }

    /// How much of it there is by then, 0 to 1.
    public func grown(at now: Date) -> Double { min(max(now.timeIntervalSince(since) / CropRules.ripe, 0), 1) }
    func isRipe(at now: Date) -> Bool { grown(at: now) >= 1 }

    /// The same as something that there is something to be had from.
    func point(at now: Date) -> ForagePoint { ForagePoint(id: CropRules.name(of: cell), x: spot.x, z: spot.y, kind: .crop(isRipe: isRipe(at: now))) }
}

/// Where something can be planted, how long it takes, and what comes of it.
public enum CropRules {
    /// What goes into the ground, and how many come out of it. Whoever does not wait until it is ripe has the one again.
    public static let price = Stock.one(.root), yield = 3
    /// Seconds by the clock on the wall. Whoever plants on one evening sees leaves on the next, and has something to eat on the third.
    static let ripe: TimeInterval = 36 * 3600

    /// How far from the middle of its square metre one stands at the most, along x and along z.
    static let off = 0.12
    /// That far to every side of it the earth has to be open, and how much room it needs to whatever stands there.
    private static let bed = 0.2, room = 0.3
    /// Rise over run. On the side of a hole or of a heap the rain would wash it out.
    private static let steepest = 0.45
    /// How high above the sea the ground has to be.
    private static let dry = 0.3
    /// How far in front of them they look for a place, and how far off it can be from where they are.
    private static let ahead = 0.9
    static let within = 2.0

    /// What the one in that square metre is called, as a `ForagePoint`. Whatever the island was made with has a name that is not below nought.
    static func name(of cell: CellIndex) -> Int { -1 - cell.x - cell.z << 20 }

    /// Where in its square metre one stands. It is the same place on every phone.
    static func spot(in cell: CellIndex) -> SIMD2<Double> {
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(name(of: cell))) &* 0x9E37_79B9_7F4A_7C15)
        func roll() -> Double { (random.nextDouble() * 2 - 1) * off }
        return SIMD2(Double(cell.x) + 0.5 + roll(), Double(cell.z) + 0.5 + roll())
    }

    /// Where somebody who stands there would plant the next one: in the free place that is nearest to what they have in front of them. `nil` if there is none that they
    /// get to with a step.
    ///
    /// - Parameters:
    ///   - crops: where there is one already.
    ///   - others: what else keeps the ground it is on, besides all that is in somebody's way.
    static func place(from place: SIMD2<Double>, facing: Double, on terrain: Terrain, beside crops: Set<CellIndex>, among obstacles: Obstacles, besides others: [Obstacle] = []) -> CellIndex? {
        let ahead = place + SIMD2(sin(facing), cos(facing)) * ahead, home = terrain.cell(atX: place.x, z: place.y), far = Int(within.rounded(.up))
        var free: [(cell: CellIndex, away: Double)] = []
        for x in home.x - far...home.x + far {
            for z in home.z - far...home.z + far {
                let cell = CellIndex(x: x, z: z), spot = spot(in: cell)
                if simd_distance(spot, place) <= within, !crops.contains(cell) { free.append((cell, simd_distance(spot, ahead))) }
            }
        }
        return free.sorted { $0.away < $1.away }.first { isOpen($0.cell, on: terrain, among: obstacles, besides: others) }?.cell
    }

    private static func isOpen(_ cell: CellIndex, on terrain: Terrain, among obstacles: Obstacles, besides others: [Obstacle]) -> Bool {
        let spot = spot(in: cell), sides = [SIMD2(bed, 0), SIMD2(-bed, 0), SIMD2(0, bed), SIMD2(0, -bed)].map { spot + $0 }
        guard terrain.earth.isTorn(atX: spot.x, z: spot.y), sides.allSatisfy({ terrain.earth.isTorn(atX: $0.x, z: $0.y) }) else { return false }
        let high = sides.map { terrain.height(atX: $0.x, z: $0.y) }, slope = SIMD2(high[0] - high[1], high[2] - high[3]) / (2 * bed)
        return simd_length(slope) <= steepest && high.min()! > terrain.definition.seaLevel + dry
            && obstacles.isClear(x: spot.x, z: spot.y, radius: room) && others.allSatisfy { hypot($0.x - spot.x, $0.z - spot.y) >= $0.radius + room }
    }

    // MARK: - The earth over it

    /// How high they heap it up over the root, in metres, and how far out from there that goes.
    private static let mound = 0.10, wide = 0.45

    /// The ground once they have heaped it up over the one in that square metre, and once it is out again.
    ///
    /// - Parameters:
    ///   - share: how much of the heap was there before.
    ///   - next: how much of it is there then.
    static func heaped(_ earth: Earthwork, over cell: CellIndex, from share: Double = 0, to next: Double = 1) -> Earthwork {
        var earth = earth
        let spot = spot(in: cell), fine = Double(Earthwork.fine), low = ((spot - wide) * fine).rounded(.up), high = ((spot + wide) * fine).rounded(.down)
        for i in Int(low.x)...Int(high.x) {
            for j in Int(low.y)...Int(high.y) {
                // What nobody has dug is not theirs to heap up.
                guard let now = earth[i, j] else { continue }
                let near = max(1 - simd_distance(SIMD2(Double(i), Double(j)) / fine, spot) / wide, 0), all = mound * near * near * (3 - 2 * near) * 1000
                // In whole millimetres, as it is kept, or it would not go back to where it was.
                let much = (all * next).rounded() - (all * share).rounded()
                if much != 0 { earth[i, j] = now + much / 1000 }
            }
        }
        return earth
    }
}
