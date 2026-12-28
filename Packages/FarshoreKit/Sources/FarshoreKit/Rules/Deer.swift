import Foundation

/// A deer: where it is, which way it goes, and what it is about.
///
/// What it does next is up to `Wildlife`, and what that looks like up to `DeerBody`.
struct Deer: Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case buck, doe }

    enum Doing: Equatable, Sendable {
        /// Its head in the grass, for so many seconds more.
        case grazes(Double)
        /// Its head up for so long, as they do now and then, and nothing is the matter.
        case minds(Double)
        /// On its way there, at a walk.
        case walks(SIMD2<Double>)
        /// It has noticed something, and has been looking at it for so long.
        case looks(Double)
        /// It has been running for so long.
        case flees(Double)
        /// A spear has hit it, so long ago. It falls, and then it lies there.
        case falls(Double)
    }

    let id: Int
    let kind: Kind
    /// Its group, by its place in `IslandDefinition.herds`.
    let herd: Int
    var place: SIMD2<Double>
    /// As `LocomotionRules` has them.
    var heading: Double
    /// Metres a second.
    var speed = 0.0
    var doing: Doing
    /// 0 is at ease. At a quarter it looks up, at 1 it is gone.
    var fear = 0.0
    /// What is left of the last fright, 0 to 1.
    var nerves = 0.0
    /// Where that is which it has noticed, for as long as it has.
    var minds: SIMD2<Double>?
}
