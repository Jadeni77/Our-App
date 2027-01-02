import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody who puts up a rack or takes one apart, and who puts things into one or takes them out of it: the clocks that all of that goes by, and their hands, picture by picture.
///
/// What there is to be seen of the rack meanwhile is in `RacksTests`.
@MainActor @Suite struct RackingTests {
    private static let price = RackRules.price

    // MARK: - Putting one up

    /// **Every part of it is put there once,** by somebody in front of it as by somebody behind it, and together that is what one costs.
    @Test func everyPartIsPutThereOnce() {
        let all = Racking.steps.map(\.what), parts = (0..<4).map(Racking.Piece.foot) + (0..<7).map(Racking.Piece.pole) + (0..<Racking.handfuls).map(Racking.Piece.twigs)
        for steps in [all, all.map(Racking.behind)] { #expect(steps.count == parts.count && parts.allSatisfy(steps.contains)) }
        #expect(all.map(Racking.behind).map(Racking.behind) == all)
        #expect(Racking.laid(by: 0) == .none && Racking.laid(by: Racking.seconds) == Self.price)
    }

    /// To somebody behind it each part is the one that is there for somebody in front of it, when the whole thing is turned round.
    @Test func behindItEverythingIsOnTheOtherSide() {
        let turned = simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0))
        for (n, pole) in RackKit.poles.enumerated() {
            let middle = turned.act((pole.from + pole.to) / 2), other = RackKit.poles.map { simd_distance(($0.from + $0.to) / 2, middle) }
            #expect(Racking.behind(.pole(n)) == .pole(other.indices.min { other[$0] < other[$1] }!))
        }
        // And each handful of the twigs is as far out on the one side as that of the other one is on the other.
        func x(_ piece: Racking.Piece) -> Float? { Racking.steps.first { $0.what == piece }?.palm.x }
        for n in 0..<Racking.handfuls { #expect(x(Racking.behind(.twigs(n))) == x(.twigs(n)).map { -$0 }) }
    }

    /// Nothing lies on something that is not there yet: the poles stand on their stones, the one at the top lies on the legs, and the twigs lie on the two in the middle.
    @Test func nothingHangsInTheAir() {
        func at(_ isIt: (Racking.Piece) -> Bool) -> (first: Double, last: Double) { let all = Racking.steps.filter { isIt($0.what) }.map(\.at); return (all.min()!, all.max()!) }
        let stones = at { if case .foot = $0 { true } else { false } }, legs = at { if case .pole(0..<4) = $0 { true } else { false } }
        let top = at { $0 == .pole(4) }, bars = at { [.pole(5), .pole(6)].contains($0) }, twigs = at { if case .twigs = $0 { true } else { false } }
        #expect(stones.last < legs.first && legs.last < top.first && legs.last < bars.first && bars.last < twigs.first)
        #expect(twigs.last + Racking.fall + Racking.apart * 6 <= Racking.seconds + 1e-9, "and when they are done all of it is there")
        // What there is to hear of it comes when something lands.
        #expect(Racking.noises.allSatisfy { noise in Racking.steps.contains { (-1e-9...0.06).contains(noise.at - $0.at - Racking.fall) } && noise.at <= Racking.seconds })
        #expect(Racking.noises.filter { $0.what == .clack }.count == 4)
    }

    /// **What is on their back and what stands there is always the same together,** whether they put it up, or take it apart and get some of it back.
    @Test func whatTheyPutThereIsOffTheirBack() {
        let rack = Rack(id: UUID(), place: Rack.Place(x: 0, z: 0, yaw: 0), holds: .none), there = SIMD2(0.0, 1)
        var up = Errand.raising(rack, from: there, for: Self.price), down = Errand.clearing(rack, from: there, for: Stock(stone: 4))
        #expect(up.missing == .none - Self.price && down.missing == Stock(stone: 4), "nobody has touched it")
        for now in stride(from: 0.02, through: Racking.seconds, by: 0.05) {
            _ = (up.go(on: now / Racking.seconds), down.go(on: now / Racking.seconds))
            // By the book they have paid for it already, and have got back what they get of it.
            let back = Stock.none - up.missing, again = Stock(stone: 4) - down.missing
            #expect(back + Racking.laid(by: now) == Self.price, "\(back) on their back at \(now)")
            #expect(again.stone + Racking.laid(by: Racking.seconds - now).stone == 4 && again.wood == 0, "\(again) on their back at \(now)")
        }
    }

    // MARK: - Putting things into one, and taking them out

    private static let loads = [Stock(wood: 1), Stock(wood: 8, stone: 8, meat: 8, fish: 8, root: 8), Stock(wood: 3, root: 2), Stock(stone: 1, meat: 5), Stock(meat: 1), Stock(wood: 2, fish: 3)]

    /// **Nothing is in two places, and nothing is in none:** each of them is on their back, in their hand, on its way, or in the rack.
    @Test(arguments: [true, false]) func everyOneOfThemIsSomewhere(isIn: Bool) {
        for load in Self.loads {
            let stowing = Stowing(load, isIn: isIn)
            for now in stride(from: -0.1, through: stowing.seconds + 0.01, by: 0.01) {
                let back = load - stowing.isOffTheirBack(at: now), done = stowing.done(at: now), landed = stowing.done(at: now - Stowing.fall), hands = [0, 1].map { stowing.inHand($0, at: now) }
                for supply in Supply.allCases {
                    let held = hands.compactMap { $0 }.filter { $0.supply == supply }.map(\.many).reduce(0, +)
                    let other = isIn ? done[supply] : load[supply] - done[supply] + (done[supply] - landed[supply])
                    // When a hand has got to their back with the last of them, all of those are there.
                    #expect(back[supply] + held + other == load[supply], "\(supply) of \(load) at \(now): \(back[supply]) on their back, \(held) in their hand, \(other) in the rack or on the way")
                }
            }
            let off = stowing.isOffTheirBack(at: stowing.seconds), left = isIn ? load : .none
            #expect(stowing.done(at: stowing.seconds) == load && off == left && hands(stowing) == 0)
        }
        func hands(_ stowing: Stowing) -> Int { [0, 1].compactMap { stowing.inHand($0, at: stowing.seconds) }.count }
    }

    /// The right hand has the sticks, over the shoulder, and the left one everything that goes into the sack. Neither of them is asked to be in two places.
    @Test func eachHandDoesOneThingAfterTheOther() {
        for stowing in Self.loads.flatMap({ load in [true, false].map { Stowing(load, isIn: $0) } }) {
            #expect(stowing.trips.allSatisfy { ($0.hand == 0) == ($0.supply == .wood) })
            for hand in 0...1 {
                let times = stowing.trips.filter { $0.hand == hand }.flatMap { stowing.isIn ? [$0.pack, $0.from, $0.to] : [$0.from, $0.to, $0.pack] }
                #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 } && (times.last ?? 0) <= stowing.seconds + 1e-9, "\(times)")
            }
            #expect(stowing.noises.allSatisfy { $0.at > 0 && $0.at < stowing.seconds + Stowing.fall } && !stowing.noises.isEmpty)
        }
    }

    /// **Whoever wants one more while their hand is still there gets it with the rest.** After that they have to go there again, and for something else as well.
    @Test func oneMoreIsTakenWithTheRest() throws {
        let one = Stowing(Stock(meat: 1), isIn: false), from = try #require(one.trips.first).from
        let (three, two) = (Stowing(Stock(meat: 3), isIn: false), Stowing(Stock(meat: 2), isIn: false))
        #expect(one.and(Stock(meat: 2), at: -.infinity) == three && one.and(Stock(meat: 1), at: from) == two)
        #expect(one.and(Stock(meat: 1), at: from + Stowing.apart) == nil && one.and(Stock(root: 1), at: 0) == nil)
        #expect(Stowing(Stock(meat: 1), isIn: true).and(Stock(meat: 1), at: 0) == nil)
        #expect(Stowing(Stock(meat: 1), isIn: false, isBehind: true).and(Stock(meat: 2), at: 0) == Stowing(Stock(meat: 3), isIn: false, isBehind: true), "who stands behind it stays there")
        // What has left the rack by then has left it in both of them.
        let more = try #require(Stowing(Stock(stone: 2), isIn: false).and(Stock(stone: 3), at: from + 0.02))
        for now in stride(from: 0, through: from + 0.02, by: 0.01) { #expect(more.done(at: now) == Stowing(Stock(stone: 2), isIn: false).done(at: now)) }
    }

    /// So it is for whoever is asked: one more out of the same rack is on the way to it already. Whatever is to go in, or is in another one, is not.
    @Test func whatGoesInIsNotTakenOut() {
        let rack = Rack(id: UUID(), place: Rack.Place(x: 20, z: 30, yaw: 0), holds: Stock(meat: 6)), other = Rack(id: UUID(), place: rack.place, holds: rack.holds), here = SIMD2(20.0, 31.5)
        func asked(_ isIn: Bool, _ rack: Rack) -> Errand { .stowing(.one(.meat), isIn: isIn, at: rack, from: here) }
        for isIn in [true, false] {
            for next in [asked(true, rack), asked(false, rack), asked(false, other)] {
                var errand = asked(isIn, rack)
                let isWithTheRest = errand.take(next), isOneMore = !isIn && next.rack?.rack.id == rack.id && next.inRack == .one(.meat)
                #expect(isWithTheRest == isOneMore)
                #expect(errand.inRack == (isIn ? .none - .one(.meat) : isOneMore ? Stock(meat: 2) : .one(.meat)), "\(errand.inRack)")
            }
        }
    }

    /// **What they have on their back is there until a hand has been there for it,** and not before, whichever way it goes. It is written down as soon as they are asked.
    @Test(arguments: [true, false]) func theirBackIsNotEmptyAtOnce(isIn: Bool) throws {
        let all = Stock(wood: 3, meat: 2), rack = Rack(id: UUID(), place: Rack.Place(x: 20, z: 30, yaw: 0), holds: all)
        var errand = Errand.stowing(all, isIn: isIn, at: rack, from: SIMD2(20, 31.5))
        guard case .stows(let stowing)? = errand.rack?.what else { return #expect(Bool(false), "they do nothing there") }
        #expect(errand.missing == (isIn ? .none - all : all))
        for time in stride(from: 0, through: stowing.seconds, by: 0.05) {
            _ = errand.go(on: time / stowing.seconds)
            for trip in stowing.trips where abs(time - trip.pack) > 0.01 {
                #expect(errand.missing[trip.supply] == (time > trip.pack ? 0 : isIn ? -trip.many : trip.many), "\(trip.supply) at \(time)")
            }
        }
    }

    /// From behind it each hand stays on its own side all the same, and goes as far toward the middle as it can: what it is there for lies on the other one.
    @Test func neitherArmCrossesTheOther() {
        for isBehind in [true, false] {
            let stowing = Stowing(Self.loads[1], isIn: true, isBehind: isBehind)
            #expect(Supply.allCases.allSatisfy { (stowing.palm(for: $0).x > 0.05) == ($0 == .wood) })
        }
        let (front, behind) = (Stowing(Self.loads[1], isIn: true), Stowing(Self.loads[1], isIn: true, isBehind: true))
        #expect([Supply.wood, .meat, .root].allSatisfy { abs(behind.palm(for: $0).x) < abs(front.palm(for: $0).x) - 0.05 })
        #expect(Racking.steps.allSatisfy { ($0.palm.x > 0) == ($0.hand != 1) })
    }

    // MARK: - Their hands

    /// Everything that they do at one. They put in all that they have, and take out one kind of it.
    private static let acts: [(name: String, act: Person.Act, seconds: Double)] = {
        let stowed: [(name: String, stock: Stock, isIn: Bool, isBehind: Bool)] = [
            ("all in", loads[1], true, false), ("some in from behind", loads[2], true, true), ("a stick out", loads[0], false, false), ("sticks out from behind", Stock(wood: 8), false, true),
            ("stones out", Stock(stone: 8), false, false), ("meat out from behind", Stock(meat: 5), false, true), ("a root out", Stock(root: 1), false, false)]
        return [("up", .putUp, Racking.seconds), ("apart", .takeApart, Racking.seconds)] + stowed.map {
            let stowing = Stowing($0.stock, isIn: $0.isIn, isBehind: $0.isBehind)
            return ($0.name, .stow(stowing), stowing.seconds)
        }
    }()
    private func at(_ time: Double, _ looks: [Handy.Look]) throws -> Handy.Look { try #require(looks.first { $0.time > time - 1e-3 }) }
    /// How far that hand is from there then. Its own side of the rack is theirs.
    private func off(_ hand: Int, _ palm: SIMD3<Float>, _ look: Handy.Look) -> Float { simd_distance(look.palms[hand], simd_make_float3(Handy.rack * SIMD4(palm, 1))) }

    /// **A hand is where something is at the moment in which that leaves it, or comes into it.** And whoever gets something from their back has been there.
    @Test(arguments: Person.Who.allCases) func theirHandsAreWhereItIs(_ who: Person.Who) throws {
        let somebody = try Handy(who)
        for (name, act, seconds) in Self.acts {
            let looks = try somebody.go(act, seconds: seconds + 0.3)
            var far: [String] = []
            func look(_ hand: Int, _ palm: SIMD3<Float>, _ time: Double) throws {
                let off = off(hand, palm, try at(time, looks))
                if off > 0.04 { far.append("hand \(hand) is \(off) m off at \(time)") }
            }
            switch act {
            case .stow(let stowing):
                for trip in stowing.trips {
                    for time in [trip.from, trip.to] { try look(trip.hand, stowing.palm(for: trip.supply), time) }
                    let there = try at(trip.pack, looks), hip = there.joints.places[somebody.bone("Pelvis")], palm = there.palms[trip.hand]
                    #expect(palm.z < hip.z + 0.05 && (trip.hand == 0 ? palm.y > hip.y + 0.4 : abs(palm.y - hip.y) < 0.35), "\(who), \(name): the \(trip.supply) is at \(palm - hip)")
                }
            default:
                for step in Racking.steps {
                    let time = act == .putUp ? step.at : Racking.seconds - step.at
                    for hand in step.hand.map({ [$0] }) ?? [0, 1] { try look(hand, step.hand == nil && hand == 1 ? step.palm * SIMD3(-1, 1, 1) : step.palm, time) }
                }
            }
            #expect(far.isEmpty, "\(who), \(name): \(far)")
        }
    }

    /// **They move like somebody who has done it before:** no hand jumps or gives a start, no elbow bends the wrong way, their feet stay where they are, neither hand goes through
    /// the other, and afterwards they stand there as if nothing had been.
    @Test(arguments: Person.Who.allCases) func theyMoveLikePeople(_ who: Person.Who) throws {
        for (what, act, seconds) in Self.acts {
            let somebody = try Handy(who), plain = try Handy(who), looks = try somebody.go(act, seconds: seconds + 2.4), name = "\(who), \(what)"
            plain.stand()
            for _ in looks { plain.step() }
            // The right one goes over the shoulder: see `HandsTests.noHandJumps`.
            for (joint, hard) in [("R Hand", 0.05), ("L Hand", 0.03), ("R Forearm", 0.06), ("L Forearm", 0.03), ("Pelvis", 0.0036), ("Head", 0.0085)] as [(String, Float)] {
                let places = looks.map { $0.joints.places[somebody.bone(joint)] }, steps = zip(places, places.dropFirst()).map { $1 - $0 }, jerks = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
                let fast = steps.map { simd_length($0) }.max()!, worst = jerks.indices.max { jerks[$0] < jerks[$1] }!
                #expect(fast < 0.12 && jerks[worst] < hard, "\(name): the \(joint) goes \(fast) m in a picture, and jerks by \(jerks[worst]) after \(looks[worst].time) s")
            }
            var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
            for look in looks {
                for side in ["R", "L"] {
                    let turn = look.joints.turns[somebody.bone(side + " UpperArm")].inverse * look.joints.turns[somebody.bone(side + " Forearm")], angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                    aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                    bent = (min(bent.least, angle), max(bent.most, angle))
                }
            }
            #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.7, "\(name): an elbow bends by \(bent), and \(aside) aside")
            let feet = ["R Foot", "L Foot", "R Toe0", "L Toe0"].map(somebody.bone), slid = zip(looks, plain.looks).map { look, usual in feet.map { simd_distance(look.joints.places[$0], usual.joints.places[$0]) }.max()! }.max()!
            #expect(slid < 0.02, "\(name): a foot is \(slid) m from where it stands")
            let near = looks.map { simd_distance($0.palms[0], $0.palms[1]) }.min()!
            #expect(near > 0.12, "\(name): their palms are \(near) m from each other")
            let apart = zip(looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
            #expect(apart < 0.002 && somebody.person.hands?.isAtWork == false && somebody.person.isBusy == false, "\(name): \(apart) m afterwards")
        }
    }

    /// **Between two things they bring their hand back toward themselves,** as if each of them came from their back. It would go through what stands there already otherwise.
    @Test(arguments: Person.Who.allCases) func theyComeBackForTheNextOne(_ who: Person.Who) throws {
        let looks = try Handy(who).go(.putUp, seconds: Racking.seconds), own = Handy.rack.inverse
        for hand in 0...1 {
            func near(_ look: Handy.Look) -> Float { (own * SIMD4(look.palms[hand], 1)).z }
            let steps = Racking.steps.filter { ($0.hand ?? hand) == hand }
            for (one, next) in zip(steps, steps.dropFirst()) {
                let there = max(near(try at(one.at, looks)), near(try at(next.at, looks))), back = looks.filter { $0.time > one.at && $0.time < next.at }.map(near).max() ?? 0
                #expect(back > there + 0.02, "\(who), hand \(hand), from \(one.what) to \(next.what): \(back - there) m nearer")
            }
        }
    }

    /// **Their hand stays there for one more,** and for all of those: see `Stowing.and`. It would be back at the sack before they are in it.
    @Test(arguments: Person.Who.allCases) func theirHandWaitsForOneMore(_ who: Person.Who) throws {
        let somebody = try Handy(who), one = Stowing(Stock(meat: 1), isIn: false), all = try #require(one.and(Stock(meat: 4), at: 0.2)), act = Person.Act.stow(one), last = all.trips[0].to
        somebody.person.perform(act)
        for _ in 0..<300 where (somebody.looks.last?.time ?? -1) < 0.2 { somebody.step(aim: somebody.there(for: act).aim) }
        somebody.person.goOn(with: all)
        for _ in 0..<300 where (somebody.looks.last?.time ?? 9) < last { somebody.step() }
        let off = off(1, all.palm(for: .meat), try #require(somebody.looks.last))
        #expect(off < 0.04, "\(who): \(off) m")
    }

    /// They bend down for the stones, and not for what is as high as a table.
    @Test(arguments: Person.Who.allCases) func theyBendOnlyForWhatLiesLow(_ who: Person.Who) throws {
        let somebody = try Handy(who), looks = try somebody.go(.putUp, seconds: Racking.seconds)
        func lean(_ time: Double) throws -> Float { let look = try at(time, looks); return look.joints.places[somebody.bone("Neck")].z - look.joints.places[somebody.bone("Pelvis")].z }
        let low = try lean(0.9), high = try lean(2.0), table = try lean(4.1)
        #expect(low > 0.3 && high < 0.15, "\(low), \(high)")
        #expect(table < 0.28 && table > high, "\(table)")
    }

    /// Whoever walks off in the middle of it lets go of it, and their arms swing as they always do.
    @Test(arguments: Person.Who.allCases) func whoWalksOffLetsGoOfIt(_ who: Person.Who) throws {
        let somebody = try Handy(who), names = ["R Hand", "L Hand", "R Forearm", "L Forearm"], joints = names.map(somebody.bone)
        for (i, (what, act, seconds)) in Self.acts.enumerated() {
            for part in [0.12, 0.45, 0.8] {
                somebody.stand()
                somebody.person.perform(act)
                for _ in 0..<Int(seconds * (part + Double(i) * 0.03) / Handy.frame) { somebody.step(aim: somebody.there(for: act).aim) }
                somebody.person.leave()
                var speed = 0.0
                for _ in 0..<80 {
                    speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                    somebody.step(at: speed)
                }
                for (joint, name) in zip(joints, names) {
                    let places = somebody.looks.map { $0.joints.places[joint] }, steps = zip(places, places.dropFirst()).map { $1 - $0 }
                    let fast = steps.map { simd_length($0) }.max()!, jerk = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }.max()!
                    #expect(fast < 0.16 && jerk < 0.08, "\(who), off after \(part) of \(what): the \(name) goes \(fast) m in a picture, and jerks by \(jerk)")
                }
                #expect(somebody.person.hands?.isAtWork == false)
            }
        }
    }
}
