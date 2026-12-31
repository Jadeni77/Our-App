import Foundation
import SceneKit
import simd
import UIKit

/// The fruit on the bushes, the water in the springs, the sweet potatoes that grow wild, and what lies about to be picked up.
///
/// Not the bushes themselves, nor the stones and ferns round a spring: those
/// are `ForageField.dressing`, and stand in the woods with everything else that
/// grows. So picking a bush takes the berries off it and leaves the bush, which
/// is also how you know tomorrow where to look.
public final class ForageNodes: SCNNode, Grounded {
    var terrain: Terrain
    /// Keyed by `ForagePoint.id`, so taking one is a look-up and not a search.
    private var nodesByID: [Int: SCNNode] = [:]
    /// How a hand takes each of those that can be taken away.
    private var grasps: [Int: Grasp] = [:]
    /// What each of them is, for `reconcile` to ask about.
    private let points: [ForagePoint]
    /// What is lit by the sun and fades with distance, for `Atmosphere`.
    let outdoors: [SCNMaterial]
    let water: SCNMaterial?

    private static let pool = Float(ForageField.pool)

    /// - Parameter wild: what grows there with its leaves over the ground.
    init(points: [ForagePoint], loose: [Loose] = [], wild: [ForagePoint] = [], on terrain: Terrain, props: Props? = nil) {
        let reach = SIMD4<Float>(Greenery.far - 4, Greenery.far, 0, 0)
        let fruit = props?.berries(reach: reach), wood = props?.solid(.wood, reach: reach, isLoose: true), stone = props?.solid(.stone, reach: reach, isLoose: true)
        let leaves = props?.vines(reach: reach)
        outdoors = [fruit, wood, stone, leaves].compactMap { $0 }
        water = props.map(Self.wet)
        self.points = points + loose.map(\.point) + wild
        self.terrain = terrain
        super.init()
        let berries = props.flatMap { Self.berries($0.pack) }?.geometry(), pool = Self.disc()
        berries?.materials = [fruit].compactMap { $0 }
        pool.materials = [water].compactMap { $0 }
        for point in points {
            let child = SCNNode()
            if point.kind == .spring {
                child.geometry = props == nil ? nil : pool
                child.renderingOrder = 40
                child.simdPosition = SIMD3(Float(point.x), Float(terrain.height(atX: point.x, z: point.z)) + 0.045, Float(point.z))
            } else {
                child.geometry = berries
                child.simdTransform = ForageField.bush(for: point).stance(on: terrain)
            }
            add(child, for: point.id)
        }

        for point in wild {
            let child = SCNNode()
            growing.append((child, Plant(point)))
            add(child, for: point.id)
        }
        self.leaves = leaves
        growing.forEach(grow)

        var shapes: [String: SCNGeometry] = [:], holds: [String: (at: SIMD3<Float>, half: SIMD3<Float>)] = [:]
        for (point, thing) in loose.map({ ($0.point, $0.thing) }) {
            let name = Self.shape(of: thing), made = shapes[name] ?? (thing.supply == .wood ? wood : stone).flatMap { props?.geometry(name, $0) }
            shapes[name] = made
            let hold = holds[name] ?? props?.pack.mesh(name).map { Self.hold($0.points, isLong: thing.supply == .wood) }
            holds[name] = hold
            let child = SCNNode(geometry: made?.toItself())
            // Farther off it would be a speck.
            child.geometry?.levelsOfDetail = [SCNLevelOfDetail(geometry: nil, worldSpaceDistance: CGFloat(Greenery.far))]
            child.simdTransform = thing.stance(on: terrain)
            add(child, for: point.id)
            lying.append((child, thing))
            grasps[point.id] = hold.map { Grasp(node: child, at: $0.at, along: thing.supply == .wood ? SIMD3(0, 0, 1) : nil, half: $0.half) }
        }
    }

    /// A stick is taken round the middle, wherever that is of something crooked, and a stone
    /// from both sides. And how far out either of them is from its middle.
    private static func hold(_ points: [SIMD3<Float>], isLong: Bool) -> (at: SIMD3<Float>, half: SIMD3<Float>) {
        let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max), ring = points.filter { abs($0.z) < 0.1 }
        guard isLong, !ring.isEmpty else { return ((low + high) / 2, (high - low) / 2) }
        return ((ring.reduce(ring[0], simd_min) + ring.reduce(ring[0], simd_max)) / 2 * SIMD3(1, 1, 0), (high - low) / 2)
    }

    func grasp(of id: Int) -> Grasp? { grasps[id] }

    /// What grows wild, and what their leaves are painted with.
    private var growing: [(node: SCNNode, plant: Plant)] = [], leaves: SCNMaterial?
    /// What somebody has planted, by its `Plant.id`, as it is drawn. One that is stale has other ground under its leaves by now.
    private var planted: [Int: (node: SCNNode, plant: Plant, isStale: Bool)] = [:]

    /// Its leaves lie over the ground as that is.
    private func grow(_ node: SCNNode, _ plant: Plant) {
        node.geometry = leaves.map { Self.shape(of: plant, $0, on: terrain) }
        node.simdPosition = SIMD3(Float(plant.spot.x), Float(terrain.height(atX: plant.spot.x, z: plant.spot.y)), Float(plant.spot.y))
    }

    /// The one that is called that, as it is drawn there.
    func plant(_ id: Int) -> Plant? { planted[id]?.plant ?? growing.first { $0.plant.id == id }?.plant }

    /// How much of one has to have grown for it to be drawn again. That is about every twenty minutes.
    private static let more = 0.01

    /// Brings what somebody has planted into line with what there is of it by now. It is with that as with everything in `reconcile`: nobody is told that one
    /// of them has grown.
    ///
    /// - Parameters:
    ///   - unset: what is not in the ground yet, because nobody's hands have got to it.
    ///   - unreached: what somebody has pulled up and is seen there all the same.
    func tend(_ crops: [Crop], now: Date, unset: Set<Int> = [], unreached: Set<Int> = []) {
        let plants = crops.map { Plant($0, at: now) }, there = Set(plants.map(\.id))
        for (id, one) in planted where !there.contains(id) && !unreached.contains(id) {
            one.node.removeFromParentNode()
            (planted[id], nodesByID[id]) = (nil, nil)
        }
        // To draw one takes a moment. In the morning all of them have grown, and nobody sees which one is first.
        var hasDrawn = false
        for plant in plants where !unreached.contains(plant.id) {
            let known = planted[plant.id], isNew = known?.plant.seed != plant.seed, node = known?.node ?? SCNNode()
            if known == nil { add(node, for: plant.id) }
            if isNew || !hasDrawn && (known!.isStale || abs(plant.grown - known!.plant.grown) >= Self.more || (plant.grown == 1) != (known!.plant.grown == 1)) {
                grow(node, plant)
                planted[plant.id] = (node, plant, false)
                hasDrawn = true
            }
            planted[plant.id]!.plant.roots = plant.roots
            node.isHidden = unset.contains(plant.id)
        }
    }

    /// What it is called in the pack.
    static func shape(of thing: IslandThing) -> String {
        thing.supply == .wood ? "branch" + ["a", "b", "c"][thing.variant % 3] : "rock\(thing.variant % 6)-mid"
    }

    /// What lies about, and where. Only what lies or grows near somebody throws a shadow: it is a small
    /// one, and from across the clearing there is none to be seen.
    private var lying: [(node: SCNNode, thing: IslandThing)] = []
    private static let shaded = 16.0

    func shade(around place: SIMD2<Double>) {
        for (node, at) in lying.map({ ($0.node, SIMD2($0.thing.x, $0.thing.z)) }) + growing.map({ ($0.node, $0.plant.spot) }) + planted.values.map({ ($0.node, $0.plant.spot) }) {
            let isNear = simd_distance(at, place) < Self.shaded
            if node.castsShadow != isNear { node.castsShadow = isNear }
        }
    }

    /// What lies there goes down with the ground, or up. It leans as the ground does within a step. What grows there has its leaves on it.
    func hasChanged(at cells: Set<CellIndex>) {
        func isNear(_ x: Double, _ z: Double, _ far: Int) -> Bool {
            let home = terrain.cell(atX: x, z: z)
            return (-far...far).contains { x in (-far...far).contains { z in cells.contains(CellIndex(x: home.x + x, z: home.z + z)) } }
        }
        for (node, thing) in lying where isNear(thing.x, thing.z, 1) { node.simdTransform = thing.stance(on: terrain) }
        for (node, plant) in growing where isNear(plant.spot.x, plant.spot.y, 2) { grow(node, plant) }
        for (id, one) in planted where isNear(one.plant.spot.x, one.plant.spot.y, 2) {
            // What stands on it goes up or down with it at once. Where it only has a few leaves it can wait: see `tend`.
            let isOnIt = abs(Float(terrain.height(atX: one.plant.spot.x, z: one.plant.spot.y)) - one.node.simdPosition.y) > 0.002
            if isOnIt { grow(one.node, one.plant) }
            planted[id]!.isStale = !isOnIt
        }
    }

    private func add(_ child: SCNNode, for id: Int) {
        child.castsShadow = false
        addChildNode(child)
        nodesByID[id] = child
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Brings what the player can see into line with what the rules say is
    /// there, from the driver's own `pickedAt` record and the fires that are burning.
    ///
    /// **Called every frame, and it has to be**, because availability is
    /// derived from a timestamp rather than stored (F2/F5): a bush regrows
    /// because time passed, not because anything fired an event, so there
    /// is no moment to hang a one-shot callback on. Driving it from the
    /// same record the rules read is also what stops the picture and the
    /// rules disagreeing — the failure this was written after was a bush
    /// that stayed on screen for fifteen minutes while the action button
    /// silently refused to appear for it, which on an island with no meters
    /// is simply unexplainable.
    ///
    /// - Parameters:
    ///   - cleared: what else is not there at the moment.
    ///   - unreached: what has been picked and is seen there all the same, because
    ///     nobody's hands have got to it yet.
    public func reconcile(pickedAt: [Int: Date], under fires: [FirePosition], besides cleared: Set<Int> = [], now: Date, unreached: Set<Int> = []) {
        for point in points {
            let isThere = !cleared.contains(point.id) && ForageField.isThere(point, pickedAt: pickedAt[point.id], under: fires, now: now) || unreached.contains(point.id)
            guard let node = nodesByID[point.id], node.isHidden == isThere else { continue }
            node.isHidden = !isThere
        }
    }

    /// Whether that point has nothing on it at the moment. `nil` for an id this
    /// island has no node for.
    ///
    /// The one query this class offers, and it exists so a test can check
    /// the picture rather than only the rule behind it — the whole reason
    /// `reconcile` had to be written was that nothing could see a node that
    /// was never hidden.
    public func isHidden(id: Int) -> Bool? {
        nodesByID[id]?.isHidden
    }

    // MARK: - Shapes

    /// Berries in small bunches out where the leaves are, in the bush's own
    /// space and swaying exactly as far as the leaves they hang among.
    private static func berries(_ pack: MeshPack) -> MeshPack.Mesh? {
        guard let leaves = pack.mesh("shrub-leaves") else { return nil }
        var random = SeededRandom(seed: 0xBE44)
        func roll(_ low: Float, _ high: Float) -> Float { low + Float(random.nextDouble()) * (high - low) }
        // Twelve points and twenty faces: at two centimetres, a sphere.
        let g: Float = 1.618034
        let ball = [SIMD3<Float>(-1, g, 0), SIMD3(1, g, 0), SIMD3(-1, -g, 0), SIMD3(1, -g, 0), SIMD3(0, -1, g), SIMD3(0, 1, g),
                    SIMD3(0, -1, -g), SIMD3(0, 1, -g), SIMD3(g, 0, -1), SIMD3(g, 0, 1), SIMD3(-g, 0, -1), SIMD3(-g, 0, 1)].map(simd_normalize)
        let faces: [UInt32] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                               3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        // Among the leaves, and not merely near them: a corner of a leaf card is
        // as often as not cut away, and fruit hung there hangs in the air. The
        // middle of the longest side of a triangle is the middle of its card.
        let middle = SIMD3<Float>(0, 0.8, 0)
        let cards = stride(from: 0, to: leaves.indices.count - 2, by: 3).map { at -> (at: SIMD3<Float>, sway: Float) in
            let corners = (0..<3).map { Int(leaves.indices[at + $0]) }
            let sides = [(corners[0], corners[1]), (corners[1], corners[2]), (corners[2], corners[0])]
            let long = sides.max { simd_distance(leaves.points[$0.0], leaves.points[$0.1]) < simd_distance(leaves.points[$1.0], leaves.points[$1.1]) }!
            return ((leaves.points[long.0] + leaves.points[long.1]) / 2, (leaves.extras[long.0].y + leaves.extras[long.1].y) / 2)
        }
        let outer = cards.filter { $0.at.y > 0.35 && simd_length(($0.at - middle) * SIMD3(1, 0.8, 1)) > 0.40 }
        guard !outer.isEmpty else { return nil }
        var mesh = MeshPack.Mesh()
        for _ in 0..<17 {
            let leaf = outer[Int(random.next() % UInt64(outer.count))]
            let at = leaf.at + simd_normalize(leaf.at - middle) * 0.02
            for _ in 0..<4 {
                let centre = at + SIMD3(roll(-0.045, 0.045), roll(-0.055, 0.02), roll(-0.045, 0.045)), size = roll(0.017, 0.024)
                let base = UInt32(mesh.points.count), hue = roll(0, 0.99)
                mesh.points += ball.map { centre + $0 * size }
                mesh.normals += ball
                mesh.uvs += ball.map { SIMD2($0.x, $0.y) }
                mesh.extras += ball.map { _ in SIMD2(hue, leaf.sway) }
                mesh.indices += faces.map { $0 + base }
            }
        }
        return mesh
    }

    /// One of those that grow there, from close to and from farther off.
    private static func shape(of plant: Plant, _ leaves: SCNMaterial, on terrain: Terrain) -> SCNGeometry {
        let vines = Vines(seed: plant.seed), foot = terrain.height(atX: plant.spot.x, z: plant.spot.y)
        let shapes = [true, false].map { isNear in
            var mesh = vines.mesh(grown: plant.grown, isNear: isNear) { Float(terrain.height(atX: plant.spot.x + Double($0.x), z: plant.spot.y + Double($0.y)) - foot) }
            mesh.roots = Array(repeating: .zero, count: mesh.points.count)
            let shape = mesh.geometry()
            shape.materials = [leaves]
            return shape
        }
        shapes[0].levelsOfDetail = [SCNLevelOfDetail(geometry: shapes[1], worldSpaceDistance: CGFloat(Greenery.near)), SCNLevelOfDetail(geometry: nil, worldSpaceDistance: CGFloat(Greenery.far))]
        return shapes[0]
    }

    /// A round of water, and the wet earth about it.
    private static func disc() -> SCNGeometry {
        let around = 28, out = Float(ForageField.bank / ForageField.pool)
        var points: [SIMD3<Float>] = [.zero], uvs: [SIMD2<Float>] = [.zero], indices: [UInt32] = []
        for a in 0..<around {
            let angle = Float(a) / Float(around) * 2 * .pi, at = SIMD2(cos(angle), sin(angle)) * out
            points.append(SIMD3(at.x * pool, 0, at.y * pool))
            uvs.append(at)
            indices += [0, UInt32((a + 1) % around + 1), UInt32(a + 1)]
        }
        return SCNGeometry(sources: [.points(points), .normals(Array(repeating: SIMD3(0, 1, 0), count: points.count)), .uvs(uvs)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private static func wet(_ props: Props) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.shaderModifiers = [.geometry: Shaders.poolShape, .fragment: Shaders.pool]
        material.setValue(props.ripples, forKey: "poolRipples")
        material.setValue(props.noise, forKey: "poolNoise")
        return material
    }
}
