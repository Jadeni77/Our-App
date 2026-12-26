import Foundation

/// How a fire is laid: one thing after the other, now with the one hand and now with the other,
/// first the stones and then the wood, and in the end it is lit. It is taken apart the other way
/// round.
///
/// **This is the only clock there is for it.** When a hand is down (`Hands`), when something lands
/// (`CampfireNode`), when there is one less of it on their back and what there is to hear
/// (`Errand`): all of them ask here, so that no two of them can come apart.
enum Laying {
    /// When a hand is down with stones, and when with wood: seconds from the first time.
    static let stones: [Double] = [0, 0.25, 0.5, 0.75, 1, 1.25], wood: [Double] = [1.5, 1.75, 2, 2.25]
    /// When they are done with it, and it is lit.
    static let seconds = 2.7
    /// How far above its place something is let go, in metres, and how long it takes to get there.
    static let drop = 0.10, fall = 0.10
}
