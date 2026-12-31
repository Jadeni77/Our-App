import Foundation
import simd

/// Where somebody's boots are. **What stands on the ground stays there until it is lifted**, whatever the rest of them does: turn round,
/// set off, or come to a stop. When it is too far from where it ought to be it takes a step, one of them at a time.
///
/// Without that they went round like something on a turntable, and slid to a halt.
///
/// All of it as seen from the body: where the toes are, to the left and ahead, in metres, and turned to the left, in radians.
struct Boots: Sendable {
    struct Boot: Equatable, Sendable {
        var at: SIMD2<Double>
        /// Which way it points from where it would.
        var way = 0.0
        /// How high it is lifted for a step of its own, of as high as it goes for a wide one. Nought is on the ground.
        var lift = 0.0
    }
    /// How the rest of them has moved since the last picture, and how much there is still to come.
    struct Move: Sendable {
        /// How far, as seen from how they stand now.
        var by = SIMD2<Double>.zero
        var turned = 0.0
        /// How far they have still to turn.
        var left = 0.0
    }
    /// Where a boot ought to be, and whether that is in the air, 0 to 1.
    struct Place: Sendable {
        var at: SIMD2<Double>
        var up = 0.0
        /// How much of the way there since the last picture is a step of what they do, 0 to 1. The boot goes along with that. The rest is
        /// only one pose turning into another, and no reason for a boot to move.
        var goes = 0.0
        /// Whether that step is one to be heard. Whoever goes down on a knee puts that foot down gently.
        var isHeard = false
    }

    /// The left one and the right one. There are none as long as nobody has said where they are.
    private(set) var all: [Boot] = []
    /// The walk has that one on the ground now: its heel, and the rest of it a moment later.
    ///
    /// - Returns: whether it was in the air, and is heard. The walk goes by its own pose, and there both of them may have stood here all along.
    mutating func hear(_ foot: Int) -> Bool {
        guard let swing = swings[foot], !swing.isHeard else { return false }
        swings[foot]!.isHeard = true
        return true
    }
    private var last: [SIMD2<Double>] = []
    private var swings: [Swing?] = [nil, nil]
    /// Whether what they do has that one in the air.
    private var isUp = [false, false]
    private var step: Step?

    /// One that the walk has in the air.
    private struct Swing {
        /// How far it is from where it is going, to the left, ahead and up, and how fast that changes.
        var off: SIMD3<Double>, speed: SIMD3<Double>
        /// How soon it is there: the higher, the sooner.
        let eager: Double
        /// How fast it goes over the ground.
        var rate = SIMD2<Double>.zero
        /// The spot on the ground that it comes down on, once it does.
        var down: SIMD2<Double>?
        var isHeard = false
    }
    /// A step of their own: how much of it is over, where it began and where it ends, and whether it is a wide one, 0 to 1.
    private struct Step {
        let foot: Int
        var gone = 0.0, from: Boot, goal: Boot, wide = 0.0
        /// Whether it is on the ground by now, and there is nothing more to be heard of it.
        var isDown = false
    }

    /// Whether one of them points somewhere else than the rest of them, too far for whoever is about to stay where they are: a leg that somebody kneels on is wrung
    /// by that. One that is on its way counts as where it was until it is down.
    var isWrung: Bool { all.indices.contains { abs(step?.foot == $0 ? step!.from.way : all[$0].way) > 0.5 } }

    /// So far out from the body a boot turns, and only that far in, before it comes down.
    private static let out = 0.6, into = 0.3
    /// No leg is wrung round farther than that. In a hurry they turn on the balls of their feet.
    private static let most = 0.9
    /// Metres per second. What goes over the ground faster than that does not come down on it.
    private static let slow = 0.5
    /// How soon a boot in the air is where it is going, and how hard anybody pulls it there at most, in metres per second, every second.
    private static let eager = 16.0, hard = 75.0

    /// One picture.
    ///
    /// - Parameters:
    ///   - isBusy: whether they do something, and neither stand nor walk. While they are at it nobody lifts a boot only to turn it.
    /// - Returns: how many of them came down, and nobody has heard them yet.
    mutating func go(_ move: Move, to places: [Place], isBusy: Bool = false, on seconds: Double) -> Int {
        guard all.count == places.count, seconds > 0 else {
            if all.isEmpty { (all, last) = (places.map { Boot(at: $0.at) }, places.map(\.at)) }
            return 0
        }
        var down = 0
        let isResting = !isBusy && abs(move.left) < 0.1 && abs(move.turned) < 0.3 * seconds && simd_length(move.by) < 0.1 * seconds
        for (i, place) in places.enumerated() {
            if step?.foot != i, place.up > 0.5, !isBusy, swings[i] == nil || swings[i]!.down != nil { lift(i, to: place, move, seconds) }
            if let was = swings[i] {
                swing(i, to: place, move, seconds)
                if swings[i] == nil, !was.isHeard { down += 1 }
            } else {
                if isUp[i], place.up < 0.1 { down += 1 }
                isUp[i] = place.isHeard && (place.up > 0.5 || isUp[i] && place.up >= 0.1)
                // On the ground it stays where it is.
                var off = move.still(all[i].at) - place.at + (place.at - last[i]) * place.goes
                let far = simd_length(off)
                // The last little bit nobody sees.
                if isResting, far < 0.04 { off *= max(far - 0.015 * seconds, 0) / max(far, 1e-9) }
                // The last two millimetres of coming down take a moment too: at the knee that is nearly two centimetres.
                let lift = all[i].lift * exp(-14 * seconds)
                all[i] = Boot(at: place.at + off, way: min(max(all[i].way - move.turned, -Self.most), Self.most),
                              lift: lift > 1e-4 ? lift : 0)
            }
        }
        defer { last = places.map(\.at) }
        if var now = step {
            (now.from.at, now.from.way, now.goal.at, now.goal.way) = (move.still(now.from.at), now.from.way - move.turned, move.still(now.goal.at), now.goal.way - move.turned)
            step = now
        } else if swings.allSatisfy({ $0 == nil }) {
            step = needed(move, places, isBusy, isResting, seconds)
        }
        if step != nil, goOn(move, places, isBusy, seconds) { down += 1 }
        return down
    }

    // MARK: - Lifted by the walk

    /// Off the ground, at the speed that it has.
    private mutating func lift(_ i: Int, to place: Place, _ move: Move, _ seconds: Double) {
        let was = swings[i], rate = was?.rate ?? .zero
        let speed = (move.still(all[i].at) - all[i].at - place.at + last[i]) / seconds + rate
        let off = all[i].at - last[i]
        swings[i] = Swing(off: SIMD3(off, all[i].lift), speed: SIMD3(speed, was?.speed.z ?? 0), eager: min((Self.hard / max(simd_length(off), 1e-6)).squareRoot(), Self.eager), rate: rate)
    }

    /// In the air it goes where the walk has it, and is there by the time it comes down.
    private mutating func swing(_ i: Int, to place: Place, _ move: Move, _ seconds: Double) {
        var swing = swings[i]!
        let isLow = place.up < 0.3, isSlow = simd_length(swing.rate) < Self.slow
        if swing.down == nil, isLow, isSlow {
            // It comes down on the spot where it is by the time that it has stopped.
            swing.down = all[i].at + swing.rate / swing.eager
            (swing.off, swing.speed) = (SIMD3(-swing.rate / swing.eager, swing.off.z), SIMD3(swing.rate, swing.speed.z))
        }
        swing.down = swing.down.map(move.still)
        // When they stop, the walk has it on the ground too soon.
        let up = SIMD3(0, 0, isLow && !isSlow && swing.down == nil ? 0.35 : 0), fade = exp(-swing.eager * seconds)
        let push = swing.speed + swing.eager * (swing.off - up)
        swing.off = up + (swing.off - up + push * seconds) * fade
        swing.speed = (swing.speed - swing.eager * push * seconds) * fade
        let at = (swing.down ?? place.at) + SIMD2(swing.off.x, swing.off.y)
        swing.rate = (at - move.still(all[i].at)) / seconds
        all[i] = Boot(at: at, way: swing.down == nil ? all[i].way * fade : all[i].way - move.turned, lift: max(swing.off.z, 0))
        swings[i] = swing.down != nil && all[i].lift < 0.02 && simd_length(swing.rate) < 0.05 ? nil : swing
    }

    // MARK: - A step of their own

    /// Which way a boot is to point when it comes down: ahead of the body, by what that has still to turn.
    private static func way(_ foot: Int, _ left: Double) -> Double { foot == 0 ? min(max(left, -into), out) : min(max(left, -out), into) }

    /// The boot that is farthest from where it ought to be, if that is far enough.
    private func needed(_ move: Move, _ places: [Place], _ isBusy: Bool, _ isResting: Bool, _ seconds: Double) -> Step? {
        let loose = 1 + 3 * simd_smoothstep(0.2, 0.9, simd_length(move.by) / seconds)
        let needs = places.indices.map { i -> Double in
            let to = Self.way(i, move.left), far = simd_distance(all[i].at, isBusy ? places[i].at : Self.turned(places[i].at, by: to)), round = abs(to - all[i].way)
            // Once they stand it is worth it for a little. As long as they turn it is not, and a walk is going to lift it anyhow.
            return max(far / (isResting || isBusy ? 0.04 : 0.12 * loose), isBusy ? 0 : round / (isResting ? 0.06 : 0.2 * loose))
        }
        guard let most = needs.max(), most > 1, let foot = needs.firstIndex(of: most) else { return nil }
        return Step(foot: foot, from: all[foot], goal: all[foot])
    }

    /// One picture of it.
    ///
    /// - Returns: whether it is down and heard. One that only puts a boot right makes no noise.
    private mutating func goOn(_ move: Move, _ places: [Place], _ isBusy: Bool, _ seconds: Double) -> Bool {
        var now = step!
        let foot = now.foot, speed = move.turned / seconds
        // The faster they turn, or are going to, the shorter it takes.
        let long = max(0.5 - 0.06 * max(abs(speed), min(3 * abs(move.left), 4.4)) - 0.08 * simd_length(move.by) / seconds, 0.15)
        now.gone = min(now.gone + seconds / long, 1)
        now.from.lift *= exp(-14 * seconds)
        // **It comes down on a spot on the ground, and the body goes on until then.** Headed for where the body has it now, it came down going as fast as that turns.
        if now.gone < 0.75 || isBusy {
            let soon = min(max(speed * (1 - now.gone) * long, min(move.left, 0)), max(move.left, 0)), way = isBusy ? all[foot].way : soon + Self.way(foot, move.left - soon)
            now.goal = Boot(at: isBusy ? places[foot].at : Self.turned(places[foot].at, by: way), way: way)
        }
        now.wide = max(now.wide, min(max(simd_distance(now.from.at, now.goal.at) / 0.3, abs(now.goal.way - now.from.way) / 0.6), 1))
        // Off the ground first, and then over there. A leg that is all but straight makes centimetres at the knee of millimetres at the foot, so that begins very gently.
        let part = simd_smoothstep(0.1, 0.92, now.gone), round = sin(.pi * now.gone), high = round * round * round * round
        // Nobody lifts a boot as high for a step that is over in a moment: it went up and down like a hammer, and the knee with it.
        let quick = min(long / 0.4, 1)
        all[foot] = Boot(at: simd_mix(now.from.at, now.goal.at, SIMD2(repeating: part)), way: now.from.way + (now.goal.way - now.from.way) * part,
                         lift: high * (0.3 + 0.7 * now.wide) * quick + now.from.lift)
        // For the last tenth of it, it is on the ground already. If they are off by then and the walk has that one in the air, it is not, and it is heard when it
        // does come down: see `lift`.
        let isNews = !now.isDown && now.gone >= 0.88 && places[foot].up <= 0.5
        now.isDown = now.isDown || isNews
        step = now.gone < 1 ? now : nil
        return isNews && now.wide > 0.3
    }

    /// The same spot after a turn to the left.
    fileprivate static func turned(_ spot: SIMD2<Double>, by angle: Double) -> SIMD2<Double> {
        let (sine, cosine) = (sin(angle), cos(angle))
        return SIMD2(spot.x * cosine + spot.y * sine, spot.y * cosine - spot.x * sine)
    }
}

private extension Boots.Move {
    /// Where something is now, as seen from the body, that was there and has not moved.
    func still(_ spot: SIMD2<Double>) -> SIMD2<Double> { Boots.turned(spot, by: -turned) - by }
}
