import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Fishing as the rules have it, from where the float may go to the fish that comes out of the water.
struct AnglingRulesTests {
    private static let beach = ShoalsTests.beach, picture = 1.0 / 30
    /// Ankle-deep in front of the first school, and where the float comes down from there.
    private static let stands = SIMD2(149.6, 120.0), spot = SIMD2(145.0, 120.6)

    // MARK: - Where the float goes

    /// It goes where they look: no farther than the cord is long, and no nearer than where there is enough water for it.
    @Test func theFloatGoesWhereTheyLook() throws {
        func spot(_ goal: SIMD2<Double>, from place: SIMD2<Double> = SIMD2(150.2, 120)) throws -> SIMD2<Double> { try #require(AnglingRules.spot(from: place, toward: goal, on: Self.beach)) }
        #expect(try simd_distance(spot(SIMD2(145, 121.5)), SIMD2(145, 121.5)) < 0.01)
        let far = try spot(SIMD2(90, 120)), near = try spot(SIMD2(149, 120))
        #expect(abs(simd_distance(far, SIMD2(150.2, 120)) - AnglingRules.reach.upperBound) < 0.01 && abs(far.y - 120) < 0.01)
        #expect(Self.beach.sea - Self.beach.ground(near) >= AnglingRules.water && near.x > 145.9 && abs(near.y - 120) < 0.01, "\(near)")
    }

    /// Nobody fishes on land, or up to the hips in the sea, or over a rock.
    @Test func whereNobodyFishes() {
        func can(_ place: SIMD2<Double>, toward goal: SIMD2<Double>, _ shore: Shore = Self.beach) -> Bool { AnglingRules.spot(from: place, toward: goal, on: shore) != nil }
        #expect(can(SIMD2(150, 120), toward: SIMD2(140, 120)) && can(SIMD2(148, 120), toward: SIMD2(140, 120)))
        #expect(!can(SIMD2(150, 120), toward: SIMD2(160, 120)), "toward the land")
        #expect(!can(SIMD2(154, 120), toward: SIMD2(140, 120)), "from up there the cord does not reach the water")
        // Where the beach is steep the water is near enough, and it is a matter of how high up they are.
        let steep = ShoalsTests.coast(0.4)
        #expect(can(SIMD2(151.5, 120), toward: SIMD2(140, 120), steep) && !can(SIMD2(152.1, 120), toward: SIMD2(140, 120), steep), "0.6 m over the sea, and 0.84 m")
        #expect(!can(SIMD2(147.4, 120), toward: SIMD2(140, 120)), "half a metre deep in it")
        // Along the edge it is nowhere deep enough.
        #expect(!can(SIMD2(150, 120), toward: SIMD2(149, 130)))
        var rocky = Self.beach
        rocky.obstacles = Obstacles([Obstacle(x: 147.5, z: 120, radius: 0.5, top: 1)])
        #expect(!can(SIMD2(150, 120), toward: SIMD2(144, 120), rocky) && can(SIMD2(150, 124), toward: SIMD2(144, 124), rocky))
    }

    // MARK: - Until one bites

    /// A float that has come down there, and the fish round it.
    private struct Water {
        var shoals: Shoals, angling: Angling, clock = 0.0, events: [(at: Double, what: Angling.Event)] = []
        let stands: SIMD2<Double>, shore: Shore
        init(_ seed: UInt64, from stands: SIMD2<Double> = AnglingRulesTests.stands, at spot: SIMD2<Double> = AnglingRulesTests.spot, _ homes: [SIMD2<Double>] = ShoalsTests.homes, on shore: Shore = AnglingRulesTests.beach) {
            (self.stands, self.shore, shoals) = (stands, shore, Shoals(homes, day: 1, on: shore))
            for _ in 0..<Int(seed % 9) * 20 { shoals.step(AnglingRulesTests.picture, near: .init(place: stands, speed: 0), on: shore) }
            angling = Angling(at: spot, from: stands, seed: seed)
        }
        mutating func step(isPulling: Bool = false) {
            shoals.step(AnglingRulesTests.picture, near: .init(place: stands, speed: 0), on: shore)
            clock += AnglingRulesTests.picture
            for event in angling.step(AnglingRulesTests.picture, isPulling: isPulling, &shoals, on: shore) { events.append((clock, event)) }
        }
        /// - Returns: whether it is so far before that much time is over.
        mutating func wait(_ most: Double = 90, until isSo: (Water) -> Bool) -> Bool {
            let end = clock + most
            while clock < end { step(); if isSo(self) { return true } }
            return false
        }
        func isUnder() -> Bool { if case .under = angling.stage { true } else { false } }
        func times(_ what: Angling.Event) -> [Double] { events.filter { $0.what == what }.map(\.at) }
    }

    /// **Somebody comes after a while, tries it, and takes it.** Long enough to look forward to it, and not so long that anybody gets tired of it.
    @Test func afterAWhileOneBites() {
        var all: [Double] = [], nibbles: [Int] = [], untried = 0
        for seed in 1...40 as ClosedRange<UInt64> {
            var water = Water(seed)
            guard water.wait(until: { $0.isUnder() }) else { #expect(Bool(false), "nobody came for \(seed)"); continue }
            all.append(water.clock)
            nibbles.append(water.times(.nibbles).count)
            if water.angling.fish == nil { untried += 1 }
            #expect(water.times(.goesUnder).count == 1)
        }
        let middle = all.sorted()[all.count / 2]
        #expect(all.min()! > 4 && all.max()! < 26 && middle > 7 && middle < 14, "from \(all.min()!) to \(all.max()!) s, and mostly \(middle)")
        #expect(nibbles.max()! <= 3 && Set(nibbles).count >= 3 && nibbles.reduce(0, +) > all.count, "\(nibbles)")
        #expect(untried == 0)
    }

    /// The float moves a little when they try it, and is gone when they take it. It does not jump about.
    @Test func theFloatTellsWhatGoesOn() {
        var water = Water(5), still = 0.0, tried = 0.0, fastest = 0.0, was = (dip: 0.0, at: water.angling.float)
        _ = water.wait { water in
            let now = (dip: water.angling.dip, at: water.angling.float)
            switch water.angling.stage {
            case .waits, .comes: still = max(still, abs(now.dip))
            case .nibbles: tried = max(tried, now.dip)
            default: break
            }
            fastest = max(fastest, abs(now.dip - was.dip), simd_distance(now.at, was.at))
            was = now
            return water.isUnder()
        }
        #expect(still < 0.002 && tried > 0.008 && tried < 0.045, "\(still) m, and then \(tried)")
        _ = water.wait(0.6) { _ in false }
        #expect(water.angling.dip > 0.15, "it is \(water.angling.dip) m under")
        #expect(fastest < 0.075, "\(fastest) m in a picture")
    }

    /// What floats is never from one moment to the next somewhere else: not as it comes back after one that has let go, nor as it goes along with the one on the hook.
    @Test func theFloatNeverJumps() {
        var water = Water(5), fastest = (free: 0.0, on: 0.0), was = water.angling.float
        func way(_ water: Water) -> Double { defer { was = water.angling.float }; return simd_distance(water.angling.float, was) }
        _ = water.wait { fastest.free = max(fastest.free, way($0)); return !$0.times(.isLate).isEmpty }
        let off = simd_distance(water.angling.float, Self.spot)
        _ = water.wait { fastest.free = max(fastest.free, way($0)); return $0.isUnder() }
        let isOn = water.angling.strike(&water.shoals, on: Self.beach)
        let start = water.clock
        while case .fights(let fight) = water.angling.stage, water.clock < start + 60 {
            water.step(isPulling: !fight.isDashing)
            fastest.on = max(fastest.on, way(water))
        }
        #expect(off > 0.25 && isOn && water.times(.lands).count == 1, "\(off) m from where it was")
        #expect(fastest.free < 0.05 && fastest.on < 0.12, "\(fastest) m in a picture")
    }

    /// Right in the middle of them it makes them start, and there is no better place for it: one of them has a look at it as soon as ever.
    @Test func inTheMiddleOfThemIsTheBestPlace() {
        var (starts, waits) = (0, [Double]())
        for seed in 1...60 as ClosedRange<UInt64> {
            var water = Water(seed)
            let middle = water.shoals.all.prefix(FishRules.school).map(\.place).reduce(.zero, +) / Double(FishRules.school)
            water.angling = Angling(at: middle, from: Self.stands, seed: seed)
            water.step()
            func isOff(_ fish: Fish) -> Bool { if case .starts = fish.doing { true } else { false } }
            if water.shoals.all.prefix(FishRules.school).allSatisfy(isOff) { starts += 1 }
            if case .waits(let left) = water.angling.stage { waits.append(left) }
        }
        #expect(starts > 5, "they never were so close together")
        #expect(waits.count == 60 && waits.max()! <= AnglingRules.wait.upperBound, "up to \(waits.max() ?? 0) s")
    }

    /// Where no school is it takes about three times as long, and then one comes as well.
    @Test func elsewhereItTakesLonger() {
        func middle(_ stands: SIMD2<Double>, _ spot: SIMD2<Double>) -> Double {
            let all = (1...20 as ClosedRange<UInt64>).compactMap { seed -> Double? in var water = Water(seed, from: stands, at: spot); return water.wait(200, until: { $0.isUnder() }) ? water.clock : nil }
            return all.count == 20 ? all.sorted()[10] : .infinity
        }
        let (among, elsewhere) = (middle(Self.stands, Self.spot), middle(SIMD2(149.6, 155), SIMD2(145, 155)))
        #expect(elsewhere > 2 * among && elsewhere < 4.5 * among, "\(elsewhere) s, and \(among) where they live")
    }

    /// **Somebody has a second and a half to pull.** After that it has let go, and sooner or later there is another one.
    @Test(arguments: [0.0, 0.5, 1.0, 1.4, 1.6]) func whoPullsInTimeHasIt(after: Double) {
        var water = Water(3)
        #expect(water.wait { $0.isUnder() })
        let fish = water.angling.fish
        _ = water.wait(after) { _ in false }
        let isOn = water.angling.strike(&water.shoals, on: Self.beach)
        #expect(isOn == (after < AnglingRules.bite) && (fish.map { water.shoals.all[$0].doing == .isOn } == true) == isOn)
        guard !isOn else { return }
        #expect(water.times(.isLate).count == 1)
    }
    @Test func afterOneThatGotAwayThereIsAnother() {
        var water = Water(3)
        #expect(water.wait { $0.isUnder() } && water.wait(3) { !$0.isUnder() } && water.times(.isLate).count == 1)
        #expect(water.angling.dip < 0.2)
        #expect(water.wait { $0.isUnder() } && water.times(.goesUnder).count == 2, "nobody came again")
    }

    /// Whoever pulls while it still tries has frightened it. And whoever pulls when there is nobody there has only taken the float out of the water.
    @Test func whoPullsTooEarlyHasNothing() {
        var water = Water(2)
        #expect(water.wait { if case .nibbles = $0.angling.stage { true } else { false } })
        let fish = water.angling.fish!
        let hasIt = water.angling.strike(&water.shoals, on: Self.beach)
        #expect(!hasIt && water.angling.stage == .isOut)
        if case .flees = water.shoals.all[fish].doing {} else { #expect(Bool(false), "it stays: \(water.shoals.all[fish].doing)") }
        var other = Water(2)
        other.step()
        let isOn = other.angling.strike(&other.shoals, on: Self.beach)
        #expect(!isOn && other.angling.stage == .isOut)
    }

    // MARK: - Until it is out

    /// What somebody does who sees what goes on, a quarter of a second later. Or who does not care.
    private enum Hand: CaseIterable { case good, holds, lets }
    private struct Course {
        var lands = 0, tears = 0, slips = 0, long: [Double] = [], dashes: [Int] = [], fastest = 0.0, farthest = 0.0
        /// How much of it was in the sand at most: while it swims off with the hook, and when they pull at it. And how far from them it came out.
        var taken = -Double.infinity, dry = -Double.infinity, ends: [Double] = []
        /// How far it got to the side each time that it fought.
        var sides: [Double] = []
    }
    /// - Parameter late: how long it has had the hook when they pull it up.
    private func fights(_ hand: Hand, _ seeds: ClosedRange<UInt64> = 1...40, late: Double = 0, from stands: SIMD2<Double> = stands, at spot: SIMD2<Double> = spot, _ homes: [SIMD2<Double>] = ShoalsTests.homes, on shore: Shore = beach) -> Course {
        var all = Course()
        func dry(_ one: Fish) -> Double { one.under - (shore.sea - shore.ground(one.place)) }
        for seed in seeds {
            var water = Water(seed, from: stands, at: spot, homes, on: shore)
            guard water.wait(until: { $0.isUnder() }), case let fish = water.angling.fish! else { continue }
            _ = water.wait(late) { all.taken = max(all.taken, dry($0.shoals.all[fish])); return false }
            guard water.angling.strike(&water.shoals, on: shore) else { continue }
            let start = water.clock
            var seen: [Bool] = [], was = water.shoals.all[fish].place, first: Double?, from: Double?
            while case .fights(let fight) = water.angling.stage, water.clock < start + 60 {
                seen.append(fight.isDashing)
                if let began = from, !fight.isDashing { all.sides.append(abs(fight.aside - began) * fight.far) }
                from = fight.isDashing ? from ?? fight.aside : nil
                let isDashing = seen.count > 8 ? seen[seen.count - 8] : false
                water.step(isPulling: hand == .good ? !isDashing : hand == .holds)
                guard case .fights = water.angling.stage else { break }
                let now = water.shoals.all[fish], far = simd_distance(now.place, water.stands)
                first = first ?? far
                all.fastest = max(all.fastest, simd_distance(now.place, was) / Self.picture)
                all.farthest = max(all.farthest, far - first!)
                all.dry = max(all.dry, dry(now))
                was = now.place
            }
            if !water.times(.lands).isEmpty { all.ends.append(simd_distance(was, water.stands)) }
            all.lands += water.times(.lands).count
            all.tears += water.times(.tears).count
            all.slips += water.times(.slips).count
            all.long.append(water.clock - start)
            all.dashes.append(water.times(.dashes).count)
        }
        return all
    }

    /// **Who pulls while it rests and lets go while it fights has it every time,** in a few seconds.
    @Test func whoMindsItHasIt() {
        let all = fights(.good), middle = all.long.sorted()[all.long.count / 2]
        #expect(all.long.count == 40 && all.lands == 40, "\(all.lands) of \(all.long.count), \(all.tears) torn and \(all.slips) gone")
        #expect(all.long.min()! > 3.5 && all.long.max()! < 15 && middle > 5 && middle < 10.5, "from \(all.long.min()!) to \(all.long.max()!) s, and mostly \(middle)")
        #expect(all.dashes.min()! >= 2, "\(all.dashes)")
        #expect(all.fastest < 3.2 && all.farthest < 0.6 && all.dry < -0.04, "\(all.fastest) m a second, \(all.farthest) m farther off than it was, and \(-all.dry) m over the sand")
    }

    /// **Where the water ends they have it out**, however far from them that is: nobody pulls a fish through the sand. And it does not go up there by itself either.
    @Test func whereTheWaterEndsTheyHaveItOut() {
        // From 0.32 m over the sea, and the edge is 1.6 m from them. Then along the beach.
        let high = fights(.good, 1...20, from: SIMD2(151.6, 120), at: SIMD2(146.1, 120.6)), along = fights(.good, 1...20, from: SIMD2(150.4, 120), at: SIMD2(146.2, 116.4))
        for (all, what) in [(high, "from up there"), (along, "along the beach")] {
            #expect(all.lands == 20 && all.dry < -0.04, "\(what): \(all.lands) of 20, and \(-all.dry) m over the sand")
        }
        #expect(high.ends.min()! > 1.9 && high.ends.max()! < 2.5, "\(high.ends)")
        #expect(along.sides.count > 30 && along.sides.min()! > 0.25, "it gets \(along.sides.sorted().prefix(12)) m to the side, \(along.sides.count) times")
    }

    /// The same wherever on the island somebody can fish.
    @Test func nowhereOnTheIslandIsItPulledThroughTheSand() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), obstacles = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle)), shore = Shore(terrain: terrain, obstacles: obstacles)
        var count = 0, worst = (dry: -Double.infinity, at: ""), taken = -Double.infinity, lost = 0
        for (n, home) in terrain.definition.shoals.enumerated() {
            for k in 0..<18 {
                let way = SIMD2(sin(Double(k) * .pi / 9), cos(Double(k) * .pi / 9))
                // From as far up the beach as the cord is long enough for.
                guard let far = stride(from: 8.0, through: 3.5, by: -0.5).first(where: { far in
                    let at = home + way * far
                    return obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body) && AnglingRules.spot(from: at, toward: home, on: shore) != nil
                }), let spot = AnglingRules.spot(from: home + way * far, toward: home, on: shore) else { continue }
                let one = fights(.good, UInt64(k + 1)...UInt64(k + 1), late: 1.4, from: home + way * far, at: spot, [home], on: shore)
                (count, lost) = (count + one.long.count, lost + one.long.count - one.lands)
                if one.dry > worst.dry { worst = (one.dry, "school \(n), \(k) round and \(far) m from it") }
                taken = max(taken, one.taken)
            }
        }
        #expect(count > 60 && lost == 0, "\(lost) of \(count) got away")
        #expect(worst.dry < -0.04, "\(-worst.dry) m over the sand: \(worst.at)")
        #expect(taken < -0.12, "it swims off with the hook \(-taken) m over the sand")
    }

    /// Who only pulls tears the cord, and who does nothing at all has lost it after a while.
    @Test func whoDoesNotHasNot() {
        let holds = fights(.holds), lets = fights(.lets)
        #expect(holds.tears >= 32 && holds.tears + holds.lands == 40 && holds.slips == 0, "\(holds.tears) of \(holds.long.count) tear")
        #expect(lets.slips == 40 && lets.long.min()! > AnglingRules.slack, "\(lets.slips), after \(lets.long.min()!) s")
    }

    /// **Who does it wrong is told,** and nobody else: to let go while it fights, and to hold on while it rests.
    @Test func onlyWhoDoesItWrongIsTold() {
        for (hand, most) in [(Hand.good, 0), (.holds, 1), (.lets, 1)] {
            var notes: Set<String> = []
            for seed in 1...10 as ClosedRange<UInt64> {
                var water = Water(seed), seen: [Bool] = []
                guard water.wait(until: { $0.isUnder() }), water.angling.strike(&water.shoals, on: Self.beach) else { continue }
                let start = water.clock
                while case .fights(let fight) = water.angling.stage, water.clock < start + 60 {
                    if let note = fight.note { notes.insert("\(note)") }
                    seen.append(fight.isDashing)
                    water.step(isPulling: hand == .good ? !(seen.count > 8 ? seen[seen.count - 8] : false) : hand == .holds)
                }
            }
            #expect(notes.count == most && notes.isSubset(of: [hand == .holds ? "letGo" : "hold"]), "\(hand): \(notes)")
        }
    }

    /// The same float at the same time has the same luck.
    @Test func luckIsWhatItIs() {
        func after(_ seed: UInt64) -> Double { var water = Water(seed); _ = water.wait { $0.isUnder() }; return water.clock }
        #expect(after(9) == after(9) && Set((1...8).map { after($0) }).count > 4)
    }
}
