import Foundation
import simd

/// Where they keep what neither of them carries: two pairs of crossed poles beside a fire, with a floor of twigs at the height of a table, and a pole across the top that
/// meat hangs from.
///
/// In its own space the middle of it is 0, +z is out of its front, where whoever has built it stood, and +x is on their right.
public struct Rack: Equatable, Sendable {
    public typealias Place = Shelter.Place
    public let id: UUID, place: Place
    /// What is in it. That can be more than there is room for, because two phones have come together, and it is never less than nothing.
    public internal(set) var holds: Stock
    /// And how much of that somebody else has put there since it was last looked at on this phone.
    public internal(set) var new = Stock.none

    public init(id: UUID, place: Place, holds: Stock) { (self.id, self.place, self.holds) = (id, place, holds) }

    /// How far its feet are from the middle, to the sides and to the front.
    static let half = 0.74, deep = 0.46
    /// How far from the middle of it somebody stands who reaches into it, in front of it or behind it.
    static let front = 0.80
    /// How far its poles go into the ground, where that is as high as the middle of it.
    static let sunk = 0.24
}

/// Something that somebody has built, and that takes up some ground.
protocol Built {
    var place: Shelter.Place { get }
    /// The spot of it that is nearest to there.
    func nearest(to spot: SIMD2<Double>) -> SIMD2<Double>
}

extension Built {
    /// Out of its own space into the world, and back.
    func spot(_ x: Double, _ z: Double) -> SIMD2<Double> {
        let (sine, cosine) = (sin(place.yaw), cos(place.yaw))
        return SIMD2(place.x + x * cosine + z * sine, place.z - x * sine + z * cosine)
    }
    func own(_ spot: SIMD2<Double>) -> SIMD2<Double> {
        let (sine, cosine) = (sin(place.yaw), cos(place.yaw)), way = spot - SIMD2(place.x, place.z)
        return SIMD2(way.x * cosine - way.y * sine, way.x * sine + way.y * cosine)
    }

    func away(from spot: SIMD2<Double>) -> Double { simd_distance(nearest(to: spot), spot) }

    /// Whether a plant would be standing in it. Whatever can be walked through makes way, as for a fire.
    func covers(_ plant: IslandThing) -> Bool { away(from: SIMD2(plant.x, plant.z)) < plant.spread }
    /// And whether that would be lying in it. A branch is about a metre long.
    func covers(_ point: ForagePoint) -> Bool { point.makesWay && away(from: SIMD2(point.x, point.z)) < (point.supply == .wood ? 0.5 : 0.15) }
}

extension Shelter: Built {}

extension Rack: Built {
    func nearest(to spot: SIMD2<Double>) -> SIMD2<Double> {
        let own = own(spot)
        return self.spot(min(max(own.x, -Self.half), Self.half), min(max(own.y, -Self.deep), Self.deep))
    }

    /// Where somebody stands who wants something of it, and which way they look: in the middle of the side that they are on.
    func stand(for spot: SIMD2<Double>) -> (at: SIMD2<Double>, facing: Double) {
        let isInFront = own(spot).y >= 0
        return (self.spot(0, isInFront ? Self.front : -Self.front), isInFront ? place.yaw + .pi : place.yaw)
    }
}

/// How much there is room for in a rack, where one can stand, and how many of them there are.
public enum RackRules {
    /// **Three,** as with fires, because there is one at each of them.
    public static let most = 3
    /// All the sticks that one of them can carry, and a stone for each of its feet.
    public static let price = Stock(wood: 8, stone: 4)
    /// So many of each can be seen in it.
    public static let room = Stock(wood: 24, stone: 24, meat: 16, fish: 16, root: 16)

    /// What of all that they carry goes in beside what is there.
    static func goesIn(_ carried: Stock, beside held: Stock) -> Stock { Supply.allCases.reduce(into: .none) { $0[$1] = max(min(carried[$1], room[$1] - held[$1]), 0) } }
    /// As many of those as they can carry.
    static func comesOut(_ supply: Supply, of held: Stock, beside carried: Stock) -> Int { max(min(held[supply], PackRules.most - carried[supply]), 0) }

    /// What they get of it when they take it down. Nothing of it has burnt, as the wood of a fire has.
    static func comesBack(beside carried: Stock) -> Stock { Supply.allCases.reduce(into: .none) { $0[$1] = comesOut($1, of: price, beside: carried) } }

    /// What can be had from it, for each kind that there is some of.
    static func offers(at rack: Rack) -> [Supply: Offer] {
        Dictionary(uniqueKeysWithValues: Supply.allCases.filter { rack.holds[$0] > 0 }.map { ($0, Offer(tap: .takeOut(rack.id, $0), hold: .takeLots(rack.id, $0))) })
    }

    // MARK: - Where one can stand

    /// How far it is at least from the edge of one to the middle of a fire, and to a shelter: somebody has to walk between them.
    static let toAFire = FireKit.radius + 0.9, toAShelter = 0.9

    static func hasRoom(fireAt spot: SIMD2<Double>, beside racks: [Rack]) -> Bool { racks.allSatisfy { $0.away(from: spot) >= toAFire } }
    static func hasRoom(shelterAt shelter: Shelter, beside racks: [Rack]) -> Bool { racks.allSatisfy { rack in edge.allSatisfy { shelter.away(from: rack.spot($0.x, $0.y)) >= toAShelter } } }

    /// How high the middle of it is over the sea: as high as the ground under its feet is on the average.
    static func level(of place: Rack.Place, on terrain: Terrain) -> Double {
        let rack = Rack(id: UUID(), place: place, holds: .none)
        return corners.map { let at = rack.spot($0.x, $0.y); return terrain.height(atX: at.x, z: at.y) }.reduce(0, +) / Double(corners.count)
    }

    private static let corners = [SIMD2(Rack.half, Rack.deep), SIMD2(-Rack.half, Rack.deep), SIMD2(Rack.half, -Rack.deep), SIMD2(-Rack.half, -Rack.deep)]
    private static let edge = corners + [SIMD2(0, Rack.deep), SIMD2(0, -Rack.deep), SIMD2(Rack.half, 0), SIMD2(-Rack.half, 0)]

    /// How far ahead of them the middle of it is. And how much farther than that, how far to either side, and how far from looking right at them it is tried, the best first.
    private static let ahead = 1.4
    private static let tries: [(turn: Double, farther: Double, slant: Double)] = {
        let degree = Double.pi / 180
        var all: [(turn: Double, farther: Double, slant: Double, worse: Double)] = []
        for turn in stride(from: -30.0, through: 30, by: 15) {
            for farther in [0, 0.3, 0.6] {
                for slant in stride(from: -45.0, through: 45, by: 15) { all.append((turn * degree, farther, slant * degree, abs(turn) / 15 + farther * 2 + abs(slant) / 20)) }
            }
        }
        all.sort { $0.worse < $1.worse }
        return all.map { (turn: $0.turn, farther: $0.farther, slant: $0.slant) }
    }()
    /// How much room there is round it, and where that is looked at: all over it, and where they stand in front of it and behind it.
    private static let space = 0.3, spots: [SIMD2<Double>] = [-1, -0.5, 0, 0.5, 1].flatMap { x in [-1, 0, 1].map { z in SIMD2(x * Rack.half, z * Rack.deep) } } + [SIMD2(0, Rack.front), SIMD2(0, -Rack.front)]

    /// Where somebody builds one: in front of them, and facing them, or as near to that as there is room for it. `nil` if there is none, if no fire warms them there that has
    /// none yet, or if there are as many as there can be.
    ///
    /// - Parameters:
    ///   - food: what it does not stand on, unless that only lies about.
    ///   - isOpen: whether nothing else is about to be there.
    static func place(from player: SIMD2<Double>, facing: Double, on terrain: Terrain, among obstacles: Obstacles, fires: [FirePosition], shelters: [Shelter], racks: [Rack],
                      clearOf food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Rack.Place? {
        func warms(_ fire: FirePosition, _ place: Rack.Place) -> Bool { ProximityRules.isNearAnyFire(playerX: place.x, playerZ: place.z, fires: [fire]) }
        let bare = fires.filter { fire in !racks.contains { warms(fire, $0.place) } }
        guard racks.count < most, !bare.isEmpty else { return nil }
        let sea = terrain.definition.seaLevel, near = food.filter { !$0.makesWay && hypot($0.x - player.x, $0.z - player.y) < 5 }
        func height(_ spot: SIMD2<Double>) -> Double { terrain.height(atX: spot.x, z: spot.y) }
        func isFree(_ rack: Rack) -> Bool {
            guard bare.contains(where: { warms($0, rack.place) }), fires.allSatisfy({ hasRoom(fireAt: SIMD2($0.x, $0.z), beside: [rack]) }), shelters.allSatisfy({ hasRoom(shelterAt: $0, beside: [rack]) }) else { return false }
            guard spots.allSatisfy({ spot in
                let at = rack.spot(spot.x, spot.y)
                return obstacles.isClear(x: at.x, z: at.y, radius: space) && height(at) > sea + 0.1 && isOpen(at)
            }) else { return false }
            guard near.allSatisfy({ rack.away(from: SIMD2($0.x, $0.z)) > $0.ground + space }) else { return false }
            let level = level(of: rack.place, on: terrain)
            guard corners.allSatisfy({ abs(height(rack.spot($0.x, $0.y)) - level) < sunk }), [Rack.front, -Rack.front].allSatisfy({ z in
                let stand = rack.spot(0, z)
                return LocomotionRules.canStand(atX: stand.x, z: stand.y, on: terrain) && abs(height(stand) - level) < 0.28
            }) else { return false }
            // They have to get to it, and what lies at their feet may be in the way.
            return Shelter.shut(from: player, to: rack.stand(for: player).at) { ShelterRules.canBe($0, on: terrain, among: obstacles) } == 0
        }
        for (turn, farther, slant) in tries {
            let way = facing + turn, at = player + SIMD2(sin(way), cos(way)) * (ahead + farther), place = Rack.Place(x: at.x, z: at.y, yaw: way + .pi + slant)
            if isFree(Rack(id: UUID(), place: place, holds: .none)) { return place }
        }
        return nil
    }
    /// How much higher or lower than the middle of it the ground may be under one of its feet.
    private static let sunk = Rack.sunk - 0.02
}
