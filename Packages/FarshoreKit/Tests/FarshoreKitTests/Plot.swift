import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A shelter in a meadow, out of real logs, and somebody who goes on with it or takes it apart.
///
/// What the store has to say to that is in `IslandShelterTests`. Here it always says yes.
@MainActor final class Plot {
    static let frame = Yard.frame
    let terrain: Terrain, player = PlayerNode(), woodcutting: Woodcutting, id = UUID()
    /// Where it is, and the same as the rules know it, without any logs.
    let place: Shelter.Place, bare: Shelter
    /// All logs that there are. The first of them are in it, in this order, and the next one lies in front of it.
    let names: [LogName]
    var obstacles: Obstacles
    private(set) var time = 0.0
    private(set) var events: [(what: Woodcutting.Event, at: Double)] = []

    var shelters: Shelters { woodcutting.nodes.shelters }
    var logs: Logs { woodcutting.nodes.logs }
    /// Where they are, and which way they look, in its own space.
    var own: SIMD2<Double> { bare.own(SIMD2(player.worldX, player.worldZ)) }
    var sight: SIMD2<Double> { bare.own(bare.spot(0, 0) + SIMD2(sin(player.facing), cos(player.facing))) }

    /// - Parameters:
    ///   - who: `nil` is somebody without a figure.
    ///   - built: how many logs are in it already, and `thin` which of them have their thinner end up.
    ///   - sizes: how big the trees are that they come from, one after the other.
    ///   - from: where they stand, and `next` where the next log lies, in its own space.
    init(_ who: Person.Who? = .woman, built: Int, of sizes: [Double] = Yard.sizes, thin: (Int) -> Bool = { $0 % 2 == 0 }, from: SIMD2<Double> = SIMD2(0, 2.2), next: SIMD2<Double> = SIMD2(0, 3.3),
         yaw: Double = 0.6, among more: [Obstacle] = [], on terrain: Terrain = Ground.flat()) throws {
        let props = try #require(Handy.island), timber = try #require(Timber(props.pack))
        place = Shelter.Place(x: 32, z: 32, yaw: yaw)
        bare = Shelter(id: id, place: place, logs: [])
        self.terrain = terrain
        // In a row at the edge of the meadow, far from everything.
        var trees: [Tree] = [], felled: [FelledTree] = [], names: [LogName] = []
        let lies = bare.spot(next.x, next.y)
        while names.count <= built {
            let n = trees.count, tree = Tree(name: 100 + n, thing: IslandThing(kind: .tall, x: 4 + 3 * Double(n), z: 4, turn: 1 + Double(n), scale: sizes[n % sizes.count], variant: 0)), mark = SIMD2(tree.thing.x + 0.05, tree.thing.z - 0.9)
            let count = timber.fell([timber.wood], behind: Felling.notch(at: mark, in: tree.thing, timber), size: Float(tree.thing.scale)).logs.count
            felled.append(FelledTree(tree: tree.name, mark: mark, way: 0, logs: (0..<count).map { i in
                guard names.count + i >= built else { return nil }
                return names.count + i == built ? FelledTree.Log(x: lies.x, z: lies.y, yaw: yaw + .pi / 2) : FelledTree.Log(x: tree.thing.x, z: 7 + 3 * Double(i), yaw: 0)
            }))
            names += (0..<count).map { LogName(tree: tree.name, n: $0) }
            trees.append(tree)
        }
        self.names = names
        let greenery = Greenery(things: trees.map(\.thing), terrain: terrain, props: props, in: .module)
        woodcutting = try #require(Woodcutting(trees, props, among: greenery, on: terrain))
        obstacles = Obstacles(trees.map(\.thing.obstacle) + more)
        if let who {
            let person = try #require(Person(who, in: .module)), harness = try #require(Harness(props, on: person, in: .module))
            harness.show(Stock(wood: 3, stone: 2), tools: [.axe])
            person.harness = harness
            player.wear(person)
        }
        let shelter = BuiltShelter(id: id, place: place, logs: names.prefix(built).enumerated().map { BuiltShelter.Log(name: $1, isThinUp: thin($0)) })
        woodcutting.lay(felled, built > 0 ? [shelter] : [], near: SIMD2(32, 32), among: &obstacles)
        try stand(at: from)
        (time, events) = (0, [])
    }

    /// Somewhere in its own space, looking at the middle of it or that way.
    func stand(at spot: SIMD2<Double>, facing: SIMD2<Double>? = nil) throws {
        let at = bare.spot(spot.x, spot.y), way = bare.spot(facing?.x ?? 0, facing?.y ?? 0) - at
        player.place(x: at.x, z: at.y, facing: atan2(way.x, way.y), on: terrain)
        go(0.3)
    }

    func go(_ seconds: Double, input: SIMD2<Double> = .zero, heading: Double? = nil, until isSo: () -> Bool = { false }) {
        for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
            player.step(input: input, heading: heading ?? player.facing, dt: Self.frame, terrain: terrain, obstacles: obstacles)
            time += Self.frame
            let eye = SIMD3(Float(player.worldX), Float(player.position.y) + 1.7, Float(player.worldZ) - 4)
            events += woodcutting.step(player, looking: 0, dt: Self.frame, eye: eye, sky: SkyState(timeOfDay: 0.3), among: &obstacles) { _ in true }.map { ($0, time) }
            if isSo() { return }
        }
    }

    /// The next log is on their shoulder when this is over, and they are where they were, or there.
    func lift(from spot: SIMD2<Double>? = nil) throws {
        // All others lie at the edge of the meadow.
        let next = try #require(logs.lying.min { simd_distance($0.middle, bare.spot(0, 0)) < simd_distance($1.middle, bare.spot(0, 0)) })
        woodcutting.lift(next.name, by: player, among: obstacles)
        go(8) { player.shouldered != nil }
        try #require(player.shouldered != nil, "they have not got it after 8 s")
        go(0.5)
        if let spot { try carry(to: spot) }
    }

    /// They walk there with it, and look at the middle of it.
    func carry(to spot: SIMD2<Double>) throws {
        let goal = bare.spot(spot.x, spot.y)
        func way(_ to: SIMD2<Double>) -> SIMD2<Double> { to - SIMD2(player.worldX, player.worldZ) }
        for _ in 0..<900 where simd_length(way(goal)) > 0.1 { go(Self.frame, input: SIMD2(0, 1), heading: atan2(way(goal).x, way(goal).y)) }
        try #require(simd_length(way(goal)) <= 0.1, "they do not get there")
        go(1)
    }

    /// They are asked to put the one on their shoulder into it.
    func build() { woodcutting.build(in: shelters.all.first?.id, at: place, by: player, among: obstacles) }
    /// And this is over when their hands begin with that.
    func begin(seconds: Double = 12) throws {
        build()
        go(seconds) { player.getsRid != nil }
        guard case .builds(let site)? = player.getsRid else { throw Missing() }
        let joint = try #require(woodcutting.joint(for: player, in: site.shelter, at: site.place))
        woodcutting.put(joint, into: Logs.Built(shelter: id, place: site.place, isThinUp: joint.isThinUp), by: player)
        self.joint = joint
    }
    /// How the last one goes into it that they were asked to put there, or was in it that they were asked to take out.
    private(set) var joint: Shelters.Joint?
    struct Missing: Error {}

    /// They are asked to take the last one out of it, and this is over when their hands begin with that.
    func take(seconds: Double = 12) throws {
        joint = shelters.last(of: id)?.joint
        woodcutting.take(from: id, by: player, among: obstacles)
        go(seconds) { player.carried != nil }
        try #require(player.carried != nil, "they have not begun after \(seconds) s")
    }

    // MARK: - What there is to see

    var look: Yard.Look? { Yard.look(at: player, among: logs) }
    /// What shows the one that they have.
    var node: SCNNode? {
        guard let shape = player.carried.flatMap({ logs[$0]?.shape }) else { return nil }
        return logs.childNodes.first { $0.geometry === shape }
    }

    /// How far that is off the bark of the nearest log in it: less than nothing is in there. In their own space, like everything in `look`.
    func off(_ spot: SIMD3<Float>) -> Float {
        let at = simd_make_float3((player.person?.node.simdWorldTransform ?? player.simdWorldTransform) * SIMD4(spot, 1))
        return shelters.logs.map { log in
            let own = simd_make_float3(log.lie.inverse * SIMD4(at, 1)) * log.size
            guard abs(own.x) < log.load.half else { return .infinity }
            let middle = log.load.at(own.x).at * log.size, side = SIMD2(own.y - middle.y, own.z - middle.z)
            return simd_length(side) - log.load.bark(own.x, toward: side)
        }.min() ?? .infinity
    }
}
