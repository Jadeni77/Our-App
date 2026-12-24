import UIKit

/// The game's touch: small, and only when something happened.
@MainActor
final class Haptics {
    enum Tap {
        /// A button going down; the stick reaching its edge.
        case light
        /// Something done: picked, drunk, chosen.
        case done
        /// Something made or unmade: a fire.
        case heavy
        /// One half of a heartbeat.
        case beat
    }

    var isOn = true
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let heavy = UIImpactFeedbackGenerator(style: .medium)

    func play(_ tap: Tap) {
        guard isOn else { return }
        switch tap {
        case .light: light.impactOccurred(intensity: 0.6)
        case .done: soft.impactOccurred(intensity: 0.9)
        case .heavy: heavy.impactOccurred(intensity: 0.9)
        case .beat: soft.impactOccurred(intensity: 0.55)
        }
    }
}
