import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What becomes of the ground when somebody digs. Nothing of that needs a picture.
struct DiggingRulesTests {
    /// A hillside that goes up along x, so much for every metre.
    private static func hill(_ slope: Double, over sea: Double = 28) -> Terrain { Ground.drawn(seaLevel: 2) { x, _ in 2 + sea + (x - 32) * slope } }
    private static let here = SIMD2(32.0, 32.0)
    private static func way(_ heading: Double) -> SIMD2<Double> { SIMD2(sin(heading), cos(heading)) }
    private static let headings = (0..<8).map { Double($0) * .pi / 4 }

    /// - Parameter facing: where the hole is, seen from them. They look a little past it: see `theyLookPastIt`.
    private static func hole(_ terrain: Terrain, from place: SIMD2<Double> = here, facing: Double = 0, among obstacles: Obstacles = .none, besides others: [Obstacle] = [],
                             kind: @escaping (Double, Double) -> GroundCover.Kind = { _, _ in .grass }) -> Dig? {
        DiggingRules.hole(from: place, facing: facing - DiggingRules.aside, on: terrain, among: obstacles, besides: others, kind: kind)
    }
    private static func aHole(_ terrain: Terrain, from place: SIMD2<Double> = here, facing: Double = 0, among obstacles: Obstacles = .none, besides others: [Obstacle] = [],
                              kind: @escaping (Double, Double) -> GroundCover.Kind = { _, _ in .grass }) throws -> Dig {
        let dig = hole(terrain, from: place, facing: facing, among: obstacles, besides: others, kind: kind)
        return try #require(dig)
    }
    private static func level(_ terrain: Terrain, round place: SIMD2<Double> = here, facing: Double = 0, among obstacles: Obstacles = .none, besides others: [Obstacle] = [],
                              kind: @escaping (Double, Double) -> GroundCover.Kind = { _, _ in .grass }) -> Dig? {
        try? DiggingRules.level(round: place, facing: facing, on: terrain, among: obstacles, besides: others, kind: kind).get()
    }
    /// Why it cannot be done there. `nil` if it can.
    private static func whyNotLevel(_ terrain: Terrain, round place: SIMD2<Double> = here, among obstacles: Obstacles = .none,
                                    kind: @escaping (Double, Double) -> GroundCover.Kind = { _, _ in .grass }) -> DiggingRules.NotLevelled? {
        guard case .failure(let why) = DiggingRules.level(round: place, facing: 0, on: terrain, among: obstacles, kind: kind) else { return nil }
        return why
    }

    private static func aLevel(_ terrain: Terrain, round place: SIMD2<Double> = here, facing: Double = 0, among obstacles: Obstacles = .none, besides others: [Obstacle] = [],
                               kind: @escaping (Double, Double) -> GroundCover.Kind = { _, _ in .grass }) throws -> Dig {
        let dig = level(terrain, round: place, facing: facing, among: obstacles, besides: others, kind: kind)
        return try #require(dig)
    }

    /// Every point there is within so many metres of a spot, and how much higher it is in the one than in the other.
    private static func change(from before: Terrain, to after: Terrain, round spot: SIMD2<Double> = here, within far: Double = 7) -> [(at: SIMD2<Double>, much: Double)] {
        var all: [(at: SIMD2<Double>, much: Double)] = []
        for j in Int((spot.y - far) * 4)...Int((spot.y + far) * 4) {
            for i in Int((spot.x - far) * 4)...Int((spot.x + far) * 4) {
                let at = SIMD2(Double(i), Double(j)) / 4
                all.append((at, after.height(atX: at.x, z: at.y) - before.height(atX: at.x, z: at.y)))
            }
        }
        return all
    }
    /// How many cubic metres have come out of the ground, and how many have come down on it.
    private static func moved(from before: Terrain, to after: Terrain, round spot: SIMD2<Double> = here) -> (out: Double, down: Double) {
        let all = change(from: before, to: after, round: spot).map(\.much)
        return (all.reduce(0) { $0 - min($1, 0) } / 16, all.reduce(0) { $0 + max($1, 0) } / 16)
    }
    /// The steepest there is under anybody's feet anywhere round there.
    private static func steepest(_ terrain: Terrain, round spot: SIMD2<Double> = here, within far: Double = 6, over reach: Double = 0.5) -> Double {
        var most = 0.0
        for j in Int((spot.y - far) * 5)...Int((spot.y + far) * 5) {
            for i in Int((spot.x - far) * 5)...Int((spot.x + far) * 5) { most = max(most, terrain.steepness(atX: Double(i) / 5, z: Double(j) / 5, within: reach)) }
        }
        return most
    }

    // MARK: - A hole

    @Test(arguments: headings) func aHoleIsHalfAMetreDeepAndAStepAheadOfThem(_ facing: Double) throws {
        let before = Self.hill(0), dig = try Self.aHole(before, facing: facing), after = dig.done(on: before)
        let deepest = try #require(Self.change(from: before, to: after).min { $0.much < $1.much })
        #expect((0.45...0.56).contains(-deepest.much), "\(deepest.much)")
        #expect(simd_distance(deepest.at, Self.here + Self.way(facing) * DiggingRules.ahead) < 0.4)
        let atTheirFeet = Self.change(from: before, to: after, within: 0.3).filter { simd_distance($0.at, Self.here) <= 0.3 }
        #expect(atTheirFeet.allSatisfy { $0.much == 0 }, "and not under them")
    }

    /// To the right of it: whoever plays looks over their shoulder from behind, and sees the hole and the heap beside them.
    @Test func theyLookPastIt() throws {
        let plan = DiggingRules.hole(from: Self.here, facing: 0, on: Self.hill(0), among: .none, kind: { _, _ in .grass }), dig = try #require(plan)
        // Whoever looks along z has x to their left.
        let into = dig.strokes[0].into - Self.here, onto = dig.strokes[0].onto - Self.here
        #expect(into.x > 0.45 && into.y > 0.8, "\(into)")
        #expect(onto.x > into.x * 2 && onto.y > 2, "\(onto)")
    }

    /// Nothing comes from nowhere, and nothing is gone.
    @Test(arguments: [0, 0.25, 0.45], headings) func whatComesOutOfItLiesBeside(_ slope: Double, _ facing: Double) throws {
        let before = Self.hill(slope), dig = try Self.aHole(before, facing: facing), after = dig.done(on: before)
        let (out, down) = Self.moved(from: before, to: after)
        #expect(out > 0.2, "\(out) m³")
        #expect(abs(down - out) < 0.04 * out, "\(out) out and \(down) down")
    }

    /// They throw it on over the hole, and it does not roll back into it.
    @Test func theHeapLiesBeyondTheHole() throws {
        let before = Self.hill(0), dig = try Self.aHole(before), all = Self.change(from: before, to: dig.done(on: before))
        let hole = all.filter { $0.much < 0 }, heap = all.filter { $0.much > 0 }
        func middle(_ some: [(at: SIMD2<Double>, much: Double)]) -> SIMD2<Double> { some.reduce(.zero) { $0 + $1.at * $1.much } / some.reduce(0) { $0 + $1.much } }
        #expect(simd_distance(middle(hole), Self.here + SIMD2(0, DiggingRules.ahead)) < 0.15)
        let away = middle(heap) - middle(hole)
        #expect(abs(away.x) < 0.15 && (1.4...1.8).contains(away.y), "\(away)")
        #expect(simd_distance(dig.strokes[0].onto, middle(heap)) < 0.2 && simd_distance(dig.strokes[0].into, middle(hole)) < 0.2)
        #expect((0.3...0.6).contains(heap.map(\.much).max() ?? 0))
    }

    /// Nobody digs away what they stand on, or gets stuck in what they have dug.
    @Test(arguments: [0, 0.25, 0.45], headings) func theyCanWalkIntoItAndOutAgain(_ slope: Double, _ facing: Double) throws {
        for kind in [GroundCover.Kind.grass, .sand] {
            guard slope < 0.4 || kind == .grass else { continue }
            let before = Self.hill(slope), dig = try Self.aHole(before, facing: facing, kind: { _, _ in kind })
            for n in 0...dig.strokes.count {
                let after = before.with(dig.earth(before.earth, after: n))
                let most = Self.steepest(after)
                #expect(most < LocomotionRules.steepest, "\(most) after \(n)")
            }
        }
    }

    @Test func sandDoesNotStandUpAsSteep() throws {
        let before = Self.hill(0)
        func sides(_ kind: GroundCover.Kind) throws -> (steep: Double, deep: Double) {
            let after = try Self.aHole(before, kind: { _, _ in kind }).done(on: before)
            return (Self.steepest(after, round: Self.here + SIMD2(0, DiggingRules.ahead), within: 0.6, over: 0.25), -(Self.change(from: before, to: after).map(\.much).min() ?? 0))
        }
        let earth = try sides(.grass), sand = try sides(.sand)
        #expect(sand.steep < 0.75 && earth.steep > 0.85, "\(sand) \(earth)")
        #expect(sand.deep < earth.deep && sand.deep > 0.3)
    }

    /// It is no funnel off a lathe, and it is the same one for everybody.
    @Test func itIsNotRound() throws {
        let before = Self.hill(0), dig = try Self.aHole(before), after = dig.done(on: before), middle = Self.here + SIMD2(0, DiggingRules.ahead)
        let round = (0..<16).map { after.height(atX: middle.x + sin(Double($0) * .pi / 8) * 0.5, z: middle.y + cos(Double($0) * .pi / 8) * 0.5) }
        #expect((0.05...0.3).contains(round.max()! - round.min()!), "\(round.max()! - round.min()!)")
        let isTheSame = Self.hole(before) == dig
        #expect(isTheSame)
        let beside = try Self.aHole(before, from: Self.here + SIMD2(3, 1))
        let other = beside.done(on: before)
        let there = (0..<16).map { other.height(atX: middle.x + 3 + sin(Double($0) * .pi / 8) * 0.5, z: middle.y + 1 + cos(Double($0) * .pi / 8) * 0.5) }
        #expect(zip(round, there).contains { abs($0 - $1) > 0.03 }, "and every one is another")
    }

    @Test func whatIsNotDugIsAsItWas() throws {
        let before = Self.hill(0.2), dig = try Self.aHole(before), earth = dig.done(on: before).earth
        var touched = 0
        for (cell, plot) in earth.plots { for n in 0..<16 where plot[n] != Earthwork.untouched { touched += 1; #expect(simd_distance(SIMD2(Double(cell.x) + Double(n % 4) / 4, Double(cell.z) + Double(n / 4) / 4), Self.here) < 5) } }
        #expect((60...260).contains(touched), "\(touched)")
    }

    // MARK: - How far it goes

    /// From one place they get so deep and no deeper: the spade is not longer than it is. In sand a hole is as wide by then as it gets.
    @Test(arguments: [GroundCover.Kind.grass, .sand]) func fromTheSamePlaceThereIsNothingLeftToDig(_ kind: GroundCover.Kind) throws {
        var terrain = Self.hill(0)
        terrain = try Self.aHole(terrain, kind: { _, _ in kind }).done(on: terrain)
        let there = Self.hole(terrain, kind: { _, _ in kind }) != nil, behind = Self.hole(terrain, facing: .pi, kind: { _, _ in kind }) != nil
        #expect(!there)
        #expect(behind, "behind them there is")
    }

    /// Whoever gets into it and goes on gets deeper, but not out of sight, and never where they cannot get out again.
    @Test func whoeverGoesOnInItGetsDeeper() {
        var terrain = Self.hill(0), at = Self.here, times = 0
        for n in 0..<40 {
            guard let dig = Self.hole(terrain, from: at, facing: Double(n) * 2.1) else { continue }
            times += 1
            terrain = dig.done(on: terrain)
            // Into the deepest of it.
            at = Self.change(from: Self.hill(0), to: terrain).filter { simd_distance($0.at, Self.here) < 3 }.min { $0.much < $1.much }?.at ?? at
        }
        let all = Self.change(from: Self.hill(0), to: terrain, within: 12).map(\.much)
        #expect(times > 5)
        #expect((-1.25 ... -1.1).contains(all.min()!), "\(all.min()!)")
        #expect(all.max()! <= 1.25)
        #expect(Self.steepest(terrain, within: 12) < LocomotionRules.steepest)
        #expect(LocomotionRules.leadsAnywhere(fromX: at.x, z: at.y, on: terrain, trying: 0.25))
    }

    /// Earth on earth on earth: there is an end to that as well.
    @Test func aHeapDoesNotGrowForEver() throws {
        let island = Self.hill(0), beyond = Self.here + SIMD2(0, DiggingRules.ahead + DiggingRules.beyond)
        // One that is level on top.
        var terrain = island
        for j in 100..<180 {
            for i in 100..<180 {
                let high = 1 - 0.7 * max(simd_distance(SIMD2(Double(i), Double(j)) / 4, beyond) - 0.8, 0)
                if high > 0 { terrain.earth[i, j] = high }
            }
        }
        let dig = try Self.aHole(terrain), after = dig.done(on: terrain), all = Self.change(from: island, to: after).map(\.much)
        #expect((1.15...1.21).contains(all.max()!), "\(all.max()!)")
        let (out, down) = Self.moved(from: terrain, to: after)
        #expect(abs(down - out) < 0.04 * out, "and what does not fit on top of it lies round it")
        #expect(Self.steepest(after) < LocomotionRules.steepest)
    }

    /// The sea is under all of the island, and nobody is to see it at the bottom of a hole.
    @Test func theyDoNotDigDownToTheSea() throws {
        let low = Self.hill(0, over: 0.7), after = try Self.aHole(low).done(on: low)
        let least = Self.change(from: low, to: after).map { after.height(atX: $0.at.x, z: $0.at.y) }.min()!
        #expect((2.38...2.45).contains(least), "\(least)")
        let lower = Self.hole(Self.hill(0, over: 0.5)) != nil, under = Self.hole(Self.hill(0, over: -0.3)) != nil
        #expect(!lower, "that would be no hole")
        #expect(!under)
        // And whoever stands at the edge of the water does not get a place that is level with it.
        let beach = Self.hill(0.3, over: 0.2), flat = try Self.aLevel(beach).done(on: beach)
        let cut = Self.change(from: beach, to: flat).filter { $0.much < 0 }.map { flat.height(atX: $0.at.x, z: $0.at.y) }.min() ?? 0
        #expect((2.38...2.45).contains(cut), "\(cut)")
    }

    @Test func inRockNobodyDigs() throws {
        let terrain = Self.hill(0)
        let inRock = Self.hole(terrain, kind: { _, _ in .rock }) != nil, inWater = Self.hole(terrain, kind: { _, _ in .water }) != nil
        #expect(!inRock && !inWater)
        // Where it begins the hole ends.
        let after = try Self.aHole(terrain, kind: { x, _ in x > 32.5 ? .rock : .grass }).done(on: terrain)
        #expect(Self.change(from: terrain, to: after).allSatisfy { $0.at.x <= 32.5 || $0.much == 0 })
        #expect(Self.steepest(after) < LocomotionRules.steepest)
    }

    /// Where the hill is so steep that earth does not stay on it there is nowhere to put any.
    @Test func onASteepHillsideTheyDoNotDig() {
        let some = Self.headings.filter { Self.hole(Self.hill(0.75), facing: $0) != nil }
        #expect(some.isEmpty, "\(some)")
    }

    // MARK: - What it leaves alone

    /// What they stand on stays. Down a hill the side of a hole goes back up to them.
    @Test(arguments: [0.3, 0.45, 0.6]) func theyDoNotDigUnderTheirOwnFeet(_ slope: Double) {
        let before = Self.hill(slope), plans = Self.headings.compactMap { Self.hole(before, facing: $0) }
        let most = plans.map { dig -> Double in
            let after = dig.done(on: before)
            return Self.change(from: before, to: after, within: 0.5).filter { simd_distance($0.at, Self.here) < 0.3 }.map { abs($0.much) }.max()!
        }
        #expect(!plans.isEmpty && most.allSatisfy { $0 == 0 }, "\(most)")
    }

    /// A tree keeps the ground it stands in, a fire what it burns on.
    @Test(arguments: [SIMD2(0.0, 1.9), SIMD2(0.7, 1.3), SIMD2(-0.6, 0.9), SIMD2(0.3, 2.9), SIMD2(1.2, 2.4)]) func theGroundRoundATrunkStaysAsItIs(_ off: SIMD2<Double>) throws {
        let before = Self.hill(0.1), tree = Obstacle(x: Self.here.x + off.x, z: Self.here.y + off.y, radius: 0.25)
        let plans = [Self.hole(before, among: Obstacles([tree])), Self.hole(before, besides: [tree])]
        for dig in plans {
            let after = try #require(dig).done(on: before)
            let near = Self.change(from: before, to: after).filter { simd_distance($0.at, SIMD2(tree.x, tree.z)) < tree.radius + 0.3 }
            #expect(near.count > 10 && near.allSatisfy { $0.much == 0 })
            #expect(Self.steepest(after) < LocomotionRules.steepest)
        }
    }

    /// Somebody in front of a tree digs beside it.
    @Test func withATreeInTheWayTheyDigBesideIt() throws {
        let before = Self.hill(0), tree = Obstacle(x: 32, z: 32 + DiggingRules.ahead, radius: 0.25), dig = try Self.aHole(before, among: Obstacles([tree]))
        let into = dig.strokes[0].into - Self.here
        #expect(abs(atan2(into.x, into.y)) > 0.3 && abs(atan2(into.x, into.y)) < 1.3)
        #expect(abs(simd_length(into) - DiggingRules.ahead) < 0.01)
        #expect(Self.moved(from: before, to: dig.done(on: before)).out > 0.1)
    }

    /// With something where the heap would go it goes to one side.
    @Test func withNoRoomBeyondItTheHeapLiesBesideTheHole() throws {
        let before = Self.hill(0), wall = (0..<9).map { Obstacle(x: 30 + Double($0) * 0.5, z: 32 + DiggingRules.ahead + DiggingRules.beyond, radius: 0.5) }
        let dig = try Self.aHole(before, among: Obstacles(wall)), throwing = dig.strokes[0].onto - dig.strokes[0].into, after = dig.done(on: before)
        #expect(abs(throwing.x) > abs(throwing.y), "\(throwing)")
        let (out, down) = Self.moved(from: before, to: after)
        #expect(abs(down - out) < 0.04 * out)
        // And with nowhere to put it they do not dig.
        let ring = (0..<24).map { n in Obstacle(x: 32 + sin(Double(n) * .pi / 12) * 1.8, z: 32 + DiggingRules.ahead + cos(Double(n) * .pi / 12) * 1.8, radius: 0.5) }
        let isPossible = Self.hole(before, among: Obstacles(ring)) != nil
        #expect(!isPossible)
    }

    // MARK: - Stroke by stroke

    @Test func everyStrokeTakesOutAsMuch() throws {
        let before = Self.hill(0), dig = try Self.aHole(before)
        #expect(dig.strokes.count == 6)
        let sums = (0...6).map { n -> (out: Double, down: Double) in
            Self.moved(from: before, to: before.with(dig.earth(before.earth, after: n)))
        }
        #expect(sums[0].out == 0 && sums[0].down == 0)
        let each = sums[6].out / 6
        for n in 1...6 {
            #expect(abs(sums[n].out - sums[n - 1].out - each) < 0.3 * each, "\(n): \(sums[n].out - sums[n - 1].out)")
            #expect(abs(sums[n].down - sums[n].out) < 0.12 * each + 0.04 * sums[n].out, "\(n): \(sums[n])")
        }
    }

    /// The ground goes down while the blade comes out of it, and the heap grows when the earth lands. That is not at the same time.
    @Test func inTheMiddleOfAStrokeTheEarthIsInTheAir() throws {
        let before = Self.hill(0), dig = try Self.aHole(before)
        func at(cut: Double, filled: Double) -> (out: Double, down: Double) { Self.moved(from: before, to: before.with(dig.earth(before.earth, cut: cut, filled: filled))) }
        let two = at(cut: 2, filled: 2), half = at(cut: 2.5, filled: 2), out = at(cut: 3, filled: 2), three = at(cut: 3, filled: 3)
        /// How much of the way it is from the one to the other.
        func part(_ now: Double, _ from: Double, _ to: Double) -> Double { (now - from) / (to - from) }
        #expect((0.25...0.75).contains(part(half.out, two.out, three.out)) && half.down == two.down, "\(part(half.out, two.out, three.out))")
        #expect(abs(out.out - three.out) < 1e-9 && out.down == two.down)
        // The next one comes out before the last has come down.
        let both = at(cut: 3.5, filled: 2.5), four = at(cut: 4, filled: 4)
        #expect((0.25...0.75).contains(part(both.out, three.out, four.out)) && (0.25...0.75).contains(part(both.down, two.down, three.down)), "\(both)")
        for n in 0...6 { #expect(dig.earth(before.earth, after: n) == dig.earth(before.earth, cut: Double(n), filled: Double(n))) }
        #expect(dig.earth(before.earth, after: 0) == before.earth, "before the first one nothing has happened")
        #expect(dig.earth(before.earth, cut: 9, filled: 7) == dig.earth(before.earth, after: 6), "and after the last one no more")
    }

    /// **The ground breaks up from where the blade goes in**, and not everywhere at once. And a heap begins where the earth lands.
    @Test(arguments: [true, false]) func itSpreads(_ isHole: Bool) throws {
        let hill = Self.hill(0.25), dig = try isHole ? Self.aHole(hill) : Self.aLevel(hill), n = isHole ? 3 : 1, stroke = dig.strokes[n]
        let whole = dig.earth(Earthwork(), after: n), next = dig.earth(Earthwork(), after: n + 1)
        for isCut in [true, false] {
            let middle = isCut ? stroke.into : stroke.onto, reach = dig.reach(of: n, isCut: isCut)
            #expect(isHole ? reach > 0.5 && reach < 1.6 : reach > 1.5, "it goes \(reach) m far")
            /// How much of it is done at every point that is about that far from there.
            func done(_ part: Double, _ away: ClosedRange<Double>) -> [Double] {
                let now = dig.earth(Earthwork(), cut: Double(n) + (isCut ? part : 1), filled: Double(n) + (isCut ? 0 : part))
                return dig.points.filter { $0.isCut == isCut && away.contains(simd_distance($0.at, middle) / reach) }.compactMap { point -> Double? in
                    let from = whole[point.i, point.j] ?? 0, to = next[point.i, point.j] ?? 0
                    return abs(to - from) > 0.01 ? ((now[point.i, point.j] ?? 0) - from) / (to - from) : nil
                }
            }
            let near = done(0.4, 0.0...0.35), far = done(0.4, 0.7...1.0), later = done(0.8, 0.7...0.9)
            #expect(near.count > 0 && near.allSatisfy { $0 > 0.4 }, "\(near)")
            #expect(far.count > 2 && far.allSatisfy { $0 == 0 }, "\(far)")
            #expect(later.count > 0 && later.allSatisfy { $0 > 0.3 && $0 <= 1 }, "\(later)")
        }
    }

    /// Wherever the blade is when it leaves it, and however fast that goes, it comes down on the heap, and nobody has to wait for it.
    @Test func whatTheyThrowComesDownOnTheHeap() {
        for up in [-3.0, 0, 1.5, 2.7, 9] {
            for high in [-1.2, -0.3, 0, 0.8, 1.6] {
                let from = SIMD3(10.0, 5, 10), to = SIMD3(10.9, 5 + high, 11.1), load = Dig.Load(from: from, to: to, rising: up)
                #expect(simd_distance(load.place(load.seconds), to) < 1e-6, "\(load.place(load.seconds)) from \(up) m/s to \(high) m up")
                #expect(load.place(0) == from && load.seconds > 0.25 && load.seconds < 1.3, "\(load.seconds) s from \(up) m/s to \(high) m up")
            }
        }
    }

    /// It leaves the blade as fast as that was going up, and from then on it falls like anything else.
    @Test func itGoesOnAsTheBladeWent() {
        let load = Dig.Load(from: SIMD3(0, 1, 0), to: SIMD3(1.3, 0.2, 0), rising: 2.7), after = [0, 0.1, 0.2].map { load.place($0).y }
        #expect(abs((after[1] - after[0]) / 0.1 - (2.7 - Dig.Load.drop * 0.05)) < 1e-6)
        #expect(abs((after[2] - 2 * after[1] + after[0]) / 0.01 + Dig.Load.drop) < 1e-6)
    }

    /// What somebody else has done to the ground meanwhile stays.
    @Test func itOnlyChangesWhatItIsAbout() throws {
        var before = Self.hill(0)
        let dig = try Self.aHole(before)
        before.earth[20, 20] = 0.4
        #expect(dig.earth(before.earth, after: 3)[20, 20] == 0.4)
    }

    // MARK: - A level place

    @Test(arguments: [0.2, 0.35, 0.5]) func itIsLevelAllRoundThem(_ slope: Double) throws {
        let before = Self.hill(slope), dig = try Self.aLevel(before), after = dig.done(on: before), level = before.height(atX: 32, z: 32)
        let worst = Self.change(from: before, to: after, within: 2).filter { simd_distance($0.at, Self.here) < DiggingRules.round - 0.1 }.map { abs(after.height(atX: $0.at.x, z: $0.at.y) - level) }.max()!
        #expect(worst < 0.03, "\(worst)")
        #expect(before.steepness(atX: 32, z: 32, within: 0.5) > 0.19)
    }

    /// And it goes over into the hill round it so that they can walk up and down there.
    @Test(arguments: [0.2, 0.35, 0.5]) func itsBanksCanBeWalkedOn(_ slope: Double) throws {
        let before = Self.hill(slope), dig = try Self.aLevel(before)
        for n in 0...dig.strokes.count {
            let most = Self.steepest(before.with(dig.earth(before.earth, after: n)), within: 7)
            #expect(most < LocomotionRules.steepest, "\(most) after \(n)")
        }
    }

    /// What all of this is for.
    @Test func onAHillsideThatIsTooSteepThereIsRoomForAShelterAndAFireThen() throws {
        let before = Self.hill(0.4), dig = try Self.aLevel(before), after = dig.done(on: before), last = try #require(dig.strokes.last)
        let facing = atan2(last.into.x - last.stand.x, last.into.y - last.stand.y), way = SIMD2(sin(facing), cos(facing))
        func hasRoom(_ terrain: Terrain) -> (shelter: Bool, fire: Bool) {
            let fire = last.stand + way * BuildSpot.ahead
            return (ShelterRules.place(from: last.stand, facing: facing, on: terrain, among: .none, fires: [], shelters: []) != nil, terrain.steepness(atX: fire.x, z: fire.y, within: FireKit.radius) < 0.2)
        }
        let was = hasRoom(before), now = hasRoom(after)
        #expect(!was.shelter && !was.fire)
        #expect(now.shelter, "right from where they are when they are through with it")
        #expect(now.fire)
    }

    @Test func onceItIsLevelThereIsNothingToDo() throws {
        let hill = Self.hill(0.3)
        let onALevel = Self.whyNotLevel(Self.hill(0)), onNearlyOne = Self.whyNotLevel(Self.hill(0.03)), onAHill = Self.whyNotLevel(hill)
        #expect(onALevel == .already)
        #expect(onNearlyOne == .already, "nobody sees that")
        #expect(onAHill == nil)
        let after = try Self.aLevel(hill).done(on: hill)
        let again = Self.whyNotLevel(after), beside = Self.level(after, round: Self.here + SIMD2(1.2, 0)) != nil
        #expect(again == .already)
        #expect(beside, "but it can be made bigger")
    }

    /// Beside a level place it is made bigger, and stays one place.
    @Test func aLevelPlaceCanBeMadeBigger() throws {
        let hill = Self.hill(0.3), level = hill.height(atX: 32, z: 32)
        var terrain = try Self.aLevel(hill).done(on: hill)
        for step in [SIMD2(1.4, 0.0), SIMD2(0, 1.4), SIMD2(-1.4, 0)] { terrain = try Self.aLevel(terrain, round: Self.here + step).done(on: terrain) }
        let place = Self.change(from: hill, to: terrain).filter { spot in [SIMD2.zero, SIMD2(1.4, 0), SIMD2(0, 1.4), SIMD2(-1.4, 0)].contains { simd_distance(spot.at, Self.here + $0) < DiggingRules.round - 0.15 } }
        let worst = place.map { abs(terrain.height(atX: $0.at.x, z: $0.at.y) - level) }.max()!
        #expect(place.count > 250 && worst < 0.05, "\(worst)")
    }

    /// Whoever stands between a hole and its heap puts back what was there.
    @Test func aHoleCanBeFilledAgain() throws {
        let before = Self.hill(0), hole = try Self.aHole(before), dug = hole.done(on: before)
        let into = hole.strokes[0].into, onto = hole.strokes[0].onto, way = (onto - into) / 100
        let line: [SIMD2<Double>] = (30...70).map { into + way * Double($0) }
        func off(_ at: SIMD2<Double>) -> Double { abs(dug.earth.change(atX: at.x, z: at.y)) }
        let between = try #require(line.min { off($0) < off($1) })
        let dig = try Self.aLevel(dug, round: between), after = dig.done(on: dug)
        let left = Self.change(from: before, to: after).map { abs($0.much) }
        #expect(left.max()! < 0.12, "\(left.max()!)")
        #expect(left.reduce(0, +) / 16 < 0.12)
        #expect(after.earth.isTorn(atX: hole.strokes[0].into.x, z: hole.strokes[0].into.y), "nothing grows there for all that")
        let throwing = simd_normalize(dig.strokes[0].onto - dig.strokes[0].into)
        #expect(simd_dot(throwing, simd_normalize(hole.strokes[0].into - hole.strokes[0].onto)) > 0.8, "off the heap and into the hole")
    }

    @Test func whereItIsTooSteepItCannotBeMadeLevel() {
        let steep = Self.whyNotLevel(Self.hill(0.75)), steepSand = Self.whyNotLevel(Self.hill(0.5), kind: { _, _ in .sand })
        #expect(steep == .impossible && steepSand == .impossible)
        let sand = Self.whyNotLevel(Self.hill(0.3), kind: { _, _ in .sand }), rock = Self.whyNotLevel(Self.hill(0.3), kind: { _, _ in .rock })
        #expect(sand == nil && rock == .impossible)
        // Rock can be as level as it likes: nobody has made that, and nobody can.
        let levelRock = Self.whyNotLevel(Self.hill(0), kind: { _, _ in .rock })
        #expect(levelRock == .impossible)
    }

    @Test func aTreeInAPlaceThatIsMadeLevelKeepsItsGround() throws {
        let before = Self.hill(0.35), trees = [Obstacle(x: 33.1, z: 32.4, radius: 0.25), Obstacle(x: 31.2, z: 33.0, radius: 0.3)]
        let dig = try Self.aLevel(before, among: Obstacles(trees)), after = dig.done(on: before)
        for tree in trees {
            #expect(Self.change(from: before, to: after).filter { simd_distance($0.at, SIMD2(tree.x, tree.z)) < tree.radius + 0.3 }.allSatisfy { $0.much == 0 })
        }
        #expect(Self.steepest(after) < LocomotionRules.steepest)
        #expect(abs(after.height(atX: 31.5, z: 31.3) - before.height(atX: 32, z: 32)) < 0.03, "and where none is it is level")
    }

    // MARK: - Where they stand for that

    /// They stand above it and throw down what is too much there: nobody throws earth uphill.
    @Test(arguments: [0.2, 0.5]) func theyStandAboveItAndThrowTheEarthDown(_ slope: Double) throws {
        let dig = try Self.aLevel(Self.hill(slope))
        for stroke in dig.strokes {
            #expect(stroke.stand.x > stroke.into.x + 0.8 && stroke.into.x > stroke.onto.x + 1)
            #expect(abs(simd_distance(stroke.stand, stroke.into) - DiggingRules.ahead) < 0.01)
            #expect(simd_distance(stroke.stand, Self.here) < 2.3)
        }
        #expect(Set(dig.strokes.map { [$0.stand.x, $0.stand.y] }).count > 1, "from more than one place")
        #expect(Set(dig.strokes.map { [$0.into.x, $0.into.y] }).count == dig.strokes.count, "and never twice into the same spot")
    }

    /// The more there is to do the longer it takes, and with every stroke there is something to be seen.
    @Test func howLongItTakesGoesByHowMuchThereIsToMove() throws {
        func strokes(_ slope: Double) throws -> Int { try Self.aLevel(Self.hill(slope)).strokes.count }
        let (little, much) = (try strokes(0.08), try strokes(0.5))
        #expect((3...5).contains(little) && (8...10).contains(much), "\(little) \(much)")
        let before = Self.hill(0.4), dig = try Self.aLevel(before)
        var last = 0.0
        for n in 1...dig.strokes.count {
            let sum = Self.moved(from: before, to: before.with(dig.earth(before.earth, after: n)))
            #expect(sum.out - last > 0.03, "\(n): \(sum.out - last)")
            last = sum.out
        }
    }

    /// **It comes about bit by bit.** What is round the first spot that they dig at goes first, and where the first load lands. Farther off there is grass yet.
    @Test func whereTheyHaveNotBeenThereIsGrassYet() throws {
        let dig = try Self.aLevel(Self.hill(0.4)), first = dig.strokes[0]
        func isDone(_ point: Dig.Point) -> Bool { point.heights[1] != point.heights[0] }
        for isCut in [true, false] {
            let all = dig.points.filter { $0.isCut == isCut }, middle = isCut ? first.into : first.onto
            func away(_ some: [Dig.Point]) -> Double { some.reduce(0) { $0 + simd_distance($1.at, middle) } / Double(max(some.count, 1)) }
            let done = all.filter(isDone), left = all.filter { !isDone($0) }
            #expect((0.1...0.6).contains(Double(done.count) / Double(all.count)), "\(done.count) of \(all.count) with the first stroke")
            #expect(away(done) < away(left) - 0.8, "\(away(done)) m from there, and the others \(away(left))")
        }
    }

    /// Somebody can be everywhere they have to stand for it, with the ground as it is by then, and gets from one to the next.
    @Test(arguments: [0.2, 0.5]) func theyCanGetToWhereTheyStand(_ slope: Double) throws {
        let before = Self.hill(slope), tree = Obstacle(x: 33.8, z: 32, radius: 0.3), obstacles = Obstacles([tree]), dig = try Self.aLevel(before, among: obstacles)
        var at = Self.here
        for (n, stroke) in dig.strokes.enumerated() {
            let terrain = before.with(dig.earth(before.earth, after: n))
            #expect(Shelter.shut(from: at, to: stroke.stand) { ShelterRules.canBe($0, on: terrain, among: obstacles) } == 0, "\(n)")
            at = stroke.stand
        }
    }

    /// They throw the earth from above. With trunks all round them there is no way to get there.
    @Test func withNoWayRoundItItIsNotMadeLevel() {
        let hill = Self.hill(0.2), trunks = (0..<12).map { n -> Obstacle in
            let way = Double(n) / 12 * 2 * .pi
            return Obstacle(x: Self.here.x + sin(way) * 1.4, z: Self.here.y + cos(way) * 1.4, radius: 0.1)
        }
        let isPossible = Self.level(hill) != nil, isShutIn = Self.whyNotLevel(hill, among: Obstacles(trunks))
        #expect(isPossible && isShutIn == .impossible)
    }

    // MARK: - On the island

    private static let island = WildlifeTests.island
    private static func kind(_ x: Double, _ z: Double) -> GroundCover.Kind { island.cover?.kind(atX: x, z: z, on: island.terrain) ?? .water }
    /// Places all over it where somebody can be, and which way they look there.
    private static func places(_ many: Int, seed: UInt64) -> [(at: SIMD2<Double>, facing: Double)] {
        var random = SeededRandom(seed: seed), places: [(at: SIMD2<Double>, facing: Double)] = []
        while places.count < many {
            let at = SIMD2(random.nextDouble(), random.nextDouble()) * island.terrain.extent, facing = random.nextDouble() * 2 * .pi
            guard island.terrain.height(atX: at.x, z: at.y) > island.terrain.definition.seaLevel + 0.8, LocomotionRules.canWalk(atX: at.x, z: at.y, on: island.terrain, among: island.obstacles),
                  LocomotionRules.leadsAnywhere(fromX: at.x, z: at.y, on: island.terrain, among: island.obstacles, trying: 0.5) else { continue }
            places.append((at, facing))
        }
        return places
    }

    /// Nearly everywhere that they get to, if it is not rock and not too steep.
    @Test func onTheIslandItCanBeDoneNearlyEverywhere() {
        var (all, holes, slopes, levels) = (0, 0, 0, 0)
        for (at, facing) in Self.places(400, seed: 77) where Self.island.terrain.steepness(atX: at.x, z: at.y, within: 1.5) < 0.5 {
            guard Self.kind(at.x, at.y) != .rock else { continue }
            all += 1
            if DiggingRules.hole(from: at, facing: facing, on: Self.island.terrain, among: Self.island.obstacles, kind: Self.kind) != nil { holes += 1 }
            guard Self.island.terrain.steepness(atX: at.x, z: at.y, within: 1.5) > 0.15, Self.kind(at.x, at.y) != .sand else { continue }
            slopes += 1
            if Self.level(Self.island.terrain, round: at, facing: facing, among: Self.island.obstacles, kind: Self.kind) != nil { levels += 1 }
        }
        #expect(all > 200 && slopes > 80)
        #expect(Double(holes) > 0.93 * Double(all), "\(holes) of \(all)")
        #expect(Double(levels) > 0.85 * Double(slopes), "\(levels) of \(slopes)")
    }

    /// However often somebody digs, they get away from there again: from where they stand and out of the hole.
    @Test func nobodyGetsStuckInWhatTheyHaveDug() {
        var random = SeededRandom(seed: 4_711), goes = 0, stuck: [SIMD2<Double>] = []
        for (n, start) in Self.places(16, seed: 5).enumerated() {
            var terrain = Self.island.terrain, at = start.at
            for go in 0..<7 {
                let facing = random.nextDouble() * 2 * .pi, isLevel = n % 3 == 2 && go % 3 == 2
                let dig = isLevel ? Self.level(terrain, round: at, facing: facing, among: Self.island.obstacles, kind: Self.kind)
                                  : DiggingRules.hole(from: at, facing: facing, on: terrain, among: Self.island.obstacles, kind: Self.kind)
                guard let dig, let last = dig.strokes.last else { continue }
                goes += 1
                terrain = dig.done(on: terrain)
                func isFine(_ spot: SIMD2<Double>) -> Bool {
                    LocomotionRules.canWalk(atX: spot.x, z: spot.y, on: terrain, among: Self.island.obstacles) && LocomotionRules.leadsAnywhere(fromX: spot.x, z: spot.y, on: terrain, among: Self.island.obstacles, trying: 0.5)
                }
                if !isFine(last.stand) || !(isLevel || isFine(last.into)) { stuck.append(at) }
                // Into it, or on from where they are.
                at = go % 2 == 0 && !isLevel ? last.into : last.stand
            }
        }
        #expect(goes > 60, "\(goes)")
        #expect(stuck.isEmpty, "\(stuck)")
    }
}

extension Dig {
    /// The ground once they are through with it.
    func done(on terrain: Terrain) -> Terrain { terrain.with(earth(terrain.earth, after: strokes.count)) }
}
