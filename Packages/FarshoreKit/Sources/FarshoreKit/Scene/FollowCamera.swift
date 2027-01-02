import Foundation
import SceneKit
import simd

/// A third-person rig that trails the player.
public final class FollowCamera: SCNNode {
    /// Metres from what it is looking at.
    public static let distance: Double = 4.2
    /// How far the camera stands off the player's shoulder. Just enough that
    /// the player is beside what they are looking at and not in front of it.
    static let shoulder: Double = 0.42
    /// Metres kept between the lens and the ground below it, or the sea.
    static let clearance: Double = 0.45
    /// And from the lens to the ground whichever way it is nearest, which beside a steep
    /// slope is not straight down. What the lens sees begins as a small picture right in
    /// front of it, and no corner of that may be in the ground. A corner is 21 centimetres
    /// off; the rest is for ground that is not as even as this takes it to be.
    private static let elbowRoom: Double = 0.36

    /// How low the lens may be there.
    static func lowest(atX x: Double, z: Double, over terrain: Terrain) -> Double {
        let steep = terrain.steepness(atX: x, z: z, within: elbowRoom)
        return max(terrain.surface(atX: x, z: z) + clearance, terrain.height(atX: x, z: z) + elbowRoom * (1 + steep * steep).squareRoot())
    }

    /// Radians the view may tilt: up at the sky, and down at your feet.
    public static let pitchRange: ClosedRange<Double> = -0.42...1.05
    /// Where the view rests: slightly above, looking slightly down.
    public static let restingPitch: Double = 0.16

    /// Metres above the player's feet that the camera aims: the collarbone, so
    /// that the body stands in the lower half of the picture and the island
    /// gets the upper.
    public static let lookAtHeight: Double = 1.42

    /// Where it is aiming and how far back it stands, which trail what they
    /// should be by a few frames. A camera nailed to the player reports every
    /// pebble they step on.
    private var aimHeight: Double?
    private var reach = FollowCamera.distance
    /// How far back it wants to stand.
    var distance = FollowCamera.distance
    /// How close it has come to what they have in their hands, down on one knee, 0 to 1: see `Vantage`. That is so
    /// much of the way, and so many metres lower than their collarbone is when they stand.
    var near = 0.0
    private static let closer = 0.45, lower = 0.58

    /// Another way to look at them than the usual one: so far from what it looks at, and that so far to their right and so much higher than their collarbone. It sees so much, and looks
    /// no farther down than that.
    struct View { let distance, shoulder, fov, higher, lowest: Double }
    /// Over their right shoulder, along what they throw their spear at: see `Spearing`. There is nothing to be aimed at between their feet.
    static let mark = View(distance: 2.05, shoulder: 0.62, fov: 37, higher: 0.13, lowest: lowestAim)
    /// Past them out to their float, at one that they pull at and all of the rod over that, and from their side at what they have caught: see `Hooking`.
    static let float = View(distance: 2.3, shoulder: 0.85, fov: 33, higher: 0.25, lowest: lowestAim), fight = View(distance: 3.0, shoulder: 0.9, fov: 42, higher: 0.25, lowest: lowestAim)
    static let haul = View(distance: 2.3, shoulder: -0.25, fov: 40, higher: -0.27, lowest: lowestAim)
    static let lowestAim = 0.6
    /// How much of each of those it is, 0 to 1. What comes later is over what was there.
    var views: [(view: View, part: Double)] = []

    /// Which way that view has to go to have something in the middle. Something that is right at their feet stays to the left of that: the view would be all the way round them otherwise.
    static func way(to spot: SIMD3<Double>, past player: PlayerNode, in view: View) -> (heading: Double, pitch: Double) {
        let off = SIMD2(spot.x - player.worldX, spot.z - player.worldZ), far = max(simd_length(off), 1e-6), aside = asin(min(view.shoulder / far, 0.35))
        return (atan2(off.x, off.y) + aside, atan2(Double(player.position.y) + lookAtHeight + view.higher - spot.y, far * cos(aside)))
    }
    /// What it sees from the player's shoulder, whether or not that is what it
    /// is showing.
    private(set) var shot = Shot(eye: .zero, aim: SIMD3(0, 0, 1))

    public override init() {
        super.init()
        let lens = SCNCamera()
        IslandLook.configure(camera: lens)
        camera = lens
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// `pitch` is how far the camera looks *down*: 0 is level with the
    /// horizon, positive is from above. With no `dt` it goes straight to where
    /// it belongs, which is what a cut wants.
    public func follow(_ player: PlayerNode, heading: Double, pitch: Double = FollowCamera.restingPitch,
                       dt: Double? = nil, over terrain: Terrain? = nil, around obstacles: Obstacles = .none) {
        func with(_ usual: Double, _ other: KeyPath<View, Double>) -> Double { views.reduce(usual) { $0 + ($1.view[keyPath: other] - $0) * $1.part } }
        let pitch = min(pitch, with(Self.pitchRange.upperBound, \.lowest)), shoulder = with(Self.shoulder, \.shoulder)
        let height = Double(player.position.y) + Self.lookAtHeight - Self.lower * near + with(0, \.higher), distance = with(self.distance * (1 - Self.closer * near), \.distance)
        let from = dt == nil ? height : aimHeight ?? height
        let eased = from + (height - from) * (1 - exp(-(dt ?? 0) * 12))
        aimHeight = eased
        // Screen-right of the player's back, the same convention
        // `LocomotionRules` strafes by.
        let right = (x: -cos(heading), z: sin(heading))
        let aim = SIMD3(player.worldX + right.x * shoulder, eased, player.worldZ + right.z * shoulder)
        let back = SIMD3(-sin(heading) * cos(pitch), sin(pitch), -cos(heading) * cos(pitch))

        // A hill or a boulder behind the player pulls the camera in rather
        // than swallowing it, or standing between the two of them. At once,
        // because the alternative is a frame from inside a rock, and back out
        // again gently.
        var room = distance
        if let terrain {
            func isFree(_ reach: Double) -> Bool {
                let spot = aim + back * reach, ground = terrain.height(atX: spot.x, z: spot.z)
                return spot.y > Self.lowest(atX: spot.x, z: spot.z, over: terrain)
                    && !obstacles.isInStone(x: spot.x, z: spot.z, above: spot.y - ground, margin: 0.3)
            }
            // From them outwards, as far as nothing is in the way.
            let nearest = min(1.4, distance), further = Array(stride(from: nearest + 0.15, to: distance, by: 0.15)) + [distance]
            room = further.prefix(while: isFree).last ?? nearest
        }
        reach = room < reach || dt == nil ? room : reach + (room - reach) * (1 - exp(-(dt ?? 0) * 3))

        var spot = aim + back * reach
        if let terrain { spot.y = max(spot.y, Self.lowest(atX: spot.x, z: spot.z, over: terrain)) }
        shot = Shot(eye: spot, aim: aim, fov: with(Shot.playing, \.fov))
        show(shot)
    }

    func show(_ shot: Shot) {
        simdPosition = SIMD3<Float>(shot.eye)
        // Turned by hand: asked to look exactly the other way from how it was made,
        // `simdLook(at:)` leaves it as it is.
        let way = simd_normalize(shot.aim - shot.eye)
        simdOrientation = simd_quatf(angle: Float(atan2(-way.x, -way.z)), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: Float(asin(way.y)), axis: SIMD3(1, 0, 0))
        if shot.roll != 0 { simdOrientation *= simd_quatf(angle: Float(shot.roll), axis: SIMD3(0, 0, 1)) }
        camera?.fieldOfView = CGFloat(shot.fov)
    }
}
