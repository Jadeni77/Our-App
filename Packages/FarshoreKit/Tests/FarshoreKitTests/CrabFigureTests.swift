import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The body of a crab, read from the file that ships.
struct CrabFigureTests {
    private static let moves = ["stand", "run", "feed", "threat", "held"]
    private static let legs = ["1L", "2L", "3L", "4L", "1R", "2R", "3R", "4R"]
    private func crab() throws -> Figure { try #require(Figure(named: "crab", in: .module)) }

    private func triangles(_ figure: Figure, _ part: String) -> [Int] {
        figure.parts.filter { $0.material == part }.flatMap { figure.indices[$0.first..<($0.first + $0.count)] }.map(Int.init)
    }
    private func skin(_ figure: Figure, _ pose: Figure.Pose, part: String = "near") -> [SIMD3<Float>] {
        let joints = figure.joints(of: pose)
        return Set(triangles(figure, part)).sorted().map { figure.skin($0, joints) }
    }
    private func extent(_ points: [SIMD3<Float>]) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        var low = SIMD3<Float>(repeating: 99), high = SIMD3<Float>(repeating: -99)
        for point in points { (low, high) = (simd_min(low, point), simd_max(high, point)) }
        return (low, high)
    }
    /// The point of each of those parts that is farthest out from where it begins: the tip of a leg, or of a claw.
    private func tips(_ figure: Figure, _ parts: [String]) throws -> [Int] {
        try parts.map { name in
            let bone = try #require(figure.bone(name)), begins = figure.joints(of: figure.clips["stand"]!.pose(at: 0)), near = triangles(figure, "near")
            let own = near.filter { figure.weights[$0][0] > 0.5 && Int(figure.holds[$0][0]) == bone }
            return try #require(own.max { simd_distance(figure.skin($0, begins), begins.places[bone]) < simd_distance(figure.skin($1, begins), begins.places[bone]) })
        }
    }

    @Test func aCrabHasEveryMoveTheGameAsksFor() throws {
        let figure = try crab(), near = triangles(figure, "near").count / 3, far = triangles(figure, "far").count / 3
        #expect(Set(figure.clips.keys) == Set(Self.moves))
        #expect((1_500...2_700).contains(near) && (300...600).contains(far), "\(near) and \(far) triangles")
        #expect(figure.parts.count == 2 && figure.bones.count == 33)
    }

    /// As big as a large crab: its shell is as wide as a hand is long, and from the feet on its left to those on its right it is nearly thirty centimetres.
    @Test func itIsAsBigAsACrab() throws {
        let figure = try crab(), all = extent(skin(figure, try #require(figure.clips["stand"]).pose(at: 0)))
        #expect((0.25...0.31).contains(all.high.x - all.low.x) && (0.07...0.10).contains(all.high.y) && (0.15...0.24).contains(all.high.z - all.low.z), "\(all)")
        #expect(abs(all.high.x + all.low.x) < 0.012, "it does not stand over its place")
    }

    /// **All eight feet are on the ground** when it stays where it is, whatever its claws are up to.
    @Test(arguments: ["stand", "feed", "threat"]) func itsFeetAreOnTheGround(does: String) throws {
        let figure = try crab(), clip = try #require(figure.clips[does]), feet = try tips(figure, Self.legs.map { "toe" + $0 })
        var low: Float = 9, high: Float = -9, moved: Float = 0
        let first = figure.joints(of: clip.pose(at: 0)), at = feet.map { figure.skin($0, first) }
        for step in 0..<24 {
            let joints = figure.joints(of: clip.pose(through: Double(step) / 24))
            for (foot, was) in zip(feet, at) {
                let now = figure.skin(foot, joints)
                (low, high) = (min(low, now.y), max(high, now.y))
                moved = max(moved, simd_distance(now, was))
            }
        }
        #expect(low > -0.007 && high < 0.007, "from \(low) to \(high) m")
        #expect(moved < 0.004, "they slide by \(moved) m")
    }

    /// Nothing of it goes into the sand, but for the tip of a claw that picks something up there.
    @Test func nothingOfItIsInTheSand() throws {
        let figure = try crab()
        for move in ["stand", "run", "feed", "threat"] {
            let clip = try #require(figure.clips[move])
            let low = (0..<16).map { extent(skin(figure, clip.pose(through: Double($0) / 16))).low.y }.min() ?? -9
            #expect(low > (move == "feed" ? -0.014 : -0.007), "\(move): \(low) m")
        }
    }

    /// **It runs to its left**, and a foot that is down stays where it is meanwhile. Most of them are down at any time.
    @Test func aFootThatStandsStaysWhereItIs() throws {
        let figure = try crab(), run = try #require(figure.clips["run"]), feet = try tips(figure, Self.legs.map { "toe" + $0 })
        #expect((0.6...0.8).contains(run.speed) && abs(run.speed * run.seconds - run.stride) < 1e-3)
        var worst: Float = 0, down = 0
        let steps = 60
        // A foot is down where it is as low as it ever gets.
        let lows = feet.map { foot in (0..<steps).map { figure.skin(foot, figure.joints(of: run.pose(through: Double($0) / Double(steps)))).y }.min() ?? 0 }
        #expect((lows.min() ?? -9) > -0.004 && (lows.max() ?? 9) < 0.004, "\(lows)")
        for step in 0..<steps {
            let through = Double(step) / Double(steps), one = figure.joints(of: run.pose(through: through)), next = figure.joints(of: run.pose(through: through + 1 / Double(steps)))
            let gone = SIMD3(Float(run.stride) / Float(steps), 0, 0)
            for (foot, low) in zip(feet, lows) {
                let (a, b) = (figure.skin(foot, one), figure.skin(foot, next) + gone)
                guard a.y < low + 0.0012, b.y < low + 0.0012 else { continue }
                down += 1
                worst = max(worst, simd_distance(a, b))
            }
        }
        #expect(worst < 0.0022, "\(worst) m in a sixtieth of a round")
        #expect((0.42...0.75).contains(Double(down) / Double(steps * 8)), "\(down) of \(steps * 8)")
    }

    /// Its claws are over its shell when it threatens, open and apart, and folded in front of it when it does not.
    @Test func itHoldsUpItsClaws() throws {
        let figure = try crab(), claws = try tips(figure, ["handL", "handR"])
        func at(_ move: String, _ seconds: Double) throws -> [SIMD3<Float>] {
            let joints = figure.joints(of: try #require(figure.clips[move]).pose(at: seconds))
            return claws.map { figure.skin($0, joints) }
        }
        for step in 0..<8 {
            let up = try at("threat", Double(step) * 0.25), rest = try at("stand", Double(step) * 0.25)
            for (one, other) in zip(up, rest) {
                #expect(one.y > 0.125 && one.y > other.y + 0.05, "\(one) and \(other)")
                #expect(other.y > 0.015 && other.y < 0.08, "\(other)")
            }
            #expect(up[0].x > 0.01 && up[1].x < -0.01, "they are not apart: \(up)")
        }
        // One after the other goes down to the sand.
        let lows = try (0..<40).map { try at("feed", Double($0) * 0.125).map(\.y) }
        for claw in 0..<2 { #expect((lows.map { $0[claw] }.min() ?? 9) < 0.012) }
        #expect(lows.allSatisfy { max($0[0], $0[1]) > 0.02 }, "both of them at once")
    }

    /// **It is closed.** Only the sides that face whoever looks are drawn, so where something is missing one looks right through it.
    @Test(arguments: ["near", "far"]) func itIsClosed(part: String) throws {
        let figure = try crab(), corners = triangles(figure, part)
        /// The same place, whatever number it has: along the seams of the picture there are more than one.
        struct Place: Hashable { let x, y, z: Int }
        func place(_ i: Int) -> Place { let at = figure.points[i] * 1e6; return Place(x: Int(at.x.rounded()), y: Int(at.y.rounded()), z: Int(at.z.rounded())) }
        struct Side: Hashable { let a, b: Place }
        var sides: [Side: Int] = [:]
        for first in stride(from: 0, to: corners.count, by: 3) {
            let at = (0..<3).map { place(corners[first + $0]) }
            for k in 0..<3 { sides[Side(a: at[k], b: at[(k + 1) % 3]), default: 0] += 1 }
        }
        let open = sides.filter { sides[Side(a: $0.key.b, b: $0.key.a)] != $0.value }.count
        #expect(open == 0, "\(open) of \(sides.count)")
    }

    /// The rules know how long it takes to feed, and it can run as fast as they have it.
    @Test func theRulesKnowIt() throws {
        let figure = try crab()
        #expect(abs(try #require(figure.clips["feed"]).seconds - CrabRules.feeding) < 0.05)
        #expect(abs(try #require(figure.clips["run"]).speed - CrabRules.flight) < 0.08)
    }

    /// Both ends of everything that goes round and round fit together.
    @Test func whatGoesRoundHasNoSeam() throws {
        let figure = try crab()
        for move in ["stand", "run", "threat", "held"] {
            let clip = try #require(figure.clips[move]), steps = 40
            let poses = (0...steps).map { skin(figure, clip.pose(at: clip.seconds * (Double($0) / Double(steps) - 0.5)), part: "far") }
            let changes = zip(poses, poses.dropFirst()).map { one, next in zip(one, next).map { simd_distance($0, $1) }.max() ?? 0 }
            let seam = max(changes[steps / 2 - 1], changes[steps / 2]), usual = changes.max() ?? 0
            #expect(seam <= usual + 1e-6 && usual < 0.03, "\(move): \(seam) m, and \(usual) at most")
        }
    }
}
