import Foundation
import SceneKit
import Testing
@testable import FarshoreKit

/// What a body does when it is asked for things.
@MainActor
struct PersonTests {
    private static let frame = 1.0 / 30

    /// How high their mouth is after each frame of so many seconds.
    private func heights(_ person: Person, over seconds: Double) throws -> [Float] {
        try (0..<Int((seconds / Self.frame).rounded())).map { _ in
            person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
            return try #require(person.mouth).y
        }
    }

    private func fastest(_ heights: [Float]) -> Float { zip(heights, heights.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }

    /// Pressing the button twice is what people do. Started over from the top,
    /// the second press stands them up between two frames: on the way down, at
    /// it, and on the way up again alike.
    @Test(arguments: Person.Who.allCases, [0.4, 1.1, 1.6, 2.1, 2.4])
    func askedAgainTheyDoNotJump(who: Person.Who, after: Double) throws {
        let once = try #require(Person(who, in: .module)), twice = try #require(Person(who, in: .module))
        _ = try heights(once, over: 1)
        once.perform(.gather)
        let usual = fastest(try heights(once, over: 4))
        #expect(usual > 0.01, "or nobody is kneeling")

        var seen = try heights(twice, over: 1)
        twice.perform(.gather)
        seen += try heights(twice, over: after)
        twice.perform(.gather)
        seen += try heights(twice, over: 4)
        #expect(fastest(seen) < usual * 1.8)
        #expect(abs(try #require(seen.last) - seen[29]) < 0.05, "and on their feet again at the end of it")
    }

    /// At it already, they stay at it, and for as long again.
    @Test func askedAgainTheyStayDown() throws {
        let person = try #require(Person(.woman, in: .module))
        let standing = try #require(try heights(person, over: 1).last)
        person.perform(.gather)
        let down = try #require(try heights(person, over: 1.4).last)
        #expect(down < standing - 0.4)
        person.perform(.gather)
        #expect(try #require(try heights(person, over: 0.8).max()) < down + 0.12)
    }

    /// Out on their feet, they still end up on the ground.
    @Test(arguments: Person.Who.allCases) func whoeverPassesOutWalkingGoesDown(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        func walk(_ speed: Double, _ seconds: Double) throws -> Float {
            for _ in 0..<Int(seconds / Self.frame) { person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 } }
            return try #require(person.mouth).y
        }
        let upright = try walk(2.4, 1)
        person.perform(.fall)
        // The legs go on for a moment, the way they do.
        _ = try walk(1.6, 0.2)
        #expect(try walk(0, 2.5) < upright - 0.4)
    }

    // MARK: - What there is to hear of them

    /// So many frames at a speed, what was heard in each, and how far each foot was
    /// off the ground in it: its heel or its toe, whichever was nearer to as low as
    /// it ever goes.
    private func went(_ person: Person, _ speeds: [Double]) throws -> (heard: [Person.Sounds], up: [SIMD2<Float>]) {
        let joints = try ["L Foot", "L Toe0", "R Foot", "R Toe0"].map { try #require(person.node.childNode(withName: "Bip01 " + $0, recursively: true)) }
        var heard: [Person.Sounds] = [], heights: [[Float]] = []
        for speed in speeds {
            heard.append(person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 })
            heights.append(joints.map(\.simdWorldPosition.y))
        }
        let lowest = joints.indices.map { joint in heights.map { $0[joint] }.min()! }
        return (heard, heights.map { SIMD2(min($0[0] - lowest[0], $0[1] - lowest[1]), min($0[2] - lowest[2], $0[3] - lowest[3])) })
    }

    /// **A foot is heard when it is seen to land**, and every one of them is: two to
    /// a stride, walking and running, fresh and worn out, on two bodies that do it
    /// each in their own way.
    @Test(arguments: Person.Who.allCases, [(1.0, false), (1.0, true), (2.8, false)])
    func aFootIsHeardWhenItIsSeenToLand(who: Person.Who, going: (speed: Double, isWeary: Bool)) throws {
        let person = try #require(Person(who, in: .module))
        person.isWeary = going.isWeary
        _ = try went(person, Array(repeating: going.speed, count: 120))
        let (heard, up) = try went(person, Array(repeating: going.speed, count: 300))
        let steps = heard.indices.filter { heard[$0].feet > 0 }
        for step in steps where step > 5 {
            #expect(heard[step].feet == 1)
            let isLanding = [0, 1].contains { foot in up[step][foot] < 0.03 && up[step - 4][foot] > up[step][foot] + 0.01 }
            #expect(isLanding, "frame \(step): \(up[(step - 5)...step])")
        }
        // As many as there were, counted from the other end: each time a foot was
        // well up and then down again.
        let landings = [0, 1].map { foot in
            var isUp = false, count = 0
            for height in up {
                if height[foot] > 0.06 { isUp = true } else if isUp, height[foot] < 0.02 { (isUp, count) = (false, count + 1) }
            }
            return count
        }.reduce(0, +)
        #expect(landings > 10)
        #expect(abs(steps.count - landings) <= 1, "\(steps.count) heard, \(landings) seen")
    }

    /// Breaking into a run and falling back out of it, left and right still take
    /// turns: never two at once, and never a gap where one was missed.
    @Test(arguments: Person.Who.allCases) func noStepIsLostOnTheWayToARun(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        let speeds = (0..<600).map { 1.9 - 0.9 * cos(Double($0) / 40) }
        _ = try went(person, Array(repeating: 1, count: 60))
        let heard = try went(person, speeds).heard
        let steps = heard.indices.filter { heard[$0].feet > 0 }, gaps = zip(steps, steps.dropFirst()).map { $1 - $0 }
        #expect(gaps.min()! >= 8 && gaps.max()! <= 26, "\(gaps)")
        #expect(steps.allSatisfy { heard[$0].feet == 1 })
        #expect(steps.contains { heard[$0].hurry < 0.05 } && steps.contains { heard[$0].hurry > 0.8 })
    }

    @Test func nobodyIsHeardStandingStill() throws {
        let person = try #require(Person(.woman, in: .module))
        #expect(try went(person, Array(repeating: 0, count: 300)).heard.allSatisfy { $0 == Person.Sounds() })
        _ = try went(person, Array(repeating: 1.5, count: 40))
        #expect(try went(person, Array(repeating: 0, count: 300)).heard.dropFirst(15).allSatisfy { $0.feet == 0 })
    }

    /// Whoever stops in the middle of a step puts that foot down as well.
    @Test(arguments: Person.Who.allCases) func theLastFootComesDownToo(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        var stops = 0
        for frames in 40..<148 {
            let (_, up) = try went(person, Array(repeating: 1, count: frames) + Array(repeating: 0, count: 1))
            let height = up[up.count - 1], isMidStep = max(height.x, height.y) > 0.05
            let (heard, after) = try went(person, Array(repeating: 0, count: 60))
            let steps = heard.indices.filter { heard[$0].feet > 0 }
            guard isMidStep else { #expect(steps.count <= 1); continue }
            stops += 1
            #expect(steps.count == 1, "stopped after \(frames)")
            guard let step = steps.first else { continue }
            #expect(max(after[step].x, after[step].y) < 0.03, "stopped after \(frames), heard with it \(after[step]) up")
            #expect(step < 14)
        }
        #expect(stops > 5, "or there is nothing here to hear")
    }

    /// Put down somewhere else in the middle of a run, they stand there. The foot
    /// that was in the air was in the air over there, and is not heard here when they
    /// set off again either.
    @Test(arguments: Person.Who.allCases) func whoeverIsPutBackOnTheirFeetTakesNoStep(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        for frames in 40..<62 {
            _ = try went(person, Array(repeating: 2.8, count: frames))
            person.getUp()
            #expect(try went(person, Array(repeating: 0, count: 30)).heard.allSatisfy { $0 == Person.Sounds() }, "after \(frames)")
            #expect(try went(person, Array(repeating: 1, count: 3)).heard.allSatisfy { $0.feet == 0 }, "setting off after \(frames)")
        }
    }

    /// The frames in which their hands got to it.
    private func reached(_ person: Person, _ seconds: Double, at speed: Double = 0) throws -> [Double] {
        let heard = try went(person, Array(repeating: speed, count: Int(seconds / Self.frame))).heard
        return heard.indices.filter { heard[$0].isAtIt }.map { Double($0) * Self.frame }
    }

    /// Down on one knee first, and only then are they at it.
    @Test(arguments: [Person.Act.gather, .tend]) func theHandsGetThereOnce(act: Person.Act) throws {
        let person = try #require(Person(.man, in: .module))
        #expect(try reached(person, 1) == [])
        person.perform(act)
        let times = try reached(person, 5)
        #expect(times.count == 1)
        #expect((0.6...1.1).contains(times.first ?? 0), "\(times)")
    }

    /// Asked again while they are at it, they do it again, and at once.
    @Test func askedAgainTheHandsAreThereAlready() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.gather)
        #expect(try reached(person, 1.3).count == 1)
        person.perform(.gather)
        let again = try reached(person, 3)
        #expect(again.count == 1 && again[0] < 0.1, "\(again)")
    }

    /// Off again before their hands were there, they do it in passing. They have
    /// what they pressed for, and it must not happen without a sound.
    @Test func whoWalksOnDoesItInPassing() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.gather)
        #expect(try reached(person, 0.4) == [])
        person.leave()
        #expect(!person.isBusy)
        #expect(try reached(person, 3, at: 1) == [0])

        // Not when it has been done already.
        person.perform(.gather)
        #expect(try reached(person, 1.3).count == 1)
        person.leave()
        #expect(!person.isBusy)
        #expect(try reached(person, 3, at: 1) == [])
    }

    /// Nobody gets up from a fall by leaning on the stick.
    @Test func nobodyWalksOffFromAFall() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.fall)
        _ = try heights(person, over: 0.3)
        person.leave()
        #expect(person.isBusy)
        #expect(try reached(person, 1) == [])
    }

    /// Going down for good is not getting to anything.
    @Test func whoFallsHasNothingInTheirHands() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.fall)
        #expect(try reached(person, 4) == [])
    }
}
