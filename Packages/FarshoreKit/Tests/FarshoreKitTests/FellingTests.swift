import Foundation
import simd
import Testing
@testable import FarshoreKit

/// A tree that somebody has put an axe to, and what there is of it after every stroke.
struct FellingTests {
    private let timber: Timber, island: Terrain
    init() throws {
        let pack = try #require(MeshPack(in: .module))
        timber = try #require(Timber(pack))
        island = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
    }

    private func tree(_ size: Double = 2.19, turn: Double = 0.7) -> Tree { Tree(name: 5, thing: IslandThing(kind: .tall, x: 32, z: 32, turn: turn, scale: size, variant: 0)) }
    private func felling(_ size: Double = 2.19, turn: Double = 0.7) -> Felling { Felling(tree(size, turn: turn), timber, on: Ground.flat()) }

    /// How much wood there is, in the tree's own size.
    private func room(_ parts: [MeshPack.Mesh]) -> Float {
        parts.reduce(0) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count, by: 3).reduce(Float(0)) { all, i in
                let t = mesh.indices[i..<(i + 3)].map { mesh.points[Int($0)] }
                return all + simd_dot(t[0], simd_cross(t[1], t[2])) / 6
            }
        }
    }
    private func heading(_ way: SIMD3<Float>) -> Double { Double(atan2(way.x, way.z)) }
    private func apart(_ a: Double, _ b: Double) -> Double { abs((a - b + 3 * .pi).truncatingRemainder(dividingBy: 2 * .pi) - .pi) }

    /// **Every stroke goes into the notch that is there**, on the side that it comes from, and that gets
    /// deeper. After as many as it takes, it is through.
    @Test(arguments: [0.0, 1.3, -2.4], [1.55, 2.45]) func everyStrokeMakesItDeeper(from way: Double, _ size: Double) {
        var felling = felling(size), last: SIMD3<Float>?, left = room([timber.wood]), high = -Float.infinity
        #expect(felling.many == FellingRules.strokes(for: size) && felling.notch == nil)
        for n in 1...felling.many {
            #expect(!felling.isThrough)
            let edge = felling.edge(from: way, standing: 50)
            #expect(simd_distance(edge.last, last ?? edge.next) < 1e-5, "stroke \(n) does not begin where the last one ended")
            // On that side of the trunk, at the bark, and as high as somebody strikes.
            let off = SIMD2(Double(edge.next.x), Double(edge.next.z)) - felling.spot, out = simd_length(off)
            #expect(out < felling.thick && out > felling.thick - 0.07 && apart(atan2(-off.x, -off.y), way) < 0.35, "stroke \(n) goes in \(off) from the middle, and it is \(felling.thick) thick")
            #expect(edge.next.y - 50 > 0.70 && edge.next.y - 50 < 1.02 && edge.next.y > high, "stroke \(n) goes in at \(edge.next.y - 50)")
            (last, high) = (edge.next, edge.next.y)
            felling.strike(from: way, standing: 50)
            #expect(felling.strokes == n && apart(heading(felling.notch!.way) + 0.7, way) < 1e-4)
            let now = room(felling.wood)
            #expect(now < left, "stroke \(n) has taken nothing out of it")
            left = now
        }
        #expect(felling.isThrough)
        #expect(simd_distance(felling.spot, SIMD2(32, 32)) < 0.12 * size && abs(felling.thick / size - 0.078) < 0.006, "\(felling.spot), \(felling.thick)")
    }

    /// Up hill and down hill of it they strike as high as they can, and not at their knees. Only the
    /// tree has an end.
    @Test(arguments: [-0.6, -0.3, 0, 0.3, 0.5, 0.9]) func theyStrikeAsHighAsTheyReach(_ up: Double) {
        let felling = felling(), edge = felling.edge(from: 0.4, standing: 50 + up).next
        let above = Double(edge.y) - 50
        if up > -0.3, up < 0.5 { #expect(abs(above - up - 0.77) < 0.07, "\(above - up) m over their feet") }
        #expect(above > 0.40 && above < 1.4, "\(above) m up the tree")
    }

    /// **From another side it is another notch**, and the strokes count all the same. From nearly the same
    /// side it is not.
    @Test func fromAnotherSideItIsAnotherNotch() {
        var felling = felling()
        for _ in 0..<3 { felling.strike(from: 0.2, standing: 50) }
        let one = room(felling.wood), again = felling.edge(from: 0.45, standing: 50), first = felling.notch!
        #expect(simd_distance(again.next, felling.edge(from: 0.2, standing: 50).next) < 1e-5)
        let other = felling.edge(from: 2.9, standing: 50)
        #expect(other.last == other.next && simd_distance(other.next, again.next) > 0.15)
        for _ in 0..<2 { felling.strike(from: 2.9, standing: 50) }
        #expect(felling.strokes == 5 && simd_dot(felling.notch!.way, first.way) < -0.8 && felling.notch!.depth < first.depth)
        #expect(room(felling.wood) < one, "the second one has taken nothing out of it")
        // And the first one is there still.
        var alone = self.felling()
        for _ in 0..<2 { alone.strike(from: 2.9, standing: 50) }
        #expect(room(felling.wood) < room(alone.wood) - (room([timber.wood]) - one) * 0.9)
        for _ in 0..<(felling.many - 5) { felling.strike(from: 2.9, standing: 50) }
        let felled = timber.fell(felling.wood, behind: felling.notch!, size: 2.19)
        #expect(felling.isThrough && felled.logs.count == 3 && room([felled.stump]) > 0)
    }

    /// **Whoever goes back to where they began goes on there**, in the notch that they left, and it breaks behind the
    /// one that they struck last.
    @Test func goingBackTheyGoOnInTheFirstNotch() throws {
        var felling = felling(), alone = self.felling()
        for _ in 0..<3 {
            felling.strike(from: 0.2, standing: 50)
            alone.strike(from: 0.2, standing: 50)
        }
        let one = felling.notch!
        for _ in 0..<2 { felling.strike(from: 2.9, standing: 50) }
        let both = room(felling.wood), far = room(alone.wood) - both, next = felling.edge(from: 0.3, standing: 50), same = alone.edge(from: 0.3, standing: 50)
        #expect(simd_distance(next.last, same.last) < 1e-5 && simd_distance(next.next, same.next) < 1e-5, "\(next) and not \(same)")
        felling.strike(from: 0.3, standing: 50)
        #expect(felling.strokes == 6 && felling.notch!.depth > one.depth && simd_dot(felling.notch!.way, one.way) > 0.999)
        #expect(room(felling.wood) < both, "it takes nothing out of it")
        // What they did on the far side is still there.
        alone.strike(from: 0.3, standing: 50)
        #expect(far > 0 && abs(room(alone.wood) - room(felling.wood) - far) < far * 0.2, "\(room(alone.wood)) without it, \(room(felling.wood)), and it was \(far)")
        let mark = try #require(felling.mark), way = atan2(32 - mark.x, 32 - mark.y)
        #expect(apart(way, 0.2) < 0.01, "it breaks behind the notch at \(way)")
        while !felling.isThrough { felling.strike(from: 0.3, standing: 50) }
        #expect(try #require(felling.felled).logs.count >= 2)
    }

    /// **Two numbers are enough to have it again**, and the stump is the same one tomorrow.
    @Test(arguments: [0.0, 1.9, -1.2, 3.0], [-0.35, 0, 0.4]) func whatIsWrittenDownOfItIsEnough(from way: Double, _ up: Double) throws {
        let there = Tree(name: 9, thing: IslandThing(kind: .tall, x: 267.94, z: 264.1, turn: 2.2, scale: 1.8, variant: 0))
        var felling = Felling(there, timber, on: island)
        let ground = island.height(atX: there.thing.x, z: there.thing.z) + up
        for _ in 0..<felling.many { felling.strike(from: way, standing: ground) }
        let notch = try #require(felling.notch), mark = try #require(felling.mark), again = Felling.notch(at: mark, in: there.thing, timber)
        #expect(simd_distance(again.tip, notch.tip) < 1e-3 && simd_distance(again.way, notch.way) < 1e-3 && abs(again.depth - notch.depth) < 1e-3, "\(again.tip), and it was at \(notch.tip)")
        #expect(simd_distance(mark, SIMD2(there.thing.x, there.thing.z)) < 1.3, "it is written down as being somewhere else")
    }
}
