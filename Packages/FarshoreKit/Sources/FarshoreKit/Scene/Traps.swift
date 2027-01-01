import Foundation
import SceneKit
import simd

/// The traps that stand there: whether each of them is up or down, and what somebody is doing at one: see `Trap` and `TrapKit`.
///
/// They are told in every picture which there are. One that has shut since the last one comes down before whoever sees that, and one that is set again is up at once: nobody sees
/// what it takes to get a hare out of there (`Blink`).
///
/// None of them is drawn once before anybody looks. It is drawn like a rack, and one of those has been by then: see `Racks.rehearse`.
final class Traps: SCNNode, Grounded {
    /// One of them.
    private final class Standing {
        var trap: Trap
        let node = SCNNode(), cage: SCNNode
        /// For how many seconds it has been coming down, and has lain there. `nil` as long as it is up.
        var down: Double?
        /// How far somebody has got with putting it together, in seconds: see `Trapping`. And what there is of it until all of that is one.
        var laid: Double, pieces: [Piece] = [], cord: SCNNode?
        /// What it stands on.
        var prop: Piece

        init(_ trap: Trap, _ kit: TrapKit?, laid: Double) {
            (self.trap, self.laid) = (trap, laid)
            cage = SCNNode(geometry: kit?.cage.toItself())
            // It leans there with the others.
            prop = Piece(node: SCNNode(geometry: kit?.prop.toItself()), hand: 0, has: Trapping.takes, at: Trapping.prop, middle: (TrapKit.prop.from + TrapKit.prop.to) / 2, turn: simd_quatf(angle: .pi / 2 - Traps.leans, axis: SIMD3(1, 0, 0)))
            for part in [cage, prop.node] { node.addChildNode(part) }
        }
    }
    /// One of the sticks, and which hand has it from when to when.
    private struct Piece {
        let node: SCNNode, hand: Int, has: Double, at: Double, middle: SIMD3<Float>
        /// How it leans on their thigh, from how it lies in the end; and how far from the middle of their palm it is, with another one there.
        var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), aside = SIMD3<Float>.zero
        /// Where that palm is now that it has it, or where it was when it let go of it. `nil` if there was nobody.
        var palm: SIMD3<Float>?
    }

    /// `nil` in an engine that nobody looks at.
    private let kit: TrapKit?
    private var standing: [Standing] = []
    var outdoors: [SCNMaterial] { kit?.outdoors ?? [] }
    var terrain: Terrain
    /// What there was to hear of them in the last picture, and where.
    private(set) var noises: [(what: Noise, at: SIMD2<Double>)] = []
    /// Whether nobody has been looking on since then. What has come down in the meantime lies there.
    var isUnseen = false

    init(_ kit: TrapKit?, on terrain: Terrain) {
        (self.kit, self.terrain) = (kit, terrain)
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// How steep a stick leans on somebody's thigh.
    private static let leans: Float = 0.65
    /// Seconds in which the rest of one is there, or gone, once nobody is at it any more.
    private static let hurry = 0.25

    /// One picture.
    /// - Parameters:
    ///   - traps: as they are written down.
    ///   - errands: what somebody is about to do. What they have not got to yet is not to be seen.
    ///   - grips: how their hands are in the world: see `Hands.grips`.
    func show(_ traps: [Trap], with errands: [Errand] = [], grips: [simd_float4x4] = [], _ dt: Double) {
        defer { isUnseen = false }
        noises = []
        var traps = traps, laid: [UUID: Double] = [:], work: (trap: UUID, isGoing: Bool)?
        for errand in errands {
            guard let at = errand.trap, at.what != .empties else { continue }
            let now = at.now(errand.done), id = at.trap.id
            if errand.isReached, work == nil, grips.count == 2 { work = (id, at.what == .folds) }
            // It can be gone as it is written down. Until they are through with it, it is there.
            if !traps.contains(where: { $0.id == id }) { traps.append(at.trap) }
            // Whoever is still building it goes on with that first.
            laid[id] = at.what == .sets ? max(now, 0) : laid[id] ?? Trapping.seconds - max(now, 0)
        }
        for old in standing where !traps.contains(where: { $0.id == old.trap.id }) {
            old.laid = min(old.laid, Trapping.seconds) - dt * Trapping.seconds / Self.hurry
            if old.laid <= 0 { old.node.removeFromParentNode() }
        }
        standing = standing.filter { $0.node.parent != nil } + traps.filter { trap in !standing.contains { $0.trap.id == trap.id } }.map { trap in
            let new = Standing(trap, kit, laid: laid[trap.id] ?? Trapping.seconds)
            new.down = trap.isShut ? Self.settled : nil
            new.node.simdTransform = Self.lie(of: trap, on: terrain)
            addChildNode(new.node)
            return new
        }
        for one in standing {
            if let trap = traps.first(where: { $0.id == one.trap.id }) {
                one.trap = trap
                one.laid = laid[trap.id] ?? min(one.laid + dt * Trapping.seconds / Self.hurry, Trapping.seconds)
            }
            let isAtIt = work?.trap == one.trap.id
            build(one, isAtIt ? grips.map { one.node.simdConvertPosition(simd_make_float3($0.columns.3), from: nil) } : [], isGoing: isAtIt && work?.isGoing == true)
            if one.trap.isShut { come(down: one, isUnseen ? Self.settled : dt) } else { one.down = nil }
        }
    }

    // MARK: - Where it stands

    /// Out of its own space into the world: it lies on the ground as that is, with all four of its corners.
    static func lie(of trap: Trap, on terrain: Terrain) -> simd_float4x4 {
        func high(_ x: Double, _ z: Double) -> Double { let at = trap.spot(x * Trap.half, z * Trap.half); return terrain.height(atX: at.x, z: at.y) }
        let (right, left, front, back) = (high(1, 1) + high(1, -1), high(-1, 1) + high(-1, -1), high(1, 1) + high(-1, 1), high(1, -1) + high(-1, -1)), wide = 4 * Trap.half
        let up = simd_normalize(SIMD3(Float((left - right) / wide), 1, Float((back - front) / wide))), across = simd_normalize(simd_cross(up, SIMD3(0, 0, 1)))
        let turn = simd_float4x4(SIMD4(across, 0), SIMD4(up, 0), SIMD4(simd_cross(across, up), 0), SIMD4(0, 0, 0, 1))
        return simd_float4x4(translation: SIMD3(Float(trap.place.x), Float((right + left) / 4), Float(trap.place.z))) * simd_float4x4(simd_quatf(angle: Float(trap.place.yaw), axis: SIMD3(0, 1, 0))) * turn
    }

    func hasChanged(at cells: Set<CellIndex>) { for one in standing { one.node.simdTransform = Self.lie(of: one.trap, on: terrain) } }

    // MARK: - Putting it together

    /// As much of it as has left their hands.
    /// - Parameters:
    ///   - palms: of whoever is at it, in the space of the trap.
    ///   - isGoing: whether they take it apart.
    private func build(_ one: Standing, _ palms: [SIMD3<Float>], isGoing: Bool) {
        let isWhole = one.laid >= Trapping.lifts
        one.cage.isHidden = !isWhole
        one.cage.simdTransform = TrapKit.raised(Trapping.angle(at: one.laid))
        Self.lay(&one.prop, by: one.laid, palms, isGoing)
        guard !isWhole, let kit else {
            for node in one.pieces.map(\.node) + [one.cord].compactMap({ $0 }) { node.removeFromParentNode() }
            return (one.pieces, one.cord) = ([], nil)
        }
        if one.pieces.isEmpty { takeApart(one, kit) }
        for i in one.pieces.indices { Self.lay(&one.pieces[i], by: one.laid, palms, isGoing) }
        one.cord?.isHidden = one.laid < Trapping.cord
    }

    /// Where it is by then: in their hand, on its way from there, or where it belongs.
    private static func lay(_ piece: inout Piece, by laid: Double, _ palms: [SIMD3<Float>], _ isGoing: Bool) {
        let part = Float((laid - piece.at) / Trapping.fall)
        if part >= 1 { piece.palm = nil } else if part < 0 || isGoing || piece.palm == nil { piece.palm = palms.isEmpty ? nil : palms[piece.hand] }
        // Nobody sees it where there is no hand to hold it.
        piece.node.isHidden = part < 0 && (laid < piece.has || piece.palm == nil)
        let lie = Laying.flight(max(part, 0), to: piece.middle, from: piece.palm.map { $0 + piece.aside - piece.middle }, turned: 0.7)
        guard part < 0, let palm = piece.palm else { return piece.node.simdTransform = lie }
        // On the way there it comes round to how it will lie.
        let left = 1 - Float(simd_smoothstep(piece.has, piece.at, laid)), turn = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), piece.turn, left)
        piece.node.simdTransform = simd_float4x4(translation: palm) * simd_float4x4(turn) * simd_float4x4(translation: -palm) * lie
    }

    private func takeApart(_ one: Standing, _ kit: TrapKit) {
        func add(_ shape: SCNGeometry) -> SCNNode {
            let node = SCNNode(geometry: shape.toItself())
            one.node.addChildNode(node)
            return node
        }
        for step in Trapping.steps {
            for n in step.sticks {
                let stick = TrapKit.sticks[n], way = stick.to - stick.from, isAcross = abs(way.x) > abs(way.z), i = n - step.sticks.lowerBound
                let off = (Float(i) - Float(step.sticks.count - 1) / 2) * 0.034
                // Beside them all of them lean the same way, with one end before them on the ground. What will lie across comes round with that end toward the middle: the other way it
                // would go through their knee.
                let turn = simd_quatf(angle: -Self.leans, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: isAcross ? (step.hand == 0 ? -1 : 1) * .pi / 2 : 0, axis: SIMD3(0, 1, 0))
                one.pieces.append(Piece(node: add(kit.sticks[n]), hand: step.hand, has: step.has, at: step.at + Trapping.apart * Double(i), middle: (stick.from + stick.to) / 2, turn: turn,
                                        aside: isAcross ? SIMD3(0, 0, off) : SIMD3(off, 0, 0)))
            }
        }
        one.cord = add(kit.cord)
    }

    // MARK: - Coming down

    /// How long it takes to the ground, and how far up it jumps from there, for how long.
    static let drop = 0.25
    private static let jumps: [(up: Float, long: Double)] = [(0.055, 0.13), (0.018, 0.08)]
    /// By then nothing of it moves any more.
    static let settled = 1.0
    static func angle(down seconds: Double) -> Float {
        if seconds < drop { let part = Float(seconds / drop); return TrapKit.open * (1 - part * part) }
        var left = seconds - drop
        for jump in jumps {
            if left < jump.long { let part = Float(left / jump.long); return jump.up * 4 * part * (1 - part) }
            left -= jump.long
        }
        return 0
    }

    private func come(down one: Standing, _ dt: Double) {
        let before = one.down ?? 0, now = min(before + dt, Self.settled)
        one.down = now
        if before < Self.drop, now >= Self.drop, dt < Self.settled { noises += [(.wood, one.trap.middle), (.pole, one.trap.middle)] }
        one.cage.simdTransform = TrapKit.raised(Self.angle(down: now))
        one.prop.node.simdTransform = Self.knocked(now)
    }

    /// The stick that it stood on. The hare has run into it, so it falls over to the front and off to the side, and lies there before the cage is down.
    private static func knocked(_ seconds: Double) -> simd_float4x4 {
        let part = Float(min(seconds / (drop * 0.9), 1)), foot = TrapKit.prop.from, lean = simd_normalize(TrapKit.prop.to - foot), flat = simd_normalize(SIMD3<Float>(0.55, 0.012, 0.83))
        let turn = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(from: lean, to: flat), part * part), off = SIMD3<Float>(0.02, 0.018, 0.16) * part
        return simd_float4x4(translation: foot + off) * simd_float4x4(turn) * simd_float4x4(translation: -foot)
    }
}
