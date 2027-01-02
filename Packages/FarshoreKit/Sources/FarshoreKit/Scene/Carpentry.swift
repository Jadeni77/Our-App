import Foundation
import simd

/// How the logs of a shelter lie on one another.
///
/// Which part of it a log is, and where that goes, is in `Shelter`. That would be all if logs were as straight and as
/// round as pipes. They are bent, and thinner toward one end, and one that is not turned the right way hangs in the
/// air over the beam or goes through the next one. So here it is their bark that lies on bark.
struct Carpentry {
    private let place: Shelter.Place, terrain: Terrain
    /// Out of the shelter's own space into the world. Up is as high in both.
    let frame: simd_float4x4
    /// How high the middle of the beam is.
    let high: Double

    init(_ place: Shelter.Place, on terrain: Terrain) {
        (self.place, self.terrain) = (place, terrain)
        frame = simd_float4x4(translation: SIMD3(Float(place.x), 0, Float(place.z))) * simd_float4x4(simd_quatf(angle: Float(place.yaw), axis: SIMD3(0, 1, 0)))
        let shelter = Shelter(id: UUID(), place: place, logs: [])
        func height(_ x: Double, _ z: Double) -> Double { let at = shelter.spot(x, z); return terrain.height(atX: at.x, z: at.y) }
        high = Shelter.beam(posts: (height(Shelter.apart / 2, 0), height(-Shelter.apart / 2, 0)), feet: Shelter.feet.map { height($0.x, $0.y) })
    }

    /// How high the ground is there, in the shelter's own space.
    private func ground(_ x: Double, _ z: Double) -> Double {
        let at = frame * SIMD4(Float(x), 0, Float(z), 1)
        return terrain.height(atX: Double(at.x), z: Double(at.z))
    }

    /// A log that is part of it, in the shelter's own space.
    struct Joined {
        let load: Carrying.Load, lie: simd_float4x4
        /// From the shelter's own space into that of the log.
        private let back: simd_float4x4
        init(load: Carrying.Load, lie: simd_float4x4) { (self.load, self.lie, back) = (load, lie, lie.inverse) }

        /// The middle of it, so many metres from its middle toward the thinner end.
        func at(_ far: Float) -> SIMD3<Float> { simd_make_float3(lie * SIMD4(load.at(far).at, 1)) }
        /// How far its bark is from there, to that side of it.
        func bark(_ far: Float, toward way: SIMD3<Float>) -> Float {
            let own = lie.inverse * SIMD4(way, 0)
            return load.bark(far, toward: SIMD2(own.y, own.z))
        }
        /// How far that is from its bark, or from the end of it.
        func off(_ spot: SIMD3<Float>) -> Float {
            let own = simd_make_float3(back * SIMD4(spot, 1)) * load.size, far = min(max(own.x, -load.half), load.half), middle = load.at(far).at * load.size
            let side = SIMD2(own.y - middle.y, own.z - middle.z), out = simd_length(side) - load.bark(far, toward: side)
            return own.x == far ? out : simd_length(SIMD2(own.x - far, max(out, 0)))
        }
    }

    /// How deep a post goes up into the beam: as if they had cut a seat for it.
    private static let seat: Float = 0.085

    /// How a log lies in it that is that part of it: from its own space into the world.
    /// - Parameters:
    ///   - isThinUp: whether its thinner end is up. For the beam, whether that is on the left of whoever looks out.
    ///   - beam: how the beam lies, in the world. The roof lies on that.
    func lie(_ part: Shelter.Part, _ load: Carrying.Load, isThinUp: Bool, on beam: (load: Carrying.Load, lie: simd_float4x4)? = nil) -> simd_float4x4 {
        let half = load.half, side: Float = isThinUp ? 1 : -1
        switch part {
        case .post(let at):
            // It is bent outward, and what counts is where its upper end is.
            let top = SIMD3(Float(at), Float(high) - Self.seat, 0)
            return frame * lay(load, end(load, side * half), top, along: SIMD3(0, side, 0), bent: SIMD3(at < 0 ? -1 : 1, 0, 0), from: -half, to: half)
        case .beam:
            // The middle of it is over the middle of either post, and between them it is bent up.
            let far = Float(Shelter.apart) / 2, left = load.at(side * far).at * load.size, right = load.at(-side * far).at * load.size
            return frame * lay(load, (left + right) / 2, SIMD3(0, Float(high), 0), along: SIMD3(side, 0, 0), bent: SIMD3(0, 1, 0), from: -far, to: far)
        case .roof(let at):
            return frame * lean(load, at: Float(at), side, on: beam.map { Joined(load: $0.load, lie: frame.inverse * $0.lie) })
        }
    }

    /// What a log that is that part of it is put on, in the world: the ground, or the middle of the beam below it, as if that were straight.
    func spot(under part: Shelter.Part) -> SIMD3<Float> {
        let spot: SIMD3<Float>
        switch part {
        case .post(let at): spot = SIMD3(Float(at), Float(ground(at, 0)), 0)
        case .beam: spot = SIMD3(0, Float(high), 0)
        case .roof(let at): spot = SIMD3(Float(at), Float(high), 0)
        }
        return simd_make_float3(frame * SIMD4(spot, 1))
    }

    /// What there is of it to walk into, in round pieces. Nobody has to know of anything that is higher than their chest: what somebody carries
    /// on their shoulder goes over all of it.
    func pieces(of part: Shelter.Part, _ load: Carrying.Load, lying lie: simd_float4x4) -> [Obstacle] {
        let half = load.half, thick = Double(load.thick), isUpright = { if case .post = part { true } else { false } }(), count = isUpright ? 0 : Int((2 * half / 0.3).rounded(.up))
        return (0...count).compactMap { n in
            let far = count == 0 ? 0 : (Float(n) / Float(count) - 0.5) * 2 * (half - load.thick), at = simd_make_float3(lie * SIMD4(load.at(far).at, 1))
            let x = Double(at.x), z = Double(at.z), above = Double(at.y) - terrain.height(atX: x, z: z)
            // Under what is as high as that nobody has to duck.
            guard isUpright || above < 1.6 else { return nil }
            return Obstacle(x: x, z: z, radius: thick, top: min(isUpright ? Self.chest : above + thick, Self.chest))
        }
    }
    /// As high as somebody's chest, or a little lower: see `PlayerNode.over`.
    private static let chest = 1.15

    // MARK: - What leans on it, or stands beside it

    /// Where an axe is that somebody has leaned on a post, out in front of it: it stands on its stone, and the end of its handle is on the bark. In the
    /// world, and so is how the post lies.
    func axe(on post: Carrying.Load, lying lie: simd_float4x4) -> simd_float4x4 {
        let post = Joined(load: post, lie: frame.inverse * lie), (sine, cosine) = (sin(Self.leaning), cos(Self.leaning))
        // Head down and away from the post, and with its edge to the outer side.
        let turned = simd_float3x3(SIMD3(-1, 0, 0), SIMD3(0, -cosine, sine), SIMD3(0, sine, cosine)), low = Self.axe.map { (turned * $0).y }.min() ?? 0
        var there = SIMD3<Float>(post.at(0).x, 0, post.at(0).z)
        // How high the end of the handle is comes from the ground under the stone, and where the stone is from how thick the post is as high as that.
        for _ in 0..<3 {
            there.y = Float(ground(Double(there.x), Double(there.z + Axe.long * sine))) - 0.01 - low
            let steps = stride(from: -post.load.half, through: post.load.half, by: 0.01), far = steps.min { abs(post.at($0).y - there.y) < abs(post.at($1).y - there.y) } ?? 0
            there.x = post.at(far).x
            there.z = post.at(far).z + post.bark(far, toward: SIMD3(0, 0, 1)) + Axe.thick / 2 * cosine
        }
        return frame * simd_float4x4(SIMD4(turned.columns.0, 0), SIMD4(turned.columns.1, 0), SIMD4(turned.columns.2, 0), SIMD4(there, 1))
    }
    /// How far from upright it leans, and every corner of it.
    private static let leaning: Float = 0.3, axe = Axe.parts.flatMap(\.points)

    /// And where their spear is, next to the other post: its blunt end is on the ground out in front, and the point is up. As it goes back from there it
    /// comes to lean on whatever is in its way first: the beam, or a log of the roof that looks out over that.
    /// - Parameter logs: all of it, as it lies there in the world.
    func spear(on logs: [(load: Carrying.Load, lie: simd_float4x4)]) -> simd_float4x4 { leaning(at: 0.52, Spear.long, Spear.out, on: logs) }

    /// Their rod leans there as well, on the far side of the post from that, with its float on the side away from the wood.
    func rod(on logs: [(load: Carrying.Load, lie: simd_float4x4)]) -> simd_float4x4 { leaning(at: 0.74, Rod.long, Rod.out, on: logs) }

    /// Something that long, which is that thick where: see `spear(on:)`.
    private func leaning(at x: Float, _ long: Float, _ out: (Float) -> Float, on logs: [(load: Carrying.Load, lie: simd_float4x4)]) -> simd_float4x4 {
        let wood = logs.map { Joined(load: $0.load, lie: frame.inverse * $0.lie) }, way = simd_normalize(SIMD3<Float>(-0.1, 1, -0.3))
        var foot = SIMD3<Float>(x, 0, 1)
        for _ in 0..<20 {
            foot.y = Float(ground(Double(foot.x), Double(foot.z))) - 0.01
            var room = Float.infinity
            // The end of a log has an edge, and that finds its way between two places that are farther apart.
            for log in wood { for up in stride(from: Float(0.6), through: long, by: 0.01) { room = min(room, log.off(foot + way * up) - out(up)) } }
            foot.z -= room
            if room < 0.001 { break }
        }
        return frame * (simd_float4x4(translation: foot) * simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: way)))
    }

    /// And their spade, on the far side of both of them: they have pushed it into the ground, and there it stands.
    func spade() -> simd_float4x4 {
        // The stone goes in about straight. It is bent up from the stick, so that leans, to where the hollow of the stone looks: out in front and away
        // from the roof.
        let leaning: Float = 0.2, deep: Float = 0.16, face = simd_normalize(SIMD3<Float>(0.35, 0, 1)), up = SIMD3<Float>(0, cos(leaning), 0) + face * sin(leaning)
        let out = face * cos(leaning) - SIMD3(0, sin(leaning), 0), turned = simd_float3x3(out, -up, simd_cross(out, -up))
        let edge = SIMD3(1, Float(ground(1, 0.45)) - deep, 0.45), at = edge - turned * Spade.edge
        return frame * simd_float4x4(SIMD4(turned.columns.0, 0), SIMD4(turned.columns.1, 0), SIMD4(turned.columns.2, 0), SIMD4(at, 1))
    }

    /// The middle of it at its very end, or nearly there. The last of what is known of it is a little short of that.
    private func end(_ load: Carrying.Load, _ far: Float) -> SIMD3<Float> {
        let last = load.at(far).at * load.size
        return SIMD3(far, last.y, last.z)
    }

    /// From its own space: with that spot of it there, the line between two of its middles along that way, and what is between them bent
    /// to that side.
    private func lay(_ load: Carrying.Load, _ spot: SIMD3<Float>, _ there: SIMD3<Float>, along: SIMD3<Float>, bent: SIMD3<Float>, from: Float, to: Float) -> simd_float4x4 {
        let a = end(load, from), b = end(load, to), own = simd_normalize(b - a), middle = load.at((from + to) / 2).at * load.size - (a + b) / 2
        func square(_ way: SIMD3<Float>, to line: SIMD3<Float>, or other: SIMD3<Float>) -> SIMD3<Float> {
            let off = way - line * simd_dot(way, line)
            return simd_length(off) > 1e-4 ? simd_normalize(off) : simd_normalize(other - line * simd_dot(other, line))
        }
        let side = square(middle, to: own, or: SIMD3(0, 1, 0)), out = square(bent, to: along, or: SIMD3(0, 0, 1))
        let turn = simd_float3x3(along, out, simd_cross(along, out)) * simd_float3x3(own, side, simd_cross(own, side)).transpose
        let at = there - turn * spot
        return simd_float4x4(SIMD4(turn.columns.0 * load.size, 0), SIMD4(turn.columns.1 * load.size, 0), SIMD4(turn.columns.2 * load.size, 0), SIMD4(at, 1))
    }

    /// One of the roof: its lower end is on the ground behind, and it lies on the beam and is bent up.
    private func lean(_ load: Carrying.Load, at x: Float, _ side: Float, on beam: Joined?) -> simd_float4x4 {
        let half = load.half, foot = end(load, -side * half)
        // Which part of it is on the beam depends on how steep it is, and that on how thick it is there. After a few times it does not change any more.
        var far = side * half * 0.6, lie: simd_float4x4?, down = SIMD3<Float>(0, -0.6, 0.8)
        for _ in 0..<6 {
            // It is measured from the line between the middle of it at its lower end and the middle of it on the beam.
            let reach = simd_distance(foot, load.at(far).at * load.size), now = lie.map { Joined(load: load, lie: $0) }
            let low = now?.bark(-side * half, toward: down) ?? load.thick, over = now?.bark(far, toward: down) ?? load.thick
            // As if the beam were straight, and as thick as most of them are. What is wrong with that is put right below.
            let next = Shelter.lean(long: Double(2 * half), foot: Double(low), over: Double(over), beam: (high, 0.135)) { ground(Double(x), $0) }
            let (sine, cosine) = (Float(sin(next.angle)), Float(cos(next.angle)))
            down = SIMD3(0, -cosine, sine)
            lie = lay(load, foot, SIMD3(x, Float(next.low), Float(next.foot)), along: SIMD3(0, sine, cosine) * side, bent: SIMD3(0, 1, 0), from: min(-side * half, far), to: max(-side * half, far))
            far += side * (Float(next.up) - reach)
        }
        guard let beam, var lie else { return lie ?? matrix_identity_float4x4 }
        // Neither is straight, or as round as that anywhere, and there may be the stump of a branch. So it is let down until its bark is on that of the beam.
        for _ in 0..<3 {
            let off = Self.gap(Joined(load: load, lie: lie), beam, near: far, down), low = simd_make_float3(lie * SIMD4(foot / load.size, 1))
            guard off.isFinite else { break }
            let turn = simd_quatf(angle: off / simd_distance(foot, load.at(far).at * load.size), axis: SIMD3(1, 0, 0))
            lie = simd_float4x4(translation: low) * simd_float4x4(turn) * simd_float4x4(translation: -low) * lie
        }
        return lie
    }

    /// How far the bark of the one is from that of the other, around there and on that side of it. Less than nothing if they go through each other.
    private static func gap(_ log: Joined, _ other: Joined, near far: Float, _ side: SIMD3<Float>) -> Float {
        let along = simd_normalize(simd_make_float3(log.lie.columns.0)), into = other.lie.inverse, size = other.load.size
        var least = Float.infinity
        for i in -7...7 {
            let there = far + Float(i) * 0.04, middle = log.at(there)
            for j in -5...5 {
                let way = simd_quatf(angle: Float(j) * 0.26, axis: along).act(side), spot = middle + way * log.bark(there, toward: way)
                let own = simd_make_float3(into * SIMD4(spot, 1)) * size
                guard abs(own.x) < other.load.half else { continue }
                let on = other.load.at(own.x).at * size, off = SIMD2(own.y - on.y, own.z - on.z)
                least = min(least, simd_length(off) - other.load.bark(own.x, toward: off))
            }
        }
        return least
    }
}
