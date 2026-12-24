import Foundation

/// Decides how finely the island is drawn, from how long it takes to draw it.
///
/// Nobody can say in advance what a phone can do: the same one is slower in a
/// warm hand in July. A picture that is a little soft is not noticed and one
/// that stutters is, so when frames start coming late the picture is what gives.
///
/// Nothing is known about how much *room* there is, because frames are never
/// early: the screen asks for them at a fixed rate. So going back up is a
/// question that can only be asked by trying, and a step that has been tried and
/// was too much is not tried again.
struct FrameGovernor: Equatable, Sendable {
    /// Shares of the screen's own resolution, each way.
    static let steps = [1.0, 0.85, 0.72, 0.6]
    /// Seconds in each judgement: long enough that one hitch does not decide it.
    private static let window = 1.5
    /// How long it has to go well before more is asked of it.
    private static let patience = 25.0

    /// Seconds a frame is meant to take.
    private(set) var target: Double

    private(set) var step = 0
    private var time = 0.0
    private var frames = 0
    private var late = 0
    private var calm = 0.0
    private var tooMuch: Int?
    /// Whether the step it is on is one it has just gone back up to.
    private var isTrying = false

    init(target: Double) { self.target = target }

    var sharpness: Double { Self.steps[step] }

    /// A different pace is a different question, and none of the old answers
    /// apply to it.
    mutating func expect(_ seconds: Double) {
        if seconds != target { self = FrameGovernor(target: seconds) }
    }

    mutating func note(frame seconds: Double) {
        // A pause, a phone call, the first sight of something new: not the pace
        // the game is running at.
        guard seconds > 0, seconds < 0.25 else { return }
        time += seconds
        frames += 1
        guard time >= Self.window else { return }
        let pace = time / Double(frames)
        time = 0
        frames = 0

        if pace > target * 1.2 {
            calm = 0
            late += 1
            guard late >= 2, step < Self.steps.count - 1 else { return }
            if isTrying { tooMuch = step }
            step += 1
            late = 0
            isTrying = false
        } else {
            late = 0
            calm += Self.window
            guard calm >= Self.patience else { return }
            calm = 0
            isTrying = false
            if step > 0, step - 1 != tooMuch {
                step -= 1
                isTrying = true
            }
        }
    }
}
