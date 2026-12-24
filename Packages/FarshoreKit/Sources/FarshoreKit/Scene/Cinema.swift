import Foundation
import simd

/// One way of seeing the island: where the eye is, what it looks at, and how
/// wide it sees. The title is framed by one and so is the player's own camera
/// at any moment, which is what lets one become the other without a cut.
struct Shot: Equatable {
    var eye: SIMD3<Double>
    var aim: SIMD3<Double>
    /// Degrees, from the top of the picture to the bottom.
    var fov: Double = Shot.playing
    /// Radians it leans over to one side.
    var roll = 0.0

    /// What the island is played at.
    static let playing = 46.0

    /// Part of the way to another. The eye goes round by way of `lift` metres
    /// above the straight line, because a camera on a wire is what a straight
    /// line looks like.
    func toward(_ other: Shot, _ t: Double, lift: Double = 0) -> Shot {
        var eye = self.eye + (other.eye - self.eye) * t
        eye.y += sin(t * .pi) * lift
        return Shot(eye: eye, aim: aim + (other.aim - aim) * t, fov: fov + (other.fov - fov) * t, roll: roll + (other.roll - roll) * t)
    }
}

/// What the camera is there to show, and how it gets from one thing to the next.
///
/// Three things, and always in this order: the bay and the title over it, then
/// whoever you are from the front if you have never said, then the island from
/// behind their shoulder. Nothing here knows where any of those are; it only
/// knows how far along the way between two of them the camera is.
struct Cinema: Equatable {
    enum Framing: String, Equatable, Sendable {
        case title, portrait
        /// From behind the player: the game itself.
        case follow
    }

    /// The hour behind the title: the sun two fingers above the sea.
    static let titleHour = 0.688
    /// How long it takes to get from the title to the player's shoulder. A
    /// night goes by in it.
    static let arrival = 5.6
    /// How long it takes to walk round to the front of somebody, and back.
    static let turn = 1.8

    private(set) var framing: Framing
    private var left: Shot?
    private var elapsed = 0.0
    private var length = 0.0
    /// The hour it was when the camera set off.
    private var hourLeft = Cinema.titleHour

    init(_ framing: Framing = .follow) { self.framing = framing }

    var isThere: Bool { elapsed >= length }
    /// Whether the island is being played, as opposed to looked at.
    var isPlaying: Bool { framing == .follow && isThere }

    /// 0 when it sets off, 1 when it arrives, slow at both ends.
    var progress: Double {
        guard length > 0 else { return 1 }
        let t = min(max(elapsed / length, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// Sets off. From nowhere, or in no time, is a cut.
    mutating func go(to next: Framing, from shot: Shot?, over seconds: Double) {
        hourLeft = hour ?? Self.titleHour
        framing = next
        left = shot
        elapsed = 0
        length = shot == nil ? 0 : seconds
    }

    mutating func advance(by seconds: Double) {
        elapsed = min(elapsed + seconds, length)
    }

    /// Where the camera is, given where it is going. The target may be moving.
    func shot(toward target: Shot) -> Shot {
        guard let left, !isThere else { return target }
        return left.toward(target, progress, lift: framing == .follow ? 0.35 : 0.12)
    }

    /// What time it is while nobody is playing: held at sunset, and then, on
    /// the way to the player's shoulder, all night long. `nil` once the island
    /// is theirs, because then the clock says.
    ///
    /// It arrives at 1, which is the 0 every session begins at — so the first
    /// moment of the game is the next frame of the shot and not a new picture.
    var hour: Double? {
        switch framing {
        case .title, .portrait: return Self.titleHour
        case .follow: return isThere ? nil : hourLeft + (1 - hourLeft) * progress
        }
    }

    /// How many times faster than usual the clouds go over: as many as it takes
    /// to look like a night going by.
    var haste: Double {
        guard framing == .follow, !isThere else { return 1 }
        return 1 + 70 * sin(progress * .pi)
    }
}
