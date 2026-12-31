import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody with an axe at a tree, picture by picture. All of it is in their own space.
@MainActor private final class Feller {
    let somebody: Handy
    var person: Person { somebody.person }
    var looks: [Handy.Look] { somebody.looks }
    /// The middle of the trunk, as high as the notch, and how thick it is.
    let trunk: SIMD3<Float>, thick: Float

    /// - Parameter off: how far the trunk is from where it would be best.
    init(_ who: Person.Who, thick: Float = 0.15, off: SIMD3<Float> = .zero, slope: Float = 0) throws {
        somebody = try Handy(who)
        somebody.slope = slope
        let best = try #require(somebody.person.stand(by: Double(thick)))
        (self.thick, trunk) = (thick, SIMD3(Float(best.x), Chopping.high, Float(best.y)) + off)
        somebody.stand()
    }

    /// One picture.
    /// - Returns: whether it was a stroke.
    @discardableResult func step(at speed: Double = 0) -> Bool {
        somebody.step(aim: Hands.Aim(at: trunk, wide: thick), at: speed)
        if looks.last!.heard.hasStruck { hits.append(looks.count - 1) }
        return hits.last == looks.count - 1
    }

    /// From when they are asked for it until so many strokes later, and until the axe is on their back
    /// again and for as long after that.
    @discardableResult func fell(in strokes: Int = 2, watching: Bool = false, after: Double = 1.5) -> [Handy.Look] {
        person.perform(.chop)
        var left = strokes
        while left > 0, looks.count < 3000 {
            if step() { left -= 1 }
            if left == 0 { person.finish(watching: watching) }
        }
        while person.hands?.isAtWork == true, looks.count < 3000 { step() }
        for _ in 0..<Int(after / Handy.frame) { step() }
        return looks
    }

    /// In which pictures the edge has gone in.
    private(set) var hits: [Int] = []
}

private extension Handy.Look {
    /// What is there of the axe: so far out toward the edge, and so far up the handle.
    func axe(_ out: Float, _ up: Float, _ side: Float = 0) -> SIMD3<Float> { simd_make_float3(axe * SIMD4(out, up, side, 1)) }
    var edge: SIMD3<Float> { axe(Axe.edge, Axe.head) }
    /// How far up the handle each palm is, and how far off the middle of it: the right one first.
    var grips: [(up: Float, off: Float)] {
        palms.map { palm in
            let within = simd_make_float3(axe.inverse * SIMD4(palm, 1))
            return (within.y, simd_length(SIMD2(within.x, within.z)))
        }
    }
}

/// How a tree is felled, as it is seen.
@MainActor
struct ChoppingTests {
    /// Strokes from one picture to the next, a second.
    private func speeds(_ looks: [Handy.Look], _ of: (Handy.Look) -> SIMD3<Float>) -> [Float] {
        zip(looks, looks.dropFirst()).map { simd_distance(of($0), of($1)) / Float(Handy.frame) }
    }

    // MARK: - The axe and the tree

    /// **The edge is in the wood when it hits**, however thick the tree is, and if they do not stand
    /// quite where they should. Neither short of it nor behind it.
    @Test(arguments: Person.Who.allCases) func theEdgeIsInTheWoodWhenItHits(_ who: Person.Who) throws {
        for (thick, off, slope) in [(0.125, .zero, 0), (0.15, .zero, 0), (0.195, .zero, 0), (0.15, SIMD3(0.06, 0, 0.03), 0), (0.15, SIMD3(-0.06, 0, -0.04), 0), (0.15, SIMD3(0, 0.14, 0), 0), (0.15, SIMD3(0, -0.14, 0), 0), (0.15, .zero, 0.3), (0.15, .zero, -0.3)] as [(Float, SIMD3<Float>, Float)] {
            let feller = try Feller(who, thick: thick, off: off, slope: slope)
            feller.fell(in: 2, after: 0)
            #expect(feller.hits.count == 2)
            for hit in feller.hits {
                let edge = feller.looks[hit].edge, from = edge - feller.trunk, deep = thick - simd_length(SIMD2(from.x, from.z))
                #expect(abs(from.y) < 0.01 && deep > 0.01 && deep < 0.05, "\(who), \(thick) thick, \(off) off, rising \(slope): \(from) from the middle of it")
                // From the side and from above, and not flat against it.
                let way = simd_normalize(feller.looks[hit].axe(1, 0) - feller.looks[hit].axe(0, 0))
                #expect(simd_dot(way, simd_normalize(-from * SIMD3(1, 0, 1))) > 0.6 && way.y < -0.4, "\(way)")
            }
        }
    }

    /// Always the same place, or it would not get any deeper.
    @Test func everyStrokeIsInTheSameNotch() throws {
        let feller = try Feller(.man)
        feller.fell(in: 5, after: 0)
        let edges = feller.hits.map { feller.looks[$0].edge }
        #expect(edges.count == 5 && edges.allSatisfy { simd_distance($0, edges[0]) < 0.01 }, "\(edges)")
    }

    /// **It is fastest when it hits**, and then it is in the wood and stays there for a moment. A
    /// swing that slows down before it gets there has no weight.
    @Test(arguments: Person.Who.allCases) func itIsFastestWhenItHits(_ who: Person.Who) throws {
        let feller = try Feller(who)
        feller.fell(in: 3, after: 0)
        let speeds = speeds(feller.looks) { $0.edge }, hits = feller.hits
        for (n, hit) in hits.enumerated() {
            let before = speeds[(n == 0 ? hit - 40 : hits[n - 1] + 4)..<hit], last = before.suffix(3).max()!
            #expect(last > 7 && last == before.max()!, "\(who): \(last) m/s when it hits, and \(before.max()!) before that")
            // The last bit of the way in may take part of a picture.
            #expect(speeds[(hit + 1)..<(hit + 4)].max()! < 0.4, "\(who): it moves on at \(speeds[(hit + 1)..<(hit + 4)].max()!) m/s")
        }
    }

    /// **It goes round the tree and not through it**, and round themselves.
    @Test(arguments: Person.Who.allCases) func itGoesThroughNothing(_ who: Person.Who) throws {
        let feller = try Feller(who, thick: 0.17), head = feller.somebody.bone("Head"), neck = feller.somebody.bone("Neck"), pelvis = feller.somebody.bone("Pelvis")
        feller.fell(in: 3)
        var trunk = (off: Float.infinity, what: ""), face = trunk, body = trunk
        for (i, look) in feller.looks.enumerated() {
            // In the last picture before that it may be half way in.
            let isStuck = feller.hits.contains { i >= $0 - 1 && i < $0 + 25 }
            // Along the handle, and round the stone.
            let spots = stride(from: Float(0), through: Axe.long, by: 0.06).map { ("handle at \($0)", look.axe(0, $0)) } + [("edge", look.axe(Axe.edge, Axe.head)), ("back of the stone", look.axe(-0.04, Axe.head))]
            for (what, spot) in spots {
                let from = spot - feller.trunk, off = simd_length(SIMD2(from.x, from.z)) - feller.thick
                if !(isStuck && what == "edge"), off < trunk.off { trunk = (off, "the \(what) is \(-off) m in the tree in picture \(i), hits \(feller.hits)") }
                let skull = look.joints.places[head] + look.joints.turns[head].act(SIMD3(0.09, 0.02, 0)), near = simd_distance(spot, skull)
                if near < face.off { face = (near, "the \(what) is \(near) m from the middle of their head in picture \(i), hits \(feller.hits)") }
                let inside = distance(spot, look.joints.places[neck], look.joints.places[pelvis])
                if inside < body.off { body = (inside, "the \(what) is \(inside) m from their spine in picture \(i), hits \(feller.hits)") }
            }
        }
        #expect(trunk.off > -0.015, "\(who): \(trunk.what)")
        #expect(face.off > 0.15, "\(who): \(face.what)")
        #expect(body.off > 0.14, "\(who): \(body.what)")
    }

    // MARK: - The hands and the axe

    /// **Both hands are on the handle in every picture**, on level ground and on a slope, and the
    /// right one is always the one nearer to the stone. It goes up the handle as the axe goes up.
    @Test(arguments: Person.Who.allCases, [0, 0.3, -0.3] as [Float]) func bothHandsAreOnTheAxe(_ who: Person.Who, rising slope: Float) throws {
        let feller = try Feller(who, slope: slope)
        feller.fell(in: 3)
        let first = try #require(feller.hits.first), last = try #require(feller.hits.last)
        var most: (right: Float, left: Float) = (0, 0), ups: [Float] = []
        for (i, look) in feller.looks.enumerated() where i > first - 30 && i < last + 12 {
            let (right, left) = (look.grips[0], look.grips[1])
            most = (max(most.right, right.off), max(most.left, left.off))
            ups.append(right.up)
            #expect(right.up - left.up > 0.09 && left.up > 0.05 && right.up < Axe.head - 0.09, "picture \(i): the hands are at \(right.up) and \(left.up)")
        }
        #expect(most.right < 0.015 && most.left < 0.015, "\(who), rising \(slope): \(most) off it")
        #expect(ups.max()! - ups.min()! > 0.08, "from \(ups.min()!) to \(ups.max()!) up the handle")
    }

    /// **It hangs on their back until a hand has it**, and hangs there again once it lets go. It is
    /// where it was then, to a hair.
    @Test(arguments: Person.Who.allCases) func itStaysOnTheirBackUntilAHandHasIt(_ who: Person.Who) throws {
        let feller = try Feller(who), chest = feller.somebody.bone("Spine2")
        /// How it lies there, seen from their chest.
        func hung(_ look: Handy.Look) -> [SIMD3<Float>] {
            [SIMD3<Float>(0, 0, 0), SIMD3(0, Axe.long, 0), SIMD3(Axe.edge, Axe.head, 0)].map { look.joints.turns[chest].inverse.act(simd_make_float3(look.axe * SIMD4($0, 1)) - look.joints.places[chest]) }
        }
        feller.fell(in: 1)
        let was = hung(feller.looks[0]), off = feller.looks.map { look in zip(hung(look), was).map { simd_distance($0, $1) }.max()! }
        let first = try #require(off.firstIndex { $0 > 0.001 }), last = try #require(off.lastIndex { $0 > 0.001 })
        for i in [first - 1, last + 1] {
            let grip = feller.looks[i].grips[0]
            #expect(grip.off < 0.015 && grip.up > 0.05 && grip.up < 0.12, "in picture \(i) the hand is \(grip.off) m off it, \(grip.up) m up the handle")
        }
        #expect(feller.looks[first].heard.isAtIt || feller.looks[first - 1].heard.isAtIt, "they say so when they have it")
        #expect(feller.looks.filter(\.heard.isAtIt).count == 1)
        for look in feller.looks[first...last] { #expect(look.grips[0].off < 0.015, "it is in no hand, \(look.grips[0].off) m off") }
    }

    /// **Nothing is anywhere else from one picture to the next.** A stroke is fast, and it stops in
    /// the wood. Everything else begins and ends like something that weighs something.
    @Test(arguments: Person.Who.allCases) func nothingJumps(_ who: Person.Who) throws {
        let feller = try Feller(who)
        feller.fell(in: 3)
        checkThatNothingJumps(feller, who)
    }

    private func checkThatNothingJumps(_ feller: Feller, _ who: Person.Who, _ note: String = "") {
        let names = ["R Hand", "L Hand", "R Forearm", "L Forearm", "Head", "Pelvis"]
        let ways = names.map { name in (name, feller.looks.map { $0.joints.places[feller.somebody.bone(name)] }) } + [("stone", feller.looks.map { $0.axe(0, Axe.head) }), ("end of the handle", feller.looks.map { $0.axe(0, 0) })]
        for (name, at) in ways {
            let steps = zip(at, at.dropFirst()).map { $1 - $0 }, starts = [0] + zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, isBody = ["Head", "Pelvis"].contains(name)
            for isStroke in [false, true] {
                let when = steps.indices.filter { i in feller.hits.contains { i > $0 - 18 && i < $0 + 3 } == isStroke }
                let far = when.max { simd_length(steps[$0]) < simd_length(steps[$1]) }!, start = when.max { starts[$0] < starts[$1] }!
                #expect(simd_length(steps[far]) < (isBody ? 0.03 : isStroke ? 0.24 : 0.12), "\(who)\(note): the \(name) goes \(simd_length(steps[far])) m in picture \(far), hits \(feller.hits)")
                #expect(starts[start] < (isBody ? 0.012 : isStroke ? 0.25 : 0.03), "\(who)\(note): the \(name) gives a start of \(starts[start]) m in picture \(start), hits \(feller.hits)")
            }
        }
    }

    // MARK: - The rest of them

    /// **They stand where they stand.** Nobody chops with their feet sliding about.
    @Test(arguments: Person.Who.allCases, [0, 0.3, -0.3] as [Float]) func theirFeetStayWhereTheyAre(_ who: Person.Who, rising slope: Float) throws {
        let feller = try Feller(who, off: SIMD3(0.05, 0, 0.04), slope: slope), toes = ["R Toe0", "L Toe0"].map(feller.somebody.bone)
        feller.fell(in: 2)
        for toe in toes {
            let at = feller.looks.map { $0.joints.places[toe] * SIMD3(1, 0, 1) }, off = at.map { simd_distance($0, at[0]) }
            #expect(off.max()! < 0.015, "\(who), rising \(slope): \(off.max()!) m, in picture \(off.firstIndex(of: off.max()!)!) of \(off.count)")
        }
    }

    /// The whole of them is in it, and not only their arms: that is what makes it heavy.
    @Test(arguments: Person.Who.allCases) func theirWholeBodyIsInIt(_ who: Person.Who) throws {
        let feller = try Feller(who), right = feller.somebody.bone("R UpperArm"), left = feller.somebody.bone("L UpperArm"), pelvis = feller.somebody.bone("Pelvis"), neck = feller.somebody.bone("Neck")
        feller.fell(in: 3)
        let looks = Array(feller.looks[feller.hits[0]...feller.hits[2]]), across = looks.map { $0.joints.places[left] - $0.joints.places[right] }
        let turned = across.map { atan2(-$0.z, $0.x) }, over = looks.map { $0.joints.places[neck].z - $0.joints.places[pelvis].z }, hips = looks.map { $0.joints.places[pelvis] }
        #expect(turned.max()! - turned.min()! > 0.7, "their shoulders turn by \(turned.max()! - turned.min()!)")
        #expect(over.max()! - over.min()! > 0.12, "they lean over by \(over.max()! - over.min()!) m")
        #expect(hips.map { simd_distance($0, hips[0]) }.max()! > 0.04, "their hips move by \(hips.map { simd_distance($0, hips[0]) }.max()!) m")
    }

    /// **Their eyes are on the notch**, and not up in the sky with the axe.
    @Test(arguments: Person.Who.allCases) func theyLookAtWhatTheyHit(_ who: Person.Who) throws {
        let feller = try Feller(who), head = feller.somebody.bone("Head")
        feller.fell(in: 3)
        let ease = feller.looks[0].joints.turns[head].inverse
        var worst: (up: Float, aside: Float) = (-1, 0)
        for look in feller.looks[feller.hits[0]...feller.hits[2]] {
            let face = (look.joints.turns[head] * ease).act(SIMD3(0, 0, 1)), way = feller.trunk - look.joints.places[head]
            worst = (max(worst.up, asin(face.y)), max(worst.aside, abs(atan2(face.x, face.z) - atan2(way.x, way.z))))
        }
        #expect(worst.up < 0 && worst.aside < 0.3, "\(who): up by \(worst.up), and \(worst.aside) to the side of it")
    }

    /// An elbow bends the one way, and only so far.
    @Test(arguments: Person.Who.allCases) func anElbowIsAHinge(_ who: Person.Who) throws {
        let feller = try Feller(who)
        var aside: Float = 0, bent: (least: Float, most: Float) = (0, -.pi)
        for look in feller.fell(in: 2) {
            for side in ["R", "L"] {
                let turn = look.joints.turns[feller.somebody.bone(side + " UpperArm")].inverse * look.joints.turns[feller.somebody.bone(side + " Forearm")]
                let angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
                aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
                bent = (min(bent.least, angle), max(bent.most, angle))
            }
        }
        #expect(aside < 0.02 && bent.most < 0.02 && bent.least > -2.65, "\(aside) aside, \(bent)")
    }

    /// **And a wrist bends no farther than a wrist does**, and no forearm turns farther than from the palm
    /// up to the palm down. In both of them the thumb is on the side to which the elbow bends when it
    /// is not turned at all.
    @Test(arguments: Person.Who.allCases) func noWristIsBroken(_ who: Person.Who) throws {
        let feller = try Feller(who)
        var bent: [String: (Float, Int)] = [:], rolled = bent
        for (i, look) in feller.fell(in: 2).enumerated() {
            for (side, out) in [("R", 1), ("L", -1)] as [(String, Float)] {
                let within = look.joints.turns[feller.somebody.bone(side + " Forearm")].inverse * look.joints.turns[feller.somebody.bone(side + " Hand")]
                let bend = acos(min(max(within.act(SIMD3(1, 0, 0)).x, -1), 1)), roll = remainder(2 * atan2(within.imag.x, within.real) - out * .pi / 2, 2 * .pi)
                if bend > bent[side]?.0 ?? 0 { bent[side] = (bend, i) }
                if abs(roll) > abs(rolled[side]?.0 ?? 0) { rolled[side] = (roll, i) }
            }
        }
        #expect(bent.values.allSatisfy { $0.0 < 0.95 }, "\(who): bent by \(bent), hits \(feller.hits)")
        #expect(rolled.values.allSatisfy { abs($0.0) < 1.75 }, "\(who): turned by \(rolled), hits \(feller.hits)")
    }

    // MARK: - How many, and when

    /// **One stroke after the other, without a break**, a little more than a second each, and each of
    /// them is said once.
    @Test(arguments: Person.Who.allCases) func oneStrokeAfterTheOther(_ who: Person.Who) throws {
        let feller = try Feller(who)
        feller.fell(in: 6)
        let hits = feller.hits, apart = zip(hits, hits.dropFirst()).map { Double($1 - $0) * Handy.frame }
        #expect(hits.count == 6 && Double(hits[0]) * Handy.frame < 2.1, "the first of them after \(Double(hits[0]) * Handy.frame) s")
        #expect(apart.allSatisfy { (1.15...1.4).contains($0) }, "\(apart)")
    }

    /// However long a picture takes, none of them is missed.
    @Test(arguments: [0.1, 0.05, 1.0 / 120]) func noStrokeIsMissed(at frame: Double) throws {
        let person = try #require(Person(.woman, in: .module)), best = try #require(person.stand(by: 0.15)), aim = Hands.Aim(at: SIMD3(Float(best.x), Chopping.high, Float(best.y)), wide: 0.15)
        person.perform(.chop)
        var hits = 0
        for _ in 0..<Int(6 / frame) { hits += person.live(travelled: 0, seconds: frame, gaze: 0, aim: aim, on: { _ in 0 }).hasStruck ? 1 : 0 }
        // The first after less than two seconds, and then one every second and a quarter.
        #expect(hits == 4, "\(hits)")
    }

    /// **Asked to stop, they stop.** A stroke that is on its way they finish, because nobody can hold
    /// one back; and then the axe goes back to where it was.
    @Test(arguments: Person.Who.allCases) func askedToStopTheyStop(_ who: Person.Who) throws {
        for after in [0.2, 0.5, 0.8, 1.2, 1.7, 2.0, 2.4, 2.8] {
            let feller = try Feller(who)
            feller.person.perform(.chop)
            for _ in 0..<Int(after / Handy.frame) { feller.step() }
            let before = feller.hits.count
            feller.person.finish()
            let from = feller.looks.count
            while feller.person.hands?.isAtWork == true, feller.looks.count < 1000 { feller.step() }
            let took = Double(feller.looks.count - from) * Handy.frame
            #expect(feller.hits.count - before <= 1 && took < 2.6, "\(who), after \(after) s: \(feller.hits.count - before) more, and \(took) s until it is on their back")
            for _ in 0..<90 { feller.step() }
            #expect(feller.hits.count - before <= 1 && !feller.person.isBusy)
        }
    }

    /// **Asked again, they go on from where they are.** As long as they have it in front of them they do not fetch it from their
    /// back once more, and what is on its way there gets there first.
    @Test(arguments: Person.Who.allCases, [0.1, 0.45, 0.8, 1.1]) func askedAgainTheyGoOn(_ who: Person.Who, after pause: Double) throws {
        let feller = try Feller(who)
        feller.person.perform(.chop)
        while !feller.step(), feller.looks.count < 300 {}
        feller.person.finish()
        for _ in 0..<Int(pause / Handy.frame) { feller.step() }
        let from = feller.looks.count
        feller.person.perform(.chop)
        while !feller.step(), feller.looks.count < from + 300 {}
        #expect(feller.hits.count == 2)
        let took = Double(feller.looks.count - from) * Handy.frame, isBack = feller.looks[from...].contains { $0.axe(0, Axe.head).z < -0.1 && $0.axe(0, 0).z < -0.1 }
        #expect(isBack == (pause > 0.6) && took < (isBack ? 2.8 : 1.7), "\(who), after \(pause) s: \(took) s until the next one, \(isBack ? "from their back" : "from in front of them")")
        checkThatNothingJumps(feller, who, ", asked again after \(pause) s")
    }

    /// When the tree goes over they watch it, and have the axe in their hands for that long.
    @Test(arguments: Person.Who.allCases) func theyWatchItFall(_ who: Person.Who) throws {
        let feller = try Feller(who), chest = feller.somebody.bone("Spine2")
        feller.fell(in: 1, watching: true)
        let after = Array(feller.looks[(feller.hits[0])...].prefix(Int(3 / Handy.frame)))
        #expect(after.dropFirst(30).allSatisfy { $0.grips[0].off < 0.015 && $0.axe(0, 0).z > $0.joints.places[chest].z }, "it is in front of them")
        // It is out of the tree by then.
        let edge = after[60].edge - feller.trunk
        #expect(simd_length(SIMD2(edge.x, edge.z)) > feller.thick + 0.05)
    }

    // MARK: - Off again

    /// **Whoever walks off puts it away as they go**, from wherever it is, and walks as anybody does.
    @Test(arguments: Person.Who.allCases) func whoWalksOffPutsItAwayAsTheyGo(_ who: Person.Who) throws {
        for after in [0.2, 0.6, 0.9, 1.3, 1.6, 1.8, 2.1, 2.6, 3.0] {
            let feller = try Feller(who), plain = try Handy(who)
            plain.stand()
            feller.person.perform(.chop)
            for _ in 0..<Int(after / Handy.frame) {
                feller.step()
                plain.step()
            }
            let before = feller.hits.count, from = feller.looks.count
            feller.person.leave()
            var speed = 0.0
            for _ in 0..<150 {
                speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                feller.step(at: speed)
                plain.step(at: speed)
            }
            #expect(!feller.person.isBusy)
            // One that was as good as there: see `whatIsAsGoodAsThereStillHits`.
            let late = feller.hits.dropFirst(before)
            #expect(late.count <= 1 && late.allSatisfy { $0 < from + 6 }, "\(who), after \(after) s: a stroke at a tree they have left")
            // A boot stands where it came down, and that is not to the centimetre where somebody else's does.
            let legs = ["Thigh", "Calf", "Foot", "Toe"], names = feller.person.figure.bones.map(\.name)
            let apart = zip(feller.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }, isLeg = names.map { name in legs.contains { name.contains($0) } }
            let (leg, rest) = (zip(apart, isLeg).filter(\.1).map(\.0).max()!, zip(apart, isLeg).filter { !$0.1 }.map(\.0).max()!)
            #expect(rest < 0.01 && leg < 0.08, "\(who), after \(after) s: \(rest) m from how anybody walks, and \(leg) m with their legs")
            /// The hardest start of a hand from then on. Walking has some, too, and a stroke that hits ends
            /// at once.
            func worst(_ looks: [Handy.Look]) -> Float {
                ["R Hand", "L Hand"].map(feller.somebody.bone).map { joint in
                    let at = looks.map { $0.joints.places[joint] }, steps = zip(at, at.dropFirst()).map { $1 - $0 }
                    let starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
                    return starts.indices.filter { n in n >= from - 2 && !late.contains { abs(n + 1 - $0) <= 1 } }.map { starts[$0] }.max()!
                }.max()!
            }
            #expect(worst(feller.looks) < max(worst(plain.looks), 0.03) * 1.1, "\(who), after \(after) s: a hand gives a start of \(worst(feller.looks)) m, and \(worst(plain.looks)) m if they only walk")
        }
    }

    /// **A stroke that is as good as there still hits**, though they walk off: nobody can stop an axe a
    /// hand's breadth from the wood. Any other does not get there. What goes into the tree without a
    /// sound is wrong either way.
    @Test(arguments: Person.Who.allCases) func whatIsAsGoodAsThereStillHits(_ who: Person.Who) throws {
        let usual = try Feller(who)
        usual.fell(in: 2, after: 0)
        let hit = usual.hits[1]
        for early in [1, 2, 3, 5, 7, 9, 12, 16, 20, 26] {
            let feller = try Feller(who)
            feller.person.perform(.chop)
            for _ in 0...(hit - early) { feller.step() }
            feller.person.leave()
            for _ in 0..<60 { feller.step() }
            let deep = feller.looks[(hit - early)...].map { look -> Float in
                let from = look.edge - feller.trunk
                return feller.trunk.y + 0.1 > look.edge.y ? feller.thick - simd_length(SIMD2(from.x, from.z)) : -1
            }.max()!
            let hasHit = feller.hits.count == 2
            #expect(hasHit || early > 3, "\(who), \(early) pictures before it hits: it does not")
            #expect(!hasHit || early < 9, "\(who), \(early) pictures before it hits: it still does")
            #expect(hasHit ? deep > 0.01 : deep < 0.004, "\(who), \(early) pictures before it hits: \(deep) m deep, and \(hasHit ? "a stroke" : "no stroke")")
        }
    }

    /// **Afterwards they stand as before**, and the axe is where it was.
    @Test(arguments: Person.Who.allCases) func afterwardsTheyStandAsBefore(_ who: Person.Who) throws {
        let feller = try Feller(who), plain = try Handy(who)
        plain.stand()
        for _ in 0..<feller.fell(in: 2, after: 2).count { plain.step() }
        let apart = zip(feller.looks.last!.joints.places, plain.looks.last!.joints.places).map { simd_distance($0, $1) }.max()!
        #expect(apart < 0.002, "\(apart) m")
        let (now, was) = (feller.looks.last!.axe, plain.looks.last!.axe)
        #expect(simd_distance(now.columns.3, was.columns.3) < 0.002 && simd_distance(now.columns.0, was.columns.0) < 0.002)
        #expect(feller.person.hands?.isAtWork == false && !feller.person.isBusy)
    }
}
