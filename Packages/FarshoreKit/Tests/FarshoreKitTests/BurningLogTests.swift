import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What becomes of a log on a fire: it lies there for everybody to see, burns through in the middle, and is gone in the end.
///
/// How it gets there is in `HaulingTests` and `LogsTests`.
@MainActor
struct BurningLogTests {
    private typealias Half = BurningLog.Half

    // MARK: - One half of it

    /// The stone that it lies on, and how fast time goes by here.
    private static let stone = SIMD2<Float>(0.6, 0.24), rate = 30.0

    /// All that there is to see of one half until there is nothing left of it.
    private func burnt(long: Float = 0.82, thick: Float = 0.13, slid: Float = 0) -> [Half] {
        var half = Half(long: long, thick: thick, on: Self.stone, high: Self.stone.y + thick, slid: slid), all = [half]
        for n in 1...Int(LogRules.seconds * Self.rate) {
            half.burn(to: Float(Double(n) / Self.rate / LogRules.seconds))
            half.go(Float(1 / Self.rate))
            all.append(half)
        }
        return all
    }

    /// **It is the middle of it that burns, where the fire is**, and it is through long before it is gone. Farther out it is
    /// nearly as thick as ever until then.
    @Test func itBurnsThroughInTheMiddle() throws {
        let all = burnt(), first = all[0], through = try #require(all.firstIndex { $0.end > 0 })
        #expect(first.left(at: 0) == 1 && first.left(at: 0.8) == 1)
        #expect((0.2...0.4).contains(Double(through) / Double(all.count)), "through after \(through) of \(all.count)")
        let soon = all[through / 2]
        #expect(soon.left(at: 0) < 0.8 && soon.left(at: 0) > 0.2 && soon.left(at: 0.6) > 0.9, "\(soon.left(at: 0)), and \(soon.left(at: 0.6)) at the stones")
        #expect(all[through].left(at: 0) < 0.01 && all[through].left(at: 0.6) > 0.85)
        #expect(all[all.count - 1].left(at: 0.82) < 0.001)
        // And nothing of it grows again.
        #expect(zip(all, all.dropFirst()).allSatisfy { a, b in [0, 0.2, 0.4, 0.6, 0.8].allSatisfy { b.left(at: $0) <= a.left(at: $0) } })
    }

    /// **Once it is through its thin ends come down into the coals**, and they stay there as it burns on: it slides in after them.
    @Test(arguments: [Float(0.1), 0.13, 0.185]) func onceThroughItLeansIntoTheCoals(_ thick: Float) throws {
        let all = burnt(thick: thick), through = try #require(all.firstIndex { $0.end > 0 }), lies = try #require(all.lastIndex { $0.lean > 0 })
        #expect(all[..<through].allSatisfy { $0.lean == 0 && $0.slid == 0 && abs($0.high - Self.stone.y - thick * $0.left(at: 0.6)) < 0.002 })
        let from = through + Int(Self.rate)
        for half in all[from..<(lies - Int(Self.rate))] {
            let tip = half.spot(half.end)
            #expect(tip.y > 0.03 && tip.y < 0.16 && tip.x > -0.02 && tip.x < 0.14, "after \(half.gone) of it its thin end is at \(tip)")
        }
        #expect(Double(lies - from) / Double(all.count) > 0.1)
    }

    /// Too short for the stones, it is in the coals altogether.
    @Test func inTheEndItIsInTheCoals() throws {
        let all = burnt(), last = all[all.count * 9 / 10]
        #expect(last.lean == 0 && last.high < Self.stone.y && last.high > 0.05, "\(last)")
        let ends = [last.end, last.long].map(last.spot)
        #expect(ends[0].x < 0.1 && ends[1].x < Self.stone.x && ends[1].x > ends[0].x, "it goes from \(ends[0]) to \(ends[1])")
    }

    /// Whatever falls takes its time over it, and nothing of it is somewhere else all at once. Nor if the middle of it was not over
    /// the middle of the fire.
    @Test(arguments: [Float(0), -0.11, 0.11]) func nothingOfItJumps(slid: Float) {
        let all = burnt(slid: slid)
        for (a, b) in zip(all, all.dropFirst()) {
            let fast = [0.4, 0.8].map { simd_distance(a.spot($0), b.spot($0)) * Float(Self.rate) }.max()!
            #expect(fast < 2.2 && b.slid >= a.slid && (b.slid - a.slid) * Float(Self.rate) < 0.5 && b.high <= a.high, "\(fast) m/s with \(b.gone) of it burnt")
        }
    }

    /// **Whoever takes a fire apart has it gone in a moment**, and even then what is left of it slides in and is not there at once.
    @Test func takenApartItSlidesIn() throws {
        var half = Half(long: 0.82, thick: 0.13, on: Self.stone, high: Self.stone.y + 0.13), before = half
        half.burn(to: 0.7)
        for n in 0..<120 {
            half.go(Float(1 / Self.rate))
            #expect((half.slid - before.slid) * Float(Self.rate) < 0.5, "\(half.slid - before.slid) m in picture \(n)")
            before = half
        }
        #expect(half.slid > 0.2, "it has slid in by \(half.slid) m")
    }

    /// The picture of it is made on the graphics chip, and that knows what this does.
    @Test func thePictureOfItIsAsThinAsItIs() throws {
        let spots = stride(from: Float(0), through: 1, by: 0.05).flatMap { far in stride(from: Float(0), through: 1, by: 0.05).map { SIMD2(far, $0) } }
        let drawn = try answers(to: "fsEaten(spot.x, 0.82, spot.y)", at: spots, from: Shaders.eaten)
        for (spot, left) in zip(spots, drawn) {
            var half = Half(long: 0.82, thick: 0.13, on: Self.stone, high: 0.37)
            half.burn(to: spot.y)
            #expect(abs(half.left(at: spot.x) - left) < 0.001, "at \(spot) it is \(left), and not \(half.left(at: spot.x))")
        }
    }

    // MARK: - What it is made of

    /// **Its two halves are all of it**, with corners enough along them to get thinner little by little.
    @Test func itsHalvesAreAllOfIt() throws {
        let log = try Yard.log(1.97, at: 0, 0), halves = log.wood.halves(size: log.size, tint: 0.3)
        func area(_ points: [SIMD3<Float>], _ indices: [Int]) -> Float {
            stride(from: 0, to: indices.count, by: 3).reduce(0) { $0 + simd_length(simd_cross(points[indices[$1 + 1]] - points[indices[$1]], points[indices[$1 + 2]] - points[indices[$1]])) / 2 }
        }
        let whole = area(log.wood.wood.points, log.wood.wood.indices.map(Int.init))
        var all: Float = 0
        for (half, side) in zip(halves, [Float(-1), 1]) {
            let points = half.sources(for: .vertex)[0].places, uvs = half.sources(for: .texcoord), corners = try indices(of: half)
            all += area(points, corners)
            #expect(points.allSatisfy { $0.x * side > -0.0001 } && uvs.count == 3)
            #expect(uvs[2].pairs.allSatisfy { abs($0.x - log.wood.long / 2) < 1e-5 } && uvs[1].pairs.allSatisfy { $0.y == 0.3 })
            let edges = stride(from: 0, to: corners.count, by: 3).map { i in (0..<3).map { points[corners[i + $0]].x } }.map { $0.max()! - $0.min()! }
            #expect(edges.max()! * log.size < 0.08, "\(edges.max()! * log.size) m from one corner to the next")
        }
        #expect(abs(all - whole) < whole * 0.001, "\(all) of \(whole)")
    }

    private func indices(of shape: SCNGeometry) throws -> [Int] {
        let element = try #require(shape.elements.first), size = element.bytesPerIndex, data = element.data
        return data.withUnsafeBytes { raw in
            (0..<element.primitiveCount * 3).map { size == 2 ? Int(raw.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) : Int(raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) }
        }
    }

    // MARK: - On a fire

    /// A fire, and what somebody has thrown onto it.
    @MainActor private final class Hearthside {
        static let props = Props(terrain: Ground.flat(), in: .module)
        let kit: FireKit, fires: PlacementNodes, fire = FirePosition(id: UUID(), x: 20, z: 20)
        /// Seconds until it is out.
        var left: Double
        private var time = 10.0

        init(left: Double) throws {
            kit = FireKit(props: try #require(Self.props))
            (fires, self.left) = (PlacementNodes(on: Ground.flat(), kit: kit), left)
            stand()
            go(4, burning: false)
        }

        private func stand() { fires.reconcile([(id: fire.id, kind: .campfire, x: fire.x, z: fire.z)]) }

        /// - Parameter haste: how many seconds of it go by in one, for somebody who sleeps next to it.
        func go(_ seconds: Double, step: Double = 1.0 / 30, burning: Bool = true, share: Double? = nil, haste: Double = 1, until isSo: () -> Bool = { false }) {
            for _ in 0..<max(Int((seconds / step).rounded()), 1) {
                time += step
                if burning { left = max(left - step * haste, 0) }
                let work = share.map { PlacementNodes.Work(fire: fire.id, share: $0, from: SIMD2(20, 18.7), palms: [.zero, .zero]) }
                fires.burn([Hearth(fire, left: left)], work: work, seconds: time, dt: step, spent: step * haste, eye: .zero, sky: SkyState(timeOfDay: 0.9))
                if isSo() { return }
            }
        }

        /// Another log on it, with its thinner end that way. It lies there now.
        @discardableResult
        func add(_ size: Double = 1.97, along angle: Float = 0.3) throws -> Logs.Log {
            var log = try Yard.log(size, at: 24, 24, yaw: 1)
            log.lie = try #require(fires.lie(of: log, on: fire.id, along: SIMD3(cos(angle), 0, sin(angle))))
            fires.burn(log, on: fire.id)
            left += LogRules.seconds
            return log
        }

        /// It is taken apart, as far as the rules go.
        func strike() { fires.reconcile([]) }

        private func drawn(_ material: SCNMaterial?) -> [SCNNode] { fires.childNodes { node, _ in !node.isHidden && node.geometry?.firstMaterial === material } }
        /// The halves of all logs on it.
        var halves: [SCNNode] { drawn(kit.log) }
        var stones: [SCNNode] { drawn(kit.ring?.firstMaterial) }
        /// How much of each half has burnt.
        var gone: [Float] { halves.map { (simd_length($0.simdWorldTransform.columns.2) / simd_length($0.simdWorldTransform.columns.0) - 1) * 50 } }
        /// How high its own wood is, of how high it ever is.
        var pile: Float { drawn(kit.logs?.firstMaterial).first?.simdScale.y ?? 0 }
        /// Every corner of the ring, in the world.
        var ring: [SIMD3<Float>] { stones.flatMap { stone in stone.geometry!.sources(for: .vertex)[0].places.map { stone.simdConvertPosition($0, to: nil) } } }
    }

    /// Down the middle of it as it lies there, and how far the bark is from there.
    private func line(_ log: Logs.Log) -> [(at: SIMD3<Float>, thick: Float)] { log.load.line.map { (simd_make_float3(log.lie * SIMD4($0.at, 1)), $0.thick * log.size) } }

    /// How far a spot is off its bark: less than nothing is in it.
    private func off(_ spot: SIMD3<Float>, _ line: [(at: SIMD3<Float>, thick: Float)]) -> Float {
        zip(line, line.dropFirst()).map { a, b in
            let way = b.at - a.at, t = min(max(simd_dot(spot - a.at, way) / simd_length_squared(way), 0), 1)
            return simd_distance(spot, a.at + way * t) - simd_mix(a.thick, b.thick, t)
        }.min()!
    }

    /// **It lies across the fire, on the stones to either side of it**, the way that it was thrown and with the side of it up that
    /// was up.
    @Test(arguments: Yard.sizes, [Float(0), 1.1, 2.3, 4]) func itLiesOnTheStones(_ size: Double, _ angle: Float) throws {
        let hearth = try Hearthside(left: 0), log = try hearth.add(size, along: angle), line = self.line(log), way: SIMD3<Float> = simd_normalize(line.last!.at - line.first!.at)
        #expect(abs(way.y) < 0.15 && simd_dot(way, SIMD3(cos(angle), 0, sin(angle))) > 0.98, "it goes \(way)")
        let middle = (line.first!.at + line.last!.at) / 2
        #expect(hypot(middle.x - 20, middle.z - 20) < 0.08, "the middle of it is at \(middle)")
        for side in [Float(-1), 1] {
            let beside = hearth.ring.filter { simd_dot($0 - middle, way) * side > 0.3 }, near = try #require(beside.map { off($0, line) }.min())
            #expect(near > -0.035 && near < 0.035, "it is \(near) m off the stones")
        }
        let was = try Yard.log(size, at: 24, 24, yaw: 1).lie
        #expect(abs(simd_normalize(simd_make_float3(log.lie.columns.1)).y - simd_normalize(simd_make_float3(was.columns.1)).y) < 0.05)
    }

    /// It is there in the very picture in which the one that was in the air is not there any more, and where that was.
    @Test func itIsWhereItLanded() throws {
        let hearth = try Hearthside(left: 300), log = try hearth.add()
        hearth.go(1.0 / 30)
        #expect(hearth.halves.count == 2)
        for half in hearth.halves {
            for spot in [SIMD3<Float>(0, 0, 0), SIMD3(0.3, 0, 0), SIMD3(0, 0.05, 0.05)] {
                let there = half.simdConvertPosition(spot, to: nil), landed = simd_make_float3(log.lie * SIMD4(spot, 1))
                #expect(simd_distance(there, landed) < 0.006, "\(there), and it landed at \(landed)")
            }
        }
    }

    /// **Held up in the middle it comes down on its heavier end**, and does not hang in the air there: on the wood of a fire that
    /// has only just been laid, and on another log.
    @Test(arguments: [0, 1]) func heldUpItLeansOnItsHeavierEnd(under others: Int) throws {
        let hearth = try Hearthside(left: 300)
        for _ in 0..<others { try hearth.add(2.45, along: 2) }
        let log = try hearth.add(1.55), line = self.line(log), way: SIMD3<Float> = simd_normalize(line.last!.at - line.first!.at)
        #expect(way.y > (others == 0 ? 0.03 : 0.15) && way.y < 0.6, "its thinner end is up by \(way.y)")
        func near(_ side: Float) -> Float { hearth.ring.filter { simd_dot($0 - SIMD3(20, $0.y, 20), way) * side > 0.3 }.map { off($0, line) }.min()! }
        #expect(abs(near(-1)) < 0.035 && near(1) > 0.05, "\(near(-1)) m off the stone at its heavier end, \(near(1)) m at the other")
        // That end is on the stone and not only up to it, and the middle of the log not far from the fire.
        let middle = log.lie.columns.3, end = hearth.ring.filter { off($0, line) < 0.035 }.map { simd_dot($0 - line.first!.at, way) }.max() ?? 0
        #expect(end > 0.03 && hypot(middle.x - 20, middle.z - 20) < 0.22, "\(end) m of it are beyond the stone, and it lies \(hypot(middle.x - 20, middle.z - 20)) m off the middle")
    }

    /// As long as it is in one piece it stays in one, whatever burns away under it, and comes down with that: its thinner end too.
    @Test func itStaysInOnePieceUntilItIsThrough() throws {
        let hearth = try Hearthside(left: 300)
        try hearth.add(2.45, along: 2)
        hearth.go(60, step: 0.25)
        let log = try hearth.add(1.55), upper = Array(hearth.halves.suffix(2))
        /// How far its thinner end is up.
        func rise() -> Float { simd_normalize(simd_make_float3(upper[1].simdWorldTransform.columns.0)).y }
        hearth.go(0.25, step: 0.25)
        let up = rise()
        var lowest = Float.infinity, widest: Float = 0
        for _ in 0..<160 {
            hearth.go(0.5, step: 0.25)
            let middles = upper.map { $0.simdConvertPosition(.zero, to: nil) }
            widest = max(widest, simd_distance(middles[0], middles[1]))
            lowest = min(lowest, middles[0].y)
        }
        #expect(widest < 0.012, "there are \(widest) m between its halves")
        #expect(lowest < log.lie.columns.3.y - 0.05, "it has not come down at all")
        #expect(up > 0.1 && rise() < up * 0.7, "its thinner end was up by \(up), and is by \(rise())")
    }

    /// **The next one lies across it**, on top of it, and not inside it: however they are thrown.
    @Test func theNextOneLiesAcrossIt() throws {
        let hearth = try Hearthside(left: 0)
        var lines: [[(at: SIMD3<Float>, thick: Float)]] = []
        for angle: Float in [0.3, 0.35, 0.3 + .pi] {
            lines.append(line(try hearth.add(1.55, along: angle)))
            hearth.go(1)
        }
        for i in 0..<3 {
            for j in 0..<i {
                let one = lines[i], other = lines[j]
                let way: SIMD3<Float> = simd_normalize(one.last!.at - one.first!.at), across: SIMD3<Float> = simd_normalize(other.last!.at - other.first!.at)
                #expect(abs(simd_dot(way, across)) < 0.83, "\(i) and \(j) lie the same way")
                let room: [Float] = one.map { spot -> Float in off(spot.at, other) - spot.thick }, near = room.min()!
                #expect(near > -0.06, "\(i) is \(-near) m in \(j)")
            }
        }
        #expect(hearth.halves.count == 6)
    }

    /// **It burns before the wood under it**, which lasts as long as the fire does, and when it has burnt it is gone.
    @Test func itBurnsBeforeTheWoodUnderIt() throws {
        let hearth = try Hearthside(left: 300), pile = hearth.pile
        try hearth.add()
        hearth.go(LogRules.seconds - 5, step: 0.25)
        #expect(hearth.halves.count == 2 && abs(hearth.pile - pile) < 0.01, "\(hearth.pile), and it was \(pile)")
        hearth.go(6, step: 0.25)
        #expect(hearth.halves.isEmpty && abs(hearth.left - 299) < 0.5)
        hearth.go(200, step: 0.25)
        #expect(hearth.pile < pile - 0.05)
    }

    /// Two of them burn at the same time, and last as long as two.
    @Test func twoOfThemLastTwiceAsLong() throws {
        let hearth = try Hearthside(left: 100)
        try hearth.add()
        hearth.go(100, step: 0.25)
        try hearth.add()
        hearth.go(500, step: 0.25)
        #expect(hearth.halves.count == 4)
        hearth.go(100, step: 0.25)
        #expect(hearth.halves.count == 2)
        hearth.go(51, step: 0.25)
        #expect(hearth.halves.isEmpty && abs(hearth.left - 99) < 1)
    }

    /// **For whoever sleeps next to it a night is as long as any.** As much of it has burnt by the morning as if they had sat through that, and none of the
    /// wood under it.
    @Test func itBurnsWhileSomebodySleeps() throws {
        func after(haste: Double) throws -> (gone: Float, pile: Float, left: Double) {
            let hearth = try Hearthside(left: 300)
            try hearth.add()
            hearth.go(300 / haste, step: haste == 1 ? 0.25 : 1.0 / 30, haste: haste)
            hearth.go(2)
            return (try #require(hearth.gone.max(), "there is nothing left of it"), hearth.pile, hearth.left)
        }
        let awake = try after(haste: 1), asleep = try after(haste: 40)
        #expect(abs(asleep.left - awake.left) < 2 && awake.gone > 0.75, "\(awake), \(asleep)")
        #expect(abs(asleep.gone - awake.gone) < 0.02 && abs(asleep.pile - awake.pile) < 0.01, "\(asleep), and awake it is \(awake)")
    }

    /// On ashes it burns all by itself: they are no wood again because of it. And as long as it burns it glows.
    @Test func onAshesItBurnsByItself() throws {
        let hearth = try Hearthside(left: 0), ashes = hearth.pile
        func hot() throws -> Float { let half = try #require(hearth.halves.first); return (simd_length(half.simdWorldTransform.columns.1) / simd_length(half.simdWorldTransform.columns.0) - 1) * 50 }
        try hearth.add()
        hearth.go(5)
        #expect(abs(hearth.pile - ashes) < 0.01 && abs(ashes - CampfireNode.ashes) < 0.01)
        #expect(try abs(hot() - 1) < 0.02)
        hearth.left = 0
        hearth.go(3, burning: false)
        #expect(try abs(hot()) < 0.02)
    }

    /// Whoever takes the fire apart begins with it, and it is gone before the first of the stones.
    @Test func whoeverTakesItApartBeginsWithIt() throws {
        let hearth = try Hearthside(left: 300)
        try hearth.add()
        hearth.go(1)
        hearth.left = 0
        #expect(hearth.halves.count == 2)
        var last = 0, count = 0
        let pictures = Int(Laying.seconds * 30)
        for n in 0..<pictures {
            hearth.go(1.0 / 30, share: 1 - Double(n) / Double(pictures))
            if !hearth.halves.isEmpty { last = n } else if count == 0 { count = hearth.stones.count }
        }
        #expect(count == 12 && last > 20, "\(count) stones are there when it is gone, after \(last) pictures")
        hearth.strike()
        hearth.go(1)
        #expect(hearth.halves.isEmpty && hearth.stones.isEmpty)
    }

    /// Whatever was on a fire has burnt by the next day.
    @Test func onAnotherDayThereIsNoneOnIt() throws {
        let hearth = try Hearthside(left: 300)
        try hearth.add()
        hearth.go(1)
        hearth.fires.settle()
        #expect(hearth.halves.isEmpty)
        hearth.left = 300
        hearth.go(1)
        #expect(hearth.halves.isEmpty)
    }
}
