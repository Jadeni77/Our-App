import Foundation
import SceneKit
import simd

/// What somebody has on their back: a bundle of sticks over the one shoulder and a sack
/// over the other, each on a strap of its own.
///
/// It is fitted to whoever wears it, standing at ease. The straps are held by the same bones as
/// what they lie on, so they go along with it; the bundle and the sack do not bend, and hang
/// from one bone each.
final class Harness {
    private let kit: PackKit
    private let strap: SCNMaterial
    private(set) var straps: [PackKit.Load: SCNNode] = [:], loads: [PackKit.Load: SCNNode] = [:]
    private(set) var shown = Stock.none
    /// The axe, on the other side of the sticks from the sack, stone down: a hand that goes over the
    /// shoulder has its thumb down, and on an axe the thumb is toward the stone. Held by the chest, or
    /// by whoever has it in their hands.
    let axe: SCNNode
    /// How it hangs there, in the space of the chest.
    let hung: simd_float4x4
    /// What they make just now, and how much there is of it: see `PackKit.tools`. `nil` once it is on their back.
    var making: (tool: Tool, parts: Int)? {
        didSet {
            for tool in Tool.allCases {
                let node = node(of: tool), now = making?.tool == tool ? making?.parts : nil, was = oldValue?.tool == tool ? oldValue?.parts : nil
                if now != was, let all = kit.tools[tool] { node.geometry = all[now ?? all.count - 1] }
            }
        }
    }
    /// The stone of it, on the way there.
    func chip(of tool: Tool) -> SCNGeometry? { kit.chips[tool] }
    /// The spear, between their neck and the axe, with its point up: on the outside of everything else, and so that a hand gets hold of it
    /// where it is held to be thrown.
    let spear: SCNNode
    /// How far from its blunt end a hand takes it. That is lower than where they hold it to throw it: any higher up, and the other end
    /// would be in the way of their legs.
    static let taken: Float = 0.80
    /// The spade, with its stone up behind their left shoulder and the end of it at their right hip. A hand gets round it there from below, and
    /// has it as it is held to dig with it: any other way they would have to turn it round first.
    let spade: SCNNode
    /// How far from that end a hand takes it.
    static let low: Float = 0.12
    /// The rod, beside the spear and on top of everything, with its tip high over their head.
    let rod: SCNNode
    /// How all of those hang there on so many sticks, from none on, and on how many they lie by now.
    private let lies: (spear: [simd_float4x4], spade: [simd_float4x4], rod: [simd_float4x4], alone: [simd_float4x4])
    private var high: Float = 0
    /// Whether there is a spear or a spade for the rod to lie on, and how far it has made room for them, 0 to 1.
    private var isOnOthers = false, lifted: Float = 0
    func node(of tool: Tool) -> SCNNode {
        switch tool {
        case .axe: axe
        case .spear: spear
        case .spade: spade
        case .rod: rod
        }
    }
    /// What it hangs in, on the strap of the sack, which goes over the same shoulder. It stays there
    /// while the axe is in their hands.
    let loop: SCNNode
    /// Where a hand takes a stick out of the bundle, in the space of that.
    static let top = SIMD3<Float>(-0.01, 0.22, -0.03)
    /// One of the sticks by itself, as it is in a hand.
    var stick: SCNGeometry? { kit.stick }
    /// And a root.
    var tuber: (shape: SCNGeometry, half: SIMD3<Float>)? { kit.tuber }

    /// What they roast, if they do.
    var food = Supply.meat
    /// The stick that they roast on, and the meat, which is not always on it. They belong to nobody's bones: a hand has them.
    let spit: SCNNode, meat: SCNNode
    /// How both of them lie then, in their own space, how brown the meat is, 0 to 1, and how many times they have bitten into it. `nil` as long
    /// as they roast nothing: nobody sees either of them then.
    var roast: (stick: simd_float4x4, meat: simd_float4x4?, brown: Float, eaten: Int)? {
        didSet {
            let pieces = kit.pieces[food] ?? []
            (spit.isHidden, meat.isHidden) = (roast == nil, roast?.meat == nil || roast!.eaten >= pieces.count)
            guard let roast else { return }
            spit.simdTransform = roast.stick
            roast.meat.map { meat.simdTransform = $0 }
            if roast.eaten != oldValue?.eaten, roast.eaten < pieces.count { meat.geometry = pieces[roast.eaten] }
            if roast.brown != oldValue?.brown { pieces.first?.firstMaterial?.setValue(NSValue(scnVector4: SCNVector4(roast.brown, 0, 0, 0)), forKey: "roastLook") }
        }
    }

    /// What gets wet as clothes do: see `PlayerNode`.
    var cloth: [SCNMaterial] { [kit.cloth, strap] }
    /// What the light of a fire does not reach through whoever carries it. The straps are not
    /// part of that: they are where the clothes are.
    var load: [SCNMaterial] { kit.outdoors }

    init?(_ props: Props, on person: Person, in bundle: Bundle) {
        kit = PackKit(props, in: bundle)
        (axe, loop, spear, spade, rod) = (SCNNode(geometry: kit.whole(.axe)), SCNNode(), SCNNode(geometry: kit.whole(.spear)), SCNNode(geometry: kit.whole(.spade)), SCNNode(geometry: kit.whole(.rod)))
        (spit, meat) = (SCNNode(geometry: kit.spit), SCNNode(geometry: kit.pieces[.meat]?.first))
        strap = PackKit.sacking(in: bundle)
        let figure = person.figure
        guard let ease = figure.clips["idle"]?.pose(at: 0), let chest = figure.bone("Spine2"), let pelvis = figure.bone("Pelvis") else { return nil }
        let joints = figure.joints(of: ease), torso = Torso(figure, joints)
        var tied: [SIMD3<Float>] = []
        func joint(_ name: String) -> SIMD3<Float>? { figure.bone(name).map { joints.places[$0] } }
        for (what, over, under) in [(PackKit.Load.bundle, "L", "R"), (.sack, "R", "L")] {
            guard let neck = joint(over + " Clavicle"), let arm = joint(over + " UpperArm"), let leg = joint(under + " Thigh") else { return nil }
            let shoulder = simd_mix(neck, arm, SIMD3(repeating: 0.32)), hip = leg + SIMD3(leg.x * 0.7, 0.07, 0)
            let middle = (shoulder + hip) / 2, down = simd_normalize(hip - shoulder), across = simd_normalize(simd_cross(down, SIMD3(0, 0, 1)))
            guard let band = Band(round: torso.points, torso.indices, middle: middle, axis: across, wide: 0.038, thick: 0.005) else { return nil }
            if what == .sack { tied = band.mesh.points }
            let strap = Self.skin(band, figure, joints, person.bones, self.strap)
            let load = SCNNode(geometry: kit.geometry(what, 1))
            let bone = what == .bundle ? chest : pelvis
            // The bundle stands steeper than its strap, or it would stick out past the arm.
            let spine = SIMD3(joints.places[chest].x, joints.places[chest].y - 0.05, middle.z)
            let place = what == .bundle ? torso.lying(along: simd_normalize(SIMD3(0, 1, 0) - down), at: spine, wide: 0.075, long: PackKit.half * 0.8)
                : torso.hanging(at: shoulder + down * ((leg.x * 1.05 - shoulder.x) / down.x), wide: 0.10, long: PackKit.deep)
            load.simdTransform = (simd_float4x4(translation: joints.places[bone]) * simd_float4x4(joints.turns[bone])).inverse * place
            person.bones[bone].addChildNode(load)
            person.node.addChildNode(strap)
            for node in [strap, load] { node.isHidden = true }
            (straps[what], loads[what]) = (strap, load)
        }
        guard let shoulder = joint("R UpperArm") else { return nil }
        // The end of the handle is over the shoulder, as far as a hand needs it to be, and the stone at
        // the waist, turned away from them as far as leaves room for the arm.
        let top = SIMD3(shoulder.x + 0.066, shoulder.y + 0.20, 0), way = simd_normalize(SIMD3<Float>(0.01, -1, 0))
        let turned = simd_quatf(angle: 0.65, axis: SIMD3(0, 1, 0)), middle = SIMD3(0, Axe.long * 0.6, 0)
        let shape = Axe.parts[0...1].flatMap(\.points).map { turned.act($0 - middle) }
        let lying = torso.lying(along: way, at: top + way * middle.y, wide: 0.12, long: Axe.long * 0.6, as: shape)
        let there = lying * simd_float4x4(turned) * simd_float4x4(translation: -middle), foot = simd_make_float3(there.columns.3), along = simd_make_float3(there.columns.1)
        hung = (simd_float4x4(translation: joints.places[chest]) * simd_float4x4(joints.turns[chest])).inverse * there
        // Where the strap is nearest to the handle, below the hand that takes it.
        let near = tied.map { spot -> (up: Float, off: Float) in
            let up = simd_dot(spot - foot, along)
            return (up, simd_distance(spot, foot + along * up))
        }
        let at = near.filter { (0.15...0.25).contains($0.up) }.min { $0.off < $1.off }?.up ?? 0.16
        if let band = Band(round: Axe.parts[0].points, Axe.parts[0].indices, middle: SIMD3(0, at, 0), axis: SIMD3(0, 1, 0), wide: 0.026, thick: 0.004) {
            loop.geometry = band.mesh.geometry()
            loop.geometry?.materials = [kit.cloth]
        }
        // From above their shoulder down past the sack, over the strap and the sticks.
        let taken = SIMD3(shoulder.x + 0.105, shoulder.y + 0.17, 0), up = simd_normalize(SIMD3<Float>(-0.07, 0.75, 0)), held = simd_float4x4(translation: joints.places[chest]) * simd_float4x4(joints.turns[chest])
        let bundle = held * (loads[.bundle]?.simdTransform ?? matrix_identity_float4x4)
        let sticks = (0...PackRules.most).map { count in PackKit.points(count).map { simd_make_float3(bundle * SIMD4($0, 1)) } }
        let spears = sticks.map { sticks in
            // At the top it stands off a little: that is where their head turns. And with one stick or two under it, it does not lie as they do.
            var lie = torso.lying(along: up, at: taken - up * 0.45, wide: 0.022, long: 0.62, over: tied + sticks) { min(max($0 + 0.05, -0.05), 0.18) }
            lie.columns.3 -= lie.columns.1 * (Self.taken - 0.45) + lie.columns.2 * (Spear.thick / 2 + 0.002)
            return held.inverse * lie
        }
        // Along the sticks and past the sack, on top of everything else. It goes across the lower end of the spear, and lies as if that were always
        // there: they throw it often enough. It leans back a little even with nothing under it, or their head would touch it as they run.
        let end = SIMD3<Float>(shoulder.x + 0.10, shoulder.y - 0.56, 0), rising = simd_normalize(SIMD3<Float>(0.21, 1, 0))
        let hanging = Axe.parts.flatMap(\.points).map { simd_make_float3(there * SIMD4($0, 1)) }, pole = Spear.parts[0].points
        let spades = zip(sticks, spears).map { sticks, spear in
            let across = pole.map { simd_make_float3(held * spear * SIMD4($0, 1)) }
            var lie = torso.lying(along: rising, at: end + rising * 0.5, wide: 0.022, long: 0.5, over: tied + sticks + hanging + across) { min(max($0 + 0.03, 0.08), 0.18) }
            lie.columns.3 -= lie.columns.1 * 0.5 + lie.columns.2 * (Spade.thick / 2 + 0.002)
            // The side that earth lies on looks away from them.
            return held.inverse * lie * simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0)))
        }
        func lay(_ place: SIMD3<Float>, over what: [SIMD3<Float>]) -> simd_float4x4 {
            var lie = torso.lying(along: up, at: place - up * 0.40, wide: 0.022, long: 0.55, over: what) { min(max($0 + 0.05, -0.05), 0.20) }
            lie.columns.3 -= lie.columns.1 * (Self.taken - 0.40) + lie.columns.2 * (Rod.thick / 2 + 0.002)
            return held.inverse * lie
        }
        // Beside the spear and as steep, over the spade and all the rest: it is the first that a hand finds there. Without the two of them it hangs where the spear would.
        let beside = taken + SIMD3(0.045, 0, 0), blade = Spade.parts.flatMap(\.points)
        let rods = zip(sticks, zip(spears, spades)).map { sticks, others in
            let across = pole.map { simd_make_float3(held * others.0 * SIMD4($0, 1)) } + blade.map { simd_make_float3(held * others.1 * SIMD4($0, 1)) }
            return lay(beside, over: tied + sticks + across)
        }
        lies = (spears, spades, rods, sticks.map { lay(taken, over: tied + $0) })
        for (node, lie) in [(axe, hung), (loop, hung), (spear, spears[0]), (spade, spades[0]), (rod, lies.alone[0])] {
            node.simdTransform = lie
            node.isHidden = true
            person.bones[chest].addChildNode(node)
        }
        for node in [spit, meat] {
            // Behind them, for when all there is has to be shown once: see `show`.
            node.simdPosition = SIMD3(0, 1, -0.3)
            node.isHidden = true
            person.node.addChildNode(node)
        }
    }

    /// How they have the spear in their hand, in the space of the chest. `nil` as long as it hangs on their back.
    var held: simd_float4x4? { didSet { spear.simdTransform = held ?? slung } }

    /// The same for the spade.
    var wielded: simd_float4x4? { didSet { spade.simdTransform = wielded ?? stowed } }

    /// And for the rod.
    var angled: simd_float4x4? { didSet { rod.simdTransform = angled ?? shouldered } }
    /// How far the tip of that is bent, in its own space, as long as the cord is off it. `nil` with the float bound to it: then it is as straight as any stick.
    var bent: SIMD3<Float>? {
        didSet {
            guard bent != oldValue else { return }
            if (bent == nil) != (oldValue == nil) { rod.geometry = bent == nil ? kit.whole(.rod) : kit.bare }
            kit.rod.setValue(NSValue(scnVector4: SCNVector4(SIMD4(bent ?? .zero, 0))), forKey: "rodBend")
        }
    }
    /// What a float is made of, in the light that whoever has it stands in.
    var float: SCNMaterial { kit.float }

    /// How the spear, the spade and the rod hang there now, in the space of the chest.
    var slung: simd_float4x4 { now(lies.spear) }
    var stowed: simd_float4x4 { now(lies.spade) }
    var shouldered: simd_float4x4 { Self.between(now(lies.alone), now(lies.rod), lifted) }
    private func now(_ lies: [simd_float4x4]) -> simd_float4x4 {
        let low = min(Int(high), lies.count - 2)
        return Self.between(lies[low], lies[low + 1], high - Float(low))
    }
    private static func between(_ a: simd_float4x4, _ b: simd_float4x4, _ part: Float) -> simd_float4x4 {
        guard part > 0 else { return a }
        var lie = simd_float4x4(simd_slerp(simd_quatf(a), simd_quatf(b), part))
        lie.columns.3 = simd_mix(a.columns.3, b.columns.3, SIMD4(repeating: part))
        return lie
    }

    /// With one stick more under them, or one less, they are over there a moment later. So is the rod with another tool.
    /// - Returns: whether they have not been there yet.
    func settle(_ seconds: Double) -> Bool {
        let there = Float(shown.wood), room: Float = isOnOthers ? 1 : 0, most = Float(seconds) * 8
        guard high != there || lifted != room else { return false }
        high += min(max(there - high, -most), most)
        lifted += min(max(room - lifted, -most / 2), most / 2)
        return true
    }

    /// What they have there now.
    /// - Parameters:
    ///   - tool: the one that they are not done with making. Until then there is as much of it to be
    ///     seen as there is in their hands.
    ///   - isRehearsal: nobody is looking yet, and whatever else they can have in their hands is there as well.
    func show(_ carried: Stock, tools: Set<Tool> = [], making tool: Tool? = nil, isRehearsal: Bool = false) {
        if roast == nil { (spit.isHidden, meat.isHidden) = (!isRehearsal, !isRehearsal) }
        let before = shown
        for supply in Supply.allCases { shown[supply] = min(max(carried[supply], 0), PackRules.most) }
        for load in PackKit.Load.allCases {
            let now = load.count(in: shown)
            guard now != load.count(in: before) else { continue }
            loads[load]?.geometry = kit.geometry(load, now) ?? loads[load]?.geometry
            loads[load]?.isHidden = now == 0
            straps[load]?.isHidden = now == 0
        }
        if spear.isHidden, spade.isHidden, rod.isHidden { high = Float(shown.wood) }
        if spear.isHidden { spear.simdTransform = held ?? slung }
        if spade.isHidden { spade.simdTransform = wielded ?? stowed }
        isOnOthers = !tools.isDisjoint(with: [.spear, .spade])
        if rod.isHidden {
            lifted = isOnOthers ? 1 : 0
            rod.simdTransform = angled ?? shouldered
        }
        for each in Tool.allCases { node(of: each).isHidden = !tools.contains(each) || tool == each && making == nil }
        loop.isHidden = !tools.contains(.axe)
        // That is what everything there hangs from.
        straps[.sack]?.isHidden = PackKit.Load.sack.count(in: shown) == 0 && tools.isEmpty
    }

    // MARK: - The straps

    /// A strip that was laid round somebody standing at ease, held by what is under it.
    private static func skin(_ band: Band, _ figure: Figure, _ joints: Figure.Joints, _ bones: [SCNNode], _ paint: SCNMaterial) -> SCNNode {
        let moves = figure.bones.indices.map { simd_float4x4(translation: joints.places[$0]) * simd_float4x4(joints.turns[$0]) * figure.unposed[$0] }
        var mesh = band.mesh, weights: [SIMD4<Float>] = [], holds: [SIMD4<UInt16>] = []
        for (i, hold) in band.holds.enumerated() {
            var parts: [UInt16: Float] = [:]
            for (point, part) in hold {
                for k in 0..<4 { parts[figure.holds[point][k], default: 0] += figure.weights[point][k] * part }
            }
            let most = parts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4), sum = most.reduce(0) { $0 + $1.value }
            var (weight, held) = (SIMD4<Float>.zero, SIMD4<UInt16>.zero)
            for (k, part) in most.enumerated() { (weight[k], held[k]) = (part.value / sum, part.key) }
            weights.append(weight)
            holds.append(held)
            // Back to where it would be if they stood as they were modelled.
            var move = simd_float4x4()
            for k in 0..<4 { move += moves[Int(held[k])] * weight[k] }
            let back = move.inverse, at = back * SIMD4(mesh.points[i], 1), out = back * SIMD4(mesh.normals[i], 0)
            mesh.points[i] = SIMD3(at.x, at.y, at.z)
            mesh.normals[i] = simd_normalize(SIMD3(out.x, out.y, out.z))
        }
        let geometry = mesh.geometry()
        geometry.materials = [paint]
        return Skin.node(geometry, Skin.Hold(weights, by: holds), bones: bones, unposed: figure.unposed)
    }
}

/// Somebody's body without the arms and the head, standing as they are: what a strap can go
/// round and a load can lie on.
private struct Torso {
    private(set) var points: [SIMD3<Float>] = []
    private(set) var indices: [UInt32] = []

    init(_ figure: Figure, _ joints: Figure.Joints) {
        var isOut = [Bool](repeating: false, count: figure.bones.count)
        for (i, bone) in figure.bones.enumerated() where bone.parent >= 0 {
            isOut[i] = isOut[bone.parent] || bone.name.hasSuffix("UpperArm") || bone.name.hasSuffix("Head")
        }
        points = figure.points.indices.map { figure.skin($0, joints) }
        let isTorso = figure.points.indices.map { point in
            (0..<4).reduce(Float(0)) { $0 + (isOut[Int(figure.holds[point][$1])] ? figure.weights[point][$1] : 0) } < 0.3
        }
        for part in figure.parts where part.material != Person.hair {
            for at in stride(from: part.first, to: part.first + part.count, by: 3) {
                let corners = (0..<3).map { Int(figure.indices[at + $0]) }
                if corners.allSatisfy({ isTorso[$0] }) { indices += corners.map(UInt32.init) }
            }
        }
    }

    private var own: [SIMD3<Float>] { Set(indices).map { points[Int($0)] } }

    /// How something stiff lies on their back that goes this way, through there: on the two
    /// places that stand out the most, one above its middle and one below. Its y is the way it
    /// goes and its −z the way off their back.
    /// - Parameters:
    ///   - shape: what of it is where, in the space this gives, if it is not flat on that side.
    ///   - more: what else there is on their back by then.
    ///   - leaning: how far it leans back, if it is not as far as it would by itself.
    func lying(along way: SIMD3<Float>, at middle: SIMD3<Float>, wide: Float, long: Float, as shape: [SIMD3<Float>]? = nil, over more: [SIMD3<Float>] = [], leaning: (Float) -> Float = { $0 }) -> simd_float4x4 {
        let across = simd_normalize(simd_cross(way, SIMD3(0, 0, 1))), off = simd_normalize(simd_cross(way, across)) * (simd_cross(way, across).z > 0 ? -1 : 1), side = simd_cross(way, -off)
        let near = (own + more).compactMap { point -> SIMD3<Float>? in
            let from = point - middle, at = SIMD3(simd_dot(from, side), simd_dot(from, way), simd_dot(from, off))
            return abs(at.x) < wide && abs(at.y) < long && at.z > 0 ? at : nil
        }
        let under = near.compactMap { point -> SIMD2<Float>? in
            guard let shape else { return SIMD2(point.y, point.z) }
            // As much higher as what lies over it comes down there.
            let over = shape.filter { abs($0.x - point.x) < 0.02 && abs($0.y - point.y) < 0.02 }.map(\.z).max()
            return over.map { SIMD2(point.y, point.z + $0 + 0.004) }
        }
        func height(_ slope: Float) -> Float { under.map { $0.y - slope * $0.x }.max() ?? 0 }
        // The two that everything else is under the line through.
        let slopes = stride(from: Float(-0.5), through: 0.5, by: 0.01).map { (slope: $0, height: height($0)) }
        let slope = leaning(slopes.min { $0.height < $1.height }!.slope), up = simd_normalize(way + off * slope), out = simd_normalize(off - way * slope), at = middle + off * height(slope)
        return simd_float4x4(SIMD4(simd_cross(up, -out), 0), SIMD4(up, 0), SIMD4(-out, 0), SIMD4(at, 1))
    }

    /// How something hangs from there behind them: straight down, on whatever stands out most.
    func hanging(at top: SIMD3<Float>, wide: Float, long: Float) -> simd_float4x4 {
        let back = own.filter { abs($0.x - top.x) < wide && $0.y < top.y && $0.y > top.y - long }.map(\.z).min() ?? top.z
        return simd_float4x4(translation: SIMD3(top.x, top.y, back))
    }
}
