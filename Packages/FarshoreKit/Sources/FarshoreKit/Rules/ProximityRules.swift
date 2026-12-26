import Foundation

/// The questions the survival rules ask about where the player is standing.
///
/// Pure and separate from the scene on purpose: "am I near a fire" decides
/// whether you survive the night, and it should be answerable in a test rather
/// than only by walking around.
public enum ProximityRules {
    /// Generous. A fire you have to stand exactly on is a fire you fight
    /// rather than shelter at.
    ///
    /// **Public on purpose**: a later task derives the campfire's light
    /// falloff from this same number, so that what you can *see* by firelight
    /// matches what keeps you *alive* by it. Read this value rather than
    /// restate it — a decision written as two literals in two files is how
    /// slice 1 spent real time chasing disagreements that were never supposed
    /// to exist.
    ///
    /// **The boundary is exclusive**: at exactly `distance == fireWarmthRadius`
    /// from a fire you are not near it (`isNearAnyFire` compares each fire
    /// with a strict `<`).
    /// Physically the boundary is measure-zero and either choice is
    /// defensible, but the light-falloff task inherits this same edge, so
    /// whoever wires that up needs to know which side of the line is warm.
    public static let fireWarmthRadius: Double = 6.0
    /// Arm's length plus a step — close enough that the offer feels like it
    /// belongs to the thing in front of you.
    public static let reachDistance: Double = 2.5

    /// Any fire in range keeps you warm, and the whole point of being allowed
    /// three is that the second and third genuinely extend where a night is
    /// survivable.
    ///
    /// **Any, not the first.** `fires.first` is the home fire
    /// (`PlacementRules.homeFire`); measuring warmth against it alone would
    /// make that one the only fire that warms anyone, and every other fire
    /// scenery.
    ///
    /// **Exclusive**, as slice 2 settled it and `fireWarmthRadius` explains:
    /// at exactly one radius from a fire you are not near it.
    /// `PlacementRules.minimumFireSpacing` is the deliberate complement of that
    /// edge, so neither is to be changed to match the other.
    public static func isNearAnyFire(playerX: Double, playerZ: Double,
                                     fires: [FirePosition]) -> Bool {
        fires.contains { hypot(playerX - $0.x, playerZ - $0.z) < fireWarmthRadius }
    }

    /// **Exclusive: standing exactly at sea level is dry**, the same side
    /// the fire's boundary falls on. Stated because this gates a 12× warmth
    /// drain from a height sampled off real terrain, so which side the
    /// boundary belongs to is the difference between a shoreline you can
    /// stand on and one that quietly kills you — and because a boundary
    /// nobody wrote down is a boundary a later reader will assume the other
    /// way round.
    public static func isInSea(playerHeight: Double, seaLevel: Double) -> Bool {
        playerHeight < seaLevel
    }

    public static func reachable(from player: (x: Double, z: Double), among points: [ForagePoint],
                                 where isMeant: (ForagePoint) -> Bool = { _ in true }) -> ForagePoint? {
        nearestInReach(from: player, among: points, at: { (x: $0.x, z: $0.z) }, where: isMeant)
    }

    /// What "you can reach it from here" means, for a bush, a spring or a fire.
    ///
    /// The **nearest** one, not the first one found — with things clustered,
    /// "whichever the array happened to list first" produces an offer that
    /// flickers between two of them as you turn on the spot. Inclusive at
    /// exactly `reachDistance`.
    ///
    /// `isMeant` leaves some of them out, and is only asked about what is in reach.
    static func nearestInReach<Thing>(from player: (x: Double, z: Double),
                                      among things: [Thing],
                                      at position: (Thing) -> (x: Double, z: Double),
                                      where isMeant: (Thing) -> Bool = { _ in true }) -> Thing? {
        var nearest: (thing: Thing, away: Double)?
        for thing in things {
            let at = position(thing), away = hypot(player.x - at.x, player.z - at.z)
            guard away <= reachDistance, away < nearest?.away ?? .infinity, isMeant(thing) else { continue }
            nearest = (thing, away)
        }
        return nearest?.thing
    }
}
