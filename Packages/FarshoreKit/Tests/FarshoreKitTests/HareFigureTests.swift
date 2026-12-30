import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The two bodies of a hare, read from the files that ship.
struct HareFigureTests {
    private static let moves = ["crouch", "nibble", "listen", "lie", "hop", "run", "fall", "held"], hind = ["toesL", "toesR"], fore = ["pawL", "pawR"]
    private func sits() throws -> Figure { try #require(Figure(named: "hare-sits", in: .module)) }
    private func runs() throws -> Figure { try #require(Figure(named: "hare-runs", in: .module)) }

    private func triangles(_ figure: Figure, _ part: String) -> [Int] {
        figure.parts.filter { $0.material == part }.flatMap { figure.indices[$0.first..<($0.first + $0.count)] }.map(Int.init)
    }
    /// The points of one of its skins, or those of them that are held by one of these bones.
    private func points(_ figure: Figure, _ part: String = "near", of bones: [String]? = nil) -> [Int] {
        let all = Set(triangles(figure, part)).sorted()
        guard let bones else { return all }
        return all.filter { figure.weights[$0][0] > 0.5 && bones.contains(figure.bones[Int(figure.holds[$0][0])].name) }
    }
    private func extent(_ figure: Figure, _ pose: Figure.Pose, _ some: [Int]) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        let joints = figure.joints(of: pose)
        var low = SIMD3<Float>(repeating: 99), high = SIMD3<Float>(repeating: -99)
        for point in some { let at = figure.skin(point, joints); (low, high) = (simd_min(low, at), simd_max(high, at)) }
        return (low, high)
    }

    @Test func aHareHasEveryMoveTheGameAsksFor() throws {
        for (figure, moves) in [(try sits(), ["sit"]), (try runs(), Self.moves)] {
            let near = triangles(figure, "near").count / 3, far = triangles(figure, "far").count / 3
            #expect(Set(figure.clips.keys) == Set(moves))
            #expect((3_800...4_400).contains(near) && (650...900).contains(far), "\(near) and \(far) triangles")
            #expect(figure.parts.count == 2 && figure.bones.count == 24)
        }
    }

    /// As big as a hare: half a metre from its nose to its tail as it runs, sixty centimetres high when it sits up, and flat in the grass when it hides.
    @Test func itIsAsBigAsAHare() throws {
        let (sits, runs) = (try sits(), try runs())
        func size(_ figure: Figure, _ move: String, _ through: Double = 0) throws -> (SIMD3<Float>, SIMD3<Float>) {
            let all = extent(figure, try #require(figure.clips[move]).pose(through: through), points(figure))
            return (all.high - all.low, all.high)
        }
        let sitting = try size(sits, "sit"), up = try size(runs, "listen"), flat = try size(runs, "lie"), stretched = try size(runs, "run", 0.31)
        #expect((0.36...0.46).contains(sitting.0.z) && (0.36...0.46).contains(sitting.1.y) && (0.20...0.28).contains(sitting.0.x), "\(sitting)")
        #expect((0.58...0.72).contains(up.1.y) && up.0.z < 0.36, "\(up)")
        #expect((0.15...0.23).contains(flat.1.y) && flat.0.z > 0.45, "\(flat)")
        #expect((0.68...0.86).contains(stretched.0.z), "\(stretched)")
        #expect(abs(sitting.1.x - sitting.0.x / 2) < 0.012, "it does not sit over its place")
    }

    /// **What it stands on is on the ground**, and nothing of it is in that.
    @Test func itsFeetAreOnTheGround() throws {
        for (figure, move, feet) in [(try sits(), "sit", Self.hind + Self.fore), (try runs(), "crouch", Self.hind + Self.fore), (try runs(), "nibble", Self.hind + Self.fore),
                                     (try runs(), "lie", Self.hind + Self.fore), (try runs(), "listen", Self.hind)] {
            let clip = try #require(figure.clips[move]), all = points(figure)
            for step in 0..<12 {
                let pose = clip.pose(through: Double(step) / 12)
                #expect(extent(figure, pose, all).low.y > -0.012, "\(move): \(extent(figure, pose, all).low.y)")
                for foot in feet {
                    let low = extent(figure, pose, points(figure, of: [foot])).low.y
                    #expect((-0.012...0.014).contains(low), "\(move): \(foot) at \(low) m")
                }
            }
        }
        // And when it sits up its forefeet are not.
        let runs = try runs(), pose = try #require(runs.clips["listen"]).pose(at: 0)
        for foot in Self.fore { #expect(extent(runs, pose, points(runs, of: [foot])).low.y > 0.12) }
    }

    /// In the air and out of it: it runs in leaps, and all four feet are off the ground twice in each of them. Nothing of it goes into the ground.
    @Test func itRunsInLeaps() throws {
        let figure = try runs(), run = try #require(figure.clips["run"]), all = points(figure), steps = 60
        #expect((9.2...9.8).contains(run.speed) && (2.6...2.9).contains(run.stride))
        let lows = (0..<steps).map { extent(figure, run.pose(through: Double($0) / Double(steps)), all).low.y }
        #expect((lows.min() ?? -9) > -0.014, "\(lows.min() ?? -9)")
        // How often it leaves the ground.
        let leaps = (0..<steps).filter { lows[$0] <= 0.02 && lows[($0 + 1) % steps] > 0.02 }.count
        #expect(leaps == 2, "\(leaps)")
        #expect((lows.max() ?? 0) > 0.09)
        let hop = try #require(figure.clips["hop"])
        #expect((0.7...0.8).contains(hop.speed) && (0.38...0.46).contains(hop.stride))
        #expect((0..<steps).map { extent(figure, hop.pose(through: Double($0) / Double(steps)), all).low.y }.min()! > -0.012)
    }

    /// **A foot that is down stays where it is**, or nearly, as fast as the hare goes.
    @Test(arguments: ["run", "hop"]) func aFootThatIsDownStaysWhereItIs(move: String) throws {
        let figure = try runs(), clip = try #require(figure.clips[move]), steps = 120, gone = Float(clip.stride) / Float(steps)
        for foot in Self.hind + Self.fore {
            let own = points(figure, of: [foot]), places = (0..<steps).map { step -> [SIMD3<Float>] in
                let joints = figure.joints(of: clip.pose(through: Double(step) / Double(steps)))
                return own.map { figure.skin($0, joints) }
            }
            var slid: Float = 0, down = 0
            for step in 0..<steps {
                let (now, next) = (places[step], places[(step + 1) % steps])
                guard let toe = now.indices.min(by: { now[$0].y < now[$1].y }), now[toe].y < 0.009, next[toe].y < 0.009 else { continue }
                (slid, down) = (slid + abs(next[toe].z - now[toe].z + gone), down + 1)
            }
            #expect(down > (move == "run" ? 8 : 40), "\(foot) is down \(down) times of \(steps)")
            #expect(slid / Float(max(down, 1)) < 0.45 * gone, "\(foot) slides by \(slid / Float(max(down, 1)) / gone) of the way")
        }
    }

    /// One that has been hit ends on its side, on the ground, and does not move any more.
    @Test func itFallsOnItsSide() throws {
        let figure = try runs(), fall = try #require(figure.clips["fall"]), all = points(figure)
        #expect(!fall.loops && abs(fall.seconds - HareRules.falling) < 0.02)
        let end = extent(figure, fall.pose(at: 9), all), before = extent(figure, fall.pose(at: fall.seconds * 0.75), all)
        #expect(end.low.y > -0.012 && end.low.y < 0.01 && end.high.y < 0.17, "\(end)")
        #expect(end.high.x - end.low.x > 0.24, "its legs are not beside it")
        #expect(abs(before.high.y - end.high.y) < 0.03)
    }

    /// In somebody's hands its head and its legs hang down.
    @Test func itHangsLimp() throws {
        let figure = try runs(), pose = try #require(figure.clips["held"]).pose(at: 0), back = extent(figure, pose, points(figure, of: ["hips", "loin", "chest"]))
        for part in [["head"], Self.hind, Self.fore] {
            #expect(extent(figure, pose, points(figure, of: part)).low.y < back.low.y - 0.03, "\(part)")
        }
    }

    /// **They are closed.** Only the sides that face whoever looks are drawn, so where something is missing one looks right through it. Nobody sees a hole of less
    /// than a millimetre.
    /// **The lean one can be as round as the one that sits**, while it is held as that is: just as wide and as high from its shoulders to
    /// its rump. The skin with fewer corners has fewer points to measure that by.
    @Test(arguments: [("near", 0.018), ("far", 0.028)] as [(String, Float)]) func theLeanOneCanBeRound(part: String, most: Float) throws {
        let ball = try sits(), lean = try runs(), sitting = try #require(ball.clips["sit"]).pose(through: 0), crouching = try #require(lean.clips["crouch"]).pose(through: 0)
        var off = [SIMD3<Float>](repeating: .zero, count: lean.points.count)
        for point in lean.other { off[point.point] = point.off }
        /// How wide it is and how high its back, every three centimetres from in front of its haunches to behind them.
        func outline(_ figure: Figure, _ pose: Figure.Pose, _ off: [SIMD3<Float>]?) -> [SIMD2<Float>] {
            let joints = figure.joints(of: pose), head = Set(["head", "earL", "earR"])
            let body = points(figure, part).filter { !head.contains(figure.bones[Int(figure.holds[$0][0])].name) }
            let skin = body.map { figure.skin($0, joints, off?[$0] ?? .zero) }
            return (-4...2).map { slice in
                let middle = Float(slice) * 0.03, here = skin.filter { abs($0.z - middle) < 0.025 }
                return SIMD2(here.map { abs($0.x) }.max() ?? 0, here.map(\.y).max() ?? 0)
            }
        }
        func worst(_ off: [SIMD3<Float>]?) -> Float { zip(outline(lean, crouching, off), outline(ball, sitting, nil)).map { simd_reduce_max(abs($0 - $1)) }.max() ?? 9 }
        #expect(worst(off) < most, "\(worst(off))")
        #expect(worst(nil) > 0.035, "\(worst(nil))")
        // Its head, its tail and its feet are what they are.
        let same = points(lean, part, of: ["head", "earL", "earR", "tail"] + Self.hind + Self.fore)
        #expect(same.allSatisfy { simd_length(off[$0]) < 0.012 }, "\(same.map { simd_length(off[$0]) }.max() ?? 0)")
    }

    @Test(arguments: ["near", "far"]) func theyAreClosed(part: String) throws {
        for figure in [try sits(), try runs()] {
            let corners = triangles(figure, part)
            var places: [SIMD3<Int32>: Int] = [:], edges: [SIMD2<Int>: Int] = [:], at: [SIMD3<Float>] = []
            func place(_ point: Int) -> Int {
                let spot = figure.points[point], key = SIMD3(Int32((spot.x * 1e5).rounded()), Int32((spot.y * 1e5).rounded()), Int32((spot.z * 1e5).rounded()))
                if let known = places[key] { return known }
                (places[key], at) = (at.count, at + [spot])
                return at.count - 1
            }
            for n in stride(from: 0, to: corners.count, by: 3) {
                let three = (0..<3).map { place(corners[n + $0]) }
                for k in 0..<3 where three[k] != three[(k + 1) % 3] { edges[SIMD2(three[k], three[(k + 1) % 3]), default: 0] += 1 }
            }
            let open = edges.filter { edges[SIMD2($0.key.y, $0.key.x)] != $0.value && simd_distance(at[$0.key.x], at[$0.key.y]) > 0.001 }.count
            #expect(open == 0, "\(open) of \(edges.count) edges")
        }
    }
}
