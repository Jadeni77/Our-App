import Foundation

/// Whatever makes the game's sound, as the rest of the game sees it.
///
/// The island says what there is to hear and what has just happened; the menus
/// say what lies between the player and the island. Any of it may be said from
/// any thread, and none of it is waited for.
protocol Loudspeaker: AnyObject, Sendable {
    /// From here on there is something to hear.
    func begin()
    func play(_ noise: Noise)
    /// What there is to hear from where the player is now.
    func hear(_ ear: SoundMix.Ear)
    /// 0 to 1, as the slider in the settings has it.
    func turn(to volume: Double)
    func put(_ cover: SoundMix.Cover)
}
