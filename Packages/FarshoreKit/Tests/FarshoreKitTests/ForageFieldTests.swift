import Foundation
import Testing
@testable import FarshoreKit

/// Where food and water are, derived rather than stored — the same trick the
/// terrain uses (F2). Every device computes the same island, so it computes
/// the same berry bushes, and nothing has to travel.
struct ForageFieldTests {
    private func island() throws -> Terrain {
        Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module),
                definition: .farshore02)
    }

    /// **The property everything else rests on.** If this ever stops being
    /// true, two phones sharing an island would disagree about where the food
    /// is — and nothing in the sync layer would ever tell them.
    @Test func thePointsAreTheSameEveryTime() throws {
        let terrain = try island()
        let first = ForageField.points(in: terrain, berries: 40, springs: 6)
        let second = ForageField.points(in: terrain, berries: 40, springs: 6)
        #expect(first == second)
    }

    @Test func itProducesTheRequestedCounts() throws {
        let points = ForageField.points(in: try island(), berries: 40, springs: 6)
        #expect(points.filter { $0.kind == .berries }.count == 40)
        #expect(points.filter { $0.kind == .spring }.count == 6)
    }

    @Test func idsAreUnique() throws {
        let points = ForageField.points(in: try island(), berries: 40, springs: 6)
        #expect(Set(points.map(\.id)).count == points.count)
    }

    /// Nothing edible grows in the sea. This is the test that catches a
    /// placement loop that forgot to reject water, which otherwise shows up as
    /// a berry bush the player can see and can never reach.
    @Test func nothingIsPlacedBelowSeaLevel() throws {
        let terrain = try island()
        for point in ForageField.points(in: terrain, berries: 40, springs: 6) {
            #expect(terrain.height(atX: point.x, z: point.z) > terrain.definition.seaLevel)
        }
    }

    @Test func everythingIsInsideTheIsland() throws {
        let terrain = try island()
        // `terrain.extent`, not a bound recomputed here. The version of
        // this test that wrote `width` (rather than `width - 1`) was a full
        // cell looser than the placer it was checking, so it pinned nothing
        // about which convention was in force.
        let extent = terrain.extent
        for point in ForageField.points(in: terrain, berries: 40, springs: 6) {
            #expect(point.x >= 0 && point.x <= extent)
            #expect(point.z >= 0 && point.z <= extent)
        }
    }

    /// **The same bound, on ground with no sea to hide behind.**
    ///
    /// `everythingIsInsideTheIsland` runs on the real heightmap, where the
    /// outer ring is water — so `height > seaLevel` rejects every candidate
    /// near the edge long before the extent bound is consulted, and I could
    /// not construct a change to the placer's extent that made that test
    /// fail. It is subsumed by `nothingIsPlacedBelowSeaLevel`, which is a
    /// polite way of saying it was not testing what its name claims.
    ///
    /// Flat ground entirely above water removes the guard that was doing
    /// the work, and leaves the extent as the only thing keeping points on
    /// the map.
    @Test func placementRespectsTheExtentWithNoSeaToStopIt() {
        let n = 65
        let terrain = Terrain(field: HeightField(width: n, depth: n,
                                                 samples: [UInt8](repeating: 128, count: n * n)),
                              definition: IslandDefinition(assetName: "flat", cellSize: 1,
                                                           heightScale: 100, seaLevel: 0))
        let points = ForageField.points(in: terrain)
        #expect(points.count == ForageField.berriesPerIsland + ForageField.springsPerIsland)
        for point in points {
            #expect(point.x >= 0 && point.x <= terrain.extent)
            #expect(point.z >= 0 && point.z <= terrain.extent)
        }
    }

    private func wooded() throws -> (terrain: Terrain, obstacles: Obstacles, points: [ForagePoint]) {
        let terrain = try island()
        let obstacles = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle))
        return (terrain, obstacles, ForageField.points(in: terrain, clearOf: obstacles))
    }

    /// And whatever lies about on it to be picked up.
    private func littered() throws -> (terrain: Terrain, food: [ForagePoint], loose: [Loose]) {
        let (terrain, _, food) = try wooded()
        return (terrain, food, ForageField.loose(among: IslandThings.load(.farshore02, from: .module), besides: food))
    }

    /// **Something to eat and something to drink within a minute of where you
    /// wake.** Before you know the island, "the nearest spring is behind the
    /// mountain" is not a challenge, it is a dead end with no explanation.
    @Test func theFirstMealAndTheFirstDrinkAreCloseToTheLanding() throws {
        let (terrain, _, points) = try wooded()
        let landing = terrain.landing
        func away(_ point: ForagePoint) -> Double { hypot(point.x - landing.x, point.z - landing.z) }
        #expect(points.filter { $0.kind == .berries && away($0) < 47 }.count >= 7)
        #expect(points.contains { $0.kind == .spring && away($0) < 61 })
        // …but not on top of it: finding them is the first thing you do.
        #expect(points.allSatisfy { away($0) > ForageField.clearing })
    }

    /// Nothing to eat grows out of the middle of a tree.
    @Test func everyPointHasRoomToItself() throws {
        let (_, obstacles, points) = try wooded()
        #expect(points.count == ForageField.berriesPerIsland + ForageField.springsPerIsland)
        #expect(points.allSatisfy { obstacles.isClear(x: $0.x, z: $0.z, radius: 0.85) })
        for (i, a) in points.enumerated() {
            for b in points[(i + 1)...] { #expect(hypot(a.x - b.x, a.z - b.z) > ProximityRules.reachDistance) }
        }
    }

    /// Nor do two things to pick up lie so near each other, or to food, that one step is in
    /// reach of both and the button has to choose. And none of them is inside a tree.
    @Test func whatLiesAboutHasRoomToItself() throws {
        let (_, food, loose) = try littered(), all = food + loose.map(\.point)
        #expect(loose.count > 150)
        let crowded = all.enumerated().flatMap { i, a in all[(i + 1)...].filter { hypot(a.x - $0.x, a.z - $0.z) <= ProximityRules.reachDistance }.map { (a, $0) } }
        #expect(crowded.isEmpty, "\(crowded)")
        let trunks = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle))
        #expect(loose.allSatisfy { trunks.isClear(x: $0.point.x, z: $0.point.z, radius: 0.1) })
        #expect(Set(all.map(\.id)).count == all.count)
    }

    /// **A fire, and wood to keep one in till morning**, all of it close enough to the landing
    /// to be found on the first day.
    @Test func thereIsEnoughForTheFirstNightCloseToTheLanding() throws {
        let (terrain, _, loose) = try littered(), landing = terrain.landing
        let close = loose.filter { hypot($0.point.x - landing.x, $0.point.z - landing.z) < 60 }
        let night = SessionClock.dayLength * (1 - SessionClock.duskFraction) / FireRules.secondsPerStick
        #expect(close.filter { $0.point.gain == .supply(.wood) }.count >= FireRules.price.wood + Int(night.rounded(.up)))
        #expect(close.filter { $0.point.gain == .supply(.stone) }.count >= FireRules.price.stone * 2)
        // And none of it in the fire they wake at.
        #expect(!loose.contains { $0.point.isUnder(fireAtX: landing.x, z: landing.z) })
    }

    /// Grass stands higher than a stone. What lies in it might as well not be there.
    @Test func nothingToPickUpIsHiddenInTheGrass() throws {
        let (terrain, _, loose) = try littered()
        let cover = try #require(GroundCover.load(for: terrain, from: .module))
        let hidden = loose.filter { cover.kind(atX: $0.point.x, z: $0.point.z, on: terrain) == .grass }
        #expect(hidden.isEmpty, "\(hidden.map(\.point))")
        #expect(!loose.isEmpty)
    }

    /// Water lies flat, so a spring has to be somewhere nearly flat to begin with.
    @Test func springsAreOnGentleGroundAboveTheTide() throws {
        let (terrain, _, points) = try wooded()
        for spring in points where spring.kind == .spring {
            #expect(terrain.height(atX: spring.x, z: spring.z) > terrain.definition.seaLevel + 2)
            let slope = hypot(terrain.height(atX: spring.x + 1, z: spring.z) - terrain.height(atX: spring.x - 1, z: spring.z),
                              terrain.height(atX: spring.x, z: spring.z + 1) - terrain.height(atX: spring.x, z: spring.z - 1)) / 2
            #expect(slope < 0.14)
        }
    }

    /// Every bush of berries is a bush, where the berries are; every spring has
    /// stones round it, none of them so close you could not reach the water.
    @Test func whatIsDrawnRoundAPointIsWhereThePointIs() throws {
        let (_, _, points) = try wooded()
        let things = ForageField.dressing(for: points)
        for point in points {
            let near = things.filter { hypot($0.x - point.x, $0.z - point.z) < 2.6 }
            switch point.kind {
            case .berries:
                #expect(near.contains { $0.kind == .shrub && $0.x == point.x && $0.z == point.z })
            case .spring:
                #expect(near.filter { $0.kind == .rock }.count >= 6)
                #expect(near.filter { $0.kind == .fern }.count >= 5)
            case .loose, .vine, .crop: Issue.record("nothing is put round what only lies there or grows by itself")
            }
        }
        // And none of it bars the way: you can still walk up to any of them.
        let standing = Obstacles(things.map(\.obstacle))
        #expect(points.allSatisfy { standing.isClear(x: $0.x, z: $0.z, radius: Obstacles.body) })
    }

    /// A spring does not come up through a bush, and the bushes elsewhere are
    /// left where they were.
    @Test func whatGrewWhereASpringIsIsTakenOut() {
        let spring = ForagePoint(id: 40, x: 50, z: 50, kind: .spring), berries = ForagePoint(id: 0, x: 90, z: 90, kind: .berries)
        func shrub(_ x: Double, _ z: Double) -> IslandThing { IslandThing(kind: .shrub, x: x, z: z, turn: 0, scale: 1, variant: 0) }
        let dressed = ForageField.dressed([shrub(50.5, 51), shrub(60, 50), shrub(90.4, 90)], for: [spring, berries])
        #expect(!dressed.contains(shrub(50.5, 51)))
        #expect(dressed.contains(shrub(60, 50)))
        #expect(dressed.contains(shrub(90.4, 90)))
        #expect(dressed.count == 2 + ForageField.dressing(for: [spring, berries]).count)
    }

    /// **Everything can be walked to.** Not merely dry: a rock standing in the
    /// sea is dry too, and a bush on top of one is a promise the island does
    /// not keep. Nor is one on a ledge in the cliffs. Spreads out from the landing
    /// over everywhere a person can wade and is able to stand.
    @Test func everythingCanBeWalkedTo() throws {
        let (terrain, _, points) = try wooded()
        let side = terrain.field.width, sea = terrain.definition.seaLevel
        var reached = [Bool](repeating: false, count: side * side)
        var edge = [terrain.cell(atX: terrain.landing.x, z: terrain.landing.z)]
        reached[edge[0].z * side + edge[0].x] = true
        while let cell = edge.popLast() {
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = cell.x + dx, z = cell.z + dz
                guard (0..<side).contains(x), (0..<side).contains(z), !reached[z * side + x],
                      Double(terrain.field.sample(x: x, z: z)) / 65_535 * terrain.definition.heightScale > sea - LocomotionRules.wadingDepth,
                      LocomotionRules.canStand(atX: Double(x), z: Double(z), on: terrain) else { continue }
                reached[z * side + x] = true
                edge.append(CellIndex(x: x, z: z))
            }
        }
        let all = ForageField.everything(in: terrain, among: IslandThings.load(.farshore02, from: .module))
        #expect(all.food == points && !all.loose.isEmpty && !all.wild.isEmpty)
        for point in points + all.loose.map(\.point) + all.wild {
            let cell = terrain.cell(atX: point.x, z: point.z)
            #expect(reached[cell.z * side + cell.x], "\(point.kind) \(point.id) at \(point.x), \(point.z) is out of reach")
        }
        // The sea stacks are not joined on, nor is a ledge in the cliffs, or this could not
        // have failed. And the cliffs do not shut anybody in.
        #expect(!reached[170 * side + 70] && terrain.height(atX: 70, z: 170) > sea + 1)
        #expect(!reached[106 * side + 298] && LocomotionRules.canStand(atX: 298, z: 106, on: terrain))
        let land = terrain.field.samples.filter { Double($0) / 65_535 * terrain.definition.heightScale > sea }.count
        #expect(reached.filter { $0 }.count > land * 3 / 4, "\(reached.filter { $0 }.count) of \(land)")
    }

    /// **Everything stays where it is**, whoever has played before knows their way to it. The
    /// dice are thrown in one long row: one throw more or less, and all that comes after it is
    /// somewhere else.
    @Test func everythingIsWhereItHasAlwaysBeen() throws {
        let (_, _, points) = try wooded()
        let known: [(id: Int, x: Double, z: Double)] = [
            (0, 238.739, 224.544), (6, 211.815, 229.166), (11, 270.020, 382.331), (12, 140.464, 101.372),
            (39, 165.283, 164.577), (40, 235.452, 211.430), (45, 136.709, 110.279),
        ]
        for (id, x, z) in known { #expect(hypot(points[id].x - x, points[id].z - z) < 0.01, "\(points[id])") }
    }

    /// What has come up where nobody gets to is thrown for again until it is somewhere they do.
    @Test func nothingIsLeftOnATowerOfRock() {
        func isUp(_ x: Double, _ z: Double) -> Bool { min(x.truncatingRemainder(dividingBy: 20), z.truncatingRemainder(dividingBy: 20)) > 8 }
        let terrain = Ground.drawn { isUp($0, $1) ? 40 : 20 }
        let points = ForageField.points(in: terrain, berries: 80, springs: 0)
        #expect(points.count == 80)
        #expect(points.allSatisfy { terrain.height(atX: $0.x, z: $0.z) < 21 })
    }

    /// Berries are a snack and water is a proper drink. A stick is one stick.
    @Test func berriesFeedYouAndSpringsWaterYouAndTheRestIsCarried() {
        func gain(_ kind: ForagePoint.Kind) -> ForagePoint.Gain { ForagePoint(id: 0, x: 0, z: 0, kind: kind).gain }
        #expect(gain(.berries) == .relief(.food, 0.18))
        #expect(gain(.spring) == .relief(.water, 0.6))
        for supply in Supply.allCases { #expect(gain(.loose(supply)) == .supply(supply)) }
    }

    /// `ActionButton` labels itself from this. Pinned as its own
    /// test rather than folded into the one above: `gain` and `action` are two
    /// separate switches over `kind`, and a future edit could get one right and
    /// the other wrong.
    @Test func berriesAreEatenAndSpringsAreDrunkAndTheRestIsPickedUp() {
        #expect(ForagePoint(id: 0, x: 0, z: 0, kind: .berries).action == .eat)
        #expect(ForagePoint(id: 1, x: 0, z: 0, kind: .spring).action == .drink)
        for supply in Supply.allCases { #expect(ForagePoint(id: 2, x: 0, z: 0, kind: .loose(supply)).action == .pickUp(supply)) }
    }

    // MARK: - What lies about

    private func lying(_ kind: IslandThing.Kind, _ x: Double) -> IslandThing { IslandThing(kind: kind, x: x, z: 10, turn: 1, scale: 1, variant: 2) }

    /// Every stick and every stone that a hand can hold is there to be taken, just where the
    /// island was drawn with it. Nothing else is.
    @Test func everyStickAndStoneThatLiesThereCanBeTaken() {
        let stick = lying(.driftwood, 10), stone = lying(.stone, 20), bush = ForagePoint(id: 0, x: 90, z: 10, kind: .berries)
        let rest = Set(IslandThing.Kind.allCases).subtracting([.driftwood, .stone]).map { lying($0, 40) }
        let loose = ForageField.loose(among: [stick] + rest + [stone], besides: [bush])
        #expect(loose == [Loose(point: ForagePoint(id: 1, x: 10, z: 10, kind: .loose(.wood)), thing: stick),
                          Loose(point: ForagePoint(id: 2, x: 20, z: 10, kind: .loose(.stone)), thing: stone)])
    }

    /// What would lie in reach of a bush is not there at all, and not something to be seen and
    /// never picked up. And whoever draws the woods does not draw the rest of it a second time.
    @Test func whatCannotBeTakenIsNotDrawnAndWhatCanIsDrawnOnce() {
        let bush = ForagePoint(id: 0, x: 50, z: 10, kind: .berries), close = lying(.driftwood, 53.4), clear = lying(.driftwood, 53.6)
        #expect(ForageField.loose(among: [close, clear], besides: [bush]).map(\.thing) == [clear])
        let drawn = ForageField.dressed([close, clear, lying(.stone, 80), lying(.shell, 70)], for: [bush])
        #expect(!drawn.contains { $0.kind == .driftwood || $0.kind == .stone })
        #expect(drawn.contains(lying(.shell, 70)))
    }

    /// A fire can be laid on sticks and stones, and not on what feeds you. They are under it
    /// for as long as it is there.
    @Test func sticksAndStonesMakeWayForAFireAndFoodDoesNot() {
        func point(_ kind: ForagePoint.Kind) -> ForagePoint { ForagePoint(id: 0, x: 20, z: 30, kind: kind) }
        #expect(!point(.berries).makesWay && !point(.spring).makesWay)
        for (supply, reach) in [(Supply.wood, 0.95), (.stone, 0.2)] {
            let thing = point(.loose(supply))
            #expect(thing.makesWay)
            #expect(thing.isUnder(fireAtX: 20 + FireKit.radius + reach, z: 30) && thing.isUnder(fireAtX: 20, z: 30))
            #expect(!thing.isUnder(fireAtX: 20, z: 30 + FireKit.radius + 1.1))
        }
    }

    /// Another has come down, or been washed up, by the time a bush has fruit on it again.
    @Test func sticksAndStonesComeBackLikeBerriesDo() {
        let now = Date()
        for supply in Supply.allCases {
            #expect(!ForageField.isAvailable(.loose(supply), pickedAt: now, now: now.addingTimeInterval(ForageField.regrowthSeconds - 1)))
            #expect(ForageField.isAvailable(.loose(supply), pickedAt: now, now: now.addingTimeInterval(ForageField.regrowthSeconds + 1)))
        }
    }

    /// The stones of a fire do not touch the wet ground round a spring, nor a leaf of the
    /// bush the berries are on. A step farther off is nobody's business.
    @Test func aFireKeepsClearOfFoodAndWater() {
        let spring = ForagePoint(id: 0, x: 20, z: 30, kind: .spring), bush = ForagePoint(id: 1, x: 20, z: 30, kind: .berries)
        let wet = ForageField.bank + FireKit.radius
        #expect(ForageField.bank > ForageField.pool + 0.2)
        #expect(spring.isUnder(fireAtX: 20 + wet - 0.05, z: 30) && spring.isUnder(fireAtX: 20, z: 30 - wet + 0.05))
        #expect(!spring.isUnder(fireAtX: 20 + wet + 0.05, z: 30))
        #expect(bush.isUnder(fireAtX: 20 + FireKit.radius + 0.4, z: 30))
        #expect(!bush.isUnder(fireAtX: 20 + FireKit.radius + 1, z: 30))
    }

    @Test func somethingNeverPickedIsAvailable() {
        #expect(ForageField.isAvailable(.berries, pickedAt: nil, now: Date()))
    }

    @Test func aJustPickedBushIsNotAvailable() {
        let now = Date()
        #expect(ForageField.isAvailable(.berries, pickedAt: now, now: now) == false)
    }

    @Test func aBushRegrowsAfterItsTime() {
        let picked = Date()
        let later = picked.addingTimeInterval(ForageField.regrowthSeconds + 1)
        #expect(ForageField.isAvailable(.berries, pickedAt: picked, now: later))
    }

    /// A spring is not consumed — water keeps coming out of it. Only forage
    /// has to regrow, and conflating the two would make thirst unsurvivable
    /// the moment you drank twice.
    @Test func aSpringIsAlwaysAvailable() {
        let now = Date()
        #expect(ForageField.isAvailable(.spring, pickedAt: now, now: now))
    }
}
