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
}
