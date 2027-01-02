import Foundation
import simd

/// What goes on at the other end of the cord, from when the float has come down until there is nothing in the water any more: who comes to it, whether they pull in time,
/// and how they get it out.
struct Angling: Sendable {
    enum Stage: Sendable, Equatable {
        /// Nobody has seen it yet, and nobody will for so many seconds more.
        case waits(Double)
        /// One is on its way to it, for so many seconds by now.
        case comes(Double)
        /// It tries it, and will so many times more. The next time is in so many seconds.
        case nibbles(Int, next: Double)
        /// It has taken it and swims off with it, for so many seconds by now.
        case under(Double)
        case fights(Fight)
        case isOut
    }
    enum Event: Sendable { case nibbles, goesUnder, isLate, dashes, tears, slips, lands }

    private(set) var stage = Stage.waits(0)
    /// Where the float came down, where whoever has thrown it stands, and where it is now.
    let spot: SIMD2<Double>, stands: SIMD2<Double>
    private(set) var float: SIMD2<Double>
    /// How far something holds it under, in metres.
    private(set) var dip = 0.0
    /// The one that has to do with it just now, or that they have caught.
    private(set) var fish: Int?
    private var random: SeededRandom, isNew = true
    /// For how many seconds one has tried it this time, how far it goes under with that, and which way it goes once it is taken.
    private var tries: Double?, much = 0.0, way = SIMD2<Double>.zero

    init(at spot: SIMD2<Double>, from stands: SIMD2<Double>, seed: UInt64) {
        (self.spot, self.stands, float, random) = (spot, stands, spot, SeededRandom(seed: 0xF107 &+ seed &* 7_919))
        for _ in 0..<8 { _ = random.next() }
    }

    private mutating func between(_ range: ClosedRange<Double>) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * random.nextDouble() }

    /// - Parameter isPulling: whether they pull at it. That is for when one is on the hook.
    /// - Returns: what has happened since the last step.
    mutating func step(_ seconds: Double, isPulling: Bool, _ shoals: inout Shoals, on shore: Shore) -> [Event] {
        if isNew {
            isNew = false
            // Those right beside it make room for it first, and are there all the same.
            stage = .waits(between(shoals.curious(about: spot) == nil ? AnglingRules.lonely : AnglingRules.wait))
            shoals.startle(at: spot, on: shore)
        }
        var events: [Event] = []
        switch stage {
        case .isOut: break
        case .waits(let left):
            stage = .waits(left - seconds)
            guard left <= seconds else { break }
            fish = shoals.curious(about: spot) ?? shoals.stray(to: spot, on: shore)
            guard let fish else { stage = .waits(AnglingRules.again.upperBound); break }
            shoals.lure(fish, to: spot, under: AnglingRules.hook)
            stage = .comes(0)
        case .comes(let long):
            stage = .comes(long + seconds)
            guard let fish else { break }
            // Something has frightened it on its way, or it has not got there.
            guard case .comes = shoals.all[fish].doing, long < AnglingRules.overdue else { begin(again: &shoals, shore); break }
            guard shoals.isThere(fish) else { break }
            let isBold = random.nextDouble() < AnglingRules.bold
            stage = .nibbles(isBold ? 0 : AnglingRules.nibbles.lowerBound + Int(random.nextDouble() * Double(AnglingRules.nibbles.count)) % AnglingRules.nibbles.count, next: between(0.3...0.7))
        case .nibbles(let more, let next):
            guard let fish, case .comes = shoals.all[fish].doing else { begin(again: &shoals, shore); break }
            stage = .nibbles(more, next: next - seconds)
            guard next <= seconds else { break }
            if more > 0 {
                (tries, much) = (0, between(AnglingRules.tried))
                stage = .nibbles(more - 1, next: between(AnglingRules.between))
                events.append(.nibbles)
            } else {
                let off = simd_normalize(spot - stands), turn = between(-0.9...0.9)
                (stage, tries) = (.under(0), nil)
                way = SIMD2(off.x * cos(turn) + off.y * sin(turn), off.y * cos(turn) - off.x * sin(turn))
                events.append(.goesUnder)
            }
        case .under(let long):
            guard let fish, long < AnglingRules.bite else {
                if let fish { shoals.lose(fish, from: stands, on: shore) }
                (stage, self.fish) = (.waits(between(AnglingRules.again)), nil)
                events.append(.isLate)
                break
            }
            stage = .under(long + seconds)
            let there = spot + way * (0.42 * (1 - exp(-long * 2.2)))
            shoals.lure(fish, to: there, under: min(AnglingRules.hook + 0.25 * min(long * 2, 1), shore.sea - shore.ground(there) - FishRules.sand))
        case .fights(var fight):
            guard let fish else { break }
            let now = self, event = fight.step(seconds, isPulling: isPulling, &random) { shore.sea - shore.ground(now.place($0, $1)) }
            stage = .fights(fight)
            drag(fish, fight, seconds, &shoals, shore)
            switch event {
            case .tears?, .slips?:
                shoals.lose(fish, from: stands, on: shore)
                (stage, self.fish) = (.isOut, nil)
            case .lands?: stage = .isOut
            default: break
            }
            event.map { events.append($0) }
        }
        swing(seconds, shoals)
        return events
    }

    /// Whoever it was is off. The next one comes after a while.
    private mutating func begin(again shoals: inout Shoals, _ shore: Shore) {
        fish.map { shoals.forget($0, on: shore) }
        (fish, tries) = (nil, nil)
        stage = .waits(between(AnglingRules.again))
    }

    /// They pull it up.
    /// - Returns: whether one is on the hook now. If not, the float is out of the water, and whoever was right there is off.
    mutating func strike(_ shoals: inout Shoals, on shore: Shore) -> Bool {
        if case .under = stage, let fish {
            let from = shoals.all[fish].place - stands, off = spot - stands
            stage = .fights(Fight(far: simd_length(from), aside: remainder(atan2(from.x, from.y) - atan2(off.x, off.y), 2 * .pi)))
            shoals.pull(fish, to: shoals.all[fish].place, under: shoals.all[fish].under, heading: shoals.all[fish].heading, pitch: 0, speed: 1, 1)
            return true
        }
        if case .fights = stage { return true }
        if let fish {
            if simd_distance(shoals.all[fish].place, spot) < 1.5 { shoals.lose(fish, from: stands, on: shore) } else { shoals.forget(fish, on: shore) }
        }
        (stage, fish, tries) = (.isOut, nil, nil)
        return false
    }

    /// They take it out of the water and go. Whoever had it, or was on its way to it, is rid of it.
    mutating func leave(_ shoals: inout Shoals, on shore: Shore) {
        if let fish, stage != .isOut {
            switch stage {
            case .under, .fights: shoals.lose(fish, from: stands, on: shore)
            default: shoals.forget(fish, on: shore)
            }
        }
        (stage, fish, tries) = (.isOut, nil, nil)
    }

    /// Where something is that is so far from them, and so far round to one side.
    private func place(_ far: Double, _ aside: Double) -> SIMD2<Double> {
        let off = spot - stands, angle = atan2(off.x, off.y) + aside
        return stands + SIMD2(sin(angle), cos(angle)) * far
    }

    /// Where the one is that they pull at. It looks where it is pulled, and while it fights off to the side.
    private func drag(_ fish: Int, _ fight: Fight, _ seconds: Double, _ shoals: inout Shoals, _ shore: Shore) {
        let place = place(fight.far, fight.aside), off = place - stands, angle = atan2(off.x, off.y)
        let one = shoals.all[fish], wanted = angle + .pi - (fight.isDashing ? fight.side * 1.9 : 0.25 * sin(one.beat * 0.5)), turn = remainder(wanted - one.heading, 2 * .pi)
        let deep = shore.sea - shore.ground(place), under = min(fight.isDashing ? 0.34 : 0.16, max(deep - 0.07, 0.02))
        shoals.pull(fish, to: place, under: one.under + min(max(under - one.under, -1.2 * seconds), 1.2 * seconds), heading: one.heading + min(max(turn, -8 * seconds), 8 * seconds),
                    pitch: fight.isDashing ? 0 : 0.2, speed: fight.isDashing ? 2.4 : 0.9, seconds)
    }

    /// The float goes with whatever holds it, and comes up again when nothing does.
    private mutating func swing(_ seconds: Double, _ shoals: Shoals) {
        var (wanted, at) = (0.0, spot), soon = 9.0
        switch stage {
        case .waits, .comes, .isOut: break
        case .nibbles:
            guard let now = tries else { break }
            tries = now + seconds < 0.32 ? now + seconds : nil
            dip = much * pow(sin(.pi * min(now / 0.32, 1)), 2)
            return
        case .under(let long): (wanted, at) = (AnglingRules.taken, spot + way * (0.42 * (1 - exp(-long * 2.2))))
        case .fights:
            guard let fish else { break }
            // As far up the cord from it as it hangs from the float.
            let back = stands - shoals.all[fish].place
            (wanted, at, soon) = (0.05, shoals.all[fish].place + simd_normalize(back) * AnglingRules.hook, 14)
        }
        let part = 1 - exp(-soon * seconds), step = (at - float) * part, most = 1.4 * seconds * (soon > 9 ? 2.4 : 1)
        dip += (wanted - dip) * part
        float += simd_length(step) > most ? step * (most / simd_length(step)) : step
    }
}

/// One that is on the hook, and somebody who pulls at it. It rests and fights by turns. **Whoever pulls while it rests gets it nearer, and whoever pulls while it fights tears
/// the cord.**
struct Fight: Sendable, Equatable {
    /// What somebody is told who does the wrong thing.
    enum Note: String, CaseIterable, Sendable { case letGo, hold }

    /// How far it is from them, and how far round to one side from where the float was, in radians.
    private(set) var far: Double, aside: Double
    private(set) var isDashing = false
    /// Which way it goes then, 1 or -1.
    private(set) var side = 1.0
    /// How near the cord is to tearing, 0 to 1. And how near the hook is to coming out.
    private(set) var strain = 0.0, slack = 0.0
    private let most: Double
    private var left = AnglingRules.stunned, speed = 0.0, wrong = 0.0

    init(far: Double, aside: Double) { (self.far, self.aside, most) = (far, aside, far + 0.45) }

    var note: Note? {
        guard wrong > (isDashing ? AnglingRules.told.fights : AnglingRules.told.rests) else { return nil }
        return isDashing ? .letGo : .hold
    }

    /// - Parameter deep: how deep the water is so far from them, and so far round to one side.
    fileprivate mutating func step(_ seconds: Double, isPulling: Bool, _ random: inout SeededRandom, deep: (_ far: Double, _ aside: Double) -> Double) -> Angling.Event? {
        left -= seconds
        var event: Angling.Event?
        if left <= 0 {
            isDashing.toggle()
            let range = isDashing ? AnglingRules.fight : AnglingRules.rest
            (left, wrong) = (range.lowerBound + (range.upperBound - range.lowerBound) * random.nextDouble(), 0)
            if isDashing {
                event = .dashes
                side = aside > 0.3 ? -1 : aside < -0.3 ? 1 : random.nextDouble() < 0.5 ? -1 : 1
                // Not up the beach.
                if deep(far, aside + side * 0.3) < min(deep(far, aside - side * 0.3), AnglingRules.room) { side = -side }
            }
        }
        // Nobody pulls at once as hard as they can, and no fish is off at once as fast as it can.
        let wanted = isDashing ? (isPulling ? 0 : -AnglingRules.dash) : isPulling ? AnglingRules.pull : -0.05
        speed += min(max(wanted - speed, -7 * seconds), 7 * seconds)
        far = min(far - speed * seconds, most)
        let was = aside
        aside += isDashing ? side * 1.2 / max(far, 1) * seconds : -aside * 0.5 * seconds
        aside = min(max(aside, -0.62), 0.62)
        if isDashing, deep(far, aside) < min(deep(far, was), AnglingRules.room) { aside = was }
        strain = min(max(strain + (isDashing && isPulling ? 1 / AnglingRules.strain : -1.5) * seconds, 0), 1)
        if !isDashing { slack = isPulling ? max(slack - 4 * seconds, 0) : slack + seconds }
        wrong = isDashing == isPulling ? wrong + seconds : 0
        if strain >= 1 { return .tears }
        if slack > AnglingRules.slack { return .slips }
        return far <= AnglingRules.near || !isDashing && deep(far, aside) < AnglingRules.edge ? .lands : event
    }
}
