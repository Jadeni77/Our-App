import SceneKit
import simd

/// The logs of the trees that were cut down: where each of them lies, the one that somebody has on their
/// shoulder, and the one on its way from there to the ground, onto a fire or into a shelter.
///
/// How a tree comes to pieces is in `Fall`, and `TimberNodes` shows that. From when they lie there they are here.
final class Logs: SCNNode, Grounded {
    /// One of them.
    struct Log: Equatable {
        static func == (a: Log, b: Log) -> Bool { a.name == b.name && a.place == b.place }

        let name: LogName
        /// It, as it was cut out of its tree, and how many times as big as that.
        let wood: Timber.Log, size: Float
        /// Down the middle of it: whoever takes hold of it has to know, and whatever it lies on.
        let load: Carrying.Load
        /// The shade of its tree.
        let tint: Float
        let shape: SCNGeometry
        /// What there is of it once it is on a fire.
        let halves: Halves
        /// Where it lies, and how: from its own space into the world.
        var place: FelledTree.Log, lie: simd_float4x4

        init(name: LogName, wood: Timber.Log, size: Float, tint: Float, shape: SCNGeometry, place: FelledTree.Log, lie: simd_float4x4) {
            (self.name, self.wood, self.size, self.tint, self.shape, self.place, self.lie) = (name, wood, size, tint, shape, place, lie)
            load = wood.load(size)
            halves = Halves { wood.halves(size: size, tint: tint) }
        }

        /// The same as the rules know it.
        var lying: LyingLog { LyingLog(name: name, place: place, long: Double(wood.long * size), thick: Double(wood.thick * size)) }

        /// What there is of it to walk into, in round pieces: whatever is in the way is round.
        var pieces: [Obstacle] {
            let thick = Double(wood.thick * size), long = Double(wood.long * size) - 2 * thick, count = max(Int((long / 0.45).rounded(.up)), 1)
            return (0...count).map { n in
                let at = lie * SIMD4(Float((Double(n) / Double(count) - 0.5) * long) / size, 0, 0, 1)
                return Obstacle(x: Double(at.x), z: Double(at.z), radius: thick, top: 2 * thick)
            }
        }

        /// The same one, lying somewhere else, with the side of it up that is up now.
        func moved(to place: FelledTree.Log, on terrain: Terrain) -> Log {
            var log = self
            log.place = place
            log.lie = wood.rest(Fall.Place(x: place.x, z: place.z, yaw: place.yaw, roll: Fall.place(of: lie).roll), size: size, on: terrain)
            return log
        }
    }

    /// Which shelter it is part of, where that is, and which way round it is in there: see `BuiltShelter.Log`.
    struct Built: Equatable { let shelter: UUID, place: Shelter.Place, isThinUp: Bool }

    /// Where the one that they have goes when they let go of it.
    enum Goal { case ground(FelledTree.Log), fire(UUID, simd_float4x4), shelter(Built) }

    /// It is on the ground, or on that fire, or part of a shelter.
    enum Event: Equatable { case lands(Log), burns(UUID, Log), stands(Log, SCNNode, Built) }

    private typealias Shown = (log: Log, node: SCNNode)
    private var there: [Shown] = []
    /// The one that somebody has, which shelter they have it from, where it is to go, and how fast it is.
    private var theirs: Shown?, source: Built?, goal: Goal?, speed = SIMD3<Float>.zero
    /// The one that they have let go of.
    private var falling: (it: Shown, drop: Drop, since: Double, fire: UUID?)?
    /// What is in the way as soon as nobody stands in the middle of it any more.
    private(set) var coming: [(of: LogName, piece: Obstacle)] = []
    var terrain: Terrain

    init(on terrain: Terrain) {
        self.terrain = terrain
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Where they are

    /// All that lie there, for somebody to pick up.
    private(set) var lying: [LyingLog] = []

    /// It lies there now.
    /// - Parameter node: what shows it, if there is something already.
    func lay(_ log: Log, _ node: SCNNode? = nil) {
        let node = node ?? SCNNode(geometry: log.shape)
        node.simdTransform = log.lie
        node.isHidden = false
        addChildNode(node)
        there.append((log, node))
        lying.append(log.lying)
    }

    /// That one is in the way from now on, or as soon as nobody is where it is.
    func block(_ log: Log) { coming += log.pieces.map { (log.name, $0) } }
    /// All of them are, now: whoever was there is about to be somewhere else.
    func block(_ obstacles: inout Obstacles) {
        for (_, piece) in coming { obstacles.add(piece) }
        coming = []
    }

    /// Whether one of them is about to lie there. What is there already is one of the obstacles.
    func comes(onX x: Double, z: Double) -> Bool { coming.contains { hypot($0.piece.x - x, $0.piece.z - z) < $0.piece.radius } }

    subscript(_ name: LogName) -> Log? { there.first { $0.log.name == name }?.log ?? theirs.flatMap { $0.log.name == name ? $0.log : nil } }

    // MARK: - From one place to another

    /// The one that somebody has.
    var carried: Log? { theirs?.log }
    /// Whether it is said already where that one goes, and which fire one is on its way to.
    var isSent: Bool { goal != nil }
    var bound: UUID? { if case .fire(let fire, _)? = goal { fire } else { falling?.fire } }

    /// Somebody has it now.
    private func take(_ name: LogName, _ obstacles: inout Obstacles) {
        guard let it = clear(name, among: &obstacles) else { return }
        (theirs, source, goal, speed) = (it, nil, nil, .zero)
    }

    /// That one does not lie there any more.
    func clear(_ name: LogName, among obstacles: inout Obstacles) -> (log: Log, node: SCNNode)? {
        guard let i = there.firstIndex(where: { $0.log.name == name }) else { return nil }
        let it = there.remove(at: i)
        lying.removeAll { $0.name == name }
        for piece in it.log.pieces {
            // It is one or the other.
            if let i = coming.firstIndex(where: { $0.of == name && $0.piece == piece }) { coming.remove(at: i) } else { obstacles.remove(piece) }
        }
        return it
    }

    /// And that one out of a shelter.
    func take(_ log: Log, _ node: SCNNode, from built: Built) {
        addChildNode(node)
        (theirs, source, goal, speed) = ((log, node), built, nil, .zero)
    }

    /// None is in the air. As long as somebody is still putting one somewhere they have something to do.
    var isAtRest: Bool { falling == nil }

    /// Somebody else has put the one that they have there, or into that shelter: that is where it is if they do not get anywhere with it.
    func belongs(at place: FelledTree.Log) {
        guard let log = theirs?.log else { return }
        theirs!.log = log.moved(to: place, on: terrain)
        source = nil
    }
    func belongs(in shelter: Built) { source = shelter }
    /// Or it is not to be had any more.
    func lose() -> (log: Log, node: SCNNode)? {
        defer { (theirs, source) = (nil, nil) }
        return theirs
    }

    /// That is where it goes. On the ground it is as good as there: whatever happens now, it lies there in the end.
    func send(to goal: Goal) {
        self.goal = goal
        guard let log = theirs?.log else { return }
        switch goal {
        case .ground(let place): theirs!.log = log.moved(to: place, on: terrain)
        case .fire(_, let lie): theirs!.log.lie = lie
        case .shelter: break
        }
    }

    /// They have let go of it. If nobody has said where it goes, it is where they took it from. In a shelter it is there already.
    private func drop(_ it: Shown) -> Event? {
        defer { (theirs, source, goal) = (nil, nil, nil) }
        switch goal ?? source.map({ .shelter($0) }) {
        case .ground?: falling = (it, Drop(from: it.node.simdTransform, to: it.log.lie, at: speed), 0, nil)
        case .fire(let fire, let lie)?: falling = (it, Drop(from: it.node.simdTransform, to: lie, at: speed), 0, fire)
        case .shelter(let built)?: return .stands(it.log, it.node, built)
        case nil: put(it)
        }
        return nil
    }

    private func put(_ it: Shown) {
        lay(it.log, it.node)
        block(it.log)
    }

    /// One picture. Whoever has one has moved for it already.
    func step(_ player: PlayerNode, _ dt: Double, eye: SIMD3<Float>, among obstacles: inout Obstacles) -> [Event] {
        var events: [Event] = []
        if theirs == nil, let name = player.carried { take(name, &obstacles) }
        if let it = theirs {
            if player.carried == nil { if let event = drop(it) { events.append(event) } } else if let lie = player.logLie {
                if dt > 0 { speed = simd_make_float3(lie.columns.3 - it.node.simdTransform.columns.3) / Float(dt) }
                it.node.simdTransform = lie
            }
        }
        if var now = falling {
            let was = now.since
            now.since += dt
            now.it.node.simdTransform = now.drop.at(now.since)
            falling = now
            if was < now.drop.long, now.since >= now.drop.long {
                if let fire = now.fire { events.append(.burns(fire, now.it.log)) } else { events.append(.lands(now.it.log)) }
            }
            if now.since >= now.drop.over || now.fire != nil && now.since >= now.drop.long { land() }
        }
        // Whoever is where one of them comes to lie gets out of it first.
        coming.removeAll { _, piece in
            guard hypot(player.worldX - piece.x, player.worldZ - piece.z) > piece.radius + Obstacles.body else { return false }
            obstacles.add(piece)
            return true
        }
        for each in there { TimberNodes.show(each.node, from: eye) }
        return events
    }

    /// What they have let go of is there. On a fire it is no longer one of these.
    private func land() {
        guard let now = falling else { return }
        falling = nil
        if now.fire == nil { put(now.it) } else { now.it.node.removeFromParentNode() }
    }

    /// Another day. What was in the air is there, and what somebody had on their shoulder is where it was, or where
    /// they were just putting it.
    /// - Returns: that one, if it is part of a shelter now.
    func settle() -> Event? {
        land()
        defer { (theirs, source, goal) = (nil, nil, nil) }
        guard let it = theirs else { return nil }
        switch goal ?? source.map({ .shelter($0) }) {
        case .fire?: it.node.removeFromParentNode()
        case .shelter?: return drop(it)
        case .ground?, nil: put(it)
        }
        return nil
    }
}
