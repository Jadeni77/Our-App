import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Which way the title looks at a shelter that is somebody's home. How it looks at a fire is in `CinemaTests`.
struct OutlookTests {
    private static let flat = Ground.flat()
    private func shelter(_ yaw: Double) -> Shelter { Shelter(id: UUID(), place: .init(x: 32, z: 32, yaw: yaw), logs: []) }
    /// From where the title sees it then, and where whoever is at home there stands.
    private struct View {
        let heading: Double, eye: SIMD2<Double>, stand: SIMD2<Double>, shelter: Shelter
        /// And how high over the sea the camera is.
        let high: Double
        /// How much of its open side there is to be seen: 1 is from right in front of it.
        var into: Double { cos(heading - shelter.place.yaw - .pi) }

        init(_ shelter: Shelter, on terrain: Terrain = OutlookTests.flat, among obstacles: [Obstacle] = [], plants: [IslandThing] = []) {
            self.shelter = shelter
            heading = Outlook.best(from: .shelter(shelter), on: terrain, among: Obstacles(obstacles), plants: plants)
            let spot = SIMD2(shelter.place.x, shelter.place.z), foot = terrain.height(atX: spot.x, z: spot.y)
            let shot = Staging.title.shot(of: SIMD3(spot.x, foot, spot.y), looking: heading, drifting: 0).clear(of: terrain)
            (eye, high) = (SIMD2(shot.eye.x, shot.eye.z), shot.eye.y)
            stand = LocomotionRules.beside(spot, looking: heading, on: terrain, among: Obstacles(obstacles)) ?? spot
        }
        /// How far it is from there to the nearest spot of the way that one looks, to either of them.
        func off(_ thing: SIMD2<Double>) -> Double {
            [SIMD2(shelter.place.x, shelter.place.z), stand].map { goal in
                let way = goal - eye, part = min(max(simd_dot(thing - eye, way) / simd_length_squared(way), 0), 1)
                return simd_distance(thing, eye + way * part)
            }.min()!
        }
        /// How far past whoever stands there one sees its posts and the end of its roof.
        var past: Double {
            [(0.6, 0.0), (-0.6, 0), (0.8, -1), (-0.8, -1)].map { (x: Double, z: Double) -> Double in
                let way = shelter.spot(x, z) - eye, part = simd_dot(stand - eye, way) / simd_length_squared(way)
                return simd_distance(eye + way * part, stand)
            }.min() ?? 0
        }
    }

    /// What another one is made of, as whoever walks there has to know of it: nothing of that is higher than their chest.
    private func pieces(of shelter: Shelter) -> [Obstacle] {
        stride(from: -0.9, through: 0.9, by: 0.3).flatMap { (x: Double) -> [Obstacle] in
            stride(from: -1.2, through: 0, by: 0.4).map { (z: Double) -> Obstacle in
                let at = shelter.spot(x, z)
                return Obstacle(x: at.x, z: at.y, radius: 0.13, top: 1.15 + z * 0.7)
            }
        }
    }
    private func another(_ shelter: Shelter, _ far: Double) -> Shelter {
        let at = shelter.spot(0, far)
        return Shelter(id: UUID(), place: .init(x: at.x, z: at.y, yaw: shelter.place.yaw + .pi), logs: [])
    }

    /// **One looks into it,** whichever way it is open, as long as nothing speaks against that.
    @Test(arguments: stride(from: 0, to: 6.2, by: 0.7).map { $0 }) func itIsSeenFromItsOpenSide(yaw: Double) {
        #expect(View(shelter(yaw)).into > 0.9)
    }

    /// Not with a hill right behind it: there is no evening to be seen then.
    @Test func aHillIsNotAllThereIsToBeSeen() {
        let hill = Ground.drawn { x, _ in 50 + max(28 - x, 0) * 0.6 }, view = View(shelter(.pi / 2), on: hill)
        #expect(view.into > -0.1 && view.into < 0.6, "\(view.into)")
    }

    /// **But nobody sees it from behind,** where it is a heap of logs, however fine the evening is over there: there are hills all round, it is open to the sea,
    /// and that is where the sun goes down.
    @Test(arguments: [-0.5, 0, 0.5]) func nobodySeesItFromBehind(turned: Double) {
        let outlook = Self.flat.definition.outlook
        let bay = Ground.drawn(seaLevel: 49.9) { x, z in
            let off = abs(remainder(atan2(x - 32, z - 32) - outlook, 2 * .pi)), far = hypot(x - 32, z - 32)
            return off < 0.6 ? (far > 9 ? 40 : 50) : 50 + max(far - 6, 0) * 0.5
        }
        let view = View(shelter(outlook + turned), on: bay)
        #expect(view.into > -0.1, "\(view.into)")
    }

    /// Nor with a wood behind it, if there is a way to see it against the sky.
    @Test func aWoodIsNotAllThereIsToBeSeen() {
        let shelter = shelter(0), clear = View(shelter)
        let wood = (0..<24).map { n -> Obstacle in let at = shelter.spot(Double(n % 8) * 2 - 7, -8 - Double(n / 8) * 3); return Obstacle(x: at.x, z: at.y, radius: 0.2) }
        let view = View(shelter, among: wood)
        #expect(view.into > 0 && view.into < clear.into - 0.1, "\(view.into)")
    }

    /// **Nothing stands in between**: no tree and no bush, before the shelter or before whoever stands next to it.
    @Test(arguments: [0.0, 2.2, 4.4], [true, false]) func nothingIsInTheWay(yaw: Double, isPerson: Bool) {
        let shelter = shelter(yaw), clear = View(shelter), at = clear.eye + ((isPerson ? clear.stand : SIMD2(32, 32)) - clear.eye) * 0.5
        #expect(clear.off(at) < 0.01)
        let tree = View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.3)]), bush = View(shelter, plants: [IslandThing(kind: .shrub, x: at.x, z: at.y, turn: 0, scale: 1, variant: 0)])
        #expect(tree.off(at) > 0.35 && tree.into > 0.5, "\(tree.off(at)) m past the tree, \(tree.into)")
        #expect(bush.off(at) > 0.6 && bush.into > 0.5, "\(bush.off(at)) m past the bush, \(bush.into)")
        // A big one is as high as a door and wider than that, and a fern does not even hide their feet.
        let big = View(shelter, plants: [IslandThing(kind: .bush, x: at.x, z: at.y, turn: 0, scale: 1.3, variant: 0)])
        #expect(big.off(at) > 1.2 && big.into > 0.3, "\(big.off(at)) m past the big one, \(big.into)")
        #expect(View(shelter, plants: [IslandThing(kind: .fern, x: at.x, z: at.y, turn: 0, scale: 1.5, variant: 0)]).heading == clear.heading)
        // A stone that one looks over is not in the way.
        #expect(View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.3, top: 0.6)]).heading == clear.heading)
    }

    /// **Whoever stands there does not stand in front of it.** Of two sides that it can be seen from equally well, one sees it from the one from which its roof
    /// goes back on the other side of them.
    @Test(arguments: stride(from: 0, to: 6.2, by: 0.7).map { $0 }) func theyStandBesideIt(yaw: Double) {
        let hills = Ground.drawn { x, z in
            let way = atan2(x - 32, z - 32) - yaw - .pi, off = min(abs(remainder(way - 0.75, 2 * .pi)), abs(remainder(way + 0.75, 2 * .pi)))
            return 50 + max(hypot(x - 32, z - 32) - 9, 0) * 0.8 * min(off / 0.4, 1)
        }
        let view = View(shelter(yaw), on: hills)
        #expect(view.into > 0.4 && view.into < 0.95 && view.past > 0.25, "\(view.into), \(view.past) m past them")
    }

    /// Where something lies in their way they stand somewhere else, and that can be right in front of it. Then it is looked at from another side.
    @Test(arguments: [0.0, 2.2, 4.4]) func thereIsRoomForThemBesideIt(yaw: Double) {
        let shelter = shelter(yaw), clear = View(shelter), log = Obstacle(x: clear.stand.x, z: clear.stand.y, radius: 0.3, top: 0.3), view = View(shelter, among: [log])
        #expect(clear.past > 0.25 && view.past > 0.25 && view.into > 0.5, "\(clear.past), then \(view.past) m past them, \(view.into)")
    }

    /// And a trunk before them is worse than a hill behind them.
    @Test(arguments: [0.0, 2.2, 4.4], [true, false]) func aHillIsBetterThanATrunk(yaw: Double, isPerson: Bool) {
        let shelter = shelter(yaw), clear = View(shelter), at = clear.eye + ((isPerson ? clear.stand : SIMD2(32, 32)) - clear.eye) * 0.5
        // There is no hill where one looks at it from there.
        let hills = Ground.drawn { x, z in
            let off = abs(remainder(atan2(x - 32, z - 32) - clear.heading, 2 * .pi)), far = hypot(x - 32, z - 32)
            return 50 + max(far - 9, 0) * 0.8 * min(off / 0.4, 1)
        }
        #expect(abs(remainder(View(shelter, on: hills).heading - clear.heading, 2 * .pi)) < 0.2)
        let view = View(shelter, on: hills, among: [Obstacle(x: at.x, z: at.y, radius: 0.3)])
        #expect(view.off(at) > 0.35 && view.into > -0.1, "\(view.off(at)) m past the tree, \(view.into)")
    }

    /// **Nor is another shelter in the way,** such as one on the other side of the same fire, and the camera is not in that either.
    @Test(arguments: [0.0, 2.2, 4.4], [4.6, 6.2]) func anotherShelterIsNotInTheWay(yaw: Double, far: Double) {
        let shelter = shelter(yaw), other = pieces(of: another(shelter, far)), view = View(shelter, among: other)
        let past = other.map { view.off(SIMD2($0.x, $0.z)) }.min() ?? 0, near = other.map { simd_distance(SIMD2($0.x, $0.z), view.eye) }.min() ?? 0
        #expect(past > 0.25 && near > 0.7 && view.into > 0, "\(past) m past it, the camera \(near) m from it, \(view.into)")
        // Behind it, that is in nobody's way. And neither is any of its own logs.
        for free in [another(shelter, -7), shelter] { #expect(View(shelter, among: pieces(of: free)).heading == View(shelter).heading) }
    }

    /// **Nor is a hump in the ground:** one sees both of them down to their feet.
    @Test(arguments: [0.0, 2.2, 4.4]) func noHumpIsInTheWay(yaw: Double) {
        let shelter = shelter(yaw), clear = View(shelter), at = clear.eye + (SIMD2(32, 32) - clear.eye) * 0.45
        let ground = Ground.drawn { x, z in 50 + 1.6 * exp(-pow(hypot(x - at.x, z - at.y) / 1.5, 2)) }, view = View(shelter, on: ground)
        for goal in [SIMD2(32, 32), view.stand] {
            let foot = ground.height(atX: goal.x, z: goal.y) + 0.3
            let over = stride(from: 0.1, to: 0.95, by: 0.05).map { (part: Double) -> Double in
                let spot = view.eye + (goal - view.eye) * part, sight = view.high + (foot - view.high) * part
                return sight - ground.height(atX: spot.x, z: spot.y)
            }
            #expect((over.min() ?? -1) > 0 && view.into > 0, "\(over.min() ?? -1) m over the ground on the way to \(goal), \(view.into)")
        }
    }

    /// A stone as high as a table hides nothing on level ground, and all of them if it is higher up than they are.
    @Test func aStoneIsAsHighAsWhereItLies() {
        let shelter = shelter(0), clear = View(shelter), at = clear.eye + (SIMD2(32, 32) - clear.eye) * 0.5
        let ground = Ground.drawn { x, z in 50 + 0.55 * exp(-pow(hypot(x - at.x, z - at.y) / 1.5, 2)) }, stone = Obstacle(x: at.x, z: at.y, radius: 0.5, top: 0.6)
        #expect(View(shelter, on: ground).heading == clear.heading)
        let view = View(shelter, on: ground, among: [stone])
        #expect(view.off(at) > 0.5 && view.into > 0.5, "\(view.off(at)) m past the stone, \(view.into)")
    }

    /// A thick trunk hides them also when its middle is beside them.
    @Test(arguments: [1.2, 1.4, 1.6, 1.8]) func aTrunkIsAsWideAsItIs(aside: Double) {
        let shelter = shelter(0), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.eye + ahead * 3.6 + SIMD2(-ahead.y, ahead.x) * aside
        let view = View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.6)])
        #expect(view.off(at) > 0.7 && view.into > 0.5, "\(view.off(at)) m from its middle, \(view.into)")
    }

    /// The camera is in no tree and in no bush, and has none so near before it that it would fade.
    @Test(arguments: [SIMD2(0, 0), SIMD2(0.8, -1.3)]) func theCameraIsInNoTree(from it: SIMD2<Double>) {
        let shelter = shelter(1), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.eye + ahead * it.x + SIMD2(-ahead.y, ahead.x) * it.y
        let view = View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.3)]), off = simd_distance(view.eye, at), isBehind = simd_dot(at - view.eye, SIMD2(sin(view.heading), cos(view.heading))) < 0
        #expect(off > (isBehind ? 0.9 : 2) && view.into > 0.5, "\(off) m from it, \(view.into)")
        let leafy = View(shelter, plants: [IslandThing(kind: .bush, x: at.x, z: at.y, turn: 0, scale: 1, variant: 0)])
        #expect(simd_distance(leafy.eye, at) > 1.5 && leafy.into > 0.5, "\(simd_distance(leafy.eye, at)) m from the bush, \(leafy.into)")
    }

    /// **Nor is it in the crown of a tree** that stands farther down than the shelter does. On level ground one looks through below that.
    @Test(arguments: [(IslandThing.Kind.tall, 1.9, 5.5), (.windbent, 1.8, 3.5)]) func theCameraIsInNoCrown(kind: IslandThing.Kind, scale: Double, down: Double) throws {
        let shelter = shelter(1), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.eye - SIMD2(-ahead.y, ahead.x) * 2
        let tree = IslandThing(kind: kind, x: at.x, z: at.y, turn: 0, scale: scale, variant: 0), pit = Ground.drawn { x, z in hypot(x - at.x, z - at.y) < 1.5 ? 50 - down : 50 }
        #expect(View(shelter, plants: [tree]).heading == clear.heading)
        #expect(View(shelter, on: pit).heading == clear.heading)
        let view = View(shelter, on: pit, plants: [tree]), crown = try #require(tree.leaves)
        #expect(50 - down + crown.from < view.high && 50 - down + crown.to > view.high, "it is not as high as that")
        #expect(simd_distance(view.eye, at) > crown.wide && view.into > 0.5, "\(simd_distance(view.eye, at)) m from the middle of it, \(view.into)")
    }

    /// Neither a trunk nor a bush is in anybody's way behind the camera, and below the crown of a tree one looks through.
    @Test(arguments: [0.0, 2.2, 4.4]) func someOfItIsInNobodysWay(yaw: Double) {
        let shelter = shelter(yaw), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), trunk = clear.eye - ahead * 1.2, bush = clear.eye - ahead * 2.2, between = clear.eye + ahead * 3
        #expect(View(shelter, among: [Obstacle(x: trunk.x, z: trunk.y, radius: 0.3)]).heading == clear.heading)
        #expect(View(shelter, plants: [IslandThing(kind: .bush, x: bush.x, z: bush.y, turn: 0, scale: 1, variant: 0)]).heading == clear.heading)
        #expect(View(shelter, plants: [IslandThing(kind: .tall, x: between.x, z: between.y, turn: 0, scale: 1.9, variant: 0)]).heading == clear.heading)
    }

    /// Whoever stands in the leaves of a bush cannot be seen, also when its middle is farther back than they are.
    @Test(arguments: [0.0, 2.2, 4.4]) func nobodyStandsInABush(yaw: Double) throws {
        let shelter = shelter(yaw), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.stand + SIMD2(-ahead.y, ahead.x) * 0.9 + ahead * 0.4
        let bush = IslandThing(kind: .bush, x: at.x, z: at.y, turn: 0, scale: 1.3, variant: 0), wide = try #require(bush.leaves).wide, view = View(shelter, plants: [bush])
        try #require(simd_distance(clear.stand, at) < wide - 0.1)
        #expect(simd_distance(view.stand, at) > wide && view.into > 0.5, "\(simd_distance(view.stand, at)) m from its middle, \(view.into)")
    }

    /// **Whoever stands next to it is all in the picture**, and so is the shelter: neither of them farther down than the other, nor the camera far above them.
    @Test func nobodyIsCutOff() {
        let down = Ground.drawn { _, z in 50 - max(z - 32.5, 0) * 0.5 }, low = View(shelter(0), on: down)
        #expect(50 - down.height(atX: low.stand.x, z: low.stand.y) < 0.4 && low.into > 0.2, "\(50 - down.height(atX: low.stand.x, z: low.stand.y)) m farther down, \(low.into)")
        let up = Ground.drawn { _, z in 50 + max(z - 33, 0) * 0.5 }, high = View(shelter(0), on: up)
        #expect(up.height(atX: high.eye.x, z: high.eye.y) < 51.2 && high.into > 0, "\(up.height(atX: high.eye.x, z: high.eye.y)), \(high.into)")
    }
}
