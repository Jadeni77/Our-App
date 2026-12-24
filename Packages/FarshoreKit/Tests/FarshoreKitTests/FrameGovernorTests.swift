import Testing
@testable import FarshoreKit

/// Drawing less finely rather than stuttering, and never hunting back and forth.
struct FrameGovernorTests {
    private let pace = 1.0 / 30

    private func run(_ governor: inout FrameGovernor, for seconds: Double, at frame: (Double) -> Double) {
        var time = 0.0
        while time < seconds {
            let took = frame(governor.sharpness)
            governor.note(frame: took)
            time += took
        }
    }

    @Test func aPhoneThatKeepsUpIsLeftAlone() {
        var governor = FrameGovernor(target: pace)
        run(&governor, for: 300) { _ in pace }
        #expect(governor.sharpness == 1)
    }

    @Test func aPhoneThatCannotKeepUpIsAskedForLess() {
        var governor = FrameGovernor(target: pace)
        run(&governor, for: 20) { _ in pace * 1.6 }
        #expect(governor.sharpness < 1)
        run(&governor, for: 60) { _ in pace * 1.6 }
        #expect(governor.sharpness == FrameGovernor.steps.last, "and never for less than the last step")
    }

    /// One hitch is not a slow phone: the first sight of something, a
    /// notification, a second in the background.
    @Test func aHitchChangesNothing() {
        var governor = FrameGovernor(target: pace)
        for _ in 0..<10 {
            run(&governor, for: 5) { _ in pace }
            governor.note(frame: 0.2)
            // A call, and then the message about it.
            governor.note(frame: 4)
            governor.note(frame: 9)
        }
        #expect(governor.sharpness == 1)
    }

    /// **It settles.** A phone that can manage 0.85 and not 1 must end up at 0.85
    /// and stay there; going up to find out and coming back down, for ever, would
    /// be a picture that changes under you every half a minute.
    @Test func itStopsAskingForWhatWasTooMuch() {
        var governor = FrameGovernor(target: pace)
        let phone = { (sharpness: Double) in sharpness > 0.9 ? pace * 1.5 : pace }
        run(&governor, for: 200, at: phone)
        #expect(governor.sharpness == 0.85)
        var changes = 0, last = governor.sharpness
        run(&governor, for: 1_200) { sharpness in
            if sharpness != last { changes += 1; last = sharpness }
            return phone(sharpness)
        }
        #expect(changes == 0)
    }

    /// A phone that was only warm gets its picture back.
    @Test func itComesBackWhenThePhoneDoes() {
        var governor = FrameGovernor(target: pace)
        run(&governor, for: 6) { _ in pace * 1.5 }
        #expect(governor.sharpness < 1)
        run(&governor, for: 200) { _ in pace }
        #expect(governor.sharpness == 1)
    }

    /// Sixty frames a second is another question, and thirty's answers are not
    /// answers to it.
    @Test func aNewPaceStartsAgain() {
        var governor = FrameGovernor(target: pace)
        run(&governor, for: 60) { _ in pace * 1.6 }
        governor.expect(pace)
        #expect(governor.sharpness < 1, "the same pace changes nothing")
        governor.expect(1.0 / 60)
        #expect(governor.sharpness == 1)
    }
}
