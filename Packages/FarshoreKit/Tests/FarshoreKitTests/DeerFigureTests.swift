import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The two deer, read from the files that ship, the way the people are.
struct DeerFigureTests {
    private func figure(_ kind: Deer.Kind) throws -> Figure {
        try #require(Figure(named: "deer-\(kind.rawValue)", in: .module))
    }
    private static let paces = ["walk", "trot", "canter", "flight"]
    private static let hoofs = ["forehoofL", "forehoofR", "hindhoofL", "hindhoofR"]

    /// Where that part of its skin is in a pose, and no other points than those its triangles use.
    private func skin(_ figure: Figure, _ part: String, _ pose: Figure.Pose) throws -> [SIMD3<Float>] {
        let run = try #require(figure.parts.first { $0.material == part }), joints = figure.joints(of: pose)
        return Set(figure.indices[run.first..<(run.first + run.count)]).map { figure.skin(Int($0), joints) }
    }

    @Test(arguments: Deer.Kind.allCases) func everyDeerHasEveryMoveTheGameAsksFor(kind: Deer.Kind) throws {
        let figure = try figure(kind)
        for move in ["stand", "alert", "graze", "fall"] + Self.paces { #expect(figure.clips[move] != nil, "it cannot \(move)") }
        #expect(Set(figure.parts.map(\.material)) == ["near", "far"])
        for joint in Self.hoofs + ["neck1", "neck2", "neck3", "head", "earL", "earR"] { #expect(figure.bone(joint) != nil, "no \(joint)") }
        #expect(kind == .buck ? figure.height > 1.4 : figure.height < 1.35, "\(figure.height)")
    }

    /// **It gets down to the grass.** A deer's neck is as long as its legs only because it gives, and a joint that did nothing but
    /// turn left its mouth a hand's breadth above what it ate.
    @Test(arguments: Deer.Kind.allCases) func whatItGrazesItReaches(kind: Deer.Kind) throws {
        let figure = try figure(kind), graze = try #require(figure.clips["graze"]), head = try #require(figure.bone("head"))
        let lows = try (0..<12).map { step -> Float in
            let pose = graze.pose(through: Double(step) / 12), joints = figure.joints(of: pose)
            let run = try #require(figure.parts.first { $0.material == "near" })
            let face = Set(figure.indices[run.first..<(run.first + run.count)]).filter { point in
                let at = figure.holds[Int(point)], says = figure.weights[Int(point)]
                return (0..<4).contains { Int(at[$0]) == head && says[$0] > 0.9 }
            }
            return face.map { figure.skin(Int($0), joints).y }.min() ?? 1
        }
        let lowest = try #require(lows.min()), highest = try #require(lows.max())
        #expect(lowest > -0.015 && highest < 0.06, "from \(lowest) to \(highest) m")
    }

    /// Half way there it is stretched half as far, and back up it is not at all.
    @Test func onItsWayDownItsNeckGivesBitByBit() throws {
        let figure = try figure(.doe), stand = try #require(figure.clips["stand"]).pose(at: 0), graze = try #require(figure.clips["graze"]).pose(at: 0)
        let down = try #require(figure.bone("neck1")), rest = figure.bones[down].offset
        func stretch(_ pose: Figure.Pose) -> Float { simd_distance(pose.offset(of: down, in: figure.bones), rest) }
        #expect(stretch(stand) == 0)
        #expect(stretch(graze) > 0.05)
        let half = stand.toward(graze, 0.5), back = graze.toward(stand, 0.75)
        #expect(abs(stretch(half) - stretch(graze) / 2) < 1e-4)
        #expect(abs(stretch(back) - stretch(graze) / 4) < 1e-4)
        #expect(stretch(graze.toward(stand, 1)) == 0)
    }

    @Test(arguments: Person.Who.allCases) func nobodyElsesNeckDoes(who: Person.Who) throws {
        let figure = try #require(Figure(named: "person-\(who.rawValue)", in: .module))
        #expect(figure.bones.allSatisfy { $0.slide == nil })
    }

    /// Standing, looking and grazing it stays on the four spots that it is on.
    @Test(arguments: Deer.Kind.allCases) func whoStandsDoesNotShift(kind: Deer.Kind) throws {
        let figure = try figure(kind), hoofs = Self.hoofs.compactMap(figure.bone)
        for move in ["stand", "alert", "graze"] {
            let clip = try #require(figure.clips[move]), first = figure.joints(of: clip.pose(at: 0)).places
            for step in 0..<20 {
                let places = figure.joints(of: clip.pose(through: Double(step) / 20)).places
                let most = hoofs.map { simd_distance(places[$0], first[$0]) }.max() ?? 1
                #expect(most < 0.003, "\(move): \(most) m")
            }
        }
    }

    /// **Hooves stay where they land**, or it skates over the grass: while one is down it goes back under the deer as fast as the deer
    /// is said to go forward.
    @Test(arguments: Deer.Kind.allCases, paces) func theRecordedSpeedIsTheSpeedOfTheHooves(kind: Deer.Kind, move: String) throws {
        let figure = try figure(kind), clip = try #require(figure.clips[move]), hoofs = Self.hoofs.compactMap(figure.bone)
        let steps = 160, dt = clip.seconds / Double(steps)
        let strides = (0...steps).map { figure.joints(of: clip.pose(at: Double($0) * dt)).places }
        var speeds: [Double] = []
        for hoof in hoofs {
            let ground = strides.map { $0[hoof].y }.min() ?? 0
            for (now, next) in zip(strides, strides.dropFirst()) where now[hoof].y < ground + 0.012 && next[hoof].y < ground + 0.012 {
                speeds.append(Double(now[hoof].z - next[hoof].z) / dt)
            }
        }
        #expect(speeds.count > steps / 8, "\(speeds.count)")
        let typical = speeds.sorted()[speeds.count / 2]
        #expect(abs(typical - clip.speed) < clip.speed * 0.12, "hooves \(typical), said \(clip.speed)")
    }

    /// Nothing of it goes into the ground, and at some time in every stride something is on it.
    @Test(arguments: Deer.Kind.allCases, paces + ["stand", "alert", "graze"]) func itIsOnTheGroundAndNotInIt(kind: Deer.Kind, move: String) throws {
        let figure = try figure(kind), clip = try #require(figure.clips[move])
        let lows = try (0..<16).map { try skin(figure, "near", clip.pose(through: Double($0) / 16)).map(\.y).min() ?? 1 }
        let lowest = try #require(lows.min())
        #expect(lowest > -0.016 && lowest < 0.012, "\(lowest) m")
    }

    @Test(arguments: Deer.Kind.allCases, paces + ["stand", "alert", "graze"]) func itsStridesHaveNoSeam(kind: Deer.Kind, move: String) throws {
        let figure = try figure(kind), clip = try #require(figure.clips[move])
        let last = figure.joints(of: clip.pose(at: clip.seconds - 1e-6)).places, first = figure.joints(of: clip.pose(at: 0)).places
        let most = zip(last, first).map { simd_distance($0, $1) }.max() ?? 1
        #expect(most < 0.01, "\(most) m")
    }

    /// From afar it is another skin, and nobody is to see it change.
    @Test(arguments: Deer.Kind.allCases, ["stand", "graze", "flight"]) func fromAfarItIsTheSameAnimal(kind: Deer.Kind, move: String) throws {
        let figure = try figure(kind), pose = try #require(figure.clips[move]).pose(through: 0.3)
        let near = try skin(figure, "near", pose), far = try skin(figure, "far", pose)
        #expect(far.count * 3 < near.count * 2, "\(far.count) of \(near.count) points")
        for side in 0..<3 {
            for (one, other) in [(near.map { $0[side] }.min(), far.map { $0[side] }.min()), (near.map { $0[side] }.max(), far.map { $0[side] }.max())] {
                let (a, b) = (try #require(one), try #require(other))
                #expect(abs(a - b) < 0.02, "\(a) and \(b) m")
            }
        }
    }

    /// It falls onto its side and stays there.
    @Test(arguments: Deer.Kind.allCases) func whoFallsLiesThere(kind: Deer.Kind) throws {
        let figure = try figure(kind), fall = try #require(figure.clips["fall"])
        #expect(!fall.loops)
        let before = try skin(figure, "near", fall.pose(at: 0)).map(\.y), after = try skin(figure, "near", fall.pose(at: 60)).map(\.y)
        let (stood, lies, low) = (try #require(before.max()), try #require(after.max()), try #require(after.min()))
        // The antlers of one that lies on its side stand up from the ground as far as they are wide.
        #expect(lies < stood * 0.5, "\(lies) of \(stood) m")
        #expect(low > -0.03 && low < 0.01, "\(low) m")
    }

    @Test func aDeerCutShortIsRefused() throws {
        let url = try #require(Bundle.module.url(forResource: "deer-doe", withExtension: "body")), whole = try Data(contentsOf: url)
        #expect(Figure(whole) != nil)
        for share in [0.02, 0.3, 0.6, 0.9, 0.999] { #expect(Figure(whole.prefix(Int(Double(whole.count) * share))) == nil, "\(share)") }
    }

    /// A header that names a joint there is not, or places for its neck that are past the end of the file, is no deer either.
    @Test(arguments: [("\"slides\":[4,5,6,7]", "\"slides\":[4,5,6,99]"), ("\"slidesAt\":", "\"slidesAt\":9")])
    func aDeerThatIsNotWhatItSaysIsRefused(what: String, instead: String) throws {
        let url = try #require(Bundle.module.url(forResource: "deer-doe", withExtension: "body")), whole = try Data(contentsOf: url)
        let long = whole.subdata(in: 4..<8).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        let header = try #require(String(data: whole.subdata(in: 8..<(8 + long)), encoding: .utf8))
        #expect(header.contains(what))
        let raw = Data(header.replacingOccurrences(of: what, with: instead).utf8)
        var other = whole.prefix(4)
        withUnsafeBytes(of: UInt32(raw.count).littleEndian) { other.append(contentsOf: $0) }
        other.append(raw)
        other.append(whole.suffix(from: 8 + long))
        #expect(Figure(other) == nil)
    }
}
