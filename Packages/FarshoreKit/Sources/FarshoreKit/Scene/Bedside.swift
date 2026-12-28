import Foundation
import simd

/// From where a shelter is looked at, with whoever sleeps in it or has just got up in front of it.
///
/// It is open to one side, so it is from there, a little from the left or from the right of it. From which side is looked for: nothing
/// may stand in between, no fire may be on the way there, and the more sky there is behind it the better.
struct Bedside: Equatable {
    /// Which way somebody looks who looks at it from there.
    let heading: Double
    /// And who sees them get up in front of it: from the same side, and from so far round that they walk past it and not into it.
    let morning: Double
    /// The middle between its posts, on the ground.
    private let middle: SIMD3<Double>

    /// How far off it is, how high, and how much of it can be seen at a time, in degrees.
    private static let away = 3.9, high = 0.85, fov = 40.0
    /// Radians from straight ahead of it. Not from right in front, if it can be had: a roof seen from there is a line.
    private static let best = 45 * Double.pi / 180
    private static let turns: [Double] = [45, -45, 32, -32, 58, -58, 20, -20, 70, -70].map { (turn: Double) -> Double in turn * .pi / 180 }
    /// How much room there has to be round a straight line from there to them.
    private static let room = 0.22

    /// - Parameters:
    ///   - obstacles: all that is solid, and the fires with it.
    ///   - plants: whatever is in the way of an eye and of nobody's feet.
    init(of shelter: Shelter, on terrain: Terrain, among obstacles: Obstacles, plants: [IslandThing] = []) {
        let place = shelter.place, spot = SIMD2(place.x, place.z)
        middle = SIMD3(place.x, terrain.height(atX: place.x, z: place.z), place.z)
        let near = plants.filter { simd_distance(SIMD2($0.x, $0.z), spot) < Self.away + 1 }
        var least = Double.infinity, turned = Self.best
        for turn in Self.turns {
            let much = Self.hidden(from: turn, of: shelter, on: terrain, among: obstacles, plants: near)
            if much < least { (least, turned) = (much, turn) }
        }
        /// So far round it, to the left of whoever looks out.
        func heading(_ turn: Double) -> Double { remainder(place.yaw + .pi + turn, 2 * .pi) }
        self.heading = heading(turned)
        morning = heading(turned < 0 ? -.pi / 2 : .pi / 2)
    }

    /// How much there is to be said against looking at it from there: whatever is in the way, and the land that hides the sky behind it.
    private static func hidden(from turn: Double, of shelter: Shelter, on terrain: Terrain, among obstacles: Obstacles, plants: [IslandThing]) -> Double {
        let ground = terrain.height(atX: shelter.place.x, z: shelter.place.z), eye = shelter.spot(sin(turn) * away, cos(turn) * away)
        let floor = terrain.surface(atX: eye.x, z: eye.y), top = max(ground, floor) + high
        // From the other side one of the posts is before their face.
        var much = abs(abs(turn) - best) + (turn < 0 ? 0.8 : 0)
        // Up a slope it would look at the roof, and out at sea nobody stands.
        much += max(floor - ground, 0) * 2
        if floor <= terrain.definition.seaLevel { much += 0.5 }
        // To their head and to their feet.
        for end in [-0.75, 0.75] {
            let there = shelter.spot(end, 0.45), low = ground + 0.35
            for part in stride(from: 0.0, through: 1, by: 0.08) {
                let at = eye + (there - eye) * part, sight = top + (low - top) * part
                if !obstacles.isClear(x: at.x, z: at.y, radius: room) { much += 1 }
                if terrain.height(atX: at.x, z: at.y) > sight - 0.05 { much += 1 }
                if plants.contains(where: { simd_distance(SIMD2($0.x, $0.z), at) < $0.spread }) { much += 0.3 }
            }
        }
        let ahead = simd_normalize(SIMD2(shelter.place.x, shelter.place.z) - eye)
        var steepest = 0.0
        for far in stride(from: 8.0, through: 120, by: 8) {
            let at = eye + ahead * far
            steepest = max(steepest, (terrain.height(atX: at.x, z: at.y) - top) / far)
        }
        return much + steepest * 2
    }

    /// How they are seen from there while they sleep.
    /// - Parameter creep: how much of the last bit toward them it has come, 0 to 1.
    func shot(creep: Double, over terrain: Terrain) -> Shot {
        let back = SIMD3(-sin(heading), 0, -cos(heading)), far = Self.away - 0.4 * creep
        let eye = middle + back * far + SIMD3(0, Self.high, 0)
        return Shot(eye: eye, aim: middle + SIMD3(0, 0.8, 0), fov: Self.fov).clear(of: terrain)
    }
}
