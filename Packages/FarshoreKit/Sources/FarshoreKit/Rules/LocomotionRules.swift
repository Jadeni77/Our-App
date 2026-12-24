import Foundation

/// How input becomes movement. Pure, so it can be tested without a scene.
public enum LocomotionRules {
    /// Metres per second. A 512 m island is then ~3 minutes corner to corner,
    /// which is the "crossable in a couple of minutes" the design asks for.
    public static let walkSpeed: Double = 2.8

    /// Input is `(x: strafe, y: forward)` in the range −1…1.
    ///
    /// **Clamped to a unit disc, never normalised unconditionally.** Normalising
    /// every input would turn a thumb half-over into a full-speed run; leaving
    /// it unclamped would make diagonal movement √2 times faster than straight,
    /// which quietly makes running diagonally the correct way to play.
    public static func displacement(input: SIMD2<Double>, heading: Double, dt: Double) -> SIMD2<Double> {
        let length = sqrt(input.x * input.x + input.y * input.y)
        guard length > 0 else { return SIMD2(0, 0) }
        let scaled = length > 1 ? input / length : input

        // `FollowCamera`'s forward is `(sin heading, cos heading)`, so
        // screen-right is `cross(forward, up) = (-cos heading, sin heading)`
        // for a right-handed world with `up = (0, 1, 0)` — strafe has to
        // point there, not at its negative, or the stick and the screen
        // disagree about which way is right at every heading.
        let cosine = cos(heading), sine = sin(heading)
        let worldX = -scaled.x * cosine + scaled.y * sine
        let worldZ = scaled.x * sine + scaled.y * cosine
        return SIMD2(worldX * walkSpeed * dt, worldZ * walkSpeed * dt)
    }

    /// How quickly a body answers the thumb. A tenth of a second or so: long
    /// enough that starting and stopping have some weight to them, short enough
    /// that nobody ever feels they are waiting.
    public static func velocity(_ current: SIMD2<Double>, toward wanted: SIMD2<Double>, dt: Double) -> SIMD2<Double> {
        let next = current + (wanted - current) * (1 - exp(-dt / 0.085))
        let isStopping = wanted == .zero && (next.x * next.x + next.y * next.y).squareRoot() < 0.05
        return isStopping ? .zero : next
    }

    /// Metres of water you will walk into. Chest-deep: this is a survival game
    /// about an island, and there is nothing out there yet to swim to.
    public static let wadingDepth: Double = 1.15

    /// Water is slow, and slower the more of you is in it.
    public static func wadingFactor(depth: Double) -> Double {
        1 - 0.55 * min(max(depth / wadingDepth, 0), 1)
    }

    /// Uphill costs speed; downhill is free but never a bonus.
    ///
    /// Downhill deliberately does not speed you up: it would make the fastest
    /// route across the island a series of descents, and reward a kind of
    /// movement nobody is trying to encourage.
    public static func slopeFactor(from: Double, to: Double, over distance: Double) -> Double {
        guard distance > 0 else { return 1 }
        let gradient = (to - from) / distance
        guard gradient > 0 else { return 1 }
        return max(0.1, 1 - gradient * 0.9)
    }
}
