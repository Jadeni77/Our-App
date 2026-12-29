import Foundation
import simd
import Testing
@testable import FarshoreKit

/// A deer's legs on a hillside.
struct HoovesTests {
    private func deer(_ kind: Deer.Kind = .buck) throws -> (figure: Figure, hooves: Hooves) {
        let figure = try #require(Figure(named: "deer-\(kind.rawValue)", in: .module))
        return (figure, try #require(Hooves(figure)))
    }
    private static let moves = ["stand", "alert", "graze", "walk", "trot", "canter", "flight"]

    @Test(arguments: Deer.Kind.allCases, moves) func onFlatGroundNothingIsChanged(kind: Deer.Kind, move: String) throws {
        let (figure, hooves) = try deer(kind), clip = try #require(figure.clips[move])
        var low: Float = 0
        for step in 0..<10 {
            let pose = clip.pose(through: Double(step) / 10), settled = hooves.settle(pose, low: &low, seconds: 0.1, on: { _ in 0 })
            let most = zip(figure.joints(of: pose).places, figure.joints(of: settled).places).map { simd_distance($0, $1) }.max() ?? 1
            #expect(most < 0.0015, "\(most) m")
        }
    }

    /// **Every hoof that it stands on meets the ground that is under it**, and none of the others is in it.
    @Test(arguments: Deer.Kind.allCases, [SIMD2(0, 0.25), SIMD2(0.2, 0), SIMD2(-0.15, -0.3), SIMD2(0.1, 0.4), SIMD2(-0.25, 0.1)] as [SIMD2<Float>])
    func everyHoofMeetsTheGroundUnderIt(kind: Deer.Kind, slope: SIMD2<Float>) throws {
        let (figure, hooves) = try deer(kind), feet = Figure.feet.compactMap(figure.bone)
        #expect(feet.count == 4)
        func ground(_ at: SIMD2<Float>) -> Float { simd_dot(at, slope) }
        for move in Self.moves {
            let clip = try #require(figure.clips[move]), seconds = clip.seconds / 24
            // At full stretch a leg is as long as it is. Only on the steepest of them, bounding, does it come to that.
            let slack: Float = move == "flight" || move == "canter" ? 0.02 : 0.002
            var low: Float = 0
            for step in 0..<48 {
                let pose = clip.pose(at: Double(step) * seconds), places = figure.joints(of: hooves.settle(pose, low: &low, seconds: seconds, on: ground)).places
                for (foot, ankle) in zip(feet, pose.ankles) {
                    let at = places[foot], high = at.y - ground(SIMD2(at.x, at.z)), off = simd_distance(SIMD2(at.x, at.z), SIMD2(ankle.x, ankle.z))
                    if ankle.y < 0.045 {
                        #expect(abs(high - ankle.y) < slack, "\(move) \(figure.bones[foot].name): \(high) for \(ankle.y) m")
                        #expect(off < slack, "\(move) \(figure.bones[foot].name) is \(off) m beside its place")
                    } else {
                        #expect(high > 0.028, "\(move) \(figure.bones[foot].name) is in the ground: \(high) m")
                    }
                }
            }
        }
    }

    /// Going along a hillside it goes lower, and stays that low: up and down with every step it would hobble.
    @Test(arguments: ["walk", "trot", "canter"]) func itDoesNotHobbleUphill(move: String) throws {
        let (figure, hooves) = try deer(), clip = try #require(figure.clips[move]), seconds = clip.seconds / 24
        var low: Float = 0, lows: [Float] = []
        for step in 0..<72 {
            _ = hooves.settle(clip.pose(at: Double(step) * seconds), low: &low, seconds: seconds, on: { $0.y * 0.25 })
            if step >= 24 { lows.append(low) }
        }
        let (least, most) = (try #require(lows.min()), try #require(lows.max()))
        #expect(least > 0.04 && most - least < 0.03, "from \(least) to \(most) m")
        // On the flat again it is as high as ever, a while later.
        for _ in 0..<150 { _ = hooves.settle(clip.pose(at: 0), low: &low, seconds: 1.0 / 30, on: { _ in 0 }) }
        #expect(low == 0)
    }

    /// Uphill its chest is higher than on the flat and its rump is not, and downhill the other way round.
    @Test(arguments: [0.3, -0.3] as [Float]) func itsBackGoesUpAndDownWithTheHill(slope: Float) throws {
        let (figure, hooves) = try deer(), pose = try #require(figure.clips["stand"]).pose(at: 0)
        let chest = try #require(figure.bone("chest")), flat = figure.joints(of: pose).places
        var low: Float = 0
        let hill = figure.joints(of: hooves.settle(pose, low: &low, seconds: 0.03, on: { $0.y * slope })).places
        let along = (hill[chest].y - hill[0].y) - (flat[chest].y - flat[0].y), far = flat[chest].z - flat[0].z
        #expect(abs(along / far - slope) < 0.05, "\(along / far)")
    }

    /// The whole hoof is on it, and not only its middle.
    @Test func aHoofLiesAlongTheGround() throws {
        let (figure, hooves) = try deer(), pose = try #require(figure.clips["stand"]).pose(at: 0), slope = SIMD2<Float>(0.12, 0.35)
        var low: Float = 0
        let joints = figure.joints(of: hooves.settle(pose, low: &low, seconds: 0.03, on: { simd_dot($0, slope) }))
        for name in Figure.feet.filter({ figure.bone($0) != nil }) {
            let hoof = try #require(figure.bone(name))
            let sole = figure.points.indices.filter { figure.points[$0].y < 0.006 && Int(figure.holds[$0].x) == hoof }
            #expect(sole.count > 5)
            let highs = sole.map { figure.skin($0, joints) }.map { $0.y - simd_dot(SIMD2($0.x, $0.z), slope) }
            let (low, high) = (try #require(highs.min()), try #require(highs.max()))
            #expect(low > -0.012 && high < 0.022, "\(name): from \(low) to \(high) m")
        }
    }

    @Test func somebodyWithTwoFeetHasNone() throws {
        let figure = try #require(Figure(named: "person-f", in: .module))
        #expect(Hooves(figure) == nil)
    }
}
