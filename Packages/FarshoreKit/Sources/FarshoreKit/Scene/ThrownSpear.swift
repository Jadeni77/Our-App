import SceneKit
import simd

/// Their spear, from when it leaves their hand until they have it again.
///
/// Where it comes down, and in what, is up to `SpearRules`. This is how that looks: in the ground it stands, in a trunk it sticks and quivers, off
/// a rock it falls, and the sea carries it back to the shore.
final class ThrownSpear: SCNNode {
    enum Event {
        case hits(SpearRules.Landing)
        /// It has come down on the ground, from what it had hit.
        case drops(SIMD3<Double>)
        /// From now on it is to be found there.
        case lies(SIMD2<Double>)
    }

    private enum Stage {
        case none
        case flies(SpearRules.Flight, from: SIMD2<Double>)
        case sticks(Stuck)
        /// And into the sea, if there is a way back from there.
        case falls(Drop, since: Double, isDown: Bool, Drift?)
        case floats(Drift)
        case lies
        /// In something that moves by itself: that says where it is.
        case inside(SCNNode, simd_float4x4)
    }
    private var stage = Stage.none {
        didSet { if case .none = stage { isHidden = true } else { isHidden = false } }
    }

    /// How deep its point goes in, in metres: into the ground, into a trunk and into a deer.
    static let deep = (ground: 0.11, wood: 0.09, deer: 0.24)
    /// How far it stands up from the ground at least, in radians: any flatter it would lie there. Metres above the ground up to which it stays in a
    /// trunk: nobody reaches it higher up. And seconds until it comes out of one there.
    static let steepest = 0.70, reach = 1.9
    private static let holds = 0.8

    /// - Parameter shape: a spear of its own: see `SCNGeometry.toItself`.
    init(_ shape: SCNGeometry?) {
        super.init()
        geometry = shape?.toItself()
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// How it is just now, in the world: along y from its blunt end to its point.
    var lie: simd_float4x4 { simdTransform }
    var point: SIMD3<Double> { Self.point(of: lie) }
    var blunt: SIMD3<Double> { Self.point(of: lie, up: 0) }
    /// Where its middle is, and how high up the higher end of it.
    var top: SIMD3<Double> { let (a, b) = (blunt, point); return SIMD3((a.x + b.x) / 2, max(a.y, b.y), (a.z + b.z) / 2) }
    var isInTheAir: Bool { if case .flies = stage { true } else { false } }

    /// Off it goes, from how it lay in their hand.
    /// - Parameter place: where they stand.
    func fly(from lie: simd_float4x4, toward mark: SIMD3<Double>, by place: SIMD2<Double>) {
        simdTransform = lie
        stage = .flies(SpearRules.Flight(from: Self.point(of: lie), toward: mark), from: place)
    }

    /// Somebody has it again.
    func take() { stage = .none }

    /// To be seen there, for as long as nobody looks: see `IslandEngine.framesUnseen`.
    func rehearse(at place: SIMD3<Float>) {
        guard case .none = stage else { return }
        simdTransform = simd_float4x4(translation: place)
        isHidden = false
    }

    func move(by way: SIMD3<Double>) { simdTransform = simd_float4x4(translation: SIMD3<Float>(way)) * simdTransform }

    /// It is in that from now on, wherever that goes.
    func stay(in node: SCNNode) { stage = .inside(node, node.simdWorldTransform.inverse * lie) }
    /// It goes along with what it is in, once that has moved.
    func follow() { if case .inside(let node, let within) = stage { simdTransform = node.simdWorldTransform * within } }

    /// Down on the ground, from where it was, and as if it had never been in anything.
    /// - Returns: where it lies.
    func lie(on ground: SpearRules.Ground) -> SIMD2<Double> {
        let middle = Self.middle(of: lie)
        simdTransform = Self.lying(clearOf: SIMD3(0, 1, 0), from: middle, along: point - blunt, 0, on: ground)
        stage = .lies
        let spot = Self.middle(of: lie)
        return SIMD2(spot.x, spot.z)
    }

    // MARK: - One picture

    func step(_ seconds: Double, on ground: SpearRules.Ground, among deer: [Deer] = []) -> [Event] {
        switch stage {
        case .none, .lies, .inside: return []
        case .flies(var flight, let from):
            let into = flight.step(seconds, on: ground, among: deer)
            // Its blunt end comes after its point.
            simdTransform = Self.lie(point: flight.at, turned(toward: flight.velocity, 1 - exp(-seconds / 0.05)))
            stage = .flies(flight, from: from)
            return into.map { [.hits($0)] + land($0, thrownFrom: from, on: ground) } ?? []
        case .sticks(var stuck):
            stuck.since += seconds
            simdTransform = stuck.lie
            guard let foot = stuck.comesOff, stuck.since > Self.holds else { stage = .sticks(stuck); return [] }
            stage = .falls(Drop(from: lie, to: foot), since: 0, isDown: false, nil)
            return []
        case .falls(let drop, var since, let wasDown, let drift):
            since += seconds
            simdTransform = drop.at(since)
            let isDown = since >= drop.long, spot = Self.middle(of: lie)
            if isDown, let drift {
                stage = .floats(drift)
                isHidden = true
                return [.hits(SpearRules.Landing(what: .sea, at: drift.from, out: SIMD3(0, 1, 0)))]
            }
            stage = since > drop.over ? .lies : .falls(drop, since: since, isDown: isDown, drift)
            return isDown && !wasDown ? [.drops(spot), .lies(SIMD2(spot.x, spot.z))] : []
        case .floats(var drift):
            let wasThere = drift.isThere
            drift.since += seconds
            simdTransform = drift.lie
            stage = .floats(drift)
            isHidden = drift.isUnder
            return drift.isThere && !wasThere ? [.lies(drift.to)] : []
        }
    }

    /// What comes of it there.
    private func land(_ into: SpearRules.Landing, thrownFrom place: SIMD2<Double>, on ground: SpearRules.Ground) -> [Event] {
        let way = simd_normalize(Self.point(of: lie) - Self.point(of: lie, up: 0)), out = into.out
        switch into.what {
        case .ground:
            // Flatter than that it would lie there: the shaft comes up.
            let up = asin(min(max(simd_dot(-way, out), -1), 1)), level = simd_normalize(-way - out * simd_dot(-way, out) + SIMD3(1e-9, 0, 0))
            let back = up < Self.steepest ? level * cos(Self.steepest) + out * sin(Self.steepest) : -way
            stage = .sticks(Stuck(at: into.at, from: lie, toward: -back, deep: Self.deep.ground, quiver: (0.07, 5.5, 4.5)))
            return [.lies(SIMD2(into.at.x, into.at.z))]
        case .wood where simd_dot(-way, out) > 0.3:
            // Its other end is heavy.
            let down = simd_quatd(angle: 0.06, axis: simd_normalize(simd_cross(SIMD3(0, 1, 0), way) + SIMD3(1e-9, 0, 0))), high = into.at.y - ground.terrain.height(atX: into.at.x, z: into.at.z)
            var stuck = Stuck(at: into.at, from: lie, toward: down.inverse.act(way), deep: Self.deep.wood, quiver: (0.05, 11, 6))
            if high > Self.reach { stuck.comesOff = Self.lying(clearOf: out, from: into.at, along: simd_cross(out, SIMD3(0, 1, 0)), 0.5, on: ground) }
            stage = .sticks(stuck)
            return high > Self.reach ? [] : [.lies(SIMD2(into.at.x, into.at.z))]
        case .wood, .stone:
            let to = Self.lying(clearOf: out, from: into.at, along: simd_quatd(angle: 0.4, axis: SIMD3(0, 1, 0)).act(way), 1.1, on: ground), spot = Self.middle(of: to)
            let drift = ground.isSea(SIMD2(spot.x, spot.z)) ? Self.drift(from: spot, along: way, to: place, on: ground) : nil
            stage = .falls(Drop(from: lie, to: to, at: SIMD3<Float>(out * 1.2 + SIMD3(0, 1.4, 0))), since: 0, isDown: false, drift)
            return []
        case .sea:
            stage = .floats(Self.drift(from: into.at, along: way, to: place, on: ground))
            isHidden = true
            return []
        case .deer:
            simdTransform = Self.lie(point: Self.point(of: lie) + way * Self.deep.deer, simd_quatd(simd_quatf(lie)))
            stage = .lies
            return [.lies(SIMD2(into.at.x, into.at.z))]
        }
    }

    // MARK: - In something

    /// How it stays in what it came down in: from how it came in to how it stands there, back and forth, and less and less.
    private struct Stuck {
        private let at: SIMD3<Double>, first: simd_quatd, last: simd_quatd, deep: Double, side: SIMD3<Double>
        private let quiver: (most: Double, often: Double, less: Double)
        var since = 0.0
        /// How it lies at the foot of a tree that it does not stay in.
        var comesOff: simd_float4x4?

        init(at: SIMD3<Double>, from lie: simd_float4x4, toward way: SIMD3<Double>, deep: Double, quiver: (Double, Double, Double)) {
            let turn = simd_quatd(simd_quatf(lie))
            (self.at, self.deep, self.quiver, first) = (at, deep, quiver, turn)
            last = simd_quatd(from: turn.act(SIMD3(0, 1, 0)), to: way) * turn
            side = simd_normalize(simd_cross(SIMD3(0, 1, 0), way) + SIMD3(1e-9, 0, 0))
        }

        var lie: simd_float4x4 {
            let there = 1 - exp(-since / 0.045), swing = quiver.most * exp(-since * quiver.less) * sin(since * quiver.often * 2 * .pi) * there
            let turn = simd_quatd(angle: swing, axis: side) * simd_slerp(first, last, there)
            return ThrownSpear.lie(point: at + turn.act(SIMD3(0, deep, 0)), turn)
        }
    }

    // MARK: - In the sea

    /// Under for a moment, up again, and back to the shore with the waves.
    private struct Drift {
        let from: SIMD3<Double>, to: SIMD2<Double>
        private let yaw: Double, seconds: Double
        var since = 0.0
        private static let under = 0.9, pace = 1.4

        init(from: SIMD3<Double>, to: SIMD2<Double>, along way: SIMD2<Double>) {
            (self.from, self.to, yaw) = (from, to, atan2(way.x, way.y))
            seconds = simd_distance(SIMD2(from.x, from.z), to) / Self.pace
        }
        var isUnder: Bool { since < Self.under }
        var isThere: Bool { since >= Self.under + seconds }

        var lie: simd_float4x4 {
            let t = seconds > 0 ? min(max((since - Self.under) / seconds, 0), 1) : 1, spot = simd_mix(SIMD2(from.x, from.z), to, SIMD2(repeating: t))
            // Up and down with the waves, one end after the other, and turning slowly as it goes.
            let way = yaw + 0.8 * t + 0.05 * sin(since * 0.7), up = 0.02 * sin(since * 1.9), tilt = 0.035 * sin(since * 1.5 + 1)
            let turn = simd_quatd(angle: way, axis: SIMD3(0, 1, 0)) * simd_quatd(angle: .pi / 2 - tilt, axis: SIMD3(1, 0, 0))
            let middle = SIMD3(spot.x, from.y + up, spot.y)
            return ThrownSpear.lie(point: middle + turn.act(SIMD3(0, ThrownSpear.half, 0)), turn)
        }
    }

    private static func drift(from at: SIMD3<Double>, along way: SIMD3<Double>, to place: SIMD2<Double>, on ground: SpearRules.Ground) -> Drift {
        let spot = SIMD2(at.x, at.z)
        return Drift(from: SIMD3(at.x, ground.terrain.definition.seaLevel, at.z), to: SpearRules.rest(spot, from: place, on: ground), along: SIMD2(way.x, way.z))
    }

    // MARK: - On the ground

    /// Flat on the ground, beside what it fell from or off, where there is room for all of it and somebody can get at it.
    /// - Parameters:
    ///   - out: which way that is from there, and `far` how far off the middle of it lies.
    ///   - way: which way it points, more or less.
    private static func lying(clearOf out: SIMD3<Double>, from at: SIMD3<Double>, along way: SIMD3<Double>, _ far: Double, on ground: SpearRules.Ground) -> simd_float4x4 {
        let level = SIMD2(out.x, out.z), off = simd_length(level) > 0.05 ? simd_normalize(level) : -simd_normalize(SIMD2(way.x, way.z) + SIMD2(1e-9, 0)), along = simd_normalize(SIMD2(way.x, way.z) + SIMD2(1e-9, 0))
        for more in stride(from: 0.0, through: 8, by: 0.2) {
            let spot = SIMD2(at.x, at.z) + off * (far + more)
            guard LocomotionRules.canStand(atX: spot.x, z: spot.y, on: ground.terrain) else { continue }
            for turn in [0.0, 0.5, -0.5, 1.0, -1.0] {
                let to = SIMD2(along.x * cos(turn) - along.y * sin(turn), along.x * sin(turn) + along.y * cos(turn))
                let hasRoom = stride(from: -half, through: half, by: half / 3).allSatisfy { ground.obstacles.isClear(x: spot.x + to.x * $0, z: spot.y + to.y * $0, radius: 0.04) }
                if hasRoom { return lying(at: spot, along: to, on: ground.terrain) }
            }
        }
        return lying(at: SIMD2(at.x, at.z) + off * far, along: along, on: ground.terrain)
    }

    /// On what is highest under it.
    static func lying(at spot: SIMD2<Double>, along way: SIMD2<Double>, on terrain: Terrain) -> simd_float4x4 {
        let ups = stride(from: -1.0, through: 1, by: 0.25).map { part -> (along: Double, high: Double) in
            let at = spot + way * (half * part)
            return (half * part, terrain.height(atX: at.x, z: at.y))
        }
        let slope = ups.reduce(0) { $0 + $1.along * $1.high } / ups.reduce(0) { $0 + $1.along * $1.along }
        let high = ups.map { $0.high - $0.along * slope }.max()! + Double(Spear.thick) / 2, to = simd_normalize(SIMD3(way.x, slope, way.y))
        return lie(point: SIMD3(spot.x, high, spot.y) + to * half, simd_quatd(from: SIMD3(0, 1, 0), to: to))
    }

    // MARK: - Its two ends

    fileprivate static let half = Double(Spear.long) / 2
    /// So far up from its blunt end, in the world.
    private static func point(of lie: simd_float4x4, up: Float = Spear.long) -> SIMD3<Double> { SIMD3<Double>(simd_make_float3(lie * SIMD4(0, up, 0, 1))) }
    private static func middle(of lie: simd_float4x4) -> SIMD3<Double> { point(of: lie, up: Spear.long / 2) }
    fileprivate static func lie(point: SIMD3<Double>, _ turn: simd_quatd) -> simd_float4x4 {
        simd_float4x4(translation: SIMD3<Float>(point - turn.act(SIMD3(0, 2 * half, 0)))) * simd_float4x4(simd_quatf(turn))
    }
    /// So much of the way from how it is to pointing there.
    private func turned(toward way: SIMD3<Double>, _ part: Double) -> simd_quatd {
        let turn = simd_quatd(simd_quatf(lie))
        return simd_slerp(turn, simd_quatd(from: turn.act(SIMD3(0, 1, 0)), to: simd_normalize(way)) * turn, part)
    }
}

private extension simd_quatd {
    init(_ turn: simd_quatf) { self.init(ix: Double(turn.imag.x), iy: Double(turn.imag.y), iz: Double(turn.imag.z), r: Double(turn.real)) }
}
private extension simd_quatf {
    init(_ turn: simd_quatd) { self.init(ix: Float(turn.imag.x), iy: Float(turn.imag.y), iz: Float(turn.imag.z), r: Float(turn.real)) }
}
