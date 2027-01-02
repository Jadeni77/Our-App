import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// A piece of meat on a stick in somebody's hands, picture by picture: over the flames until it is brown, and then to their mouth.
@MainActor
struct RoastingTests {
    /// Somebody who does that, as far from the fire as the engine has them get down at it.
    @MainActor private final class Cook {
        /// What there is to see in one picture.
        struct Look {
            var look: Handy.Look
            /// How the stick lies, and the meat, if there is any, how brown that is, how often they have bitten into it, and what is left of it.
            let stick: simd_float4x4?, meat: simd_float4x4?, brown: Float, eaten: Int, piece: SCNGeometry?, isShown: Bool
            /// Whether there is anything else in their hand.
            let hasMore: Bool
            let mouth: SIMD3<Float>
            var time: Double { look.time }
            /// That far up the stick, and how long that is.
            func at(_ up: Float) -> SIMD3<Float> { simd_make_float3(stick! * SIMD4(0, up, 0, 1)) }
            var long: Float { stick == nil ? 0 : simd_distance(at(0), at(Spit.long)) }
            var middle: SIMD3<Float>? { meat.map { simd_make_float3($0.columns.3) } }
            /// The side of the meat that they bite into.
            var side: SIMD3<Float>? { meat.map { simd_make_float3($0 * SIMD4(Spit.half.x, 0, 0, 1)) } }
        }
        let somebody: Handy, flames = SIMD3<Float>(0, Float(FireKit.flames.above), Float(PlayerNode.arm + FireKit.flames.into))
        private(set) var looks: [Look] = []
        var person: Person { somebody.person }
        var harness: Harness { somebody.harness }
        var isAtIt: Bool { person.hands?.isAtWork == true }

        init(_ who: Person.Who, _ food: Supply = .meat) throws {
            somebody = try Handy(who)
            harness.show(Stock(wood: 3, stone: 1, meat: 3), tools: [.axe, .spear])
            harness.food = food
            somebody.stand()
        }

        func step(at speed: Double = 0) {
            somebody.step(aim: Hands.Aim(at: flames, along: SIMD3(0, -0.25, 1)), at: speed)
            let look = somebody.looks.last!, head = somebody.bone("Head"), roast = harness.roast, isThere = !harness.meat.isHidden
            looks.append(Look(look: look, stick: roast?.stick, meat: isThere ? harness.meat.simdTransform : nil, brown: roast?.brown ?? 0, eaten: roast?.eaten ?? 0, piece: isThere ? harness.meat.geometry : nil,
                              isShown: !harness.spit.isHidden, hasMore: person.hands?.thing != nil, mouth: look.joints.places[head] + look.joints.turns[head].act(SIMD3(0.044, 0.118, 0))))
        }

        /// All of it. Whoever leaves walks off from it that long after they were asked, as fast as anybody does.
        func roast(leaving: Double? = nil) {
            person.perform(.roast)
            var speed = 0.0
            repeat {
                if let leaving, Double(looks.count) * Handy.frame >= leaving {
                    person.leave()
                    speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085))
                }
                step(at: speed)
            } while (isAtIt || person.isBusy) && looks.count < 700
            // Before the stick is in front of them nobody knows yet how long that takes.
            guard let first = looks.firstIndex(where: { $0.look.heard.isAtIt }) else { return }
            for i in looks.indices { looks[i].look.time = Double(i - first) * Handy.frame }
        }
        /// The picture so long after the stick was in front of them.
        func at(_ time: Double) throws -> Look { try #require(looks.first { $0.time > time - 1e-3 }) }
    }
    /// Until the stick is so short that it is as good as in the bundle.
    private static let short: Float = 0.3

    /// The picture in which something is the farthest off, of all of them.
    private struct Worst {
        private(set) var off: Float = 0, when = 0.0
        mutating func see(_ off: Float, _ when: Double) { if off > self.off { (self.off, self.when) = (off, when) } }
    }

    /// There is less of it after every bite, and with the last one it is gone.
    @Test(arguments: [Supply.meat, .fish, .root]) func everyBiteTakesSomethingOff(_ food: Supply) throws {
        /// How much is inside of it, in cubic centimetres.
        func much(_ mesh: MeshPack.Mesh) -> Float {
            abs(stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { sum, n in
                let (a, b, c) = (mesh.points[Int(mesh.indices[n])], mesh.points[Int(mesh.indices[n + 1])], mesh.points[Int(mesh.indices[n + 2])])
                return sum + simd_dot(a, simd_cross(b, c)) / 6
            }) * 1e6
        }
        let root = try #require(MeshPack(named: "root", in: .module)?.mesh("root")), fish = try #require(MeshPack(named: "fish", in: .module)?.mesh("fish"))
        let pieces = food == .root ? Spit.roots(root) : food == .fish ? Spit.fish(fish) : Spit.pieces, all = pieces.map(much)
        #expect(all.count == Roasting.bites.count && zip(all, all.dropFirst()).allSatisfy { $0 * 0.93 > $1 }, "\(all)")
    }

    /// A root is on the stick as it was in the ground: long, with the stick through it and out again at the point. Wherever they have bitten into it nobody sees its skin any more, and nothing
    /// is out where it was not before.
    @Test func aRootIsOnItLengthwise() throws {
        let root = try #require(MeshPack(named: "root", in: .module)?.mesh("root")), pieces = Spit.roots(root), whole = pieces[0]
        let low = whole.points.reduce(whole.points[0], simd_min), high = whole.points.reduce(whole.points[0], simd_max), size = high - low
        #expect(size.y > 2 * max(size.x, size.z) && (0.10...0.15).contains(size.y) && abs(low.y + high.y) < 0.01, "\(size)")
        #expect(Spit.meat + high.y < Spit.long && Spit.meat + high.y > Spit.long - 0.03 && simd_length(SIMD2(low.x + high.x, low.z + high.z)) < 0.012)
        #expect(whole.extras.allSatisfy { $0.y == 0 })
        for (n, piece) in pieces.enumerated().dropFirst() {
            let eaten = piece.points.indices.filter { piece.extras[$0].y > 0.5 }
            #expect(eaten.count > 30 * n && eaten.allSatisfy { simd_distance(piece.points[$0], whole.points[$0]) > 0.0005 })
            #expect(piece.points.indices.allSatisfy { hypot(piece.points[$0].x, piece.points[$0].z) <= hypot(whole.points[$0].x, whole.points[$0].z) + 1e-5 })
            #expect(piece.normals.allSatisfy { abs(simd_length($0) - 1) < 0.01 })
            // The light falls into a bite as it is now, and not as if its skin was still there.
            let bitten = Set(eaten), sides = stride(from: 0, to: piece.indices.count - 2, by: 3).map { side in (0..<3).map { Int(piece.indices[side + $0]) } }.filter { $0.allSatisfy(bitten.contains) }
            let faces = sides.map { side -> Float in
                let out = simd_normalize(simd_cross(piece.points[side[1]] - piece.points[side[0]], piece.points[side[2]] - piece.points[side[0]]))
                return side.reduce(0) { $0 + simd_dot(piece.normals[$1], out) / 3 }
            }
            #expect(faces.reduce(0, +) / Float(faces.count) > 0.55, "\(faces.reduce(0, +) / Float(faces.count))")
        }
    }

    /// A fish is on the stick lengthwise too, with its head up, and the stick does not come out of it anywhere.
    @Test func aFishIsOnItLengthwise() throws {
        let fish = try #require(MeshPack(named: "fish", in: .module)?.mesh("fish")), whole = Spit.fish(fish)[0]
        let low = whole.points.reduce(whole.points[0], simd_min), high = whole.points.reduce(whole.points[0], simd_max), size = high - low
        #expect(size.y > 2 * max(size.x, size.z) && (0.25...0.31).contains(size.y), "\(size)")
        #expect(Spit.meat + high.y > Spit.long && Spit.meat + high.y < Spit.long + 0.04)
        func thick(_ from: Float, _ to: Float) -> Float { whole.points.filter { $0.y >= from && $0.y < to }.map { abs($0.z) }.max() ?? 0 }
        #expect(thick(0.02, 0.10) > 2 * thick(-0.16, -0.08), "\(thick(0.02, 0.10)) m at the front and \(thick(-0.16, -0.08)) m at the back")
        for step in -6..<4 {
            let from = Float(step) * 0.02, slice = whole.points.filter { $0.y >= from && $0.y < from + 0.02 }.map(\.x)
            #expect((slice.min() ?? 0) < -Spit.thick / 2 && (slice.max() ?? 0) > Spit.thick / 2, "\(slice.min() ?? 0) to \(slice.max() ?? 0) m, \(from) m from the middle")
        }
    }

    // MARK: - One thing after the other

    /// **First it is red, then it is brown, and then there is less and less of it.** After the last bite there is nothing on the stick, and in the end no stick.
    @Test(arguments: Person.Who.allCases, [Supply.meat, .fish, .root]) func itIsRoastedAndEaten(who: Person.Who, food: Supply) throws {
        let cook = try Cook(who, food)
        cook.roast()
        let shown = cook.looks.filter(\.isShown)
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0.brown <= $1.brown && $0.eaten <= $1.eaten })
        #expect(try cook.at(Roasting.over.lowerBound).brown == 0 && cook.at(2.9).brown > 0.3 && cook.at(2.9).brown < 0.7)
        #expect(try cook.at(Roasting.over.upperBound + 0.02).brown == 1, "it is not done when they take it away from there")
        // It is there from when they have it out of the sack until the last bite, and with each of them it is another piece.
        let there = cook.looks.indices.filter { cook.looks[$0].meat != nil }, pieces = there.map { ObjectIdentifier(cook.looks[$0].piece!) }
        #expect(there == Array(there.first!...there.last!) && abs(cook.looks[there.first!].time - Roasting.taken) < 0.02 && abs(cook.looks[there.last!].time - Roasting.bites.last!) < 0.02)
        #expect(Set(pieces).count == 3 && zip(pieces, pieces.dropFirst()).filter { $0 != $1 }.count == 2)
        for (n, time) in Roasting.bites.enumerated() { #expect(try cook.at(time - 0.02).eaten == n && cook.at(time + 0.02).eaten == n + 1) }
        #expect(!cook.isAtIt && cook.harness.roast == nil && cook.harness.spit.isHidden && cook.harness.meat.isHidden)
        #expect((7.5...10).contains(Double(cook.looks.count) * Handy.frame), "\(Double(cook.looks.count) * Handy.frame) s")
    }

    /// And the next one is red and whole again.
    @Test func theNextPieceIsRedAndWholeAgain() throws {
        let cook = try Cook(.woman)
        func look() throws -> (brown: Float, piece: ObjectIdentifier) {
            let piece = try #require(cook.harness.meat.geometry), brown = try #require(piece.firstMaterial?.value(forKey: "roastLook") as? NSValue)
            return (Float(brown.scnVector4Value.x), ObjectIdentifier(piece))
        }
        var firsts: [(brown: Float, piece: ObjectIdentifier)] = []
        for _ in 0..<2 {
            cook.somebody.stand()
            cook.person.perform(.roast)
            repeat { cook.step() } while cook.looks.last!.meat == nil
            firsts.append(try look())
            while cook.isAtIt { cook.step() }
            #expect(try look().brown == 1 && look().piece != firsts[0].piece)
        }
        #expect(firsts.allSatisfy { $0.brown == 0 && $0.piece == firsts[0].piece })
    }

    /// After a root it is meat again if that is what they have asked for, and the other way round. Each of them has a paint of its own, and that says how done it is.
    @Test func whatIsOnItIsWhatTheyRoast() throws {
        let cook = try Cook(.man)
        func look() throws -> (piece: ObjectIdentifier, paint: ObjectIdentifier, done: Float) {
            let piece = try #require(cook.harness.meat.geometry), paint = try #require(piece.firstMaterial), done = try #require(paint.value(forKey: "roastLook") as? NSValue)
            return (ObjectIdentifier(piece), ObjectIdentifier(paint), Float(done.scnVector4Value.x))
        }
        var firsts: [ObjectIdentifier] = [], paints: [ObjectIdentifier] = []
        for food in [Supply.root, .meat, .root, .fish] {
            cook.somebody.stand()
            cook.harness.food = food
            cook.person.perform(.roast)
            repeat { cook.step() } while cook.looks.last!.meat == nil
            let first = try look()
            firsts.append(first.piece)
            paints.append(first.paint)
            #expect(first.done == 0)
            while cook.harness.roast?.eaten == 0 { cook.step() }
            let bitten = try look()
            #expect(bitten.done == 1 && bitten.paint == first.paint && bitten.piece != first.piece)
            while cook.isAtIt { cook.step() }
        }
        #expect(firsts[0] == firsts[2] && paints[0] == paints[2] && Set(firsts).count == 3 && Set(paints).count == 3)
    }

    /// The stick comes out of the bundle and gets longer on the way to the front, and it goes back in there.
    @Test(arguments: Person.Who.allCases) func theStickIsOneOfTheirs(who: Person.Who) throws {
        let cook = try Cook(who)
        cook.roast()
        let shown = cook.looks.filter(\.isShown), first = try #require(shown.first), last = try #require(shown.last), chest = cook.somebody.bone("Spine2")
        for look in [first, last] {
            let load = try #require(cook.harness.loads[.bundle]).simdTransform, top = simd_make_float3(load * SIMD4(Harness.top, 1))
            let there = look.look.joints.places[chest] + look.look.joints.turns[chest].act(top)
            #expect(look.long < 0.15 && simd_distance(look.look.palms[0], there) < 0.12 && distance(there, look.at(0), look.at(Spit.long)) < 0.12, "it is \(look.long) m long, after \(look.time) s")
        }
        #expect(try abs(cook.at(0).long - Spit.long) < 0.001 && abs(cook.at(Roasting.beside).long - Spit.long) < 0.001)
        var worst = Worst()
        for (was, now) in zip(shown, shown.dropFirst()) { worst.see(abs(now.long - was.long), now.time) }
        #expect(worst.off < 0.14, "it is \(worst.off) m longer or shorter in one picture after \(worst.when) s")
    }

    /// **Nothing is anywhere else all at once**, and the right hand has the stick all the time.
    @Test(arguments: Person.Who.allCases) func theRightHandHasTheStick(who: Person.Who) throws {
        let cook = try Cook(who), hand = cook.somebody.bone("R Hand")
        cook.roast()
        let shown = cook.looks.filter(\.isShown)
        var (palm, thumb, step, meat) = (Worst(), Worst(), Worst(), Worst())
        for look in shown {
            palm.see(distance(look.look.palms[0], look.at(0), look.at(Spit.long)), look.time)
            thumb.see(acos(simd_dot(look.look.joints.turns[hand].act(SIMD3(0, 0, 1)), simd_make_float3(simd_normalize(look.stick!.columns.1)))), look.time)
        }
        for (was, now) in zip(shown, shown.dropFirst()) {
            for up in [0, Spit.long] { step.see(simd_distance(now.at(up), was.at(up)), now.time) }
            if let a = was.middle, let b = now.middle { meat.see(simd_distance(a, b), now.time) }
        }
        let more = cook.looks.filter { $0.hasMore }.count
        #expect(more == 0, "and there is something else in it as well")
        #expect(palm.off < 0.02, "it is \(palm.off) m from their palm after \(palm.when) s")
        #expect(thumb.off < 0.65, "it lies \(thumb.off) rad across their fingers after \(thumb.when) s")
        #expect(step.off < 0.125, "an end of it goes \(step.off) m in one picture after \(step.when) s")
        #expect(meat.off < 0.06, "the meat goes \(meat.off) m in one picture after \(meat.when) s")
    }

    /// **The meat comes out of the sack with the left hand**, and that puts it onto the stick, from the end of it to where it stays.
    @Test(arguments: Person.Who.allCases) func theMeatComesWithTheLeftHand(who: Person.Who) throws {
        let cook = try Cook(who), pelvis = cook.somebody.bone("Pelvis")
        cook.roast()
        let first = try #require(cook.looks.first { $0.meat != nil }), sack = try #require(cook.harness.loads[.sack]).simdTransform
        let there = first.look.joints.places[pelvis] + first.look.joints.turns[pelvis].act(simd_make_float3(sack.columns.3))
        #expect(simd_distance(first.middle!, there) < 0.25, "it is \(simd_distance(first.middle!, there)) m from the sack")
        var (off, aside, high) = (Worst(), Worst(), Worst())
        for look in cook.looks where look.middle != nil && look.time < Roasting.point { off.see(simd_distance(look.middle!, look.look.palms[1]), look.time) }
        #expect(off.off < 0.13, "it is \(off.off) m from the hand after \(off.when) s")
        // Its point is where the meat begins, and then all of it goes onto it.
        func up(_ look: Cook.Look) -> Float { simd_dot(look.middle! - look.at(0), simd_make_float3(look.stick!.columns.1)) }
        #expect(try abs(up(cook.at(Roasting.point)) - Spit.long - Spit.half.y) < 0.01)
        for look in cook.looks where look.middle != nil && look.time > Roasting.point {
            aside.see(distance(look.middle!, look.at(-1), look.at(2)), look.time)
            if look.time > Roasting.on { high.see(abs(up(look) - Spit.meat), look.time) }
        }
        #expect(aside.off < 0.001 && high.off < 0.001, "it is \(aside.off) m beside the stick after \(aside.when) s, and \(high.off) m from where it stays after \(high.when) s")
        #expect(try simd_distance(cook.at(Roasting.on).middle!, cook.at(Roasting.on).look.palms[1]) < 0.15, "nobody has put it there")
    }

    // MARK: - At the fire

    /// **It is over the flames**, all of the time that it takes, and they turn it there, first to the one side and then to the other. Their hand is not.
    @Test(arguments: Person.Who.allCases) func itIsOverTheFlames(who: Person.Who) throws {
        let cook = try Cook(who), fire = Float(PlayerNode.arm + FireKit.radius)
        cook.roast()
        let during = cook.looks.filter { Roasting.over.contains($0.time) }
        var turned: [Float] = [], (off, hot) = (Worst(), Worst())
        for look in during {
            off.see(simd_distance(look.middle!, cook.flames), look.time)
            hot.see(1 / simd_distance(SIMD2(look.look.palms[0].x, look.look.palms[0].z), SIMD2(0, fire)), look.time)
            let along = simd_normalize(simd_make_float3(look.stick!.columns.1)), side = simd_make_float3(look.meat!.columns.0), right = simd_normalize(simd_cross(along, SIMD3(0, 1, 0)))
            turned.append(atan2(simd_dot(side, simd_cross(right, along)), simd_dot(side, right)))
        }
        #expect(off.off < 0.07, "it is \(off.off) m from the flames after \(off.when) s")
        #expect(1 / hot.off > 0.5, "their hand is \(1 / hot.off) m from the middle of the fire after \(hot.when) s")
        let whole = turned.max()! - turned.min()!, ways = zip(turned.dropFirst(), turned).map { $0 > $1 }
        #expect(whole > 1 && whole < 1.3 && zip(ways, ways.dropFirst()).filter { $0 != $1 }.count >= 3, "\(whole) rad")
    }

    /// They look at it as long as it is there, and their other hand is on their thigh.
    @Test(arguments: Person.Who.allCases) func theyWaitForIt(who: Person.Who) throws {
        let cook = try Cook(who), head = cook.somebody.bone("Head"), (hip, knee) = (cook.somebody.bone("L Thigh"), cook.somebody.bone("L Calf"))
        let ease = cook.person.figure.joints(of: cook.person.figure.clips["idle"]!.pose(at: 0)).turns[head]
        cook.roast()
        var (past, near, far) = (Worst(), Worst(), Worst())
        for time in stride(from: Roasting.over.lowerBound, to: Roasting.over.upperBound, by: 0.3) {
            let look = try cook.at(time), joints = look.look.joints, face = joints.turns[head].act(ease.inverse.act(SIMD3(0, 0, 1))), way = simd_normalize(look.middle! - joints.places[head])
            past.see(acos(simd_dot(face, way)), time)
        }
        #expect(past.off < 0.27, "they look \(past.off) rad past it after \(past.when) s")
        for look in cook.looks where look.time > Roasting.on + 0.6 && look.time < Roasting.back {
            let off = distance(look.look.palms[1], look.look.joints.places[hip], look.look.joints.places[knee])
            near.see(1 / off, look.time)
            far.see(off, look.time)
        }
        #expect(1 / near.off > 0.05 && far.off < 0.13, "their left hand is from \(1 / near.off) to \(far.off) m from their thigh")
    }

    /// **They bite into the side that is toward them**, with their teeth at it, and in between they take it a little way off.
    @Test(arguments: Person.Who.allCases) func theyBiteIntoIt(who: Person.Who) throws {
        let cook = try Cook(who)
        cook.roast()
        for time in Roasting.bites {
            let look = try cook.at(time - 0.02), off = simd_distance(look.side!, look.mouth), before = try cook.at(time - 0.25)
            #expect(off < 0.015, "it is \(off) m from their mouth at \(time) s")
            #expect(simd_dot(simd_normalize(simd_make_float3(look.meat!.columns.0)), simd_normalize(look.mouth - look.middle!)) > 0.85, "they bite into another side of it")
            #expect(simd_distance(before.side!, before.mouth) > off + 0.05)
        }
    }

    /// **Nothing of it is in them**, on none of its ways.
    @Test(arguments: Person.Who.allCases) func itIsNotInThem(who: Person.Who) throws {
        let cook = try Cook(who), flesh = Flesh(cook.somebody)
        cook.roast()
        var near = (off: Float.infinity, what: "")
        for look in cook.looks where look.isShown && look.long > Self.short {
            let apart = flesh.apart(look.look, look.at(0), look.at(Spit.long))
            if apart.off < near.off { near = (apart.off, "\(apart.off) m from the \(apart.name) after \(look.time) s") }
        }
        #expect(near.off > Spit.thick, "\(near.what)")
        // On its way back it is well past their face before it goes over their shoulder.
        let beside = try cook.at(Roasting.beside), face = flesh.apart(beside.look, beside.at(0), beside.at(Spit.long)).off
        #expect(face > 0.18, "\(face) m")
    }

    // MARK: - And away from there

    /// **Whoever walks off takes it along**, whenever that is, and past their face: the meat on the stick, or in their hand if it was not on it yet. Nothing
    /// of it is left in the air, or in them.
    @Test(arguments: Person.Who.allCases) func whoWalksOffTakesItAlong(who: Person.Who) throws {
        let cook = try Cook(who), flesh = Flesh(cook.somebody)
        cook.roast()
        let begins = try #require(cook.looks.firstIndex { $0.time >= 0 }), moments = [-0.4, -0.1, 0.1, 0.25, 0.35, 0.5, 0.8, 1.2, 2.0, 3.1, 4.4, 4.8, 5.05, 5.2, 5.5, 5.85, 6.2, 6.5, 6.8, 7.2, 7.5]
        for moment in moments {
            let cook = try Cook(who), leaving = Double(begins) * Handy.frame + moment
            cook.roast(leaving: leaving)
            #expect(!cook.isAtIt && cook.harness.roast == nil && cook.harness.spit.isHidden && cook.harness.meat.isHidden && cook.person.hands?.thing == nil, "after \(moment) s")
            #expect(Double(cook.looks.count) * Handy.frame < max(leaving + 1.5, 1.5), "it takes them \(Double(cook.looks.count) * Handy.frame - leaving) s to be rid of it after \(moment) s")
            let shown = cook.looks.filter(\.isShown)
            var near = (off: Float.infinity, what: ""), fast = (off: Float(0), what: ""), loose = (off: Float(0), what: "")
            // They do not go for another bite on the way.
            let bite = shown.filter { $0.time > moment + 0.1 && $0.long > 0.4 }.map { simd_distance($0.at(Spit.meat), $0.mouth) }.min() ?? 1
            #expect(bite > 0.15, "whoever leaves after \(moment) s has it \(bite) m from their mouth")
            for (n, look) in shown.enumerated() where look.long > Self.short {
                let apart = flesh.apart(look.look, look.at(0), look.at(Spit.long))
                if apart.off < near.off { near = (apart.off, "\(apart.name) at \(look.time) s") }
                if n > 0 { for up in [0, Spit.long] where simd_distance(look.at(up), shown[n - 1].at(up)) > fast.off { fast = (simd_distance(look.at(up), shown[n - 1].at(up)), "at \(look.time) s") } }
                // On the stick, in their hand, or on the way from the one to the other.
                if let middle = look.middle {
                    let off = min(distance(middle, look.at(0), look.at(Spit.long + Spit.half.y)), max(simd_distance(middle, look.look.palms[1]) - 0.12, 0))
                    if off > loose.off { loose = (off, "at \(look.time) s") }
                }
            }
            #expect(near.off > Spit.thick, "whoever leaves after \(moment) s has it \(near.off) m from the \(near.what)")
            #expect(fast.off < 0.22, "whoever leaves after \(moment) s has it go \(fast.off) m in one picture \(fast.what)")
            #expect(loose.off < 0.02, "whoever leaves after \(moment) s has the meat \(loose.off) m from the stick and from their hand \(loose.what)")
        }
    }

    /// Nor is there anything left of it if they pass out, or are somewhere else all at once.
    @Test func nothingOfItIsLeftBehind() throws {
        for after in [0.4, 0.9, 1.6, 3.0, 6.4, 7.9] {
            for isAtOnce in [false, true] {
                let cook = try Cook(.woman)
                cook.person.perform(.roast)
                for _ in 0..<Int(after / Handy.frame) { cook.step() }
                if isAtOnce { cook.person.getUp() } else { cook.person.perform(.fall) }
                for _ in 0..<60 { cook.step() }
                #expect(cook.harness.roast == nil && cook.harness.spit.isHidden && cook.harness.meat.isHidden && cook.person.hands?.thing == nil, "after \(after) s")
            }
        }
    }
}
