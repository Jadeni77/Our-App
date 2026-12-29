import Foundation
import Testing
@testable import FarshoreKit

/// What the view does of itself: it comes round to where there is something to be seen of what they do, and
/// the ground is felt in it when a tree comes down.
struct VantageTests {
    /// Somebody who faces that way, seen from there, and picture by picture where the view is turned to of itself.
    private func turned(_ sight: Vantage.Sight = .tree, facing: Double, looking: Double, for seconds: Double = 4, frame: Double = 1.0 / 60) -> [Double] {
        var vantage = Vantage()
        vantage.attend(sight, facing: facing, looking: looking)
        return [vantage.turned] + (0..<Int(seconds / frame)).map { _ in
            vantage.step(frame)
            return vantage.turned
        }
    }

    /// **From right behind them their own back is in front of the notch.** So it goes round to their right
    /// hand, which is where the axe comes from, and the tree is still in the picture.
    @Test func itComesRoundToTheirRightHand() {
        let turned = turned(facing: 0.3, looking: 0.3), end = turned.last!
        #expect((0.35...0.7).contains(end), "\(end)")
        // The camera is behind whatever it looks at. More to the left is where it looks, so it stands to the right.
        let looking = 0.3 + end, eye = SIMD2(-sin(looking), -cos(looking)), right = SIMD2(-cos(0.3), sin(0.3))
        #expect((eye * right).sum() > 0.3)
        // Whichever way they face, and across the turn from half a circle to minus half a circle.
        #expect(abs(self.turned(facing: 3.1, looking: -3.1).last! - (end - 2 * (.pi - 3.1))) < 1e-6)
    }

    /// Nobody is to notice it begin or stop. And it stays there: a view that turns back by itself takes them by
    /// surprise twice.
    @Test func itGoesGentlyAndStays() {
        let turned = turned(facing: 0, looking: 0), steps = zip(turned.dropFirst(), turned).map { $0 - $1 }
        #expect(turned[0] == 0 && steps.allSatisfy { $0 >= 0 && $0 < 0.012 }, "\(steps.max()!) in one picture")
        #expect(steps[0] < 0.001 && steps.last! == 0)
        let there = turned.firstIndex(of: turned.last!)!
        #expect((60...150).contains(there), "after \(there) pictures")
    }

    /// It does not matter how many pictures there are in a second.
    @Test(arguments: [Vantage.Sight.tree, .hands(.axe), .hands(.spear), .fire]) func itEndsInTheSamePlaceHoweverFewPicturesThereAre(for sight: Vantage.Sight) {
        #expect(turned(sight, facing: 0, looking: 0.2, frame: 0.1).last! == turned(sight, facing: 0, looking: 0.2).last!)
    }

    /// Whoever has turned the view to see something else is not turned away from it: a little, and from right
    /// in front of them not at all.
    @Test func itGoesOnlyALittleWay() {
        for looking in stride(from: -Double.pi, through: .pi, by: 0.1) { #expect(abs(turned(facing: 0, looking: looking).last!) <= 0.7, "from \(looking)") }
        for looking in [Double.pi, -2.6, 2.7] { #expect(turned(facing: 0, looking: looking).last! == 0, "from \(looking)") }
        // Where it is to be already it stays.
        let best = turned(facing: 0, looking: 0).last!
        #expect(abs(turned(facing: 0, looking: best).last!) < 1e-9)
    }

    /// The next tree is another one, and begins from where the view is by then.
    @Test func itGoesOnFromWhereItIs() {
        var vantage = Vantage()
        vantage.attend(.tree, facing: 0, looking: 0)
        for _ in 0..<240 { vantage.step(1.0 / 60) }
        let first = vantage.turned
        // They have turned right round since, and look past themselves as before.
        vantage.attend(.tree, facing: 2, looking: 2 + first)
        for _ in 0..<240 { vantage.step(1.0 / 60) }
        #expect(abs(vantage.turned - first) < 1e-9)
        vantage.attend(.tree, facing: 2, looking: 2)
        #expect(vantage.turned == first, "it jumps")
        for _ in 0..<240 { vantage.step(1.0 / 60) }
        #expect(abs(vantage.turned - 2 * first) < 1e-9)
    }

    // MARK: - Their hands

    /// **What they have in their hands is right in front of them**, and from behind there is nothing of it to be
    /// seen. So for that it goes round to one side of them, whichever it is on already.
    @Test func itGoesToTheirSideForWhatTheyHaveInTheirHands() {
        func end(from looking: Double) -> Double { looking + turned(.hands(.axe), facing: 0, looking: looking).last! }
        for looking in [0, 0.4, -0.2, 0.9] { #expect((0.9...1.2).contains(end(from: looking)), "from \(looking) to \(end(from: looking))") }
        for looking in [-0.5, -0.9] { #expect((0.9...1.2).contains(-end(from: looking)), "from \(looking) to \(end(from: looking))") }
        // Farther round there is even more to be seen of it, and from the front all of it.
        for looking in [1.3, 2.4, -1.6, .pi] { #expect(end(from: looking) == looking, "from \(looking)") }
        // Whichever way they face.
        #expect(abs(turned(.hands(.axe), facing: 3.1, looking: -3.1).last! - turned(.hands(.axe), facing: 0, looking: 2 * (.pi - 3.1)).last!) < 1e-6)
        let way = turned(.hands(.axe), facing: 0, looking: 0), steps = zip(way.dropFirst(), way).map { $0 - $1 }
        #expect(steps.allSatisfy { $0 >= 0 && $0 < 0.02 } && steps[0] < 0.002, "\(steps.max()!) in one picture")
    }

    /// **The end of a spear that they work on is on their left**, and the long rest of it goes past their right side, toward whoever looks from
    /// there. So for a spear the view goes to their left, and a little farther round: from there their arm is not in front of the point.
    @Test func itGoesToTheirLeftForASpear() {
        func end(from looking: Double) -> Double { looking + turned(.hands(.spear), facing: 0, looking: looking).last! }
        // More to the right is where it looks, so it stands to their left.
        let looking = end(from: 0), eye = SIMD2(-sin(looking), -cos(looking)), left = SIMD2(1.0, 0)
        #expect((eye * left).sum() > 0.9)
        for looking in [0, -0.4, 0.2, -0.9] { #expect((1.2...1.4).contains(-end(from: looking)), "from \(looking) to \(end(from: looking))") }
        for looking in [0.5, 0.9] { #expect((1.2...1.4).contains(end(from: looking)), "from \(looking) to \(end(from: looking))") }
        for looking in [-1.5, -2.4, 1.6, .pi] { #expect(end(from: looking) == looking, "from \(looking)") }
        let way = turned(.hands(.spear), facing: 0, looking: 0), steps = zip(way.dropFirst(), way).map { $1 - $0 }
        #expect(steps.allSatisfy { $0 >= 0 && $0 < 0.022 } && steps[0] < 0.002, "\(steps.max()!) in one picture")
    }

    /// **Whoever sits at a fire has that in front of them**, and what is on their stick between it and their face. That can be seen from either side, so
    /// it goes to the one that it is on already, and closer.
    @Test func itGoesToEitherSideOfWhoeverSitsAtAFire() {
        func end(from looking: Double) -> Double { looking + turned(.fire, facing: 0, looking: looking).last! }
        for looking in [0, 0.3, 1.1] { #expect((1.1...1.4).contains(end(from: looking)), "from \(looking) to \(end(from: looking))") }
        for looking in [-0.1, -0.6, -1.1] { #expect((1.1...1.4).contains(-end(from: looking)), "from \(looking) to \(end(from: looking))") }
        for looking in [1.5, 2.4, -1.6, .pi] { #expect(end(from: looking) == looking, "from \(looking)") }
        var vantage = Vantage()
        vantage.attend(.fire, facing: 0, looking: 2)
        for _ in 0..<180 { vantage.step(1.0 / 60) }
        #expect(vantage.near == 1 && vantage.turned == 0, "from there everything can be seen, only not so well")
    }

    /// **And it comes closer**, until they are done. Then it goes back to where it was, but for the side: one that
    /// turned back as well would take them by surprise twice. For a tree it stays where it is, because a tree is
    /// big enough.
    @Test func itComesCloserToTheirHands() {
        var vantage = Vantage()
        func step(_ seconds: Double) -> [Double] { (0..<Int(seconds * 60)).map { _ in vantage.step(1.0 / 60); return vantage.near } }
        vantage.attend(.tree, facing: 0, looking: 0)
        #expect(step(3).allSatisfy { $0 == 0 })
        vantage.attend(.hands(.axe), facing: 0, looking: vantage.turned)
        #expect(vantage.near == 0)
        let come = step(3), side = vantage.turned
        #expect(come.last! == 1)
        // They walk off, before it is there and after it.
        vantage.leave()
        let gone = step(3)
        #expect(gone.last! == 0 && vantage.turned == side)
        vantage.attend(.hands(.spear), facing: 0, looking: 0)
        let half = step(0.7)
        vantage.leave()
        let back = step(3)
        #expect((0.2...0.9).contains(half.last!) && back.last! == 0)
        for way in [[0] + come, [1] + gone, half + back] {
            let steps = zip(way.dropFirst(), way).map { $0 - $1 }, starts = zip(steps.dropFirst(), steps).map { abs($0 - $1) }
            #expect(steps.allSatisfy { abs($0) < 0.025 } && starts.max()! < 0.002, "\(steps.map(abs).max()!) in one picture, and \(starts.max()!) more than in the one before")
        }
    }

    // MARK: - The ground

    /// Down and up again a few times, and over before it is a nuisance.
    @Test func theGroundIsFelt() {
        var jolt = Jolt()
        #expect(jolt.up == 0 && jolt.roll == 0)
        jolt.hit()
        #expect(jolt.up == 0 && jolt.roll == 0, "it begins with a jump")
        var ups: [Double] = [], rolls: [Double] = []
        for _ in 0..<60 {
            jolt.step(1.0 / 60)
            ups.append(jolt.up)
            rolls.append(jolt.roll)
        }
        #expect((0.01...0.05).contains(ups.map(abs).max()!) && ups.min()! < 0 && ups.max()! > 0, "\(ups.map(abs).max()!) m")
        #expect((0.001...0.012).contains(rolls.map(abs).max()!))
        #expect(ups[45...].allSatisfy { $0 == 0 } && rolls[45...].allSatisfy { $0 == 0 }, "it goes on")
    }
}
