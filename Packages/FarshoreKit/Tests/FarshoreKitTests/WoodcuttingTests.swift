import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How they go about cutting down a tree: up to it, one stroke after the other, and off again.
///
/// What the strokes themselves look like is in `ChoppingTests`.
@MainActor
struct WoodcuttingTests {
    /// Somebody with an axe on their back, and a tree in the middle of a meadow.
    @MainActor private final class Woodcutter {
        static let frame = 1.0 / 60, foot = SIMD2(32.0, 32.0)
        let player = PlayerNode(), person: Person, harness: Harness, terrain = Ground.flat()
        let tree: IslandThing, thick: Double
        var obstacles: Obstacles
        /// How far up the tree the next stroke is to go in, and how much further up each one after that.
        var high = Float(50 + 0.76), more: Float = 0.03

        /// What there is to see in one picture.
        struct Look {
            let place: SIMD2<Double>, facing: Double
            /// Where the edge of the axe is, and how high their hips are, over the ground.
            let edge: SIMD3<Float>, hips: Float
            /// Where it was to go in, if it has.
            let struck: SIMD3<Float>?
            let isDrawn: Bool, feet: Int
        }
        private(set) var looks: [Look] = []
        var hits: [Int] { looks.indices.filter { looks[$0].struck != nil } }

        /// - Parameters:
        ///   - away: how far they are from the middle of the tree.
        ///   - round: which way it is from there.
        init(_ who: Person.Who, _ away: Double, _ round: Double = 0, size: Double = 2) throws {
            let island = try #require(Handy.island)
            person = try #require(Person(who, in: .module))
            harness = try #require(Harness(island, on: person, in: .module))
            harness.show(Stock(wood: 3, stone: 2), tools: [.axe])
            person.harness = harness
            tree = IslandThing(kind: .tall, x: Self.foot.x, z: Self.foot.y, turn: 1, scale: size, variant: 0)
            thick = 0.075 * size
            obstacles = Obstacles([tree.obstacle])
            player.wear(person)
            let place = Self.foot - SIMD2(sin(round), cos(round)) * away
            player.place(x: place.x, z: place.y, facing: 0, on: terrain)
            go(0.3)
            looks = []
        }

        func ask() { player.see(to: .felling(0, at: Self.foot, thick: thick)) }

        /// Where the edge is to go in, on their side of the bark.
        private func goal(_ high: Float) -> SIMD3<Float> {
            let way = player.facing + Chopping.strike, deep = thick - Double(Chopping.deep)
            return SIMD3(Float(tree.x - sin(way) * deep), high, Float(tree.z - cos(way) * deep))
        }
        private var last: SIMD3<Float>?

        func go(_ seconds: Double, input: SIMD2<Double> = .zero, until isSo: () -> Bool = { false }) {
            for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
                player.step(input: input, heading: 0, dt: Self.frame, terrain: terrain, obstacles: obstacles)
                let next = goal(high), hasStruck = player.heard.hasStruck, axe = harness.axe.simdWorldTransform
                looks.append(Look(place: SIMD2(player.worldX, player.worldZ), facing: player.facing, edge: simd_make_float3(axe * SIMD4(Axe.edge, Axe.head, 0, 1)),
                                  hips: person.bones[0].simdWorldPosition.y - 50, struck: hasStruck ? player.edge?.next : nil, isDrawn: (person.hands?.strokes?.drawn ?? 0) > 0, feet: player.heard.feet))
                if hasStruck { (last, high) = (next, high + more) }
                player.edge = (last: last ?? next, next: goal(high))
                if isSo() { return }
            }
        }

        /// Where the tree is from them, in their own space.
        var stand: SIMD2<Double> {
            let off = SIMD2(tree.x - player.worldX, tree.z - player.worldZ), (sine, cosine) = (sin(player.facing), cos(player.facing))
            return SIMD2(off.x * cosine - off.y * sine, off.x * sine + off.y * cosine)
        }
    }

    // MARK: - Up to it

    /// **They stand where the axe gets to the tree**, wherever they came from, and turned to it as
    /// whoever was recorded was.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4, -2.2, .pi]) func theyGoUpToTheTree(_ who: Person.Who, from round: Double) throws {
        let one = try Woodcutter(who, 2.4, round), best = try #require(one.person.stand(by: one.thick))
        one.ask()
        one.go(5) { one.player.heard.hasStruck }
        #expect(one.hits.count == 1, "they have not struck it after 5 s")
        #expect(simd_distance(one.stand, best) < 0.08, "it is \(one.stand) from them, and \(best) would be best")
        let nearest = one.looks.map { simd_distance($0.place, Woodcutter.foot) }.min()!
        #expect(nearest > simd_length(best) - 0.08, "and not up to the bark and back: \(nearest)")
    }

    /// **From wherever they are, and however fast they were going when they were asked.** They glide on for a little as they stop, and what counts
    /// is where that takes them: still on their way they gave it up as out of reach, or began to strike while they went away from it.
    @Test(arguments: Person.Who.allCases, [1.1, 1.4, 1.7, 2.0]) func theyGetToItInAnyCase(_ who: Person.Who, from away: Double) throws {
        for push in [.zero, SIMD2(0, -1), SIMD2(1, 0), SIMD2(0, 1)] as [SIMD2<Double>] {
            let one = try Woodcutter(who, away), best = try #require(one.person.stand(by: one.thick))
            if push != .zero { one.go(away > 1.2 || push.y < 0.5 ? 0.35 : 0.1, input: push) }
            one.ask()
            one.go(6) { one.player.heard.hasStruck }
            #expect(one.hits.count == 1, "\(away) m away, going \(push): they never strike it")
            let off = simd_distance(one.stand, best)
            #expect(off < 0.08, "\(away) m away, going \(push): \(off) m from where they strike it best")
        }
    }

    /// **They turn to it with both of their feet** before the axe is over their shoulder: those stay where they are as long as they strike.
    @Test(arguments: Person.Who.allCases, [0.8, 1.6, 2.6, -0.8, -1.6, -2.6]) func theyStandToItWithBothFeet(_ who: Person.Who, turned: Double) throws {
        func boots(_ turned: Double) throws -> [Double] {
            let one = try Woodcutter(who, 0.9), best = try #require(one.person.stand(by: one.thick))
            one.player.place(x: Woodcutter.foot.x, z: Woodcutter.foot.y - simd_length(best), facing: turned, on: one.terrain)
            one.go(0.3)
            one.ask()
            one.go(6) { one.player.heard.hasStruck }
            #expect(one.hits.count == 1)
            return try ["L", "R"].map { side in
                let foot = one.person.bones[try #require(one.person.figure.bone("\(side) Foot"))], toes = one.person.bones[try #require(one.person.figure.bone("\(side) Toe0"))], way = toes.simdWorldPosition - foot.simdWorldPosition
                return FacingRules.left(from: one.player.facing, to: atan2(Double(way.x), Double(way.z)))
            }
        }
        let off = zip(try boots(turned), try boots(0)).map { abs(FacingRules.left(from: $1, to: $0)) }.max()!
        #expect(off < 0.55, "\(off)")
    }

    /// Whoever leans on the tree has no room to swing an axe. They step back, and keep looking at it.
    @Test(arguments: Person.Who.allCases, [1.55, 2.45]) func theyStepBackFromTheBark(_ who: Person.Who, _ size: Double) throws {
        let one = try Woodcutter(who, 0.17 * size + Obstacles.body + 0.001, size: size), best = try #require(one.person.stand(by: one.thick))
        one.ask()
        one.go(5) { one.player.heard.hasStruck }
        #expect(one.hits.count == 1)
        #expect(simd_distance(one.stand, best) < 0.08, "it is \(one.stand) from them, and \(best) would be best")
        #expect(one.looks.allSatisfy { abs($0.facing) < 0.3 }, "they turned away from it")
        #expect(one.looks.reduce(0) { $0 + $1.feet } == 2, "\(one.looks.reduce(0) { $0 + $1.feet }) feet were heard")
    }

    /// **The last step of it, too.** From a hand's breadth too far off the edge does not get to the wood.
    @Test(arguments: Person.Who.allCases, [0.12, 0.27]) func theyTakeTheLastStep(_ who: Person.Who, off: Double) throws {
        let one = try Woodcutter(who, 0.9), best = try #require(one.person.stand(by: one.thick))
        one.player.place(x: Woodcutter.foot.x, z: Woodcutter.foot.y - simd_length(best) - off, facing: 0, on: one.terrain)
        one.ask()
        one.go(5) { one.player.heard.hasStruck }
        #expect(one.hits.count == 1)
        #expect(simd_distance(one.stand, best) < 0.08, "it is \(one.stand) from them, and \(best) would be best")
    }

    /// **What they are down on one knee for comes first**, and they are up from there before they take
    /// the axe off their back. Whoever is where they strike from already takes no step that would get them up.
    @Test(arguments: Person.Who.allCases) func theyGetUpBeforeTheyStrike(_ who: Person.Who) throws {
        let any = try Woodcutter(who, 0.9), best = simd_length(try #require(any.person.stand(by: any.thick)))
        let one = try Woodcutter(who, best)
        let up = one.person.bones[0].simdWorldPosition.y - 50
        one.player.see(to: Errand(act: .eat, spot: SIMD2(32, 31.75), edge: 0.15, thing: 1))
        one.ask()
        one.go(8) { one.player.heard.hasStruck }
        let drawn = try #require(one.looks.firstIndex { $0.isDrawn }), low = one.looks.map(\.hips).min()!
        #expect(one.hits.count == 1 && low < up * 0.7, "or they were never down")
        #expect(one.looks[drawn].hips > up * 0.93, "\(one.looks[drawn].hips) m up, and \(up) when they stand")
        let fall = zip(one.looks, one.looks.dropFirst()).map { abs($1.hips - $0.hips) / Float(Woodcutter.frame) }.max()!
        #expect(fall < 1.2, "their hips go at \(fall) m/s")
    }

    /// If something is in the way they let it be. Strokes that do not get to it look foolish.
    @Test func whoCannotGetThereLeavesIt() throws {
        let one = try Woodcutter(.man, 2.4)
        one.obstacles.add(Obstacle(x: 32, z: 31, radius: 1))
        one.ask()
        one.go(4)
        #expect(one.player.errands.isEmpty && one.looks.allSatisfy { !$0.isDrawn && $0.struck == nil })
    }

    /// With nobody to be seen there is nobody to strike it, and nothing to wait for.
    @Test func withNobodyThereItIsOver() {
        let player = PlayerNode(), terrain = Ground.flat()
        player.place(x: 32, z: 31.2, on: terrain)
        player.see(to: .felling(0, at: SIMD2(32, 32), thick: 0.15))
        for _ in 0..<60 { player.step(input: .zero, heading: 0, dt: 1.0 / 60, terrain: terrain) }
        #expect(player.errands.isEmpty)
    }

    // MARK: - Strokes

    /// **The edge goes where the notch is**, and that is a little further up with every stroke. From the
    /// one to the other it does not jump: it is in the wood for a moment first.
    @Test(arguments: Person.Who.allCases) func theEdgeGoesWhereTheNotchIs(_ who: Person.Who) throws {
        let one = try Woodcutter(who, 1.6, 0.4)
        one.ask()
        one.go(18) { one.hits.count == 7 }
        #expect(one.hits.count == 7)
        for hit in one.hits {
            let off = simd_distance(one.looks[hit].edge, one.looks[hit].struck!)
            #expect(off < 0.02, "\(off) m from the notch")
        }
        #expect(one.looks[one.hits[6]].edge.y > one.looks[one.hits[0]].edge.y + 0.15, "it does not get any further up")
        for hit in one.hits.dropLast() {
            let after = (hit..<(hit + 4)).map { simd_distance(one.looks[$0].edge, one.looks[$0 + 1].edge) }.max()!
            #expect(after < 0.01, "\(after) m in one picture while it is in the wood")
        }
    }

    // MARK: - Off again

    /// **Whoever walks off walks off**, and the axe goes back over their shoulder on the way. It is not
    /// something to be finished first, and nobody turns back to it.
    @Test(arguments: Person.Who.allCases, [0.0, 0.4, 0.8]) func theyStopWhenTheyWalkOff(_ who: Person.Who, _ later: Double) throws {
        let one = try Woodcutter(who, 0.9)
        one.ask()
        one.go(9) { one.hits.count == 2 }
        if later > 0 { one.go(later) }
        let there = one.player.worldZ, before = one.hits.count
        // Back the way they came.
        one.go(0.5, input: SIMD2(0, -1))
        #expect(there - one.player.worldZ > 0.5, "they have gone \(there - one.player.worldZ) m in half a second")
        let left = one.player.worldZ
        one.go(2.5)
        #expect(one.hits.count <= before + 1 && one.looks.suffix(150).allSatisfy { $0.struck == nil }, "they go on striking")
        #expect(one.player.errands.isEmpty && one.looks.last?.isDrawn == false, "the axe is not on their back again")
        #expect(abs(one.player.worldZ - left) < 0.4 && cos(one.player.facing) < -0.95, "they turned round to it: \(one.player.facing)")
    }

    /// And whoever walks off before they are there has not begun.
    @Test func whoWalksOffOnTheWayHasNotBegun() throws {
        let one = try Woodcutter(.woman, 2.4)
        one.ask()
        one.go(0.4)
        one.go(0.4, input: SIMD2(1, 0))
        #expect(one.player.errands.isEmpty)
        one.go(3)
        #expect(one.hits.isEmpty && one.looks.allSatisfy { !$0.isDrawn })
    }

    /// Told to stop, they do: what is on its way they finish, and stay where they are.
    @Test(arguments: [0.1, 0.5, 0.9]) func theyStopWhenTheyAreToldTo(_ later: Double) throws {
        let one = try Woodcutter(.man, 0.9)
        one.ask()
        one.go(9) { one.hits.count == 2 }
        one.go(later)
        let there = SIMD2(one.player.worldX, one.player.worldZ)
        #expect(one.player.isFelling)
        one.player.stop()
        #expect(!one.player.isFelling, "and the button says so at once")
        one.go(4)
        #expect(one.hits.count <= 3 && one.player.errands.isEmpty && one.looks.last?.isDrawn == false)
        #expect(simd_distance(there, SIMD2(one.player.worldX, one.player.worldZ)) < 0.01)
        // And asked again they go on.
        one.ask()
        let before = one.hits.count
        one.go(6) { one.hits.count > before }
        #expect(one.hits.count == before + 1)
    }

    /// Told to stop on the way there, they stop there.
    @Test func toldToStopOnTheWayTheyStopThere() throws {
        let one = try Woodcutter(.man, 2.4)
        one.ask()
        one.go(0.4)
        #expect(one.player.isFelling)
        one.player.stop()
        one.go(3)
        #expect(one.player.errands.isEmpty && one.hits.isEmpty && one.stand.y > 1.4)
    }
}
