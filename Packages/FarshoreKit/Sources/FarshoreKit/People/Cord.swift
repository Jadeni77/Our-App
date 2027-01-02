import Foundation
import simd

/// The cord of a rod, with the float and the hook on it, and the thin end of the rod that it hangs from: where all of that is, from when it comes off the stick until it is bound
/// to it again.
///
/// In metres, on the island. What a fish does with it is in `Angling`, and how it is drawn in `Tackle`. **Whatever has hold of it, it goes on from where it is**, and as fast as
/// it was: in the air it falls and swings, and everywhere else it is soon where it is held.
struct Cord: Sendable {
    /// What has the float or the hook, besides the cord.
    enum End: Sendable, Equatable {
        /// They bind it to the rod, or have not taken it off yet.
        case rod
        case air
        /// The float is in the water there. And there is the hook, if a fish has it.
        case water(SIMD3<Float>, hook: SIMD3<Float>? = nil)
        /// A fish has the hook there, and they pull at it.
        case fish(SIMD3<Float>)
        /// They swing that fish over to there.
        case over(SIMD3<Float>)
        /// Their other hand has the cord there, `Fishing.held` above the hook.
        case hand(SIMD3<Float>)
    }

    /// How much of it there is from the tip to the float as long as the rest is in their hands. And how far the tip of a rod goes before it would break.
    static let short: Float = 0.85, most: Float = 0.75
    private static let hook = Float(AnglingRules.hook), all = Float(AnglingRules.cord)
    /// How often the thin end of a rod goes to and fro in a second, and how soon that is over. Then how fast a cord is taken in, in metres a second.
    private static let beats: Float = 4.0, tough: Float = 0.22, hauls: Float = 6.5
    /// Steps in a second. A cord that is taken round faster than that would be somewhere else each time.
    private static let steps: Float = 240

    private struct Thing {
        var at = SIMD3<Float>.zero, speed = SIMD3<Float>.zero
        /// How far it still is from where something holds it, and how fast that changes.
        var off = SIMD3<Float>.zero, drift = SIMD3<Float>.zero

        mutating func fall(_ seconds: Float, heavy: Float = 9.81, drag: Float) {
            speed.y -= heavy * seconds
            speed *= max(1 - drag * seconds, 0)
            at += speed * seconds
        }
        /// Something has it from now on.
        mutating func hold(_ place: SIMD3<Float>) { (off, drift) = (at - place, speed) }
        mutating func stay(at place: SIMD3<Float>, soon: Float, _ seconds: Float) {
            let pull: SIMD3<Float> = off * (soon * soon), brake: SIMD3<Float> = drift * (2 * soon)
            drift -= (pull + brake) * seconds
            off += drift * seconds
            at = place + off
        }
    }
    /// On its way through the air, from where they let go of it.
    private struct Flight {
        let from: SIMD3<Float>, to: SIMD3<Float>, long: Float, slow: Float
        /// By how much it was faster as they let go than it has to be.
        var over = SIMD3<Float>.zero, time: Float = 0
        func at(_ time: Float) -> SIMD3<Float> {
            let part = time / long, far = (1 - exp(-slow * part)) / (1 - exp(-slow)), rise = (to.y - from.y) / long + 4.905 * long
            let high: Float = from.y + rise * time - 4.905 * time * time, still: Float = time * exp(-time / 0.1) * (1 - part)
            return SIMD3(simd_mix(from.x, to.x, far), high, simd_mix(from.z, to.z, far)) + over * still
        }
    }

    private var drop = Thing(), lure = Thing(), end = End.rod, since: Float = 0, from = (drop: SIMD3<Float>.zero, lure: SIMD3<Float>.zero, up: SIMD3<Float>(0, 1, 0)), flight: Flight?
    /// How much of it there is from the tip to the float just now.
    private var out: Float = 0
    private var spare = (lure: Float(0), drop: Float(0))
    private var was: SIMD3<Float>?, nod = SIMD3<Float>.zero, sway = SIMD3<Float>.zero, swing = SIMD3<Float>.zero, bob = SIMD2<Float>.zero, slide = SIMD3<Float>.zero
    /// For how many seconds there has been one.
    private(set) var time: Float = 0
    /// Where the thin end of the rod is, and how far that is from where it would be if nothing bent it, across it: see `Rod.bent`.
    private(set) var tip = SIMD3<Float>.zero, bend = SIMD3<Float>.zero
    /// Which way the feather of the float points.
    private(set) var up = SIMD3<Float>(0, 1, 0)
    /// How far the middle of it, from the tip to the float, is from the straight line between those.
    private(set) var belly = SIMD3<Float>.zero
    var float: SIMD3<Float> { drop.at }
    var hook: SIMD3<Float> { lure.at }
    /// Whether it is on the stick, and is a part of that.
    private(set) var isBound = true
    var isFlying: Bool { flight != nil }

    /// They let go of it, and the float is on its way to there. It goes on as it was swung, and gets slower: there is a feather on it.
    mutating func fly(to spot: SIMD3<Float>) {
        let way = SIMD2(spot.x - float.x, spot.z - float.z), far = max(simd_length(way), 0.5), long = 0.62 + 0.05 * far
        let fast = min(max(simd_dot(SIMD2(drop.speed.x, drop.speed.z), way) / far * long / far, 1.3), 3.2)
        var slow = fast
        for _ in 0..<12 { slow = fast * (1 - exp(-slow)) }
        let flight = Flight(from: float, to: spot, long: long, slow: slow)
        let over = drop.speed - (flight.at(0.001) - float) * 1000
        self.flight = Flight(from: float, to: spot, long: long, slow: slow, over: over * min(12 / max(simd_length(over), 1e-3), 1))
    }

    /// - Parameters:
    ///   - rod: where that is and how it lies, as it would be if nothing bent it.
    ///   - hard: how far that is bent by what pulls at it, in metres.
    /// - Returns: whether the float has just come down.
    mutating func step(_ seconds: Float, rod: simd_float4x4, _ end: End, hard: Float = 0) -> Bool {
        // How fast it goes is how far it has gone in that time.
        guard seconds > 0 else { return false }
        let straight = simd_make_float3(rod * SIMD4(Rod.end, 1)), home = simd_make_float3(rod * SIMD4(Rod.home, 1)), along = simd_normalize(simd_make_float3(rod.columns.1))
        // Somebody who is somewhere else all of a sudden has all of it with them.
        let before = was.flatMap { simd_distance($0, straight) < 3 ? $0 : nil } ?? straight
        if before == straight, was != straight {
            let off = was.map { straight - $0 } ?? home
            for path in [\Cord.drop, \Cord.lure] { (self[keyPath: path].at, self[keyPath: path].speed) = (self[keyPath: path].at + off, .zero) }
            (from.drop, from.lure, tip, nod, flight) = (from.drop + off, from.lure + off, straight, .zero, nil)
        }
        let parts = max((seconds * Self.steps).rounded(.up), 1), h = seconds / parts, pace = (straight - before) / max(seconds, 1e-5)
        var hasLanded = false
        for n in 1...Int(parts) {
            let middle = (tip + drop.at) / 2
            whip(h, at: simd_mix(before, straight, SIMD3(repeating: Float(n) / parts)), pace, along, hard)
            if end != self.end { change(to: end, home: home) }
            since += h
            if flight != nil { hasLanded = fly(h) || hasLanded } else { go(h, home: home, along: along) }
            hang(through: h, (tip + drop.at) / 2 - middle)
            turn(h, along)
        }
        was = straight
        time += seconds
        return hasLanded
    }

    /// The thin end of it comes after the rest, and goes past it.
    private mutating func whip(_ h: Float, at straight: SIMD3<Float>, _ pace: SIMD3<Float>, _ along: SIMD3<Float>, _ hard: Float) {
        let fast: Float = 2 * .pi * Self.beats, way: SIMD3<Float> = drop.at - tip + belly * 4, far = simd_length(way)
        // As hard as it takes for that.
        let much = max(hard, 0.012), pull: SIMD3<Float> = far > 1e-3 && !isBound ? way * (much * (1 + 2 * much * much / (Self.most * Self.most)) / far) : .zero
        var off: SIMD3<Float> = tip - Rod.bent(bend, along: along)
        off += bend - straight
        // The more it is bent the harder it is to bend.
        let stiff: Float = 1 + 2 * simd_length_squared(off) / (Self.most * Self.most)
        let back: SIMD3<Float> = (off * stiff - pull) * (fast * fast), slower: SIMD3<Float> = (nod - pace) * (2 * Self.tough * fast)
        nod -= (back + slower) * h
        // Along itself a rod is as stiff as a stick.
        nod -= along * simd_dot(nod - pace, along)
        off += (nod - pace) * h
        off -= along * simd_dot(off, along)
        let bent = simd_length(off)
        if bent > Self.most { (off, nod) = (off * (Self.most / bent), pace) }
        (bend, tip) = (off, straight + Rod.bent(off, along: along))
    }

    private mutating func change(to next: End, home: SIMD3<Float>) {
        let isSame = switch (end, next) { case (.water(_, nil), .water(_, nil)), (.water(_, _?), .water(_, _?)), (.fish, .fish), (.over, .over), (.hand, .hand): true; default: false }
        defer { end = next }
        guard !isSame else { return }
        let wasWet = if case .water = end { true } else { false }
        (since, from) = (0, (drop.at, lure.at, up))
        if next != .rod { isBound = false }
        switch next {
        case .rod, .air: break
        case .water(let at, let hook):
            if !wasWet, flight == nil { (bob, drop.off, drop.drift) = (SIMD2(drop.at.y - at.y, 0), SIMD3(drop.at.x - at.x, 0, drop.at.z - at.z), .zero) }
            if let hook { lure.hold(hook) }
        case .fish(let hook):
            lure.hold(hook)
            drop.hold(lure.at + simd_normalize(tip - lure.at) * Self.hook)
        case .over: (sway, swing) = (.zero, .zero)
        case .hand(let hand): spare = (max(simd_distance(lure.at, hand) - Fishing.held, 0), max(simd_distance(drop.at, hand) - (Self.hook - Fishing.held), 0))
        }
    }

    private mutating func go(_ h: Float, home: SIMD3<Float>, along: SIMD3<Float>) {
        let old = (drop.at, lure.at)
        switch end {
        case .rod:
            let long = min(max(simd_distance(from.drop, home) / 7, 0.34), 0.70), part = isBound ? 1 : simd_smoothstep(0, long, since)
            (drop.at, lure.at) = (simd_mix(from.drop, home, SIMD3(repeating: part)), simd_mix(from.lure, home, SIMD3(repeating: part)))
            if part == 1 { isBound = true }
            out = simd_distance(tip, drop.at)
        case .air:
            out = min(out, max(simd_distance(tip, drop.at), Self.short))
            let isComing = out > Self.short + 0.10
            out -= min(Self.hauls, (out - Self.short) * 9, since * 30) * h
            drop.fall(h, drag: isComing ? 2.6 : 1.7)
            lure.fall(h, drag: isComing ? 2.0 : 1.1)
            for _ in 0..<4 {
                drop.at = held(drop.at, from: tip, out)
                let way = lure.at - drop.at, far = simd_length(way)
                // There is a stone on the hook, and only a feather on the float.
                if far > Self.hook { (drop.at, lure.at) = (drop.at + way * (0.75 * (1 - Self.hook / far)), lure.at - way * (0.25 * (1 - Self.hook / far))) }
            }
            // As it is thrown that is not enough, and the float would be held back with a jerk as they let go.
            drop.at = held(drop.at, from: tip, out)
            lure.at = held(lure.at, from: drop.at, Self.hook)
        case .water(let at, let hook):
            bob.y -= (bob.x * 90 + bob.y * 8) * h
            bob.x += bob.y * h
            drop.stay(at: SIMD3(at.x, at.y + bob.x, at.z), soon: 12, h)
            out = min(out + 2.5 * h, Self.all)
            if let hook { lure.stay(at: hook, soon: 22, h) } else { sink(h) }
        case .fish(let hook):
            lure.stay(at: hook, soon: 22, h)
            pull(h)
        case .over(let place):
            // It comes along with the rod, up first and then over to them, and swings a little as it does. From farther away that takes longer.
            let way: SIMD3<Float> = place - from.lure, more: Float = max(simd_length(way) / 1.7, 1), long: Float = 0.85 * more.squareRoot()
            let t: Float = min(since / long, 1), up: Float = min(t * 1.5, 1), hard: Float = since < long ? (6 - 12 * t) / (long * long) : 0
            let back: SIMD3<Float> = sway * 20 + swing * 3.2
            swing -= (back + way * (hard * 0.35 / more)) * h
            swing.y = 0
            sway += swing * h
            let part: Float = t * t * (3 - 2 * t), risen: Float = up * up * (3 - 2 * up)
            lure.at = from.lure + way * SIMD3<Float>(part, risen, part) + sway
            pull(h)
        case .hand(let hand):
            lure.fall(h, drag: 3)
            drop.fall(h, drag: 1.5)
            // A hand that closes round a cord does not pull at it.
            let less = exp(-6 * h)
            spare = (spare.lure * less, spare.drop * less)
            lure.at = hand + simd_normalize(lure.at - hand) * (Fishing.held + spare.lure)
            for _ in 0..<4 { drop.at = held(held(drop.at, from: tip, out + spare.drop), from: hand, Self.hook - Fishing.held + spare.drop) }
        }
        (drop.speed, lure.speed) = ((drop.at - old.0) / h, (lure.at - old.1) / h)
    }

    private func held(_ at: SIMD3<Float>, from: SIMD3<Float>, _ long: Float) -> SIMD3<Float> {
        let far = simd_distance(at, from)
        return far > long ? from + (at - from) * (long / far) : at
    }
    /// The cord is tight, and the float is on it.
    private mutating func pull(_ h: Float) {
        drop.stay(at: lure.at + simd_normalize(tip - lure.at) * Self.hook, soon: 14, h)
        out += (simd_distance(tip, drop.at) - out) * (1 - exp(-14 * h))
    }
    /// The hook goes down in the water until it hangs from the float.
    private mutating func sink(_ h: Float) {
        lure.fall(h, heavy: 6, drag: 8)
        lure.at = held(lure.at, from: drop.at, Self.hook)
    }

    private mutating func fly(_ h: Float) -> Bool {
        guard var flight else { return false }
        let old = drop.at, was = lure.at
        flight.time = min(flight.time + h, flight.long)
        drop.at = flight.at(flight.time)
        drop.speed = (drop.at - old) / h
        lure.fall(h, drag: 0.6)
        lure.at = held(lure.at, from: drop.at, Self.hook)
        lure.speed = (lure.at - was) / h
        out = min(simd_distance(tip, drop.at) + 0.06 + 0.2 * flight.time / flight.long, Self.all)
        self.flight = flight.time < flight.long ? flight : nil
        guard self.flight == nil else { return false }
        // As fast as it is, it goes under, and is up again right after.
        let fast = (flight.to.y - flight.at(flight.long - 0.01).y) * 100
        (bob, drop.off, drop.drift, end, since) = (SIMD2(0, max(fast * 0.17, -1.5)), .zero, .zero, .water(flight.to), 0)
        return true
    }

    /// The cord hangs through by as much as there is too much of it. In the middle it comes after its ends.
    private mutating func hang(through h: Float, _ moved: SIMD3<Float>) {
        let deep = Self.sag(of: out, over: simd_distance(tip, drop.at))
        belly -= moved * 0.5
        let pull: SIMD3<Float> = (belly + SIMD3(0, deep, 0)) * 70, brake: SIMD3<Float> = slide * 6
        slide -= (pull + brake) * h
        belly += slide * h
        let far = simd_length(belly)
        if far > deep { (belly, slide) = (far > 1e-6 ? belly * (deep / far) : .zero, slide * 0.9) }
    }
    /// How deep a cord of that length hangs through between two places that are so far apart.
    static func sag(of long: Float, over far: Float) -> Float {
        guard long > far + 1e-4 else { return 0 }
        var (least, most) = (Float(0), long / 2)
        for _ in 0..<14 {
            let deep = (least + most) / 2, half = (far * far + 16 * deep * deep).squareRoot() / 2
            if half + far * far / (8 * deep) * asinh(4 * deep / max(far, 1e-3)) > long { most = deep } else { least = deep }
        }
        return least
    }

    /// The feather points up the cord, a little to one side of it, for the cord goes past it there. In the air it comes after the float, and in the water it stands up.
    private mutating func turn(_ h: Float, _ along: SIMD3<Float>) {
        var wanted = up, soon: Float = 9
        if let flight {
            wanted = simd_normalize(SIMD3(0, 0.25, 0) - drop.speed / max(simd_length(drop.speed), 0.1))
            soon = flight.time < 0.1 ? 4 : 9
        } else {
            switch end {
            case .rod:
                let long = min(max(simd_distance(from.drop, drop.at) / 7, 0.34), 0.70)
                up = isBound ? along : simd_normalize(simd_mix(up, along, SIMD3(repeating: min(simd_smoothstep(0, long, since) * 0.3, 1))))
                return
            case .water(let at, let hook):
                // With every wave it nods a little.
                let now = time + since
                wanted = SIMD3(0.05 * sin(now * 1.7) + 0.02 * sin(now * 4.1), 1, 0.05 * sin(now * 2.3 + 1))
                if let hook { wanted += simd_normalize(at - hook) * 0.9 }
                soon = 6
            case .air, .fish, .over, .hand:
                let way = simd_normalize(tip - drop.at)
                wanted = way + simd_normalize(simd_cross(way, SIMD3(0.31, 0.13, 0.94))) * 0.22
            }
        }
        up = simd_normalize(simd_mix(up, simd_normalize(wanted), SIMD3(repeating: 1 - exp(-soon * h))) + SIMD3(0, 1e-5, 0))
    }
}
