import Foundation

/// A finger turning the view.
///
/// **It reports how far it has moved since it was last asked, and never how far
/// it has come.** A drag that reports its whole length on every event is
/// *integrated* by whoever adds those up: hold the finger still and the world
/// keeps spinning, and the same swipe turns you twice as far on a screen that
/// reports twice as often. That was a real bug here, invisible in a view and
/// obvious in a test, which is why this is a type of its own.
///
/// One for each touch, so there is no last drag for the next one to start from.
struct LookFinger {
    /// Radians of turn per point of finger.
    ///
    /// Roughly: a full swipe across an iPhone's short side turns you about 112°,
    /// so looking behind you is two easy strokes. Slower than a shooter, because
    /// this is a walking game seen from over somebody's shoulder and not a gun
    /// sight.
    static let radiansPerPoint = 0.005
    /// Up and down there is only so far to go, and overshooting it is worse.
    static let pitchShare = 0.7

    private var last: SIMD2<Double>
    private var trail: [(at: SIMD2<Double>, when: Double)]

    init(at point: SIMD2<Double>, when: Double) {
        last = point
        trail = [(point, when)]
    }

    /// Points moved since the last time.
    mutating func move(to point: SIMD2<Double>, when: Double) -> SIMD2<Double> {
        let moved = point - last
        last = point
        trail.append((point, when))
        trail.removeAll { when - $0.when > 0.1 }
        return moved
    }

    /// Points a second, over the last tenth of one. Nothing if it had come to
    /// rest before it was lifted, which is somebody who has finished turning.
    func speed(when now: Double) -> SIMD2<Double> {
        let recent = trail.filter { now - $0.when <= 0.1 }
        guard let first = recent.first, let end = recent.last, end.when - first.when > 0.005 else { return .zero }
        return (end.at - first.at) / (end.when - first.when)
    }

    /// What a movement of the finger does to the view. Dragging right swings the
    /// view right, which is the world going the other way; dragging down looks
    /// down.
    static func turn(_ moved: SIMD2<Double>, speed: Double = 1, isInverted: Bool = false) -> (heading: Double, pitch: Double) {
        (heading: -moved.x * radiansPerPoint * speed,
         pitch: moved.y * radiansPerPoint * pitchShare * speed * (isInverted ? -1 : 1))
    }
}
