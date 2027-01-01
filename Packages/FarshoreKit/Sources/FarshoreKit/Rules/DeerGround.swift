import Foundation
import simd

/// The island as a deer knows it: where it can go, and where there is something to eat.
struct DeerGround {
    var terrain: Terrain
    /// `nil` where nobody has painted any, and then all of it is grass.
    let cover: GroundCover?
    var obstacles: Obstacles
    /// Where somebody lives: a fire that burns, or a shelter.
    var camps: [SIMD2<Double>] = []

    /// How much room a deer takes up, from the middle. It is longer than that, and goes round things all of its length.
    static let body = 0.32
    /// The steepest ground that it stands about on, in metres up for every one along. It gets on wherever whoever is after it can go.
    static let level = 0.8, steepest = LocomotionRules.steepest
    /// Metres that it gets over with one step, whatever is in between.
    private static let stride = 0.7
    /// How much room whoever goes there takes up, and metres of water that they go through. A deer, if nobody says anything else.
    var body = Self.body, wading = 0.15
    /// Metres that they keep away from where somebody lives as they go about, and as they stay somewhere: from there they do not mind what goes on at a camp.
    static let shy = 36.0, afar = 56.0

    func isDry(_ at: SIMD2<Double>) -> Bool { terrain.height(atX: at.x, z: at.y) > terrain.definition.seaLevel + 0.4 }

    func canStand(_ at: SIMD2<Double>, steepest: Double = level) -> Bool { depth(at) <= 0 && steepness(at) < steepest }

    /// Metres of water there, beyond those that it goes through.
    private func depth(_ at: SIMD2<Double>) -> Double { terrain.definition.seaLevel - wading - terrain.height(atX: at.x, z: at.y) }
    private func steepness(_ at: SIMD2<Double>) -> Double { terrain.steepness(atX: at.x, z: at.y, within: 0.6) }

    func isClear(_ at: SIMD2<Double>, _ radius: Double) -> Bool { obstacles.isClear(x: at.x, z: at.y, radius: radius) }

    /// Whether there is nothing where its head is, up or down.
    func hasHeadroom(_ at: SIMD2<Double>, _ heading: Double) -> Bool { isClear(at + SIMD2(sin(heading), cos(heading)) * 0.7, 0.28) }

    /// Metres from there to where the nearest of them lives.
    func wildness(_ at: SIMD2<Double>) -> Double { camps.map { simd_distance($0, at) }.min() ?? .infinity }
    func isWild(_ at: SIMD2<Double>, for far: Double = shy) -> Bool { wildness(at) > far }

    func isGrass(_ at: SIMD2<Double>) -> Bool { !terrain.earth.isTorn(atX: at.x, z: at.y) && cover.map { $0.kind(atX: at.x, z: at.y, on: terrain) == .grass } ?? true }

    // MARK: - From here to there

    /// Something else that is in its way just now, and as far as that round it: another one of them, or somebody.
    struct Bar {
        let at: SIMD2<Double>, reach: Double

        /// How far it is that way to the edge of it. One that is in there already gets out, and no farther in.
        func room(from start: SIMD2<Double>, along way: SIMD2<Double>) -> Double {
            let to = at - start, ahead = simd_dot(to, way), beside = simd_length_squared(to) - ahead * ahead
            guard ahead > 0, beside < reach * reach else { return .infinity }
            return max(ahead - (reach * reach - beside).squareRoot(), 0)
        }
    }

    /// How far it can go that way before something is in its way, up to so far.
    func room(from at: SIMD2<Double>, along heading: Double, upTo far: Double, past bars: [Bar] = []) -> Double {
        rooms(from: at, along: heading, upTo: far, past: bars).all
    }

    /// The same, and how far of that it is on ground that is no trouble to it.
    func rooms(from at: SIMD2<Double>, along heading: Double, upTo far: Double, past bars: [Bar]) -> (all: Double, level: Double) {
        let way = SIMD2(sin(heading), cos(heading)), far = bars.reduce(far) { min($0, $1.room(from: at, along: way)) }
        var gone = Self.stride, level: Double?
        while gone <= far {
            let there = at + way * gone, steep = steepness(there)
            if steep >= Self.level, level == nil { level = gone - Self.stride }
            guard steep < Self.steepest, depth(there) <= 0, isClear(there, body + 0.12) else { return (gone - Self.stride, level ?? gone - Self.stride) }
            gone += Self.stride
        }
        return (far, level ?? far)
    }
    /// Whether it gets from there to there in a straight line.
    func isOpen(from start: SIMD2<Double>, to goal: SIMD2<Double>) -> Bool {
        let way = goal - start, far = simd_length(way)
        return room(from: start, along: atan2(way.x, way.y), upTo: far) == far
    }

    /// Where a step really ends: beside whatever is in the way, or along the edge of where it can go.
    /// - Parameter ahead: which way it is looking. It does not go sideways: rather than that it stays where it is, and wheels round.
    func step(from was: SIMD2<Double>, by move: SIMD2<Double>, facing ahead: SIMD2<Double>) -> SIMD2<Double> {
        for (way, _) in LocomotionRules.ways(round: move) {
            let end = obstacles.step(from: was, to: was + way, body: body), gone = end - was, far = simd_length(gone)
            guard far > 0, simd_dot(gone / far, ahead) > 0.71 else { continue }
            // A strip that is narrower than its stride it steps over. `room` looks once in every stride, and mostly does not see one either.
            if [0, Self.stride / 2, Self.stride].contains(where: { canStand(end + gone / far * $0, steepest: Self.steepest) }) { return end }
        }
        return was
    }

    /// Which way leads to the nearest spot where it can stand about, for one that has got to where it is too steep for that.
    func wayOut(from at: SIMD2<Double>, past bars: [Bar]) -> Double? {
        for far in Swift.stride(from: Self.stride, through: 14, by: Self.stride) {
            for n in 0..<24 {
                let heading = Double(n) * .pi / 12, there = at + SIMD2(sin(heading), cos(heading)) * far
                if canStand(there), room(from: at, along: heading, upTo: far, past: bars) == far { return heading }
            }
        }
        return nil
    }
}
