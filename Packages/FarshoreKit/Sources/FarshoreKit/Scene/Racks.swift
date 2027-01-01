import Foundation
import SceneKit
import simd

/// The racks that stand there, and what is in each of them: see `Rack` and `RackKit`.
///
/// They are told in every picture how much is in each and what somebody is doing at one of them. What that is made of then, and what is put there or taken from there, goes
/// by way of their hands, one after the other.
final class Racks: SCNNode, Grounded {
    /// One of them.
    private final class Standing {
        var rack: Rack
        let node = SCNNode(), frame: SCNNode, feet: [SCNNode]
        var piles: [Supply: SCNNode] = [:]
        /// How far somebody has got with putting it up, in seconds: see `Racking`. And what there is of it until all of it is.
        var laid: Double, pieces: [Piece] = [], cords: [(needs: [Int], node: SCNNode)] = [], isBehind = false
        /// How much of it lies there, and what is on its way there or from there.
        var lying = Stock.none, flights: [Flight] = []

        init(_ rack: Rack, _ kit: RackKit?, laid: Double) {
            (self.rack, self.laid) = (rack, laid)
            frame = SCNNode(geometry: kit?.frame.toItself())
            feet = kit?.stones.map { SCNNode(geometry: $0.toItself()) } ?? []
            for part in [frame] + feet { node.addChildNode(part) }
            for supply in Supply.allCases {
                let pile = SCNNode()
                piles[supply] = pile
                node.addChildNode(pile)
            }
        }
    }
    /// A stone, a pole or a twig, how it lies there in the space of the rack, and where the middle of it is then. A pole grows along its own way as it goes there: on their
    /// back it was no longer than any other stick.
    private struct Piece {
        let what: Racking.Piece, node: SCNNode, lie: simd_float4x4, middle: SIMD3<Float>, late: Double
        var along: SIMD3<Float>?
        /// Where that palm was when it let go of it, or where it is now that it comes to take it. `nil` if there was nobody.
        var palm: SIMD3<Float>?
    }
    private struct Flight {
        let supply: Supply, node: SCNNode, lie: simd_float4x4, palm: SIMD3<Float>, isIn: Bool
        var gone = 0.0
    }

    /// `nil` in an engine that nobody looks at.
    private let kit: RackKit?
    private var standing: [Standing] = []
    /// What they have in their right hand and in their left one.
    private let hands = [SCNNode(), SCNNode()]
    /// What is there for nobody to see: see `rehearse`.
    private var samples: [SCNNode] = []
    var outdoors: [SCNMaterial] { kit?.outdoors ?? [] }
    var terrain: Terrain

    init(_ kit: RackKit?, on terrain: Terrain) {
        (self.kit, self.terrain) = (kit, terrain)
        super.init()
        hands.forEach(addChildNode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Seconds in which the rest of one is there, or gone, once nobody is at it any more.
    private static let hurry = 0.25

    /// One picture.
    /// - Parameters:
    ///   - racks: as they are written down.
    ///   - errands: what somebody is about to do. What they have not got to yet is not to be seen.
    ///   - grips: how their hands are in the world: see `Hands.grips`.
    func show(_ racks: [Rack], with errands: [Errand] = [], grips: [simd_float4x4] = [], _ dt: Double) {
        var racks = racks, laid: [UUID: Double] = [:], work: (what: Errand.AtRack, now: Double)?
        for errand in errands {
            guard let at = errand.rack else { continue }
            let now = at.now(errand.done), id = at.rack.id
            if errand.isReached, work == nil, grips.count == 2 { work = (at, now) }
            // It can be gone as it is written down. Until they are through with it, it is there.
            if !racks.contains(where: { $0.id == id }) { racks.append(Rack(id: id, place: at.rack.place, holds: .none)) }
            switch at.what {
            case .builds: laid[id] = max(now, 0)
            // Whoever is still building it goes on with that first.
            case .clears: laid[id] = laid[id] ?? Racking.seconds - max(now, 0)
            case .stows: for i in racks.indices where racks[i].id == id { racks[i].holds = racks[i].holds + errand.inRack }
            }
        }
        for old in standing where !racks.contains(where: { $0.id == old.rack.id }) {
            old.laid = min(old.laid, Racking.seconds) - dt * Racking.seconds / Self.hurry
            if old.laid <= 0 { old.node.removeFromParentNode() }
        }
        standing = standing.filter { $0.node.parent != nil } + racks.filter { rack in !standing.contains { $0.rack.id == rack.id } }.map { rack in
            let new = Standing(rack, kit, laid: laid[rack.id] ?? Racking.seconds)
            stand(new)
            addChildNode(new.node)
            return new
        }
        for one in standing {
            let at = work.flatMap { $0.what.rack.id == one.rack.id ? $0 : nil }
            if let rack = racks.first(where: { $0.id == one.rack.id }) {
                one.rack = rack
                one.laid = laid[rack.id] ?? min(one.laid + dt * Racking.seconds / Self.hurry, Racking.seconds)
            }
            let palms = at == nil ? [] : grips.map { one.node.simdConvertPosition(simd_make_float3($0.columns.3), from: nil) }
            if let at { one.isBehind = at.what.isBehind }
            build(one, palms, isGoing: at.map { if case .clears = $0.what.what { true } else { false } } ?? false)
            var reaching: [Supply: SIMD3<Float>] = [:]
            if case .stows(let stowing)? = at?.what.what { for trip in stowing.trips { reaching[trip.supply] = palms[trip.hand] } }
            fill(one, reaching, dt)
        }
        for (i, hand) in hands.enumerated() {
            var has: (supply: Supply, many: Int)?
            if let work, case .stows(let stowing) = work.what.what { has = stowing.inHand(i, at: work.now) }
            hand.geometry = has.flatMap { kit?.handful($0.supply, $0.many) }
            if grips.count == 2 { hand.simdTransform = grips[i] }
        }
    }

    /// Something of everything that it is made of, to be seen there, for as long as nobody looks: see `IslandEngine.framesUnseen`. Until `forget`.
    func rehearse(at place: SIMD3<Float>) {
        guard let kit else { return }
        if samples.isEmpty {
            samples = ([kit.frame] + Supply.allCases.compactMap { kit.piece($0, 0)?.shape }).map(SCNNode.init)
            samples.forEach(addChildNode)
        }
        for sample in samples { sample.simdTransform = simd_float4x4(translation: place) * simd_float4x4(diagonal: SIMD4(0.1, 0.1, 0.1, 1)) }
    }

    func forget() {
        for sample in samples { sample.removeFromParentNode() }
        samples = []
    }

    // MARK: - Where it stands

    /// It stands upright, as high as the ground under its feet is on the average, and a stone lies at each of those.
    private func stand(_ one: Standing) {
        let place = one.rack.place, level = RackRules.level(of: place, on: terrain)
        one.node.simdTransform = Self.lie(of: place, level: level)
        guard let kit else { return }
        for (n, (stone, foot)) in zip(one.feet, kit.feet).enumerated() {
            // On the outside of it, where it would slide.
            let out = SIMD2(foot.x < 0 ? -1 : 1, foot.y < 0 ? -1 : 1) * SIMD2<Float>(0.03, 0.085), at = foot + out, spot = one.rack.spot(Double(at.x), Double(at.y))
            let high = Float(terrain.height(atX: spot.x, z: spot.y) - level), size: Float = 0.085
            var lie = simd_float4x4(simd_quatf(angle: Float(n) * 1.9 + 0.4, axis: SIMD3(0, 1, 0)))
            for i in 0..<3 { lie[i] *= size }
            lie.columns.3 = SIMD4(at.x, high + size * 0.35, at.y, 1)
            stone.simdTransform = lie
        }
    }

    /// Out of its own space into the world.
    static func lie(of place: Rack.Place, level: Double) -> simd_float4x4 {
        simd_float4x4(translation: SIMD3(Float(place.x), Float(level), Float(place.z))) * simd_float4x4(simd_quatf(angle: Float(place.yaw), axis: SIMD3(0, 1, 0)))
    }

    func hasChanged(at cells: Set<CellIndex>) { standing.forEach(stand) }

    // MARK: - Putting it up

    /// As much of it as has left their hands.
    /// - Parameter isGoing: whether they take it apart.
    private func build(_ one: Standing, _ palms: [SIMD3<Float>], isGoing: Bool) {
        guard let kit else { return }
        let isWhole = one.laid >= Racking.seconds
        one.frame.isHidden = !isWhole
        for pile in one.piles.values { pile.isHidden = !isWhole }
        guard !isWhole else {
            guard !one.pieces.isEmpty else { return }
            for node in one.pieces.map(\.node) + one.cords.map(\.node) where !one.feet.contains(node) { node.removeFromParentNode() }
            (one.pieces, one.cords) = ([], [])
            return stand(one)
        }
        if one.pieces.isEmpty { takeApart(one, kit) }
        /// How much of the way each pole has gone.
        var poles = [Double](repeating: 0, count: kit.poles.count)
        for step in Racking.steps {
            let what = one.isBehind ? Racking.behind(step.what) : step.what, palm = palms.count == 2 ? step.hand.map { palms[$0] } ?? (palms[0] + palms[1]) / 2 : nil
            for i in one.pieces.indices where one.pieces[i].what == what {
                let piece = one.pieces[i], part = Float((one.laid - step.at - piece.late) / Racking.fall), isFlying = part >= 0 && part < 1
                if !isFlying { one.pieces[i].palm = nil } else if isGoing || piece.palm == nil { one.pieces[i].palm = palm }
                piece.node.isHidden = part < 0
                if case .pole(let n) = what { poles[n] = Double(part) }
                guard part >= 0 else { continue }
                var lie = Laying.flight(part, to: piece.middle, from: one.pieces[i].palm.map { $0 - piece.middle }, turned: 0.7)
                if let along = piece.along, part < 1 {
                    // As long as a stick on their back when it leaves the hand.
                    let less = 1 - simd_mix(Self.short, 1, part), outer = simd_float3x3(along * along.x, along * along.y, along * along.z)
                    let grown = matrix_identity_float3x3 - less * outer
                    lie = lie * simd_float4x4(translation: piece.middle) * simd_float4x4(SIMD4(grown.columns.0, 0), SIMD4(grown.columns.1, 0), SIMD4(grown.columns.2, 0), SIMD4(0, 0, 0, 1)) * simd_float4x4(translation: -piece.middle)
                }
                piece.node.simdTransform = lie * piece.lie
            }
        }
        for cord in one.cords { cord.node.isHidden = cord.needs.contains { poles[$0] < 1 } }
    }
    private static let short: Float = 0.45

    private func takeApart(_ one: Standing, _ kit: RackKit) {
        func piece(_ what: Racking.Piece, _ node: SCNNode, at middle: SIMD3<Float>, late: Double = 0, along: SIMD3<Float>? = nil) {
            if node.parent == nil { one.node.addChildNode(node) }
            one.pieces.append(Piece(what: what, node: node, lie: node.simdTransform, middle: middle, late: late, along: along))
        }
        for (n, stone) in one.feet.enumerated() { piece(.foot(n), stone, at: stone.simdPosition) }
        for (n, shape) in kit.poles.enumerated() {
            let pole = RackKit.poles[n]
            piece(.pole(n), SCNNode(geometry: shape.toItself()), at: (pole.from + pole.to) / 2, along: simd_normalize(pole.to - pole.from))
        }
        for (n, shape) in kit.twigs.enumerated() {
            let handful = n * Racking.handfuls / kit.twigs.count, first = (handful * kit.twigs.count + Racking.handfuls - 1) / Racking.handfuls, (low, high) = shape.boundingBox
            piece(.twigs(handful), SCNNode(geometry: shape.toItself()), at: (SIMD3<Float>(low) + SIMD3<Float>(high)) / 2, late: Double(n - first) * Racking.apart)
        }
        one.cords = kit.cords.map { ($0.needs, SCNNode(geometry: $0.shape.toItself())) }
        for cord in one.cords { one.node.addChildNode(cord.node) }
    }

    // MARK: - What is in it

    /// - Parameter palms: of whoever puts something there or takes it, by what that is, in the space of the rack. Without one it is there, or gone, all at once.
    private func fill(_ one: Standing, _ palms: [Supply: SIMD3<Float>], _ dt: Double) {
        let before = one.lying
        for i in one.flights.indices { one.flights[i].gone += dt }
        for flight in one.flights where flight.gone >= Stowing.fall {
            flight.node.removeFromParentNode()
            if flight.isIn { one.lying[flight.supply] += 1 }
        }
        one.flights.removeAll { $0.gone >= Stowing.fall }
        for supply in Supply.allCases {
            let wanted = min(max(one.rack.holds[supply], 0), RackRules.room[supply])
            if let palm = palms[supply] {
                var coming = one.flights.filter { $0.supply == supply && $0.isIn }.count
                while one.lying[supply] + coming < wanted {
                    fly(supply, one.lying[supply] + coming, from: palm, isIn: true, one)
                    coming += 1
                }
                while one.lying[supply] + coming > wanted, one.lying[supply] > 0 {
                    one.lying[supply] -= 1
                    fly(supply, one.lying[supply], from: palm, isIn: false, one)
                }
            } else if !one.flights.contains(where: { $0.supply == supply && $0.isIn }) {
                one.lying[supply] = wanted
            }
            if one.lying[supply] != before[supply] { one.piles[supply]?.geometry = kit?.geometry(supply, one.lying[supply]) }
        }
        for flight in one.flights {
            let part = Float(flight.gone / Stowing.fall), middle = simd_make_float3(flight.lie.columns.3)
            flight.node.simdTransform = Laying.flight(flight.isIn ? part : 1 - part, to: middle, from: flight.palm - middle, turned: 0.6) * flight.lie
        }
    }

    private func fly(_ supply: Supply, _ n: Int, from palm: SIMD3<Float>, isIn: Bool, _ one: Standing) {
        guard let piece = kit?.piece(supply, n) else { return }
        let node = SCNNode(geometry: piece.shape.toItself())
        one.node.addChildNode(node)
        one.flights.append(Flight(supply: supply, node: node, lie: piece.lie, palm: palm, isIn: isIn))
    }
}
