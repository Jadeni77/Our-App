import Foundation
import SceneKit
import simd

/// Plants that somebody has pulled out of the ground: one in their hands, and what is left of the others wherever it came down.
///
/// **It is the one that grew there.** From the picture in which their hands are round its stalks this is drawn and that is not, and it looks as it did. Then all of it
/// goes along with their hand: see `Trailing`, and `Vines.loose`.
final class Pulled {
    let nodes = SCNNode()
    /// What its leaves are painted with, and its root.
    let materials: [SCNMaterial]
    /// How many of them there are at the most. When there is another one, the first one is not there any more.
    static let most = 4
    /// Whether one has come down in the last picture.
    private(set) var hasLanded = false

    private let tuber: SCNGeometry, half: SIMD3<Float>
    private var all: [One] = []
    /// The one that they have in their hands, and those that they are on their way to (`ForagePoint.id`).
    private var held: One?, waiting: [Int] = []

    init?(_ props: Props, in bundle: Bundle) {
        guard let pack = MeshPack(named: "root", in: bundle), let shape = pack.mesh("root"), let entry = pack.entries["root"] else { return nil }
        materials = [props.vines(reach: SIMD4(Greenery.far - 4, Greenery.far, 0, 0)), props.root()]
        tuber = shape.geometry()
        tuber.materials = [materials[1]]
        half = SIMD3(entry.high[0] - entry.low[0], entry.high[1] - entry.low[1], entry.high[2] - entry.low[2]) / 2
    }

    /// One picture of whoever goes up to one of them and pulls at it, or has it, or has thrown it away.
    ///
    /// - Returns: whether what is left of one has come down just now.
    func step(_ dt: Double, _ player: PlayerNode, among growing: [ForagePoint], on terrain: Terrain) -> Bool {
        let now = player.errands.compactMap { $0.act == .pull && !$0.isReached ? $0.thing : nil }
        // Once they are at it it is not in the ground any more. Nor is it once they have gone past.
        for id in waiting where !now.contains(id) { growing.first { $0.id == id }.map { take($0, on: terrain) } }
        waiting = now
        let hands = player.person?.hands, stalks = hands?.stalks
        go(stalks.map { ($0.at, $0.turn) }, on: terrain, seconds: dt)
        if let stalks, stalks.now >= Pulling.off, let root = root() { hands?.take(root) }
        return hasLanded
    }

    /// To be seen there, for as long as nobody looks: see `IslandEngine.framesUnseen`.
    func rehearse(at place: SIMD3<Float>, on terrain: Terrain) {
        if all.isEmpty { take(ForagePoint(id: 0, x: Double(place.x), z: Double(place.z), kind: .vine), on: terrain) }
        for node in nodes.childNodes { node.simdPosition = place }
    }

    /// None of them is there any more.
    func forget() {
        (all, held) = ([], nil)
        for node in nodes.childNodes { node.removeFromParentNode() }
    }

    /// Somebody has their hands round the stalks of that one, or takes it in passing.
    func take(_ point: ForagePoint, on terrain: Terrain) {
        let one = One(point, materials[0], tuber.toItself(), half.z, on: terrain)
        nodes.addChildNode(one.plant)
        nodes.addChildNode(one.tuber)
        all.append(one)
        while all.count > Self.most {
            let first = all.removeFirst()
            first.plant.removeFromParentNode()
            first.tuber.removeFromParentNode()
        }
    }

    /// The root of the one that they have, for the other hand. `nil` once that has it.
    func root() -> Grasp? {
        guard let one = held, !one.tuber.isHidden else { return nil }
        one.tuber.isHidden = true
        return Grasp(node: one.tuber, at: .zero, along: SIMD3(0, 0, 1), half: half)
    }

    /// One picture.
    ///
    /// - Parameter stalks: where those of the last one are, and how far round they have turned. `nil` if nobody has them, or not any more.
    func go(_ stalks: (at: SIMD3<Float>, turn: simd_quatf)?, on terrain: Terrain, seconds: Double) {
        // It stays the same one, whatever else they are at in passing.
        held = stalks == nil ? nil : held ?? all.last
        hasLanded = false
        for one in all where one.go(one === held ? stalks : nil, on: terrain, seconds) { hasLanded = true }
    }

    // MARK: - One of them

    private final class One {
        let plant = SCNNode(), tuber: SCNNode
        /// Where it grew, and what there is of it.
        private let foot: SIMD3<Float>, loose: Vines.Loose
        private let place: SIMD2<Double>, low: Double
        /// What about it stays the same: how it is painted.
        private let paint: [SCNGeometrySource], roots: SCNGeometrySource, elements: [SCNGeometryElement], leaves: SCNMaterial
        private var trail: Trailing
        /// How far its stalks are turned, and how far from their hand they were when it closed round them.
        private var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), off: SIMD3<Float>?
        /// Which way it goes over once nobody has it, and which way its root hangs.
        private var over = SIMD3<Float>(0.6, 0, 0.8), hangs = SIMD3<Float>(0, -1, 0)
        /// For how long it has been out, and for how long it has been down since. And whether nothing about it moves any more.
        private var since = 0.0, down: Double?, lies = false
        private let long: Float

        /// How long the wind still has it. And how long it takes until its leaves lie there as well: they do not hold each other up any more, and it is less than half as high then.
        private static let sways = 0.3, limps = 0.45, low: Float = 0.42

        init(_ point: ForagePoint, _ leaves: SCNMaterial, _ shape: SCNGeometry, _ long: Float, on terrain: Terrain) {
            (place, low, self.leaves, self.long) = (SIMD2(point.x, point.z), terrain.height(atX: point.x, z: point.z), leaves, long)
            foot = SIMD3(Float(point.x), Float(low), Float(point.z))
            let height = Self.height(place, low, terrain)
            loose = Vines(seed: UInt64(point.id)).loose(1, over: height)
            trail = Trailing(loose.strings, over: height)
            paint = [.uvs(loose.mesh.uvs)]
            roots = .uvs(Array(repeating: .zero, count: loose.mesh.points.count))
            elements = [SCNGeometryElement(indices: loose.mesh.indices, primitiveType: .triangles)]
            tuber = SCNNode(geometry: shape)
            plant.simdPosition = foot
            plant.castsShadow = true
            hang()
            draw(height)
        }

        /// How high the ground is, from where it grew.
        private static func height(_ place: SIMD2<Double>, _ low: Double, _ terrain: Terrain) -> (SIMD2<Float>) -> Float {
            { Float(terrain.height(atX: place.x + Double($0.x), z: place.y + Double($0.y)) - low) }
        }

        /// - Returns: whether it has just come down.
        func go(_ held: (at: SIMD3<Float>, turn: simd_quatf)?, on terrain: Terrain, _ seconds: Double) -> Bool {
            guard !lies, seconds > 0 else { return false }
            let height = Self.height(place, low, terrain), was = trail.stalks
            if let held {
                let off = off ?? foot - held.at, part = simd_smoothstep(0, Float(Self.sways), Float(since))
                self.off = off
                turn = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), held.turn, part)
                trail.go(with: held.at + off * (1 - part) - foot, over: height, on: seconds)
                let way = (trail.stalks - was) * SIMD3(1, 0, 1)
                if simd_length(way) > 0.01 { over = simd_normalize(way) }
            } else {
                // Whoever takes it in passing gives it a tug as they go.
                if off == nil { (off, tuber.isHidden) = (.zero, true); trail.go(with: SIMD3(0, 0.12, 0), over: height, on: seconds) }
                tuber.isHidden = true
                trail.go(with: nil, over: height, on: seconds)
                // It goes over on its side as it falls.
                let up = turn.act(SIMD3(0, 1, 0)), down = simd_normalize(over + SIMD3(0, 0.15, 0)), part = 1 - exp(-7 * Float(seconds))
                if simd_dot(up, down) > -0.99 { turn = simd_normalize(simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(from: up, to: down), part) * turn) }
                lies = trail.isAtRest && simd_dot(turn.act(SIMD3(0, 1, 0)), down) > 0.999 && (self.down ?? 0) >= Self.limps
            }
            since += seconds
            down = down.map { $0 + seconds }
            // What hangs lags behind whatever it hangs from.
            let wanted = simd_normalize(SIMD3(0, -1, 0) - (trail.stalks - was) / Float(seconds) * 0.10)
            hangs = simd_normalize(simd_mix(hangs, wanted, SIMD3(repeating: 1 - exp(-10 * Float(seconds)))))
            hang()
            draw(height)
            guard held == nil, down == nil, trail.stalks.y < height(SIMD2(trail.stalks.x, trail.stalks.z)) + 0.03 else { return false }
            down = 0
            return true
        }

        /// The root, with its upper end where the stalks are.
        private func hang() {
            tuber.simdOrientation = simd_quatf(from: SIMD3(0, 0, -1), to: hangs)
            tuber.simdPosition = foot + trail.stalks + hangs * (long + 0.01)
        }

        private func draw(_ height: (SIMD2<Float>) -> Float) {
            var (points, normals) = loose.bent(as: trail.strings, stalks: trail.stalks, turned: turn)
            // A leaf that comes to lie under the others lies flat, and not in the ground as some of it did that grew there. No two of them lie at the same height.
            let out = Float(simd_smoothstep(0, Self.sways, since)), limp = Float(simd_smoothstep(0, Self.limps, down ?? 0)), left = simd_mix(1, Self.low, limp)
            for i in points.indices {
                let ground = height(SIMD2(points[i].x, points[i].z)), least = ground + 0.003 + 0.0015 * Float(i / 12 % 9), at = ground + (points[i].y - ground) * left
                points[i].y = at < least ? simd_mix(at, least, out) : at
                if limp > 0 { normals[i] = simd_normalize(normals[i] / SIMD3(1, left, 1)) }
            }
            let sways = Float(1 - simd_smoothstep(0, Self.sways, since))
            let shape = SCNGeometry(sources: [.points(points), .normals(normals)] + paint + [.uvs(loose.mesh.extras.map { SIMD2($0.x, $0.y * sways) }), roots], elements: elements)
            shape.materials = [leaves]
            plant.geometry = shape
        }
    }
}
