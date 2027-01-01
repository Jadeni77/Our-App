import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Where a spear ends up on the real island, whoever throws it, and wherever to.
@MainActor
struct SpearOnTheIslandTests: DrivesAnIsland {
    /// The island as it is when somebody comes there, and every half metre of it that they get to on foot from where they land.
    @MainActor private final class Walks {
        static let apart = 0.5
        let terrain: Terrain, ground: SpearRules.Ground
        private var cells: Set<SIMD2<Int>> = []

        init(_ island: Terrain) throws {
            let grown = IslandThings.load(island.definition, from: .module), food = ForageField.points(in: island, clearOf: Obstacles(grown.map(\.obstacle)))
            terrain = island.levelled(at: food.filter { $0.kind == .spring }.map { SIMD2($0.x, $0.z) })
            var solid = Obstacles(ForageField.cleared(grown, for: food).map(\.obstacle))
            solid.built = [Obstacle(x: terrain.landing.x, z: terrain.landing.z, radius: FireKit.radius, top: 0.3, isStone: true)]
            ground = SpearRules.Ground(terrain: terrain, obstacles: solid, skins: Skins(ForageField.dressed(grown, for: food), on: terrain, try #require(MeshPack(in: .module))),
                                       cover: GroundCover.load(for: terrain, from: .module))
            let start = SIMD2(Int((terrain.landing.x + 2) / Self.apart), Int((terrain.landing.z + 2) / Self.apart))
            var edge = [start], seen: Set = [start]
            while let at = edge.popLast() {
                guard canStand(SIMD2<Double>(at) * Self.apart) else { continue }
                cells.insert(at)
                for way in [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 1), SIMD2(0, -1)] where seen.insert(at &+ way).inserted { edge.append(at &+ way) }
            }
        }
        func canStand(_ at: SIMD2<Double>) -> Bool {
            terrain.height(atX: at.x, z: at.y) >= terrain.definition.seaLevel - LocomotionRules.wadingDepth && LocomotionRules.canStand(atX: at.x, z: at.y, on: terrain)
                && ground.obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body)
        }
        /// Whether somebody can stand near enough to that to be asked whether they want it.
        func getTo(_ spot: SIMD2<Double>) -> Bool {
            let middle = SIMD2(Int((spot.x / Self.apart).rounded()), Int((spot.y / Self.apart).rounded())), n = Int(ProximityRules.reachDistance / Self.apart)
            return (-n...n).contains { i in (-n...n).contains { j in
                let cell = middle &+ SIMD2(i, j)
                return cells.contains(cell) && simd_distance(SIMD2<Double>(cell) * Self.apart, spot) < ProximityRules.reachDistance
            } }
        }
        /// Places that they get to, in a row that is the same every time.
        func places(_ many: Int, where isOne: (SIMD2<Double>) -> Bool) -> [SIMD2<Double>] {
            let dry = cells.map { SIMD2<Double>($0) * Self.apart }.filter { terrain.height(atX: $0.x, z: $0.y) > terrain.definition.seaLevel }.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
            var random = SeededRandom(seed: 5), found: [SIMD2<Double>] = []
            while found.count < many { let at = dry[Int(random.nextDouble() * Double(dry.count))]; if isOne(at) { found.append(at) } }
            return found
        }
        /// Whether it is too steep to stand somewhere near there.
        func isByACliff(_ at: SIMD2<Double>) -> Bool {
            (0..<16).contains { n in [4.0, 8, 12].contains { far in
                let way = Double(n) * .pi / 8
                return terrain.steepness(atX: at.x + sin(way) * far, z: at.y + cos(way) * far, within: 0.5) > 1.5
            } }
        }

        /// Somebody there throws one at what is in the middle of their picture.
        /// - Returns: what it hits first and where, where it is to be found, how far either end of it is ever seen to go from one picture to the next, once it has
        ///   hit something, and how steeply it lies there, if it does not stick in anything.
        func thrown(from feet: SIMD2<Double>, _ heading: Double, down pitch: Double) throws -> (first: SpearRules.Landing, lies: SIMD2<Double>, jump: Double, steep: Double) {
            let ahead = SIMD2(sin(heading), cos(heading)), right = SIMD2(-ahead.y, ahead.x), high = terrain.height(atX: feet.x, z: feet.y)
            func beside(_ off: Double, _ up: Double) -> SIMD3<Double> { SIMD3(feet.x + right.x * off, high + up, feet.y + right.y * off) }
            let way = SIMD3(ahead.x * cos(pitch), -sin(pitch), ahead.y * cos(pitch))
            let mark = SpearRules.sight(from: beside(0.62, 1.55) - way * 2.05, along: way, past: feet, on: ground, among: []).at, hand = beside(0.35, 1.75), off = simd_normalize(mark - hand)
            let spear = ThrownSpear(nil)
            spear.fly(from: simd_float4x4(translation: SIMD3<Float>(hand - off * Double(Spear.long))) * simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(off))), toward: mark, by: feet)
            var first: SpearRules.Landing?, lies: SIMD2<Double>?, jump = 0.0, hasDropped = false
            for _ in 0..<1_800 {
                let was = (spear.point, spear.blunt), isSeen = first != nil && !spear.isHidden
                for event in spear.step(1.0 / 30, on: ground) {
                    if case .hits(let into) = event { first = first ?? into }
                    if case .lies(let spot) = event { lies = spot }
                    if case .drops = event { hasDropped = true }
                }
                if isSeen, !spear.isHidden { jump = max(jump, simd_distance(spear.point, was.0), simd_distance(spear.blunt, was.1)) }
                if let lies, let first { return (first, lies, jump, hasDropped ? asin(min(abs(spear.point.y - spear.blunt.y) / Double(Spear.long), 1)) : 0) }
            }
            throw Endless()
        }
        struct Endless: Error {}
    }

    /// **Whoever has thrown it gets to it again**, also from beside the cliffs, where there are holes that nobody gets into or out of. And it is never somewhere else all at once.
    @Test func somebodyAlwaysGetsToIt() throws {
        let walks = try Walks(island())
        var random = SeededRandom(seed: 9), lost: [String] = [], jump = 0.0, steep = 0.0
        for feet in walks.places(1_500, where: walks.isByACliff) {
            let heading = random.nextDouble() * 2 * .pi, pitch = -0.15 + random.nextDouble() * 0.55, thrown = try walks.thrown(from: feet, heading, down: pitch)
            if !walks.getTo(thrown.lies) { lost.append("from \(feet), \(heading), \(pitch): \(thrown.first.what), \(simd_distance(feet, thrown.lies)) m off") }
            (jump, steep) = (max(jump, thrown.jump), max(steep, thrown.steep))
        }
        #expect(lost.isEmpty, "\(lost.count) of them: \(lost.prefix(3))")
        #expect(jump < 0.7, "\(jump) m from one picture to the next")
        // It does not lie on the face of a rock either.
        #expect(steep < 0.9, "it lies there \(steep) rad steep")
    }

    /// What has come down in the open stays there: nobody is to look for it anywhere else.
    @Test func itStaysWhereItCameDown() throws {
        let walks = try Walks(island())
        var random = SeededRandom(seed: 3), moved = 0, all = 0
        for feet in walks.places(1_000, where: { !walks.isByACliff($0) }) {
            let heading = random.nextDouble() * 2 * .pi, pitch = 0.05 + random.nextDouble() * 0.35, thrown = try walks.thrown(from: feet, heading, down: pitch)
            guard thrown.first.what == .ground else { continue }
            all += 1
            if simd_distance(thrown.lies, SIMD2(thrown.first.at.x, thrown.first.at.z)) > 0.01 { moved += 1 }
        }
        #expect(all > 500 && moved * 200 < all, "\(moved) of \(all)")
    }
}
