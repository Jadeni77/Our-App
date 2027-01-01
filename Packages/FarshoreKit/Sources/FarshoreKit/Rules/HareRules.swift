import Foundation

/// How near a hare lets somebody come, how it gets away, and how fast it is.
///
/// It is three times as fast as anybody on the island. All the hunting there is to it is while it lies there and hopes that nobody has seen it.
enum HareRules {
    private static func share(_ speed: Double) -> Double { min(max(speed / LocomotionRules.walkSpeed, 0), 1) }
    /// Metres from somebody who goes that fast at which its ears go up, at which it lies down flat, and at which it is off.
    static func ears(speed: Double) -> Double { 8 + 7 * share(speed) }
    static func flat(speed: Double) -> Double { 5 + 5 * share(speed) }
    static func off(speed: Double) -> Double { 2.5 + 2.5 * share(speed) }

    /// Metres from something that comes down at which it is off. An axe goes on and on, and so does a spade, and it knows that before long.
    static func shock(of racket: DeerRules.Racket) -> Double {
        switch racket {
        case .chopping, .digging: return 0
        case .spear: return 4
        case .tree: return 40
        }
    }

    /// Metres a second: from one bite to the next, and for its life. And how much faster it gets in a second.
    static let hop = 0.8, run = 9.5, haste = 14.0
    /// Radians that it turns in a second at most, in hops and as it runs.
    static let wheeling = 3.5, turning = 8.0
    /// How far each of its turns goes as it runs, in radians, and seconds from one to the next.
    static let turns = (40 * Double.pi / 180)...(80 * Double.pi / 180), straight = 0.4...0.7
    /// Metres that it runs. And metres from somebody at which it runs away from them, whatever has frightened it.
    static let far = 30.0...45.0, safe = 18.0

    /// Seconds that it sits, that it eats, and that it listens for no reason at all.
    static let sitting = 3.0...8.0, eating = 4.0...10.0, listening = 2.5...5.0
    /// Seconds after somebody has gone until it gets up, and until it goes home from where it has run to.
    static let hiding = 4.0, waiting = 12.0...25.0

    /// Seconds that it looks at a trap before it goes in, and that it eats in there until it knocks against the stick. And metres a second that it leaps forward as that gives way.
    static let looking = 1.2, bite = 1.4, leap = 3.0

    /// Seconds until one that has been hit lies there. As long as `fall` takes: see `Tools/farshore-assets/hare/moves.py`.
    static let falling = 0.7
    /// So many pieces of meat from one.
    static let pieces = 2

    /// Metres from the middle of its place that it goes at most, and that it goes at a time.
    static let roams = 3.5, stretch = 0.8...3.0
    /// Metres from there that the grass is short, because hares eat it, and metres farther off where it is as high as anywhere. **So somebody can see one that lies
    /// flat,** over the high grass all round it as well, and they know from afar where one of them lives.
    static let wide = 5.0, edge = 3.0
    /// Metres round it that it needs, and that two of them keep from each other. And metres that it keeps away from where somebody lives, and that nobody is near for it to
    /// be at its place again.
    static let body = 0.13, between = 0.6, shy = 14.0, unseen = 40.0
}

extension IslandThing {
    /// Whether it is one of those that hares eat down to the ground round their places, besides the grass.
    func isEaten(byThoseAt homes: [SIMD2<Double>]) -> Bool {
        guard kind == .shrub || kind == .fern else { return false }
        return homes.contains { hypot($0.x - x, $0.y - z) < HareRules.wide + (leaves?.wide ?? 0.5) }
    }
}

extension DeerGround {
    /// The same island for something so much smaller, that keeps out of the water.
    var forAHare: DeerGround {
        var own = self
        (own.body, own.wading) = (HareRules.body, -0.1)
        return own
    }
}
