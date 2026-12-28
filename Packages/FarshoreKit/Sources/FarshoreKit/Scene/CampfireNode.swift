import Foundation
import SceneKit
import simd

/// A fire: a ring of stones, and wood burning down in it. What its light falls on
/// is `Firelight`'s business.
public final class CampfireNode: SCNNode {
    public let worldX: Double
    public let worldZ: Double

    /// Where the middle of its flames is just now, and how brightly they burn: not at all
    /// once it is out.
    private(set) var blaze = SIMD4<Float>.zero
    /// Where there is no grass for it: where it is, and how far from there.
    var bare: SIMD3<Float> { SIMD3(Float(worldX), Float(worldZ), FireKit.bare(laid)) }
    /// So that two fires in sight of each other do not flicker together.
    private let beat: Double

    /// Seconds for one that has just been lit to burn like any other, for its wood to be burnt
    /// as black as anybody's, and for its smoke to get all the way up.
    private static let catching = 2.6, charring = 10.0, climbing = 17.0
    /// And until the first of the wood is black. Whoever puts it out before that takes back what
    /// they laid.
    private static let kindling = 0.6
    /// How high the wood still is when the last of it burns, sunk into its coals by then; how high the
    /// ashes are; and from where on something in it glows.
    static let sunk: Float = 0.76, ashes: Float = 0.45, embers: Float = 0.55
    /// How much of it is there, 0 to 1 as `Laying` has it. It is all in one as long as nobody is at
    /// it, and in pieces while they are.
    private var laid: Double
    private let bed = SCNNode(), ring = SCNNode(), wood = SCNNode()
    private var pieces: [Piece] = []
    /// What the wood leaves behind as it burns. Nobody lays that.
    private let coals = SCNNode()
    /// The logs on it, the oldest first.
    private var logs: [BurningLog] = []
    /// How near to each other two of them can lie, as an angle.
    private static let apart = 35 * Float.pi / 180
    /// And how far one that leans reaches beyond the stone it leans on.
    private static let over: Float = 0.05

    private struct Piece {
        let node: SCNNode
        /// Which of their hands has it, 0 for the right one, and when it leaves it.
        let hand: Int, at: Double
        /// The middle of it where it belongs, and how far it may be turned in their hand.
        let middle: SIMD3<Float>, most: Float
        /// Where that palm was when it let go of it, in the world, or where it is now that it comes to
        /// take it. `nil` if there was nobody.
        var palm: SIMD3<Float>?

        /// So much of the way from their hand to where it belongs, as anything goes that is let go of.
        func go(_ part: Float) {
            node.isHidden = part < 0
            guard part < 1, let whole = node.parent else { return node.simdTransform = matrix_identity_float4x4 }
            // Put there by nobody, it comes down there.
            let up = SIMD3<Float>(0, 1, 0), away = palm.map { whole.simdConvertPosition($0, from: nil) - middle } ?? up * 0.1
            let left = 1 - part, high = min(simd_length(away) * 0.15, 0.08) * 4 * part * left, axis = simd_cross(up, away), much = simd_length(axis)
            let turn = simd_quatf(angle: min(much, most) * left, axis: much > 1e-3 ? axis / much : up)
            node.simdTransform = simd_float4x4(translation: middle + away * left + up * high) * simd_float4x4(turn) * simd_float4x4(translation: -middle)
        }
    }
    /// Seconds in which the rest is laid, or gone, once nobody is at it any more.
    private static let hurry = 0.25
    /// Whether it has been all there once. Before that nothing in it burns.
    private var isLit: Bool
    /// Whether they have taken it apart, or walked off before they had. Then there is none of it
    /// as far as the rules go, and what is still to be seen of it goes, too.
    private var isCleared = false
    private let kit: FireKit?
    /// Seconds it has been alight **in the game**, where nothing burns while a menu is
    /// open. One that was there before anybody was has been alight for ever.
    private var age: Double
    /// How much of it has turned black, 0 to 1. That stays.
    private var burnt: Double
    /// Seconds since there was last a stick put on it.
    private var stoked = Double.infinity
    /// Whether somebody has put it out, and it has not just run out of wood. Then its flames are
    /// gone as fast as they can be, because next it is taken apart.
    private var isDoused = false
    /// What was left in it a frame ago, or `nil` if there has been no such frame: then it has
    /// been burning like this since long before.
    private var had: Double?
    /// How high it burns, how much of the wood is left, and how much of that is ashes, 0 to 1:
    /// each a little behind what there is in it, because nothing in a fire happens at once.
    private var high = 0.0, pile = 0.0, ash = 0.0
    /// How far up its smoke has got, and how far up there is none of it any more.
    private var climbed: Double, gone = 0.0, looked = 0.0
    /// **How big each of these is drawn is how far it has got.** The cards of the
    /// flames work out for themselves where they are, and take it from there.
    private var fire: [SCNNode] = []
    private var smoke: SCNNode?
    private var glow: SCNNode?

    /// - Parameter isNew: there is nothing of it yet, and it has not been burning for hours.
    init(x: Double, z: Double, on terrain: Terrain, kit: FireKit?, isNew: Bool = false) {
        worldX = x
        worldZ = z
        self.kit = kit
        (laid, isLit, burnt) = isNew ? (0, false, 0) : (1, true, 1)
        age = isNew ? 0 : .infinity
        climbed = isNew ? 0.02 : 1
        beat = (x * 1.7 + z * 2.3).truncatingRemainder(dividingBy: 10)
        super.init()
        position = SCNVector3(Float(x), Float(terrain.height(atX: x, z: z)), Float(z))

        if let kit {
            let lean = SIMD3(Float(terrain.height(atX: x - 0.7, z: z) - terrain.height(atX: x + 0.7, z: z)), 1.4,
                             Float(terrain.height(atX: x, z: z - 0.7) - terrain.height(atX: x, z: z + 0.7)))
            bed.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(lean)) * simd_quatf(angle: Float(beat), axis: SIMD3(0, 1, 0))
            for part in [ring, wood, coals] { bed.addChildNode(part) }
            coals.geometry = kit.coals.toItself()
            coals.isHidden = true
            coals.castsShadow = false
            addChildNode(bed)
            if !isNew { show() }
            // Drawn after the sea, which would otherwise be painted over any
            // flame it stands behind.
            for (geometry, order, reach, top) in [(kit.glow, 57, Float(3), Float(4)), (kit.smoke, 58, 10, 24), (kit.flames, 60, 1, 2), (kit.sparks, 61, 2, 5)] {
                let node = SCNNode(geometry: geometry)
                node.renderingOrder = order
                node.castsShadow = false
                node.boundingBox = (SCNVector3(-reach, -0.5, -reach), SCNVector3(reach, top, reach))
                addChildNode(node)
                if geometry === kit.smoke { smoke = node } else { fire.append(node) }
                if geometry === kit.glow { glow = node }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Another day. Whatever burns has been burning for hours.
    func settle() {
        (laid, isLit, burnt) = (1, true, 1)
        (age, stoked, had, climbed, gone) = (.infinity, .infinity, nil, 1, 0)
        for log in logs { log.node.removeFromParentNode() }
        logs = []
    }

    // MARK: - Logs on it

    /// Where a log comes to lie that somebody throws onto it, from its own space into the world: across the fire with its thinner
    /// end that way, or as nearly that way as those let it that are there already.
    func lie(of log: Logs.Log, along way: SIMD3<Float>) -> simd_float4x4? {
        guard let kit else { return nil }
        let there = bed.simdConvertVector(way, from: nil), angle = free(atan2(there.z, there.x)), roll = Float(Fall.place(of: log.lie).roll)
        func turned(_ rise: Float) -> simd_float3x3 { Timber.Log.turned(along: SIMD3(cos(angle) * cos(rise), sin(rise), sin(angle) * cos(rise)), roll: roll) }
        var rise: Float = 0, high: Float = 0, shift: Float = 0
        // Which stones it lies on depends on how much it leans, and that on the stones.
        for _ in 0..<4 {
            let turn = turned(rise), seats = [Float(-1), 1].map { kit.seat(of: log.load, turned: turn, toward: $0, shifted: shift) }, far = seats[0].far + seats[1].far, share = seats[0].far / far
            let stones = seats.map { $0.high + $0.thick }, ends = BurningLog.rests(on: stones, share: share, over: under(logs.count, log.load.thick) + log.load.reach(shift, turn).down)
            (rise, high) = (atan2(ends[1] - ends[0], far), simd_mix(ends[0], ends[1], share))
            // Held up in the middle it has only the one stone. Leaning, it may be too short for that, and then it lies farther over there.
            shift = ends[1] > stones[1] ? max(seats[0].along + Self.over - log.load.long(-1), 0) : 0
        }
        let turn = turned(rise), middle = SIMD3(0, high, 0) - turn.columns.0 * shift, sized = turn * log.size
        return bed.simdWorldTransform * simd_float4x4(SIMD4(sized.columns.0, 0), SIMD4(sized.columns.1, 0), SIMD4(sized.columns.2, 0), SIMD4(middle, 1))
    }

    /// That angle, or the nearest to it at which there is room for another one.
    private func free(_ angle: Float) -> Float {
        /// From the one to the other. Each of them has two ends, and it is no matter which is which.
        func off(_ a: Float, _ b: Float) -> Float { (a - b).remainder(dividingBy: .pi) }
        let taken = logs.map(\.angle), tries = [angle] + taken.flatMap { [$0 - Self.apart, $0 + Self.apart] }
        let best = tries.filter { one in taken.allSatisfy { abs(off(one, $0)) > Self.apart - 0.01 } }.min { abs(off($0, angle)) < abs(off($1, angle)) }
        return angle + (best.map { off($0, angle) } ?? 0)
    }

    /// How high that is which is under the middle of one of them: the wood, whose tips are hidden in it, or another one.
    private func under(_ n: Int, _ thick: Float) -> Float {
        max(FireKit.tips.upperBound * wood.simdScale.y + 0.03 - 2 * thick, logs[..<n].compactMap(\.top).max() ?? 0)
    }

    /// It lies there now, and burns.
    func burn(_ log: Logs.Log) {
        guard let kit else { return }
        logs.append(BurningLog(log, at: bed.simdWorldTransform.inverse * log.lie, on: kit))
        bed.addChildNode(logs[logs.count - 1].node)
    }

    /// Seconds for which there is something left of them.
    private var rest: Double { logs.reduce(0) { $0 + $1.rest } }

    /// All of them burn at once, and before the wood under them, which lasts as long as the fire does. Whoever takes it apart
    /// is through with them before the first of the stones.
    private func burnLogs(_ spent: Double, _ dt: Double) {
        guard !logs.isEmpty else { return }
        let most = Float(simd_smoothstep(Laying.wood[0], Laying.seconds, laid * Laying.seconds)), hot = Float(min(high * 4, 1))
        for (n, log) in logs.enumerated() { log.burn(for: spent / Double(logs.count), over: under(n, log.thick), most: most, hot: hot, dt) }
        for log in logs where log.isGone { log.node.removeFromParentNode() }
        logs.removeAll(where: \.isGone)
    }

    // MARK: - One frame

    /// One frame: what hour it is, how much there is left in it, and how the flames happen to
    /// be leaping.
    ///
    /// - Parameters:
    ///   - left: seconds until it is out, as `FireRules` counts them.
    ///   - work: what somebody is at who lays it or takes it apart, if there is anybody.
    ///   - seconds: what the flames move by. They leap on behind a menu, as the sea does.
    ///   - dt: how much of the game has gone by since the last one.
    ///   - spent: for how long it has been burning since then, if that is more: a night is over in a moment for whoever sleeps next to it.
    func burn(left: Double, work: PlacementNodes.Work? = nil, seconds: Double, dt: Double, spent: Double? = nil, sky: SkyState) {
        let spent = spent ?? dt
        // Whoever is at it takes longer over it than this. It is for what they leave undone.
        let most = dt / Self.hurry
        let was = laid
        laid = min(max(work?.share ?? (isCleared ? 0 : 1), laid - most), laid + most)
        if laid >= 1 { isLit = true }
        rise(by: max(seconds - looked, 0), isOut: left <= 0 || !isLit, dt)
        looked = seconds
        burnLogs(spent, dt)
        run(down: left, spent, dt)
        // A flame goes up at once and sinks as it runs out of wood.
        let caught = Float(simd_smoothstep(0, Self.catching, age)), t = seconds + beat
        let flames = (0.15 + 0.85 * caught) * Float(high) * (1 + 0.32 * leap)
        for card in fire {
            card.isHidden = flames <= 0
            card.simdScale = SIMD3(repeating: max(flames, 0.001))
        }
        // By day there is nothing to see of it, and it is the biggest thing here to draw.
        if FireKit.darkness(sky) <= 0 { glow?.isHidden = true }

        // How black it is the shader takes from how much deeper than wide it is drawn: by a fiftieth
        // at most, and nobody sees that. As long as it has not burnt it is the same size every way,
        // because whatever is turned in their hands is not measured the way it was made.
        // And it is only what has burnt that sinks and falls to ashes, however little there is left in it.
        let charred = simd_smoothstep(0, 0.1, burnt), high = Float(max(pile, simd_mix(Self.pile(FireRules.laid), pile, charred))), dead = Float(ash * charred)
        let tall = simd_mix(simd_mix(Self.sunk, 1, high), Self.ashes, dead), black = 1 + Float(burnt) / 50
        let wide = simd_mix(tall, simd_mix(simd_mix(0.80, 1, high), 0.74, dead), Float(burnt))
        wood.simdScale = SIMD3(wide, tall, wide * black)
        ring.simdScale = SIMD3(1, 1, black)
        show(work, isLess: laid < was)
        // The coals come up out of the ground as they spread, and go the same way with the wood.
        let much = Float(burnt * simd_smoothstep(Laying.wood[0], Laying.wood.last! + Laying.fall, laid * Laying.seconds))
        coals.isHidden = much <= 0
        coals.simdScale = SIMD3(much, tall, much * black)
        coals.simdPosition.y = (much - 1) * 0.1 + (1 - tall) * 0.02

        let flicker = 0.86 + 0.09 * sin(t * 9.1) + 0.06 * sin(t * 15.7 + 1.3) + 0.07 * sin(t * 3.3 + 0.6)
        let sway = SIMD3(Float(sin(t * 7.3)), Float(sin(t * 11.9)), Float(sin(t * 8.7 + 2))) * 0.05
        blaze = SIMD4(simdPosition + SIMD3(0, Firelight.height, 0) + sway, Firelight.strength(sky) * Float(flicker) * flames)
    }

    /// All of it in one, or as much as is there by now.
    ///
    /// - Parameter isLess: whether it is being taken apart, and not laid.
    private func show(_ work: PlacementNodes.Work? = nil, isLess: Bool = false) {
        guard let kit else { return }
        if laid >= 1 || laid <= 0 && isCleared {
            for piece in pieces { piece.node.removeFromParentNode() }
            pieces = []
            if laid < 1 { (ring.geometry, wood.geometry) = (nil, nil) } else if ring.geometry == nil { (ring.geometry, wood.geometry) = (kit.ring?.toItself(), kit.logs?.toItself()) }
            return
        }
        if pieces.isEmpty { pieces = apart(kit, for: work?.from) }
        for i in pieces.indices {
            let part = Float((laid * Laying.seconds - pieces[i].at) / Laying.fall)
            // Once it is out of their hand it is no matter where that goes. What they take goes after
            // it until it is there. And when they walk off, the rest comes from where they last were.
            if let palms = work?.palms, palms.count == 2, isLess || part <= 0 || pieces[i].palm == nil { pieces[i].palm = palms[pieces[i].hand] }
            pieces[i].go(part)
        }
    }

    /// Everything that it is made of, for whoever lays it or takes it apart. The stones in front of
    /// them come first, and then those next to them, round to the other side: each hand has its own
    /// half of the ring.
    private func apart(_ kit: FireKit, for somebody: SIMD2<Double>?) -> [Piece] {
        (ring.geometry, wood.geometry) = (nil, nil)
        let way = (somebody ?? .zero) - SIMD2(worldX, worldZ), there = ring.simdConvertVector(SIMD3(Float(way.x), 0, Float(way.y)), from: nil)
        let near = simd_normalize(SIMD3(there.x, 0, there.z)), left = simd_cross(near, SIMD3(0, 1, 0))
        func round(_ stone: FireKit.Piece) -> Float { atan2(simd_dot(stone.at, left), simd_dot(stone.at, near)) }
        let stones = kit.stones.sorted { round($0) < round($1) }, half = stones.count / 2
        // What it is, the so many-eth time that they put something down, and what it is a part of.
        var all: [(thing: FireKit.Piece, time: Int, whole: SCNNode)] = []
        for (hand, side) in [Array(stones[..<half].reversed()), Array(stones[half...])].enumerated() {
            for (i, stone) in side.enumerated() { all.append((stone, i * (Laying.stones.count / 2) / side.count * 2 + hand, ring)) }
        }
        for (i, piece) in kit.wood.enumerated() { all.append((piece, Laying.stones.count + i * Laying.wood.count / kit.wood.count, wood)) }

        let times = Laying.stones + Laying.wood
        var before: [Int: Int] = [:]
        return all.map { thing, time, whole in
            let node = SCNNode(geometry: thing.shape.toItself())
            whole.addChildNode(node)
            // A stone is set down and not turned over: there is no other side to it. And what has
            // burnt is not turned at all, or it would not be black: see `burn`.
            let most: Float = whole === ring ? 0.25 : isLit ? 0 : 0.8
            defer { before[time, default: 0] += 1 }
            return Piece(node: node, hand: time % 2, at: times[time] + Laying.apart * Double(before[time] ?? 0), middle: thing.at, most: most)
        }
    }

    /// Follows what there is left in it.
    private func run(down left: Double, _ spent: Double, _ dt: Double) {
        guard isLit else {
            // So much wood they lay for it, and it is still as it was.
            pile = Self.pile(FireRules.laid)
            return
        }
        let isOut = left <= 0
        age += spent
        if !isOut, age > Self.kindling { burnt = min(burnt + spent / Self.charring, 1) }
        stoked += dt
        // Only a stick ever puts more in than there was, and only whoever puts it out takes all of
        // it at once.
        if let had, left > had + 1 { if had <= 0 { age = 0 } else { stoked = 0 } }
        if let had, isOut, had > 1 + spent { isDoused = true }
        let own = left - rest, now = (high: FireRules.strength(left), pile: Self.pile(own), ash: isOut || own < 1 ? 1.0 : 0)
        func follow(_ value: inout Double, _ to: Double, up: Double, down: Double) {
            value += (to - value) * (had == nil ? 1 : 1 - exp(-dt * (to > value ? up : down)))
        }
        follow(&high, now.high, up: 4, down: isDoused ? 6 : 1.2)
        follow(&pile, now.pile, up: 3, down: 3)
        follow(&ash, now.ash, up: 1, down: 4)
        // It dies away for ever, and somebody has to say when that is.
        if isOut, high < 0.02 { high = 0 }
        had = left
    }

    /// How much of the wood is still wood, with that much left in it.
    private static func pile(_ left: Double) -> Double { simd_smoothstep(0, FireRules.full * 0.75, left) }

    /// How much higher the flames are for the stick that has just caught, 0 to 1.
    private var leap: Float {
        let t = min(stoked / 0.35, 100)
        return Float(t * exp(1 - t))
    }

    /// They have taken it apart, or walked off before they had. What there is of it still goes,
    /// and what is in the air by then goes on up.
    func clear() { isCleared = true }

    /// Whether there is nothing to be seen of it any more.
    var isGone: Bool { isCleared && laid <= 0 && high <= 0 && smoke?.isHidden != false }

    /// The smoke of a new fire has to get up there first. When one goes out nothing more comes
    /// off it, and what there was goes on up, which takes as long as it took to get that far.
    private func rise(by seconds: Double, isOut: Bool, _ dt: Double) {
        if isOut { gone = had == nil ? 1 : min(gone + seconds / (Self.climbing * climbed), 1) } else {
            if gone >= 1 { (climbed, gone) = (0.02, 0) }
            gone = max(gone - dt / 4, 0)
            climbed = min(climbed + dt / Self.climbing, 1)
        }
        smoke?.isHidden = gone >= 1
        smoke?.simdScale = SIMD3(Float(max(1 - gone, 0.001)), 1, 1) * Float(climbed)
    }
}
