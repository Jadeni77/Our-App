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
}
