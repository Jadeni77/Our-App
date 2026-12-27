import Foundation
import simd
import Testing
@testable import FarshoreKit

/// A tree on its way down, picture by picture.
struct FallTests {
    private static let frame = 1.0 / 60
    private static let sizes = [1.55, 2.0, 2.45]
    private let timber: Timber, island: Terrain, flat = Ground.flat()

    init() throws {
        let pack = try #require(MeshPack(in: .module))
        timber = try #require(Timber(pack))
        island = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
    }

    /// One picture of it.
    private struct Look { let lie: simd_float4x4, logs: [simd_float4x4], gone: Float, sunk: Float, events: [Fall.Event] }

    private func tree(_ size: Double, x: Double = 32, z: Double = 32, turn: Double = 0.7) -> IslandThing { IslandThing(kind: .tall, x: x, z: z, turn: turn, scale: size, variant: 0) }

    /// - Parameters:
    ///   - way: which way it goes over.
    ///   - struck: which way they were striking it.
    private func fall(_ tree: IslandThing, toward way: Double, struck: Double = 0, on terrain: Terrain) -> Fall {
        Fall(felled(tree, struck, on: terrain), of: timber, tree, toward: way, on: terrain)
    }
    private func felled(_ tree: IslandThing, _ struck: Double = 0, on terrain: Terrain) -> Timber.Felled {
        timber.fell([timber.wood], behind: notch(tree, struck, on: terrain), size: Float(tree.scale))
    }
    private func notch(_ tree: IslandThing, _ struck: Double, on terrain: Terrain) -> Timber.Notch {
        let own = struck - tree.turn
        return timber.notch(from: SIMD3(Float(sin(own)), 0, Float(cos(own))), at: 0.73 / Float(tree.scale) + 0.06, done: 1)
    }

    private func whole(_ fall: Fall, every seconds: Double = frame) -> [Look] {
        var fall = fall, looks = [Look(lie: fall.lie, logs: fall.logs, gone: fall.gone, sunk: fall.sunk, events: [])]
        while !fall.isOver, looks.count < 3000 {
            let events = fall.go(on: seconds)
            looks.append(Look(lie: fall.lie, logs: fall.logs, gone: fall.gone, sunk: fall.sunk, events: events))
        }
        return looks
    }

    /// Down the middle of the trunk, from where it broke, and how far the bark is from there: in the tree's own space.
    private func trunk(_ tree: IslandThing, _ struck: Double, on terrain: Terrain) -> [(at: SIMD3<Float>, thick: Float)] {
        stride(from: notch(tree, struck, on: terrain).tip.y + 0.08, through: 2.35, by: 0.05).map { (timber.middle(at: $0), timber.radius(at: $0)) }
    }
    private func at(_ point: SIMD3<Float>, _ lie: simd_float4x4) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(point, 1)) }
    private func ground(_ point: SIMD3<Float>, _ terrain: Terrain) -> Float { Float(terrain.height(atX: Double(point.x), z: Double(point.z))) }

    /// **It begins as it stood there**, or it would jump the moment that it breaks.
    @Test(arguments: sizes) func itBeginsWhereItStood(_ size: Double) {
        let tree = tree(size), fall = fall(tree, toward: 1, on: flat), stance = tree.stance(on: flat)
        for y in [0, 1, 2, 3.6] as [Float] { #expect(simd_distance(at(SIMD3(0, y, 0), fall.lie), at(SIMD3(0, y, 0), stance)) < 0.06, "\(y)") }
        #expect(fall.logs.isEmpty && fall.gone == 0)
    }

    /// **Slowly, and then faster and faster.** A tree does not drop.
    @Test(arguments: sizes) func itGoesOverSlowlyAndThenFast(_ size: Double) throws {
        let looks = whole(fall(tree(size), toward: 2, on: flat)), top = SIMD3<Float>(0, 3.6, 0)
        let touches = try #require(looks.firstIndex { $0.events.contains(.touches) }), lands = try #require(looks.firstIndex { $0.events.contains(.breaks) })
        let seconds = Double(touches) * Self.frame
        #expect(seconds > 2.2 && seconds < 4.2, "it is there after \(seconds) s")
        #expect(lands > touches && Double(lands - touches) * Self.frame < 1.1, "\(Double(lands - touches) * Self.frame) s from the first leaf to the trunk")
        let steps = zip(looks, looks.dropFirst()).prefix(touches).map { simd_distance(at(top, $0.lie), at(top, $1.lie)) / Float(Self.frame) }
        #expect(zip(steps, steps.dropFirst()).dropLast(2).allSatisfy { $1 > $0 - 0.02 }, "it slows down on its way")
        #expect(steps[20] < 0.7 && steps.last! > 6, "\(steps[20]) m/s to begin with, and \(steps.last!) at the end")
    }

    /// Where it is told to, and not where it is bent to.
    @Test(arguments: Array(stride(from: 0.0, to: 6.2, by: 0.8))) func itFallsWhereItIsToldTo(_ way: Double) {
        let tree = tree(2.19), looks = whole(fall(tree, toward: way, on: flat)), line = trunk(tree, 0, on: flat)
        let foot = SIMD2(Float(tree.x), Float(tree.z)), toward = SIMD2(Float(sin(way)), Float(cos(way)))
        let last = looks.last { $0.logs.isEmpty }!
        for (n, spot) in line.enumerated() where n > 8 {
            let there = at(spot.at, last.lie), off = SIMD2(there.x, there.z) - foot
            #expect(simd_dot(off, toward) > 0.6 * simd_length(off) && simd_dot(off, toward) > Float(n) * 0.05, "\(off), and it was to go \(toward)")
        }
    }

    /// **It lies on the ground and not in it**, up hill and down, and is off its stump.
    @Test(arguments: Array(stride(from: 0.0, to: 6.2, by: 1.1))) func itLiesOnTheGround(_ way: Double) {
        let slopes = [tree(2.19, x: 267.94, z: 264.1), tree(1.7, x: 300, z: 250), tree(2.4, x: 230, z: 330)]
        for (tree, terrain) in [(tree(2.0), flat)] + slopes.map({ ($0, island) }) {
            let looks = whole(fall(tree, toward: way, on: terrain)), line = trunk(tree, 0, on: terrain), size = Float(tree.scale)
            let last = looks.last { $0.logs.isEmpty }!, over = line.map { spot -> Float in
                let there = at(spot.at, last.lie)
                return there.y - spot.thick * size - ground(there, terrain)
            }
            #expect(over.min()! > -0.06 && over.min()! < 0.03, "\(tree.scale) toward \(way): \(over.min()!) m over the ground")
            let butt = at(line[0].at, last.lie), off = simd_distance(SIMD2(butt.x, butt.z), SIMD2(Float(tree.x), Float(tree.z)))
            #expect(off > 0.2 * size && off < 1.4, "its end is \(off) m from the middle of the stump")
        }
    }

    /// **Nothing jumps**: from one picture to the next no part of it goes farther than it can in that time.
    @Test(arguments: sizes, [0.4, 2.9]) func nothingJumps(_ size: Double, _ way: Double) {
        let tree = tree(size, x: 267.94, z: 264.1), looks = whole(fall(tree, toward: way, on: island))
        for y in [0.5, 1.4, 2.3] as [Float] {
            let spots = looks.map { at(timber.middle(at: y), $0.lie) }, steps = zip(spots, spots.dropFirst()).map { $1 - $0 }
            #expect(steps.allSatisfy { simd_length($0) < 0.30 }, "\(y): \(steps.map { simd_length($0) }.max()!) m in one picture")
            // Down on the ground it stops at once, and nowhere else.
            let starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, hard = starts.indices.filter { starts[$0] > 0.03 }
            #expect(hard.allSatisfy { n in looks[max(n - 1, 0)...min(n + 3, looks.count - 1)].contains { !$0.events.isEmpty } }, "\(y): a start of \(starts.max()!) m in picture \(hard)")
        }
        // The logs begin where they were in the tree.
        let first = looks.firstIndex { !$0.logs.isEmpty }!, logs = felled(tree, on: island).logs
        #expect(looks[first].logs.count == logs.count)
        for (log, lie) in zip(logs, looks[first].logs) {
            #expect(simd_distance(at(.zero, lie), at(.zero, looks[first].lie * log.lie)) < 0.03)
        }
        for n in logs.indices {
            for x in [-0.5, 0.5] as [Float] {
                let spots = looks[first...].map { at(SIMD3(x * logs[n].long, 0, 0), $0.logs[n]) }
                #expect(zip(spots, spots.dropFirst()).allSatisfy { simd_distance($0, $1) < 0.16 }, "log \(n)")
            }
        }
    }

    /// **Its logs lie there afterwards**: on the ground with both ends, beside each other and beside the stump.
    @Test(arguments: Array(stride(from: 0.3, to: 6.2, by: 1.5))) func itsLogsLieOnTheGround(_ way: Double) {
        let slopes = [tree(2.19, x: 267.94, z: 264.1), tree(1.7, x: 300, z: 250), tree(2.4, x: 230, z: 330)]
        for (tree, terrain) in [(tree(2.0), flat)] + slopes.map({ ($0, island) }) {
            let looks = whole(fall(tree, toward: way, on: terrain)), logs = felled(tree, on: terrain).logs, size = Float(tree.scale)
            for (n, (log, lie)) in zip(logs, looks.last!.logs).enumerated() {
                #expect(abs(simd_length(simd_make_float3(lie.columns.0)) - size) < 0.001, "it is as big as it was")
                let points = log.wood.points.map { at($0, lie) }, over = points.map { $0.y - ground($0, terrain) }
                #expect(over.min()! > -0.05 && over.min()! < 0.01, "log \(n): \(over.min()!) m over the ground")
                let ends = [zip(log.wood.points, over).filter { $0.0.x < -0.25 * log.long }.map(\.1).min()!, zip(log.wood.points, over).filter { $0.0.x > 0.25 * log.long }.map(\.1).min()!]
                // It is bent, so it does not lie on all of its length, and on a hump even less.
                #expect(ends.max()! < (tree.x == 32 ? 0.065 : 0.08), "log \(n): its ends are \(ends) m over the ground")
                #expect(points.allSatisfy { hypot($0.x - Float(tree.x), $0.z - Float(tree.z)) > 0.05 * size }, "log \(n) is in the stump")
                // Whoever is to pick it up finds it as long as it is, and as it is written down.
                let place = Fall.place(of: lie), again = log.rest(place, size: size, on: terrain)
                for corner in [SIMD3<Float>(0.4, 0, 0), SIMD3(-0.4, 0.05, 0), SIMD3(0, 0, 0.05)] { #expect(simd_distance(at(corner, again), at(corner, lie)) < 0.01, "log \(n) lies otherwise when it is loaded") }
            }
            // One after the other in a line, and not in each other.
            let middles = looks.last!.logs.map { at(.zero, $0) }
            for ((a, b), (one, two)) in zip(zip(middles, middles.dropFirst()), zip(logs, logs.dropFirst())) { #expect(simd_distance(a, b) > (one.long + two.long) / 2 * size * 0.96, "\(simd_distance(a, b)) m apart") }
        }
    }

    /// Everything there is to hear of it, once each, and in that order, however slow the phone is.
    @Test(arguments: [1.0 / 120, 1.0 / 60, 0.1]) func everythingIsHeardOnce(every seconds: Double) {
        let looks = whole(fall(tree(2.19), toward: 1.2, on: flat), every: seconds), events = looks.flatMap(\.events)
        #expect(events.filter { $0 != .cracks && $0 != .thuds } == [.rushes, .touches, .lands, .breaks, .settles], "\(events)")
        #expect(events.filter { $0 == .cracks }.count == 3 && events.filter { $0 == .thuds }.count == 3, "\(events)")
        #expect(events.firstIndex(of: .cracks)! < events.firstIndex(of: .touches)! && events.last == .settles)
        #expect(looks.last!.gone == 1 && Double(looks.count) * seconds < 7.5, "\(Double(looks.count) * seconds) s")
        // The leaves go once they are on the ground, and not before.
        let touches = looks.firstIndex { $0.events.contains(.touches) }!
        #expect(looks[..<touches].allSatisfy { $0.gone == 0 } && zip(looks, looks.dropFirst()).allSatisfy { $1.gone >= $0.gone })
    }

    /// **Its logs come down like anything else that falls.** They have hardly half a metre to go.
    @Test(arguments: sizes) func itsLogsFallLikeLogs(_ size: Double) throws {
        let looks = whole(fall(tree(size), toward: 1.2, on: flat), every: 1.0 / 120), breaks = try #require(looks.firstIndex { $0.events.contains(.breaks) })
        let far = zip(looks[breaks].logs, looks.last!.logs).map { Double(max($0.columns.3.y - $1.columns.3.y, 0)) }
        let long = far.map { max((2 * $0 / 9.8).squareRoot(), 0.12) }.sorted()
        let took = looks.indices.flatMap { i in looks[i].events.filter { $0 == .thuds }.map { _ in Double(i - breaks) / 120 } }
        #expect(took.count == long.count && zip(took, long).allSatisfy { abs($0 - $1) < 0.03 }, "\(far) m in \(took) s and not in \(long) s")
    }

    /// **Its leaves are heard before they are down**, as long before as they are in the recording, however tall
    /// it is.
    @Test(arguments: sizes) func itsLeavesAreHeardComing(_ size: Double) throws {
        let looks = whole(fall(tree(size), toward: 1.2, on: flat), every: 1.0 / 120)
        let rushes = try #require(looks.firstIndex { $0.events.contains(.rushes) }), touches = try #require(looks.firstIndex { $0.events.contains(.touches) })
        #expect(abs(Double(touches - rushes) / 120 - 0.55) < 0.02, "\(Double(touches - rushes) / 120) s")
    }

    /// **What is left of its crown goes down to the ground.** Its branches held it up, and the last leaves
    /// would hang in the air without them.
    @Test(arguments: sizes) func itsCrownGoesDown(_ size: Double) throws {
        let looks = whole(fall(tree(size), toward: 1.2, on: flat)), breaks = try #require(looks.firstIndex { $0.events.contains(.breaks) })
        #expect(looks[..<breaks].allSatisfy { $0.sunk == 0 } && looks[breaks].sunk < 0.01, "the trunk is a part of it still, and would go down with it")
        #expect(zip(looks, looks.dropFirst()).allSatisfy { $1.sunk >= $0.sunk && $1.sunk - $0.sunk < 0.03 })
        #expect(looks.filter { $0.gone > 0.85 }.allSatisfy { $0.sunk > 0.8 } && looks.last!.sunk == 1)
    }
}
