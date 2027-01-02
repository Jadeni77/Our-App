import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody with a rod on their back, and the sea in front of them. All of it is in their own space.
@MainActor private final class Angler {
    let somebody: Handy
    var person: Person { somebody.person }
    var looks: [Handy.Look] { somebody.looks }
    var fisher: Fisher? { person.hands?.fisher }
    /// Where the float comes down, and where the hook hangs once there is a fish on it that is out of the water.
    let float: SIMD3<Float>, catches = Fishing.hangs
    /// What a fish does, and what they do.
    var line = Fishing.Line()
    /// In which picture the float has left the last time, they have pulled it up, they have it out of the water, and it is in their sack.
    private(set) var thrown: Int?, struck: Int?, landed: Int?, stowed: Int?
    /// Whether they are just swinging it out, or pulling it up: then the rod is fast.
    private(set) var isFast: [Bool] = []

    /// - Parameters:
    ///   - deep: how much lower the sea is than where they stand.
    ///   - wood: how many sticks they have on their back besides every tool that there is. With `nil` it is the rod and nothing else.
    init(_ who: Person.Who, far: Float = 4.6, deep: Float = 0.3, wood: Int? = 3) throws {
        let tools: Set<Tool> = wood == nil ? [.rod] : Set(Tool.allCases)
        somebody = try Handy(who, tools: tools)
        float = SIMD3(0, -deep, far)
        somebody.harness.show(wood.map { Stock(wood: $0, stone: 2) } ?? .none, tools: tools)
        somebody.settle()
    }

    func step(at speed: Double = 0) {
        line.cord = landed == nil ? nil : catches + SIMD3(0, Fishing.held, 0)
        // It takes a moment to come out of the water and over to them.
        let come = landed.map { simd_smoothstep(0, 0.9, Float(looks.count - $0) * Float(Handy.frame)) } ?? 0
        somebody.step(aim: Hands.Aim(at: simd_mix(float, catches, SIMD3(repeating: come)), line: line), at: speed)
        isFast.append(fisher.map { $0.picture > 60 && $0.picture < 104 } == true || struck.map { looks.count - $0 < 22 } == true)
        if looks.last!.heard.hasThrown { thrown = looks.count - 1 }
        if looks.last!.heard.isAtIt { stowed = looks.count - 1 }
    }
    func wait(_ seconds: Double) { for _ in 0..<Int((seconds / Handy.frame).rounded()) { step() } }

    /// Until they stand there and wait for a fish.
    func cast() {
        person.perform(.fish)
        while fisher?.stage != .waits, looks.count < 900 { step() }
    }
    /// They pull it up.
    func strike(_ isOn: Bool) {
        struck = looks.count
        person.strike(isOn)
    }
    /// A fish on it, that they pull at and give way to by turns, and that they have out of the water in the end.
    func fight(_ side: Float = 1) {
        for (isPulling, isDashing, long) in [(false, false, 0.25), (true, false, 1.3), (false, true, 1.1), (true, false, 0.9), (true, true, 0.4), (false, true, 0.6), (true, false, 1.0)] {
            line = Fishing.Line(isPulling: isPulling, isDashing: isDashing, side: side)
            wait(long)
        }
        line = Fishing.Line()
        landed = looks.count
        person.land()
    }
    /// All of it, from when they are asked for it until they stand there as before.
    @discardableResult func fish(_ side: Float = 1, rest: Double = 0.5) -> [Handy.Look] {
        cast()
        wait(0.8)
        strike(true)
        fight(side)
        while person.hands?.isAtWork == true, looks.count < 2400 { step() }
        wait(rest)
        return looks
    }
}

private extension Handy {
    /// Until what they have on their back hangs where it does with so many sticks under it.
    func settle() {
        for _ in 0..<90 { step() }
        stand()
    }
}

private extension Handy.Look {
    /// What is there of the rod, so far up from the end that they hold.
    func rod(_ up: Float) -> SIMD3<Float> { simd_make_float3(rod * SIMD4(0, up, 0, 1)) }
    var tip: SIMD3<Float> { rod(Rod.long) }
    /// How far up it each palm is, and how far off the middle of it: the right one first.
    var grips: [(up: Float, off: Float)] {
        palms.map { palm in
            let within = simd_make_float3(rod.inverse * SIMD4(palm, 1))
            return (within.y, simd_length(SIMD2(within.x, within.z)))
        }
    }
}

/// How somebody fishes, as it is seen.
@MainActor
struct FishingTests {
    // MARK: - The rod

    /// **It hangs on their back until their right hand has it, and hangs there again once that lets go.** In between it is in that hand in every picture, and in the left one as
    /// well but for when that has to do with the fish.
    @Test(arguments: Person.Who.allCases, [nil, 0, 3, 8] as [Int?]) func itIsInTheirHandsAllThatTime(_ who: Person.Who, wood: Int?) throws {
        let angler = try Angler(who, wood: wood), chest = angler.somebody.bone("Spine2")
        func hung(_ look: Handy.Look) -> [SIMD3<Float>] { [0, Rod.long].map { look.joints.turns[chest].inverse.act(look.rod($0) - look.joints.places[chest]) } }
        angler.fish()
        let was = hung(angler.looks[0]), off = angler.looks.map { look in zip(hung(look), was).map { simd_distance($0, $1) }.max()! }
        let first = try #require(off.firstIndex { $0 > 0.001 }), last = try #require(off.lastIndex { $0 > 0.001 })
        var right = (off: Float(0), at: 0), left = right, ups: [Float] = []
        for i in (first - 1)...(last + 1) {
            let grips = angler.looks[i].grips
            if grips[0].off > right.off { right = (grips[0].off, i) }
            ups.append(grips[0].up)
        }
        #expect(right.off < 0.015, "\(who), \(String(describing: wood)) sticks: the right hand is \(right.off) m off it in picture \(right.at), \(first) to \(last)")
        #expect(ups.min()! > Rod.right - 0.03 && ups.max()! < Rod.right + 0.03, "\(who): from \(ups.min()!) to \(ups.max()!) m up it")
        let thrown = try #require(angler.thrown), landed = try #require(angler.landed)
        for i in (thrown - 50)...(landed + 20) where angler.looks[i].grips[1].off > left.off { left = (angler.looks[i].grips[1].off, i) }
        #expect(left.off < 0.02, "\(who), \(String(describing: wood)) sticks: the left hand is \(left.off) m off it in picture \(left.at), thrown in \(thrown), landed in \(landed)")
    }

    /// **It goes past them and not through them.**
    @Test(arguments: Person.Who.allCases, [(1, nil), (1, 3), (-1, 0), (1, 8)] as [(Float, Int?)]) func itGoesThroughNothing(_ who: Person.Who, _ to: (side: Float, wood: Int?)) throws {
        let angler = try Angler(who, wood: to.wood), flesh = Flesh(angler.somebody)
        angler.fish(to.side)
        let chest = angler.somebody.bone("Spine2")
        func hung(_ look: Handy.Look) -> SIMD3<Float> { look.joints.turns[chest].inverse.act(look.tip - look.joints.places[chest]) }
        let was = hung(angler.looks[0]), off = angler.looks.map { simd_distance(hung($0), was) }
        let first = try #require(off.firstIndex { $0 > 0.001 }), last = try #require(off.lastIndex { $0 > 0.001 })
        var worst = (off: Float.infinity, what: "")
        for i in stride(from: first + 4, through: last - 4, by: 2) {
            let look = angler.looks[i], near = flesh.apart(look, look.rod(0), look.tip)
            if near.off < worst.off { worst = (near.off, "\(near.off) m from their \(near.name) in picture \(i), \(first) to \(last), thrown \(angler.thrown ?? 0), landed \(angler.landed ?? 0)") }
        }
        #expect(worst.off > Rod.thick / 2 - 0.006, "\(who), \(to): the middle of it is \(worst.what)")
    }

    /// **Nor do the float and the hook**, which go over their shoulder and past their head at the end of a cord. And they hang too high to get into what grows there.
    @Test(arguments: Person.Who.allCases, [nil, 0, 3, 8] as [Int?]) func theCordGoesPastThemAsWell(_ who: Person.Who, wood: Int?) throws {
        let angler = try Angler(who, wood: wood), flesh = Flesh(angler.somebody)
        var cord = Cord(), worst = (off: Float.infinity, what: ""), lowest = Float.infinity
        angler.person.perform(.fish)
        while angler.fisher?.stage != .waits, angler.looks.count < 900 {
            angler.step()
            guard let look = angler.looks.last, let fisher = angler.fisher else { continue }
            if look.heard.hasThrown { cord.fly(to: angler.float) }
            let end: Cord.End = angler.thrown == nil ? (fisher.drawn < 0.6 ? .rod : .air) : cord.isFlying ? .air : .water(angler.float)
            _ = cord.step(Float(Handy.frame), rod: look.rod, end)
            guard !cord.isBound else { continue }
            if angler.thrown == nil { lowest = min(lowest, cord.hook.y, cord.float.y) }
            for (from, to, what) in [(cord.tip, cord.float, "the cord"), (cord.float, cord.hook, "the hook")] {
                let near = flesh.apart(look, from, to)
                if near.off < worst.off { worst = (near.off, "\(what) is \(near.off) m from their \(near.name) in picture \(angler.looks.count), thrown in \(angler.thrown ?? 0)") }
            }
        }
        #expect(worst.off > 0.03, "\(who), \(String(describing: wood)) sticks: \(worst.what)")
        #expect(lowest > 1, "\(who): the hook comes down to \(lowest) m over the sand as they swing")
    }

    /// **It is heard to go through the air when it does.** That is loudest a ninth of a second after it begins, and by then the tip has to be as fast as it gets.
    @Test(arguments: Person.Who.allCases) func itIsHeardGoingThroughTheAir(_ who: Person.Who) throws {
        let angler = try Angler(who)
        angler.cast()
        let tips = angler.looks.map(\.tip), speeds = zip(tips, tips.dropFirst()).map { simd_distance($0, $1) / Float(Handy.frame) }
        let heard = angler.looks.indices.filter { angler.looks[$0].heard.noise == .swish }, begins = try #require(heard.first), fastest = try #require(speeds.indices.max { speeds[$0] < speeds[$1] })
        #expect(heard.count == 1 && abs(Double(fastest - begins) * Handy.frame - 0.11) < 0.04, "\(who): it begins in picture \(heard), and is as fast as it gets in \(fastest)")
    }

    /// **They swing it back over their shoulder, and out over the water**: the float leaves while the tip is on its way there, up and ahead, and faster than ever before.
    @Test(arguments: Person.Who.allCases) func theySwingItOut(_ who: Person.Who) throws {
        let angler = try Angler(who)
        angler.cast()
        let thrown = try #require(angler.thrown), tips = angler.looks.map(\.tip), speeds = zip(tips, tips.dropFirst()).map { simd_distance($0, $1) / Float(Handy.frame) }
        let way = (tips[thrown] - tips[thrown - 1]) / Float(Handy.frame), before = tips[(thrown - 40)..<thrown]
        #expect(way.z > 7 && abs(way.x) < way.z * 0.35, "\(who): the tip goes \(way) m/s")
        #expect(speeds.max()! < way.z * 1.9 && abs(speeds.firstIndex(of: speeds.max()!)! - thrown) < 8, "\(who): \(speeds.max()!) m/s in picture \(speeds.firstIndex(of: speeds.max()!)!), away in \(thrown)")
        #expect(before.map(\.z).min()! < -1.2 && tips[thrown].z > 0.3 && tips[thrown].y > 2, "\(who): from \(before.map(\.z).min()!) to \(tips[thrown])")
        // And then it is out there, as low as the cord needs it.
        #expect(angler.looks.filter(\.heard.hasThrown).count == 1)
    }

    /// **The cord is long enough**, however far out the float is and however high they stand over the sea. And it is no longer than it has to be: it would lie in the water.
    @Test(arguments: Person.Who.allCases, [3.6, 4.6, 5.6] as [Float]) func theCordIsLongEnough(_ who: Person.Who, far: Float) throws {
        for deep in [-Float(AnglingRules.wet), 0, Float(AnglingRules.dry)] {
            let angler = try Angler(who, far: far, deep: deep)
            angler.cast()
            angler.wait(1.5)
            let off = simd_distance(angler.looks.last!.tip, angler.float)
            #expect(off < Float(AnglingRules.cord) - 0.05, "\(who), \(far) m out and \(deep) m below them: \(off) m from the tip")
            #expect(off > Float(AnglingRules.cord) * 0.5, "\(who), \(far) m out and \(deep) m below them: \(off) m from the tip")
        }
    }

    // MARK: - The rest of them

    /// **Nothing is anywhere else from one picture to the next.** A rod is fast as they swing it out. Everything else begins and ends like something that weighs something.
    /// Just before it is out there their left foot comes down with all their weight on it, and that is to be seen in their head.
    @Test(arguments: Person.Who.allCases, [(1, 3), (-1, 3), (1, nil)] as [(Float, Int?)]) func nothingJumps(_ who: Person.Who, _ to: (side: Float, wood: Int?)) throws {
        let angler = try Angler(who, wood: to.wood)
        angler.fish(to.side)
        checkThatNothingJumps(angler, "\(who), \(to)")
    }

    private func checkThatNothingJumps(_ angler: Angler, _ note: String) {
        let names = ["R Hand", "L Hand", "R Forearm", "L Forearm", "Head", "Pelvis"], thrown = angler.thrown ?? -100, struck = angler.struck ?? -100
        let ways = names.map { name in (name, angler.looks.map { $0.joints.places[angler.somebody.bone(name)] }) } + [("lower end", angler.looks.map { $0.rod(0) }), ("tip", angler.looks.map(\.tip))]
        for (name, at) in ways {
            let steps = zip(at, at.dropFirst()).map { $1 - $0 }, starts = [0] + zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, isBody = ["Head", "Pelvis"].contains(name), isTip = name == "tip"
            for isFast in [false, true] {
                let when = steps.indices.filter { angler.isFast[$0 + 1] == isFast }
                guard let far = when.max(by: { simd_length(steps[$0]) < simd_length(steps[$1]) }), let start = when.max(by: { starts[$0] < starts[$1] }) else { continue }
                #expect(simd_length(steps[far]) < (isBody ? 0.06 : isTip ? (isFast ? 0.40 : 0.16) : 0.10), "\(note): the \(name) goes \(simd_length(steps[far])) m in picture \(far), away in \(thrown), struck in \(struck), landed \(angler.landed ?? 0), \(steps.count) in all")
                #expect(starts[start] < (isBody ? (isFast ? 0.02 : 0.012) : isTip ? (isFast ? 0.10 : 0.03) : isFast ? 0.045 : 0.03), "\(note): the \(name) gives a start of \(starts[start]) m in picture \(start), away in \(thrown), struck in \(struck), landed \(angler.landed ?? 0), \(steps.count) in all")
            }
        }
    }

    /// **Neither foot leaves its place.** The left one comes off the ground a little as they lean back, and down again before they swing it out: so it was recorded.
    @Test(arguments: Person.Who.allCases, [0, 0.25, -0.25] as [Float]) func theirFeetStayWhereTheyAre(_ who: Person.Who, rising slope: Float) throws {
        let angler = try Angler(who)
        angler.somebody.slope = slope
        angler.somebody.stand()
        angler.fish()
        for name in ["L Toe0", "R Toe0"] {
            let at = angler.looks.map { $0.joints.places[angler.somebody.bone(name)] }, off = at.map { simd_length(SIMD2($0.x - at[0].x, $0.z - at[0].z)) }, thrown = try #require(angler.thrown)
            #expect(off.max()! < 0.025, "\(who), rising \(slope): \(name) is \(off.max()!) m away in picture \(off.firstIndex(of: off.max()!)!), thrown in \(thrown)")
            let up = at.indices.map { (abs(at[$0].y - at[0].y), $0) }, high = up.max { $0.0 < $1.0 }!, later = up.filter { $0.1 < thrown - 60 || $0.1 > thrown + 75 }.max { $0.0 < $1.0 }!
            #expect(high.0 < 0.085 && later.0 < 0.015, "\(who), rising \(slope): \(name) is \(high.0) m up in picture \(high.1), and \(later.0) m in \(later.1), thrown in \(thrown)")
        }
    }

    /// **They lean back against a fish, and go along with it when they give way.** With the rod up and down, and to the side that it goes to.
    @Test(arguments: Person.Who.allCases, [1, -1] as [Float]) func theirWholeBodyIsInIt(_ who: Person.Who, side: Float) throws {
        let angler = try Angler(who), neck = angler.somebody.bone("Neck"), hips = angler.somebody.bone("Pelvis")
        angler.cast()
        angler.wait(1)
        let waits = angler.looks.last!
        angler.strike(true)
        angler.line = Fishing.Line(isPulling: true, isDashing: false, side: side)
        angler.wait(1.2)
        let pulls = angler.looks.last!
        angler.line = Fishing.Line(isPulling: false, isDashing: true, side: side)
        angler.wait(1.2)
        let gives = angler.looks.last!
        let back = waits.joints.places[neck].z - pulls.joints.places[neck].z, along = gives.joints.places[neck].z - pulls.joints.places[neck].z
        #expect(back > 0.12 && along > 0.15, "\(who): \(back) m back, and \(along) m ahead again")
        #expect(pulls.joints.places[hips].y < waits.joints.places[hips].y - 0.03, "they are a little lower for it")
        #expect(pulls.tip.y > waits.tip.y + 0.5 && gives.tip.y < pulls.tip.y - 0.3 && gives.tip.z > pulls.tip.z + 0.4, "\(who): the tip is at \(waits.tip), \(pulls.tip) and \(gives.tip)")
        #expect(gives.tip.x * side > 0.35, "\(who): it points to where it goes, \(gives.tip.x)")
    }

    /// **They look at the float, and at the fish.**
    @Test(arguments: Person.Who.allCases) func theyLookAtIt(_ who: Person.Who) throws {
        let angler = try Angler(who), head = angler.somebody.bone("Head")
        angler.step()
        let still = angler.looks[0].joints.turns[head].inverse
        func off(_ look: Handy.Look, _ mark: SIMD3<Float>) -> (aside: Float, up: Float) {
            let face = simd_normalize((look.joints.turns[head] * still).act(SIMD3(0, 0, 1))), way = simd_normalize(mark - look.joints.places[head])
            return (abs(remainder(atan2(face.x, face.z) - atan2(way.x, way.z), 2 * .pi)), asin(face.y) - asin(way.y))
        }
        angler.fish()
        let thrown = try #require(angler.thrown), landed = try #require(angler.landed), stowed = try #require(angler.stowed)
        var worst = (aside: Float(0), at: 0)
        for i in (thrown - 60)..<landed where off(angler.looks[i], angler.float).aside > worst.aside { worst = (off(angler.looks[i], angler.float).aside, i) }
        #expect(worst.aside < 0.2, "\(who): \(worst.aside) to the side of the float in picture \(worst.at), thrown in \(thrown), landed in \(landed)")
        let down = off(angler.looks[stowed - 90], angler.catches)
        #expect(down.aside < 0.2 && down.up < 0.75, "\(who): \(down) off what hangs there")
    }

    /// An elbow bends the one way, and only so far. And a wrist bends no farther than a wrist does: see `ThrowingTests`.
    @Test(arguments: Person.Who.allCases, [(1, 3), (-1, 3), (1, nil)] as [(Float, Int?)]) func noArmIsBroken(_ who: Person.Who, _ to: (side: Float, wood: Int?)) throws {
        let angler = try Angler(who, wood: to.wood)
        angler.fish(to.side)
        var aside: Float = 0, elbow: (least: Float, most: Float) = (0, -.pi), bent: [String: (Float, Int)] = [:], rolled = bent
        for (i, look) in angler.looks.enumerated() {
            for (side, out) in [("R", 1), ("L", -1)] as [(String, Float)] {
                let fore = angler.somebody.bone(side + " Forearm"), turn = look.joints.turns[angler.somebody.bone(side + " UpperArm")].inverse * look.joints.turns[fore]
                let angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                elbow = (min(elbow.least, angle), max(elbow.most, angle))
                let within = look.joints.turns[fore].inverse * look.joints.turns[angler.somebody.bone(side + " Hand")]
                let bend = acos(min(max(within.act(SIMD3(1, 0, 0)).x, -1), 1)), roll = remainder(2 * atan2(within.imag.x, within.real) - out * .pi / 2, 2 * .pi)
                if bend > bent[side]?.0 ?? 0 { bent[side] = (bend, i) }
                if abs(roll) > abs(rolled[side]?.0 ?? 0) { rolled[side] = (roll, i) }
            }
        }
        let when = "thrown in \(angler.thrown ?? 0), struck in \(angler.struck ?? 0), landed in \(angler.landed ?? 0), stowed in \(angler.stowed ?? 0)"
        #expect(aside < 0.02 && elbow.most < 0.02 && elbow.least > -2.65, "\(who): \(aside) aside, \(elbow)")
        #expect(bent.values.allSatisfy { $0.0 < 0.95 }, "\(who): bent by \(bent), \(when)")
        #expect(rolled.values.allSatisfy { abs($0.0) < 1.75 }, "\(who): turned by \(rolled), \(when)")
    }

    // MARK: - The fish

    /// **Their left hand gets hold of the cord over the fish, holds it up in front of them for a while, and puts it into the sack.**
    @Test(arguments: Person.Who.allCases) func theyPutTheFishAway(_ who: Person.Who) throws {
        let angler = try Angler(who)
        angler.cast()
        angler.wait(0.8)
        angler.strike(true)
        angler.fight()
        var taken: Int?, heights: [Float] = []
        while angler.stowed == nil, angler.looks.count < 2400 {
            angler.step()
            if angler.fisher?.hasFish == true {
                if taken == nil { taken = angler.looks.count - 1 }
                heights.append(angler.looks.last!.palms[1].y)
            }
        }
        let high = heights.max() ?? 0, held = Double(heights.filter { $0 > high - 0.03 }.count) * Handy.frame
        let landed = try #require(angler.landed), first = try #require(taken), stowed = try #require(angler.stowed)
        let cord = angler.catches + SIMD3(0, Fishing.held, 0), off = simd_distance(angler.looks[first].palms[1], cord)
        #expect(off < 0.03, "\(who): the hand is \(off) m off the cord")
        #expect(high > cord.y + 0.12, "\(who): and lifts it from \(cord.y) m to \(high) m")
        let long = (taken: Double(first - landed) * Handy.frame, all: Double(stowed - landed) * Handy.frame)
        #expect(long.taken > 0.6 && long.taken < 1.6 && long.all > 2.5 && long.all < 5 && held > 1, "\(who): \(long) s, and held up for \(held)")
        let sack = try #require(angler.somebody.harness.loads[.sack]), mouth = sack.simdWorldTransform.columns.3
        #expect(simd_distance(angler.looks[stowed].palms[1], simd_make_float3(mouth)) < 0.25, "\(who): it goes into the sack")
        #expect(angler.looks.filter(\.heard.isAtIt).count == 1)
    }

    // MARK: - When, and whether

    /// Nothing was on it: the rod is up for a moment, and in front of them again. Left alone they put it away.
    @Test(arguments: Person.Who.allCases) func withNothingOnItTheyStandThereForAWhile(_ who: Person.Who) throws {
        let angler = try Angler(who), before = angler.somebody.harness.rod.simdTransform
        angler.cast()
        angler.wait(0.8)
        let low = angler.looks.last!.tip.y
        angler.strike(false)
        angler.wait(0.5)
        #expect(angler.looks.last!.tip.y > low + 0.6, "\(who): it is up")
        angler.wait(1.5)
        let isThere = angler.fisher?.stage == .holds && angler.fisher?.drawn == 1
        #expect(isThere)
        angler.wait(Fisher.patience + 2.5)
        #expect(angler.person.hands?.isAtWork != true && !angler.person.isBusy)
        let now = angler.somebody.harness.rod.simdTransform, off = (0..<4).map { simd_length(now[$0] - before[$0]) }.max()!
        #expect(off < 0.002, "\(who): \(off) off")
        checkThatNothingJumps(angler, "\(who), nothing on it")
    }

    /// **With the rod in their hands they can go on at once.** And so they can on its way to their back.
    @Test(arguments: Person.Who.allCases, [0.6, 2.5, Fisher.patience + 1.2]) func askedAgainTheySwingItOutAgain(_ who: Person.Who, after pause: Double) throws {
        let angler = try Angler(who)
        angler.cast()
        angler.wait(0.5)
        angler.strike(false)
        angler.wait(pause)
        let first = angler.thrown
        angler.cast()
        #expect(angler.thrown != first && angler.fisher?.stage == .waits)
        checkThatNothingJumps(angler, "\(who), again after \(pause) s")
    }

    /// **They can walk off at any time**, and put it on their back as they go.
    @Test(arguments: Person.Who.allCases, [0.2, 0.9, 1.5, 2.1, 2.6, 4.0]) func theyCanThinkBetterOfIt(_ who: Person.Who, after seconds: Double) throws {
        let angler = try Angler(who)
        angler.person.perform(.fish)
        angler.wait(seconds)
        angler.person.leave()
        angler.wait(3)
        #expect(angler.person.hands?.isAtWork != true && !angler.person.isBusy)
        checkThatNothingJumps(angler, "\(who), off after \(seconds) s")
    }

    /// However many pictures there are in a second, the float leaves once, and the fish is in the sack once.
    @Test(arguments: [0.1, 0.05, 1.0 / 30, 1.0 / 120]) func itAllHappensAtAnyRate(at frame: Double) throws {
        let somebody = try Handy(.woman, tools: Set(Tool.allCases)), person = somebody.person
        person.perform(.fish)
        var thrown = 0, stowed = 0, seconds = 0.0, said = 0
        while seconds < 16 {
            let isPulling = seconds > 5.2 && seconds < 6.5, line = Fishing.Line(isPulling: isPulling, isDashing: false, side: 1, cord: seconds > 7 ? SIMD3(-0.06, 1, 0.52) : nil)
            let heard = person.live(travelled: 0, seconds: frame, gaze: 0, aim: Hands.Aim(at: SIMD3(0, -0.3, 4.6), line: line)) { _ in 0 }
            (thrown, stowed, seconds) = (thrown + (heard.hasThrown ? 1 : 0), stowed + (heard.isAtIt ? 1 : 0), seconds + frame)
            if seconds > 5, said == 0 { person.strike(true); said = 1 }
            if seconds > 7, said == 1 { person.land(); said = 2 }
        }
        #expect(thrown == 1 && stowed == 1 && !person.isBusy, "\(thrown) and \(stowed)")
    }

    /// And afterwards they stand as they did.
    @Test(arguments: Person.Who.allCases) func afterwardsTheyStandAsBefore(_ who: Person.Who) throws {
        let angler = try Angler(who), plain = try Handy(who)
        plain.settle()
        for _ in 0..<angler.fish(rest: 2).count { plain.step() }
        let apart = zip(angler.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
        #expect(apart < 0.002 && !angler.person.isBusy && angler.person.hands?.isAtWork != true, "\(who): \(apart) m")
    }
}
