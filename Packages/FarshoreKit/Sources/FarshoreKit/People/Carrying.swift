import Foundation
import simd

/// A log in somebody's arms: off the ground, up in front of the chest and onto the left shoulder, and from
/// there to the ground again or onto a fire.
///
/// **This is the only clock there is for it**, as `Making` is for an axe. All in seconds: from when their
/// hands are at it, and from when they begin to get rid of it. And all of it is in their own space, where +z
/// is in front of them and +x on their left.
struct Carrying {
    /// A log as somebody's hands have to know it. In its own space it lies along x.
    struct Load {
        /// Down the middle of it, from its thicker end to its thinner one, and how far the bark is from there.
        let line: [(at: SIMD3<Float>, thick: Float)]
        /// That is if it were round, and no trunk is. This is how far it really is from there, all the way round from +y toward +z, at more
        /// places than those: evenly from the first to the last of them.
        let bark: [[Float]]
        /// How many times as big as there it is.
        let size: Float
        /// From its middle to either of its ends, in metres.
        let half: Float

        /// How far it is from the middle to its end, toward the thinner one (1) or the thicker one (-1).
        func long(_ side: Float) -> Float { (line.map { $0.at.x * side }.max() ?? 0) * size }

        /// Between which two of so many places that is, so many metres from the middle toward the thinner end, and how much of the way.
        private func between(_ far: Float, _ count: Int) -> (i: Int, t: Float)? {
            guard let first = line.first, let last = line.last, line.count > 1, count > 1 else { return nil }
            let along = min(max((far / size - first.at.x) / (last.at.x - first.at.x), 0), 1) * Float(count - 1), i = min(Int(along), count - 2)
            return (i, along - Float(i))
        }
        /// What there is of it there.
        func at(_ far: Float) -> (at: SIMD3<Float>, thick: Float) {
            guard let (i, t) = between(far, line.count) else { return (.zero, 0) }
            return (simd_mix(line[i].at, line[i + 1].at, SIMD3(repeating: t)), simd_mix(line[i].thick, line[i + 1].thick, t) * size)
        }
        /// How far the bark is from the middle there, to that side of it: +y and +z.
        func bark(_ far: Float, toward side: SIMD2<Float>) -> Float {
            guard let (i, t) = between(far, bark.count) else { return 0 }
            let turn = atan2(side.y, side.x) / (2 * .pi), sides = bark[i].count
            let round = (turn < 0 ? turn + 1 : turn) * Float(sides), n = min(Int(round), sides - 1), next = (n + 1) % sides
            return simd_mix(simd_mix(bark[i][n], bark[i][next], round - Float(n)), simd_mix(bark[i + 1][n], bark[i + 1][next], round - Float(n)), t) * size
        }
        var thick: Float { at(0).thick }

        /// How far its bark is there from the line between its ends, straight up and straight down, when it is turned like
        /// that: it is bent.
        func reach(_ far: Float, _ turned: simd_float3x3) -> (up: Float, down: Float) {
            let it = at(far), off = (turned * SIMD3(0, it.at.y, it.at.z)).y * size, thick = it.thick / simd_length(SIMD2(turned.columns.0.x, turned.columns.0.z))
            return (thick + off, thick - off)
        }
    }

    /// Where the middle of it is, and how it is turned. x goes along it to the end that is at their left hand when
    /// they lift it. y is up then, and z away from them.
    struct Place {
        var at: SIMD3<Float>, turn: simd_quatf
        func toward(_ other: Place, _ t: Float) -> Place { Place(at: simd_mix(at, other.at, SIMD3(repeating: t)), turn: Figure.between(turn, other.turn, t)) }
    }

    /// Where a hand has it, in metres and radians: how far from its middle toward the end that was at their left hand, and
    /// how far round it. 0 is the side away from them, and a quarter of the way round from there is up.
    struct Grip {
        var far: Float, round: Float
        /// Which way the elbow points, as their chest has it.
        var elbow: SIMD3<Float>
        func toward(_ other: Grip, _ t: Float) -> Grip {
            Grip(far: simd_mix(far, other.far, t), round: simd_mix(round, other.round, t), elbow: simd_mix(elbow, other.elbow, SIMD3(repeating: t)))
        }
    }

    /// How they get rid of it: it falls in front of them, or onto a fire.
    enum Way { case down, onFire }

    let load: Load
    /// How it lay there, and how it lies in a `Place`: that way round for as long as they have it.
    private var was: Place
    private let within: simd_quatf
    private(set) var now = 0.0
    private var off: (way: Way, since: Double)?

    /// When it is off the ground and when it is in front of their chest, from when to when it goes over to the shoulder, and
    /// from when to when the right hand leaves it.
    private static let lifts: ClosedRange<Double> = 0.10...1.25, turns: ClosedRange<Double> = 1.15...1.95, leaves: ClosedRange<Double> = 1.8...2.3
    /// From when on they can walk with it, and when they do that as fast as anybody can.
    static let free = 1.2, full = 2.0
    /// When the right hand is at it again, once they begin to get rid of it, from when to when it comes off the shoulder,
    /// from when to when they throw it, and when their hands are beside them again.
    private static let comes = 0.35, down: ClosedRange<Double> = 0.10...0.62, throwing: ClosedRange<Double> = 0.45...0.85, over = 1.35
    /// When they let go of it.
    static let letsGo = throwing.upperBound

    /// - Parameter lie: how it lies there: from its own space into theirs.
    init(_ load: Load, lying lie: simd_float4x4) {
        self.load = load
        let turn = Self.turn(of: lie), along = turn.act(SIMD3(1, 0, 0)), x = along.x < 0 ? -along : along
        let y = simd_normalize(SIMD3(0, 1, 0) - x * x.y), frame = simd_quatf(simd_float3x3(x, y, simd_cross(x, y)))
        within = frame.inverse * turn
        was = Place(at: simd_make_float3(lie * SIMD4(load.at(0).at, 1)), turn: frame)
    }

    /// Until it is off the ground it is not they who say where it is.
    mutating func lies(_ lie: simd_float4x4) { was = Place(at: simd_make_float3(lie * SIMD4(load.at(0).at, 1)), turn: Self.turn(of: lie) * within.inverse) }

    private static func turn(of lie: simd_float4x4) -> simd_quatf {
        simd_quatf(simd_float3x3(simd_normalize(simd_make_float3(lie.columns.0)), simd_normalize(simd_make_float3(lie.columns.1)), simd_normalize(simd_make_float3(lie.columns.2))))
    }

    /// Whether its thinner end is at their right hand, or in front of them once it is on their shoulder.
    var isThinRight: Bool { within.act(SIMD3(1, 0, 0)).x < 0 }

    // MARK: - How far they are

    /// Whether it lies where it lay, with their hands under it.
    var isLying: Bool { off == nil && now < Self.lifts.lowerBound }
    /// Whether it is on their shoulder, and nothing else is going on.
    var isUp: Bool { off == nil && now >= Self.turns.upperBound }
    /// Whether they still have it.
    var isHeld: Bool { off.map { $0.since < Self.letsGo } ?? true }
    /// Whether their hands are through with it.
    var isOver: Bool { off.map { $0.since >= Self.over } ?? false }
    /// How fast they can walk just now, of how fast anybody can with one of these: not at all as long as it takes both of their
    /// feet.
    var pace: Double {
        if let off { return off.since < Self.letsGo ? 0 : 1 }
        return simd_smoothstep(Self.free, Self.full, now)
    }

    /// They begin to get rid of it.
    mutating func getRid(_ way: Way) { if off == nil { off = (way, 0) } }

    /// - Returns: whether they have just let go of it.
    mutating func go(on seconds: Double) -> Bool {
        let had = isHeld
        now += seconds
        off?.since += seconds
        return had && !isHeld
    }

    /// How far up it is, from the ground to in front of their chest, how far over from there to the shoulder, and how far out from
    /// there to where they let go of it. Each of them 0 to 1.
    private var stage: (up: Float, over: Float, out: Float) {
        func part(_ of: ClosedRange<Double>, _ now: Double) -> Float { Float(simd_smoothstep(of.lowerBound, of.upperBound, now)) }
        guard let off else { return (part(Self.lifts, now), part(Self.turns, now), 0) }
        // Faster and faster, and then it is on its way.
        let out = Float(min(max((off.since - Self.throwing.lowerBound) / (Self.throwing.upperBound - Self.throwing.lowerBound), 0), 1))
        return (1, 1 - part(Self.down, off.since), out * out)
    }

    /// How much of its weight is in both of their hands, on the way from the ground to the shoulder: 0 to 1.
    var hangs: Float { off == nil && !isLying ? 1 - stage.over : 0 }
    /// How much farther their arms are stretched than they are for long: getting hold of it they have to reach for it.
    var stretch: Float { 0.1 * Float(1 - simd_smoothstep(Self.lifts.lowerBound, Self.lifts.lowerBound + 0.3, now)) }

    /// How much of each hand is on it, 0 to 1.
    var right: Float {
        if let off { return Float(simd_smoothstep(0, Self.comes, off.since) * (1 - simd_smoothstep(Self.letsGo, Self.over, off.since))) }
        return Float(1 - simd_smoothstep(Self.leaves.lowerBound, Self.leaves.upperBound, now))
    }
    var left: Float { off.map { Float(1 - simd_smoothstep(Self.letsGo, Self.over, $0.since)) } ?? 1 }

    /// How far they lean because of it, as an axis as long as the angle: back with it in front of them, to the right with it on the
    /// left shoulder, and after it as they let go. And how far their head is out of its way.
    var lean: SIMD3<Float> {
        let (up, over, out) = stage, gone = off.map { Float(1 - simd_smoothstep(Self.letsGo, Self.over, $0.since)) } ?? 1
        return SIMD3((-0.10 * up * (1 - over) * (1 - out) + 0.30 * out) * gone, 0, 0.07 * over)
    }
    var tilt: Float { 0.14 * stage.over }
    /// How far they can look to their left past it, in radians.
    var view: Float { simd_mix(1, 0.25, stage.over) }

    /// How far they go down in their knees: as it comes down on their shoulder, a little for as long as it is there, and
    /// for the throw.
    var low: Float {
        let (_, over, out) = stage, on = 0.02 * over
        if let off { return (on + (off.way == .down ? 0.14 : 0.06) * out) * Float(1 - simd_smoothstep(Self.letsGo, Self.over, off.since)) }
        let t = Float(min(max((now - Self.turns.upperBound + 0.2) / 0.55, 0), 1))
        return on + 0.035 * 4 * t * (1 - t)
    }

    // MARK: - Where it is

    /// How far in front of their shoulder the middle of it is.
    private static let ahead: Float = 0.03
    /// Where the end of it is that they have in front of them once it is on their shoulder: how far to their left, and how far ahead.
    /// They keep it a little off whatever there is.
    var front: SIMD2<Float> { SIMD2(0.09 + load.thick, Self.ahead + load.half + 0.05) }

    /// - Parameters:
    ///   - shoulders: the middle between them.
    ///   - chest: how it is turned from how it is when they stand at ease.
    func place(from shoulders: SIMD3<Float>, chest: simd_quatf) -> Place {
        let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), thick = load.thick, (up, over, out) = stage
        let front = Place(at: shoulders + chest.act(SIMD3(0, -0.12, 0.20 + thick)), turn: chest)
        // It is too heavy to go along with every turn of their back.
        let along = Figure.between(still, chest, 0.3), across = along * simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        // Beside their head, and as high as its bark is on the shoulder: a thicker one lies farther out, where the shoulder is lower.
        let on = Place(at: shoulders + along.act(SIMD3(0.09 + thick, 0.13 + 0.42 * thick, Self.ahead)), turn: across)
        let by = Place(at: shoulders + along.act(SIMD3(0.30, 0.22, 0.38)), turn: Figure.between(front.turn, on.turn, 0.5))
        var place = was.toward(front, up)
        // Round their knees.
        place.at.z += 0.2 * up * (1 - up)
        place = place.toward(by, over).toward(by.toward(on, over), over)
        guard out > 0, let off else { return place }
        let end = Place(at: shoulders + (off.way == .down ? SIMD3(0, -0.45, 0.50) : SIMD3(0, -0.18, 0.62)), turn: still)
        return place.toward(end, out)
    }

    /// From its own space into theirs.
    func lie(_ place: Place) -> simd_float4x4 {
        let turn = place.turn * within, own = simd_float3x3(turn) * load.size, at = place.at - own * load.at(0).at
        return simd_float4x4(SIMD4(own.columns.0, 0), SIMD4(own.columns.1, 0), SIMD4(own.columns.2, 0), SIMD4(at, 1))
    }

    /// How far that is off its bark: less than nothing is in it.
    func off(_ spot: SIMD3<Float>, on place: Place) -> Float {
        let own = (place.turn * within).inverse.act(spot - place.at) + load.at(0).at * load.size, middle = load.at(own.x).at * load.size
        let side = SIMD2(own.y - middle.y, own.z - middle.z)
        return simd_length(side) - load.bark(own.x, toward: side)
    }

    // MARK: - The hands on it

    /// Where each of them has it.
    func grip(isLeft: Bool) -> Grip {
        let side: Float = isLeft ? 1 : -1, degree = Float.pi / 180, (up, over, out) = stage
        // From behind and a little under it, then under it, and then the left one comes round to the front of it, over the side that
        // is out: round one that is as thick as they come their arm does not get so far. And from behind they push it off.
        let low = Grip(far: side * 0.24, round: -160 * degree, elbow: SIMD3(side * 0.6, 0.3, -0.75))
        let front = Grip(far: side * 0.24, round: -95 * degree, elbow: SIMD3(side * 0.3, -1, -0.2))
        let high = 40 - 60 * simd_smoothstep(0.13, 0.185, load.thick)
        let on = isLeft ? Grip(far: -0.20, round: high * degree, elbow: SIMD3(0.75, -0.7, 0.1)) : Grip(far: -0.24, round: -95 * degree, elbow: SIMD3(-0.4, -0.9, 0))
        let off = Grip(far: side * 0.24, round: -150 * degree, elbow: SIMD3(side * 0.6, -0.1, -0.75))
        return low.toward(front, up).toward(on, over).toward(off, out)
    }

    /// The spot on the bark that this is, which way is out there, and which way the fingers go on round it.
    func spot(_ grip: Grip, on place: Place) -> (at: SIMD3<Float>, out: SIMD3<Float>, fingers: SIMD3<Float>) {
        // Its thinner end may be at either hand.
        let far = isThinRight ? -grip.far : grip.far, way = SIMD3(0, sin(grip.round), cos(grip.round)), side = within.inverse.act(way)
        let out = place.turn.act(way), fingers = place.turn.act(SIMD3(0, cos(grip.round), -sin(grip.round)))
        return (simd_make_float3(lie(place) * SIMD4(load.at(far).at, 1)) + out * load.bark(far, toward: SIMD2(side.y, side.z)), out, fingers)
    }
}
