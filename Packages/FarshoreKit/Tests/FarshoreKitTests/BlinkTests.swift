import Foundation
import Testing
@testable import FarshoreKit

/// The moment that nobody sees: `Blink`.
struct BlinkTests {
    /// Picture by picture until it is over: how dark it was in each, and in which of them it was done.
    private func look(_ picture: Double, leavingAfter: Double = .infinity) -> (dark: [Double], done: [Int]) {
        var blink = Blink(.deer(4)), dark: [Double] = [], done: [Int] = []
        for n in 0..<1_000 where !blink.isOver {
            if Double(n) * picture >= leavingAfter { blink.leave() }
            if blink.step(picture) { done.append(n) }
            dark.append(blink.dark)
        }
        return (dark, done)
    }

    /// **It is done once, and nobody can see that.** However long a picture takes.
    @Test(arguments: [1.0 / 120, 1.0 / 60, 1.0 / 30, 0.1, 0.25]) func itIsDoneOnceInTheDark(picture: Double) throws {
        let (dark, done) = look(picture), n = try #require(done.first)
        #expect(done.count == 1 && dark[n] == 1 && dark[min(n + 1, dark.count - 1)] == 1, "\(done)")
        #expect(dark.last == 0 && dark.count < 1_000)
        // It gets dark, stays so for a moment, and then it gets light, each of it once.
        let first = try #require(dark.firstIndex(of: 1)), last = try #require(dark.lastIndex(of: 1))
        #expect(dark[first...last].allSatisfy { $0 == 1 })
        #expect(zip(dark[..<first], dark[1...first]).allSatisfy { $0 < $1 } && zip(dark[last...], dark[(last + 1)...]).allSatisfy { $0 > $1 })
    }

    /// Nobody has to wait for it: not two seconds go by. And it does not come as a blow.
    @Test func itIsSoonOver() throws {
        let (dark, done) = look(1.0 / 60), steps = zip(dark, dark.dropFirst()).map { abs($0 - $1) }.max()!, first = try #require(done.first)
        #expect((72...108).contains(dark.count) && (15...30).contains(first), "\(dark.count) pictures, and it is done after \(first)")
        #expect(steps < 0.06, "\(steps) from one picture to the next")
    }

    /// **Whoever thinks better of it as it gets dark has not done it**, and it gets light again from there.
    @Test func whoLeavesHasNotDoneIt() {
        let (dark, done) = look(1.0 / 60, leavingAfter: 0.2), most = dark.max()!
        #expect(done.isEmpty && (0.4...0.7).contains(most) && dark.last == 0 && Double(dark.count) / 60 < 0.8, "\(most)")
        // By then it is too late for that.
        let late = look(1.0 / 60, leavingAfter: 0.5)
        #expect(late.done.count == 1 && late.dark == look(1.0 / 60).dark)
    }
}
