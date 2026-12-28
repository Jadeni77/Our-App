import Foundation
import simd

/// Which way a deer goes, by what there is round it.
///
/// It looks in every direction, and takes the one that is worth the most to it.
enum DeerWays {
    /// Metres that one sees ahead of it as it runs, and as it walks.
    private static let sight = (running: 14.0, walking: 5.0)

    /// Which way one runs: away, to where there is room, and with the others.
    ///
    /// - Parameters:
    ///   - way: which way it meant to go until now.
    ///   - danger: where whoever is after it is.
    ///   - others: the ones that run with it, and which way each of them means to go.
    ///   - vain: where it has just found out that there is no way.
    /// - Returns: `nil` if there is no way at all.
    static func running(_ me: Deer, meaning way: Double, from danger: SIMD2<Double>, with others: [(place: SIMD2<Double>, way: Double)],
                        past bars: [DeerGround.Bar], not vain: [Double], on ground: DeerGround) -> Double? {
        let off = me.place - danger, far = simd_length(off), away = atan2(off.x, off.y), berth = min(far, 8)
        let theirs = others.reduce(SIMD2<Double>.zero) { $0 + SIMD2(sin($1.way), cos($1.way)) }, along = atan2(theirs.x, theirs.y)
        let together = simd_length(theirs) > 0.1 ? 0.6 : 0
        return best(from: me.heading, or: way, not: vain) { heading in
            let (room, level) = ground.rooms(from: me.place, along: heading, upTo: sight.running, steepest: DeerGround.steepest, past: bars)
            guard room > 0.6 else { return nil }
            // Round in a bow, and not back again a moment later.
            var worth = 1.3 * cos(heading - away) + together * cos(heading - along) + 0.4 * cos(heading - me.heading) + 0.3 * cos(heading - way)
            // Four metres and then a wall is as good as caught. And it runs along a hillside rather than up it.
            worth += (0.9 * room + 0.9 * level) / sight.running - 2.5 * max(1 - room / 4, 0)
            // Past whoever is after it if there is nothing else for it, and then as far from them as it can.
            let ahead = SIMD2(sin(heading), cos(heading)), miss = simd_length(off + ahead * min(max(-simd_dot(off, ahead), 0), room))
            worth -= 2.2 * max(1 - miss / berth, 0)
            for other in others {
                let to = other.place - me.place, near = simd_length(to)
                if near < 2.5, near > 0 { worth -= simd_dot(to / near, ahead) * (1 - near / 2.5) }
            }
            return worth
        }
    }

    /// Which way there is the most room, whoever is there.
    static func out(_ me: Deer, past bars: [DeerGround.Bar], not vain: [Double], on ground: DeerGround) -> Double? {
        best(from: me.heading, or: nil, not: vain) { ground.room(from: me.place, along: $0, upTo: sight.running, steepest: DeerGround.steepest, past: bars) }
    }

    /// Which way one walks that wants to go that way, and has so far to go.
    static func walking(_ me: Deer, toward straight: Double, _ far: Double, past bars: [DeerGround.Bar], not vain: [Double], steepest: Double, on ground: DeerGround) -> Double? {
        let sight = min(far, sight.walking)
        if !isVain(straight, vain), ground.room(from: me.place, along: straight, upTo: sight, steepest: steepest, past: bars) > sight - 0.71 { return straight }
        return best(from: straight, or: nil, not: vain) { heading in
            let room = ground.room(from: me.place, along: heading, upTo: self.sight.walking, steepest: steepest, past: bars)
            return room > 0.6 ? cos(heading - straight) + 0.3 * cos(heading - me.heading) + room * 0.25 : nil
        }
    }

    /// The one that is worth the most of twenty-four headings all round.
    ///
    /// - Parameters:
    ///   - way: the one that it has chosen already. Between two rocks there may be no other, and as it turns there it must not lose it again.
    ///   - worth: `nil` if it leads nowhere.
    private static func best(from first: Double, or way: Double?, not vain: [Double], _ worth: (Double) -> Double?) -> Double? {
        var best: (heading: Double, worth: Double)?
        for heading in (0..<24).map({ first + Double($0) * .pi / 12 }) + [way].compactMap({ $0 }) {
            if !isVain(heading, vain), let found = worth(heading), found > best?.worth ?? -.infinity { best = (heading, found) }
        }
        return best?.heading
    }
    private static func isVain(_ heading: Double, _ vain: [Double]) -> Bool { vain.contains { cos(heading - $0) > 0.98 } }

    // MARK: - Round where somebody lives

    /// Which way leads to somewhere, and how far that is: straight, or in a bow round where somebody lives.
    ///
    /// - Parameter side: which way round, 1 or −1 for one or the other. `nil` for the shorter one.
    /// - Returns: and which way round that is, if it is one.
    static func toward(_ goal: SIMD2<Double>, from at: SIMD2<Double>, round camps: [SIMD2<Double>], _ side: Double?) -> (heading: Double, far: Double, side: Double?) {
        let to = goal - at, straight = simd_length(to), way = straight > 0 ? to / straight : SIMD2(0, 1), reach = DeerGround.shy + 1
        var first: (camp: SIMD2<Double>, ahead: Double)?
        for camp in camps {
            let off = camp - at, ahead = simd_dot(off, way)
            guard ahead > 0, ahead < straight, simd_length(off - way * ahead) < reach, ahead < first?.ahead ?? .infinity else { continue }
            first = (camp, ahead)
        }
        guard let camp = first?.camp else { return (atan2(way.x, way.y), straight, nil) }
        // Along the line that just touches the ring round it, then along that, and from there straight to the goal.
        let here = at - camp, there = goal - camp, near = max(simd_length(here), reach), end = max(simd_length(there), reach)
        let between = (atan2(there.x, there.y) - atan2(here.x, here.y)).remainder(dividingBy: 2 * .pi), side = side ?? (between < 0 ? -1 : 1)
        let angle = between * side < 0 ? 2 * .pi - abs(between) : abs(between), touches = acos(reach / near)
        let far = (near * near - reach * reach).squareRoot() + (end * end - reach * reach).squareRoot() + reach * max(angle - touches - acos(reach / end), 0)
        // From the middle of the ring it is that much round to where the line touches it.
        let spot = atan2(here.x, here.y) + side * max(touches, 0.05), on = camp + SIMD2(sin(spot), cos(spot)) * reach, line = on - at
        return (atan2(line.x, line.y), far, side)
    }
}
