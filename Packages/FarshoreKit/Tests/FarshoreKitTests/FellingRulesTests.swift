import Foundation
import Testing
@testable import FarshoreKit

/// Which trees can be cut down, how long it takes, and which way they fall.
struct FellingRulesTests {
    private static let sizes = [1.55, 1.8, 2.0, 2.2, 2.45]
    private func tall(_ x: Double = 32, _ z: Double = 32, _ size: Double = 2) -> IslandThing { IslandThing(kind: .tall, x: x, z: z, turn: 0.4, scale: size, variant: 0) }
    private func island() throws -> (terrain: Terrain, things: [IslandThing]) {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        return (terrain, IslandThings.load(.farshore02, from: .module))
    }

    /// **The slim ones.** A stone axe is not enough for the big ones at the coast, and a bush is not
    /// something to cut down. A tree is called what its place in the file is, whatever is left out.
    @Test func onlyTheSlimTreesCanBeCutDown() throws {
        let kinds = IslandThing.Kind.allCases.enumerated().map { IslandThing(kind: $1, x: Double($0) * 10, z: 5, turn: 0, scale: 2, variant: 0) }
        let trees = FellingRules.trees(among: kinds + [tall(200, 5)], besides: [])
        #expect(trees.map(\.name) == [0, kinds.count] && trees.map(\.thing) == [kinds[0], tall(200, 5)])

        let (terrain, things) = try island(), food = ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle)))
        let here = FellingRules.trees(among: things, besides: food), standing = ForageField.dressed(things, for: food)
        #expect(here.count > 500 && here.allSatisfy { things[$0.name] == $0.thing })
        #expect(here.map(\.thing) == standing.filter { $0.kind == .tall }, "it can be cut down, and is not there")
    }

    /// Six for the slimmest, ten for the thickest, and never fewer for a thicker one.
    @Test func theThickerItIsTheMoreStrokesItTakes() {
        let strokes = Self.sizes.map(FellingRules.strokes)
        #expect(strokes.first == 6 && strokes.last == 10 && strokes == strokes.sorted(), "\(strokes)")
        #expect(FellingRules.strokes(for: 0.5) == 6 && FellingRules.strokes(for: 9) == 10)
    }

    /// The nearest one within reach, as with everything else.
    @Test func theyCutDownTheOneTheyAreAt() {
        let trees = FellingRules.trees(among: [tall(30, 30), tall(32, 30), tall(40, 30)], besides: [])
        #expect(FellingRules.tree(atX: 31.2, z: 30, among: trees) == trees[1])
        #expect(FellingRules.tree(atX: 30.4, z: 29, among: trees) == trees[0])
        #expect(FellingRules.tree(atX: 36, z: 30, among: trees) == nil)
    }

    // MARK: - Which way it falls

    /// How far a heading is from another one, to the right of it.
    private func off(_ way: Double, from other: Double) -> Double { -((way - other + 3 * .pi).truncatingRemainder(dividingBy: 2 * .pi) - .pi) }
    /// How near something comes to where a trunk lies, or the whole of the tree: that much of it.
    private func near(_ spot: SIMD2<Double>, _ tree: IslandThing, _ way: Double, high: Double = 2.35) -> Double {
        let along = SIMD2(sin(way), cos(way)), from = spot - SIMD2(tree.x, tree.z), far = min(max(from.x * along.x + from.y * along.y, 0), high * tree.scale)
        return hypot(from.x - along.x * far, from.y - along.y * far)
    }

    /// **Where they look**, wherever they stand: whoever turns the picture says which way it goes. It is a
    /// little to the right of the middle of that, because they stand to the left of it themselves.
    @Test func itFallsWhereTheyLook() {
        for i in 0..<8 {
            let round = Double(i) / 8 * 2 * .pi, tree = tall(), away = SIMD2(sin(round), cos(round)), player = SIMD2(tree.x, tree.z) - away * 0.8
            for right in stride(from: -1.0, through: 1.0, by: 0.25) {
                let way = FellingRules.way(of: tree, from: player, looking: round - right, on: Ground.flat(), among: Obstacles([tree.obstacle]))
                #expect(abs(off(way, from: round) - right - 0.2) < 0.14, "\(off(way, from: round)) to the right of straight away, and they look \(right) to the right")
            }
        }
    }

    /// **And never at them**, wherever they look.
    @Test func itFallsAwayFromThem() {
        let tree = tall(), player = SIMD2(32, 31.2)
        for looking in stride(from: -3.1, through: 3.1, by: 0.2) {
            let way = off(FellingRules.way(of: tree, from: player, looking: looking, on: Ground.flat(), among: Obstacles([tree.obstacle])), from: 0)
            #expect(abs(way) < 1.32, "\(way) to the right of straight away")
            if abs(looking) > 1.6, abs(looking) < 2.8 { #expect(way * looking < 0 && abs(way) > 1.2, "\(way), and they look \(looking)") }
        }
    }

    /// **Where there is room.** Never through another trunk if there is any other way, and never
    /// back at them, however crowded it is.
    @Test func itFallsWhereThereIsRoom() {
        let tree = tall(), player = SIMD2(32, 31.2)
        for open in stride(from: -1.2, through: 1.2, by: 0.3) {
            // Trees all round, but for a gap.
            let round = stride(from: -3.0, through: 3.1, by: 0.18).filter { abs($0 + open) > 0.36 }.map { tall(32 + sin($0) * 3.2, 32 + cos($0) * 3.2) }
            let way = FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles(([tree] + round).map(\.obstacle)))
            let nearest = round.map { near(SIMD2($0.x, $0.z), tree, way) - $0.girth }.min()!
            #expect(nearest > 0.2, "it falls \(off(way, from: 0)) to the right, \(nearest) m from the next one, and the gap is at \(open)")
            // Its leaves slide off another one, so that is still the best there is with one farther off in the gap.
            let behind = tall(32 - sin(open) * 6.6, 32 + cos(open) * 6.6), other = FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles(([tree, behind] + round).map(\.obstacle)))
            let next = round.map { near(SIMD2($0.x, $0.z), tree, other) - $0.girth }.min()!
            #expect(next > 0.2, "for the leaves of another one it falls \(off(other, from: 0)) to the right, \(next) m from a trunk, and the gap is at \(open)")
        }
        let wall = stride(from: -3.1, through: 3.1, by: 0.1).map { tall(32 + sin($0) * 3, 32 + cos($0) * 3) }
        #expect(abs(off(FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles(([tree] + wall).map(\.obstacle))), from: 0)) < 1.4)
    }

    /// Rather through the leaves of several than through one trunk, with nothing at all behind that.
    @Test func aTrunkIsWorseThanLeaves() {
        let tree = tall(), next = tall(32, 35), round = stride(from: -3.0, through: 3.0, by: 0.1).filter { abs($0) > 0.2 }
        let others = [6.0, 7.2].flatMap { (far: Double) -> [IslandThing] in round.map { tall(32 + sin($0) * far, 32 + cos($0) * far) } }
        let way = FellingRules.way(of: tree, from: SIMD2(32, 31.2), looking: 0, on: Ground.flat(), among: Obstacles(([tree, next] + others).map(\.obstacle)))
        #expect(near(SIMD2(next.x, next.z), tree, way) - next.girth > 0.2, "it falls \(off(way, from: 0)) to the right, and there is a trunk straight ahead")
    }

    /// **Not on a fire and not on what they left behind**, and rather not on something to eat.
    @Test func itFallsOnNothingOfTheirs() {
        let tree = tall(), player = SIMD2(32, 31.2)
        for at in stride(from: -1.3, through: 1.3, by: 0.1) {
            for away in [2.0, 3.5, 5] {
                let spot = SIMD2(32 + sin(at) * away, 32 + cos(at) * away)
                let theirs = FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles([tree.obstacle]), sparing: [spot])
                #expect(near(spot, tree, theirs) > 1.5, "\(near(spot, tree, theirs)) m from something \(away) m off at \(at)")
                let bush = FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles([tree.obstacle]), rather: [spot])
                #expect(near(spot, tree, bush) > 1, "\(near(spot, tree, bush)) m from a bush \(away) m off at \(at)")
            }
        }
        // Right behind the tree there is no missing it altogether, and it comes down as far to the side of it as it can.
        for at in stride(from: -1.3, through: 1.3, by: 0.1) {
            for away in [0.8, 1.2, 1.6] {
                let spot = SIMD2(32 + sin(at) * away, 32 + cos(at) * away)
                let theirs = FellingRules.way(of: tree, from: player, looking: -at, on: Ground.flat(), among: Obstacles([tree.obstacle]), sparing: [spot])
                #expect(near(spot, tree, theirs) > away * 0.9, "\(near(spot, tree, theirs)) m from something \(away) m off at \(at)")
                let bush = FellingRules.way(of: tree, from: player, looking: -at, on: Ground.flat(), among: Obstacles([tree.obstacle]), rather: [spot])
                #expect(near(spot, tree, bush) > away * 0.7, "\(near(spot, tree, bush)) m from a bush \(away) m off at \(at)")
            }
        }
        // Its crown is farther out than its trunk, and burns.
        for at in stride(from: -1.3, through: 1.3, by: 0.1) {
            for away in [6.3, 7, 7.7] {
                let spot = SIMD2(32 + sin(at) * away, 32 + cos(at) * away), way = FellingRules.way(of: tree, from: player, looking: -at, on: Ground.flat(), among: Obstacles([tree.obstacle]), sparing: [spot])
                #expect(near(spot, tree, way, high: 3.9) > 1.5, "its crown comes down \(near(spot, tree, way, high: 3.9)) m from a fire \(away) m off at \(at)")
            }
        }
        // Even if it has to go through another tree for that.
        let round = stride(from: -3.0, through: 3.1, by: 0.18).filter { abs($0) > 0.36 }.map { tall(32 + sin($0) * 3.2, 32 + cos($0) * 3.2) }
        let way = FellingRules.way(of: tree, from: player, looking: 0, on: Ground.flat(), among: Obstacles(([tree] + round).map(\.obstacle)), sparing: [SIMD2(32, 35)])
        #expect(near(SIMD2(32, 35), tree, way) > 1.5)
    }

    /// **On the beach, and not in the sea**, wherever they look. Logs that lie in the water cannot be got at.
    @Test func itFallsOnDryLand() {
        // Down to the right, a third of a metre with every metre, and nowhere as steep as a cliff.
        let beach = Ground.drawn(seaLevel: 50) { x, _ in 50.4 - max(x - 32, 0) * 0.3 }, tree = tall(), player = SIMD2(31.2, 32)
        for looking in stride(from: 0.4, through: 2.8, by: 0.2) {
            let way = FellingRules.way(of: tree, from: player, looking: looking, on: beach, among: Obstacles([tree.obstacle])), end = beach.height(atX: 32 + sin(way) * 4.7, z: 32 + cos(way) * 4.7)
            #expect(end > 49.85, "\(50 - end) m deep in the sea, falling \(way), and they look \(looking)")
        }
    }

    /// **On the island itself**, for every tree and from all round it: what comes of it lies on dry
    /// land where somebody can get to it, and next to never in another tree.
    @Test func whatComesOfItCanBeGotAt() throws {
        let (terrain, things) = try island(), food = ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle)))
        let trees = FellingRules.trees(among: things, besides: food), obstacles = Obstacles(ForageField.cleared(things, for: food).map(\.obstacle))
        var falls = 0, through = 0, wet = 0, steep = 0
        for tree in trees {
            for i in 0..<4 {
                let round = Double(i) / 4 * 2 * .pi + 0.3, player = SIMD2(tree.thing.x - sin(round) * 0.82, tree.thing.z - cos(round) * 0.82)
                guard LocomotionRules.canStand(atX: player.x, z: player.y, on: terrain) else { continue }
                let way = FellingRules.way(of: tree.thing, from: player, looking: round, on: terrain, among: obstacles, rather: food.map { SIMD2($0.x, $0.z) })
                falls += 1
                let lane = stride(from: 1, through: 2.35 * tree.thing.scale, by: 0.25).map { SIMD2(tree.thing.x + sin(way) * $0, tree.thing.z + cos(way) * $0) }
                if lane.contains(where: { !obstacles.isClear(x: $0.x, z: $0.y, radius: 0.25) }) { through += 1 }
                if lane.contains(where: { terrain.height(atX: $0.x, z: $0.y) < terrain.definition.seaLevel - 0.3 }) { wet += 1 }
                if lane.filter({ !LocomotionRules.canStand(atX: $0.x, z: $0.y, on: terrain) }).count > lane.count / 3 { steep += 1 }
            }
        }
        #expect(falls > 2000, "\(falls)")
        #expect(through < falls / 100 && wet == 0 && steep < falls / 100, "of \(falls), \(through) go through another trunk, \(wet) into the sea and \(steep) over a cliff")
    }
}
