import Foundation
import os
import SceneKit
import simd

/// Cutting down trees, from when somebody is asked to until the logs lie there.
///
/// What their hands do for it is in `PlayerNode`, what a stroke does to a tree in `Felling`, how it falls
/// in `Fall`, and what there is to see of all that in `TimberNodes`. Here it comes together.
final class Woodcutting {
    /// What there is to hear of it, and to feel.
    enum Event: Equatable { case strikes, falls(Fall.Event) }

    /// The ones that still stand.
    private(set) var trees: [Tree]
    /// Everything there is to see of the others.
    let nodes: TimberNodes
    private let timber: Timber, terrain: Terrain
    /// What they have put an axe to since they came here, and are not through with.
    private var fellings: [Int: Felling] = [:]
    /// The one on its way down, and what is in the way of what lies there as soon as nobody stands in the middle
    /// of it any more.
    private var down: TimberNodes.Fallen?, coming: [Obstacle] = []

    init?(_ trees: [Tree], _ props: Props, among greenery: Greenery, on terrain: Terrain) {
        guard let timber = Timber(props.pack) else { return nil }
        (self.trees, self.timber, self.terrain) = (trees, timber, terrain)
        nodes = TimberNodes(timber, props, among: greenery, on: terrain)
    }

    /// What was cut down on another day. As much of it as can be seen from their camp is there at once, and
    /// the rest as soon as it has been worked out.
    func lay(_ felled: [FelledTree], near camp: SIMD2<Double>, among obstacles: inout Obstacles) {
        let known = Dictionary(uniqueKeysWithValues: trees.map { ($0.name, $0) })
        let all = felled.compactMap { felled in known[felled.tree].map { (tree: $0, felled: felled) } }, gone = Set(all.map { $0.tree.name })
        trees.removeAll { gone.contains($0.name) }
        nodes.clear(all.map { $0.tree })
        func isSeen(_ tree: Tree) -> Bool { hypot(tree.thing.x - camp.x, tree.thing.z - camp.y) < Self.near }
        let near = all.filter { isSeen($0.tree) }, far = all.filter { !isSeen($0.tree) }
        var ready = [TimberNodes.Remains?](repeating: nil, count: near.count)
        ready.withUnsafeMutableBufferPointer { ready in
            nonisolated(unsafe) let ready = ready
            let nodes = nodes
            DispatchQueue.concurrentPerform(iterations: near.count) { i in ready[i] = SCNTransaction.workedOff { nodes.remains(of: near[i].tree, near[i].felled) } }
        }
        for remains in ready.compactMap({ $0 }) {
            lay(remains, &obstacles)
            remains.logsInTheWay.forEach { obstacles.add($0) }
        }
        guard !far.isEmpty else { return }
        yard.async { [self] in
            for each in far {
                let remains = SCNTransaction.workedOff { nodes.remains(of: each.tree, each.felled) }
                found.withLockUnchecked { $0.append(remains) }
            }
        }
    }
    /// Metres. From farther off there is nothing to be seen of a stump, and the camera is not far from them.
    private static let near = Double(Greenery.far) + 12
    let yard = DispatchQueue(label: "farshore.yard", qos: .utility)
    private let found = OSAllocatedUnfairLock<[TimberNodes.Remains]>(uncheckedState: [])

    private func lay(_ remains: TimberNodes.Remains, _ obstacles: inout Obstacles) {
        nodes.lay(remains)
        obstacles.remove(remains.tree.thing.obstacle)
        obstacles.add(remains.stumpInTheWay)
    }

    /// They are to cut that one down, or to go on with it.
    func begin(_ name: Int, by player: PlayerNode) {
        guard let tree = trees.first(where: { $0.name == name }) else { return }
        let felling = fellings[name] ?? Felling(tree, timber, on: terrain)
        fellings[name] = felling
        begun += 1
        player.see(to: .felling(name, at: felling.spot, thick: felling.thick))
    }

    /// Another day. What was on its way down lies there.
    func settle() {
        nodes.settle()
        comesApart()
    }

    private func comesApart() {
        coming += down?.remains.logsInTheWay ?? []
        down = nil
    }

    /// Whether something is about to come down there. What lies there already is one of the obstacles.
    func comesDown(onX x: Double, z: Double) -> Bool {
        down.map { FellingRules.comesDown($0.tree.thing, toward: $0.way, on: SIMD2(x, z)) } ?? false
    }

    // MARK: - One picture

    /// What has come of it since the last picture. They have moved for this one already.
    ///
    /// - Parameters:
    ///   - heading: where they look. It falls that way, if there is room.
    ///   - spared: what it does not come down on, and `food` what it rather does not.
    ///   - keep: writes it down, and says whether that is safe. Until it is, the tree stands.
    func step(_ player: PlayerNode, looking heading: Double, dt: Double, eye: SIMD3<Float>, sky: SkyState, sparing spared: [SIMD2<Double>] = [], rather food: [SIMD2<Double>] = [],
              among obstacles: inout Obstacles, keep: (FelledTree) -> Bool) -> [Event] {
        var events: [Event] = []
        player.edge = nil
        if let name = player.errands.first?.tree?.name, var felling = fellings[name] {
            let place = SIMD2(player.worldX, player.worldZ), way = player.facing + Chopping.strike, height = terrain.height(atX: place.x, z: place.y)
            func fall() -> Double { FellingRules.way(of: felling.tree.thing, from: place, looking: heading, on: terrain, among: obstacles, sparing: spared, rather: food) }
            if player.heard.hasStruck {
                events.append(.strikes)
                var next = felling
                next.strike(from: way, standing: height)
                let end = next.isThrough ? end(of: next, toward: fall) : nil
                let isKept = end.map { end in
                    keep(FelledTree(tree: name, mark: next.mark ?? place, way: end.way, logs: end.fall.places.map { FelledTree.Log(x: $0.x, z: $0.z, yaw: $0.yaw) }))
                } ?? true
                if isKept { felling = next }
                nodes.strike(felling, from: way, standing: height)
                fellings[name] = felling
                if isKept, let end { goesDown(end, player, &obstacles) }
            }
            if !felling.isThrough {
                player.edge = felling.edge(from: way, standing: height)
                if felling.strokes == felling.many - 1, player.errands.first?.isBegun == true { prepare(felling, from: way, standing: height, toward: fall) }
            }
        }
        for event in nodes.step(dt, eye: eye, sky: sky) {
            events.append(.falls(event))
            if event == .breaks { comesApart() }
        }
        // One of those from another day. For more there may not be time in one picture.
        if let remains = found.withLockUnchecked({ $0.popLast() }) {
            lay(remains, &obstacles)
            coming += remains.logsInTheWay
        }
        // Whoever is where one of them comes to lie gets out of it first.
        coming.removeAll { log in
            guard hypot(player.worldX - log.x, player.worldZ - log.z) > log.radius + Obstacles.body else { return false }
            obstacles.add(log)
            return true
        }
        return events
    }

    private func goesDown(_ end: TimberNodes.Fallen, _ player: PlayerNode, _ obstacles: inout Obstacles) {
        nodes.fell(end)
        trees.removeAll { $0.name == end.tree.name }
        fellings[end.tree.name] = nil
        // One that was still on its way lies there now.
        comesApart()
        down = end
        obstacles.remove(end.tree.thing.obstacle)
        obstacles.add(end.remains.stumpInTheWay)
        player.watch(end.tree.name)
    }

    // MARK: - What becomes of it

    /// To work that out takes longer than there is for a picture. So it is done while they lift the axe for the
    /// last stroke.
    let workshop = DispatchQueue(label: "farshore.timber", qos: .userInitiated)
    private struct Next: Equatable { let name: Int, mark: SIMD2<Double>?, begun: Int }
    /// How often they have begun, or gone on. There may be something else now where it was to come down.
    private var begun = 0
    /// Which it would have been in the last picture, and which has been worked out.
    private var expected: Next?, asked: Next?
    private let ready = OSAllocatedUnfairLock<(next: Next, end: TimberNodes.Fallen)?>(uncheckedState: nil)

    private func prepare(_ felling: Felling, from way: Double, standing height: Double, toward fall: () -> Double) {
        let next = Next(name: felling.tree.name, mark: felling.mark(from: way, standing: height), begun: begun)
        defer { expected = next }
        // Whoever has come round to another side of it is still turning to it.
        guard asked != next, expected == next else { return }
        asked = next
        ready.withLockUnchecked { $0 = nil }
        var through = felling
        through.strike(from: way, standing: height)
        let heading = fall()
        workshop.async { [self, through] in
            let end = SCNTransaction.workedOff { nodes.cut(through, toward: heading) }
            ready.withLockUnchecked { $0 = end.map { (next, $0) } }
        }
    }

    private func end(of felling: Felling, toward fall: () -> Double) -> TimberNodes.Fallen? {
        let ready = ready.withLockUnchecked { ready in defer { ready = nil }; return ready }
        if let ready, ready.next == Next(name: felling.tree.name, mark: felling.mark, begun: begun) { return ready.end }
        return nodes.cut(felling, toward: fall())
    }
}
