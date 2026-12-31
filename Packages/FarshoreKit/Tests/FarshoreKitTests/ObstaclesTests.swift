import Foundation
import Testing
@testable import FarshoreKit

/// Trees and stones stop you, and stop you kindly.
struct ObstaclesTests {
    private let body = Obstacles.body

    private func walk(_ obstacles: Obstacles, from start: SIMD2<Double>, by step: SIMD2<Double>, times: Int) -> SIMD2<Double> {
        var at = start
        for _ in 0..<times { at = obstacles.step(from: at, to: at + step) }
        return at
    }

    @Test func openGroundIsWalkedStraightAcross() {
        let end = Obstacles([Obstacle(x: 50, z: 50, radius: 1)]).step(from: SIMD2(0, 0), to: SIMD2(0.1, 0.2))
        #expect(end == SIMD2(0.1, 0.2))
    }

    /// Straight at a trunk, you end up touching it and no closer.
    @Test func aTrunkCannotBeWalkedInto() {
        let trunk = Obstacle(x: 10, z: 10, radius: 0.3)
        let end = walk(Obstacles([trunk]), from: SIMD2(10, 7), by: SIMD2(0, 0.09), times: 200)
        #expect(hypot(end.x - trunk.x, end.y - trunk.z) >= trunk.radius + body)
        #expect(end.y < 10)
    }

    /// Off centre, you slide round it and come out the other side. A trunk that
    /// simply stopped you would make a wood something to fight.
    @Test func aTrunkIsSlidRound() {
        let trunk = Obstacle(x: 10, z: 10, radius: 0.3)
        let end = walk(Obstacles([trunk]), from: SIMD2(10.2, 7), by: SIMD2(0, 0.09), times: 120)
        #expect(end.y > 11)
    }

    /// Big stones reach into more than one square of the look-up, and have to
    /// be as solid at the far edge of themselves as in the middle.
    @Test func aStoneIsSolidWhicheverSideYouComeFrom() {
        let stone = Obstacle(x: 8.1, z: 11.9, radius: 2.6)
        let obstacles = Obstacles([stone])
        for i in 0..<24 {
            let around = Double(i) / 24 * 2 * .pi, out = SIMD2(cos(around), sin(around))
            let end = walk(obstacles, from: SIMD2(stone.x, stone.z) + out * 6, by: out * -0.1, times: 100)
            #expect(hypot(end.x - stone.x, end.y - stone.z) >= stone.radius + body - 1e-9, "from \(around)")
        }
    }

    /// A gap too narrow to fit through is a wall, not a trap: you stop, and can
    /// still back out.
    @Test func aGapTooNarrowIsAWallAndNotATrap() {
        let obstacles = Obstacles([Obstacle(x: 9.6, z: 10, radius: 0.3), Obstacle(x: 10.4, z: 10, radius: 0.3)])
        let stuck = walk(obstacles, from: SIMD2(10, 8), by: SIMD2(0, 0.09), times: 100)
        #expect(stuck.y < 10)
        #expect(obstacles.isClear(x: stuck.x, z: stuck.y, radius: body - 0.001))
        #expect(walk(obstacles, from: stuck, by: SIMD2(0, -0.09), times: 20).y < stuck.y - 1)
    }

    /// So does whoever else is about, wherever they are by then.
    @Test func whoeverElseIsAboutIsInTheWayToo() {
        var obstacles = Obstacles.none
        for x in [5.0, 9] {
            obstacles.others = [Obstacle(x: x, z: 5, radius: 0.32)]
            let end = walk(obstacles, from: SIMD2(x, 3), by: SIMD2(0, 0.09), times: 100)
            #expect(end.y < 4.4 && !obstacles.isClear(x: x + 0.5, z: 5, radius: body))
        }
        #expect(obstacles.isClear(x: 5, z: 5, radius: body))
    }

    @Test func aFireStopsYouTooAndStopsStoppingYouWhenItIsOut() {
        var obstacles = Obstacles.none
        obstacles.fires = [Obstacle(x: 5, z: 5, radius: 0.8)]
        #expect(walk(obstacles, from: SIMD2(5, 2), by: SIMD2(0, 0.1), times: 100).y < 5)
        obstacles.fires = []
        #expect(walk(obstacles, from: SIMD2(5, 2), by: SIMD2(0, 0.1), times: 100).y > 11)
    }

    /// **What is near a spot is found there, each of them once**, however many squares it is listed in, and the fires as well. Whoever walks about is not:
    /// they are somewhere else before long.
    @Test func whatIsNearASpotIsFoundOnce() {
        let big = Obstacle(x: 8.1, z: 11.9, radius: 2.6), small = Obstacle(x: 12.5, z: 9.5, radius: 0.3), fire = Obstacle(x: 12, z: 14.5, radius: 0.8)
        var obstacles = Obstacles([big, small, Obstacle(x: 12, z: 16.5, radius: 0.3), Obstacle(x: 3.9, z: 3.9, radius: 0.7)])
        obstacles.fires = [fire, Obstacle(x: 40, z: 40, radius: 0.8)]
        obstacles.others = [Obstacle(x: 12, z: 12, radius: 0.4)]
        let near = obstacles.near(SIMD2(12, 12), within: 3)
        #expect(near.count == 3 && [big, small, fire].allSatisfy(near.contains), "\(near)")
        // It stands two squares off, and reaches as far as that.
        let far = Obstacles([Obstacle(x: 2, z: 2, radius: 5)]).near(SIMD2(9.5, 2), within: 3)
        #expect(far.count == 1)
    }

    /// **A tree that was cut down is in nobody's way any more**, and what is left of it is. Wherever
    /// they come from: a big one is listed in several squares.
    @Test func whatIsGoneIsNotInTheWayAndWhatHasComeIs() {
        let gone = Obstacle(x: 8.1, z: 11.9, radius: 2.6), stays = Obstacle(x: 14, z: 11.9, radius: 0.3), new = Obstacle(x: 3.9, z: 3.9, radius: 0.7)
        var obstacles = Obstacles([gone, stays])
        obstacles.remove(gone)
        obstacles.add(new)
        for i in 0..<24 {
            let around = Double(i) / 24 * 2 * .pi, out = SIMD2(cos(around), sin(around))
            #expect(obstacles.isClear(x: gone.x + out.x * 2, z: gone.z + out.y * 2, radius: body), "\(around)")
            #expect(!obstacles.isClear(x: new.x + out.x * 0.9, z: new.z + out.y * 0.9, radius: body), "\(around)")
        }
        #expect(!obstacles.isClear(x: 14, z: 11.9, radius: body))
        // Two of the same are two.
        obstacles.add(stays)
        obstacles.remove(stays)
        #expect(!obstacles.isClear(x: 14, z: 11.9, radius: body))
    }

    /// Something with no width is scenery, and scenery is walked through.
    @Test func undergrowthIsNotInTheWay() {
        let fern = IslandThing(kind: .fern, x: 1, z: 1, turn: 0, scale: 1, variant: 0)
        #expect(Obstacles([fern.obstacle]).isClear(x: 1, z: 1, radius: 0.5))
        let tree = IslandThing(kind: .tall, x: 1, z: 1, turn: 0, scale: 1, variant: 0)
        #expect(!Obstacles([tree.obstacle]).isClear(x: 1, z: 1, radius: 0.5))
    }

    /// What is higher than somebody's eyes, and not too far away. A wide one that is in the way in several squares is still one.
    @Test func whatNobodyLooksOver() {
        let wide = Obstacle(x: 10, z: 10, radius: 3.4), stone = Obstacle(x: 12, z: 6, radius: 0.5, top: 1), rock = Obstacle(x: 6, z: 12, radius: 0.5, top: 2), far = Obstacle(x: 40, z: 10, radius: 0.5)
        let all = Obstacles([wide, stone, rock, far])
        func seen(_ eyes: Double, _ within: Double) -> Set<Double> { Set(all.higher(than: eyes, within: within, of: SIMD2(10, 10)).map(\.x)) }
        #expect(all.higher(than: 1.2, within: 20, of: SIMD2(10, 10)).count == 2)
        #expect(seen(1.2, 20) == [10, 6] && seen(0.5, 20) == [10, 12, 6] && seen(1.2, 50) == [10, 6, 40])
    }

    /// The camera sees over a stone, and is never inside one; trunks it is told
    /// nothing about, because they thin out in front of it instead.
    @Test func theCameraIsKeptOutOfStonesAndNotOfTrees() {
        let obstacles = Obstacles([Obstacle(x: 0, z: 0, radius: 1, top: 0.9), Obstacle(x: 20, z: 0, radius: 0.4)])
        #expect(obstacles.isInStone(x: 0.5, z: 0, above: 0.6, margin: 0.2))
        #expect(!obstacles.isInStone(x: 0.5, z: 0, above: 1.6, margin: 0.2))
        #expect(!obstacles.isInStone(x: 20, z: 0, above: 0.6, margin: 0.2))
    }
}
