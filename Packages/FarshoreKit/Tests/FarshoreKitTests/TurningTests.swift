import Foundation
import simd
import Testing
@testable import FarshoreKit

/// How somebody turns round, on their own two feet.
@MainActor
struct TurningTests {
    /// Somebody standing in a meadow, looking along +z, and what there is to see of them in every picture.
    @MainActor private final class Someone {
        static let frame = 1.0 / 30
        let player = PlayerNode(), person: Person, terrain = Ground.flat()
        struct Picture {
            var place: SIMD2<Double>, facing: Double
            /// Where the toes of either foot are, in the world, and which way it points, and their nose, and their shoulders.
            var toes: [SIMD3<Double>], feet: [Double], nose: Double, shoulders: Double, steps: Int
        }
        private(set) var pictures: [Picture] = []

        init(_ who: Person.Who = .woman) throws {
            person = try #require(Person(who, in: .module))
            player.wear(person)
            player.place(x: 32, z: 32, facing: 0, on: terrain)
        }

        @discardableResult
        func go(_ seconds: Double, input: SIMD2<Double> = .zero) -> ArraySlice<Picture> {
            let bones = ["L Toe0", "R Toe0", "L Foot", "R Foot", "Head", "Spine2"].map { person.bones[person.figure.bone($0)!] }, first = pictures.count
            /// Where something of them points that pointed ahead when they were made.
            func way(_ i: Int) -> Double {
                let bone = person.figure.bone(["L Foot", "R Foot", "Head", "Spine2"][i])!, ahead = bones[i + 2].simdWorldTransform * (person.figure.unposed[bone] * SIMD4(0, 0, 1, 0))
                return Double(atan2(ahead.x, ahead.z))
            }
            for _ in 0..<Int((seconds / Self.frame).rounded()) {
                player.step(input: input, heading: 0, dt: Self.frame, terrain: terrain)
                pictures.append(Picture(place: SIMD2(player.worldX, player.worldZ), facing: player.facing, toes: bones[0...1].map { SIMD3<Double>($0.simdWorldPosition) },
                                        feet: [way(0), way(1)], nose: way(2), shoulders: way(3), steps: player.heard.feet))
            }
            return pictures[first...]
        }
    }

    private static let start = SIMD2(32.0, 32.0)
    /// Something small that way, to be picked up.
    private func stick(_ way: Double) -> Errand { Errand(act: .stick, spot: Self.start + SIMD2(sin(way), cos(way)) * 2.4, edge: 0.15, thing: 1) }

    /// How far their boots went over the ground without being lifted, the one that went farther.
    private func slid(_ pictures: some Collection<Someone.Picture>, low: [Double]) -> Double {
        (0...1).map { foot in
            zip(pictures, pictures.dropFirst()).reduce(0) { all, pair in
                let (one, next) = (pair.0.toes[foot], pair.1.toes[foot])
                return all + (max(one.y, next.y) < low[foot] + 0.006 ? simd_distance(SIMD2(one.x, one.z), SIMD2(next.x, next.z)) : 0)
            }
        }.max()!
    }

    /// **What looked like a robot.** Their boots went round with them, by up to a metre along the ground, and slid from standing into walking and back.
    @Test(arguments: Person.Who.allCases, [0, 0.7, 2.1, -2.1, .pi]) func theirBootsDoNotSlide(who: Person.Who, way: Double) throws {
        let someone = try Someone(who), low = try #require(someone.go(0.5).last).toes.map(\.y)
        someone.player.see(to: stick(way))
        // There, down on one knee, and up again.
        let all = someone.go(5)
        #expect(someone.player.errands.isEmpty && !someone.person.isBusy)
        // Most of that is the foot that they put behind them to kneel on. It stays low.
        #expect(slid(all, low: low) < 0.08, "\(slid(all, low: low)) m")
    }

    /// They lift them for it, and are heard putting them down.
    @Test(arguments: Person.Who.allCases) func theyStepRound(who: Person.Who) throws {
        let someone = try Someone(who), stood = try #require(someone.go(0.5).last)
        // A flick of the stick, and nothing else.
        someone.go(2 * Someone.frame, input: SIMD2(-1, 0))
        let all = someone.go(2), last = try #require(all.last)
        #expect(all.map(\.steps).reduce(0, +) >= 2)
        for foot in 0...1 {
            #expect((0.02...0.12).contains(all.map { $0.toes[foot].y - stood.toes[foot].y }.max()!))
            #expect(abs(last.feet[foot] - stood.feet[foot] - last.facing + stood.facing) < 0.08, "and stand as they did")
        }
        #expect(abs(last.facing - .pi / 2) < 0.01, "over there: \(last.facing)")
    }

    /// **Nor do they drop.** For a wide step their hips go down as far as the leg behind them needs, and that begins and ends gently: they set off, turn back and stop, and in no
    /// picture do their hips go down that much sooner than in the one before.
    @Test(arguments: Person.Who.allCases) func theirHipsDoNotDrop(who: Person.Who) throws {
        let someone = try Someone(who), hips = someone.person.bones[try #require(someone.person.figure.bone("Pelvis"))]
        var high: [Float] = []
        for _ in 0..<3 {
            for (pictures, input) in [(50, SIMD2<Double>(0, 0.6)), (50, SIMD2(0, -0.6)), (20, .zero)] {
                for _ in 0..<pictures {
                    someone.go(Someone.frame, input: input)
                    high.append(hips.simdWorldPosition.y)
                }
            }
        }
        let speeds = zip(high, high.dropFirst()).map { $1 - $0 }, starts = zip(speeds, speeds.dropFirst()).map { abs($1 - $0) }
        #expect(starts.max()! < 0.012, "\(starts.max()! * 1000) mm")
    }

    /// Nor do they fly: from one picture to the next no boot goes farther than somebody can swing it.
    @Test(arguments: Person.Who.allCases, [0, 2.1]) func noBootFlies(who: Person.Who, way: Double) throws {
        let someone = try Someone(who)
        someone.go(0.5)
        someone.player.see(to: stick(way))
        let all = someone.go(5)
        for foot in 0...1 {
            let fastest = zip(all, all.dropFirst()).map { simd_distance($0.toes[foot], $1.toes[foot]) / Someone.frame }.max() ?? 0
            #expect(fastest < 7, "\(fastest) m/s")
        }
    }

    /// Whoever is pushed to the side, or back, turns there and then goes. They are not carried there with their side first.
    @Test(arguments: [SIMD2<Double>(-1, 0), SIMD2(1, 0), SIMD2(0, -1), SIMD2(0.6, -0.8)], [false, true]) func nobodyWalksSideways(input: SIMD2<Double>, isRunning: Bool) throws {
        let someone = try Someone()
        someone.go(1, input: isRunning ? SIMD2(0, 1) : .zero)
        let all = someone.go(1, input: input), wanted = LocomotionRules.displacement(input: input, heading: 0, dt: 1)
        var most = 0.0
        for (one, next) in zip(all, all.dropFirst()) {
            let went = (next.place - one.place) / Someone.frame
            // What they still have of the way they were going does not count.
            guard simd_dot(went, wanted) > 1.2 * simd_length(wanted) else { continue }
            most = max(most, abs(FacingRules.left(from: next.facing, to: FacingRules.bearing(of: went))))
        }
        #expect(most < 0.9, "\(most)")
        // It does not take long.
        let off = try #require(zip(all, all.dropFirst()).map { simd_dot($1.place - $0.place, wanted) / Someone.frame / simd_length(wanted) }.firstIndex { $0 > 1.4 })
        #expect(Double(off) * Someone.frame < 0.4, "\(off) pictures")
    }

    /// Eyes first, then the rest of them.
    @Test(arguments: Person.Who.allCases, [1.6, -1.6]) func theyLookThereFirst(who: Person.Who, way: Double) throws {
        let someone = try Someone(who), stood = try #require(someone.go(0.5).last)
        someone.player.see(to: stick(way))
        let all = someone.go(0.5), ahead = all.map { (($0.nose - stood.nose) - ($0.facing - stood.facing)) * (way > 0 ? 1 : -1) }
        #expect(ahead.max()! > 0.3, "\(ahead.max()!)")
        // Their shoulders are between the two of them.
        let shoulders = all.map { ($0.shoulders - stood.shoulders - $0.facing + stood.facing) * (way > 0 ? 1 : -1) }
        #expect((0.1...0.3).contains(shoulders.max()!), "\(shoulders.max()!)")
    }
}
