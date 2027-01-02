import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The fish of the sea round the island as they live, without anything to be seen of them.
struct ShoalsTests {
    /// A beach that goes straight north, with the sea to the west of it. The edge of the water is at 150, and ten metres out it is two metres deep.
    static let beach = coast(0.2)
    /// The same with as steep a beach as that, in metres up for every metre ahead.
    static func coast(_ steep: Double) -> Shore {
        let n = 361, row: [UInt16] = (0..<n).map { x in
            let high: Double = 12.0 + min(max((Double(x) - 150) * steep, -6), 2.5)
            return UInt16(high / 64 * 65_535)
        }
        let field = HeightField(width: n, depth: n, samples: (0..<n).flatMap { _ in row })
        return Shore(terrain: Terrain(field: field, definition: IslandDefinition(assetName: "beach", cellSize: 1, heightScale: 64, seaLevel: 12)), obstacles: .none)
    }
    static let homes = [SIMD2(144.5, 120.0), SIMD2(144.5, 190), SIMD2(144.5, 260)]
    private static let picture = 1.0 / 30

    private func some(_ homes: [SIMD2<Double>] = homes, day: Int = 1) -> Shoals { Shoals(homes, day: day, on: Self.beach) }
    private func water(_ at: SIMD2<Double>) -> Double { Self.beach.sea - Self.beach.ground(at) }

    /// Lets time go by with somebody who stands there, and `nil` with nobody.
    private func pass(_ shoals: inout Shoals, _ seconds: Double, near place: SIMD2<Double>?, each: (Shoals) -> Void = { _ in }) {
        for _ in 0..<Int(seconds / Self.picture) {
            shoals.step(Self.picture, near: place.map { .init(place: $0, speed: 0) }, on: Self.beach)
            each(shoals)
        }
    }

    // MARK: - Nobody in the water

    /// Five of them at each of their places, in the water and not in the sand, and none of them in another one. They go round there, and never fast.
    @Test(arguments: [1, 2, 3]) func theySwimWhereTheyLive(day: Int) {
        var shoals = some(day: day), was = shoals.all, gone = [Double](repeating: 0, count: was.count)
        #expect(was.count == 3 * FishRules.school && was.map(\.id) == Array(was.indices))
        var last: [Int: Double] = [:], (off, sand, air, near, step, turned) = (0.0, Double.infinity, Double.infinity, Double.infinity, 0.0, 0.0)
        pass(&shoals, 120, near: SIMD2(150.5, 120)) { shoals in
            for (one, before) in zip(shoals.all, was).prefix(FishRules.school) {
                let way = simd_distance(one.place, before.place)
                gone[one.id] += way
                off = max(off, simd_distance(one.place, Self.homes[0]))
                turned = max(turned, abs(remainder(one.heading - before.heading, 2 * .pi)) / Self.picture)
                if case .leaps = one.doing { last[one.id] = 0 } else { last[one.id, default: 9] += Self.picture }
                // Out of a jump it comes with more of it.
                guard let long = last[one.id], long > 1.2 else { continue }
                (sand, air, step) = (min(sand, self.water(one.place) - one.under), min(air, one.under), max(step, way / Self.picture))
                for other in shoals.all.prefix(one.id) where (last[other.id] ?? 9) > 1.2 {
                    near = min(near, simd_length(SIMD3(one.place.x - other.place.x, one.place.y - other.place.y, one.under - other.under)))
                }
            }
            was = shoals.all
        }
        #expect(off < FishRules.wide + 2.4, "\(off) m from where they live")
        #expect(sand > 0.12 && air > 0.14, "\(sand) m over the sand, and \(air) m under the surface")
        #expect(near > 0.16, "\(near) m from each other")
        #expect(step < 0.95 && turned < 2.6, "\(step) m a second, and \(turned) round")
        #expect(gone.prefix(FishRules.school).min()! > 12, "\(gone)")
    }

    /// Where the beach begins they turn back, and where the water is not as deep they swim higher. This is nearer to the edge than any of their places on the island.
    @Test func theyKeepOutOfTheShallows() {
        var shoals = some([SIMD2(145.5, 120)]), (deep, sand, air) = (Double.infinity, Double.infinity, Double.infinity)
        pass(&shoals, 120, near: SIMD2(150.5, 120)) { shoals in
            for one in shoals.all where one.doing == .swims { (deep, sand, air) = (min(deep, self.water(one.place)), min(sand, self.water(one.place) - one.under), min(air, one.under)) }
        }
        #expect(deep > 0.68 && sand > 0.17 && air > 0.14, "in \(deep) m of water, \(sand) m over the sand, and \(air) m under the surface")
    }

    /// They swim the way that they look, and the faster the more of them goes to and fro.
    @Test func theySwimAhead() {
        var shoals = some(), worst = 1.0, was = shoals.all
        pass(&shoals, 60, near: SIMD2(151, 120)) { shoals in
            for (one, before) in zip(shoals.all, was).prefix(FishRules.school) {
                let way = one.place - before.place
                if simd_length(way) > 0.15 * Self.picture { worst = min(worst, simd_dot(simd_normalize(way), SIMD2(sin(one.heading), cos(one.heading)))) }
            }
            was = shoals.all
        }
        #expect(worst > 0.94, "\(worst)")
    }

    /// The same day goes the same way, and another one does not.
    @Test func aDayIsWhatItIs() {
        func after(_ day: Int) -> [Fish] { var shoals = some(day: day); pass(&shoals, 30, near: SIMD2(152, 120)); return shoals.all }
        #expect(after(3) == after(3) && after(3) != after(4))
    }

    /// Nobody sees those that are far away, and nothing is worked out for them.
    @Test func theOnesFarAwayStayAsTheyAre() {
        var shoals = some()
        let before = shoals.all
        pass(&shoals, 5, near: SIMD2(151, 120))
        #expect(zip(before, shoals.all).filter { $0 != $1 }.map(\.0.id) == Array(0..<FishRules.school))
        // With nobody there at all it is the same for every one of them.
        let then = shoals.all
        pass(&shoals, 5, near: nil)
        #expect(shoals.all == then)
    }

    /// **Now and then one of them jumps**: out of the water, over in an arc, and back into it head first. That is how somebody finds them from afar.
    @Test func nowAndThenOneJumps() {
        var shoals = some(), high: [Int: Double] = [:], splashes = 0, long: [Int: Double] = [:], all: [Double] = [], steepest = (up: 0.0, down: 0.0)
        pass(&shoals, 300, near: SIMD2(152, 120)) { shoals in
            splashes += shoals.splashes.count
            for one in shoals.all {
                if case .leaps = one.doing {
                    high[one.id] = max(high[one.id] ?? 0, -one.under)
                    long[one.id, default: 0] += Self.picture
                    steepest = (max(steepest.up, one.pitch), min(steepest.down, one.pitch))
                } else if let top = high.removeValue(forKey: one.id) { all.append(top) }
            }
        }
        #expect(all.count >= 6 && all.count <= 26, "\(all.count) times in five minutes")
        #expect(all.allSatisfy { $0 > 0.25 && $0 < 0.75 }, "\(all)")
        #expect(abs(splashes - 2 * all.count) <= 1, "\(splashes) splashes of \(all.count) jumps")
        #expect(steepest.up > 0.7 && steepest.down < -0.7, "\(steepest)")
    }

    // MARK: - Somebody comes

    /// Whoever stays where the water ends may watch them, as near as that is.
    @Test func fromTheBeachTheyAreNotAfraid() {
        let edge = SIMD2(149.6, 120.0)
        var shoals = some([SIMD2(146, 120)]), isCalm = true, near = Double.infinity
        pass(&shoals, 40, near: edge) { shoals in
            for one in shoals.all {
                if case .flees = one.doing { isCalm = false }
                near = min(near, simd_distance(one.place, edge))
            }
        }
        // In the water that would be far too near.
        #expect(isCalm && near < FishRules.shy - 0.4, "\(near) m from whoever stands there")
    }

    /// **Whoever wades in to them has none of them left there.** They shoot off to where it is deep, and are back a while after nobody is in the water any more.
    @Test func whoWadesInHasNoneOfThem() {
        var shoals = some(), fastest = 0.0
        let there = Self.homes[0] + SIMD2(1.5, 0), mine = 0..<FishRules.school
        pass(&shoals, 1, near: SIMD2(151, 120))
        var was = shoals.all
        pass(&shoals, 2.5, near: there) { shoals in
            for i in mine { fastest = max(fastest, simd_distance(shoals.all[i].place, was[i].place) / Self.picture) }
            was = shoals.all
        }
        let off = mine.map { simd_distance(shoals.all[$0].place, there) }
        #expect(off.min()! > 4 && mine.allSatisfy { water(shoals.all[$0].place) > 1.6 }, "\(off)")
        #expect(fastest > 1.8 && fastest < 3.6, "\(fastest) m a second")
        // Nor do they come back to somebody who is still there.
        var near = Double.infinity
        pass(&shoals, 90, near: there) { shoals in for i in mine { near = min(near, simd_distance(shoals.all[i].place, there)) } }
        #expect(near > 3.5, "\(near) m from whoever is there")
        pass(&shoals, 70, near: SIMD2(151, 120))
        #expect(mine.allSatisfy { simd_distance(shoals.all[$0].place, Self.homes[0]) < FishRules.wide + 1.2 && shoals.all[$0].doing == .swims })
    }

    /// Nobody runs right into the arms of whoever it runs from. Past somebody who comes out of the deep they go off to the side, though that is farther.
    @Test func theyDoNotFleeIntoTheirArms() {
        var shoals = some(), near = Double.infinity
        let there = Self.homes[0] - SIMD2(2.6, 0), mine = 0..<FishRules.school
        pass(&shoals, 4, near: there) { shoals in for i in mine { near = min(near, simd_distance(shoals.all[i].place, there)) } }
        #expect(near > 0.65, "\(near) m from whoever is there")
        #expect(mine.allSatisfy { water(shoals.all[$0].place) > 1.6 })
    }

    /// A spear into the water is enough, and a tree that comes down is not their business, or an axe.
    @Test(arguments: [(DeerRules.Racket.spear, true), (.tree, false), (.chopping, false), (.digging, false)]) func whatComesDownBesideThem(what: DeerRules.Racket, flees: Bool) {
        var shoals = some()
        shoals.hear(what, at: Self.homes[0] + SIMD2(1, 1), on: Self.beach)
        #expect(shoals.all.prefix(FishRules.school).allSatisfy { if case .flees = $0.doing { flees } else { !flees } })
        #expect(shoals.all.dropFirst(FishRules.school).allSatisfy { $0.doing == .swims })
    }

    // MARK: - One of them is caught

    /// One that somebody has taken is not there any more that day, and the next morning all of them are.
    @Test func whoeverIsTakenIsMissingUntilTheMorning() {
        var shoals = some()
        shoals.take(2)
        #expect(shoals.all[2].doing == .isGone && shoals.near(Self.homes[0], within: 4) == 4)
        pass(&shoals, 200, near: SIMD2(151, 120))
        #expect(shoals.all[2].doing == .isGone && shoals.near(Self.homes[0], within: 4) == 4)
        shoals.settle(day: 2, on: Self.beach)
        #expect(shoals.near(Self.homes[0], within: 4) == 5)
    }

    // MARK: - Something falls in

    /// A float that comes down right over them makes room for itself and no more: those next to it shoot aside, and nobody goes away for good.
    @Test func aFloatOnlyMakesThemStart() {
        var shoals = some()
        let spot = shoals.all[1].place
        shoals.startle(at: spot, on: Self.beach)
        pass(&shoals, 1.2, near: SIMD2(151, 120))
        #expect(simd_distance(shoals.all[1].place, spot) > 0.7)
        pass(&shoals, 6, near: SIMD2(151, 120))
        #expect(shoals.near(Self.homes[0], within: 3) == 5 && shoals.all.prefix(5).allSatisfy { $0.doing == .swims })
    }

    /// **Whoever is curious comes**, slowly and straight up to it, and stays with its mouth in front of the hook.
    @Test(arguments: [SIMD2(1.0, 1.6), SIMD2(0.5, 5.5)]) func oneOfThemComesToTheHook(off: SIMD2<Double>) throws {
        var shoals = some()
        pass(&shoals, 2, near: SIMD2(150.2, 120))
        let hook = Self.homes[0] + off, id = try #require(shoals.curious(about: hook)), from = simd_distance(shoals.all[id].place, hook)
        #expect(shoals.all.allSatisfy { simd_distance($0.place, hook) >= from })
        shoals.lure(id, to: hook, under: 0.5)
        var long = 0.0, fastest = 0.0, was = shoals.all[id].place
        while !shoals.isThere(id), long < 20 {
            pass(&shoals, Self.picture, near: SIMD2(150.2, 120))
            long += Self.picture
            fastest = max(fastest, simd_distance(shoals.all[id].place, was) / Self.picture)
            was = shoals.all[id].place
        }
        #expect(shoals.isThere(id) && long > 0.8 && long < from / 0.35 + 3, "after \(long) s, from \(from) m")
        #expect(fastest < 0.8, "\(fastest) m a second")
        pass(&shoals, 3, near: SIMD2(150.2, 120))
        let one = shoals.all[id], mouth = one.place + SIMD2(sin(one.heading), cos(one.heading)) * Double(FishKit.ahead)
        #expect(simd_distance(mouth, hook) < 0.07 && abs(one.under - 0.5) < 0.06 && one.speed < 0.1, "its mouth is \(simd_distance(mouth, hook)) m from it")
    }

    /// One that is right over the hook goes back from it until it has it in front of its mouth: nothing would ever come of it otherwise.
    @Test func whoeverIsTooNearGoesBackALittle() throws {
        var shoals = some()
        pass(&shoals, 2, near: SIMD2(150.2, 120))
        let hook = shoals.all[1].place + shoals.all[1].ahead * 0.05, near = try #require(shoals.curious(about: hook))
        #expect(near == 1)
        shoals.lure(1, to: hook, under: shoals.all[1].under)
        pass(&shoals, 2.5, near: SIMD2(150.2, 120))
        #expect(shoals.isThere(1), "\(simd_distance(shoals.all[1].place, hook)) m from it")
    }

    /// Where none of them live one comes by all the same, from where it is deep. Nobody has seen it before.
    @Test func elsewhereOneComesByFromTheDeep() throws {
        var shoals = some()
        let hook = SIMD2(144.5, 155.0), many = shoals.all.count
        #expect(shoals.curious(about: hook) == nil)
        let stray = shoals.stray(to: hook, on: Self.beach), id = try #require(stray)
        #expect(id == many && shoals.all.count == many + 1 && simd_distance(shoals.all[id].place, hook) > 4 && water(shoals.all[id].place) > 1.6)
        shoals.lure(id, to: hook, under: 0.5)
        pass(&shoals, 20, near: SIMD2(150.2, 155))
        #expect(shoals.isThere(id))
        // There is never more than one like that.
        shoals.take(id)
        let next = shoals.stray(to: hook, on: Self.beach)
        #expect(next == many && shoals.all.count == many + 1)
    }

    /// One that came by and has no business there any more swims off again, and is gone where nobody sees it go. Until then no other one comes.
    @Test func whoeverCameByGoesBackToTheDeep() throws {
        var shoals = some()
        let hook = SIMD2(144.5, 155.0), stray = shoals.stray(to: hook, on: Self.beach), id = try #require(stray)
        shoals.lure(id, to: hook, under: 0.5)
        pass(&shoals, 20, near: SIMD2(150.2, 155))
        #expect(shoals.isThere(id))
        shoals.forget(id, on: Self.beach)
        var was = shoals.all[id].place, most = 0.0, seconds = 0.0
        pass(&shoals, 1, near: SIMD2(150.2, 155)) { shoals in
            most = max(most, simd_distance(shoals.all[id].place, was))
            was = shoals.all[id].place
        }
        #expect(shoals.all[id].doing != .isGone && most < 0.15, "it is gone from one picture to the next")
        let another = shoals.stray(to: hook, on: Self.beach)
        #expect(another == nil)
        while shoals.all[id].doing != .isGone, seconds < 20 {
            pass(&shoals, Self.picture, near: SIMD2(150.2, 155))
            seconds += Self.picture
        }
        #expect(seconds < 12 && water(shoals.all[id].place) > 1.6, "after \(seconds) s, \(water(shoals.all[id].place)) m deep")
        let next = shoals.stray(to: hook, on: Self.beach)
        #expect(next == id)
    }

    /// Whoever stands in the water up to their knees and pulls one of them in has not driven the others away with that. The one on the hook is no sign of anybody.
    @Test func theOneOnTheHookFrightensNobody() {
        var shoals = some()
        let stands = SIMD2(148.8, 124.4), others = 1..<FishRules.school
        pass(&shoals, 1, near: stands)
        #expect(water(stands) > FishRules.wades && shoals.all.prefix(5).allSatisfy { $0.doing == .swims }, "they are far enough from there for that")
        for k in 0..<120 {
            let way = stands - Self.homes[0], place = Self.homes[0] + way * (0.8 * Double(k) / 120)
            shoals.pull(0, to: place, under: 0.16, heading: atan2(way.x, way.y), pitch: 0, speed: 0.9, Self.picture)
            pass(&shoals, Self.picture * 1.01, near: stands)
        }
        #expect(simd_distance(shoals.all[0].place, stands) < 1.5 && others.allSatisfy { shoals.all[$0].doing == .swims })
    }

    // MARK: - The island

    /// The island with its fish, and where a float comes down in each of eight directions from every place at which somebody can stand with their rod, two metres apart.
    private static func island() throws -> (shore: Shore, shoals: Shoals, casts: [(stands: SIMD2<Double>, spot: SIMD2<Double>)]) {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), obstacles = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle))
        let shore = Shore(terrain: terrain, obstacles: obstacles)
        var casts: [(stands: SIMD2<Double>, spot: SIMD2<Double>)] = []
        for x in stride(from: 1.0, to: 512, by: 2) {
            for z in stride(from: 1.0, to: 512, by: 2) {
                let at = SIMD2(x, z), high = shore.ground(at) - shore.sea
                guard high > -AnglingRules.wet, high < AnglingRules.dry, obstacles.isClear(x: x, z: z, radius: Obstacles.body) else { continue }
                for k in 0..<8 {
                    let spot = AnglingRules.spot(from: at, toward: at + SIMD2(sin(Double(k) * .pi / 4), cos(Double(k) * .pi / 4)) * 5, on: shore)
                    spot.map { casts.append((at, $0)) }
                }
            }
        }
        return (shore, Shoals(terrain.definition.shoals, day: 1, on: shore), casts)
    }

    /// **Wherever somebody can fish, one comes by.** There is no bay that is so wide that none of them would ever get there, and nobody waits longer than it takes.
    @Test func oneComesByWhereverTheyFish() throws {
        let (shore, shoals, casts) = try Self.island()
        var count = 0, alone: [SIMD2<Double>] = [], farthest = (far: 0.0, stands: SIMD2<Double>.zero, spot: SIMD2<Double>.zero)
        for (at, spot) in casts where shoals.curious(about: spot) == nil {
            var some = shoals
            count += 1
            guard let id = some.stray(to: spot, on: shore) else { alone.append(spot); continue }
            let far = simd_distance(some.all[id].place, spot)
            if far > farthest.far { farthest = (far, at, spot) }
        }
        #expect(count > 1_000 && alone.isEmpty, "\(alone.count) of \(count), as at \(alone.prefix(3))")
        // And where it has the longest way it gets there as well.
        var some = shoals, angling = Angling(at: farthest.spot, from: farthest.stands, seed: 1), long = 0.0, isUnder = false
        while !isUnder, long < 120 {
            some.step(Self.picture, near: .init(place: farthest.stands, speed: 0), on: shore)
            long += Self.picture
            for event in angling.step(Self.picture, isPulling: false, &some, on: shore) { if case .goesUnder = event { isUnder = true } }
        }
        #expect(isUnder && long < 60, "after \(long) s, from \(farthest.far) m")
    }

    /// **Whoever gets away is off to where it is deep, from every hook and from the last metre of every fight.** The one that only came by is gone once it is there, and nobody is to see that.
    /// Nothing is in their way. One of five thousand brushes against a rock, as each one of a school swims to a spot of its own.
    @Test func whoeverGetsAwayIsOffToTheDeep() throws {
        let (shore, shoals, casts) = try Self.island()
        func water(_ at: SIMD2<Double>) -> Double { shore.sea - shore.ground(at) }
        var count = 0, shallow: [(SIMD2<Double>, Double)] = [], blocked: [SIMD2<Double>] = []
        for (at, spot) in casts {
            let way = simd_normalize(at - spot), far = simd_distance(at, spot)
            var last = 0.0
            while last + 0.05 < far - AnglingRules.near, water(spot + way * (last + 0.05)) > AnglingRules.room { last += 0.05 }
            for place in [spot, spot + way * last] {
                var some = shoals
                let one: Int? = some.curious(about: spot) ?? some.stray(to: spot, on: shore), id = try #require(one)
                some.pull(id, to: place, under: 0.2, heading: 0, pitch: 0, speed: 0, Self.picture)
                some.lose(id, from: at, on: shore)
                guard case .flees(let goal) = some.all[id].doing else { continue }
                count += 1
                if water(goal) < 1.6 { shallow.append((place, water(goal))) }
                let long = simd_distance(goal, place), there = (goal - place) / max(long, 0.01)
                for gone in stride(from: 0.5, to: long, by: 0.5) where !shore.obstacles.isClear(x: place.x + there.x * gone, z: place.y + there.y * gone, radius: 0.1) || water(place + there * gone) < 0.25 {
                    blocked.append(place)
                    break
                }
            }
        }
        #expect(count > 4_000 && shallow.isEmpty, "\(shallow.count) of \(count), as from \(shallow.prefix(3))")
        #expect(blocked.count < 2, "\(blocked.count) of \(count), as from \(blocked.prefix(3))")
    }

    /// **At every one of their places they can be seen from the shore, and fished for.** The water there is as shallow as that takes, nothing sticks out of it, and from somewhere near
    /// somebody can throw a float right in among them.
    @Test func everyPlaceOnTheIslandIsAGoodOne() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02), obstacles = Obstacles(IslandThings.load(.farshore02, from: .module).map(\.obstacle)), shore = Shore(terrain: terrain, obstacles: obstacles)
        let homes = terrain.definition.shoals
        #expect(homes.count >= 16)
        for (n, home) in homes.enumerated() {
            let deep = shore.sea - shore.ground(home)
            #expect(deep > 0.95 && deep < 1.3, "\(home): \(deep) m")
            let round = (0..<16).map { home + SIMD2(sin(Double($0) * .pi / 8), cos(Double($0) * .pi / 8)) * 1.6 }
            #expect(round.allSatisfy { shore.sea - shore.ground($0) > 0.65 } && round.allSatisfy { obstacles.isClear(x: $0.x, z: $0.y, radius: 0.3) }, "\(home) has no room round it")
            for other in homes.dropFirst(n + 1) { #expect(simd_distance(home, other) > 60, "\(home) and \(other)") }
            let stands = (0..<72).contains { k in
                stride(from: 3.0, through: 6.0, by: 0.25).contains { far in
                    let at = home + SIMD2(sin(Double(k) * .pi / 36), cos(Double(k) * .pi / 36)) * far
                    guard obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body), let spot = AnglingRules.spot(from: at, toward: home, on: shore) else { return false }
                    return simd_distance(spot, home) < 0.8
                }
            }
            #expect(stands, "nobody can fish at \(home)")
        }
    }
}
