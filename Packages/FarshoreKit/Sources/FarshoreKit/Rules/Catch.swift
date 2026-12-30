/// An animal that somebody carries off whole, and which one of them.
public enum Catch: Hashable, Sendable {
    /// `Crab.id`: alive, and with its claws up.
    case crab(Int)
    /// `Hare.id`: one that a spear has hit.
    case hare(Int)

    /// What it is called where only those who make the game read it.
    var name: String { switch self { case .crab: "a crab"; case .hare: "a hare" } }
    /// The meat that is on it.
    var pieces: Int { switch self { case .crab: CrabRules.pieces; case .hare: HareRules.pieces } }
}
