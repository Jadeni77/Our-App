import UIKit

/// The game's touch: small, and only when something happened.
@MainActor
final class Haptics {
    enum Tap {
        /// A button going down; the stick reaching its edge.
        case light
        /// Something done: picked, drunk, chosen.
        case done
        /// Something made or unmade: a fire. A log let go of. A deer that their spear has hit.
        case heavy
        /// One half of a heartbeat.
        case beat
        /// An axe going into a tree or a spade into the ground, and a tree hitting the ground.
        case strike, crash
    }

    var isOn = true
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let heavy = UIImpactFeedbackGenerator(style: .medium)
    private let hard = UIImpactFeedbackGenerator(style: .rigid)
    private let weight = UIImpactFeedbackGenerator(style: .heavy)

    func play(_ tap: Tap) {
        guard isOn else { return }
        switch tap {
        case .light: light.impactOccurred(intensity: 0.6)
        case .done: soft.impactOccurred(intensity: 0.9)
        case .heavy: heavy.impactOccurred(intensity: 0.9)
        case .beat: soft.impactOccurred(intensity: 0.55)
        case .strike: hard.impactOccurred(intensity: 0.8)
        case .crash: weight.impactOccurred(intensity: 1)
        }
    }

    /// What of the island's news is felt.
    static func felt(from before: IslandReport, to news: IslandReport) -> [Tap] {
        (news.strokes > before.strokes || news.digs > before.digs ? [.strike] : []) + (news.falls > before.falls ? [.crash] : []) + (news.thuds > before.thuds || news.hits > before.hits ? [.heavy] : [])
    }
}
