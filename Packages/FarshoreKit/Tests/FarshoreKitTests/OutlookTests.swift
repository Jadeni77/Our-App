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
        /// How much of its open side there is to be seen: 1 is from right in front of it.
        var into: Double { cos(heading - shelter.place.yaw - .pi) }

        init(_ shelter: Shelter, on terrain: Terrain = OutlookTests.flat, among obstacles: [Obstacle] = [], plants: [IslandThing] = []) {
            self.shelter = shelter
            heading = Outlook.best(from: .shelter(shelter), on: terrain, among: Obstacles(obstacles), plants: plants)
            let spot = SIMD2(shelter.place.x, shelter.place.z), shot = Staging.title.shot(of: SIMD3(spot.x, 0, spot.y), looking: heading, drifting: 0)
            eye = SIMD2(shot.eye.x, shot.eye.z)
            stand = LocomotionRules.beside(spot, looking: heading, on: terrain, among: Obstacles(obstacles)) ?? spot
        }
        /// How far it is from there to the nearest spot of the way that one looks, to either of them.
        func off(_ thing: SIMD2<Double>) -> Double {
            [SIMD2(shelter.place.x, shelter.place.z), stand].map { goal in
                let way = goal - eye, part = min(max(simd_dot(thing - eye, way) / simd_length_squared(way), 0), 1)
                return simd_distance(thing, eye + way * part)
            }.min()!
        }
    }

    /// **One looks into it,** whichever way it is open, as long as nothing speaks against that.
    @Test(arguments: stride(from: 0, to: 6.2, by: 0.7).map { $0 }) func itIsSeenFromItsOpenSide(yaw: Double) {
        #expect(View(shelter(yaw)).into > 0.9)
    }

    /// Not with a hill right behind it: there is no evening to be seen then. But not from behind either.
    @Test func aHillIsNotAllThereIsToBeSeen() {
        let hill = Ground.drawn { x, _ in 50 + max(28 - x, 0) * 0.6 }, view = View(shelter(.pi / 2), on: hill)
        #expect(view.into > -0.4 && view.into < 0.6, "\(view.into)")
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
        #expect(bush.off(at) > 0.5 && bush.into > 0.5, "\(bush.off(at)) m past the bush, \(bush.into)")
        // A stone that one looks over is not in the way.
        #expect(View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.3, top: 0.8)]).heading == clear.heading)
    }

    /// A thick trunk hides them also when its middle is beside them.
    @Test(arguments: [1.2, 1.4, 1.6, 1.8]) func aTrunkIsAsWideAsItIs(aside: Double) {
        let shelter = shelter(0), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.eye + ahead * 3.6 + SIMD2(-ahead.y, ahead.x) * aside
        let view = View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.6)])
        #expect(view.off(at) > 0.7 && view.into > 0.5, "\(view.off(at)) m from its middle, \(view.into)")
    }

    /// The camera is in no tree, and has none so near before it that it would fade.
    @Test(arguments: [SIMD2(0, 0), SIMD2(0.8, -1.3)]) func theCameraIsInNoTree(from it: SIMD2<Double>) {
        let shelter = shelter(1), clear = View(shelter), ahead = SIMD2(sin(clear.heading), cos(clear.heading)), at = clear.eye + ahead * it.x + SIMD2(-ahead.y, ahead.x) * it.y
        let view = View(shelter, among: [Obstacle(x: at.x, z: at.y, radius: 0.3)]), off = simd_distance(view.eye, at), isBehind = simd_dot(at - view.eye, SIMD2(sin(view.heading), cos(view.heading))) < 0
        #expect(off > (isBehind ? 0.9 : 2) && view.into > 0.5, "\(off) m from it, \(view.into)")
    }

    /// **Whoever stands next to it is all in the picture**, and so is the shelter: neither of them farther down than the other, nor the camera far above them.
    @Test func nobodyIsCutOff() {
        let down = Ground.drawn { _, z in 50 - max(z - 32.5, 0) * 0.5 }, low = View(shelter(0), on: down)
        #expect(50 - down.height(atX: low.stand.x, z: low.stand.y) < 0.4 && low.into > 0.2, "\(50 - down.height(atX: low.stand.x, z: low.stand.y)) m farther down, \(low.into)")
        let up = Ground.drawn { _, z in 50 + max(z - 33, 0) * 0.5 }, high = View(shelter(0), on: up)
        #expect(up.height(atX: high.eye.x, z: high.eye.y) < 51.2 && high.into > 0, "\(up.height(atX: high.eye.x, z: high.eye.y)), \(high.into)")
    }
}
