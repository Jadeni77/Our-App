import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody with a spear on their back, and something to throw it at.
@MainActor private final class Thrower {
    let somebody: Handy
    var person: Person { somebody.person }
    var looks: [Handy.Look] { somebody.looks }
    /// Which way it goes off, up or down by so much.
    let way: SIMD3<Float>, mark: SIMD3<Float>
    private let stock: Stock
    /// In which picture they let go of it.
    private(set) var away: Int?

    init(_ who: Person.Who, up: Float = 0.04, wood: Int = 3, slope: Float = 0) throws {
        somebody = try Handy(who)
        somebody.slope = slope
        (way, stock) = (SIMD3(0, sin(up), cos(up)), Stock(wood: wood, stone: 2))
        mark = SIMD3(0, 1.5, 0) + way * 12
        somebody.harness.show(stock, tools: [.axe, .spear])
        somebody.stand()
    }

    /// One picture. What has left their hand is not on them any more.
    func step(at speed: Double = 0) {
        somebody.step(aim: Hands.Aim(at: mark, along: way), at: speed)
        guard looks.last!.heard.hasThrown else { return }
        away = looks.count - 1
        somebody.harness.show(stock, tools: [.axe])
    }
    func wait(_ seconds: Double) { for _ in 0..<Int((seconds / Handy.frame).rounded()) { step() } }

    /// Until they have it over their shoulder.
    func draw() {
        person.perform(.aim)
        while person.hands?.cast?.isReady != true, looks.count < 600 { step() }
    }

    /// From when they are asked for it until they stand there as before, with or without it.
    @discardableResult func cast(after held: Double = 0.3, rest: Double = 0.5) -> [Handy.Look] {
        draw()
        wait(held)
        person.letGo()
        while person.hands?.isAtWork == true, looks.count < 1500 { step() }
        wait(rest)
        return looks
    }
}

private extension Handy.Look {
    /// What is there of the spear, so far up from the blunt end of it.
    func spear(_ up: Float) -> SIMD3<Float> { simd_make_float3(spear * SIMD4(0, up, 0, 1)) }
    /// How far up it their right palm is, and how far off the middle of it.
    var grip: (up: Float, off: Float) {
        let within = simd_make_float3(spear.inverse * SIMD4(palms[0], 1))
        return (within.y, simd_length(SIMD2(within.x, within.z)))
    }
}

/// How somebody throws their spear, as it is seen.
@MainActor
struct ThrowingTests {
    /// How far it is up or down that they throw it, and what they have on their back.
    private nonisolated static let ways: [(up: Float, wood: Int)] = [(0.04, 3), (0.4, 0), (-0.3, 8)]

    /// **It goes off the way that they aim**, out of a hand that is on its way there, and fast.
    @Test(arguments: Person.Who.allCases, ways) func itGoesOffTheWayTheyAim(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood)
        thrower.cast()
        let away = try #require(thrower.away), last = thrower.looks[away], before = thrower.looks[away - 1]
        let along = simd_normalize(last.spear(Spear.long) - last.spear(0)), speed = (last.palms[0] - before.palms[0]) / Float(Handy.frame)
        #expect(simd_dot(along, thrower.way) > 0.9995, "\(who): it points \(along)")
        let ahead = simd_dot(speed, thrower.way), aside = simd_length(speed - thrower.way * ahead)
        #expect(ahead > 7.5 && aside < ahead * 0.35, "\(who): their hand goes \(ahead) m/s that way, and \(aside) another")
        // As a hand that throws: nothing of it is as fast before that.
        let speeds = zip(thrower.looks[..<away], thrower.looks[1...away]).map { simd_distance($0.palms[0], $1.palms[0]) / Float(Handy.frame) }
        #expect(speeds.max()! == speeds.suffix(3).max()!, "\(who): \(speeds.max()!) m/s in picture \(speeds.firstIndex(of: speeds.max()!)!) of \(away)")
        // From over their shoulder.
        let shoulder = last.joints.places[thrower.somebody.bone("R UpperArm")]
        #expect(last.palms[0].y > shoulder.y + 0.1, "\(who): \(last.palms[0].y - shoulder.y) m over their shoulder")
    }

    /// **It stays on their back until their hand has it, and from then on it is in that hand until it is away.**
    @Test(arguments: Person.Who.allCases) func itIsInTheirHandUntilItIsAway(_ who: Person.Who) throws {
        let thrower = try Thrower(who), chest = thrower.somebody.bone("Spine2")
        /// How it lies there, seen from their chest.
        func hung(_ look: Handy.Look) -> [SIMD3<Float>] { [0, Spear.long].map { look.joints.turns[chest].inverse.act(look.spear($0) - look.joints.places[chest]) } }
        thrower.cast()
        let away = try #require(thrower.away), was = hung(thrower.looks[0]), off = thrower.looks[...away].map { look in zip(hung(look), was).map { simd_distance($0, $1) }.max()! }
        let first = try #require(off.firstIndex { $0 > 0.001 })
        #expect(thrower.looks[first].heard.isAtIt || thrower.looks[first - 1].heard.isAtIt, "they say so when they have it")
        let taken = thrower.looks.filter(\.heard.isAtIt).count, thrown = thrower.looks.filter(\.heard.hasThrown).count
        #expect(taken == 1 && thrown == 1)
        let grips = thrower.looks[(first - 1)...away].map(\.grip), far = grips.map(\.off).max()!, ups = grips.map(\.up)
        #expect(far < 0.015, "\(who): the hand is \(far) m off it")
        #expect(ups.min()! > 0.7 && ups.max()! < 1.0, "\(who): from \(ups.min()!) to \(ups.max()!) m up it")
    }

    /// **It goes past them and not through them**, nor through what they have on their back.
    @Test(arguments: Person.Who.allCases, ways) func itGoesThroughNothing(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood), figure = thrower.person.figure
        thrower.cast()
        let taken = thrower.looks.firstIndex { $0.heard.isAtIt }, away = try #require(thrower.away), first = try #require(taken)
        // Skin and clothes, as the bone has them that they go with the most. The arm that throws it is about it anyway.
        var parts: [(name: String, bone: Int, points: [SIMD3<Float>])] = []
        for name in ["Head", "Neck", "Spine2", "Spine1", "Spine", "Pelvis", "L Clavicle", "R Clavicle", "L UpperArm", "L Forearm", "R UpperArm", "R Thigh", "L Thigh"] {
            let bone = thrower.somebody.bone(name), own = figure.points.indices.filter { i in (0..<4).contains { figure.holds[i][$0] == UInt16(bone) && figure.weights[i][$0] > 0.55 } }
            parts.append((name, bone, stride(from: 0, to: own.count, by: 4).map { simd_make_float3(figure.unposed[bone] * SIMD4(figure.points[own[$0]], 1)) }))
        }
        var skin = (off: Float.infinity, what: ""), axe = skin
        for i in (first + 4)...away {
            let look = thrower.looks[i], (low, high) = (look.spear(0), look.spear(Spear.long))
            for (name, bone, points) in parts {
                let back = look.joints.turns[bone].inverse, a = back.act(low - look.joints.places[bone]), b = back.act(high - look.joints.places[bone])
                for point in points {
                    let off = distance(point, a, b)
                    if off < skin.off { skin = (off, "\(off) m from their \(name) in picture \(i), \(first) to \(away)") }
                }
            }
            for up in stride(from: Float(0), through: Axe.long, by: 0.04) {
                let off = distance(simd_make_float3(look.axe * SIMD4(0, up, 0, 1)), low, high)
                if off < axe.off { axe = (off, "\(off) m from their axe in picture \(i), \(first) to \(away)") }
            }
        }
        // It is almost three centimetres thick, and the handle of an axe as much. On their back it lies in the folds of what they have on, and
        // comes out of those.
        #expect(skin.off > Spear.thick / 2 - 0.006, "\(who), up \(to.up), \(to.wood) sticks: the middle of it is \(skin.what)")
        #expect(axe.off > Spear.thick, "\(who), up \(to.up), \(to.wood) sticks: the middle of it is \(axe.what)")
    }

    /// **Nothing is anywhere else from one picture to the next.** The arm that throws is fast. Everything else begins and ends like something
    /// that weighs something.
    @Test(arguments: Person.Who.allCases, ways) func nothingJumps(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood)
        thrower.cast()
        checkThatNothingJumps(thrower, "\(who), up \(to.up)")
    }

    private func checkThatNothingJumps(_ thrower: Thrower, _ note: String) {
        let names = ["R Hand", "L Hand", "R Forearm", "L Forearm", "Head", "Pelvis"], away = thrower.away ?? -100, count = thrower.away.map { $0 + 1 } ?? thrower.looks.count
        var ways = names.map { name in (name, thrower.looks.map { $0.joints.places[thrower.somebody.bone(name)] }) }
        ways += [("point", thrower.looks[..<count].map { $0.spear(Spear.long) }), ("blunt end", thrower.looks[..<count].map { $0.spear(0) })]
        for (name, at) in ways {
            let steps = zip(at, at.dropFirst()).map { $1 - $0 }, starts = [0] + zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, isBody = ["Head", "Pelvis"].contains(name)
            for isThrow in [false, true] {
                let when = steps.indices.filter { ($0 > away - 20 && $0 < away + 16) == isThrow }
                guard let far = when.max(by: { simd_length(steps[$0]) < simd_length(steps[$1]) }), let start = when.max(by: { starts[$0] < starts[$1] }) else { continue }
                #expect(simd_length(steps[far]) < (isBody ? 0.06 : isThrow ? 0.30 : 0.12), "\(note): the \(name) goes \(simd_length(steps[far])) m in picture \(far), away in \(away)")
                #expect(starts[start] < (isBody ? 0.015 : isThrow ? 0.12 : 0.03), "\(note): the \(name) gives a start of \(starts[start]) m in picture \(start), away in \(away)")
            }
        }
    }

    // MARK: - The rest of them

    /// **The left foot stays where it is, and the right one steps back and comes home again.** Neither slides.
    @Test(arguments: Person.Who.allCases, [0, 0.3, -0.3] as [Float]) func theirFeetDoNotSlide(_ who: Person.Who, rising slope: Float) throws {
        let thrower = try Thrower(who, slope: slope), left = thrower.somebody.bone("L Toe0"), right = thrower.somebody.bone("R Toe0")
        thrower.cast()
        let flat = SIMD3<Float>(1, 0, 1), at = thrower.looks.map { $0.joints.places[left] * flat }, off = at.map { simd_distance($0, at[0]) }.max()!
        #expect(off < 0.02, "\(who), rising \(slope): the left one gets \(off) m away")
        let steps = thrower.looks.map { $0.joints.places[right] * flat }, back = steps.map { simd_distance($0, steps[0]) }
        #expect(back.max()! > 0.5 && back.last! < 0.02, "\(who), rising \(slope): the right one gets \(back.max()!) m away, and is \(back.last!) m off in the end")
    }

    /// **They look where they throw it**, all the time that they aim and until it is away.
    @Test(arguments: Person.Who.allCases, ways) func theyLookWhereTheyThrowIt(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood), head = thrower.somebody.bone("Head")
        thrower.step()
        let still = thrower.looks[0].joints.turns[head].inverse
        thrower.draw()
        let from = thrower.looks.count
        thrower.cast()
        let away = try #require(thrower.away)
        var worst: Float = 0
        for look in thrower.looks[from...away] {
            let face = (look.joints.turns[head] * still).act(SIMD3(0, 0, 1)), way = thrower.mark - look.joints.places[head]
            worst = max(worst, abs(atan2(face.x, face.z) - atan2(way.x, way.z)))
        }
        #expect(worst < 0.2, "\(who), up \(to.up): \(worst) to the side of it")
    }

    /// While they aim they have their other arm out toward it, and their chest half turned: that is how one can tell what they are about.
    @Test(arguments: Person.Who.allCases) func oneCanTellThatTheyAim(_ who: Person.Who) throws {
        let thrower = try Thrower(who)
        thrower.draw()
        let look = thrower.looks.last!, left = thrower.somebody.bone("L UpperArm"), right = thrower.somebody.bone("R UpperArm")
        let arm = look.joints.places[thrower.somebody.bone("L Hand")] - look.joints.places[left], across = look.joints.places[left] - look.joints.places[right]
        #expect(simd_dot(simd_normalize(arm), thrower.way) > 0.85, "\(who): it points \(simd_normalize(arm))")
        let turned = atan2(across.z, across.x)
        #expect(turned > 0.7 && turned < 1.25, "\(who): turned by \(turned)")
        // And the spear is beside their head, and not in front of their face.
        let skull = look.joints.places[thrower.somebody.bone("Head")], aside = skull.x - look.palms[0].x
        #expect(aside > 0.13 && aside < 0.30, "\(who): \(aside) m to the right of it")
    }

    /// An elbow bends the one way, and only so far.
    @Test(arguments: Person.Who.allCases, ways) func anElbowIsAHinge(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood)
        var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
        for look in thrower.cast() {
            for side in ["R", "L"] {
                let turn = look.joints.turns[thrower.somebody.bone(side + " UpperArm")].inverse * look.joints.turns[thrower.somebody.bone(side + " Forearm")]
                let angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                bent = (min(bent.least, angle), max(bent.most, angle))
            }
        }
        #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.65, "\(who): \(aside) aside, \(bent)")
    }

    /// **And a wrist bends no farther than a wrist does**, and no forearm turns farther than from the palm up to the palm down: see `ChoppingTests`.
    /// Whoever was recorded had nothing long in their hand. With that arm, and a spear in it, they would have broken it.
    @Test(arguments: Person.Who.allCases, ways) func noWristIsBroken(_ who: Person.Who, _ to: (up: Float, wood: Int)) throws {
        let thrower = try Thrower(who, up: to.up, wood: to.wood)
        var bent: [String: (Float, Int)] = [:], rolled = bent, after: Float = 0
        let looks = thrower.cast(), away = try #require(thrower.away)
        for (i, look) in looks.enumerated() {
            for (side, out) in [("R", 1), ("L", -1)] as [(String, Float)] {
                let within = look.joints.turns[thrower.somebody.bone(side + " Forearm")].inverse * look.joints.turns[thrower.somebody.bone(side + " Hand")]
                let bend = acos(min(max(within.act(SIMD3(1, 0, 0)).x, -1), 1)), roll = remainder(2 * atan2(within.imag.x, within.real) - out * .pi / 2, 2 * .pi)
                // A hand that has let go of something swings on after it.
                if i > away, i < away + 10 { after = max(after, bend) } else if bend > bent[side]?.0 ?? 0 { bent[side] = (bend, i) }
                if abs(roll) > abs(rolled[side]?.0 ?? 0) { rolled[side] = (roll, i) }
            }
        }
        #expect(bent.values.allSatisfy { $0.0 < 0.95 } && after < 1.1, "\(who), up \(to.up): bent by \(bent), and by \(after) after it is away in \(away)")
        #expect(rolled.values.allSatisfy { abs($0.0) < 1.75 }, "\(who), up \(to.up): turned by \(rolled), away in \(away)")
    }

    // MARK: - When, and whether

    /// Whoever lets go of the button too early puts it back, and it is on their back then as before.
    @Test(arguments: Person.Who.allCases, [0.1, 0.4, 0.7, 0.95]) func tooEarlyItGoesBack(_ who: Person.Who, after seconds: Double) throws {
        let thrower = try Thrower(who), before = thrower.somebody.harness.spear.simdTransform
        thrower.person.perform(.aim)
        thrower.wait(seconds)
        thrower.person.letGo()
        thrower.wait(3)
        #expect(thrower.away == nil && thrower.person.hands?.isAtWork != true && !thrower.person.isBusy)
        let now = thrower.somebody.harness.spear.simdTransform, off = (0..<4).map { simd_length(now[$0] - before[$0]) }.max()!
        #expect(off < 0.002, "\(who): \(off) off")
        checkThatNothingJumps(thrower, "\(who), back after \(seconds) s")
    }

    /// **Drawn back they can still think better of it, and once their arm is on its way they cannot.**
    @Test(arguments: Person.Who.allCases, [false, true]) func theyCanThinkBetterOfIt(_ who: Person.Who, isOnItsWay: Bool) throws {
        let thrower = try Thrower(who)
        thrower.draw()
        thrower.wait(0.2)
        if isOnItsWay {
            thrower.person.letGo()
            while (thrower.person.hands?.cast?.picture ?? 0) < Throwing.late { thrower.step() }
        }
        thrower.person.lower()
        thrower.wait(3)
        #expect((thrower.away != nil) == isOnItsWay && !thrower.person.isBusy)
        checkThatNothingJumps(thrower, "\(who), thought better of it")
    }

    /// Asked for it again while they put it back, they go on from there.
    @Test(arguments: Person.Who.allCases, [0.1, 0.4, 0.8]) func askedAgainTheyGoOn(_ who: Person.Who, after pause: Double) throws {
        let thrower = try Thrower(who)
        thrower.draw()
        thrower.person.lower()
        thrower.wait(pause)
        thrower.cast()
        #expect(thrower.away != nil)
        checkThatNothingJumps(thrower, "\(who), again after \(pause) s")
    }

    /// However many pictures there are in a second, it goes off, and once.
    @Test(arguments: [0.1, 0.05, 1.0 / 30, 1.0 / 120]) func itGoesOffAtAnyRate(at frame: Double) throws {
        let somebody = try Handy(.woman), aim = Hands.Aim(at: SIMD3(0, 1.9, 10), along: simd_normalize(SIMD3(0, 0.04, 1)))
        somebody.harness.show(Stock(wood: 3, stone: 2), tools: [.axe, .spear])
        somebody.person.perform(.aim)
        var thrown = 0, seconds = 0.0, held = 0.0
        while seconds < 6 {
            let heard = somebody.person.live(travelled: 0, seconds: frame, gaze: 0, aim: aim) { _ in 0 }
            if heard.hasThrown { thrown += 1; somebody.harness.show(Stock(wood: 3, stone: 2), tools: [.axe]) }
            if somebody.person.hands?.cast?.isReady == true { held += frame }
            if held > 0.2 { somebody.person.letGo() }
            seconds += frame
        }
        #expect(thrown == 1 && !somebody.person.isBusy)
    }

    /// And afterwards they stand as they did.
    @Test(arguments: Person.Who.allCases) func afterwardsTheyStandAsBefore(_ who: Person.Who) throws {
        let thrower = try Thrower(who), plain = try Handy(who)
        plain.stand()
        for _ in 0..<thrower.cast(rest: 2).count { plain.step() }
        let apart = zip(thrower.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
        #expect(apart < 0.002 && !thrower.person.isBusy && thrower.person.hands?.isAtWork != true, "\(who): \(apart) m")
    }
}
