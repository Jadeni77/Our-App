import Foundation
import simd

/// Something they have been asked to do with their hands, down on one knee.
///
/// **As far as the rules go it is done.** What is left is what there is to see of it: they go
/// up to it and get down to it, until their hands are there it lies where it lay, and until
/// they are done with it it is not on their back. All of that is read off one list of these, so
/// that no two of them can disagree.
struct Errand {
    let act: Person.Act
    let spot: SIMD2<Double>
    /// How far its edge is from the middle of it.
    let edge: Double
    /// Where their hands go: so far in from the edge, so far above the ground, and so far to
    /// either side for what takes both. `nil` for what they do as it was recorded.
    var reach: Reach?
    struct Reach: Equatable {
        let into: Double, above: Double
        var aside = 0.0
    }
    /// What there is to hear when their hands get there.
    var noises: [Noise] = []
    /// What lies there until then, and how the hand takes it, if it is something to be seen in a
    /// hand.
    var thing: Int?
    var grasp: Grasp?
    /// What they had left behind. That is more than a hand can take, and lies there until it is on
    /// their back.
    var heap: Dropped?
    /// What it does to a fire.
    var fire: Fire?
    enum Fire {
        /// Puts a stick on it. It does not have it until their hands are there.
        case feeds(UUID)
        /// Lays it. There is none until then.
        case lays(UUID)
        /// Puts it out and takes it apart. It burns until then, and lies there until they are done.
        case clears(Hearth)
    }
    /// What they need for it. It is on their back until they take it down, or until their hands
    /// are there.
    var uses = Stock.none
    /// What they get by it. It is on their back when they are done.
    var brings = Stock.none

    /// How near they have got to it, and for how many seconds they have got no nearer.
    var nearest = Double.infinity, stuck = 0.0
    /// Whether they are down at it, whether what they need for it is off their back, and whether
    /// their hands have got to it.
    var isBegun = false, isDrawn = false, isReached = false

    /// How much less than they have there is on their back because of it.
    var missing: Stock { brings - (isDrawn ? .none : uses) }
}
