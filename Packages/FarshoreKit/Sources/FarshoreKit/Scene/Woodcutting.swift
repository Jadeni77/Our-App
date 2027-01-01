import Foundation
import os
import SceneKit
import simd

/// Cutting down trees, from when somebody is asked to until the logs lie there.
///
/// What their hands do for it is in `PlayerNode`, what a stroke does to a tree in `Felling`, how it falls
/// in `Fall`, and what there is to see of all that in `TimberNodes`. Here it comes together.
final class Woodcutting: Grounded {
    /// What there is to hear of it, and to feel. And one of its logs is on the ground again, or on that fire, or hits something on its way
    /// into a shelter.
    enum Event: Equatable { case strikes, falls(Fall.Event), lands, burns(UUID, Logs.Log), hits(Raising.Hit) }

    /// The ones that still stand.
    private(set) var trees: [Tree]
    /// All of them, as if nobody had ever cut one down. By their names.
    let grown: [Int: Tree]
    /// How each of the others was cut down, and what there is of its stump to walk into.
    private var stumps: [Int: (cut: TimberNodes.Cut, piece: Obstacle)] = [:]
    /// Everything there is to see of the others.
    let nodes: TimberNodes
    private let timber: Timber
    var terrain: Terrain { didSet { nodes.terrain = terrain } }
    func hasChanged(at cells: Set<CellIndex>) { nodes.hasChanged(at: cells) }
    /// What they have put an axe to since they came here, and are not through with.
    private var fellings: [Int: Felling] = [:]
    /// The one on its way down.
    private var down: TimberNodes.Fallen?
    /// What there is of the others besides their stumps.
    private var logs: Logs { nodes.logs }
    private var shelters: Shelters { nodes.shelters }

    init?(_ trees: [Tree], _ props: Props, among greenery: Greenery, on terrain: Terrain) {
        guard let timber = Timber(props.pack) else { return nil }
        (self.trees, self.timber, self.terrain) = (trees, timber, terrain)
        grown = Dictionary(uniqueKeysWithValues: trees.map { ($0.name, $0) })
        nodes = TimberNodes(timber, props, among: greenery, on: terrain)
    }

    /// What was cut down on another day, and what was built of that. The shelters are there at once, and so is as much of the rest as can be
    /// seen from their home. The others are there as soon as they have been worked out.
    /// - Parameter home: where that is. It can be one of the shelters, and nobody knows whether one is done before it stands there.
    func lay(_ felled: [FelledTree], _ built: [BuiltShelter] = [], near home: ([Shelter]) -> SIMD2<Double>, among obstacles: inout Obstacles) {
        let all = felled.compactMap { felled in grown[felled.tree].map { (tree: $0, felled: felled) } }, gone = Set(all.map { $0.tree.name })
        trees.removeAll { gone.contains($0.name) }
        nodes.clear(all.map { $0.tree })
        let parts = Set(built.flatMap(\.logs).map(\.name)), used = Set(parts.map(\.tree))
        let logs = Dictionary(uniqueKeysWithValues: lay(all.filter { used.contains($0.tree.name) }, besides: parts, &obstacles).map { ($0.name, $0) })
        shelters.raise(built) { logs[$0].map { ($0, SCNNode(geometry: $0.shape)) } }
        shelters.settle(among: &obstacles)
        let camp = home(shelters.all), others = all.filter { !used.contains($0.tree.name) }
        func isNear(_ x: Double, _ z: Double) -> Bool { hypot(x - camp.x, z - camp.y) < Self.near }
        // Its stump may be far away, and one of its logs beside their fire: they have carried it there.
        func isSeen(_ one: (tree: Tree, felled: FelledTree)) -> Bool {
            isNear(one.tree.thing.x, one.tree.thing.z) || one.felled.logs.contains { $0.map { isNear($0.x, $0.z) } == true }
        }
        _ = lay(others.filter(isSeen), besides: parts, &obstacles)
        let far = others.filter { !isSeen($0) }
        guard !far.isEmpty else { return }
        toCome = far.count
        yard.async { [self, terrain] in
            for each in far {
                let remains = SCNTransaction.workedOff { nodes.remains(of: each.tree, each.felled, besides: parts, on: terrain) }
                found.withLockUnchecked { $0.append(remains) }
            }
        }
    }
    /// The same for whoever knows where that is.
    func lay(_ felled: [FelledTree], _ built: [BuiltShelter] = [], near camp: SIMD2<Double>, among obstacles: inout Obstacles) {
        lay(felled, built, near: { _ in camp }, among: &obstacles)
    }

    /// All of those now, worked out side by side.
    /// - Returns: the logs of them that are part of a shelter.
    private func lay(_ felled: [(tree: Tree, felled: FelledTree)], besides parts: Set<LogName>, _ obstacles: inout Obstacles) -> [Logs.Log] {
        var ready = [TimberNodes.Remains?](repeating: nil, count: felled.count)
        ready.withUnsafeMutableBufferPointer { ready in
            nonisolated(unsafe) let ready = ready
            let nodes = nodes, terrain = terrain
            DispatchQueue.concurrentPerform(iterations: felled.count) { i in ready[i] = SCNTransaction.workedOff { nodes.remains(of: felled[i].tree, felled[i].felled, besides: parts, on: terrain) } }
        }
        for remains in ready.compactMap({ $0 }) {
            lay(remains, &obstacles)
            for piece in remains.logs.flatMap(\.pieces) { obstacles.add(piece) }
        }
        return ready.compactMap { $0 }.flatMap(\.built)
    }
    /// Metres. From farther off there is nothing to be seen of a stump or a log, and the camera is not far from them.
    private static let near = Double(Greenery.far) + 12
    let yard = DispatchQueue(label: "farshore.yard", qos: .utility)
    private let found = OSAllocatedUnfairLock<[TimberNodes.Remains]>(uncheckedState: [])
    /// How many of those are not there yet.
    private var toCome = 0

    private func lay(_ remains: TimberNodes.Remains, _ obstacles: inout Obstacles) {
        nodes.lay(remains)
        isDown(remains, &obstacles)
    }

    /// It is a stump from now on. If it was one before, it is this one instead.
    private func isDown(_ remains: TimberNodes.Remains, _ obstacles: inout Obstacles) {
        let name = remains.tree.name
        trees.removeAll { $0.name == name }
        fellings[name] = nil
        obstacles.remove(stumps[name]?.piece ?? remains.tree.thing.obstacle)
        obstacles.add(remains.stumpInTheWay)
        stumps[name] = (remains.cut, remains.stumpInTheWay)
    }

    // MARK: - What somebody else has done

    /// Whether none of it is on its way anywhere.
    var isAtRest: Bool { down == nil && toCome == 0 && logs.isAtRest }

    /// What there is here of the trees that are down.
    struct Known { let cuts: [Int: TimberNodes.Cut], logs: Set<LogName> }
    var known: Known { Known(cuts: stumps.mapValues(\.cut), logs: Set(logs.lying.map(\.name) + shelters.logs.map(\.name) + [logs.carried?.name].compactMap { $0 })) }

    /// What is left of those of them that are not down here yet, or were cut down otherwise. May be asked on any thread: it takes longer than there is for a picture.
    func remains(of felled: [FelledTree], _ built: [BuiltShelter], besides known: Known, on terrain: Terrain) -> [TimberNodes.Remains] {
        let parts = Set(built.flatMap(\.logs).map(\.name))
        return felled.compactMap { one in
            let logs = one.logs.indices.map { LogName(tree: one.tree, n: $0) }.filter { one.logs[$0.n] != nil } + parts.filter { $0.tree == one.tree }
            let isLikeThat = known.cuts[one.tree].map { $0.mark == one.mark && $0.many >= one.logs.count } == true
            guard let tree = grown[one.tree], !isLikeThat || !known.logs.isSuperset(of: logs) else { return nil }
            return SCNTransaction.workedOff { nodes.remains(of: tree, one, besides: parts, on: terrain) }
        }
    }

    /// Everything that there is of trees is like that from now on. Only what is not like that already is touched, and only once it is all at rest.
    ///
    /// **What they have on their shoulder stays theirs as long as somebody could pick it up where it is written down.** Nobody else can know that they have it. They go on with it as if they had taken it
    /// from there. If it has burnt, or others lie on it, it is gone.
    /// - Parameters:
    ///   - fresh: see `remains`.
    ///   - dug: where the ground is another one now. What lies on it is put there once more.
    func catchUp(_ felled: [FelledTree], _ built: [BuiltShelter], with fresh: [TimberNodes.Remains], dug: Set<CellIndex>, for player: PlayerNode, among obstacles: inout Obstacles) {
        let places: [(name: LogName, place: FelledTree.Log)] = felled.flatMap { tree in tree.logs.enumerated().compactMap { n, log in log.map { (LogName(tree: tree.tree, n: n), $0) } } }
        var built = built
        let others = Set(fresh.filter { stumps[$0.tree.name]?.cut != $0.cut }.map(\.tree.name))
        nodes.clear(fresh.map(\.tree))
        for remains in fresh {
            nodes.put(remains)
            isDown(remains, &obstacles)
        }
        // All that is not anywhere yet, or was somewhere else.
        var spare: [LogName: (log: Logs.Log, node: SCNNode)] = [:]
        for log in fresh.flatMap({ $0.logs + $0.built }) { spare[log.name] = (log, SCNNode(geometry: log.shape)) }
        func setAside(_ it: (log: Logs.Log, node: SCNNode)) {
            // Of a tree that was cut down otherwise the logs are not the same, either.
            if spare[it.log.name] == nil { spare[it.log.name] = it } else { it.node.removeFromParentNode() }
        }

        if let name = logs.carried?.name {
            if !others.contains(name.tree), let it = places.first(where: { $0.name == name }) {
                logs.belongs(at: it.place)
            } else if !others.contains(name.tree), let i = built.firstIndex(where: { $0.logs.last?.name == name }) {
                logs.belongs(in: Logs.Built(shelter: built[i].id, place: built[i].place, isThinUp: built[i].logs.removeLast().isThinUp))
            } else {
                logs.lose().map(setAside)
                player.loseLog()
            }
        }
        func isDug(_ far: Double, from spot: (SIMD2<Double>) -> SIMD2<Double>) -> Bool {
            dug.contains { cell in
                let middle = SIMD2(Double(cell.x) + 0.5, Double(cell.z) + 0.5)
                return simd_distance(spot(middle), middle) < far
            }
        }
        shelters.takeApart(to: built, isOther: { shelter, log in others.contains(log.tree) || isDug(1, from: shelter.nearest) }, among: &obstacles).forEach(setAside)
        let there = Dictionary(uniqueKeysWithValues: places.map { ($0.name, $0.place) })
        for log in logs.lying where there[log.name] != log.place || others.contains(log.name.tree) || isDug(log.thick + 1, from: log.nearest) { logs.clear(log.name, among: &obstacles).map(setAside) }

        shelters.raise(built) { spare.removeValue(forKey: $0) }
        for (name, place) in places where logs[name] == nil {
            guard let (log, node) = spare.removeValue(forKey: name) else { continue }
            let it = log.moved(to: place, on: terrain)
            logs.lay(it, node)
            logs.block(it)
        }
        for (_, node) in spare.values { node.removeFromParentNode() }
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
        if case .stands(let log, let node, let built)? = logs.settle() { shelters.add(log, node, built) }
        comesApart()
        logs.block(&obstacles)
        shelters.settle(among: &obstacles)
    }

    private func comesApart() {
        for log in down?.remains.logs ?? [] { logs.block(log) }
        down = nil
    }

    /// Whether something is about to come down there. What lies there already is one of the obstacles.
    func comesDown(onX x: Double, z: Double) -> Bool {
        down.map { FellingRules.comesDown($0.tree.thing, toward: $0.way, on: SIMD2(x, z)) } ?? false || logs.comes(onX: x, z: z)
    }
    /// The logs that are about to lie there, as they will be in the way. How high up is settled long before they are down, so the ground there has to
    /// stay as it is.
    var coming: [Obstacle] { (down?.remains.logs.flatMap(\.pieces) ?? []) + logs.coming.map(\.piece) }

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
        func place(where isOpen: (SIMD2<Double>) -> Bool) -> FelledTree.Log? {
            LogRules.place(long: log.long, thick: log.thick, isThinRight: isThinRight, from: player.halt, reaching: player.kneeling, facing: player.facing + turned, on: terrain, among: obstacles, clearOf: food) {
                !comesDown(onX: $0.x, z: $0.y) && isOpen($0)
            }
        }
        // Not in front of a shelter either, as long as there is room anywhere else: they could not go to bed in it.
        let all = shelters.all, far = log.thick + 0.1
        if let free = place(where: { at in !all.contains { $0.isBlocked(by: at, reaching: far) } }) { return free }
        // But never in one, done or not: with a roof over it nobody would get at it any more.
        return all.isEmpty ? nil : place { at in all.allSatisfy { simd_distance($0.nearest(to: at), at) > far } }
    }

    /// That is where it goes, once they let go of it.
    func send(_ goal: Logs.Goal) { logs.send(to: goal) }

    // MARK: - Shelters

    /// How the log that they have on their shoulder goes into that shelter, or into one that begins with it there.
    func joint(for player: PlayerNode, in shelter: UUID?, at place: Shelter.Place) -> Shelters.Joint? {
        guard let log = logs.carried, let isThinRight = player.isThinRight else { return nil }
        return shelters.joint(for: log, isThinRight: isThinRight, in: shelter, at: place)
    }

    /// They are to put it there.
    func build(in shelter: UUID?, at place: Shelter.Place, by player: PlayerNode, among obstacles: Obstacles) {
        guard let joint = joint(for: player, in: shelter, at: place) else { return }
        player.see(to: .building(site(of: joint, in: shelter, at: place, for: player, obstacles)))
    }

    /// Where logs would go, before they are there: see `Outlines`.
    /// - Parameter site: where a shelter would be, as long as they are about to begin one.
    func outlines(_ offer: Offer, for player: PlayerNode, isHolding: Bool, at site: Shelter.Place?) -> [Outlines.Outline] {
        let asked = player.errands.first?.haul?.site
        guard let log = logs.carried, let isThinRight = player.isThinRight else {
            // Which one they are about to take out, and until they have it.
            var about: UUID?
            if case .takeLog(let id)? = offer.hold, isHolding { about = id }
            guard let id = about ?? asked?.shelter, let last = shelters.last(of: id) else { return [] }
            return [Outlines.Outline(of: .last(id), log: last.log, lie: last.joint.lie, clear: 1)]
        }
        guard player.carried != nil else { return [] }
        if offer.hold == .buildShelter, isHolding, let site {
            return shelters.plan(at: site, with: log, isThinRight: isThinRight).enumerated().map { Outlines.Outline(of: .new($0), log: log, lie: $1, clear: 1) }
        }
        // On the way there with the first one.
        if let asked, asked.shelter == nil, let lie = shelters.plan(at: asked.place, with: log, isThinRight: isThinRight).first { return [Outlines.Outline(of: .new(0), log: log, lie: lie, clear: 1)] }
        return shelters.all.compactMap { shelter in
            guard !shelter.isDone, let joint = shelters.next(for: log, isThinRight: isThinRight, in: shelter) else { return nil }
            let away = simd_distance(shelter.nearest(to: SIMD2(player.worldX, player.worldZ)), SIMD2(player.worldX, player.worldZ)), isMeant = offer.tap == .placeLog(shelter.id) || asked?.shelter == shelter.id
            return Outlines.Outline(of: .next(shelter.id), log: log, lie: joint.lie, clear: isMeant ? 1 : 0.5 * (1 - simd_smoothstep(Self.clear.lowerBound, Self.clear.upperBound, away)))
        }.filter { $0.clear > 0 }
    }
    /// From how far away the place of the next log is as clear as it gets, and from how far off it is not to be seen any more.
    private static let clear: ClosedRange<Double> = 8...26

    /// They stand there with it, and it is written down: it is part of that shelter from here on.
    func put(_ joint: Shelters.Joint, into built: Logs.Built, by player: PlayerNode) {
        logs.send(to: .shelter(built))
        player.build(joint.seat)
    }

    /// They are to take the last one out of that shelter again.
    func take(from shelter: UUID, by player: PlayerNode, among obstacles: Obstacles) {
        guard let (log, joint, place) = shelters.last(of: shelter) else { return }
        player.see(to: .taking(log, joint, at: site(of: joint, in: shelter, at: place, for: player, obstacles)))
        // It may be for a fire: see `lift`.
        workshop.async { SCNTransaction.workedOff { _ = log.halves.shapes } }
    }

    /// They are to go to bed in that one. Somebody who lies down in it does so from the middle of its open side.
    func sleep(in shelter: UUID, by player: PlayerNode, among obstacles: Obstacles) {
        guard let it = shelters.all.first(where: { $0.id == shelter }), it.isDone else { return }
        let way = it.way(from: SIMD2(player.worldX, player.worldZ), to: it.spot(0, Shelter.front)) { ShelterRules.canBe($0, on: terrain, among: obstacles) }
        player.see(to: .sleeping(in: Errand.Site(shelter: shelter, place: it.place, way: way, ahead: it.spot(0, 0))))
    }

    /// Where they stand for that part of it, and how they get there.
    private func site(of joint: Shelters.Joint, in shelter: UUID?, at place: Shelter.Place, for player: PlayerNode, _ obstacles: Obstacles) -> Errand.Site {
        let it = Shelter(id: UUID(), place: place, logs: []), stand = Shelter.stand(for: joint.part), here = SIMD2(player.worldX, player.worldZ), before = it.spot(stand.x, Shelter.before), goal = it.spot(stand.x, stand.y)
        func isFree(_ at: SIMD2<Double>) -> Bool { ShelterRules.canBe(at, on: terrain, among: obstacles) }
        // From a step farther off, if there is room, and then straight up to it: with a log on their shoulder they do not turn round beside what is there already.
        let way = player.shouldered != nil && isFree(before) ? it.way(from: here, to: before, where: isFree) + [goal] : it.way(from: here, to: goal, where: isFree)
        return Errand.Site(shelter: shelter, place: place, way: way, ahead: it.spot(stand.x, 0))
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
            toCome -= 1
            lay(remains, &obstacles)
            for log in remains.logs { logs.block(log) }
        }
        for hit in player.hits {
            if hit == .ground, let lie = player.logLie, let load = logs.carried?.load { nodes.knock(at: lie, load) }
            events.append(.hits(hit))
        }
        if logs.carried == nil, let name = player.carried, let it = shelters.take(name, among: &obstacles) { logs.take(it.log, it.node, from: it.built) }
        for event in logs.step(player, dt, eye: eye, among: &obstacles) {
            switch event {
            case .lands(let log):
                nodes.thud(under: log)
                events.append(.lands)
            case .burns(let fire, let log): events.append(.burns(fire, log))
            case .stands(let log, let node, let built): shelters.add(log, node, built)
            }
        }
        shelters.step(player, dt, eye: eye, among: &obstacles)
        return events
    }

    private func goesDown(_ end: TimberNodes.Fallen, _ player: PlayerNode, _ obstacles: inout Obstacles) {
        nodes.fell(end)
        isDown(end.remains, &obstacles)
        // One that was still on its way lies there now.
        comesApart()
        down = end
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
        workshop.async { [self, through, terrain] in
            let end = SCNTransaction.workedOff { nodes.cut(through, toward: heading, on: terrain) }
            ready.withLockUnchecked { $0 = end.map { (next, $0) } }
        }
    }

    private func end(of felling: Felling, toward fall: () -> Double) -> TimberNodes.Fallen? {
        let ready = ready.withLockUnchecked { ready in defer { ready = nil }; return ready }
        if let ready, ready.next == Next(name: felling.tree.name, mark: felling.mark, begun: begun) { return ready.end }
        return nodes.cut(felling, toward: fall(), on: terrain)
    }
}
