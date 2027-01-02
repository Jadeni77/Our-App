import Foundation
import simd

/// What it takes to catch a fish with a rod, and how that goes.
enum AnglingRules {
    /// How long the cord is, in metres. There is nothing to wind it up with.
    static let cord = 3.9
    /// How far from somebody the float comes down, and how much water there has to be under it.
    static let reach = 3.6...5.6, water = 0.75
    /// How high over the sea somebody may stand for that, and how deep in it.
    static let dry = 0.7, wet = 0.45

    /// Seconds until the first one sees it where a school lives, and where none does. And until the next one comes after one that got away.
    static let wait = 1.6...4.2, lonely = 9.0...17.0, again = 2.5...5.0
    /// How many times one tries it before it takes it, and seconds from one time to the next. Now and then one does not try at all.
    static let nibbles = 1...3, between = 0.65...1.5, bold = 0.15
    /// How deep the hook hangs, and how far the float goes under as one tries it, and as it takes it.
    static let hook = 0.50, tried = 0.014...0.030, taken = 0.24
    /// Seconds that somebody has to pull. Then it has let go again.
    static let bite = 1.5
    /// Seconds after which one that is on its way has not got there and never will.
    static let overdue = FishRules.wander / FishRules.curious + 8

    /// Metres a second that somebody pulls it nearer while it rests, and that it gets away while it fights, if they let it. And how far off it is when they have it.
    static let pull = 1.5, dash = 0.42, near = 1.35
    /// How deep the water still is where they have it out sooner than that, for where that ends nobody can pull it any farther. And where one goes at least that fights.
    static let edge = 0.12, room = 0.35
    /// Seconds that it rests, and that it fights. The first time it does not know yet what has happened.
    static let rest = 1.0...1.9, fight = 0.8...1.35, stunned = 0.7
    /// Seconds until the cord tears if they hold on while it fights, and until it is rid of the hook if they do not pull while it rests.
    static let strain = 0.95, slack = 2.5
    /// Seconds for which somebody does the wrong thing before they are told: while it fights, and while it rests.
    static let told = (fights: 0.35, rests: 1.0)

    /// Where the float comes down if somebody who stands there throws it toward that, or as near to it as it can. `nil` if they cannot fish there.
    static func spot(from place: SIMD2<Double>, toward goal: SIMD2<Double>, on shore: Shore) -> SIMD2<Double>? {
        let high = shore.ground(place) - shore.sea, way = goal - place, far = simd_length(way)
        guard high < dry, high > -wet, far > 0.01 else { return nil }
        let along = way / far, wanted = min(max(far, reach.lowerBound), reach.upperBound)
        func isFree(_ far: Double) -> Bool {
            let at = place + along * far
            return shore.ground(at) < shore.sea + dry && shore.obstacles.isClear(x: at.x, z: at.y, radius: 0.15)
        }
        func isWet(_ far: Double) -> Bool { shore.sea - shore.ground(place + along * far) >= water }
        // From where they want it outward, and if there is nothing, nearer and nearer.
        let tries = Array(stride(from: wanted, through: reach.upperBound, by: 0.2)) + Array(stride(from: wanted - 0.2, through: reach.lowerBound, by: -0.2))
        guard let found = tries.first(where: isWet), stride(from: 0.6, through: found + 0.2, by: 0.15).allSatisfy(isFree) else { return nil }
        return place + along * found
    }
}
