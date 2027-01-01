import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What a shelter is made of, and where one can stand.
struct ShelterRulesTests {
    /// A log of the usual size.
    private static let log = LogSize(long: 1.53, thick: 0.135)
    /// Every size there is on the island, more or less: a tree makes logs from the shortest and thinnest to the longest and thickest.
    private static let sizes: [LogSize] = [1.32, 1.39, 1.53, 1.68, 1.83, 1.96].flatMap { long in [0.100, 0.118, 0.135, 0.155, 0.179].map { LogSize(long: long, thick: $0) } }

    private func shelter(_ logs: [LogSize] = [], x: Double = 0, z: Double = 0, yaw: Double = 0) -> Shelter {
        Shelter(id: UUID(), place: Shelter.Place(x: x, z: z, yaw: yaw), logs: logs)
    }

    /// All of it, out of logs that are like those, one after the other.
    private func built(of sizes: [LogSize]) -> (shelter: Shelter, parts: [Shelter.Part]) {
        var shelter = shelter(), parts: [Shelter.Part] = []
        while !shelter.isDone, parts.count < 40 {
            let log = sizes[parts.count % sizes.count]
            parts.append(shelter.part(for: log))
            shelter.logs.append(log)
        }
        return (shelter, parts)
    }

    // MARK: - What it is made of

    @Test func aPostOnEitherSideComesFirstThenTheBeamAndThenTheRoof() {
        let parts = built(of: [Self.log]).parts
        #expect(parts.prefix(3) == [.post(at: Shelter.apart / 2), .post(at: -Shelter.apart / 2), .beam])
        for part in parts.dropFirst(3) {
            guard case .roof = part else { Issue.record("\(part) after the beam"); continue }
        }
    }

    /// Whoever puts them there has the log on their left shoulder and faces the shelter. What is on the roof already has to be on
    /// their other side: the log would go through it.
    @Test func theRoofGrowsTowardTheLeftOfWhoeverBuildsIt() {
        let ats = built(of: Self.sizes).parts.compactMap { if case .roof(let at) = $0 { at } else { nil } }
        #expect(ats.count > 3)
        // Facing it they look against +z, so their left is against +x.
        #expect(zip(ats, ats.dropFirst()).allSatisfy { $0 > $1 })
    }

    /// Side by side, close enough for a roof, and never one in another.
    @Test func theLogsOfTheRoofLieSideBySide() {
        for start in Self.sizes.indices {
            let sizes = Array(Self.sizes[start...] + Self.sizes[..<start]), (shelter, parts) = built(of: sizes)
            let roof = zip(parts, shelter.logs).compactMap { part, log in if case .roof(let at) = part { (at: at, thick: log.thick) } else { nil } }
            for (a, b) in zip(roof, roof.dropFirst()) {
                let between = a.at - b.at - a.thick - b.thick
                #expect(between > 0 && between < 0.03, "\(between) m between two of them")
            }
        }
    }

    /// Whatever they bring: every log of the roof lies on the beam, and where it ends there is no room for another one.
    @Test func itIsDoneWhenThereIsNoRoomLeftOnTheBeam() {
        for beam in Self.sizes {
            for start in Self.sizes.indices {
                let sizes = [Self.log, Self.log, beam] + Self.sizes[start...] + Self.sizes[..<start], (shelter, parts) = built(of: sizes)
                let roof = zip(parts, shelter.logs).compactMap { part, log in if case .roof(let at) = part { (at: at, thick: log.thick) } else { nil } }
                #expect(roof.allSatisfy { abs($0.at) < beam.long / 2 - 0.015 }, "a log beside the beam")
                // Of the usual size it would lie on the very end of the beam, or beside it.
                let next = roof.last!.at - roof.last!.thick - Self.log.thick
                #expect(next + beam.long / 2 < 0.08, "room for another one")
            }
        }
    }

    /// The roof begins at one end of the beam, and ends at the last of its logs.
    @Test func thereIsMoreRoofWithEveryLogOfIt() throws {
        let all = built(of: Self.sizes)
        var shelter = shelter(), start = 0.0
        for (part, log) in zip(all.parts, all.shelter.logs) {
            #expect(shelter.logs.count > 2 || shelter.roofed == nil)
            shelter.logs.append(log)
            guard shelter.logs.count > 2 else { continue }
            let roofed = try #require(shelter.roofed)
            guard case .roof(let at) = part else { #expect(roofed.lowerBound == roofed.upperBound, "there is only a beam"); continue }
            if shelter.logs.count == 4 { start = at + log.thick }
            #expect(abs(roofed.lowerBound - (at - log.thick)) < 1e-9 && abs(roofed.upperBound - start) < 1e-9, "\(roofed), the last one is at \(at)")
        }
        #expect(start > 0.5)
    }

    /// What the guide says about it.
    @Test func itTakesEightToTenLogs() {
        var counts: Set<Int> = []
        for beam in Self.sizes { for log in Self.sizes { counts.insert(built(of: [log, log, beam] + Array(repeating: log, count: 12)).parts.count) } }
        // A roof of nothing but the thinnest logs there are takes more, and one of nothing but the thickest fewer. Nobody carries home only those.
        let usual = Set(Self.sizes.map(\.long).flatMap { long in [0.128, 0.135, 0.142].map { built(of: [LogSize(long: long, thick: $0)]).parts.count } })
        #expect(usual.isSubset(of: [8, 9, 10]) && usual.contains(ShelterRules.usual), "\(usual)")
        #expect(counts.min()! >= 7 && counts.max()! <= 13, "\(counts)")
    }

    // MARK: - How a log leans

    private static let beam = (height: Shelter.high, thick: 0.135)
    private func lean(_ log: LogSize, beam: (height: Double, thick: Double) = Self.beam, ground: @escaping (Double) -> Double = { _ in 0 }) -> Shelter.Lean {
        Shelter.lean(long: log.long, foot: log.thick, over: log.thick, beam: beam, ground: ground)
    }

    /// It touches the beam and does not go through it, its lower edge is on the ground, and there is some of it above the beam.
    @Test func aLogOfTheRoofLiesOnTheBeamAndStandsOnTheGround() {
        for log in Self.sizes {
            for slope in [-0.15, 0, 0.3] {
                let lean = lean(log) { -slope * $0 }, way = SIMD2(cos(lean.angle), sin(lean.angle)), foot = SIMD2(lean.foot, lean.low)
                // How far the middle of the beam is from the middle of the log.
                let to = SIMD2(0, Self.beam.height) - foot, off = way.x * to.y - way.y * to.x
                #expect(abs(-off - (Self.beam.thick + log.thick)) < 0.002, "\(-off) from the beam")
                let edge = foot + SIMD2(way.y, -way.x) * log.thick
                #expect(abs(edge.y - -slope * edge.x) < 0.03, "its foot is \(edge.y - -slope * edge.x) over the ground")
                #expect(abs(simd_dot(to, way) - lean.up) < 0.002)
                #expect(lean.up < log.long - 0.04, "\(log) does not get over the beam")
            }
        }
    }

    /// The usual ones all lie alike. A short one stands steeper, with its foot nearer, and still leaves room for somebody under it.
    @Test func aShortLogStandsSteeper() {
        let long = lean(LogSize(long: 1.96, thick: 0.135)), usual = lean(LogSize(long: 1.68, thick: 0.135)), short = lean(LogSize(long: 1.32, thick: 0.135))
        #expect(long == usual)
        #expect(short.angle > usual.angle + 0.1)
        #expect(short.foot > usual.foot + 0.15)
        #expect(short.foot < -0.7)
        // Somebody who lies on their side is half a metre high at the shoulder, and that has to be under it.
        func roof(_ lean: Shelter.Lean, _ z: Double) -> Double { lean.low + (z - lean.foot) * tan(lean.angle) - 0.135 / cos(lean.angle) }
        #expect(roof(short, -0.34) > 0.55)
        #expect(roof(usual, -0.40) > 0.7)
    }

    /// Where the ground falls away behind, the beam is lower: every log there is still gets over it, and somebody still gets under it.
    @Test func whereTheGroundFallsAwayTheBeamIsLower() {
        #expect(Shelter.beam(posts: (50, 50), feet: [50, 50]) == 50 + Shelter.high)
        #expect(Shelter.beam(posts: (50.1, 49.9), feet: [50.3, 50.2]) == 50 + Shelter.high)
        for fall in [0, 0.1, 0.2, 0.28] {
            let high = Shelter.beam(posts: (0, 0), feet: [-fall, 0])
            #expect(high >= 0.85 && high <= Shelter.high)
            for log in Self.sizes {
                let lean = lean(log, beam: (high, 0.135)) { _ in -fall }
                #expect(lean.up < log.long - 0.04, "\(log) does not get over it where the ground is \(fall) lower")
            }
        }
    }

    // MARK: - Where it is

    @Test func itsOwnSpaceIsThatOfSomebodyWhoLooksOutOfIt() {
        // Open to the east.
        let shelter = shelter(x: 10, z: 20, yaw: .pi / 2)
        #expect(simd_distance(shelter.spot(0, 1), SIMD2(11, 20)) < 1e-9)
        // North is where z gets less, and that is on their left.
        #expect(simd_distance(shelter.spot(1, 0), SIMD2(10, 19)) < 1e-9)
        #expect(simd_distance(shelter.own(SIMD2(11, 19)), SIMD2(1, 1)) < 1e-9)
    }

    /// From behind it is as near as from the front.
    @Test func howFarOffItIsIsMeasuredToItsEdge() {
        let shelter = shelter(x: 5, z: 5)
        #expect(simd_distance(shelter.nearest(to: SIMD2(5, 9)), SIMD2(5, 5)) < 1e-9)
        #expect(simd_distance(shelter.nearest(to: SIMD2(5, 0)), SIMD2(5, 5 - Shelter.deep)) < 1e-9)
        #expect(simd_distance(shelter.nearest(to: SIMD2(5.2, 4.8)), SIMD2(5.2, 4.8)) < 1e-9)
        #expect(simd_distance(shelter.nearest(to: SIMD2(9, 5)), SIMD2(5 + Shelter.half, 5)) < 1e-9)
    }

    /// Whatever can be walked through makes way for it if some of it would be in there, and so does what only lies about. A spring does not.
    @Test func whatGrowsThereMakesWay() {
        let shelter = shelter(x: 5, z: 5, yaw: 0.8)
        func fern(_ x: Double, _ z: Double, _ scale: Double = 1) -> IslandThing { let at = shelter.spot(x, z); return IslandThing(kind: .fern, x: at.x, z: at.y, turn: 0, scale: scale, variant: 0) }
        for (x, z) in [(0, -0.6), (1.4, -0.6), (-1.4, -0.2), (0.4, -1.7), (0, 0.4)] { #expect(shelter.covers(fern(x, z)), "\(x), \(z)") }
        for (x, z) in [(1.7, -0.6), (-1.7, -0.2), (0.4, -2), (0, 0.7)] { #expect(!shelter.covers(fern(x, z)) && shelter.covers(fern(x, z, 1.6)), "\(x), \(z)") }
        func point(_ kind: ForagePoint.Kind, _ x: Double, _ z: Double) -> ForagePoint { let at = shelter.spot(x, z); return ForagePoint(id: 1, x: at.x, z: at.y, kind: kind) }
        #expect(shelter.covers(point(.loose(.wood), 0.2, -0.9)) && shelter.covers(point(.loose(.stone), 0.2, -0.9)))
        #expect(shelter.covers(point(.loose(.wood), 1.3, -0.5)) && !shelter.covers(point(.loose(.stone), 1.3, -0.5)), "a branch is longer than a stone")
        #expect(!shelter.covers(point(.loose(.wood), 1.6, -0.5)) && !shelter.covers(point(.spring, 0.2, -0.9)) && !shelter.covers(point(.berries, 0.2, -0.9)))
    }

    // MARK: - Where one can stand

    private func place(from player: SIMD2<Double> = SIMD2(30, 30), facing: Double = 0.7, on terrain: Terrain = Ground.flat(), among obstacles: [Obstacle] = [], fires: [SIMD2<Double>] = [],
                       shelters: [Shelter] = [], racks: [Rack] = [], food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Shelter? {
        ShelterRules.place(from: player, facing: facing, on: terrain, among: Obstacles(obstacles), fires: fires.map { FirePosition(id: UUID(), x: $0.x, z: $0.y) }, shelters: shelters, racks: racks, clearOf: food, where: isOpen)
            .map { Shelter(id: UUID(), place: $0, logs: []) }
    }
    /// How far something round is from everything that it can take up.
    private func gap(_ shelter: Shelter, _ thing: Obstacle) -> Double { simd_distance(shelter.nearest(to: SIMD2(thing.x, thing.z)), SIMD2(thing.x, thing.z)) - thing.radius }

    /// In front of them, and they look into it.
    @Test func itStandsAheadOfThemAndIsOpenTowardThem() throws {
        for facing in stride(from: 0.0, to: 6.2, by: 0.7) {
            let shelter = try #require(place(facing: facing)), own = shelter.own(SIMD2(30, 30))
            #expect(abs(own.x) < 1e-9 && own.y > 1.5 && own.y < 2.5, "they are at \(own)")
            let ahead = SIMD2(shelter.place.x - 30, shelter.place.z - 30)
            #expect(simd_distance(simd_normalize(ahead), SIMD2(sin(facing), cos(facing))) < 1e-9)
        }
    }

    /// Whatever is in the way: it goes a little to the side, or turns a little, or it is not to be had.
    @Test func itKeepsOffWhateverIsThere() throws {
        var random = SeededRandom(seed: 3), found = 0
        for _ in 0..<300 {
            let trunks = (0..<7).map { _ in Obstacle(x: 27 + 6 * random.nextDouble(), z: 27 + 6 * random.nextDouble(), radius: 0.15 + 0.3 * random.nextDouble()) }
            guard let shelter = place(among: trunks) else { continue }
            found += 1
            for trunk in trunks { #expect(gap(shelter, trunk) > 0.2, "\(gap(shelter, trunk)) m from a trunk") }
        }
        #expect(found > 60 && found < 290, "\(found) of 300")
        #expect(place(among: [Obstacle(x: 30 + 2.4 * sin(0.7), z: 30 + 2.4 * cos(0.7), radius: 1.6)]) == nil)
    }

    /// Whoever builds it stands in front of it, and has to be able to.
    @Test func thereIsRoomInFrontOfItAsWell() throws {
        for part in [Shelter.Part.post(at: 0.6), .post(at: -0.6), .beam, .roof(at: 0.7)] {
            let shelter = try #require(place()), stand = Shelter.stand(for: part), at = shelter.spot(stand.x, stand.y)
            let other = try #require(place(among: [Obstacle(x: at.x, z: at.y, radius: 0.1)])), there = other.own(at)
            #expect(there.y > Shelter.front + 0.3 || abs(there.x) > Shelter.half, "something is at \(there), where they stand")
        }
    }

    @Test func itStandsNeitherInTheSeaNorOnAHillside() throws {
        #expect(place(on: Ground.drawn(seaLevel: 51) { _, _ in 50 }) == nil)
        #expect(place(on: Ground.drawn(seaLevel: 49.8) { _, _ in 50 }) != nil)
        #expect(place(on: Ground.drawn { x, z in 20 + 0.5 * x }) == nil)
        // A gentle one will do, whichever way it goes: they turn it a little for that.
        for facing in stride(from: 0.0, to: 6.2, by: 0.35) {
            let hill = Ground.drawn { x, _ in 20 + 0.2 * x }, shelter = try #require(place(facing: facing, on: hill), "nowhere on a gentle slope, looking \(facing)")
            func height(_ x: Double, _ z: Double) -> Double { let at = shelter.spot(x, z); return hill.height(atX: at.x, z: at.y) }
            let level = (height(0.6, 0) + height(-0.6, 0)) / 2
            #expect(abs(height(0.6, 0) - height(-0.6, 0)) < 0.29)
            #expect(height(0, -1.15) > level - 0.29, "the ground falls away behind it")
        }
        // On a steeper one there is not always a place for it. Where there is one its posts are about as long as each other.
        var found = 0
        for facing in stride(from: 0.0, to: 6.2, by: 0.1) {
            let hill = Ground.drawn { x, _ in 20 + 0.27 * x }
            guard let shelter = place(facing: facing, on: hill) else { continue }
            let left = shelter.spot(0.6, 0), right = shelter.spot(-0.6, 0), off = hill.height(atX: left.x, z: left.y) - hill.height(atX: right.x, z: right.y)
            #expect(abs(off) < 0.29, "one post is \(off) m higher than the other, looking \(facing)")
            found += 1
        }
        #expect(found > 15, "\(found) of 62")
    }

    /// Nobody builds it who stands half a metre below it, or above it. Where there is a step it goes a little farther on.
    @Test(arguments: [0.9, -0.9]) func whoeverBuildsItStandsAsHighAsItDoes(step: Double) throws {
        let ground = Ground.drawn { _, z in z < 31.5 ? 50 : 50 + step }, shelter = try #require(place(facing: 0, on: ground))
        func height(_ x: Double, _ z: Double) -> Double { let at = shelter.spot(x, z); return ground.height(atX: at.x, z: at.y) }
        let level = (height(0.6, 0) + height(-0.6, 0)) / 2
        for x in [-0.6, 0, 0.6] { #expect(abs(height(x, Shelter.front) - level) < 0.36, "\(height(x, Shelter.front) - level) m") }
    }

    /// A lean-to whose back is over a drop has its roof in the air.
    @Test func theRoofComesDownOnTheGround() {
        // It is as far off as the back of it would be.
        let (sine, cosine) = (sin(0.7), cos(0.7))
        let edge = Ground.drawn { x, z in
            let far: Double = (x - 30) * sine + (z - 30) * cosine
            return far < 2.6 ? 50 : 49.2
        }
        for turn in stride(from: 0.0, to: 6.2, by: 0.1) {
            guard let shelter = place(facing: turn, on: edge) else { continue }
            func height(_ x: Double, _ z: Double) -> Double { let at = shelter.spot(x, z); return edge.height(atX: at.x, z: at.y) }
            let level = (height(0.6, 0) + height(-0.6, 0)) / 2
            for foot in Shelter.feet { #expect(height(foot.x, foot.y) > level - 0.3, "a drop behind it, looking \(turn)") }
        }
    }

    @Test func thereAreNoMoreThanThreeAndNotSideBySide() throws {
        let far = (0..<ShelterRules.most).map { shelter(x: 5 + 8 * Double($0), z: 5) }
        #expect(place(shelters: Array(far.dropLast())) != nil)
        #expect(place(shelters: far) == nil)
        let here = try #require(place())
        #expect(place(shelters: [here]) == nil, "there is one right ahead of them")
        // From all around it, looking anywhere.
        var beside = 0, gap = Double.infinity
        for i in 0..<16 {
            for facing in stride(from: 0.0, to: 6.2, by: 0.4) {
                let turn = Double(i) * 0.4, from = here.spot(3.2 * sin(turn), 3.2 * cos(turn))
                guard let other = place(from: from, facing: facing, shelters: [here]) else { continue }
                beside += 1
                gap = min(gap, hypot(other.place.x - here.place.x, other.place.z - here.place.z))
            }
        }
        #expect(beside > 40 && gap >= ShelterRules.between && gap < ShelterRules.between + 0.3, "\(beside) of them, as near as \(gap) m")
    }

    /// Neither in a fire, nor a fire in it, and somebody can stand between them.
    @Test func aFireAndAShelterKeepOffEachOther() throws {
        let here = try #require(place()), inside = here.spot(0, -0.5), before = here.spot(0, 1.2), off = here.spot(0, 2.4)
        for fire in [inside, before] { #expect(!ShelterRules.hasRoom(fireAt: fire, beside: [here])) }
        var moved = 0
        for x in stride(from: -3.0, through: 3, by: 0.25) {
            for z in [-2.6, -1.2, 0, 1.2] {
                let fire = here.spot(x, z)
                guard let other = place(fires: [fire]) else { continue }
                #expect(simd_distance(other.nearest(to: fire), fire) >= ShelterRules.toAFire)
                if other.place != here.place { moved += 1 }
            }
        }
        #expect(moved > 10)
        #expect(ShelterRules.toAFire - FireKit.radius > 2 * Obstacles.body + 0.2)
        #expect(ShelterRules.hasRoom(fireAt: off, beside: [here]))
        #expect(ShelterRules.hasRoom(fireAt: before, beside: []))
        #expect(place(fires: [off])?.place == here.place)
    }

    /// Nor in a rack, and somebody can stand between them.
    @Test func aRackAndAShelterKeepOffEachOther() throws {
        let here = try #require(place()), at = here.spot(0.4, -0.3)
        var moved = 0, least = Double.infinity
        for x in stride(from: -3.5, through: 3.5, by: 0.5) {
            for z in stride(from: -3.0, through: 1, by: 0.5) {
                let spot = here.spot(x, z), rack = Rack(id: UUID(), place: Rack.Place(x: spot.x, z: spot.y, yaw: 0.3), holds: .none)
                guard let other = place(racks: [rack]) else { continue }
                if other.place != here.place { moved += 1 }
                least = min(least, rack.away(from: other.nearest(to: spot)))
            }
        }
        #expect(moved > 10 && least >= RackRules.toAShelter - 0.15, "\(moved) of 135 stand somewhere else, \(least) m from it")
        #expect(place(racks: [Rack(id: UUID(), place: Rack.Place(x: at.x + 9, z: at.y, yaw: 0), holds: .none)])?.place == here.place)
        #expect(RackRules.toAShelter > 2 * Obstacles.body + 0.2)
    }

    /// Sticks and stones it may stand on, for as long as it is there. Not on a bush, and not in a spring.
    @Test func itDoesNotStandOnWhatGrows() throws {
        let here = try #require(place()), under = here.spot(0.3, -0.6)
        #expect(place(food: [ForagePoint(id: 1, x: under.x, z: under.y, kind: .loose(.wood))])?.place == here.place)
        for kind in [ForagePoint.Kind.berries, .spring, .vine, .crop(isRipe: false)] {
            let point = ForagePoint(id: 1, x: under.x, z: under.y, kind: kind), other = try #require(place(food: [point]))
            #expect(simd_distance(other.nearest(to: under), under) > point.edge && other.place != here.place, "\(kind)")
        }
        // Nor so close beside a sweet potato that its logs lie on the earth that that is in.
        let beside = try #require(stride(from: 0.0, to: 4, by: 0.05).map { here.spot($0, -0.6) }.first { simd_distance(here.nearest(to: $0), $0) > 0.45 })
        for kind in [ForagePoint.Kind.vine, .crop(isRipe: false)] {
            #expect(place(food: [ForagePoint(id: 1, x: beside.x, z: beside.y, kind: kind)])?.place != here.place, "\(kind)")
        }
    }

    @Test func itDoesNotStandWhereSomethingIsAboutToComeDown() throws {
        let here = try #require(place()), under = here.spot(0.5, -0.9)
        let other = try #require(place { simd_distance($0, under) > 0.5 })
        #expect(simd_distance(other.nearest(to: under), under) > 0.2)
        #expect(other.place != here.place)
    }

    /// **They get to where they begin it.** What lies at their feet does not lie where it would be, and it is in their way all the same.
    @Test func nothingLiesBetweenThemAndIt() throws {
        let from = SIMD2(30.0, 30.0)
        func across(_ facing: Double, _ far: Double, half: Double) -> [Obstacle] {
            stride(from: -half, through: half, by: 0.25).map { Obstacle(x: from.x + sin(facing) * far + cos(facing) * $0, z: from.y + cos(facing) * far - sin(facing) * $0, radius: 0.13, top: 0.3) }
        }
        var begun = 0
        for facing in stride(from: 0.0, to: 6.2, by: 0.5) {
            #expect(place(facing: facing, among: across(facing, 0.6, half: 1.3)) == nil, "right over a log")
            // One that lies to one side of them leaves room on the other.
            let log = across(facing, 0.6, half: 1.3).suffix(6), all = Obstacles(Array(log))
            guard let shelter = place(facing: facing, among: Array(log)) else { continue }
            begun += 1
            let goal = shelter.spot(Shelter.apart / 2, 1.15)
            for t in stride(from: 0.0, through: 1, by: 0.02) {
                let at = from + (goal - from) * t
                #expect(all.isClear(x: at.x, z: at.y, radius: 0.27), "over a log on the way there, looking \(facing)")
            }
        }
        #expect(begun > 8)
    }

    // MARK: - The way round it

    /// Whether somebody can be there, with all of that one built, and nothing else around.
    private func isFree(beside shelter: Shelter) -> (SIMD2<Double>) -> Bool { { simd_distance(shelter.nearest(to: $0), $0) > 0.28 } }
    private func long(_ way: [SIMD2<Double>], from start: SIMD2<Double>) -> Double { zip([start] + way, way).reduce(0) { $0 + simd_distance($1.0, $1.1) } }
    /// Whether nothing is in their way on it.
    private func isOpen(_ way: [SIMD2<Double>], from start: SIMD2<Double>, _ isFree: (SIMD2<Double>) -> Bool) -> Bool {
        for (a, b) in zip([start] + way, way) { for t in stride(from: 0.04, through: 1, by: 0.02) { if !isFree(a + (b - a) * t) { return false } } }
        return true
    }

    /// From wherever they come with the next log.
    @Test func nobodyWalksThroughIt() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2)
        for i in 0..<120 {
            let turn = Double(i) * 0.7, far = 1.9 + Double(i % 7) * 0.4, start = shelter.spot(far * sin(turn), -0.55 + far * cos(turn))
            for part in [Shelter.Part.post(at: 0.6), .beam, .roof(at: -0.7)] {
                let stand = Shelter.stand(for: part), goal = shelter.spot(stand.x, stand.y), way = shelter.way(from: start, to: goal, where: isFree(beside: shelter))
                #expect(way.last == goal)
                #expect(way.count < 4)
                #expect(isOpen(way, from: start, isFree(beside: shelter)), "\(way.map(shelter.own)) from \(shelter.own(start))")
                #expect(long(way, from: start) < simd_distance(start, goal) + 3.4, "a way of \(long(way, from: start)) m")
            }
        }
    }

    /// In front of it there is nothing to go round. Neither is there for whoever stands right at it, because they have just put a log there.
    @Test func fromTheFrontTheyWalkRightUpToIt() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2)
        for goal in [shelter.spot(0.4, Shelter.front), shelter.spot(-0.6, 1.15)] {
            for x in [-2.0, -0.5, 0, 1.4] {
                for z in [2.5, 1.2, 0.41] {
                    let way = shelter.way(from: shelter.spot(x, z), to: goal, where: isFree(beside: shelter))
                    #expect(way == [goal], "from \(x), \(z)")
                }
            }
        }
    }

    /// Whoever stands beside it, as close as they can, goes round that one corner.
    @Test func fromCloseByItIsNoLongWay() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2), goal = shelter.spot(0.4, 1.15)
        for (x, z, corners) in [(1.29, -0.5, 1), (-1.29, -1, 1), (0.2, -1.56, 2)] {
            let start = shelter.spot(x, z), way = shelter.way(from: start, to: goal, where: isFree(beside: shelter)), far = long(way, from: start)
            #expect(way.count == corners + 1 && way.last == goal, "\(way.map(shelter.own)) from \(x), \(z)")
            #expect(far < [1.6, 4.1, 5.6][corners], "\(far) m from \(x), \(z)")
        }
    }

    /// Between two posts there is nothing in anybody's way. With the beam on them there is, and half a roof is one more thing: whoever is in it then
    /// comes out where there is none yet, and goes round.
    @Test func whoeverIsInItComesOutWhereItIsOpen() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2), goal = shelter.spot(0.1, Shelter.front)
        func isFree(_ solid: @escaping (SIMD2<Double>) -> Double) -> (SIMD2<Double>) -> Bool { { solid(shelter.own($0)) > 0.4 } }
        func off(_ at: SIMD2<Double>, _ low: SIMD2<Double>, _ high: SIMD2<Double>) -> Double { simd_distance(at, simd_min(simd_max(at, low), high)) }
        let posts = isFree { min(simd_distance($0, SIMD2(0.6, 0)), simd_distance($0, SIMD2(-0.6, 0))) }, beam = isFree { off($0, SIMD2(-0.9, 0), SIMD2(0.9, 0)) }
        let half = isFree { min(off($0, SIMD2(-0.9, 0), SIMD2(0.9, 0)), off($0, SIMD2(0.1, -1.1), SIMD2(0.9, 0))) }
        for start in [SIMD2(0.0, -0.42), SIMD2(0.1, -2.4)] { #expect(shelter.way(from: shelter.spot(start.x, start.y), to: goal, where: posts) == [goal], "\(start)") }
        for start in [SIMD2(-0.32, -0.42), SIMD2(-0.6, -0.8)] {
            let from = shelter.spot(start.x, start.y)
            for isFree in [beam, half] {
                let way = shelter.way(from: from, to: goal, where: isFree)
                #expect(way.count == 3 && way.last == goal && shelter.own(way[0]).x < -1 && shelter.own(way[0]).y < -1, "\(way.map(shelter.own)) from \(start)")
                #expect(isOpen(way, from: from, isFree), "\(way.map(shelter.own)) from \(start)")
            }
        }
    }

    /// **A tree may stand right next to it**, as long as nobody would have to stand in that to begin one. They go round the other end then. And if
    /// there is something at both ends they try it all the same, on the shorter way.
    @Test func somethingAtOneEndOfItSendsThemRoundTheOther() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2), goal = shelter.spot(0.5, 1.15), start = shelter.spot(0.4, -2.0), trees = [1.55, -1.55].map { shelter.spot($0, -0.4) }
        func isFree(_ trees: [SIMD2<Double>]) -> (SIMD2<Double>) -> Bool { { at in self.isFree(beside: shelter)(at) && trees.allSatisfy { simd_distance($0, at) > 0.45 } } }
        for (n, tree) in trees.enumerated() {
            let way = shelter.way(from: start, to: goal, where: isFree([tree])), side = shelter.own(way[0]).x
            #expect(way.count == 3 && (n == 0 ? side < -1 : side > 1) && isOpen(way, from: start, isFree([tree])), "\(way.map(shelter.own))")
        }
        let way = shelter.way(from: start, to: goal, where: isFree(trees))
        #expect(way.count == 3 && shelter.own(way[0]).x > 1, "\(way.map(shelter.own))")
    }

    // MARK: - Getting up in front of it

    private func rising(_ shelter: Shelter, from knelt: SIMD2<Double>, among obstacles: Obstacles) -> (own: SIMD2<Double>, turned: Double) {
        let (at, facing) = shelter.rising(from: shelter.spot(knelt.x, knelt.y)) { obstacles.isClear(x: $0.x, z: $0.y, radius: $1) }
        return (shelter.own(at), (facing - shelter.place.yaw).remainder(dividingBy: 2 * .pi))
    }

    /// In the middle, looking out of it, wherever they knelt. And beside that if there is a fire where their boots would be.
    @Test func theyGetUpInTheMiddleOfIt() {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2)
        for knelt in [SIMD2(0, 0.5), SIMD2(0.2, 0.4), SIMD2(-0.3, 1.6)] {
            let up = rising(shelter, from: knelt, among: .none)
            #expect(simd_distance(up.own, SIMD2(0, Shelter.front)) < 1e-9 && up.turned == 0, "\(up) from \(knelt)")
        }
        let trunk = shelter.spot(0.05, 1.1), up = rising(shelter, from: SIMD2(0, 0.5), among: Obstacles([Obstacle(x: trunk.x, z: trunk.y, radius: 0.15)]))
        #expect(abs(abs(up.own.x) - 0.4) < 1e-9 && up.turned == 0, "\(up)")
    }

    /// **Wherever they get up there is room for them, and they can get there from where they knelt.** Otherwise they would be shut in for good.
    @Test func theyGetUpWhereThereIsRoom() throws {
        let shelter = shelter(x: 12, z: -7, yaw: 2.2)
        var random = SeededRandom(seed: 9), others = 0, turned = 0, tried = 0
        while tried < 400 {
            let middle = SIMD2(2.4 * random.nextDouble() - 1.2, 0.5 + 1.2 * random.nextDouble()), way = random.nextDouble() * .pi, along = SIMD2(cos(way), sin(way))
            let log = Obstacles(stride(from: -0.8, through: 0.8, by: 0.1).map { let at = shelter.spot(middle.x + along.x * $0, middle.y + along.y * $0); return Obstacle(x: at.x, z: at.y, radius: 0.09, top: 0.3) })
            let knelt = SIMD2(1.2 * random.nextDouble() - 0.6, 0.35 + 0.4 * random.nextDouble()), there = shelter.spot(knelt.x, knelt.y)
            guard log.isClear(x: there.x, z: there.y, radius: Obstacles.body) else { continue }
            tried += 1
            let up = rising(shelter, from: knelt, among: log)
            for t in stride(from: 0.0, through: 1, by: 0.1) {
                let own = knelt + (up.own - knelt) * t, at = shelter.spot(own.x, own.y)
                try #require(log.isClear(x: at.x, z: at.y, radius: Obstacles.body - 0.03), "from \(knelt) to \(up.own), past a log at \(middle)")
            }
            if simd_distance(up.own, SIMD2(0, Shelter.front)) > 0.01 { others += 1 }
            if up.turned != 0 { turned += 1 }
            /// Whether there is room for their boots there, turned like that.
            func hasRoom(_ own: SIMD2<Double>, _ turn: Double) -> Bool { let boot = shelter.spot(own.x + sin(turn) * 0.5, own.y + cos(turn) * 0.5); return log.isClear(x: boot.x, z: boot.y, radius: 0.19) }
            let could = [0, 0.25, -0.25, 0.5, -0.5].contains { hasRoom(knelt, $0 * .pi) }
            try #require(hasRoom(up.own, up.turned) || !could, "from \(knelt) to \(up), past a log at \(middle): their boots are in it")
        }
        #expect(others > 40 && turned > 10, "\(others) somewhere else, \(turned) turned")
    }
}
