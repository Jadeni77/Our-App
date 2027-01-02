import Foundation

/// Something the game tells you once.
///
/// Kept on the phone and not with the island, because it is about the person
/// holding the phone: on a shared island, whether *I* have been shown how to
/// walk is mine. A CloudKit schema can only ever be added to, so it must not go
/// on a record that every member shares.
enum Lesson: String, Codable, CaseIterable, Sendable {
    case walk, look, run
    /// What each need feels like when it is running out, and what to do about it.
    case water, food, warmth
    /// That a fire has to be looked after.
    case fire
    /// That an axe can be made, and what it is good for. The same for each of the other tools.
    case axe, spear, spade, rod
    /// What to do once there is a float in the water.
    case fishing
    /// That meat has to be roasted, and what a sweet potato is good for.
    case meat, root
    /// That logs can be a shelter, that there can be a rack beside the fire, and a trap where hares live.
    case shelter, rack, trap

    init(_ need: Need) {
        switch need {
        case .water: self = .water
        case .food: self = .food
        case .warmth: self = .warmth
        }
    }

    init(_ tool: Tool) {
        switch tool {
        case .axe: self = .axe
        case .spear: self = .spear
        case .spade: self = .spade
        case .rod: self = .rod
        }
    }
}

/// What the player has been seen to do so far this session.
struct Practice: Equatable, Sendable {
    /// Seconds spent walking, seconds spent running, and radians turned.
    var walked = 0.0
    var ran = 0.0
    var turned = 0.0
}

/// Which lesson is due. **By doing, one at a time, and never again**: a hint
/// goes away because you did what it says and not because you read it.
enum LessonRules {
    /// The controls, in the order anybody needs them.
    private static let controls: [Lesson] = [.walk, .look, .run]

    static func isLearned(_ lesson: Lesson, by practice: Practice) -> Bool {
        switch lesson {
        case .walk: return practice.walked + practice.ran > 1.2
        case .look: return practice.turned > 0.7
        case .run: return practice.ran > 1.5
        // Those are read, on a card, and learned by being put away.
        case .water, .food, .warmth, .fire, .axe, .spear, .spade, .rod, .fishing, .meat, .root, .shelter, .rack, .trap: return false
        }
    }

    /// Which of the cards is due, if any. What the body needs comes before what a fire does, and
    /// what can be made is the last of it. What to do with meat they are told at the first deer, or as soon as they have any: nobody reads while they run after a crab, or creep up on a hare.
    /// And what to do with a float when it is in the water, where nothing has found it yet.
    static func card(needs: SurvivalState, isFireLow: Bool, offer: Offer = .nothing, carried: Stock = .none, learned: Set<Lesson>) -> Lesson? {
        let taught = Set(Need.allCases.filter { learned.contains(Lesson($0)) })
        if let need = NeedSignalRules.needForFirstTimeCard(state: needs, taught: taught) { return Lesson(need) }
        if isFireLow, !learned.contains(.fire) { return .fire }
        if offer.tap == .strike, !learned.contains(.fishing) { return .fishing }
        if case .make(let tool)? = offer.tap, !learned.contains(Lesson(tool)) { return Lesson(tool) }
        let isAtADeer = if case .takeMeat? = offer.tap { true } else { false }
        if isAtADeer || carried.meat > 0, !learned.contains(.meat) { return .meat }
        if carried.root > 0, !learned.contains(.root) { return .root }
        if offer.hold == .buildShelter, !learned.contains(.shelter) { return .shelter }
        if offer.tap == .buildTrap, !learned.contains(.trap) { return .trap }
        return offer.hold == .buildRack && carried.covers(RackRules.price) && !learned.contains(.rack) ? .rack : nil
    }

    /// What to show now, if anything. Somebody who does things out of order is
    /// not told to do what they have just done.
    static func hint(learned: Set<Lesson>, practice: Practice) -> Lesson? {
        controls.first { !learned.contains($0) && !isLearned($0, by: practice) }
    }

    /// Everything the practice so far amounts to.
    static func newlyLearned(_ practice: Practice, learned: Set<Lesson>) -> Set<Lesson> {
        Set(controls.filter { isLearned($0, by: practice) }).subtracting(learned)
    }
}
