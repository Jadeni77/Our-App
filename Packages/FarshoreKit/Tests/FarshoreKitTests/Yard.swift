import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Logs that lie in a meadow, for somebody to lift, and somebody who does.
@MainActor final class Yard {
    static let frame = 1.0 / 60
    /// How big trees are that have slim logs, usual ones, and the thickest there are.
    nonisolated static let sizes = [1.55, 1.97, 2.45]

    /// One of a tree that is so big, the so many-eth from its stump, and where it lies.
    static func log(_ size: Double, n: Int = 0, of tree: Int = 7, at x: Double, _ z: Double, yaw: Double = 0, on terrain: Terrain = Ground.flat()) throws -> Logs.Log {
        if known[size] == nil {
            let props = try #require(Handy.island), timber = try #require(Timber(props.pack))
            let tall = IslandThing(kind: .tall, x: 0, z: 0, turn: 1, scale: size, variant: 0)
            known[size] = timber.fell([timber.wood], behind: Felling.notch(at: SIMD2(0.05, -0.9), in: tall, timber), size: Float(size)).logs
        }
        let wood = known[size]![n], shape = wood.wood.geometry()
        shape.materials = [SCNMaterial()]
        return Logs.Log(name: LogName(tree: tree, n: n), wood: wood, size: Float(size), tint: 0.5, shape: shape, place: FelledTree.Log(x: x, z: z, yaw: yaw),
                        lie: wood.rest(Fall.Place(x: x, z: z, yaw: yaw, roll: 0.4), size: Float(size), on: terrain))
    }

    private static var known: [Double: [Timber.Log]] = [:]

    let terrain: Terrain, player = PlayerNode(), logs: Logs
    var obstacles: Obstacles
    /// Where they look.
    var heading = 0.0
    private(set) var time = 0.0
    private(set) var events: [(what: Logs.Event, at: Double)] = []
    /// What there was to hear of what they did.
    private(set) var heard: [(what: Noise, at: Double)] = []
    var place: SIMD2<Double> { SIMD2(player.worldX, player.worldZ) }
    var sight: SIMD2<Double> { SIMD2(sin(player.facing), cos(player.facing)) }

    /// - Parameters:
    ///   - who: `nil` is somebody without a figure.
    ///   - lying: what lies there, and is in the way.
    init(_ who: Person.Who? = .woman, x: Double = 32, z: Double = 32, facing: Double = 0, _ lying: [Logs.Log] = [], among obstacles: Obstacles = .none, on terrain: Terrain = Ground.flat()) throws {
        (self.terrain, self.obstacles) = (terrain, obstacles)
        logs = Logs(on: terrain)
        if let who {
            let person = try #require(Person(who, in: .module)), props = try #require(Handy.island), harness = try #require(Harness(props, on: person, in: .module))
            harness.show(Stock(wood: 3, stone: 2), tools: [.axe])
            person.harness = harness
            player.wear(person)
        }
        for log in lying {
            logs.lay(log)
            log.pieces.forEach { self.obstacles.add($0) }
        }
        player.place(x: x, z: z, facing: facing, on: terrain)
        heading = facing
        go(0.3)
        (time, events, heard) = (0, [], [])
    }

    func go(_ seconds: Double, input: SIMD2<Double> = .zero, until isSo: () -> Bool = { false }) {
        for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
            player.step(input: input, heading: heading, dt: Self.frame, terrain: terrain, obstacles: obstacles)
            time += Self.frame
            heard += player.noises.map { ($0, time) }
            events += logs.step(player, Self.frame, eye: SIMD3(Float(place.x), Float(player.position.y) + 1.7, Float(place.y) - 4), among: &obstacles).map { ($0, time) }
            if isSo() { return }
        }
    }

    /// Where they would stand for that one.
    func stand(at name: LogName) throws -> SIMD2<Double> {
        let log = try #require(logs[name]).lying
        return try #require(LogRules.stand(at: log, from: place, reaching: player.kneeling, on: terrain, among: obstacles))
    }

    /// They are asked for that one, and have it on their shoulder when this is over.
    func lift(_ name: LogName, seconds: Double = 8) throws {
        player.see(to: .lifting(try #require(logs[name]), from: try stand(at: name)))
        go(seconds) { player.shouldered != nil }
        try #require(player.shouldered != nil, "they have not got it after \(seconds) s")
    }

    /// What shows the one that they have, or have just let go of.
    var node: SCNNode? { logs.childNodes.max { $0.simdPosition.y < $1.simdPosition.y } }
}

// MARK: - What there is to see

extension Yard {
    /// One picture of somebody with a log, in their own space: +z is in front of them, and +x is their left.
    struct Look {
        /// Down the middle of the log, from end to end, and how far the bark is from there.
        let line: [(at: SIMD3<Float>, thick: Float)]
        /// The middle of the right palm and of the left one, and the tips of the fingers of each, the thumb first.
        let palms: [SIMD3<Float>], tips: [[SIMD3<Float>]]
        let joints: Figure.Joints
        fileprivate let figure: Figure, log: Logs.Log, lie: simd_float4x4

        /// The middle of the log, and which way it goes from its thicker end.
        var middle: SIMD3<Float> { (line.first!.at + line.last!.at) / 2 }
        var along: SIMD3<Float> { simd_normalize(line.last!.at - line.first!.at) }

        func joint(_ name: String) -> SIMD3<Float> { joints.places[figure.bone(name)!] }
        /// How far their head is over to their right, in radians.
        var tilt: Float {
            let up = joints.turns[figure.bone("Head")!].act(SIMD3(1, 0, 0))
            return atan2(-up.x, up.y)
        }

        /// How far that is off the bark as it is to be seen: less than nothing is in it.
        func bark(_ spot: SIMD3<Float>) -> Float {
            let own = simd_make_float3(lie.inverse * SIMD4(spot, 1)), along = SIMD3<Float>(1, 0, 0), at = SIMD2(own.y, own.z)
            let outline = log.wood.wood.outlines(by: Timber.Plane(at: along * own.x, up: along)).max { $0.count < $1.count } ?? []
            var least = Float.infinity, isIn = false
            for (a, b) in zip(outline, outline.dropFirst() + outline.prefix(1)) {
                let p = SIMD2(a.y, a.z), q = SIMD2(b.y, b.z), way = q - p, t = min(max(simd_dot(at - p, way) / max(simd_length_squared(way), 1e-12), 0), 1)
                least = min(least, simd_distance(at, p + way * t))
                if (p.y > at.y) != (q.y > at.y), at.x < p.x + (q.x - p.x) * (at.y - p.y) / (q.y - p.y) { isIn.toggle() }
            }
            return (isIn ? -least : least) * log.size
        }

        /// How far that is off something round that is as thick as the log is there: less than nothing is in it.
        func off(_ spot: SIMD3<Float>) -> Float {
            zip(line, line.dropFirst()).map { a, b in
                let way = b.at - a.at, t = min(max(simd_dot(spot - a.at, way) / simd_length_squared(way), 0), 1)
                return simd_distance(spot, a.at + way * t) - simd_mix(a.thick, b.thick, t)
            }.min()!
        }

        enum Part: CaseIterable { case head, body, arms, legs, hands }
        /// How near to the bark there is anything of each part of them.
        var nearest: [Part: Float] {
            var least: [Part: Float] = [:]
            for i in stride(from: 0, to: figure.points.count, by: 3) {
                let weights = figure.weights[i], most = (0..<4).max { weights[$0] < weights[$1] }!, name = figure.bones[Int(figure.holds[i][most])].name
                func isOf(_ names: String...) -> Bool { names.contains { name.contains($0) } }
                let part: Part = isOf("Hand", "Finger") ? .hands : isOf("Head", "Neck") ? .head : isOf("Forearm") ? .arms : isOf("Thigh", "Calf", "Foot", "Toe") ? .legs : .body
                least[part] = min(least[part] ?? .infinity, off(figure.skin(i, joints)))
            }
            return least
        }
    }

    /// `nil` as long as they have none.
    var look: Look? { Self.look(at: player, among: logs) }
    static func look(at player: PlayerNode, among logs: Logs) -> Look? {
        guard let person = player.person, let name = player.carried, let log = logs[name], let lie = person.hands?.lie else { return nil }
        var joints: Figure.Joints = ([], [])
        for (bone, node) in zip(person.figure.bones, person.bones) {
            let above = bone.parent < 0 ? (turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), at: SIMD3<Float>.zero) : (turn: joints.turns[bone.parent], at: joints.places[bone.parent])
            joints.places.append(above.at + above.turn.act(node.simdPosition))
            joints.turns.append(above.turn * node.simdOrientation)
        }
        let line = log.load.line.map { (at: simd_make_float3(lie * SIMD4($0.at, 1)), thick: $0.thick * log.size) }
        func spot(_ name: String, _ within: SIMD3<Float>) -> SIMD3<Float> {
            let bone = person.figure.bone(name)!
            return joints.places[bone] + joints.turns[bone].act(within)
        }
        let palms = ["R", "L"].map { spot("\($0) Hand", SIMD3(0.095, 0.035, 0)) }
        let tips = ["R", "L"].map { side in (0...4).map { spot("\(side) Finger\($0)2", SIMD3(0.025, 0, 0)) } }
        return Look(line: line, palms: palms, tips: tips, joints: joints, figure: person.figure, log: log, lie: lie)
    }
}
