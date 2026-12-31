import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody with a spade, picture by picture. All of it is in their own space.
@MainActor private final class Digger {
    let somebody: Handy
    var person: Person { somebody.person }
    var looks: [Handy.Look] { somebody.looks }
    /// The middle of what they dig at, with how high the ground is where the blade goes into it, and where the earth goes.
    var spot: SIMD3<Float>, heap: SIMD3<Float>

    /// - Parameters:
    ///   - low: how much lower the ground is there than under their feet.
    ///   - turned: how far to the left of where it is as a rule, in radians, and `aside` how far to the left of straight on the earth goes from there.
    init(_ who: Person.Who, low: Float = 0, turned: Float = 0, aside: Float = 0, slope: Float = 0) throws {
        somebody = try Handy(who, tools: Set(Tool.allCases))
        somebody.slope = slope
        (spot, heap) = Self.place(turned, aside) { $0.y * slope - low }
        somebody.stand()
    }
    static func place(_ turned: Float, _ aside: Float, on ground: (SIMD2<Float>) -> Float) -> (SIMD3<Float>, SIMD3<Float>) {
        let way = Float(DiggingRules.aside) + turned, spot = SIMD2(sin(way), cos(way)) * Float(DiggingRules.ahead), heap = spot + SIMD2(sin(way + aside), cos(way + aside)) * Float(DiggingRules.beyond)
        return (SIMD3(spot.x, Digging.height(at: spot, on: ground), spot.y), SIMD3(heap.x, ground(heap), heap.y))
    }

    /// One picture.
    /// - Returns: whether the blade has gone into the ground in it.
    @discardableResult func step(at speed: Double = 0) -> Bool {
        somebody.step(aim: Hands.Aim(at: spot, onto: heap), at: speed)
        if looks.last!.heard.hasStruck { hits.append(looks.count - 1) }
        return hits.last == looks.count - 1
    }

    /// From when they are asked to until so many times later, and until the spade is on their back again and for as long after that.
    @discardableResult func dig(_ times: Int = 2, after: Double = 1.5) -> [Handy.Look] {
        person.perform(.dig)
        var left = times
        while left > 0, looks.count < 3000 {
            if step() { left -= 1 }
            if left == 0 { person.finish() }
        }
        while person.hands?.isAtWork == true, looks.count < 3000 { step() }
        for _ in 0..<Int(after / Handy.frame) { step() }
        return looks
    }

    /// In which pictures the blade has gone in.
    private(set) var hits: [Int] = []
    /// Every picture from one time that it goes in to the next, with how much of that is over.
    var strokes: [(look: Handy.Look, n: Int, over: Double)] {
        zip(hits, hits.dropFirst()).flatMap { from, to in (from..<to).map { (looks[$0], $0, Double($0 - from) / Double(to - from)) } }
    }
}

private extension Handy.Look {
    /// What is there of the spade: so far out toward the side that earth lies on, so far from the end that they hold, and so far to one side.
    func spade(_ out: Float, _ up: Float, _ side: Float = 0) -> SIMD3<Float> { simd_make_float3(spade * SIMD4(out, up, side, 1)) }
    var edge: SIMD3<Float> { simd_make_float3(spade * SIMD4(Spade.edge, 1)) }
    var face: SIMD3<Float> { simd_make_float3(spade * SIMD4(Spade.face, 0)) }
    var along: SIMD3<Float> { simd_make_float3(spade.columns.1) }
    /// How far from that end each palm is, and how far off the middle of the stick: the right one first.
    var grips: [(up: Float, off: Float)] {
        palms.map { palm in
            let within = simd_make_float3(spade.inverse * SIMD4(palm, 1))
            return (within.y, simd_length(SIMD2(within.x, within.z)))
        }
    }
}

/// How somebody digs, as it is seen.
@MainActor
struct DiggingTests {
    private func speeds(_ looks: [Handy.Look], _ of: (Handy.Look) -> SIMD3<Float>) -> [Float] {
        zip(looks, looks.dropFirst()).map { simd_distance(of($0), of($1)) / Float(Handy.frame) }
    }

    // MARK: - The spade and the ground

    /// **The blade goes into the ground there**, a hand's breadth deep: where the ground is as high as their feet, in a hole that is half a metre
    /// deep, on a slope either way, and if that is not quite where it is as a rule.
    @Test(arguments: Person.Who.allCases) func theBladeGoesIntoTheGround(_ who: Person.Who) throws {
        for (low, turned, slope) in [(0, 0, 0), (0.2, 0, 0), (0.37, 0, 0), (0.5, 0, 0), (-0.2, 0, 0), (0, 0.24, 0), (0, -0.24, 0), (0.3, 0.24, 0), (0, 0, 0.35), (0, 0, -0.35)] as [(Float, Float, Float)] {
            let digger = try Digger(who, low: low, turned: turned, slope: slope), what = "\(who), \(low) m lower, turned by \(turned), rising \(slope)"
            digger.dig(3, after: 0)
            #expect(digger.hits.count == 3)
            for hit in digger.hits {
                // How high the ground is where the blade is, and not where the middle of the hole will be.
                let look = digger.looks[hit], deep = look.edge.z * slope - low - look.edge.y, off = look.edge - digger.spot
                #expect(deep > 0.06 && deep < (low > 0.3 ? 0.18 : 0.13), "\(what): \(deep) m deep")
                #expect(simd_length(SIMD2(off.x, off.z)) < 0.24, "\(what): \(off) from the middle of it")
                // From above, and with the side that earth lies on turned up.
                #expect(look.along.y < -0.45 && look.face.y > 0.5, "\(what): it goes in \(look.along), and faces \(look.face)")
            }
        }
    }

    /// **They push it in**: the last bit of the way it goes along itself. Swung down like an axe it would stop in the grass.
    @Test(arguments: Person.Who.allCases, [0, 0.4] as [Float]) func itIsPushedIn(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        digger.dig(3, after: 0)
        for hit in digger.hits {
            let looks = digger.looks[(hit - 6)...hit], way = looks.last!.edge - looks.first!.edge
            #expect(simd_length(way) > 0.10 && simd_dot(simd_normalize(way), looks.last!.along) > 0.97, "\(who): \(way) in a tenth of a second, and it lies \(looks.last!.along)")
        }
        // It is in the ground for a moment, and stays where it is.
        let speeds = speeds(digger.looks) { $0.edge }
        for hit in digger.hits { #expect(speeds[(hit + 1)..<(hit + 3)].max()! < 0.5 && speeds[(hit - 5)..<hit].max()! < 4, "\(speeds[(hit - 5)..<(hit + 4)])") }
    }

    /// **What they have on it stays on it** until they throw it: it lies level enough all the way up, and does not go into the ground again.
    @Test(arguments: Person.Who.allCases, [0, 0.4] as [Float]) func whatIsOnItStaysOnIt(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        digger.dig(3)
        var level: (Float, Double) = (1, 0), top = -Float.infinity
        for (look, _, over) in digger.strokes where over > 0.12 && over < Digging.toss {
            if look.face.y < level.0 { level = (look.face.y, over) }
            top = max(top, look.edge.y)
            if over > 0.22 { #expect(look.edge.y > digger.spot.y + 0.05, "\(who): \(look.edge.y - digger.spot.y) m above the ground after \(over)") }
        }
        #expect(level.0 > 0.78, "\(who): it is tipped to \(acos(level.0)) after \(level.1)")
        #expect(top > 0.95, "\(who): they lift it no higher than \(top) m")
    }

    /// **Then they throw it**, up and to where it is to go: the blade is fastest then, and goes that way.
    @Test(arguments: Person.Who.allCases, [0, 0.9, -0.9] as [Float]) func theyThrowItThere(_ who: Person.Who, aside: Float) throws {
        let digger = try Digger(who, aside: aside)
        digger.dig(3)
        let speeds = speeds(digger.looks) { $0.spade(0, Spade.long) }
        for (from, to) in zip(digger.hits, digger.hits.dropFirst()) {
            let toss = from + Int((Double(to - from) * Digging.toss).rounded()), way = digger.looks[toss + 1].edge - digger.looks[toss - 1].edge, flat = simd_normalize(SIMD2(way.x, way.z))
            let there = digger.heap - digger.looks[toss].edge, goal = simd_normalize(SIMD2(there.x, there.z))
            #expect(speeds[toss] > 2.2, "\(who), \(aside) to the side: \(speeds[toss]) m/s")
            #expect(simd_dot(flat, goal) > (aside == 0 ? 0.9 : 0.5), "\(who), \(aside) to the side: it goes \(flat), and is to go \(goal)")
            #expect(digger.looks[toss].edge.y > 0.9, "\(who): \(digger.looks[toss].edge.y) m up")
        }
    }

    /// **The next time it goes in where they dig then**, and on the way there it does not jump.
    @Test func theyGoOnToTheNextPlace() throws {
        let digger = try Digger(.man), places = [Digger.place(-0.24, 0) { _ in 0 }, Digger.place(0.24, 0) { _ in -0.1 }, Digger.place(0, 0) { _ in -0.05 }]
        var (last, next) = (places[0], places[0]), n = 0
        digger.person.perform(.dig)
        while n < 6, digger.looks.count < 1200 {
            let aim = digger.person.hands?.aim(from: Hands.Aim(at: last.0, onto: last.1), to: Hands.Aim(at: next.0, onto: next.1))
            (digger.spot, digger.heap) = aim.map { ($0.at, $0.onto!) } ?? last
            guard digger.step() else { continue }
            let off = digger.looks.last!.edge - next.0
            #expect(simd_length(SIMD2(off.x, off.z)) < 0.24 && off.y < -0.06 && off.y > -0.18, "the \(n). time it is \(off) from there")
            n += 1
            (last, next) = (next, places[n % 3])
        }
        #expect(n == 6)
        checkThatNothingJumps(digger, .man)
    }

    /// **It goes through nothing**: not through their legs, their body or their head, and through the ground only where they dig.
    @Test(arguments: Person.Who.allCases, [0, 0.4] as [Float]) func itGoesThroughNothing(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        digger.dig(3)
        let limbs: [(from: String, to: String, thick: Float)] = [("R Thigh", "R Calf", 0.085), ("L Thigh", "L Calf", 0.085), ("R Calf", "R Foot", 0.055), ("L Calf", "L Foot", 0.055), ("Pelvis", "Neck", 0.12), ("Head", "Head", 0.10)]
        let first = digger.hits[0], last = digger.hits.last!, ends = limbs.map { limb in (from: digger.somebody.bone(limb.from), to: digger.somebody.bone(limb.to)) }
        var closest = (off: Float.infinity, what: ""), lowest = closest
        for (i, look) in digger.looks.enumerated() where i > first - 40 && i < last + 45 {
            // Along the stick and along either side of the stone.
            let spots = stride(from: Float(0), through: Spade.head, by: 0.06).map { ("\($0) m from the end", look.spade(0, $0)) }
                + [-1, 0, 1].map { ("the edge", look.spade(0, Spade.long - 0.03, $0 * Spade.wide / 2)) }
            let isIn = digger.hits.contains { i > $0 - 12 && i < $0 + 20 }
            for (what, spot) in spots {
                for (limb, end) in zip(limbs, ends) {
                    let a = look.joints.places[end.from], b = limb.from == "Head" ? a + SIMD3(0, 0.10, 0) : look.joints.places[end.to]
                    let off = distance(spot, a, b) - limb.thick
                    if off < closest.off { closest = (off, "\(what) is \(-off) m into the \(limb.from) in picture \(i), hits \(digger.hits)") }
                }
                if !isIn, spot.y - max(digger.spot.y, -1) < lowest.off { lowest = (spot.y - digger.spot.y, "\(what) is \(spot.y - digger.spot.y) m above the ground in picture \(i), hits \(digger.hits)") }
            }
        }
        #expect(closest.off > 0, "\(who): \(closest.what)")
        #expect(lowest.off > 0, "\(who): \(lowest.what)")
    }

    // MARK: - The hands and the spade

    /// **Both hands are on it in every picture**, the right one near the end of it and the left one farther down, and they lift it with that.
    @Test(arguments: Person.Who.allCases, [(0, 0), (0.4, 0), (0, 0.3), (0, -0.3)] as [(Float, Float)]) func bothHandsAreOnTheSpade(_ who: Person.Who, at place: (low: Float, slope: Float)) throws {
        let digger = try Digger(who, low: place.low, slope: place.slope)
        digger.dig(3)
        let first = try #require(digger.hits.first), last = try #require(digger.hits.last)
        var most: (right: Float, left: Float) = (0, 0)
        for (i, look) in digger.looks.enumerated() where i > first - 20 && i < last + 45 {
            let (right, left) = (look.grips[0], look.grips[1])
            most = (max(most.right, right.off), max(most.left, left.off))
            #expect(right.up > 0.04 && right.up < 0.26 && left.up - right.up > 0.24 && left.up < 0.80, "picture \(i): the hands are at \(right.up) and \(left.up)")
        }
        #expect(most.right < 0.015 && most.left < 0.02, "\(who), \(place): \(most) off it")
    }

    /// **It hangs on their back until a hand has it**, and hangs there again once it lets go. It is where it was then, to a hair.
    @Test(arguments: Person.Who.allCases) func itStaysOnTheirBackUntilAHandHasIt(_ who: Person.Who) throws {
        let digger = try Digger(who), chest = digger.somebody.bone("Spine2")
        /// How it lies there, seen from their chest.
        func hung(_ look: Handy.Look) -> [SIMD3<Float>] {
            [SIMD3<Float>(0, 0, 0), SIMD3(0, Spade.long, 0), SIMD3(0.1, Spade.head, 0)].map { look.joints.turns[chest].inverse.act(simd_make_float3(look.spade * SIMD4($0, 1)) - look.joints.places[chest]) }
        }
        digger.dig(1)
        let was = hung(digger.looks[0]), off = digger.looks.map { look in zip(hung(look), was).map { simd_distance($0, $1) }.max()! }
        let first = try #require(off.firstIndex { $0 > 0.001 }), last = try #require(off.lastIndex { $0 > 0.001 })
        for i in [first - 1, last + 1] {
            let grip = digger.looks[i].grips[0]
            #expect(grip.off < 0.015 && grip.up > 0.08 && grip.up < 0.16, "in picture \(i) the hand is \(grip.off) m off it, \(grip.up) m from the end")
        }
        #expect(digger.looks[first].heard.isAtIt || digger.looks[first - 1].heard.isAtIt, "they say so when they have it")
        #expect(digger.looks.filter(\.heard.isAtIt).count == 1)
        for look in digger.looks[first...last] { #expect(look.grips[0].off < 0.015, "it is in no hand, \(look.grips[0].off) m off") }
    }

    /// Until it has come round, their left arm hangs beside them. A hand that waits for it in the air looks as if it held something.
    @Test(arguments: Person.Who.allCases) func theirLeftArmHangsUntilThen(_ who: Person.Who) throws {
        let digger = try Digger(who)
        digger.step()
        digger.person.perform(.dig)
        var off: Float = 0, pictures = 0
        // From their shoulder. That goes along with the other hand, and the arm swings a little with it.
        let shoulder = digger.somebody.bone("L UpperArm")
        func hangs(_ look: Handy.Look) -> SIMD3<Float> { look.palms[1] - look.joints.places[shoulder] }
        while digger.person.hands?.strokes?.left == 0, pictures < 200 {
            digger.step()
            off = max(off, simd_distance(hangs(digger.looks.last!), hangs(digger.looks[0])))
            pictures += 1
        }
        #expect(off < 0.07 && pictures > 35 && pictures < 200, "\(who): \(off) m in \(pictures) pictures")
    }

    /// On its way from their back to the front it goes round them, on their right side, and not through them.
    @Test(arguments: Person.Who.allCases) func itGoesRoundThem(_ who: Person.Who) throws {
        let digger = try Digger(who), flesh = Flesh(digger.somebody)
        digger.dig(1)
        let hit = digger.hits[0]
        var worst = (off: Float.infinity, what: "")
        for (i, look) in digger.looks.enumerated() where i % 2 == 0 && (i < hit - 10 || i > hit + 40) {
            let near = flesh.apart(look, look.spade(0, 0.02), look.spade(0, Spade.head))
            if near.off - Spade.thick / 2 < worst.off { worst = (near.off - Spade.thick / 2, "\(-(near.off - Spade.thick / 2)) m into the \(near.name) in picture \(i), hits \(hit)") }
        }
        #expect(worst.off > -0.012, "\(who): \(worst.what)")
    }

    /// **And their hand goes round their hip** on its way to the end of it and back, not through that.
    @Test(arguments: Person.Who.allCases) func theirHandGoesRoundTheirHip(_ who: Person.Who) throws {
        let digger = try Digger(who), flesh = Flesh(digger.somebody), wrist = digger.somebody.bone("R Hand")
        digger.dig(1)
        var worst = (off: Float.infinity, what: "")
        for (i, look) in digger.looks.enumerated() where look.grips[0].off > 0.015 {
            let near = flesh.apart(look, look.joints.places[wrist], look.palms[0])
            if near.off < worst.off { worst = (near.off, "\(near.off) m from their \(near.name) in picture \(i), hits \(digger.hits)") }
        }
        #expect(worst.off > 0.035, "\(who): \(worst.what)")
    }

    /// **Nothing is anywhere else from one picture to the next.**
    @Test(arguments: Person.Who.allCases, [0, 0.4] as [Float]) func nothingJumps(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        digger.dig(3)
        checkThatNothingJumps(digger, who)
    }

    /// - Parameter fast: how far their head and their hips may go in a sixtieth of a second.
    /// - Parameter foot: how much farther a foot may go in one than in the one before. Whoever sets off has a foot in the air that goes 6 centimetres in each.
    private func checkThatNothingJumps(_ digger: Digger, _ who: Person.Who, _ note: String = "", fast: Float = 0.038, foot: Float = 0.03) {
        let names = ["R Hand", "L Hand", "R Forearm", "L Forearm", "Head", "Pelvis", "R Foot", "L Foot"]
        let ways = names.map { name in (name, digger.looks.map { $0.joints.places[digger.somebody.bone(name)] }) } + [("stone", digger.looks.map(\.edge)), ("end of the handle", digger.looks.map { $0.spade(0, 0) })]
        for (name, at) in ways {
            let steps = zip(at, at.dropFirst()).map { $1 - $0 }, starts = [0] + zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, isBody = ["Head", "Pelvis"].contains(name)
            for isIn in [false, true] {
                // Pushed into the ground it stops there.
                let when = steps.indices.filter { i in digger.hits.contains { i > $0 - 4 && i < $0 + 3 } == isIn }
                guard let far = when.max(by: { simd_length(steps[$0]) < simd_length(steps[$1]) }), let start = when.max(by: { starts[$0] < starts[$1] }) else { continue }
                #expect(simd_length(steps[far]) < (isBody ? fast : name == "stone" ? 0.17 : 0.10), "\(who)\(note): the \(name) goes \(simd_length(steps[far])) m in picture \(far), hits \(digger.hits)")
                #expect(starts[start] < (isBody ? 0.012 : isIn ? 0.07 : name.hasSuffix("Foot") ? foot : 0.03), "\(who)\(note): the \(name) gives a start of \(starts[start]) m in picture \(start), hits \(digger.hits)")
            }
        }
    }

    // MARK: - The rest of them

    /// **They step up with the right foot to throw, and back again before the blade goes in**, and it never slides. The left one stays where it is. With
    /// both of them nailed down they went to and fro like a hinge.
    @Test(arguments: Person.Who.allCases, [0, 0.3, -0.3] as [Float]) func theyStepUpToThrow(_ who: Person.Who, rising slope: Float) throws {
        let digger = try Digger(who, slope: slope), toes = ["R Toe0", "L Toe0"].map(digger.somebody.bone)
        digger.dig(3, after: 2)
        let ways = toes.map { toe in digger.looks.map { $0.joints.places[toe] } }, first = digger.hits[0], last = digger.hits.last!
        func flat(_ at: SIMD3<Float>) -> SIMD2<Float> { SIMD2(at.x, at.z) }
        let off = ways[1][first...last].map { simd_distance(flat($0), flat(ways[1][first])) }.max()!
        #expect(off < 0.004, "\(who), rising \(slope): the left one goes \(off) m while they dig")
        #expect(simd_distance(flat(ways[1][0]), flat(ways[1][first])) < 0.02, "the left one stays")
        for (hit, next) in zip(digger.hits, digger.hits.dropFirst()) {
            #expect(simd_distance(flat(ways[0][hit]), flat(ways[0][next])) < 0.05, "\(who), rising \(slope): it comes down \(simd_distance(flat(ways[0][hit]), flat(ways[0][next]))) m from where it was")
            let thrown = ways[0][hit + Int(Double(next - hit) * 0.7)]
            #expect(thrown.z - ways[0][hit].z > 0.2, "\(who), rising \(slope): they step up by \(thrown.z - ways[0][hit].z) m to throw it")
        }
        let apart = flat(ways[0][first]) - flat(ways[0][0])
        #expect(simd_length(apart) > 0.2 && apart.x < 0, "the right one is \(apart) from where it was")
        var least = Float.infinity, most: Float = 0
        for step in zip(ways[0], ways[0].dropFirst()) {
            let speed = simd_distance(flat(step.0), flat(step.1)) / Float(Handy.frame), rises = step.0.y - ways[0][0].y - slope * (step.0.z - ways[0][0].z)
            if speed > 0.35 { least = min(least, rises) }
            if rises < 0.012 { most = max(most, speed) }
        }
        #expect(least > 0.012, "\(who), rising \(slope): it slides at \(most) m/s, and is \(least) m up")
        let feet = digger.looks[first..<last].reduce(0) { $0 + $1.heard.feet }
        #expect(feet == 2 * (digger.hits.count - 1), "\(feet) feet are heard in \(digger.hits.count - 1) strokes")
    }

    /// The whole of them is in it, and not only their arms: that is what makes it heavy.
    @Test(arguments: Person.Who.allCases) func theirWholeBodyIsInIt(_ who: Person.Who) throws {
        let digger = try Digger(who), pelvis = digger.somebody.bone("Pelvis"), neck = digger.somebody.bone("Neck")
        digger.dig(3)
        let looks = Array(digger.looks[digger.hits[0]...digger.hits[2]]), hips = looks.map { $0.joints.places[pelvis] }, high = looks.map { $0.joints.places[neck].y }
        #expect(high.max()! - high.min()! > 0.10, "their shoulders go up and down by \(high.max()! - high.min()!) m")
        #expect(hips.map { simd_distance($0, hips[0]) }.max()! > 0.05, "their hips move by \(hips.map { simd_distance($0, hips[0]) }.max()!) m")
    }

    /// They bend down farther for what is lower.
    @Test(arguments: Person.Who.allCases) func theyBendDownForWhatIsLow(_ who: Person.Who) throws {
        func neck(_ low: Float) throws -> Float {
            let digger = try Digger(who, low: low)
            digger.dig(2)
            return digger.looks[digger.hits[1]].joints.places[digger.somebody.bone("Neck")].y
        }
        let (flat, deep) = (try neck(0), try neck(0.4))
        #expect(flat - deep > 0.12 && flat - deep < 0.35, "\(who): \(flat - deep) m lower")
    }

    /// **Their eyes are on what they do**: on the ground while the blade goes in, and then on where the earth goes.
    @Test(arguments: Person.Who.allCases) func theyLookAtWhatTheyDo(_ who: Person.Who) throws {
        let digger = try Digger(who, aside: 0.9), head = digger.somebody.bone("Head")
        digger.dig(3)
        let ease = digger.looks[0].joints.turns[head].inverse
        func aside(_ look: Handy.Look, _ spot: SIMD3<Float>) -> (up: Float, aside: Float) {
            let face = (look.joints.turns[head] * ease).act(SIMD3(0, 0, 1)), way = spot - look.joints.places[head]
            return (asin(face.y), abs(remainder(atan2(face.x, face.z) - atan2(way.x, way.z), 2 * .pi)))
        }
        for hit in digger.hits {
            let now = aside(digger.looks[hit], digger.spot)
            #expect(now.up < -0.25 && now.aside < 0.35, "\(who): up by \(now.up), and \(now.aside) to the side of it")
        }
        for (look, _, over) in digger.strokes where over > 0.52 && over < 0.62 {
            let now = aside(look, digger.heap), before = aside(digger.looks[digger.hits[0]], digger.spot)
            #expect(now.up > before.up + 0.25 && now.up < 0.05 && now.aside < 0.6, "\(who), \(over): up by \(now.up), and \(now.aside) to the side of where it goes")
        }
    }

    /// An elbow bends the one way, and only so far.
    @Test(arguments: Person.Who.allCases, [0, 0.4] as [Float]) func anElbowIsAHinge(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
        for look in digger.dig(2) {
            for side in ["R", "L"] {
                let turn = look.joints.turns[digger.somebody.bone(side + " UpperArm")].inverse * look.joints.turns[digger.somebody.bone(side + " Forearm")]
                let angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                bent = (min(bent.least, angle), max(bent.most, angle))
            }
        }
        #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.65, "\(aside) aside, \(bent)")
    }

    /// **And a wrist bends no farther than a wrist does**, and no forearm turns farther than from the palm up to the palm down.
    @Test(arguments: Person.Who.allCases, [0, 0.4, -0.2] as [Float]) func noWristIsBroken(_ who: Person.Who, low: Float) throws {
        let digger = try Digger(who, low: low)
        var bent: [String: (Float, Int)] = [:], rolled = bent
        for (i, look) in digger.dig(3).enumerated() {
            for (side, out) in [("R", 1), ("L", -1)] as [(String, Float)] {
                let within = look.joints.turns[digger.somebody.bone(side + " Forearm")].inverse * look.joints.turns[digger.somebody.bone(side + " Hand")]
                let bend = acos(min(max(within.act(SIMD3(1, 0, 0)).x, -1), 1)), roll = remainder(2 * atan2(within.imag.x, within.real) - out * .pi / 2, 2 * .pi)
                if bend > bent[side]?.0 ?? 0 { bent[side] = (bend, i) }
                if abs(roll) > abs(rolled[side]?.0 ?? 0) { rolled[side] = (roll, i) }
            }
        }
        #expect(bent.values.allSatisfy { $0.0 < 0.95 }, "\(who), \(low) m lower: bent by \(bent), hits \(digger.hits)")
        // Out of a deep hole it is that much for a moment.
        #expect(rolled.values.allSatisfy { abs($0.0) < (low > 0 ? 1.95 : 1.8) }, "\(who), \(low) m lower: turned by \(rolled), hits \(digger.hits)")
    }

    // MARK: - How many, and when

    /// **One time after the other, without a break**, at a pace at which somebody can go on for a while, and each of them is said once.
    @Test(arguments: Person.Who.allCases) func onceAfterTheOther(_ who: Person.Who) throws {
        let digger = try Digger(who)
        digger.dig(6)
        let hits = digger.hits, apart = zip(hits, hits.dropFirst()).map { Double($1 - $0) * Handy.frame }
        #expect(hits.count == 6 && Double(hits[0]) * Handy.frame < 2.4, "the first of them after \(Double(hits[0]) * Handy.frame) s")
        #expect(apart.allSatisfy { (1.25...1.6).contains($0) }, "\(apart)")
    }

    /// However long a picture takes, none of them is missed.
    @Test(arguments: [0.1, 0.05, 1.0 / 120]) func noneIsMissed(at frame: Double) throws {
        let person = try #require(Person(.woman, in: .module)), place = Digger.place(0, 0) { _ in 0 }, aim = Hands.Aim(at: place.0, onto: place.1)
        person.perform(.dig)
        var hits = 0
        for _ in 0..<Int(6.8 / frame) { hits += person.live(travelled: 0, seconds: frame, gaze: 0, aim: aim, on: { _ in 0 }).hasStruck ? 1 : 0 }
        #expect(hits == 4, "\(hits)")
    }

    /// **Asked to stop, they stop**, but not with earth on the spade: that they throw first.
    @Test(arguments: Person.Who.allCases) func askedToStopTheyStop(_ who: Person.Who) throws {
        for after in [0.2, 0.5, 0.9, 1.3, 1.7, 2.0, 2.4, 2.8, 3.2, 3.6] {
            let digger = try Digger(who)
            digger.person.perform(.dig)
            for _ in 0..<Int(after / Handy.frame) { digger.step() }
            let before = digger.hits.count
            digger.person.finish()
            let from = digger.looks.count
            var most = digger.person.hands?.strokes?.beat ?? 0
            while digger.person.hands?.isAtWork == true, digger.looks.count < 1000 {
                digger.step()
                most = max(most, digger.person.hands?.strokes?.beat ?? 0)
            }
            let took = Double(digger.looks.count - from) * Handy.frame
            #expect(digger.hits.count - before <= 1 && took < 3.2, "\(who), after \(after) s: \(digger.hits.count - before) more, and \(took) s until it is on their back")
            if digger.hits.count > 0 { #expect(most > Double(digger.hits.count) + Digging.toss + 0.05, "\(who), after \(after) s: they stop at \(most) with earth on it") }
            for _ in 0..<90 { digger.step() }
            #expect(digger.hits.count - before <= 1 && !digger.person.isBusy)
        }
    }

    /// **Asked again, they go on from where they are.**
    @Test(arguments: Person.Who.allCases, [0.1, 0.6, 1.0, 1.5]) func askedAgainTheyGoOn(_ who: Person.Who, after pause: Double) throws {
        let digger = try Digger(who)
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < 300 {}
        digger.person.finish()
        for _ in 0..<Int(pause / Handy.frame) { digger.step() }
        let from = digger.looks.count
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < from + 400 {}
        #expect(digger.hits.count == 2)
        let took = Double(digger.looks.count - from) * Handy.frame
        #expect(took < 3.6, "\(who), after \(pause) s: \(took) s until the next one")
        checkThatNothingJumps(digger, who, ", asked again after \(pause) s")
    }

    /// **Asked for the axe they do not go on digging.** The spade goes back where it was, and then they take the other one.
    @Test func askedForTheAxeTheyPutThisOneAway() throws {
        let digger = try Digger(.woman)
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < 300 {}
        for _ in 0..<20 { digger.step() }
        digger.person.perform(.chop)
        var pictures = 0
        while digger.person.hands?.strokes?.tool == .spade, pictures < 400 { digger.step(); pictures += 1 }
        #expect(digger.person.hands?.strokes?.tool == .axe && digger.hits.count == 1 && pictures < 130, "after \(pictures) pictures and \(digger.hits.count) strokes")
        // They straighten up at once for that. With earth on it they take longer.
        checkThatNothingJumps(digger, .woman, ", asked for the axe", fast: 0.05)
    }

    /// At the next place it is as it was at the first one. Once they are done there they have it down in front of them, and not across as on their way.
    @Test func atTheNextPlaceTheyAreDoneAsEver() {
        var strokes = Strokes(.spade), pictures = 0
        func go(until isSo: (Strokes) -> Bool) {
            pictures = 0
            while !isSo(strokes), pictures < 400 { _ = strokes.go(on: Handy.frame, rate: 0.65); pictures += 1 }
            #expect(pictures < 400)
        }
        go { $0.beat >= 1 }
        strokes.carry()
        go { $0.isCarried }
        strokes.again(.spade)
        go { $0.beat >= 2 }
        strokes.finish(after: 1)
        go { _ in pictures == 100 }
        #expect(strokes.carried == 0 && strokes.body == 1 && !strokes.isLeaving, "\(strokes.carried) across, \(strokes.body) of them in it")
    }

    /// **They go on to the next place with it in their hands.** What they are at they finish first. Then they have it across in front of them,
    /// with the stone up, and walk like that, and there they go on.
    @Test(arguments: Person.Who.allCases) func theyTakeItAlongToTheNextPlace(_ who: Person.Who) throws {
        let digger = try Digger(who), flesh = Flesh(digger.somebody)
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < 300 {}
        digger.person.takeAlong()
        let asked = digger.looks.count
        var most = 0.0
        while !digger.person.hasItAlong, digger.looks.count < asked + 200 {
            digger.step()
            most = max(most, digger.person.hands?.strokes?.beat ?? 0)
        }
        let off = digger.looks.count
        #expect(most > 1 + Digging.toss + 0.05 && Double(off - asked) * Handy.frame < 1.7, "\(who): off after \(Double(off - asked) * Handy.frame) s and \(most) strokes")
        var speed = 0.0
        for i in 0..<90 {
            speed += ((i < 70 ? 1.6 : 0) - speed) * (1 - exp(-Handy.frame / 0.1))
            digger.step(at: speed)
        }
        let there = digger.looks.count
        var worst = (grip: Float(0), low: Float.infinity, near: Float.infinity, what: "")
        for (i, look) in digger.looks.enumerated() where i >= off && i < there {
            worst.grip = max(worst.grip, look.grips[0].off, look.grips[1].off)
            worst.low = min(worst.low, look.edge.y)
            guard i % 3 == 0 else { continue }
            let near = flesh.apart(look, look.spade(0, 0.02), look.spade(0, Spade.head))
            if near.off - Spade.thick / 2 < worst.near { (worst.near, worst.what) = (near.off - Spade.thick / 2, near.name) }
        }
        #expect(worst.grip < 0.02, "\(who): a hand is \(worst.grip) m off it")
        #expect(worst.low > 1.3, "\(who): the stone is only \(worst.low) m up")
        #expect(worst.near > 0, "\(who): it is \(-worst.near) m into the \(worst.what)")
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < there + 300 {}
        #expect(digger.hits.count == 2 && Double(digger.looks.count - there) * Handy.frame < 2, "\(who): \(Double(digger.looks.count - there) * Handy.frame) s until the next one")
        checkThatNothingJumps(digger, who, ", on to the next place", foot: 0.05)
        // And from there they put it away as ever.
        digger.person.finish()
        while digger.person.hands?.isAtWork == true, digger.looks.count < 3000 { digger.step() }
        #expect(!digger.person.isBusy && !digger.person.hasItAlong)
    }

    /// Whoever walks off on the way there puts it away.
    @Test func onTheWayThereTheyCanWalkOff() throws {
        let digger = try Digger(.man)
        digger.person.perform(.dig)
        while !digger.step(), digger.looks.count < 300 {}
        digger.person.takeAlong()
        while !digger.person.hasItAlong, digger.looks.count < 600 { digger.step() }
        digger.person.leave()
        #expect(!digger.person.hasItAlong)
        let from = digger.looks.count
        var speed = 0.0
        while digger.person.hands?.isAtWork == true, digger.looks.count < from + 300 {
            speed += (1.4 - speed) * (1 - exp(-Handy.frame / 0.1))
            digger.step(at: speed)
        }
        #expect(digger.looks.count < from + 120 && digger.hits.count == 1, "\(digger.looks.count - from) pictures")
        checkThatNothingJumps(digger, .man, ", off on the way there", foot: 0.05)
    }

    // MARK: - Off again

    /// **Whoever walks off puts it away as they go**, from wherever it is, and walks as anybody does.
    @Test(arguments: Person.Who.allCases) func whoWalksOffPutsItAwayAsTheyGo(_ who: Person.Who) throws {
        for after in [0.2, 0.6, 0.9, 1.3, 1.7, 1.9, 2.2, 2.7, 3.1, 3.5] {
            let digger = try Digger(who), plain = try Handy(who, tools: Set(Tool.allCases))
            plain.stand()
            digger.person.perform(.dig)
            for _ in 0..<Int(after / Handy.frame) {
                digger.step()
                plain.step()
            }
            let before = digger.hits.count, from = digger.looks.count
            digger.person.leave()
            var speed = 0.0
            for _ in 0..<170 {
                speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                digger.step(at: speed)
                plain.step(at: speed)
            }
            #expect(!digger.person.isBusy && digger.hits.count - before <= 1, "\(who), after \(after) s")
            // A boot stands where it came down, and that is not to the centimetre where somebody else's does.
            let legs = ["Thigh", "Calf", "Foot", "Toe"], names = digger.person.figure.bones.map(\.name)
            let apart = zip(digger.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }, isLeg = names.map { name in legs.contains { name.contains($0) } }
            let (leg, rest) = (zip(apart, isLeg).filter(\.1).map(\.0).max()!, zip(apart, isLeg).filter { !$0.1 }.map(\.0).max()!)
            #expect(rest < 0.01 && leg < 0.08, "\(who), after \(after) s: \(rest) m from how anybody walks, and \(leg) m with their legs")
            func worst(_ looks: [Handy.Look]) -> Float {
                ["R Hand", "L Hand"].map(digger.somebody.bone).map { joint in
                    let at = looks.map { $0.joints.places[joint] }, steps = zip(at, at.dropFirst()).map { $1 - $0 }
                    let starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
                    return starts[(from - 2)...].max()!
                }.max()!
            }
            #expect(worst(digger.looks) < max(worst(plain.looks), 0.03) * 1.2, "\(who), after \(after) s: a hand gives a start of \(worst(digger.looks)) m, and \(worst(plain.looks)) m if they only walk")
        }
    }

    /// **Afterwards they stand as before**, and the spade is where it was.
    @Test(arguments: Person.Who.allCases) func afterwardsTheyStandAsBefore(_ who: Person.Who) throws {
        let digger = try Digger(who), plain = try Handy(who, tools: Set(Tool.allCases))
        plain.stand()
        for _ in 0..<digger.dig(2, after: 2).count { plain.step() }
        let apart = zip(digger.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
        #expect(apart < 0.002, "\(apart) m")
        let (now, was) = (digger.looks.last!.spade, plain.looks.last!.spade)
        #expect(simd_distance(now.columns.3, was.columns.3) < 0.002 && simd_distance(now.columns.0, was.columns.0) < 0.002)
        #expect(digger.person.hands?.isAtWork == false && !digger.person.isBusy)
    }
}
