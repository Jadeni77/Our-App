import Foundation
import SceneKit
import simd

/// The shelters that stand, each of them out of the logs that somebody carried there.
///
/// Which part of it a log becomes is in `Shelter`, and how it lies on the others in `Carpentry`. How it gets there
/// is in `Raising`, and until somebody has let go of it, it is one of `Logs`.
final class Shelters: SCNNode, Grounded {
    /// One of them.
    private struct Standing {
        let id: UUID
        var carpentry: Carpentry
        /// As the rules know it.
        var shelter: Shelter
        var logs: [(log: Logs.Log, node: SCNNode, part: Shelter.Part, isThinUp: Bool)] = []

        /// The beam of it, once there is one: the roof lies on that.
        var beam: (load: Carrying.Load, lie: simd_float4x4)? { logs.count > 2 ? (logs[2].log.load, logs[2].log.lie) : nil }

        /// How much of the roof the ground under it knows of, in metres along the beam, and how far behind that its logs are on the ground.
        var known = 0.0, deep = 0.0
        var isRoofed: Double { shelter.roofed.map { $0.upperBound - $0.lowerBound } ?? 0 }
        var floor: Floor? {
            guard known > 0.01, let start = shelter.roofed?.upperBound else { return nil }
            func at(_ x: Double, _ z: Double) -> SIMD2<Float> { let spot = shelter.spot(x, z); return SIMD2(Float(spot.x), Float(spot.y)) }
            let far = deep + 0.05, front = 0.10, middle = at(start - known / 2, (front - far) / 2)
            return Floor(middle: middle, side: at(start, (front - far) / 2) - middle, deep: Float(far + front) / 2)
        }
    }

    /// How a log goes into one of them as the next one.
    struct Joint {
        let part: Shelter.Part
        /// Which way round it is: see `BuiltShelter.Log`.
        let isThinUp: Bool
        /// From its own space into the world, and what it is put on: see `Raising`.
        let lie: simd_float4x4, on: SIMD3<Float>
        var seat: PlayerNode.Seat { PlayerNode.Seat(kind: Self.kind(of: part), lie: lie, on: on) }

        private static func kind(of part: Shelter.Part) -> Raising.Kind {
            switch part {
            case .post: return .post
            case .beam: return .beam
            case .roof: return .roof
            }
        }
    }

    private var standing: [Standing] = []
    /// One that there is not yet, as far as it has been worked out, and how the next log goes into each of the others.
    private var plan: Plan?, nexts: [UUID: (log: LogName, isThinRight: Bool, count: Int, joint: Joint)] = [:]
    /// What is in the way as soon as nobody stands in the middle of it any more.
    private var coming: [(of: UUID, piece: Obstacle)] = []
    var terrain: Terrain {
        didSet {
            for i in standing.indices { standing[i].carpentry = Carpentry(standing[i].shelter.place, on: terrain) }
            // Both were worked out for the ground as it was.
            (plan, nexts) = (nil, [:])
        }
    }

    init(on terrain: Terrain) {
        self.terrain = terrain
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// All of them, oldest first.
    var all: [Shelter] { standing.map(\.shelter) }
    /// What they are made of, each of them where it is.
    var logs: [Logs.Log] { standing.flatMap { $0.logs.map(\.log) } }
    /// The ground under their roofs.
    var floors: [Floor] { standing.compactMap(\.floor) }
    /// How fast it changes, in metres of a roof a second. Nobody sees a whole patch of grass be gone from one picture to the next.
    private static let rate = 0.5

    // MARK: - What was built before, or by somebody else

    /// Every one of those stands there, out of its logs in that order. Of one that stands already only what is missing is put there.
    /// - Parameter log: hands that one out. If there is no such log the rest of the shelter is not there either: what a log is in it is up to those that came before.
    func raise(_ built: [BuiltShelter], of log: (LogName) -> (log: Logs.Log, node: SCNNode)?) {
        for it in built {
            for part in it.logs.dropFirst(standing.first { $0.id == it.id }?.logs.count ?? 0) {
                guard let one = log(part.name) else { break }
                add(one.log, one.node, Logs.Built(shelter: it.id, place: it.place, isThinUp: part.isThinUp))
            }
        }
        let order = built.map(\.id)
        standing.sort { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
    }

    /// Takes them apart, from the last log on, until none of them has anything in it that it has not got there.
    /// - Parameter isOther: whether that log of it has to be put there once more, whatever it is there.
    /// - Returns: what has come out of them.
    func takeApart(to built: [BuiltShelter], isOther: (Shelter, LogName) -> Bool, among obstacles: inout Obstacles) -> [(log: Logs.Log, node: SCNNode)] {
        // What would come next was worked out for what was there.
        nexts = [:]
        let standing = standing
        return standing.flatMap { it in
            let there = built.first { $0.id == it.id && $0.place == it.shelter.place }?.logs ?? []
            let same = zip(it.logs, there).prefix { $0.log.name == $1.name && $0.isThinUp == $1.isThinUp && !isOther(it.shelter, $1.name) }.count
            return it.logs.dropFirst(same).reversed().compactMap { log in take(log.log.name, among: &obstacles).map { ($0.log, $0.node) } }
        }
    }

    // MARK: - Building one

    /// How that log would go into that one. With nobody to say otherwise, a new one begins there.
    /// - Parameter isThinRight: which end of it is in front of whoever has it on their shoulder: see `Carrying`.
    func joint(for log: Logs.Log, isThinRight: Bool, in shelter: UUID?, at place: Shelter.Place) -> Joint? {
        let it = standing.first { $0.id == shelter } ?? Standing(id: UUID(), carpentry: Carpentry(place, on: terrain), shelter: Shelter(id: UUID(), place: place, logs: []))
        guard shelter == nil || it.id == shelter, !it.shelter.isDone else { return nil }
        // Its front end goes down with a post, and on over the beam with a log of the roof. The beam they take across in front of them.
        let part = it.shelter.part(for: log.length), isThinUp = part == .beam ? isThinRight : !isThinRight
        return Joint(part: part, isThinUp: isThinUp, lie: it.carpentry.lie(part, log.load, isThinUp: isThinUp, on: it.beam), on: it.carpentry.spot(under: part))
    }

    /// The same for one that is not done, over and over: it is worked out once.
    func next(for log: Logs.Log, isThinRight: Bool, in shelter: Shelter) -> Joint? {
        if let known = nexts[shelter.id], known.log == log.name, known.isThinRight == isThinRight, known.count == shelter.logs.count { return known.joint }
        nexts[shelter.id] = joint(for: log, isThinRight: isThinRight, in: shelter.id, at: shelter.place).map { (log.name, isThinRight, shelter.logs.count, $0) }
        return nexts[shelter.id]?.joint
    }

    /// A whole one that begins there, as if all of its logs were like that one. In every picture there is one more of them: each of them takes a moment to work out.
    func plan(at place: Shelter.Place, with log: Logs.Log, isThinRight: Bool) -> [simd_float4x4] {
        if plan?.place != place || plan?.log != log.name { plan = Plan(at: place, with: log, on: terrain) }
        plan!.goOn(with: log, isThinRight: isThinRight)
        return plan!.lies
    }
    private struct Plan {
        let place: Shelter.Place, log: LogName, carpentry: Carpentry
        private(set) var lies: [simd_float4x4] = []
        private var shelter: Shelter

        init(at place: Shelter.Place, with log: Logs.Log, on terrain: Terrain) {
            (self.place, self.log, carpentry, shelter) = (place, log.name, Carpentry(place, on: terrain), Shelter(id: UUID(), place: place, logs: []))
        }

        mutating func goOn(with log: Logs.Log, isThinRight: Bool) {
            guard !shelter.isDone else { return }
            let part = shelter.part(for: log.length), beam = lies.count > 2 ? (load: log.load, lie: lies[2]) : nil
            // They do not all come out of a wood the same way round.
            lies.append(carpentry.lie(part, log.load, isThinUp: (part == .beam ? isThinRight : !isThinRight) == (lies.count % 3 != 1), on: beam))
            shelter.logs.append(log.length)
        }
    }

    /// That log is part of it from now on. If there is no such shelter yet, it begins with it.
    func add(_ log: Logs.Log, _ node: SCNNode, _ built: Logs.Built) {
        let i = standing.firstIndex { $0.id == built.shelter } ?? standing.count
        if i == standing.count { standing.append(Standing(id: built.shelter, carpentry: Carpentry(built.place, on: terrain), shelter: Shelter(id: built.shelter, place: built.place, logs: []))) }
        coming += put(log, node, isThinUp: built.isThinUp, into: &standing[i]).map { (built.shelter, $0) }
    }

    /// As the next one of it.
    private func put(_ log: Logs.Log, _ node: SCNNode, isThinUp: Bool, into it: inout Standing) -> [Obstacle] {
        var log = log
        let part = it.shelter.part(for: log.length)
        log.lie = it.carpentry.lie(part, log.load, isThinUp: isThinUp, on: it.beam)
        node.simdTransform = log.lie
        addChildNode(node)
        it.shelter.logs.append(log.length)
        it.logs.append((log, node, part, isThinUp))
        if case .roof = part {
            let ends = [-log.load.half, log.load.half].map { simd_make_float3(log.lie * SIMD4(log.load.at($0).at, 1)) }, foot = ends[0].y < ends[1].y ? ends[0] : ends[1]
            let many = Double(it.logs.count - 3), far = -it.shelter.own(SIMD2(Double(foot.x), Double(foot.z))).y
            it.deep += (far - it.deep) / many
        }
        return it.carpentry.pieces(of: part, log.load, lying: log.lie)
    }

    // MARK: - Taking one apart

    /// The last one that went into it, and how it is there. None of the others can be had: they hold that one.
    func last(of shelter: UUID) -> (log: Logs.Log, joint: Joint, place: Shelter.Place)? {
        guard let it = standing.first(where: { $0.id == shelter }), let last = it.logs.last else { return nil }
        return (last.log, Joint(part: last.part, isThinUp: last.isThinUp, lie: last.log.lie, on: it.carpentry.spot(under: last.part)), it.shelter.place)
    }

    /// Somebody has that one now, if it is the last one of any of them. A shelter that it was all of is gone.
    func take(_ name: LogName, among obstacles: inout Obstacles) -> (log: Logs.Log, node: SCNNode, built: Logs.Built)? {
        guard let i = standing.firstIndex(where: { $0.logs.last?.log.name == name }) else { return nil }
        let last = standing[i].logs.removeLast(), id = standing[i].id
        standing[i].shelter.logs.removeLast()
        for piece in standing[i].carpentry.pieces(of: last.part, last.log.load, lying: last.log.lie) {
            // It is one or the other.
            if let n = coming.firstIndex(where: { $0.of == id && $0.piece == piece }) { coming.remove(at: n) } else { obstacles.remove(piece) }
        }
        defer { if standing[i].logs.isEmpty { standing.remove(at: i) } }
        return (last.log, last.node, Logs.Built(shelter: id, place: standing[i].shelter.place, isThinUp: last.isThinUp))
    }

    // MARK: - Somebody in it

    /// Where that is of whoever sleeps in that one: their axe leans on the post next to their head, their spear and their rod out in front, and their spade
    /// stands in the ground beside those.
    func place(of tool: Tool, in shelter: UUID) -> simd_float4x4? {
        guard let it = standing.first(where: { $0.id == shelter }), it.logs.count > 1 else { return nil }
        let logs = it.logs.map { (load: $0.log.load, lie: $0.log.lie) }
        switch tool {
        case .axe: return it.carpentry.axe(on: it.logs[1].log.load, lying: it.logs[1].log.lie)
        case .spear: return it.carpentry.spear(on: logs)
        case .spade: return it.carpentry.spade()
        case .rod: return it.carpentry.rod(on: logs)
        }
    }

    // MARK: - One picture

    func step(_ player: PlayerNode, _ dt: Double, eye: SIMD3<Float>, among obstacles: inout Obstacles) {
        for i in standing.indices { standing[i].known += min(max(standing[i].isRoofed - standing[i].known, -Self.rate * dt), Self.rate * dt) }
        coming.removeAll { _, piece in
            guard hypot(player.worldX - piece.x, player.worldZ - piece.z) > piece.radius + Obstacles.body else { return false }
            obstacles.add(piece)
            return true
        }
        for each in standing { for log in each.logs { TimberNodes.show(log.node, from: eye) } }
    }

    /// Another day. Whoever was there is about to be somewhere else, and nothing grows under a roof any more.
    func settle(among obstacles: inout Obstacles) {
        for (_, piece) in coming { obstacles.add(piece) }
        coming = []
        for i in standing.indices { standing[i].known = standing[i].isRoofed }
    }
}

extension Logs.Log {
    /// How big it is, as the rules want to know it.
    var length: LogSize { LogSize(long: Double(wood.long * size), thick: Double(wood.thick * size)) }
}
