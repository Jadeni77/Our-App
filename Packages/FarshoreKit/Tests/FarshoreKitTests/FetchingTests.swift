import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody who gets their spear from where it is.
@MainActor private final class Getter {
    let somebody: Handy, way: Fetching
    /// How it lies there, and where they take it, in their own space.
    let lie: simd_float4x4, hand: SIMD3<Float>
    /// In which picture they have it.
    private(set) var taken: Int?
    private let stock: Stock
    var person: Person { somebody.person }
    var looks: [Handy.Look] { somebody.looks }

    init(_ who: Person.Who, _ spear: Lying, wood: Int = 3) throws {
        (somebody, way, stock) = (try Handy(who), spear.way(), Stock(wood: wood, stone: 2))
        let ahead = simd_normalize(way.ahead - way.stand), facing = atan2(ahead.x, ahead.y)
        let own = (simd_float4x4(translation: SIMD3(Float(way.stand.x), 50, Float(way.stand.y))) * simd_float4x4(simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0)))).inverse
        lie = own * spear.lie
        hand = simd_make_float3(own * SIMD4(SIMD3<Float>(way.at), 1))
        somebody.harness.show(stock, tools: [.axe])
        somebody.stand()
    }

    func step(at speed: Double = 0) {
        somebody.step(aim: taken == nil ? Hands.Aim(at: hand, lie: lie) : nil, at: speed)
        guard looks.last!.heard.isAtIt else { return }
        taken = looks.count - 1
        somebody.harness.show(stock, tools: [.axe, .spear])
    }

    /// From when they are asked for it until it is on their back, and they stand there as before.
    @discardableResult func fetch(rest: Double = 0.7) -> [Handy.Look] {
        person.perform(way.isLow ? .pick : .fetch)
        while person.isBusy || person.hands?.isAtWork == true, looks.count < 600 { step() }
        for _ in 0..<Int(rest / Handy.frame) { step() }
        return looks
    }

    /// How it is in that picture: over there, or in their hand.
    func lie(in n: Int) -> simd_float4x4 { taken.map { n > $0 } == true ? looks[n].spear : lie }
}

/// A spear that has come down somewhere, in the middle of a meadow.
struct Lying: CustomStringConvertible, Sendable {
    /// How steeply it comes up from where its point is, how high that is above the ground, and from which side they come.
    let up: Double, high: Double, side: Double
    var description: String { "up \(up), \(high) m above the ground, from \(side)" }
    static let place = SIMD2(32.0, 32.0)
    /// In the ground, in a trunk, and flat on the ground, and from all sides.
    static let all: [Lying] = [(0.7, -0.11), (1.05, -0.11), (1.45, -0.11), (0.1, 0.75), (0.1, 1.2), (0.05, 1.75), (0, 0.015)].flatMap { up, high in
        [0.3, 1.9, 3.4, 5.0].map { Lying(up: up, high: high, side: $0) }
    }
    /// It points along +z.
    var point: SIMD3<Double> { SIMD3(Self.place.x, 50 + high, Self.place.y) }
    var blunt: SIMD3<Double> { point + SIMD3(0, sin(up), -cos(up)) * Double(Spear.long) }
    var lie: simd_float4x4 { simd_float4x4(translation: SIMD3<Float>(blunt)) * simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(SIMD3<Float>(point - blunt)))) }
    /// Where whoever wants it comes from.
    var from: SIMD2<Double> { let middle = (blunt + point) / 2; return SIMD2(middle.x + 2 * sin(side), middle.z + 2 * cos(side)) }
    func way(among obstacles: Obstacles = .none) -> Fetching { Fetching(blunt: blunt, point: point, from: from, on: Ground.flat(), among: obstacles) }
}

/// How somebody gets their spear back: where they go for it, how they take it, and that they have it then.
@MainActor
struct FetchingTests {
    // MARK: - Where they stand

    /// **They have it a little to their right, with its blunt end at their left.** From there a hand takes it the way it is thrown.
    @Test(arguments: Lying.all) func theyStandWhereAHandCanTakeIt(_ spear: Lying) {
        let way = spear.way(), sight = simd_normalize(way.ahead - way.stand), right = SIMD2(-sight.y, sight.x), to = SIMD2(way.at.x, way.at.z) - way.stand
        #expect(way.isLow == (spear.high < 0.1 && spear.up == 0))
        let high = way.at.y - 50, ahead = simd_dot(to, sight), aside = simd_dot(to, right)
        #expect(way.isLow || (0.6...1.6).contains(high) || spear.high > 1.6, "\(high) m up")
        #expect((0.3...0.55).contains(ahead) && (0.1...0.2).contains(aside), "\(ahead) m ahead of them and \(aside) m to their right")
        // It points along +z.
        if spear.up < 1.3 { #expect(right.y > 0.75, "\(right.y) of it is to their right") }
    }

    /// They go no farther round it than they have to.
    @Test func theyGoTheShortWayRound() {
        for spear in Lying.all {
            let way = spear.way(), far = simd_distance(way.stand, spear.from), straight = simd_distance(SIMD2(way.at.x, way.at.z), spear.from)
            #expect(far < straight + (spear.up > 1.3 ? 0 : 0.6), "\(spear): \(far) m, and it is \(straight) m off")
        }
    }

    /// And not into anything: there is another trunk where they would stand.
    @Test func theyStandWhereThereIsRoom() {
        for spear in Lying.all {
            let usual = spear.way(), solid = Obstacles([Obstacle(x: usual.stand.x, z: usual.stand.y, radius: 0.25, top: 5)]), way = spear.way(among: solid)
            #expect(solid.isClear(x: way.stand.x, z: way.stand.y, radius: Obstacles.body), "\(spear)")
            #expect(simd_distance(way.stand, SIMD2(way.at.x, way.at.z)) < 0.95, "\(spear)")
        }
    }

    /// Nor on the side of a cliff, for one that has come down at the foot of it.
    @Test func theyStandWhereItIsLevel() {
        let cliff = Ground.drawn { x, _ in 50 + max(x - 33, 0) * 3 }
        for spear in Lying.all {
            let way = Fetching(blunt: spear.blunt + SIMD3(0.5, 0, 0), point: spear.point + SIMD3(0.5, 0, 0), from: spear.from + SIMD2(0.5, 0), on: cliff, among: .none)
            #expect(LocomotionRules.canStand(atX: way.stand.x, z: way.stand.y, on: cliff), "\(spear): at \(way.stand)")
        }
    }

    /// **Away from its end, and not too near what holds it**, where it sticks out of a trunk.
    @Test func theyTakeItInTheMiddleOfWhatSticksOut() {
        let ones = Lying.all.filter { $0.up < 0.2 && $0.high > 0.5 }
        #expect(ones.count == 12)
        for spear in ones { #expect((0.3...0.7).contains(spear.way().grip), "\(spear): \(spear.way().grip) m from its end") }
    }

    // MARK: - How they take it

    private nonisolated static let some: [Lying] = [Lying(up: 0.7, high: -0.11, side: 1.9), Lying(up: 0.7, high: -0.11, side: 5.0), Lying(up: 1.05, high: -0.11, side: 3.4), Lying(up: 1.45, high: -0.11, side: 0.3),
                                                    Lying(up: 0.1, high: 1.2, side: 1.9), Lying(up: 0.05, high: 1.75, side: 5.0), Lying(up: 0, high: 0.015, side: 1.9), Lying(up: 0, high: 0.015, side: 5.0)]

    /// **It stays where it is until their hand is on it, and from then on it is in that hand until it is on their back.**
    @Test(arguments: Person.Who.allCases, some) func itIsInTheirHandAllTheWay(_ who: Person.Who, _ spear: Lying) throws {
        let getter = try Getter(who, spear)
        getter.fetch()
        let taken = try #require(getter.taken), looks = getter.looks, there = looks[taken]
        #expect(simd_distance(there.palms[0], getter.hand) < 0.02, "the hand is \(simd_distance(there.palms[0], getter.hand)) m off it")
        // Where it was over there it is in their hand.
        let ends = [0, Spear.long].map { end in simd_distance(simd_make_float3(looks[taken + 1].spear * SIMD4(0, end, 0, 1)), simd_make_float3(getter.lie * SIMD4(0, end, 0, 1))) }
        #expect(ends.max()! < 0.02, "it jumps by \(ends) m")
        // Until it hangs where it does, down their back.
        let chest = getter.somebody.bone("Spine2")
        func hung(_ look: Handy.Look) -> SIMD3<Float> { look.joints.turns[chest].inverse.act(simd_make_float3(look.spear.columns.3) - look.joints.places[chest]) }
        let last = hung(looks.last!), hangs = looks.indices.first { $0 > taken && simd_distance(hung(looks[$0]), last) < 0.002 }
        let there2 = try #require(hangs)
        var worst: Float = 0
        for look in looks[taken..<there2] {
            let within = simd_make_float3(look.spear.inverse * SIMD4(look.palms[0], 1))
            worst = max(worst, simd_length(SIMD2(within.x, within.z)))
        }
        #expect(worst < 0.02, "the hand is \(worst) m off it")
        #expect(Double(taken) * Handy.frame < 1.3 && Double(there2) * Handy.frame < 3, "in \(taken) and \(there2)")
        #expect(getter.somebody.harness.held == nil && !getter.somebody.harness.spear.isHidden)
    }

    /// **It goes past them and not through them**, nor through the ground.
    @Test(arguments: Person.Who.allCases, some) func itGoesThroughNothing(_ who: Person.Who, _ spear: Lying) throws {
        let getter = try Getter(who, spear), flesh = Flesh(getter.somebody)
        getter.fetch()
        let taken = try #require(getter.taken)
        var skin = (off: Float.infinity, what: ""), low: (up: Float, n: Int) = (.infinity, 0)
        for n in stride(from: 0, to: getter.looks.count, by: 2) where n > taken || !getter.way.isLow {
            let lie = getter.lie(in: n), ends = [0, Spear.long].map { simd_make_float3(lie * SIMD4(0, $0, 0, 1)) }, near = flesh.apart(getter.looks[n], ends[0], ends[1])
            if near.off < skin.off { skin = (near.off, "\(near.off) m from their \(near.name) in picture \(n), taken in \(taken)") }
            if n > taken + 20, ends[1].y < low.up { low = (ends[1].y, n) }
        }
        #expect(skin.off > Spear.thick / 2 - 0.006, "the middle of it is \(skin.what)")
        #expect(low.up > -0.03, "its point is \(low.up) m up in picture \(low.n), taken in \(taken)")
    }

    /// **Nothing is anywhere else from one picture to the next**, and all of it begins and ends like something that weighs something.
    @Test(arguments: Person.Who.allCases, some) func nothingJumps(_ who: Person.Who, _ spear: Lying) throws {
        let getter = try Getter(who, spear)
        getter.fetch()
        let taken = try #require(getter.taken)
        var ways = ["R Hand", "L Hand", "R Forearm", "Head", "Pelvis"].map { name in (name, getter.looks.map { $0.joints.places[getter.somebody.bone(name)] }) }
        ways += [("point", Spear.long), ("blunt end", 0)].map { (name, up) in (name, getter.looks.indices.map { simd_make_float3(getter.lie(in: $0) * SIMD4(0, up, 0, 1)) }) }
        for (name, at) in ways {
            let steps = zip(at, at.dropFirst()).map { $1 - $0 }, starts = [0] + zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }, isBody = ["Head", "Pelvis"].contains(name)
            let far = steps.indices.max { simd_length(steps[$0]) < simd_length(steps[$1]) }!, start = steps.indices.max { starts[$0] < starts[$1] }!
            #expect(simd_length(steps[far]) < (isBody ? 0.06 : name == "point" ? 0.20 : 0.12), "the \(name) goes \(simd_length(steps[far])) m in picture \(far), taken in \(taken)")
            #expect(starts[start] < (isBody ? 0.015 : name == "point" ? 0.035 : 0.03), "the \(name) gives a start of \(starts[start]) m in picture \(start), taken in \(taken)")
        }
    }

    /// **Whoever walks off with it takes it along**, and gets up on the way as from anything else. They were on their feet in one
    /// picture. As long as it is stuck they do not get away yet: see `PlayerNode`.
    @Test(arguments: Person.Who.allCases, some) func whoeverWalksOffTakesItAlong(_ who: Person.Who, _ spear: Lying) throws {
        let names = ["R Hand", "L Hand", "Head", "Pelvis"]
        for after in [0, 6, 14, 26, 40, 52, 65, 80] {
            let getter = try Getter(who, spear)
            getter.person.perform(getter.way.isLow ? .pick : .fetch)
            while getter.taken == nil, getter.looks.count < 300 { getter.step() }
            for _ in 0..<after { getter.step() }
            var speed = 0.0
            for _ in 0..<150 {
                getter.person.leave()
                if getter.person.hands?.cast?.isStuck != true { speed += (2.8 - speed) * (1 - exp(-Handy.frame / 0.085)) }
                getter.step(at: speed)
            }
            for name in names {
                let at = getter.looks.map { $0.joints.places[getter.somebody.bone(name)] }, steps = zip(at, at.dropFirst()).map { $1 - $0 }
                let starts = zip(steps, steps.dropFirst()).map { simd_distance($0, $1) }
                let far = steps.map(simd_length).max()!, start = starts.max()!, isLow = name == "Pelvis"
                #expect(far < (isLow ? 0.075 : 0.16), "the \(name) goes \(far) m in one picture, off \(after) pictures after they had it")
                #expect(start < (isLow ? 0.045 : 0.085), "the \(name) gives a start of \(start) m, off \(after) pictures after they had it")
            }
            let cast = getter.person.hands?.cast
            #expect(cast == nil && getter.looks.last!.spear == getter.somebody.harness.spear.simdWorldTransform, "it is not on their back")
        }
    }

    /// An elbow bends the one way, and a wrist only so far: see `ThrowingTests`.
    @Test(arguments: Person.Who.allCases, some) func theirArmIsAnArm(_ who: Person.Who, _ spear: Lying) throws {
        let getter = try Getter(who, spear), upper = getter.somebody.bone("R UpperArm"), fore = getter.somebody.bone("R Forearm"), hand = getter.somebody.bone("R Hand")
        var aside: Float = 0, elbow: (least: Float, most: Float) = (0, -.pi), bent: (Float, Int) = (0, 0), rolled: (Float, Int) = (0, 0)
        for (n, look) in getter.fetch().enumerated() {
            let turn = look.joints.turns[upper].inverse * look.joints.turns[fore], angle = remainder(2 * atan2(turn.imag.z, turn.real), 2 * .pi)
            aside = max(aside, simd_length(SIMD2(turn.imag.x, turn.imag.y)))
            elbow = (min(elbow.least, angle), max(elbow.most, angle))
            let within = look.joints.turns[fore].inverse * look.joints.turns[hand], bend = acos(min(max(within.act(SIMD3(1, 0, 0)).x, -1), 1)), roll = remainder(2 * atan2(within.imag.x, within.real) - .pi / 2, 2 * .pi)
            if bend > bent.0 { bent = (bend, n) }
            if abs(roll) > abs(rolled.0) { rolled = (roll, n) }
        }
        let taken = try #require(getter.taken)
        #expect(aside < 0.02 && elbow.most < 0.02 && elbow.least > -2.65, "\(aside) aside, \(elbow)")
        #expect(bent.0 < 1.0, "bent by \(bent), taken in \(taken)")
        #expect(abs(rolled.0) < 1.75, "turned by \(rolled), taken in \(taken)")
    }
}
