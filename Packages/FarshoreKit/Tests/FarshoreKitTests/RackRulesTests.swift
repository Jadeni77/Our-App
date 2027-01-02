import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What they keep at the camp: what goes into it and comes out of it again, and where it can stand.
struct RackRulesTests {
    private func rack(x: Double = 0, z: Double = 0, yaw: Double = 0, holds: Stock = .none) -> Rack { Rack(id: UUID(), place: Rack.Place(x: x, z: z, yaw: yaw), holds: holds) }

    // MARK: - In and out

    /// **All that they carry, as far as there is room for it.** What there is none for stays on their back.
    @Test func everythingGoesInThatThereIsRoomFor() {
        let all = Stock(wood: 8, stone: 3, meat: 2, root: 1)
        #expect(RackRules.goesIn(all, beside: .none) == all)
        #expect(RackRules.goesIn(all, beside: Stock(wood: 20, stone: 24, meat: 15)) == Stock(wood: 4, meat: 1, root: 1))
        #expect(RackRules.goesIn(Stock(fish: 5), beside: Stock(wood: 24, fish: 13)) == Stock(fish: 3) && RackRules.room[.fish] == 16)
        #expect(RackRules.goesIn(.none, beside: .none) == .none)
        // Two phones can have put in more than there is room for.
        #expect(RackRules.goesIn(all, beside: Stock(wood: 31, root: 15)) == Stock(stone: 3, meat: 2, root: 1))
    }

    /// As many as they can carry, and no more than there are.
    @Test func asMuchComesOutAsTheyCanCarry() {
        let held = Stock(wood: 20, stone: 2, meat: 16)
        #expect(RackRules.comesOut(.wood, of: held, beside: .none) == PackRules.most)
        #expect(RackRules.comesOut(.wood, of: held, beside: Stock(wood: 5, stone: 8)) == PackRules.most - 5)
        #expect(RackRules.comesOut(.stone, of: held, beside: .none) == 2)
        #expect(RackRules.comesOut(.meat, of: held, beside: Stock(meat: 8)) == 0 && RackRules.comesOut(.root, of: held, beside: .none) == 0)
        // And somebody can have more on their back than there is room for.
        #expect(RackRules.comesOut(.wood, of: held, beside: Stock(wood: 11)) == 0)
    }

    /// What it was made of is none the worse for it: nothing of it has burnt, as the wood of a fire has. They get back as much as they can carry.
    @Test func whatItWasMadeOfComesBack() {
        #expect(RackRules.comesBack(beside: .none) == RackRules.price)
        #expect(RackRules.comesBack(beside: Stock(wood: 5, stone: 7, meat: 8)) == Stock(wood: 3, stone: 1))
        #expect(RackRules.comesBack(beside: Stock(wood: 11, stone: 8)) == .none)
    }

    /// There is room for what two people bring, and nobody can build one without having been round the island for it.
    @Test func thereIsRoomForMoreThanOneOfThemCanCarry() {
        for supply in Supply.allCases { #expect(RackRules.room[supply] >= 2 * PackRules.most, "\(supply)") }
        #expect(Stock(wood: PackRules.most, stone: PackRules.most).covers(RackRules.price) && RackRules.price.wood == PackRules.most && RackRules.price.stone > 0)
    }

    /// Each of the four has a button of its own. One of them with a tap, and as many as they can carry when they hold it. There is no button for what there is none of.
    @Test func whatIsInItCanBeTakenOutAgain() {
        let rack = rack(holds: Stock(wood: 3, meat: 1)), offers = RackRules.offers(at: rack)
        #expect(offers[.wood] == Offer(tap: .takeOut(rack.id, .wood), hold: .takeLots(rack.id, .wood)))
        #expect(offers[.meat] == Offer(tap: .takeOut(rack.id, .meat), hold: .takeLots(rack.id, .meat)))
        #expect(Set(offers.keys) == [.wood, .meat])
        #expect(!ContextualAction.takeOut(rack.id, .wood).isHeld && ContextualAction.takeLots(rack.id, .wood).isHeld)
    }

    // MARK: - Where it is

    /// In its own space they stand in front of it, and its right is theirs.
    @Test func howFarOffItIsIsMeasuredToItsEdge() {
        let rack = rack(x: 5, z: 5)
        #expect(simd_distance(rack.nearest(to: SIMD2(5, 9)), SIMD2(5, 5 + Rack.deep)) < 1e-9)
        #expect(simd_distance(rack.nearest(to: SIMD2(5, 0)), SIMD2(5, 5 - Rack.deep)) < 1e-9)
        #expect(simd_distance(rack.nearest(to: SIMD2(-3, 5)), SIMD2(5 - Rack.half, 5)) < 1e-9)
        #expect(simd_distance(rack.nearest(to: SIMD2(5.2, 4.9)), SIMD2(5.2, 4.9)) < 1e-9)
        let turned = self.rack(x: 10, z: 20, yaw: .pi / 2)
        #expect(simd_distance(turned.nearest(to: SIMD2(20, 20)), SIMD2(10 + Rack.deep, 20)) < 1e-9 && simd_distance(turned.nearest(to: SIMD2(10, 30)), SIMD2(10, 20 + Rack.half)) < 1e-9)
    }

    /// **From the front and from behind.** They stand in the middle of the side that they are on, near enough to reach into it, and look right at it.
    @Test func theyStandAtTheSideThatTheyAreOn() {
        let rack = rack(x: 10, z: 20, yaw: .pi / 2)
        for x in [-1.5, 0, 0.9] {
            for side in [1.0, -1] {
                let stand = rack.stand(for: rack.spot(x, side * 1.6)), own = rack.own(stand.at), look = SIMD2(sin(stand.facing), cos(stand.facing))
                #expect(abs(own.x) < 1e-9 && own.y * side > Rack.deep + 0.25 && own.y * side < Rack.deep + 0.45, "they stand at \(own)")
                #expect(simd_dot(look, simd_normalize(SIMD2(10, 20) - stand.at)) > 0.9999)
            }
        }
    }

    /// Whatever can be walked through makes way for it, and so does what only lies about. A spring does not.
    @Test func whatGrowsThereMakesWay() {
        let rack = rack(x: 5, z: 5, yaw: 0.8)
        func fern(_ x: Double, _ z: Double) -> IslandThing { let at = rack.spot(x, z); return IslandThing(kind: .fern, x: at.x, z: at.y, turn: 0, scale: 1, variant: 0) }
        #expect(rack.covers(fern(0, 0)) && rack.covers(fern(Rack.half + 0.2, 0)) && !rack.covers(fern(Rack.half + 0.9, 0)) && !rack.covers(fern(0, -Rack.deep - 0.9)))
        func point(_ kind: ForagePoint.Kind) -> ForagePoint { let at = rack.spot(0.2, 0.1); return ForagePoint(id: 1, x: at.x, z: at.y, kind: kind) }
        #expect(rack.covers(point(.loose(.wood))) && rack.covers(point(.loose(.stone))) && !rack.covers(point(.spring)) && !rack.covers(point(.berries)))
    }

    // MARK: - Where one can stand

    private static let here = SIMD2(30.0, 30.0)
    /// So far behind somebody there who looks that way.
    private static func behind(_ far: Double, facing: Double) -> SIMD2<Double> { here - SIMD2(sin(facing), cos(facing)) * far }

    /// They stand with a fire behind them, unless it is said where the fires are.
    private func place(facing: Double = 0.7, on terrain: Terrain = Ground.flat(), among obstacles: [Obstacle] = [], fires: [SIMD2<Double>]? = nil, shelters: [Shelter] = [], racks: [Rack] = [],
                       food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Rack? {
        let fires = (fires ?? [Self.behind(2.6, facing: facing)]).map { FirePosition(id: UUID(), x: $0.x, z: $0.y) }
        return RackRules.place(from: Self.here, facing: facing, on: terrain, among: Obstacles(obstacles), fires: fires, shelters: shelters, racks: racks, clearOf: food, where: isOpen)
            .map { Rack(id: UUID(), place: $0, holds: .none) }
    }
    private func away(_ rack: Rack, _ spot: SIMD2<Double>) -> Double { simd_distance(rack.nearest(to: spot), spot) }

    @Test func itStandsAheadOfThemAndFacesThem() throws {
        for facing in stride(from: 0.0, to: 6.2, by: 0.7) {
            let rack = try #require(place(facing: facing)), own = rack.own(Self.here)
            #expect(abs(own.x) < 1e-9 && own.y > 1 && own.y < 2, "they are at \(own)")
            let ahead = SIMD2(rack.place.x, rack.place.z) - Self.here
            #expect(simd_distance(simd_normalize(ahead), SIMD2(sin(facing), cos(facing))) < 1e-9)
        }
    }

    /// **It belongs to a fire.** Away from one the button is for building one.
    @Test func itStandsWhereAFireWarmsThem() throws {
        #expect(place(fires: []) == nil)
        for far in stride(from: 2.0, to: 8, by: 0.25) {
            let fire = Self.behind(far, facing: 0.7)
            guard let rack = place(fires: [fire]) else { #expect(far > 4, "none at \(far) m"); continue }
            #expect(hypot(rack.place.x - fire.x, rack.place.z - fire.y) < ProximityRules.fireWarmthRadius, "\(far) m")
        }
        #expect(place(fires: [Self.behind(4, facing: 0.7)]) != nil && place(fires: [Self.behind(5.5, facing: 0.7)]) == nil)
    }

    /// One at each of them. Whoever comes to a camp does not have to look which of two it is in.
    @Test func thereIsOneAtEachFire() throws {
        let fire = Self.behind(2.6, facing: 0.7), other = Self.behind(2.6, facing: 0.7) + SIMD2(6.5, 0)
        let there = rack(x: fire.x - 2.5, z: fire.y)
        #expect(place(racks: [there]) == nil, "there is one on the other side of it")
        #expect(place(racks: [rack(x: fire.x - 20, z: fire.y)]) != nil)
        // Where two of them keep each other company there can be one for each.
        #expect(place(fires: [fire, other]) != nil && place(fires: [fire, other], racks: [there]) != nil)
    }

    @Test func thereAreNoMoreThanThree() {
        let far = (0..<RackRules.most).map { rack(x: 300 + 40 * Double($0), z: 5) }
        #expect(place(racks: Array(far.dropLast())) != nil && place(racks: far) == nil)
    }

    /// Not in it, and somebody can walk between them: whoever stands at it does not stand in the fire.
    @Test func itKeepsOffTheFire() {
        var found = 0
        for x in stride(from: -4.0, through: 4, by: 0.5) {
            for z in stride(from: -4.0, through: 4, by: 0.5) {
                let fire = Self.here + SIMD2(x, z)
                guard let rack = place(fires: [fire]) else { continue }
                found += 1
                #expect(away(rack, fire) >= FireKit.radius + 2 * Obstacles.body + 0.2, "\(away(rack, fire)) m from the middle of the fire")
                #expect(!RackRules.hasRoom(fireAt: rack.spot(0, 1.2), beside: [rack]) && RackRules.hasRoom(fireAt: fire, beside: [rack]))
            }
        }
        #expect(found > 100, "\(found) of 289")
    }

    /// Whatever is in the way, from a trunk to a shelter: it goes a little to the side, or turns a little, or it is not to be had.
    @Test func itKeepsOffWhateverIsThere() throws {
        var random = SeededRandom(seed: 3), found = 0
        for _ in 0..<300 {
            let trunks = (0..<7).map { _ in Obstacle(x: 27 + 6 * random.nextDouble(), z: 27 + 6 * random.nextDouble(), radius: 0.15 + 0.3 * random.nextDouble()) }
            guard let rack = place(among: trunks) else { continue }
            found += 1
            for trunk in trunks {
                let at = SIMD2(trunk.x, trunk.z), side = rack.own(at).y > 0 ? 1.0 : -1
                #expect(away(rack, at) - trunk.radius > 0.2, "\(away(rack, at) - trunk.radius) m from a trunk")
                #expect(simd_distance(rack.stand(for: rack.spot(0, side * 2)).at, at) > trunk.radius + Obstacles.body - 0.03, "a trunk where they stand")
            }
        }
        #expect(found > 60 && found < 290, "\(found) of 300")
        // And somebody can walk between it and a shelter.
        let here = try #require(place()), edge = [(0.74, 0.46), (0, 0.46), (-0.74, 0.46), (-0.74, 0), (-0.74, -0.46), (0, -0.46), (0.74, -0.46), (0.74, 0)]
        func shelter(_ x: Double, _ z: Double) -> Shelter { let at = here.spot(x, z); return Shelter(id: UUID(), place: .init(x: at.x, z: at.y, yaw: 0.3), logs: []) }
        var moved = 0, least = Double.infinity
        for x in stride(from: -4.0, through: 4, by: 0.5) {
            for z in stride(from: -4.0, through: 0, by: 0.5) {
                let shelter = shelter(x, z)
                guard let beside = place(shelters: [shelter]) else { continue }
                if beside.place != here.place { moved += 1 }
                least = min(least, edge.map { shelter.away(from: beside.spot($0.0, $0.1)) }.min()!)
            }
        }
        #expect(moved > 10 && least > 0.85, "\(moved) of 153 stand somewhere else, \(least) m from it")
        #expect(RackRules.hasRoom(shelterAt: shelter(0, 0), beside: [here]) == false && RackRules.hasRoom(shelterAt: shelter(0, 0), beside: []))
    }

    /// Sticks and stones it may stand on, for as long as it is there. Not on a bush, not in a spring, and not on what somebody has planted.
    @Test func itDoesNotStandOnWhatGrows() throws {
        let here = try #require(place()), under = here.spot(0.3, 0.1)
        #expect(place(food: [ForagePoint(id: 1, x: under.x, z: under.y, kind: .loose(.wood))])?.place == here.place)
        for kind in [ForagePoint.Kind.berries, .spring, .vine, .crop(isRipe: false)] {
            var moved = 0
            for x in stride(from: -1.5, through: 1.5, by: 0.25) {
                let grows = here.spot(x, 0.1), point = ForagePoint(id: 1, x: grows.x, z: grows.y, kind: kind)
                guard let other = place(food: [point]) else { continue }
                #expect(away(other, grows) > point.edge, "\(kind)")
                if other.place != here.place { moved += 1 }
            }
            #expect(moved > 2, "\(kind): \(moved) of 13 stand somewhere else")
        }
        let falls = here.spot(0.5, 0.2), other = try #require(place { simd_distance($0, falls) > 0.5 })
        #expect(other.place != here.place && away(other, falls) > 0.2, "where a tree is about to come down")
    }

    /// **All four of its feet are on the ground,** and whoever stands at it is about as high as it is.
    @Test func itStandsNeitherInTheSeaNorOnAHillside() throws {
        #expect(place(on: Ground.drawn(seaLevel: 51) { _, _ in 50 }) == nil && place(on: Ground.drawn(seaLevel: 49.8) { _, _ in 50 }) != nil)
        #expect(place(on: Ground.drawn { x, z in 20 + 0.5 * x }) == nil)
        var found = 0
        for steep in [0.15, 0.25, 0.3] {
            for facing in stride(from: 0.0, to: 6.2, by: 0.2) {
                let hill = Ground.drawn { x, _ in 20 + steep * x }
                guard let rack = place(facing: facing, on: hill) else { continue }
                found += 1
                func height(_ x: Double, _ z: Double) -> Double { let at = rack.spot(x, z); return hill.height(atX: at.x, z: at.y) }
                let level = RackRules.level(of: rack.place, on: hill)
                for x in [-1.0, 1] { for z in [-1.0, 1] { #expect(abs(height(x * Rack.half, z * Rack.deep) - level) < Rack.sunk, "a foot is \(height(x * Rack.half, z * Rack.deep) - level) m off on \(steep)") } }
                for side in [-1.0, 1] { #expect(abs(height(0, side * Rack.front) - level) < 0.3) }
            }
        }
        #expect(found > 60, "\(found) of 93")
        #expect(place(on: Ground.drawn { x, _ in 20 + 0.15 * x }) != nil)
    }

    /// They get to where they stand at it.
    @Test func nothingLiesBetweenThemAndIt() {
        let way = SIMD2(sin(0.7), cos(0.7)), side = SIMD2(way.y, -way.x)
        let log = stride(from: -1.3, through: 1.3, by: 0.25).map { let at = Self.here + way * 0.5 + side * $0; return Obstacle(x: at.x, z: at.y, radius: 0.13, top: 0.3) }
        #expect(place(among: log) == nil)
    }
}
