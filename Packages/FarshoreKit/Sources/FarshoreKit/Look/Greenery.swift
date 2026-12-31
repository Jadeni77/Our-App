import Foundation
import SceneKit
import simd
import UIKit

/// The woods, the undergrowth and the stones.
///
/// Three thousand plants are standing at once and a phone can draw a few
/// hundred well, so each is three things: a full model near you, a plainer one
/// a little way off, and past that a picture of itself. The pictures are one
/// mesh for the whole island and cost one draw; the models are borrowed from a
/// pool as you walk and given back behind you.
final class Greenery: Grounded {
    let root = SCNNode()
    var terrain: Terrain { didSet { meadow.terrain = terrain } }

    /// Metres. Full model to here, plain model to `far`, picture beyond.
    static let near: Float = 17
    static let far: Float = 52
    static let undergrowth: Float = 26

    private struct Standing {
        let thing: IslandThing
        let transform: simd_float4x4
        let at: SIMD3<Float>
        var node: Model?
        var isNear = false
        /// What there is of its trunk, if somebody has put an axe to it.
        var trunk: SCNGeometry?
    }

    /// A model on loan, near and mid.
    private final class Model: SCNNode {
        private let shapes: (near: [SCNGeometry], mid: [SCNGeometry])
        private let isTree: Bool

        init(_ shared: (near: [SCNGeometry], mid: [SCNGeometry]), isTree: Bool) {
            shapes = (shared.near.map { $0.toItself() }, shared.mid.enumerated().map { isTree && $0 == 1 ? $1.toItself() : $1 })
            self.isTree = isTree
            super.init()
            shared.near.forEach { _ in addChildNode(SCNNode()) }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        func wear(isNear: Bool, trunk: SCNGeometry?) {
            for (part, (child, shape)) in zip(childNodes, isNear ? shapes.near : shapes.mid).enumerated() {
                child.geometry = part == 0 ? trunk ?? shape : shape
                // A little way off, only a crown throws a shadow worth drawing.
                child.castsShadow = isNear || (isTree && part == 1)
            }
        }
    }

    /// Something that grew where somebody digs or builds now. It goes over, away from them, and dwindles into the ground as it does.
    private struct Going {
        /// Seconds.
        static let long = 0.75
        let node: SCNNode, kind: IslandThing.Kind
        /// How it stood, and what it turns about.
        let stood: simd_float4x4, axis: SIMD3<Float>
        var since = 0.0
        var isOver: Bool { since >= Self.long }

        func go() {
            let t = Float(since / Self.long), turn = simd_float4x4(simd_quatf(angle: 1.4 * t * t, axis: axis)), size = 1 - simd_smoothstep(0.3, 1, t)
            node.simdTransform = simd_float4x4(turn * stood.columns.0 * size, turn * stood.columns.1 * size, turn * stood.columns.2 * size, stood.columns.3)
        }
    }

    private var plants: [Standing] = []
    private var going: [Going] = []
    private var pool: [IslandThing.Kind: [Model]] = [:]
    private var models: [IslandThing.Kind: (near: [SCNGeometry], mid: [SCNGeometry])] = [:]
    private var ferns: [SIMD2<Int32>: [Standing]] = [:]
    private var fernNodes: [SIMD2<Int32>: (node: SCNNode, isNear: Bool, standing: [Int])] = [:]
    private var fernMeshes: [(near: MeshPack.Mesh, mid: MeshPack.Mesh)] = []
    private static let fernCell: Float = 9

    private let leaves: SCNMaterial
    private let undergrowthLeaves: SCNMaterial
    private let pictures: SCNMaterial
    private let wood: SCNMaterial
    private let stone: SCNMaterial
    private let meadow: Meadow
    /// What is simply lying there, and the pictures of whatever is far off.
    private var litter: [(thing: IslandThing, node: SCNNode)] = []
    private let distance = SCNNode()
    private let outlines: [String: MeshPack.Entry]
    private var fires: [FirePosition] = []
    private var shelters: [Shelter] = []
    /// Where everything stands, by the square metre, and where something has been dug up.
    private let rooted: [CellIndex: [SIMD2<Double>]]
    private var uprooted: Set<SIMD2<Double>> = []
    private var lastEye = SIMD3<Float>(repeating: .infinity)

    /// Everything here that fades with distance.
    var materials: [SCNMaterial] { [leaves, undergrowthLeaves, pictures, wood, stone] + meadow.materials }

    /// - Parameter lawns: the middle of every place where hares keep the grass short.
    init(things: [IslandThing], springs: [SIMD2<Float>] = [], lawns: [SIMD2<Float>] = [], terrain: Terrain, props: Props, in bundle: Bundle) {
        self.terrain = terrain
        rooted = Dictionary(grouping: things.map { SIMD2($0.x, $0.z) }) { terrain.cell(atX: $0.x, z: $0.y) }
        outlines = props.pack.entries
        leaves = props.leafy(props.leaves, shape: Shaders.plantShape, reach: SIMD4(Self.far - 4, Self.far, 0, 0))
        undergrowthLeaves = props.leafy(props.leaves, shape: Shaders.plantShape, reach: SIMD4(Self.undergrowth - 7, Self.undergrowth, 1, 0))
        pictures = props.leafy(props.pictures, shape: Shaders.farShape, reach: SIMD4(Self.far - 6, Self.far - 3, 0, 0))
        wood = props.solid(.wood, reach: SIMD4(Self.far - 4, Self.far, 0, 0))
        stone = props.solid(.stone, reach: SIMD4(230, 260, 0, 1))
        meadow = Meadow(terrain: terrain, springs: springs, lawns: lawns, props: props, in: bundle)
        root.addChildNode(meadow.root)

        let pack = props.pack, geometry = props.geometry
        for (kind, name) in [(IslandThing.Kind.tall, "tall"), (.windbent, "windbent"), (.bush, "bush"), (.shrub, "shrub")] {
            models[kind] = ([geometry("\(name)-wood", wood), geometry("\(name)-leaves", leaves)].compactMap { $0 },
                            [geometry("\(name)-wood-mid", wood), geometry("\(name)-leaves-mid", leaves)].compactMap { $0 })
        }
        fernMeshes = (0..<4).compactMap { k in
            guard let near = pack.mesh("fern\(k)"), let mid = pack.mesh("fern\(k)-mid") else { return nil }
            return (near, mid)
        }

        let stones = (0..<6).map { k in
            (geometry("rock\(k)", stone), geometry("rock\(k)-mid", stone))
        }
        let log = (geometry("log", stone), geometry("log-mid", stone)), shell = geometry("shell", wood)

        for thing in things {
            let stance = thing.stance(on: terrain), foot = stance.columns.3
            let at = SIMD3(foot.x, foot.y, foot.z)
            switch thing.kind {
            case .tall, .windbent, .bush, .shrub:
                plants.append(Standing(thing: thing, transform: stance, at: at))
            case .fern:
                let standing = Standing(thing: thing, transform: stance, at: at)
                ferns[Self.cell(at), default: []].append(standing)
            case .driftwood, .stone:
                // Whoever can be asked whether it is still there draws it: `ForageNodes`.
                break
            case .rock, .log, .shell:
                let node = SCNNode(geometry: shell)
                node.castsShadow = false
                if thing.kind == .rock || thing.kind == .log {
                    // Near and far, a shape of its own, because it casts a shadow
                    // with either.
                    let (near, mid) = thing.kind == .rock ? stones[thing.variant % 6] : log
                    node.geometry = near?.toItself()
                    node.geometry?.levelsOfDetail = [SCNLevelOfDetail(geometry: mid?.toItself(), worldSpaceDistance: 22)]
                    node.castsShadow = true
                }
                node.simdTransform = stance
                root.addChildNode(node)
                litter.append((thing, node))
            }
        }
        distance.castsShadow = false
        root.addChildNode(distance)
        uproot(at: Set(terrain.earth.plots.keys))
        clear()
    }

    /// `player` parts the grass; `eye` decides what is worth drawing; and nothing
    /// that can be walked through is left standing in one of the `fires` or in a shelter. There is
    /// no grass where it is `bare`: x, z, and how far from there. Nor on one of the `floors`.
    /// - Parameter dt: how long this picture lasts. What has to make way takes a moment for it.
    func apply(eye: SIMD3<Float>, player: SIMD3<Float>, fires: [FirePosition], bare: [SIMD3<Float>], shelters: [Shelter] = [], floors: [Floor] = [], dt: Double) {
        meadow.apply(eye: eye, player: player, bare: bare, floors: floors)
        if fires != self.fires || shelters.map(\.place) != self.shelters.map(\.place) {
            (self.fires, self.shelters) = (fires, shelters)
            clear()
        }
        if simd_distance(eye, lastEye) >= 0.8 {
            lastEye = eye
            for i in plants.indices { settle(&plants[i], eye: eye, player: player) }
            settleFerns(eye: eye, player: player)
        }
        for i in going.indices {
            going[i].since += dt
            if going[i].isOver { away(with: going[i].node, going[i].kind) } else { going[i].go() }
        }
        going.removeAll(where: \.isOver)
    }

    /// Something is in the way now that was not, or the other way round.
    private func clear() {
        for (thing, node) in litter { node.isHidden = isCleared(thing) }
        distance.geometry = asSeenFromFarOff()
        lastEye = SIMD3(repeating: .infinity)
    }

    /// Whether that was in the way of a fire or of a shelter, or is dug up. What cannot be walked through never is,
    /// however near it stands: neither is there on it. Nor on a bush with berries on it.
    private func isCleared(_ thing: IslandThing) -> Bool {
        thing.girth == 0 && (uprooted.contains(SIMD2(thing.x, thing.z)) || fires.contains { FireKit.covers(thing, x: $0.x, z: $0.z) } || shelters.contains { $0.covers(thing) })
    }

    func hasChanged(at cells: Set<CellIndex>) {
        let before = uprooted.count
        uproot(at: cells)
        if uprooted.count > before { clear() }
    }
    /// Nothing is left of what grew where somebody has been at the ground there.
    private func uproot(at cells: Set<CellIndex>) {
        meadow.hasChanged(at: cells)
        // What stands in a square metre goes by the points of the next one as well.
        for cell in cells {
            for near in [cell, CellIndex(x: cell.x - 1, z: cell.z), CellIndex(x: cell.x, z: cell.z - 1), CellIndex(x: cell.x - 1, z: cell.z - 1)] {
                for foot in rooted[near] ?? [] where terrain.earth.isTorn(atX: foot.x, z: foot.y) { uprooted.insert(foot) }
            }
        }
    }

    // MARK: - Lending out models

    private func settle(_ plant: inout Standing, eye: SIMD3<Float>, player: SIMD3<Float>) {
        if isCleared(plant.thing) {
            if let node = plant.node { goOver(node, plant, from: player) }
            return plant.node = nil
        }
        let away = simd_distance(plant.at, eye)
        guard away < Self.far + 1 else { return giveBack(&plant) }
        // A step of slack, so standing on the line does not flicker.
        let isNear = away < Self.near + (plant.isNear ? 1.5 : 0)
        if plant.node == nil, let shapes = models[plant.thing.kind] {
            let kind = plant.thing.kind
            let node = pool[kind]?.popLast() ?? Model(shapes, isTree: kind == .tall || kind == .windbent)
            node.simdTransform = plant.transform
            root.addChildNode(node)
            plant.node = node
            node.wear(isNear: isNear, trunk: plant.trunk)
        } else if isNear != plant.isNear {
            plant.node?.wear(isNear: isNear, trunk: plant.trunk)
        }
        plant.isNear = isNear
    }

    private func giveBack(_ plant: inout Standing) {
        guard let node = plant.node else { return }
        away(with: node, plant.thing.kind)
        plant.node = nil
    }
    /// Whoever comes next may have it.
    private func away(with node: SCNNode, _ kind: IslandThing.Kind) {
        node.removeFromParentNode()
        if let model = node as? Model { pool[kind, default: []].append(model) }
    }

    private func goOver(_ node: SCNNode, _ plant: Standing, from player: SIMD3<Float>) {
        let way = plant.at - player, long = simd_length(SIMD2(way.x, way.z))
        going.append(Going(node: node, kind: plant.thing.kind, stood: plant.transform, axis: long > 0.01 ? SIMD3(way.z, 0, -way.x) / long : SIMD3(1, 0, 0)))
    }

    private func settleFerns(eye: SIMD3<Float>, player: SIMD3<Float>) {
        let here = Self.cell(eye), reach = Int32((Self.undergrowth / Self.fernCell).rounded(.up))
        for (cell, held) in fernNodes where abs(cell.x - here.x) > reach || abs(cell.y - here.y) > reach {
            held.node.removeFromParentNode()
            fernNodes[cell] = nil
        }
        for x in (here.x - reach)...(here.x + reach) {
            for z in (here.y - reach)...(here.y + reach) {
                let cell = SIMD2(x, z)
                guard let all = ferns[cell], !fernMeshes.isEmpty else { continue }
                let standing = all.indices.filter { !isCleared(all[$0].thing) }
                let isNear = abs(x - here.x) <= 1 && abs(z - here.y) <= 1
                let held = fernNodes[cell]
                if let held, held.isNear == isNear, held.standing == standing { continue }
                // They are one mesh as long as they stand. Whichever goes gets one of its own for that.
                for i in held?.standing ?? [] where !standing.contains(i) {
                    let node = SCNNode()
                    show([all[i]], isNear: isNear, in: node, asTheyStand: false)
                    goOver(node, all[i], from: player)
                }
                let node = held?.node ?? SCNNode()
                show(standing.map { all[$0] }, isNear: isNear, in: node)
                fernNodes[cell] = (node, isNear, standing)
            }
        }
    }
    /// - Parameter asTheyStand: each of them where it grows. Otherwise it is up to the node where that is.
    private func show(_ ferns: [Standing], isNear: Bool, in node: SCNNode, asTheyStand: Bool = true) {
        var mesh = MeshPack.Mesh()
        for fern in ferns {
            let shape = fernMeshes[fern.thing.variant % fernMeshes.count]
            mesh.add(isNear ? shape.near : shape.mid, asTheyStand ? fern.transform : matrix_identity_float4x4)
        }
        node.geometry = ferns.isEmpty ? nil : mesh.geometry()
        node.geometry?.materials = [undergrowthLeaves]
        node.castsShadow = false
        if node.parent == nil { root.addChildNode(node) }
    }

    // MARK: - Trees that are cut down

    /// That is what there is of its trunk now, for as long as it stands.
    func wear(_ wood: [MeshPack.Mesh], on tree: IslandThing) {
        guard let i = plants.firstIndex(where: { $0.thing == tree }) else { return }
        var all = MeshPack.Mesh()
        for part in wood { all.add(part, matrix_identity_float4x4) }
        let trunk = all.geometry()
        trunk.materials = [self.wood]
        plants[i].trunk = trunk
        plants[i].node?.wear(isNear: plants[i].isNear, trunk: trunk)
    }

    /// It has been struck, and is so far over, about its foot.
    func lean(_ tree: IslandThing, _ turn: simd_quatf) {
        guard let plant = plants.first(where: { $0.thing == tree }), let node = plant.node else { return }
        var over = simd_float4x4(turn) * plant.transform
        over.columns.3 = plant.transform.columns.3
        node.simdTransform = over
    }

    /// Those do not stand there any more, if they did.
    func take(_ trees: [IslandThing]) {
        let gone = plants.indices.filter { trees.contains(plants[$0].thing) }
        // What there is to see from far off is one shape, and all of it is made again.
        guard !gone.isEmpty else { return }
        for i in gone { giveBack(&plants[i]) }
        for i in gone.reversed() { plants.remove(at: i) }
        distance.geometry = asSeenFromFarOff()
    }

    // MARK: - Pieces

    private static func cell(_ at: SIMD3<Float>) -> SIMD2<Int32> {
        SIMD2(Int32((at.x / fernCell).rounded(.down)), Int32((at.z / fernCell).rounded(.down)))
    }

    private static func pictureName(_ kind: IslandThing.Kind) -> String {
        switch kind {
        case .tall: return "tall-leaves-mid"
        case .windbent: return "windbent-leaves-mid"
        case .bush: return "bush-leaves-mid"
        default: return "shrub-leaves-mid"
        }
    }

    /// Which picture sheet, in the order the plant tool stacks them.
    fileprivate static func sheet(_ kind: IslandThing.Kind) -> Float {
        switch kind {
        case .windbent: return 0
        case .tall: return 1
        case .bush: return 2
        default: return 3
        }
    }

    private func asSeenFromFarOff() -> SCNGeometry {
        var far = Far()
        for plant in plants where !isCleared(plant.thing) { far.add(plant, picture: outlines[Self.pictureName(plant.thing.kind)]?.far) }
        return far.geometry(pictures)
    }

    /// The pictures of trees, all of them, as one mesh.
    private struct Far {
        var mesh = MeshPack.Mesh()
        var feet: [SIMD2<Float>] = []

        mutating func add(_ plant: Standing, picture: [Float]?) {
            guard let picture, picture.count == 4 else { return }
            let s = Float(plant.thing.scale), turn = Float(plant.thing.turn)
            let aside = SIMD2(picture[2] * cos(turn) + picture[3] * sin(turn), -picture[2] * sin(turn) + picture[3] * cos(turn)) * s
            let base = UInt32(mesh.points.count)
            for corner in [SIMD2<Float>(-0.5, 0), SIMD2(0.5, 0), SIMD2(0.5, 1), SIMD2(-0.5, 1)] {
                mesh.points.append(plant.at + SIMD3(aside.x, 0, aside.y))
                mesh.normals.append(SIMD3(picture[0] * s, picture[1] * s, 0))
                mesh.uvs.append(corner)
                mesh.extras.append(SIMD2(Greenery.sheet(plant.thing.kind) + min(turn / (2 * .pi), 0.9999), s))
                feet.append(SIMD2(plant.at.x, plant.at.z))
            }
            mesh.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }

        func geometry(_ material: SCNMaterial) -> SCNGeometry {
            let geometry = SCNGeometry(sources: [.points(mesh.points), .normals(mesh.normals), .uvs(mesh.uvs), .uvs(mesh.extras), .uvs(feet)],
                                       elements: [SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)])
            geometry.materials = [material]
            return geometry
        }
    }
}

/// Grass, underfoot and out to where the ground's own colour can stand for it,
/// and flowers in it.
///
/// Two rings of blades: thick and fine near you, sparser and broader beyond, so
/// the edge of one is hidden in the start of the next.
final class Meadow: Grounded {
    let root = SCNNode()
    var terrain: Terrain
    private var rings: [(node: SCNNode, material: SCNMaterial, step: Float)] = []
    private let springs: [SIMD2<Float>], lawns: [SIMD3<Float>], bare: BareGround
    var materials: [SCNMaterial] { rings.map(\.material) }

    /// Metres: between tufts, how far they reach, how tall, and where they start.
    private static let near = SIMD4<Float>(0.29, 11.5, 0.40, 0)
    private static let beyond = SIMD4<Float>(0.60, 38, 0.44, 10.5)
    private static let flowers = SIMD4<Float>(0.62, 24, 0.34, 0)

    init(terrain: Terrain, springs: [SIMD2<Float>] = [], lawns: [SIMD2<Float>] = [], props: Props, in bundle: Bundle) {
        self.springs = springs
        self.lawns = lawns.map { SIMD3($0.x, $0.y, Float(HareRules.wide)) }
        self.terrain = terrain
        bare = BareGround(for: terrain)
        let heights = SCNMaterialProperty(contents: Textures.heights(of: terrain.field) as Any)
        let cover = Textures.property(Textures.data(GroundCover.assetName(for: terrain.definition), "png", in: bundle))
        func plant(_ ring: SIMD4<Float>, _ material: SCNMaterial, _ geometry: SCNGeometry) {
            material.setValue(heights, forKey: "meadowGround")
            material.setValue(cover, forKey: "meadowCover")
            material.setValue(props.noise, forKey: "meadowNoise")
            material.setValue(bare.picture, forKey: "meadowDug")
            material.setValue(NSValue(scnVector4: SCNVector4(ring.x, ring.y, ring.z, ring.w)), forKey: "meadow")
            material.setValue(NSValue(scnVector4: SCNVector4(Float(terrain.extent), Float(terrain.definition.heightScale),
                                                             Float(terrain.definition.seaLevel), 0)), forKey: "meadowIsle")
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.castsShadow = false
            // The plants are moved a long way from where the mesh says they are.
            node.boundingBox = (SCNVector3(-ring.y, -80, -ring.y), SCNVector3(ring.y, 80, ring.y))
            root.addChildNode(node)
            rings.append((node, material, ring.x))
        }
        plant(Self.near, props.alive(Self.bladed(), .zero), Self.crowd(Self.near, of: Self.tuft(blades: 9, bends: true)))
        plant(Self.beyond, props.alive(Self.bladed(), .zero), Self.crowd(Self.beyond, of: Self.tuft(blades: 6, bends: false)))
        plant(Self.flowers, props.leafy(props.leaves, shape: Shaders.flowerShape, surface: Shaders.flowers, reach: .zero),
              Self.crowd(Self.flowers, of: Self.crossedCards()))
    }

    func hasChanged(at cells: Set<CellIndex>) { bare.mark(cells, as: terrain.earth) }

    func apply(eye: SIMD3<Float>, player: SIMD3<Float>, bare: [SIMD3<Float>], floors: [Floor]) {
        func nearest(_ spots: [SIMD3<Float>], _ most: Int) -> [SIMD3<Float>] {
            func away(_ spot: SIMD3<Float>) -> Float { hypot(spot.x - eye.x, spot.y - eye.z) }
            return Array(spots.sorted { away($0) < away($1) }.prefix(most))
        }
        // The one spring near enough to be looked into, since no two are that close;
        // and the fires.
        let pools = springs.map { SIMD3($0.x, $0.y, Float(ForageField.pool) - 0.06) }
        func given(_ spots: [SIMD3<Float>]) -> NSValue {
            var places = simd_float4x4(columns: (Self.nowhere, Self.nowhere, Self.nowhere, Self.nowhere))
            for (i, place) in spots.enumerated() { places[i] = SIMD4(place, 0) }
            return NSValue(scnMatrix4: SCNMatrix4(places))
        }
        let places = given(nearest(pools, 1) + nearest(bare, Firelight.most)), short = given(nearest(lawns, 4))
        // Over the ground that it all stands on. A hole is lower than that.
        let over = max(eye.y - Float(terrain.original(atX: Double(eye.x), z: Double(eye.z))), 0), under = Floor.columns(floors, seenFrom: eye)
        for ring in rings {
            ring.node.simdPosition = SIMD3((eye.x / ring.step).rounded() * ring.step, eye.y, (eye.z / ring.step).rounded() * ring.step)
            ring.material.setValue(NSValue(scnVector4: SCNVector4(player.x, player.z, over, 0)), forKey: "plantReach")
            ring.material.setValue(places, forKey: "meadowBare")
            ring.material.setValue(short, forKey: "meadowLawns")
            ring.material.setValue(under, forKey: "meadowFloors")
        }
    }
    private static let nowhere = SIMD4<Float>(0, 0, -10, 0)

    private static func bladed() -> SCNMaterial {
        let material = IslandLook.outdoors(surface: Shaders.blade, geometry: Shaders.bladeShape, lighting: Shaders.leafLight)
        material.lightingModel = .lambert
        material.isDoubleSided = true
        return material
    }

    /// One plant's vertices as (across, up, which), and how they join.
    private typealias Plant = (points: [SIMD3<Float>], indices: [UInt32])

    private static func tuft(blades: Int, bends: Bool) -> Plant {
        var plant: Plant = ([], [])
        for blade in 0..<blades {
            let k = Float(blade), base = UInt32(plant.points.count)
            if bends {
                plant.points += [SIMD3(-1, 0, k), SIMD3(1, 0, k), SIMD3(-1, 0.52, k), SIMD3(1, 0.52, k), SIMD3(0, 1, k)]
                plant.indices += [0, 1, 3, 0, 3, 2, 2, 3, 4].map { base + $0 }
            } else {
                plant.points += [SIMD3(-1, 0, k), SIMD3(1, 0, k), SIMD3(0, 1, k)]
                plant.indices += [base, base + 1, base + 2]
            }
        }
        return plant
    }

    private static func crossedCards() -> Plant {
        var plant: Plant = ([], [])
        for card in 0..<3 {
            let base = UInt32(plant.points.count)
            plant.points += [SIMD2<Float>(-0.5, 0), SIMD2(0.5, 0), SIMD2(0.5, 1), SIMD2(-0.5, 1)].map { SIMD3($0.x, $0.y, Float(card)) }
            plant.indices += [0, 1, 2, 0, 2, 3].map { base + $0 }
        }
        return plant
    }

    /// That plant, once for every cell of the grid within reach.
    private static func crowd(_ ring: SIMD4<Float>, of plant: Plant) -> SCNGeometry {
        var mesh = MeshPack.Mesh()
        let n = Int(ring.y / ring.x) + 1
        for i in -n...n {
            for j in -n...n {
                let away = Float(i * i + j * j).squareRoot() * ring.x
                guard away < ring.y + ring.x, away > ring.w - ring.x * 2 else { continue }
                let base = UInt32(mesh.points.count)
                mesh.points += plant.points
                mesh.extras += Array(repeating: SIMD2(Float(i), Float(j)), count: plant.points.count)
                mesh.indices += plant.indices.map { base + $0 }
            }
        }
        mesh.normals = Array(repeating: SIMD3(0, 1, 0), count: mesh.points.count)
        mesh.uvs = Array(repeating: .zero, count: mesh.points.count)
        return mesh.geometry()
    }
}

extension Terrain {
    /// Which way is up from the slope there, for something that lies on it.
    func up(atX x: Double, z: Double) -> SIMD3<Float> {
        simd_normalize(SIMD3(Float(height(atX: x - 0.6, z: z) - height(atX: x + 0.6, z: z)), 1.2,
                             Float(height(atX: x, z: z - 0.6) - height(atX: x, z: z + 0.6))))
    }
}

extension IslandThing {
    /// How deep a slim tree is in the ground, and a bush, for every one of its size.
    static let rooted = 0.06

    /// Where it stands and how. Trees grow upright and a little way into the
    /// ground; stones and ferns lie with the slope.
    func stance(on terrain: Terrain) -> simd_float4x4 {
        var foot = SIMD3(Float(x), Float(terrain.height(atX: x, z: z)), Float(z)), up = SIMD3<Float>(0, 1, 0)
        switch kind {
        case .windbent: foot.y -= 0.17 * Float(scale)
        case .tall, .bush, .shrub: foot.y -= Float(Self.rooted * scale)
        case .fern, .rock, .log, .driftwood, .shell, .stone:
            up = terrain.up(atX: x, z: z)
        }
        var m = simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: up) * simd_quatf(angle: Float(turn), axis: SIMD3(0, 1, 0)))
        let s = Float(scale)
        m.columns.0 *= s
        m.columns.1 *= s
        m.columns.2 *= s
        m.columns.3 = SIMD4(foot, 1)
        return m
    }
}
