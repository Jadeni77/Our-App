import Foundation
import SceneKit
import simd

/// Everything there is to see of a tree that somebody cuts down.
///
/// As long as it stands it is one of those in `Greenery`, with a notch in it. From when it breaks it is
/// here: its stump, and the rest of it on its way down. The logs that are left of that are in `Logs`.
final class TimberNodes: SCNNode, Grounded {
    /// Where the notch was (see `FelledTree.mark`), and how many logs there were in what came down. If that is not the same it is another stump, and they are other logs.
    struct Cut: Equatable { let mark: SIMD2<Double>, many: Int }

    /// What is left of a tree: its stump and its logs. To work that out takes longer than there is for a
    /// picture, so it can be done on any thread.
    struct Remains {
        let tree: Tree, cut: Cut
        /// What there is of its stump to walk into.
        let stumpInTheWay: Obstacle
        var logs: [Logs.Log]
        /// Those of them that are part of a shelter. Where they are in it is for `Shelters` to say.
        var built: [Logs.Log] = []
        fileprivate let stump: SCNGeometry
    }

    /// A tree that is cut through, and every shape it takes from there on.
    struct Fallen {
        /// Its stump is there at once, and its logs when it is down.
        let remains: Remains, fall: Fall
        /// Which way it falls, as a heading.
        let way: Double
        /// What comes down, and what there is of that besides the logs.
        fileprivate let stem: SCNGeometry, rest: SCNGeometry
        var tree: Tree { remains.tree }
    }

    /// The one on its way down, and what shows its logs.
    private struct Falling { var fall: Fall; let logs: [(log: Logs.Log, node: SCNNode)], rest: SCNGeometry }

    /// What everything that lies there is made of, and what a tree is that does not stand where it grew.
    private let lying: SCNMaterial, falling: (wood: SCNMaterial, leaves: SCNMaterial)
    var terrain: Terrain { didSet { (bits.terrain, logs.terrain, shelters.terrain) = (terrain, terrain, terrain) } }
    /// Nobody digs where a log lies or a shelter stands, but there are leaves everywhere.
    func hasChanged(at cells: Set<CellIndex>) { bits.hasChanged(at: cells) }
    private let timber: Timber, greenery: Greenery
    /// Where on a tree there are leaves, in its own space.
    private let leaves: [SIMD3<Float>]
    /// The one on its way down, with its branches, and its leaves. There is never more than one.
    private let whole = SCNNode(), stem = SCNNode(), crown = SCNNode()
    private let bits: Bits, dust = Dust()
    private var down: Falling?
    /// The last stroke, for as long as the tree trembles.
    private var blow: (tree: IslandThing, axis: SIMD3<Float>, since: Double)?
    /// By the names of their trees.
    private var stumps: [Int: SCNNode] = [:]
    /// What is left of all of them besides, and what was built of that.
    let logs: Logs, shelters: Shelters
    let outlines = Outlines()
    /// One of what lies there, to be drawn before there is any.
    private let sample = SCNNode()
    private var random = SeededRandom(seed: 0x71BE5)

    private static let up = SIMD3<Float>(0, 1, 0)

    /// Everything here that fades with distance.
    var outdoors: [SCNMaterial] { [lying, falling.wood, falling.leaves] + bits.outdoors }

    init(_ timber: Timber, _ props: Props, among greenery: Greenery, on terrain: Terrain) {
        (self.timber, self.greenery, self.terrain) = (timber, greenery, terrain)
        // A stump is never as high as somebody's chest: nothing has to part for them.
        let near = Greenery.far - 4, far = Greenery.far
        lying = props.timber(reach: SIMD4(near, far, 0, 1))
        falling = props.falling(reach: SIMD4(near, far, 0, 0))
        let leafy = props.pack.mesh("tall-leaves") ?? MeshPack.Mesh()
        leaves = leafy.points
        bits = Bits(props, on: terrain)
        logs = Logs(on: terrain)
        shelters = Shelters(on: terrain)
        super.init()
        crown.geometry = Self.twigs(leafy)
        crown.geometry?.materials = [falling.leaves]
        sample.geometry = timber.twigs.geometry()
        sample.geometry?.materials = [lying]
        for node in [stem, crown] { whole.addChildNode(node) }
        for node in [whole, sample, bits, dust, logs, shelters, outlines] { addChildNode(node) }
        for node in [whole, sample] { node.isHidden = true }
        fade(0, 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Its leaves, and at every corner of them the middle of the twig that they are on, and when that comes
    /// off: see `Shaders.fallingLeaves`.
    private static func twigs(_ leaves: MeshPack.Mesh) -> SCNGeometry {
        // Every twig is a card or two of its own, and shares no corner with another.
        var above = Array(leaves.points.indices)
        func top(_ i: Int) -> Int {
            var i = i
            while above[i] != i { (above[i], i) = (above[above[i]], above[i]) }
            return i
        }
        for i in stride(from: 0, to: leaves.indices.count, by: 3) {
            let first = top(Int(leaves.indices[i]))
            for k in 1...2 { above[top(Int(leaves.indices[i + k]))] = first }
        }
        var knots: [Int: (sum: SIMD3<Float>, count: Float)] = [:]
        for i in leaves.points.indices {
            let known = knots[top(i)] ?? (.zero, 0)
            knots[top(i)] = (known.sum + leaves.points[i], known.count + 1)
        }
        var random = SeededRandom(seed: 0x7316), whens: [Int: Float] = [:], here: [SIMD2<Float>] = [], more: [SIMD2<Float>] = []
        for i in leaves.points.indices {
            let own = top(i), knot = knots[own]!.sum / knots[own]!.count, when = whens[own] ?? Float(random.nextDouble())
            whens[own] = when
            here.append(SIMD2(knot.x, knot.y))
            more.append(SIMD2(knot.z, when))
        }
        return SCNGeometry(sources: [.points(leaves.points), .normals(leaves.normals), .uvs(leaves.uvs), .uvs(leaves.extras), .uvs(here), .uvs(more)],
                           elements: [SCNGeometryElement(indices: leaves.indices, primitiveType: .triangles)])
    }

    private func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * Float(random.nextDouble()) }

    // MARK: - Strokes

    /// It has had one more.
    /// - Parameters:
    ///   - way: which way that went, as a heading.
    ///   - height: of the ground that whoever struck it stands on.
    func strike(_ felling: Felling, from way: Double, standing height: Double) {
        let tree = felling.tree.thing, out = SIMD3(Float(-sin(way)), 0, Float(-cos(way))), stance = tree.stance(on: terrain)
        greenery.wear(felling.wood + [timber.twigs], on: tree)
        blow = (tree, simd_cross(Self.up, -out), 0)
        bits.chips(from: felling.edge(from: way, standing: height).last, out, isFirst: felling.strokes < 3)
        bits.leaves(from: (0..<Int(between(2, 5))).map { _ in leaf(stance) }, size: Float(tree.scale))
    }

    /// Somewhere among its leaves.
    private func leaf(_ lie: simd_float4x4) -> SIMD3<Float> {
        guard !leaves.isEmpty else { return simd_make_float3(lie.columns.3) }
        return simd_make_float3(lie * SIMD4(leaves[Int(random.next() % UInt64(leaves.count))], 1))
    }

    /// There and back a few times, about its foot, and less every time.
    private func tremble(_ dt: Double) {
        guard var blow else { return }
        blow.since += dt
        let t = Float(blow.since), isOver = t > 0.7
        greenery.lean(blow.tree, simd_quatf(angle: isOver ? 0 : 0.012 * exp(-t * 7) * sin(t * 50), axis: blow.axis))
        self.blow = isOver ? nil : blow
    }

    // MARK: - Down

    /// What becomes of a tree that is through. May be asked on any thread, and so it is told how the ground is and does not look it up: somebody could be
    /// digging just then.
    /// - Parameter heading: which way it falls.
    func cut(_ felling: Felling, toward heading: Double, on terrain: Terrain) -> Fallen? {
        guard let felled = felling.felled, let mark = felling.mark else { return nil }
        let tree = felling.tree
        func withTwigs(_ mesh: MeshPack.Mesh) -> SCNGeometry {
            var mesh = mesh
            mesh.add(timber.twigs, matrix_identity_float4x4)
            return mesh.geometry()
        }
        let fall = Fall(felled, of: timber, tree.thing, toward: heading, on: terrain)
        let logs = felled.logs.indices.map { n in (n: n, place: fall.places[n].written, lie: fall.resting[n]) }
        return Fallen(remains: remains(of: tree, mark, felled, logs, on: terrain), fall: fall, way: heading, stem: withTwigs(felled.stem), rest: withTwigs(felled.rest))
    }

    /// What is left of one that was cut down on another day, by what was written down of it. May be asked
    /// on any thread, like `cut`.
    /// - Parameter built: which logs are part of a shelter.
    func remains(of tree: Tree, _ known: FelledTree, besides built: Set<LogName> = [], on terrain: Terrain) -> Remains {
        let size = Float(tree.thing.scale), felled = timber.fell([timber.wood], behind: Felling.notch(at: known.mark, in: tree.thing, timber), size: size, atLeast: known.logs.count)
        let logs = zip(felled.logs, known.logs).enumerated().compactMap { n, log -> (n: Int, place: FelledTree.Log, lie: simd_float4x4)? in
            // Which side of it was up is not written down.
            log.1.map { (n, $0, log.0.rest(Fall.Place(x: $0.x, z: $0.z, yaw: $0.yaw, roll: 0), size: size, on: terrain)) }
        }
        let part = felled.logs.indices.filter { built.contains(LogName(tree: tree.name, n: $0)) }.map { (n: $0, place: FelledTree.Log(x: 0, z: 0, yaw: 0), lie: matrix_identity_float4x4) }
        var remains = remains(of: tree, known.mark, felled, logs + part, on: terrain)
        (remains.logs, remains.built) = (Array(remains.logs.prefix(logs.count)), Array(remains.logs.dropFirst(logs.count)))
        return remains
    }

    private func remains(of tree: Tree, _ mark: SIMD2<Double>, _ felled: Timber.Felled, _ logs: [(n: Int, place: FelledTree.Log, lie: simd_float4x4)], on terrain: Terrain) -> Remains {
        // By where a thing is it has a shade of its own, and these are all of one tree.
        let stance = tree.thing.stance(on: terrain), tint = Shaders.tint(ofRoot: simd_make_float3(stance.columns.3))
        func tinted(_ mesh: MeshPack.Mesh) -> SCNGeometry {
            var mesh = mesh
            for i in mesh.extras.indices { mesh.extras[i].y = tint }
            return mesh.geometry()
        }
        let top = Double((stance * SIMD4(felled.notch.rim, 1)).y) - terrain.height(atX: tree.thing.x, z: tree.thing.z)
        let all = logs.map { n, place, lie in
            Logs.Log(name: LogName(tree: tree.name, n: n), wood: felled.logs[n], size: Float(tree.thing.scale), tint: tint, shape: tinted(felled.logs[n].wood), place: place, lie: lie)
        }
        return Remains(tree: tree, cut: Cut(mark: mark, many: felled.logs.count), stumpInTheWay: Obstacle(x: tree.thing.x, z: tree.thing.z, radius: tree.thing.girth, top: top), logs: all, stump: tinted(felled.stump))
    }

    /// It breaks, and starts to fall.
    func fell(_ fallen: Fallen) {
        finish()
        put(fallen.remains)
        for geometry in [fallen.stem, fallen.rest] { geometry.materials = [falling.wood] }
        stem.geometry = fallen.stem
        down = Falling(fall: fallen.fall, logs: fallen.remains.logs.map { log in
            let node = SCNNode(geometry: log.shape)
            node.isHidden = true
            addChildNode(node)
            return (log, node)
        }, rest: fallen.rest)
        whole.simdTransform = fallen.fall.lie
        whole.isHidden = false
        root = simd_make_float3(fallen.tree.thing.stance(on: terrain).columns.3)
        floor = ground(under: fallen)
        fade(0, 0)
    }
    /// Where the one on its way down stood, and the ground that its crown comes down on: see
    /// `Shaders.fallingWood`.
    private var root = SIMD3<Float>.zero, floor = SIMD3<Float>.zero

    /// All of its crown lies on one slope, more or less.
    private func ground(under fallen: Fallen) -> SIMD3<Float> {
        let tree = fallen.tree.thing, off = fallen.fall.places.last.map { SIMD2($0.x - tree.x, $0.z - tree.z) } ?? SIMD2(0, 1)
        let middle = SIMD2(tree.x, tree.z) + simd_normalize(off) * (3.2 * tree.scale), aside = 1.5
        func height(_ x: Double, _ z: Double) -> Double { terrain.height(atX: middle.x + x, z: middle.y + z) }
        let (west, east, north, south) = (height(-aside, 0), height(aside, 0), height(0, -aside), height(0, aside))
        let up = simd_normalize(SIMD3((west - east) / (2 * aside), 1, (north - south) / (2 * aside)))
        return SIMD3<Float>(SIMD3(up.x, up.z, simd_dot(up, SIMD3(middle.x, (west + east + north + south) / 4, middle.y))))
    }

    /// One that came down before, as it lies there.
    func lay(_ remains: Remains) {
        put(remains)
        for log in remains.logs { logs.lay(log) }
    }

    /// Those came down before, and what there is of them is still to come.
    func clear(_ trees: [Tree]) { greenery.take(trees.map(\.thing)) }

    /// Its stump, where it stood. If there is one there already it was somebody else who had cut it down.
    func put(_ remains: Remains) {
        greenery.take([remains.tree.thing])
        if blow?.tree == remains.tree.thing { blow = nil }
        for shape in [remains.stump] + (remains.logs + remains.built).map(\.shape) { shape.materials = [lying] }
        let stump = SCNNode(geometry: remains.stump)
        stump.simdTransform = remains.tree.thing.stance(on: terrain)
        addChildNode(stump)
        stumps.updateValue(stump, forKey: remains.tree.name)?.removeFromParentNode()
    }

    /// So much of it is gone, and the rest has gone down so far.
    private func fade(_ gone: Float, _ sunk: Float) {
        for paint in [falling.wood, falling.leaves] {
            paint.setValue(NSValue(scnVector4: SCNVector4(SIMD4(root, 1 + gone))), forKey: "plantRoot")
            paint.setValue(NSValue(scnVector4: SCNVector4(SIMD4(floor, sunk))), forKey: "plantFloor")
        }
    }

    /// The one on its way down is there at once.
    private func finish() {
        guard let down else { return }
        for (log, node) in down.logs { logs.lay(log, node) }
        whole.isHidden = true
        self.down = nil
    }

    private func fall(_ dt: Double) -> [Fall.Event] {
        guard down != nil else { return [] }
        let events = down!.fall.go(on: dt), fall = down!.fall
        whole.simdTransform = fall.lie
        fade(fall.gone, fall.sunk)
        for event in events {
            switch event {
            case .cracks, .rushes, .thuds, .settles: break
            case .touches: scatter(fall.lie)
            case .lands: dust(from: 1.3...2.4, 5, fall.lie, hard: 0.9)
            case .breaks:
                dust(from: 0.4...1.0, 3, fall.lie, hard: 0.6)
                stem.geometry = down!.rest
            }
        }
        for (log, lie) in zip(down!.logs, fall.logs) {
            log.node.simdTransform = lie
            log.node.isHidden = false
        }
        if fall.isOver { finish() }
        return events
    }

    /// Its leaves are on the ground. Many of them stay there when it is still again, and until then they
    /// are everywhere.
    private func scatter(_ lie: simd_float4x4) {
        let size = simd_length(simd_make_float3(lie.columns.1))
        let there = (0..<400).map { _ in leaf(lie) }.filter { (at: SIMD3<Float>) -> Bool in Double(at.y) > terrain.height(atX: Double(at.x), z: Double(at.z)) }
        bits.burst(from: Array(there.prefix(150)), size: size)
        dust(from: 2.4...3.6, 5, lie, hard: 0.55)
    }

    /// From under that part of the trunk.
    private func dust(from part: ClosedRange<Float>, _ count: Int, _ lie: simd_float4x4, hard: Float) {
        dust.rise(from: (0..<count).map { n in
            let y = part.lowerBound + (part.upperBound - part.lowerBound) * (Float(n) + between(0.2, 0.8)) / Float(count), at = lie * SIMD4(timber.middle(at: min(y, Timber.top)) + Self.up * max(y - Timber.top, 0), 1)
            return SIMD3(at.x, Float(terrain.surface(atX: Double(at.x), z: Double(at.z))), at.z)
        }, hard: hard)
    }

    // MARK: - One picture

    /// - Returns: what there is to hear of it, and to feel.
    func step(_ dt: Double, eye: SIMD3<Float>, sky: SkyState) -> [Fall.Event] {
        tremble(dt)
        let events = fall(dt)
        bits.step(dt, eye: eye)
        dust.step(dt, sky: sky)
        for stump in stumps.values { Self.show(stump, from: eye) }
        return events
    }

    /// From so far off that there is nothing to be seen of it, it is not drawn, and it has a shadow where trees do.
    static func show(_ node: SCNNode, from eye: SIMD3<Float>) {
        let away = simd_distance(node.simdPosition, eye), isFar = away > Greenery.far + 1, isNear = away < Greenery.near
        if node.isHidden != isFar { node.isHidden = isFar }
        if node.castsShadow != isNear { node.castsShadow = isNear }
    }

    /// The lower end of that one has come down on the ground, or out of it.
    func knock(at lie: simd_float4x4, _ load: Carrying.Load) {
        let ends = [load.long(1), -load.long(-1)].map { simd_make_float3(lie * SIMD4(load.at($0).at, 1)) }, low = ends[0].y < ends[1].y ? ends[0] : ends[1]
        dust.rise(from: [SIMD3(low.x, Float(terrain.surface(atX: Double(low.x), z: Double(low.z))), low.z)], hard: 0.45)
    }

    /// That one has come down there, off somebody's shoulder.
    func thud(under log: Logs.Log) {
        dust.rise(from: [-0.3, 0, 0.3].map { far in
            let at = log.lie * SIMD4(Float(far) * log.wood.long, 0, 0, 1)
            return SIMD3(at.x, Float(terrain.surface(atX: Double(at.x), z: Double(at.z))), at.z)
        }, hard: 0.35)
    }

    /// Everything that there can be of it, there, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        settle()
        stem.geometry = stem.geometry ?? timber.twigs.geometry()
        stem.geometry?.materials = [falling.wood]
        for node in [whole, sample] {
            node.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.3, 0.3, 0.3, 1))
            node.isHidden = false
        }
        root = place
        fade(0, 0)
        outlines.rehearse({ timber.twigs.geometry() }, at: place)
        bits.chips(from: place, SIMD3(0, 0, 1), isFirst: true)
        bits.leaves(from: Array(repeating: place, count: 14), size: 1)
        bits.step(0.05, eye: place)
        dust.rise(from: [place], hard: 1)
        dust.step(0.2, sky: SkyState(timeOfDay: 0.3))
    }

    /// Another day. All that was in the air is down.
    func settle() {
        finish()
        for node in [whole, sample] { node.isHidden = true }
        bits.settle()
        dust.settle()
        outlines.settle()
    }
}
