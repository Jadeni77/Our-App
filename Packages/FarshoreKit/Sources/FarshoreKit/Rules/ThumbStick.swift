import Foundation

/// A stick under whichever thumb, wherever it comes down.
///
/// There is no stick painted on the screen to find with a thumb you are not
/// looking at: the first place it touches is the middle, and if it slides past
/// the edge the middle comes along behind it — so turning back is always one
/// short move away and never a long slide home.
///
/// In points, with y growing downwards, as the screen has them.
struct ThumbStick: Equatable {
    /// From the middle to flat out.
    static let reach = 54.0
    /// The share of that in the middle that means nothing. A resting thumb is
    /// not a decision.
    static let slack = 0.12
    /// Pushed at least this far, you are running and not walking.
    static let running = 0.9

    private(set) var middle: SIMD2<Double>
    private(set) var thumb: SIMD2<Double>

    init(at point: SIMD2<Double>) {
        middle = point
        thumb = point
    }

    mutating func move(to point: SIMD2<Double>) {
        thumb = point
        let off = thumb - middle, length = (off.x * off.x + off.y * off.y).squareRoot()
        if length > Self.reach { middle = thumb - off / length * Self.reach }
    }

    /// `(x: right, y: forward)`, never longer than 1. Forward is up the screen.
    var push: SIMD2<Double> {
        let off = (thumb - middle) / Self.reach
        let length = (off.x * off.x + off.y * off.y).squareRoot()
        guard length > Self.slack else { return .zero }
        let strength = min((length - Self.slack) / (1 - Self.slack), 1)
        return SIMD2(off.x, -off.y) / length * strength
    }

    var isRunning: Bool {
        let push = push
        return (push.x * push.x + push.y * push.y).squareRoot() >= Self.running
    }
}
