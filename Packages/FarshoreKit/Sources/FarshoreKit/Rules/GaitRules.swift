import Foundation

/// How a speed becomes a way of walking.
///
/// The one promise here is that **feet do not slide**: every metre covered is a
/// metre of stride, whatever the mixture of standing, walking and running it
/// was covered in. A walk that plays at its own pace while the ground goes by at
/// another is the first thing anybody notices about a cheap game.
public enum GaitRules {
    /// A walk or a run as it was recorded: how fast, and how far each stride went.
    public struct Pace: Equatable, Sendable {
        public let speed: Double
        public let stride: Double

        public init(speed: Double, stride: Double) {
            self.speed = speed
            self.stride = stride
        }
    }

    public struct Gait: Equatable, Sendable {
        /// 0 is standing, 1 is fully under way.
        public var moving: Double
        /// 0 is walking, 1 is running.
        public var running: Double
        /// Metres one whole stride covers in this mixture.
        public var stride: Double
    }

    public static func gait(speed: Double, walk: Pace, run: Pace) -> Gait {
        let running = min(max((speed - walk.speed) / max(run.speed - walk.speed, 0.01), 0), 1)
        let t = min(max(speed / (walk.speed * 0.8), 0), 1)
        let moving = t * t * (3 - 2 * t)
        // Mixed half and half with standing still, a stride is half as long.
        // The floor stops a crawl from becoming a blur of tiny steps.
        let reach = max(moving, 0.45)
        return Gait(moving: moving, running: running,
                    stride: (walk.stride + (run.stride - walk.stride) * running) * reach)
    }

    /// Where in the stride you are after going `distance` further. 0…1.
    public static func advance(_ phase: Double, by distance: Double, stride: Double) -> Double {
        guard stride > 0 else { return phase }
        let next = phase + distance / stride
        return next - floor(next)
    }

    /// Part of the way from one moment of the stride to another, the short way
    /// round: from just before the end of it to just after the beginning is not by
    /// way of the middle.
    static func between(_ one: SIMD2<Double>, _ other: SIMD2<Double>, _ part: Double) -> SIMD2<Double> {
        let apart = other - one
        return one + (apart - apart.rounded(.toNearestOrEven)) * part
    }

    /// Two feet, and whether each of them is on the ground. It is how a footstep
    /// is heard when a foot is seen to land.
    ///
    /// Running, a foot lands later in the stride than it does walking, so the
    /// moment moves while somebody breaks into a run. That is why a foot that has
    /// been heard is not listened for again until it is well up in the air.
    struct Feet {
        private var isDown = [true, true]

        /// How many came down just now.
        ///
        /// - Parameter landing: when each does, left and then right, as a share of
        ///   the stride.
        mutating func move(to phase: Double, landing: SIMD2<Double>) -> Int {
            var landed = 0
            for foot in isDown.indices {
                let since = phase - landing[foot] - floor(phase - landing[foot])
                if !isDown[foot], since < 0.4 {
                    isDown[foot] = true
                    landed += 1
                } else if (0.5..<0.85).contains(since) {
                    isDown[foot] = false
                }
            }
            return landed
        }

        /// Both on the ground, whatever they were in the middle of.
        ///
        /// - Returns: how many had to be put there.
        mutating func stand() -> Int {
            defer { isDown = [true, true] }
            return isDown.filter { !$0 }.count
        }
    }
}
