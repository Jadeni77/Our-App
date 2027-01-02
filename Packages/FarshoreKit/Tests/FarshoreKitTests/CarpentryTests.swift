import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How the logs of a shelter lie on one another: real ones, as they come out of a tree.
@MainActor
struct CarpentryTests {
    /// All of a shelter, out of logs of every size, on whatever ground there is.
    private struct Built {
        let carpentry: Carpentry, place: Shelter.Place, terrain: Terrain
        var parts: [(part: Shelter.Part, log: Logs.Log, isThinUp: Bool, lie: simd_float4x4)] = []
        var roof: [(part: Shelter.Part, log: Logs.Log, isThinUp: Bool, lie: simd_float4x4)] { Array(parts.dropFirst(3)) }

        /// Every corner of the bark of that one, in the world.
        func bark(_ n: Int) -> [SIMD3<Float>] { parts[n].log.wood.wood.points.map { simd_make_float3(parts[n].lie * SIMD4($0, 1)) } }
        /// How near the bark of the one comes to that of the other. Less than nothing is in it.
        func off(_ n: Int, _ other: Int) -> Float {
            let load = parts[other].log.load, into = parts[other].lie.inverse
            return bark(n).map { spot in
                let own = simd_make_float3(into * SIMD4(spot, 1)) * load.size
                guard abs(own.x) < load.half else { return .infinity }
                let middle = load.at(own.x).at * load.size, side = SIMD2(own.y - middle.y, own.z - middle.z)
                return simd_length(side) - load.bark(own.x, toward: side)
            }.min()!
        }
        /// How far its lowest corner is over the ground there.
        func low(_ n: Int) -> Double { bark(n).map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }.min()! }
        /// How far that is from the bark of one of them, or from the end of it.
        func off(_ corner: SIMD3<Float>, _ n: Int) -> Float {
            let load = parts[n].log.load, own = simd_make_float3(parts[n].lie.inverse * SIMD4(corner, 1)) * load.size, far = min(max(own.x, -load.half), load.half)
            let middle = load.at(far).at * load.size, side = SIMD2(own.y - middle.y, own.z - middle.z), out = simd_length(side) - load.bark(far, toward: side)
            return own.x == far ? out : simd_length(SIMD2(own.x - far, max(out, 0)))
        }
        /// The middle of that one so far from its middle toward its upper end, or toward the left of whoever looks out, in the shelter's own space.
        func middle(_ n: Int, _ up: Float) -> SIMD3<Float> {
            let it = parts[n], far: Float = it.isThinUp ? up : -up, own: SIMD3<Float> = it.log.load.at(far).at
            let there: SIMD4<Float> = it.lie * SIMD4(own, 1)
            return simd_make_float3(carpentry.frame.inverse * there)
        }
    }

    /// - Parameter seed: which log comes next, and which way round.
    private func built(_ seed: UInt64, at place: Shelter.Place = Shelter.Place(x: 32, z: 32, yaw: 0.6), on terrain: Terrain = Ground.flat()) throws -> Built {
        var random = SeededRandom(seed: seed), all = Built(carpentry: Carpentry(place, on: terrain), place: place, terrain: terrain), shelter = Shelter(id: UUID(), place: place, logs: [])
        while !shelter.isDone {
            let log = try Yard.log(Yard.sizes[Int(random.next() % 3)], n: Int(random.next() % 2), at: 0, 0), isThinUp = random.nextDouble() < 0.5
            let size = LogSize(long: log.lying.long, thick: log.lying.thick), part = shelter.part(for: size)
            let beam = all.parts.count > 2 ? (load: all.parts[2].log.load, lie: all.parts[2].lie) : nil
            all.parts.append((part, log, isThinUp, all.carpentry.lie(part, log.load, isThinUp: isThinUp, on: beam)))
            shelter.logs.append(size)
        }
        return all
    }
    /// The ground that it stands on: level, and falling away to every side of it.
    private static let grounds: [Terrain] = [Ground.flat(), Ground.drawn { x, _ in 40 + 0.15 * x }, Ground.drawn { x, _ in 60 - 0.15 * x }, Ground.drawn { _, z in 40 + 0.15 * z }, Ground.drawn { _, z in 60 - 0.15 * z }]

    /// **A post stands upright,** with the end up that they had down, and as deep in the ground as it takes for the beam to lie level.
    @Test func aPostStandsUprightWithItsTopUnderTheBeam() throws {
        for (i, terrain) in Self.grounds.enumerated() {
            let built = try built(UInt64(i), on: terrain)
            for n in 0..<2 {
                let half = built.parts[n].log.load.half * 0.9, top = built.middle(n, half), foot = built.middle(n, -half)
                let at: Float = n == 0 ? 0.6 : -0.6
                #expect(simd_length(SIMD2(top.x - at, top.z)) < 0.02 && simd_length(SIMD2(foot.x - at, foot.z)) < 0.02, "it leans from \(foot) to \(top)")
                #expect(built.low(n) < -0.15, "it is only \(-built.low(n)) m deep in the ground")
                // Bent outward: whoever stands between them has room.
                #expect(built.middle(n, 0).x * at > 0.36)
            }
        }
    }

    /// **An axe leans on a post without falling over or going into it:** on its stone, with the end of its handle on the bark, whatever tree the post is from
    /// and however the ground goes.
    @Test func anAxeLeansOnAPost() throws {
        for (i, terrain) in Self.grounds.enumerated() {
            for seed in 0..<3 {
                let built = try built(UInt64(i * 3 + seed), on: terrain), load = built.parts[1].log.load, into = built.parts[1].lie.inverse, there = built.carpentry.axe(on: load, lying: built.parts[1].lie)
                let corners = Axe.parts.flatMap(\.points).map { simd_make_float3(there * SIMD4($0, 1)) }
                let over = corners.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
                #expect(over.min()! > -0.02 && over.min()! < 0.004, "it is \(over.min()!) m over the ground")
                /// How far it is off the bark there.
                func off(_ corner: SIMD3<Float>) -> Float {
                    let own = simd_make_float3(into * SIMD4(corner, 1)) * load.size, middle = load.at(own.x).at * load.size, side = SIMD2(own.y - middle.y, own.z - middle.z)
                    return simd_length(side) - load.bark(own.x, toward: side)
                }
                let offs = zip(Axe.parts.flatMap(\.points), corners).map { (up: $0.y, off: off($1)) }, nearest = offs.min { $0.off < $1.off }!
                #expect(nearest.off > -0.008 && nearest.off < 0.008 && nearest.up < 0.06, "it is \(nearest.off) m from the bark, \(nearest.up) m from the end")
                let own: simd_float4x4 = built.carpentry.frame.inverse * there, foot = simd_make_float3(own.columns.3), along = simd_make_float3(own.columns.1) * Axe.long
                #expect(along.y < -0.55 && along.z > 0.12 && along.z < 0.3 && foot.z > 0, "from \(foot), \(along)")
            }
        }
    }

    /// **A spear leans on the front of it, with the point up:** on whatever is in its way first, a log of the roof or the beam, and in none of them. It stands
    /// out in front, where nobody lies.
    @Test func aSpearLeansOnTheFront() throws {
        let points = Spear.parts.flatMap(\.points)
        for (i, terrain) in Self.grounds.enumerated() {
            for seed in 0..<8 {
                let built = try built(UInt64(i * 100 + seed), on: terrain), there = built.carpentry.spear(on: built.parts.map { (load: $0.log.load, lie: $0.lie) })
                let corners = points.map { simd_make_float3(there * SIMD4($0, 1)) }, over = corners.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
                #expect(over.min()! > -0.03 && over.min()! < 0.004, "it is \(over.min()!) m over the ground")
                var nearest = (off: Float.infinity, up: Float(0))
                for (point, corner) in zip(points, corners) { for n in built.parts.indices where built.off(corner, n) < nearest.off { nearest = (built.off(corner, n), point.y) } }
                #expect(nearest.off > -0.004 && nearest.off < 0.025, "\(nearest.up) m up it is \(nearest.off) m from the wood")
                let own: simd_float4x4 = built.carpentry.frame.inverse * there, foot = simd_make_float3(own.columns.3), along = simd_make_float3(own.columns.1)
                #expect(along.y > 0.9 && along.z < -0.2 && foot.z > 0.25 && foot.z < 0.8 && abs(foot.x - 0.5) < 0.15, "from \(foot), \(along)")
                #expect(foot.y + along.y * Spear.long > Float(built.carpentry.high) + 0.2, "its point is behind the roof")
            }
        }
    }

    /// **And their rod leans there as well**, between the spear and the spade: on the wood and not in it, and in neither of those two.
    @Test func aRodLeansBesideTheSpear() throws {
        let points = Rod.parts.flatMap(\.points), others = (spear: Spear.parts.flatMap(\.points), spade: Spade.parts.flatMap(\.points))
        for (i, terrain) in Self.grounds.enumerated() {
            for seed in 0..<4 {
                let built = try built(UInt64(i * 70 + seed), on: terrain), logs = built.parts.map { (load: $0.log.load, lie: $0.lie) }, there = built.carpentry.rod(on: logs)
                let corners = points.map { simd_make_float3(there * SIMD4($0, 1)) }, over = corners.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
                #expect(over.min()! > -0.03 && over.min()! < 0.004, "it is \(over.min()!) m over the ground")
                var wood = Float.infinity
                for corner in corners { for n in built.parts.indices { wood = min(wood, built.off(corner, n)) } }
                #expect(wood > -0.004 && wood < 0.025, "it is \(wood) m from the wood")
                let own: simd_float4x4 = built.carpentry.frame.inverse * there, foot = simd_make_float3(own.columns.3), along = simd_make_float3(own.columns.1)
                #expect(along.y > 0.9 && along.z < -0.2 && foot.z > 0.25 && foot.z < 0.8 && foot.x > 0.6, "from \(foot), \(along)")
                // From its middle line to every corner of the other two.
                let base = simd_make_float3(there.columns.3), up = simd_make_float3(there.columns.1)
                func off(_ shape: [SIMD3<Float>], _ lie: simd_float4x4) -> Float {
                    shape.map { point in
                        let from = simd_make_float3(lie * SIMD4(point, 1)) - base
                        return simd_length(from - up * min(max(simd_dot(from, up), 0), Rod.long))
                    }.min()!
                }
                let spear = off(others.spear, built.carpentry.spear(on: logs)), spade = off(others.spade, built.carpentry.spade())
                #expect(spear > 0.08 && spade > 0.08, "\(spear) m from their spear, \(spade) m from their spade")
            }
        }
    }

    /// **A spade stands in the ground beside it,** where they have pushed it in: the stone nearly all the way down, and the cord dry. It is out of the way of
    /// the roof, of their spear, and of whoever comes out between the posts.
    @Test func aSpadeStandsBesideIt() throws {
        let points = Spade.parts.flatMap(\.points), cord = Spade.parts[2].points
        for (i, terrain) in Self.grounds.enumerated() {
            for seed in 0..<3 {
                let built = try built(UInt64(i * 50 + seed), on: terrain), there = built.carpentry.spade(), spear = built.carpentry.spear(on: built.parts.map { (load: $0.log.load, lie: $0.lie) })
                func over(_ points: [SIMD3<Float>]) -> [Double] {
                    points.map { simd_make_float3(there * SIMD4($0, 1)) }.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
                }
                #expect(over(points).min()! < -0.12 && over(points).min()! > -0.22, "it is \(-over(points).min()!) m deep in the ground")
                #expect(over(cord).min()! > 0.01, "the cord is \(over(cord).min()!) m over it")
                let own: simd_float4x4 = built.carpentry.frame.inverse * there, up = -simd_make_float3(own.columns.1), end = simd_make_float3(own.columns.3), foot = simd_make_float3(own * SIMD4(Spade.edge, 1))
                #expect(up.y > 0.95 && up.y < 0.995, "it stands like \(up)")
                #expect(end.z > foot.z && foot.z > 0.2 && foot.z < 0.8, "it leans in under the roof, from \(foot) to \(end)")
                let corners = points.map { simd_make_float3(there * SIMD4($0, 1)) }, inside = points.map { simd_make_float3(own * SIMD4($0, 1)).x }
                #expect(inside.min()! > Float(Shelter.apart / 2 + Obstacles.body), "who comes out walks into it")
                var wood = Float.infinity, other = Float.infinity
                for corner in corners {
                    for n in built.parts.indices { wood = min(wood, built.off(corner, n)) }
                    for up in stride(from: Float(0), through: Spear.long, by: 0.1) { other = min(other, simd_distance(corner, simd_make_float3(spear * SIMD4(0, up, 0, 1)))) }
                }
                #expect(wood > 0.08 && other > 0.15, "\(wood) m from the wood, \(other) m from their spear")
            }
        }
    }

    /// The beam is level, lies on both of them, and is bent up and not down.
    @Test func theBeamLiesOnBothPosts() throws {
        for (i, terrain) in Self.grounds.enumerated() {
            let built = try built(UInt64(10 + i), on: terrain), left = built.middle(2, 0.6), right = built.middle(2, -0.6), load = built.parts[2].log.load
            for (n, spot) in [(0, left), (1, right)] {
                #expect(simd_distance(spot, SIMD3(n == 0 ? 0.6 : -0.6, Float(built.carpentry.high), 0)) < 0.03, "\(spot)")
                // The top of the post is in the wood of the beam: they have cut a seat for it.
                let top = built.bark(n).map(\.y).max()!, under = spot.y - load.at(0).thick
                #expect(top > under + 0.01 && top < spot.y, "the post ends \(top - under) m over the lower side of the beam")
            }
            #expect(built.middle(2, 0).y > (left.y + right.y) / 2 - 0.001)
        }
    }

    /// **Bark on bark.** Every log of the roof lies on the beam, and its lower end is on the ground.
    @Test(arguments: 0..<5) func everyLogOfTheRoofLiesOnTheBeamAndOnTheGround(ground: Int) throws {
        for seed in 0..<4 {
            let built = try built(UInt64(20 + ground * 10 + seed), on: Self.grounds[ground])
            #expect(built.roof.count >= 4)
            for n in built.parts.indices.dropFirst(3) {
                let off = built.off(n, 2)
                #expect(off > -0.03 && off < 0.06, "\(off) m from the beam")
                #expect(built.low(n) > -0.08 && built.low(n) < 0.04, "its foot is \(built.low(n)) m over the ground")
            }
        }
    }

    /// Side by side, and not through one another. Logs are not straight, so a little of that there is.
    @Test(arguments: 0..<5) func noneOfThemGoesThroughAnother(ground: Int) throws {
        for seed in 0..<4 {
            let built = try built(UInt64(20 + ground * 10 + seed), on: Self.grounds[ground])
            for n in built.parts.indices.dropFirst(4) { #expect(built.off(n, n - 1) > -0.11 && built.off(n, n - 1) < 0.08, "\(built.off(n, n - 1)) m from the next one") }
            for n in built.parts.indices.dropFirst(3) { for post in 0..<2 { #expect(built.off(n, post) > -0.03, "\(built.off(n, post)) m from a post") } }
        }
    }

    /// Which of its ends is up is up to whoever carried it: that one was behind them.
    @Test func theEndThatIsUpStaysUp() throws {
        let built = try built(3)
        for n in built.parts.indices where n != 2 {
            let lie = built.parts[n].lie
            // From the thicker end to the thinner one.
            #expect((lie.columns.0.y > 0) == built.parts[n].isThinUp)
        }
        let along = simd_make_float3(built.carpentry.frame.inverse * built.parts[2].lie.columns.0)
        #expect((along.x > 0) == built.parts[2].isThinUp)
        #expect(Set(built.parts.map(\.isThinUp)).count == 2, "they are all the same way round")
    }

    /// And none of them has become bigger or smaller, or its own mirror image.
    @Test func theyAreAsBigAsTheyWere() throws {
        for it in try built(5).parts {
            let own = simd_float3x3(simd_make_float3(it.lie.columns.0), simd_make_float3(it.lie.columns.1), simd_make_float3(it.lie.columns.2))
            #expect(abs(simd_length(own.columns.0) - it.log.size) < 1e-3 && abs(simd_length(own.columns.1) - it.log.size) < 1e-3 && abs(own.determinant - pow(it.log.size, 3)) < 0.02)
        }
    }
}
