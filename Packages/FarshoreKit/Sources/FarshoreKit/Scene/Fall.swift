import Foundation
import simd

/// A slim tree on its way down, from when the last of it breaks until its logs lie there.
///
/// **It is worked out and not simulated**: where it hits the ground, how it comes to rest there and
/// where every log goes from there is known before it has begun to lean. So it ends in the same place on
/// every phone, however few pictures a second there are, and that can be written down at once.
struct Fall {
    /// What there is to hear and to feel of it.
    enum Event: Equatable {
        /// Another bit of it breaks, its leaves are heard coming, they are on the ground, the far end of the
        /// trunk is, and the near end is as well and it is in pieces. A log is down. All of it lies still.
        case cracks, rushes, touches, lands, breaks, thuds, settles
    }

    /// Where the tree is: from its own space into the world.
    private(set) var lie: simd_float4x4
    /// Where each log is, from its own space into the world. There are none until it is in pieces.
    private(set) var logs: [simd_float4x4] = []
    /// How much of its leaves and branches is gone, 0 to 1, and how far down to the ground the rest of them
    /// has sunk. As long as the trunk is in one piece it holds them up.
    private(set) var gone: Float = 0, sunk: Float = 0
    private(set) var isOver = false
    /// Where each of its logs will lie.
    let places: [Place]

    /// Where a log lies: the middle of it, where its thinner end points, as a heading, and how far it is
    /// rolled over.
    struct Place: Equatable { var x: Double, z: Double, yaw: Double, roll: Double }

    /// One log on its way down from where it was in the trunk.
    private struct Drop {
        let from: simd_float4x4, to: simd_float4x4, long: Double
        var isDown = false
    }

    private let stance: simd_float4x4, hinge: SIMD3<Float>, axis: SIMD3<Float>, way: SIMD3<Float>
    /// How far it has gone over, and how fast it does, in radians.
    private var angle = 0.0, speed = 0.052
    /// How hard its own weight pulls it over.
    private let pull: Double
    /// How far over it is when its leaves are down, when the trunk is, and when it lies there. The last one
    /// is less: its end is still up on the stump, and comes down from there.
    private let touch: Double, land: Double, rest: Double
    /// How far on it is moved then, up or down and away from the stump, and how long that takes.
    private let shift: SIMD3<Float>, slip: Double
    private var drops: [Drop]
    /// And how each of them lies there in the end.
    var resting: [simd_float4x4] { drops.map(\.to) }
    private var time = 0.0, touched: Double?, landed: Double?, slipped: Double?
    private var cracks = [0.12, 0.75, 1.5]
    /// When its leaves are heard. Before they are down: they go through the air first, and it is the same
    /// recording.
    private var rushes: Double?

    private static let up = SIMD3<Float>(0, 1, 0), gravity = 9.8, step = 1.0 / 240
    /// How far into the ground it lies: that is soft. How far from its stump it comes down, and how far
    /// apart its logs lie.
    fileprivate static let sunk: Float = 0.012
    private static let clear: Float = 0.15, apart = 0.06
    /// How long it takes for the leaves to be gone, and for what holds them up to give way. And how long they
    /// are heard before they are down.
    private static let fading = 2.8, sinking = 1.6, rushing = 0.55

    /// - Parameters:
    ///   - felled: what of it stays, and what comes down.
    ///   - heading: which way it falls.
    init(_ felled: Timber.Felled, of timber: Timber, _ tree: IslandThing, toward heading: Double, on terrain: Terrain) {
        let notch = felled.notch
        let stance = tree.stance(on: terrain), size = Float(tree.scale), way = SIMD3(Float(sin(heading)), 0, Float(cos(heading)))
        func ground(_ at: SIMD3<Float>) -> Float { Float(terrain.height(atX: Double(at.x), z: Double(at.z))) }
        self.stance = stance
        self.way = way
        let axis = simd_cross(Self.up, way)
        self.axis = axis
        // What still holds it is on the far side, where the last of the wood is.
        let middle = simd_make_float3(stance * SIMD4(timber.middle(at: notch.tip.y), 1))
        let hinge = middle + way * (timber.radius(at: notch.tip.y) * size * 0.8)
        self.hinge = hinge
        pull = 1.5 * Self.gravity / Double((timber.wood.points.map(\.y).max()! - notch.tip.y) * size)

        // The trunk, as it stands there: down the middle of it, and how far the bark is from that.
        let line = stride(from: notch.tip.y + 0.06, through: 2.35, by: 0.06).map { y in
            (at: simd_make_float3(stance * SIMD4(timber.middle(at: y), 1)), thick: timber.radius(at: y) * size)
        }
        let weight = line.reduce(0) { $0 + $1.thick * $1.thick }
        /// It, so far over. And how much too high or too low the trunk is then.
        func over(_ angle: Double) -> [(at: SIMD3<Float>, thick: Float)] {
            let turn = simd_quatf(angle: Float(angle), axis: axis)
            return line.map { (hinge + turn.act($0.at - hinge), $0.thick) }
        }
        func clearance(_ line: [(at: SIMD3<Float>, thick: Float)]) -> Float { line.map { $0.at.y - $0.thick - ground($0.at) }.min()! }
        var land = 0.5
        while land < 2.5, clearance(over(land)) > 0 { land += 0.01 }
        self.land = land
        // The crown is as wide as it is, and comes down first.
        let touch = max(land - 0.42, 0.3)
        self.touch = touch
        // As `step` has it go over.
        var at = angle, fast = speed, seconds = 0.0
        while at < touch {
            fast += pull * sin(at) * Self.step
            at += fast * Self.step
            seconds += Self.step
        }
        rushes = seconds - Self.rushing
        // It lies as low as it can. The far end stays where it hit the ground, or nearly, and the other one
        // slips off the stump and comes down beside it.
        let on = way * (timber.radius(at: notch.tip.y) * size + Self.clear)
        func low(_ angle: Double) -> (height: Float, lift: Float) {
            let there = over(angle).map { (at: $0.at + on, thick: $0.thick) }, lift = -clearance(there) - Self.sunk
            return (there.reduce(0) { $0 + $1.at.y * $1.thick * $1.thick } / weight + lift, lift)
        }
        let rest = stride(from: land - 0.7, through: land + 0.2, by: 0.005).min { low($0).height < low($1).height }!, lift = low(rest).lift
        self.rest = rest
        shift = on + SIMD3(0, lift, 0)
        // As long as its end needs to fall that far, turning about the other one.
        let butt = line[0], drop = (hinge + simd_quatf(angle: Float(land), axis: axis).act(butt.at - hinge)).y - (hinge + simd_quatf(angle: Float(rest), axis: axis).act(butt.at - hinge)).y - lift
        slip = min(max((Double(drop) * 2 / (1.5 * Self.gravity)).magnitude.squareRoot(), 0.12), 0.6)

        let final = simd_float4x4(translation: shift) * Self.turned(rest, axis, hinge) * stance, cut = felled.logs
        // A little apart, and none of them quite as the one before.
        let ends = cut.enumerated().map { n, log -> (from: simd_float4x4, place: Place) in
            let from = final * log.lie
            var place = Self.place(of: from)
            let off = (Double(n) - Double(cut.count - 1) / 2) * Self.apart, aside = 0.05 * sin(Double(n) * 2.4 + tree.x), along = SIMD2(sin(heading), cos(heading))
            place.x += along.x * off + along.y * aside
            place.z += along.y * off - along.x * aside
            place.yaw += 0.05 * sin(Double(n) * 1.7 + tree.z)
            return (from, place)
        }
        places = ends.map(\.place)
        drops = zip(cut, ends).map { log, end in
            let to = log.rest(end.place, size: size, on: terrain), far = Double(max(end.from.columns.3.y - to.columns.3.y, 0))
            return Drop(from: end.from, to: to, long: max((2 * far / Self.gravity).squareRoot(), 0.12))
        }
        lie = stance
        lie = now
    }

    /// Turned about the hinge.
    private static func turned(_ angle: Double, _ axis: SIMD3<Float>, _ hinge: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(translation: hinge) * simd_float4x4(simd_quatf(angle: Float(angle), axis: axis)) * simd_float4x4(translation: -hinge)
    }

    private var now: simd_float4x4 {
        guard let landed else { return Self.turned(angle, axis, hinge) * stance }
        // Off the stump first, and then down.
        let t = Float(min((time - landed) / slip, 1)), down = t * t, off = 1 - (1 - t) * (1 - t), way = SIMD3(shift.x * off, shift.y * down, shift.z * off)
        return simd_float4x4(translation: way) * Self.turned(land + (rest - land) * Double(down), axis, hinge) * stance
    }

    /// Goes on for so long.
    /// - Returns: what there was to hear of it.
    mutating func go(on seconds: Double) -> [Event] {
        guard !isOver else { return [] }
        var events: [Event] = []
        for _ in 0..<max(Int((seconds / Self.step).rounded()), 1) where !isOver { step(&events) }
        func part(of long: Double, since then: Double) -> Float { simd_smoothstep(0, 1, Float((time - then) / long)) }
        lie = now
        if let slipped {
            logs = drops.map { Self.at($0, time - slipped) }
            sunk = part(of: Self.sinking, since: slipped)
        }
        if let touched { gone = part(of: Self.fading, since: touched) }
        return events
    }

    private mutating func step(_ events: inout [Event]) {
        time += Self.step
        if let next = cracks.first, time >= next {
            cracks.removeFirst()
            events.append(.cracks)
        }
        if let when = rushes, time >= when {
            rushes = nil
            events.append(.rushes)
        }
        if landed == nil {
            speed += pull * sin(angle) * Self.step
            // The leaves are in the way of it.
            if touched != nil { speed *= exp(-1.4 * Self.step) }
            angle += speed * Self.step
            if touched == nil, angle >= touch {
                touched = time
                events += cracks.map { _ in .cracks } + [.touches]
                cracks = []
            }
            if angle >= land {
                (angle, landed) = (land, time)
                events.append(.lands)
            }
        } else if slipped == nil, time - landed! >= slip {
            slipped = time
            events.append(.breaks)
        }
        guard let slipped else { return }
        for i in drops.indices where !drops[i].isDown && time - slipped >= drops[i].long {
            drops[i].isDown = true
            events.append(.thuds)
        }
        if drops.allSatisfy({ time - slipped > $0.long + Self.hop }), time - touched! >= Self.fading {
            isOver = true
            events.append(.settles)
        }
    }

    /// How long a log is off the ground again once it has hit it.
    private static let hop = 0.16

    /// Where a log is so long after it has come loose.
    private static func at(_ drop: Drop, _ time: Double) -> simd_float4x4 {
        let t = Float(min(max(time / drop.long, 0), 1)), size = simd_length(simd_make_float3(drop.to.columns.0)), far = drop.from.columns.3.y - drop.to.columns.3.y
        let again = Float(min(max((time - drop.long) / hop, 0), 1)), up = 4 * again * (1 - again) * min(max(far, 0) * 0.12, 0.03)
        func turn(_ lie: simd_float4x4) -> simd_quatf {
            let x = simd_make_float3(lie.columns.0) / size, y = simd_make_float3(lie.columns.1) / size
            return simd_quatf(simd_float3x3(x, y, simd_cross(x, y)))
        }
        let from = drop.from.columns.3, to = drop.to.columns.3, out = 1 - (1 - t) * (1 - t)
        var lie = simd_float4x4(simd_slerp(turn(drop.from), turn(drop.to), out))
        lie.columns.0 *= size
        lie.columns.1 *= size
        lie.columns.2 *= size
        lie.columns.3 = SIMD4(from.x + (to.x - from.x) * out, from.y + (to.y - from.y) * t * t + up, from.z + (to.z - from.z) * out, 1)
        return lie
    }

    /// Where something lies that has its length along its own x.
    static func place(of lie: simd_float4x4) -> Place {
        let x = simd_normalize(simd_make_float3(lie.columns.0)), y = simd_normalize(simd_make_float3(lie.columns.1)), side = simd_normalize(simd_cross(x, up))
        return Place(x: Double(lie.columns.3.x), z: Double(lie.columns.3.z), yaw: Double(atan2(x.x, x.z)), roll: Double(atan2(simd_dot(y, side), simd_dot(y, simd_cross(side, x)))))
    }
}

extension Timber.Log {
    /// How it lies on the ground there: as low as it can. Something that is bent rolls over from how it
    /// came down until it lies on its side.
    func rest(_ place: Fall.Place, size: Float, on terrain: Terrain) -> simd_float4x4 {
        /// Its own space in the world, rolled over so far and with its thinner end so far up.
        func turn(_ roll: Float, _ pitch: Float) -> simd_float3x3 {
            let level = SIMD3(Float(sin(place.yaw)), 0, Float(cos(place.yaw))), x: SIMD3<Float> = level * cos(pitch) + SIMD3(0, sin(pitch), 0)
            let side = simd_normalize(simd_cross(x, SIMD3(0, 1, 0))), over = simd_cross(side, x), y: SIMD3<Float> = over * cos(roll) + side * sin(roll)
            return simd_float3x3(x, y, simd_cross(x, y))
        }
        /// The lowest that its middle can be if it is rolled over so far, and how far up its thinner end
        /// is then.
        func lowest(_ roll: Float) -> (height: Float, pitch: Float) {
            // Whatever of it can touch the ground: the lowest of every hand's breadth of it.
            let flat = turn(roll, 0), slices = 14
            var low: [(y: Float, at: SIMD3<Float>)?] = Array(repeating: nil, count: slices)
            for point in wood.points {
                let i = min(max(Int((point.x / long + 0.5) * Float(slices)), 0), slices - 1), y = (flat * point).y
                if y < low[i]?.y ?? .infinity { low[i] = (y, point) }
            }
            let spots = low.compactMap { spot in spot.map { $0.at * size } }
            func height(_ pitch: Float) -> Float {
                let own = turn(roll, pitch)
                return spots.map { spot in
                    let at: SIMD3<Float> = own * spot
                    return Float(terrain.height(atX: place.x + Double(at.x), z: place.z + Double(at.z))) - at.y
                }.max()!
            }
            let rough = stride(from: Float(-0.9), through: 0.9, by: 0.06).min { height($0) < height($1) }!
            let pitch = stride(from: rough - 0.06, through: rough + 0.06, by: 0.004).min { height($0) < height($1) }!
            return (height(pitch), pitch)
        }
        var roll = Float(place.roll), best = lowest(roll), step: Float = 0.12
        while step > 0.01 {
            let ways = [roll - step, roll + step].map { ($0, lowest($0)) }, next = ways.min { $0.1.height < $1.1.height }!
            if next.1.height < best.height - 1e-5 { (roll, best) = next } else { step /= 2 }
        }
        let own = turn(roll, best.pitch)
        return simd_float4x4(SIMD4(own.columns.0 * size, 0), SIMD4(own.columns.1 * size, 0), SIMD4(own.columns.2 * size, 0),
                             SIMD4(Float(place.x), best.height - Fall.sunk, Float(place.z), 1))
    }
}
