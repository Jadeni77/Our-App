import Foundation
import simd

/// Everything the time of day decides about how the island looks, as one value.
///
/// The sky, the light, the sea and the exposure all read this and
/// nothing else, so they cannot disagree about what time it is — a warm sky
/// over a noon-lit beach is what that disagreement looks like. A pure function
/// of `SessionClock.timeOfDay`, so any moment can be asked for and tested.
///
/// Colours are linear light, not sRGB, and may exceed 1: the camera decides
/// what is white.
public struct SkyState: Equatable, Sendable {
    /// Unit vectors, from the island toward each. East is +x, south is +z.
    var sun: SIMD3<Float>
    var moon: SIMD3<Float>

    var zenith: SIMD3<Float>
    var horizon: SIMD3<Float>
    /// The colour the sun stains the sky around it.
    var glow: SIMD3<Float>
    var cloudLit: SIMD3<Float>
    var cloudShade: SIMD3<Float>
    /// 0 by day, 1 in the middle of the night.
    var stars: Float
    /// How bright the sun's own disc is. Zero once it has set.
    var sunDisc: Float

    /// The one light that casts shadows: the sun by day, the moon by night.
    var key: SIMD3<Float>
    var keyColor: SIMD3<Float>
    /// SceneKit's unit, where 1,000 lights a white wall to white.
    var keyIntensity: Float
    /// How much of it there is on level ground, where 1 lights a white wall to white.
    var onTheGround: Float { keyIntensity / 1000 * max(key.y, 0) }
    /// What share of the light on level ground that is, 0 to 1. The rest comes from everywhere: `ambient`, and the sky that surfaces reflect, of which a level
    /// one gets 0.42 (measured).
    var sunshine: Float {
        func bright(_ color: SIMD3<Float>) -> Float { simd_dot(color, SIMD3(0.2126, 0.7152, 0.0722)) }
        let sun = onTheGround * bright(keyColor), rest = ambientIntensity / 1000 * bright(ambient) + environment * 0.42
        return sun / (sun + rest)
    }
    /// Light from everywhere else: the sky's own, and what bounces.
    var ambient: SIMD3<Float>
    var ambientIntensity: Float
    /// How strongly surfaces reflect the surrounding sky.
    var environment: Float

    /// Stops, added to the camera. The eye opens at night, but not all the way.
    var exposure: Float

    public init(timeOfDay: Double) {
        let time = timeOfDay - floor(timeOfDay)
        let next = Self.moments.firstIndex { $0.time > time } ?? Self.moments.count - 1
        let a = Self.moments[max(next - 1, 0)], b = Self.moments[next]
        let span = b.time - a.time
        let linear = span > 0 ? Float((time - a.time) / span) : 0
        let t = linear * linear * (3 - 2 * linear)

        sun = Self.sunDirection(timeOfDay: time)
        moon = Self.moonDirection(timeOfDay: time)
        zenith = simd_mix(a.zenith, b.zenith, .init(repeating: t))
        horizon = simd_mix(a.horizon, b.horizon, .init(repeating: t))
        glow = simd_mix(a.glow, b.glow, .init(repeating: t))
        cloudLit = simd_mix(a.cloudLit, b.cloudLit, .init(repeating: t))
        cloudShade = simd_mix(a.cloudShade, b.cloudShade, .init(repeating: t))
        ambient = simd_mix(a.ambient, b.ambient, .init(repeating: t))
        stars = simd_mix(a.stars, b.stars, t)
        ambientIntensity = simd_mix(a.ambientIntensity, b.ambientIntensity, t)
        environment = simd_mix(a.environment, b.environment, t)
        exposure = simd_mix(a.exposure, b.exposure, t)
        keyColor = simd_mix(a.keyColor, b.keyColor, .init(repeating: t))

        // The key light changes hands once the sun is under the sea and before
        // the moon is bright, and back again after the moon has faded: both are
        // at nothing there, so nobody sees the shadows jump from one side of
        // the island to the other.
        if time < Self.handover || time > Self.handback {
            key = sun
            keyIntensity = simd_mix(a.keyIntensity, b.keyIntensity, t) * simd_smoothstep(0, 0.08, sun.y)
        } else {
            key = moon
            keyColor = Self.moonlight.color
            keyIntensity = Self.moonlight.intensity
                * simd_smoothstep(Float(Self.handover), 0.82, Float(time)) * (1 - simd_smoothstep(0.915, Float(Self.handback), Float(time)))
        }
        sunDisc = simd_smoothstep(-0.05, 0.0, sun.y)
    }

    // MARK: - Where the lights are

    /// Rises in the east, stands high in the south, and sets in the west —
    /// straight into the landing bay, which was drawn to face it.
    ///
    /// It touches the horizon exactly when the clock says night, so "the sun
    /// has gone down" and `SessionClock.isNight` are the same event.
    static func sunDirection(timeOfDay time: Double) -> SIMD3<Float> {
        // 0 at dawn, 1 at dusk, and on past 1 to come back round by the next.
        let day = time <= SessionClock.duskFraction
            ? time / SessionClock.duskFraction
            : 1 + (time - SessionClock.duskFraction) / (1 - SessionClock.duskFraction)
        let around = day * .pi
        let height = sin(around) * (day <= 1 ? sin(58 * .pi / 180) : sin(40 * .pi / 180))
        let flat = (1 - height * height).squareRoot()
        // Leans south at midday; the small constant keeps the sunset a little
        // to the north of due west, over open water.
        let lean = day <= 1 ? 0.62 * sin(around) - 0.10 : -0.10
        let east = cos(around)
        let length = max((east * east + lean * lean).squareRoot(), 1e-6)
        return simd_normalize(SIMD3(Float(east / length * flat), Float(height), Float(lean / length * flat)))
    }

    /// Up in the south-east as the sun goes, and down over the bay by dawn.
    static func moonDirection(timeOfDay time: Double) -> SIMD3<Float> {
        let night = time > 0.5 ? (time - 0.70) / 0.34 : (time + 0.30) / 0.34
        let around = min(max(night, 0), 1) * .pi
        let height = sin(around) * 0.74
        let flat = (1 - height * height).squareRoot()
        let across = cos(around) * 0.8 - 0.45
        let south = 0.75
        let length = (across * across + south * south).squareRoot()
        return simd_normalize(SIMD3(Float(across / length * flat), Float(height), Float(south / length * flat)))
    }

    static let handover = 0.752
    static let handback = 0.972
    private static let moonlight: (color: SIMD3<Float>, intensity: Float) = ([0.54, 0.68, 1.0], 260)

    // MARK: - The day, moment by moment

    private struct Moment {
        var time: Double
        var zenith, horizon, glow, cloudLit, cloudShade: SIMD3<Float>
        var keyColor: SIMD3<Float>
        var keyIntensity: Float
        var ambient: SIMD3<Float>
        var ambientIntensity, environment, stars, exposure: Float
    }

    private static let moments: [Moment] = {
        let dawn = Moment(time: 0, zenith: [0.085, 0.16, 0.36], horizon: [0.92, 0.50, 0.32], glow: [1.5, 0.62, 0.24],
                          cloudLit: [1.25, 0.62, 0.42], cloudShade: [0.26, 0.23, 0.34],
                          keyColor: [1, 0.52, 0.27], keyIntensity: 1700,
                          ambient: [0.60, 0.62, 0.90], ambientIntensity: 300, environment: 0.62, stars: 0.05, exposure: 0.30)
        let morning = Moment(time: 0.07, zenith: [0.085, 0.23, 0.56], horizon: [0.72, 0.69, 0.66], glow: [0.9, 0.60, 0.34],
                             cloudLit: [1.25, 1.08, 0.92], cloudShade: [0.42, 0.45, 0.56],
                             keyColor: [1, 0.78, 0.55], keyIntensity: 2300,
                             ambient: [0.66, 0.76, 1.0], ambientIntensity: 360, environment: 1.05, stars: 0, exposure: 0.1)
        let day = Moment(time: 0.20, zenith: [0.055, 0.19, 0.54], horizon: [0.46, 0.65, 0.84], glow: [0.55, 0.50, 0.40],
                         cloudLit: [1.35, 1.32, 1.27], cloudShade: [0.50, 0.57, 0.68],
                         keyColor: [1, 0.945, 0.86], keyIntensity: 2800,
                         ambient: [0.62, 0.78, 1.0], ambientIntensity: 350, environment: 1.35, stars: 0, exposure: 0.02)
        var afternoon = day; afternoon.time = 0.50
        let golden = Moment(time: 0.63, zenith: [0.075, 0.19, 0.47], horizon: [0.95, 0.66, 0.40], glow: [1.5, 0.72, 0.28],
                            cloudLit: [1.5, 0.98, 0.62], cloudShade: [0.38, 0.34, 0.44],
                            keyColor: [1, 0.66, 0.36], keyIntensity: 2500,
                            ambient: [0.72, 0.68, 0.86], ambientIntensity: 350, environment: 0.95, stars: 0, exposure: 0.08)
        let sunset = Moment(time: 0.71, zenith: [0.065, 0.10, 0.30], horizon: [1.05, 0.40, 0.17], glow: [1.75, 0.50, 0.12],
                            cloudLit: [1.5, 0.50, 0.27], cloudShade: [0.25, 0.17, 0.30],
                            keyColor: [1, 0.44, 0.18], keyIntensity: 1700,
                            ambient: [0.62, 0.52, 0.80], ambientIntensity: 270, environment: 0.55, stars: 0.05, exposure: 0.25)
        let dusk = Moment(time: 0.765, zenith: [0.022, 0.036, 0.125], horizon: [0.30, 0.135, 0.17], glow: [0.55, 0.16, 0.10],
                          cloudLit: [0.30, 0.13, 0.18], cloudShade: [0.05, 0.05, 0.11],
                          keyColor: [1, 0.40, 0.18], keyIntensity: 1200,
                          ambient: [0.42, 0.46, 0.90], ambientIntensity: 120, environment: 0.16, stars: 0.55, exposure: 0.75)
        let night = Moment(time: 0.82, zenith: [0.0045, 0.010, 0.034], horizon: [0.020, 0.040, 0.085], glow: [0, 0, 0],
                           cloudLit: [0.060, 0.080, 0.125], cloudShade: [0.010, 0.016, 0.034],
                           keyColor: [1, 0.45, 0.25], keyIntensity: 1200,
                           ambient: [0.34, 0.48, 1.0], ambientIntensity: 62, environment: 0.07, stars: 1, exposure: 0.95)
        var late = night; late.time = 0.93
        let first = Moment(time: 0.972, zenith: [0.026, 0.050, 0.150], horizon: [0.32, 0.215, 0.235], glow: [0.6, 0.24, 0.14],
                           cloudLit: [0.36, 0.22, 0.24], cloudShade: [0.07, 0.075, 0.14],
                           keyColor: [1, 0.50, 0.28], keyIntensity: 1500,
                           ambient: [0.46, 0.52, 0.90], ambientIntensity: 130, environment: 0.20, stars: 0.4, exposure: 0.7)
        var end = dawn; end.time = 1
        return [dawn, morning, day, afternoon, golden, sunset, dusk, night, late, first, end]
    }()
}
