import Foundation
import os
import SceneKit
import simd

/// Cutting down trees, from when somebody is asked to until the logs lie there.
///
/// What their hands do for it is in `PlayerNode`, what a stroke does to a tree in `Felling`, how it falls
/// in `Fall`, and what there is to see of all that in `TimberNodes`. Here it comes together.
final class Woodcutting {
    /// What there is to hear of it, and to feel. And one of its logs is on the ground again, or on that fire.
    enum Event: Equatable { case strikes, falls(Fall.Event), lands, burns(UUID, Logs.Log) }

    /// The ones that still stand.
    private(set) var trees: [Tree]
    /// Everything there is to see of the others.
    let nodes: TimberNodes
    private let timber: Timber, terrain: Terrain
    /// What they have put an axe to since they came here, and are not through with.
    private var fellings: [Int: Felling] = [:]
    /// The one on its way down.
    private var down: TimberNodes.Fallen?
    /// What there is of the others besides their stumps.
    private var logs: Logs { nodes.logs }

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
        func isNear(_ x: Double, _ z: Double) -> Bool { hypot(x - camp.x, z - camp.y) < Self.near }
        // Its stump may be far away, and one of its logs beside their fire: they have carried it there.
        func isSeen(_ one: (tree: Tree, felled: FelledTree)) -> Bool { isNear(one.tree.thing.x, one.tree.thing.z) || one.felled.logs.contains { $0.map { isNear($0.x, $0.z) } == true } }
        let near = all.filter(isSeen), far = all.filter { !isSeen($0) }
        var ready = [TimberNodes.Remains?](repeating: nil, count: near.count)
        ready.withUnsafeMutableBufferPointer { ready in
            nonisolated(unsafe) let ready = ready
            let nodes = nodes
            DispatchQueue.concurrentPerform(iterations: near.count) { i in ready[i] = SCNTransaction.workedOff { nodes.remains(of: near[i].tree, near[i].felled) } }
        }
        for remains in ready.compactMap({ $0 }) {
            lay(remains, &obstacles)
            for piece in remains.logs.flatMap(\.pieces) { obstacles.add(piece) }
        }
        guard !far.isEmpty else { return }
        yard.async { [self] in
            for each in far {
                let remains = SCNTransaction.workedOff { nodes.remains(of: each.tree, each.felled) }
                found.withLockUnchecked { $0.append(remains) }
            }
        }
    }
    /// Metres. From farther off there is nothing to be seen of a stump or a log, and the camera is not far from them.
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

    /// Another day. What was on its way down lies there, and is in the way.
    func settle(among obstacles: inout Obstacles) {
        nodes.settle()
        comesApart()
        logs.block(&obstacles)
    }

    private func comesApart() {
        for log in down?.remains.logs ?? [] { logs.block(log) }
        down = nil
    }

    /// Whether something is about to come down there. What lies there already is one of the obstacles.
    func comesDown(onX x: Double, z: Double) -> Bool {
        down.map { FellingRules.comesDown($0.tree.thing, toward: $0.way, on: SIMD2(x, z)) } ?? false || logs.comes(onX: x, z: z)
    }

    // MARK: - Its logs

    /// The one that somebody is at who could stand beside it.
    func log(at player: PlayerNode, among obstacles: Obstacles) -> LyingLog? {
        LogRules.log(from: SIMD2(player.worldX, player.worldZ), among: logs.lying) { stand(at: $0, player, obstacles) != nil }
    }

    private func stand(at log: LyingLog, _ player: PlayerNode, _ obstacles: Obstacles) -> SIMD2<Double>? {
        LogRules.stand(at: log, from: SIMD2(player.worldX, player.worldZ), reaching: player.kneeling, on: terrain, among: obstacles)
    }

    /// They are to take that one on their shoulder.
    func lift(_ name: LogName, by player: PlayerNode, among obstacles: Obstacles) {
        guard let log = logs[name], let spot = stand(at: log.lying, player, obstacles) else { return }
        player.see(to: .lifting(log, from: spot))
        // It may be for a fire, and it takes them longer to get there than this does.
        workshop.async { SCNTransaction.workedOff { _ = log.halves.shapes } }
    }

    /// Where they would put the one down that they have on their shoulder. `nil` if there is no room for it anywhere
    /// round them.
    /// - Parameter turned: which way they would do that, from the way they face.
    func room(for player: PlayerNode, turned: Double = 0, among obstacles: Obstacles, clearOf food: [ForagePoint]) -> FelledTree.Log? {
        guard let log = logs.carried?.lying, let isThinRight = player.isThinRight else { return nil }
        return LogRules.place(long: log.long, thick: log.thick, isThinRight: isThinRight, from: player.halt, reaching: player.kneeling, facing: player.facing + turned, on: terrain, among: obstacles, clearOf: food) { [self] at in
            !comesDown(onX: at.x, z: at.y)
        }
    }

    /// That is where it goes, once they let go of it.
    func send(_ goal: Logs.Goal) { logs.send(to: goal) }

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
            for log in remains.logs { logs.block(log) }
        }
        for event in logs.step(player, dt, eye: eye, among: &obstacles) {
            switch event {
            case .lands(let log):
                nodes.thud(under: log)
                events.append(.lands)
            case .burns(let fire, let log): events.append(.burns(fire, log))
            }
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
    /// last stroke. And what a log is on a fire, while they lift the log.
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
