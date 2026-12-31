import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// How they go about a log: up to it, off with it, and to where they get rid of it.
///
/// What that looks like is in `CarryingTests`, and what becomes of the log in `LogsTests`.
@MainActor
struct HaulingTests {
    private static let name = LogName(tree: 7, n: 0), middle = SIMD2(32.0, 32.0)

    /// Somebody so far from the middle of a log, which lies along +x with them at `round` from there, looking at it.
    private func yard(_ who: Person.Who? = .woman, _ away: Double = 2.4, round: Double = 0, looking: Double? = nil, size: Double = 1.97, among obstacles: Obstacles = .none, on terrain: Terrain = Ground.flat()) throws -> Yard {
        let place = Self.middle - SIMD2(sin(round), cos(round)) * away
        return try Yard(who, x: place.x, z: place.y, facing: looking ?? round, [try Yard.log(size, at: Self.middle.x, Self.middle.y, yaw: .pi / 2, on: terrain)], among: obstacles, on: terrain)
    }
    private func ask(_ yard: Yard) throws { yard.player.see(to: .lifting(try #require(yard.logs[Self.name]), from: try yard.stand(at: Self.name))) }
    /// How far somebody is from the wood of the log, or in it.
    private func off(_ yard: Yard, _ log: LyingLog) -> Double { simd_distance(log.nearest(to: yard.place), yard.place) - log.thick }

    // MARK: - Up to it

    /// **They lift it from beside the middle of it**, on the side that they are on, wherever they come from, and nobody climbs
    /// over it for that.
    @Test(arguments: Person.Who.allCases, [0.0, 0.9, -1.4, 2.3, .pi]) func theyGoUpToTheMiddleOfIt(_ who: Person.Who, round: Double) throws {
        let yard = try yard(who, round: round), log = try #require(yard.logs[Self.name]).lying, stand = try yard.stand(at: Self.name)
        try ask(yard)
        var nearest = Double.infinity
        yard.go(6) { nearest = min(nearest, off(yard, log)); return yard.player.carried != nil }
        #expect(yard.player.carried == Self.name, "they have not got it after 6 s")
        #expect(simd_distance(yard.place, stand) < 0.14, "they are \(yard.place - stand) from where they stand best")
        #expect(simd_dot(yard.sight, simd_normalize(Self.middle - yard.place)) > 0.97, "they look \(yard.sight)")
        #expect(nearest > Obstacles.body - 0.02, "\(nearest) m from it")
        #expect(yard.heard.map(\.what) == [.wood])
    }

    /// Whoever stands at it already steps back for it, and keeps looking at it.
    @Test(arguments: Person.Who.allCases) func theyStepBackFromIt(_ who: Person.Who) throws {
        let yard = try yard(who, 0.5), stand = try yard.stand(at: Self.name)
        try ask(yard)
        var least = 1.0
        yard.go(5) { least = min(least, simd_dot(yard.sight, SIMD2(0, 1))); return yard.player.carried != nil }
        #expect(yard.player.carried == Self.name && simd_distance(yard.place, stand) < 0.14, "they are \(yard.place - stand) from where they stand best")
        #expect(least > 0.97, "they turned away from it")
    }

    /// **Not from anywhere.** If something is in the way they let it be, and it lies where it lay.
    @Test func whoCannotGetThereLeavesIt() throws {
        let yard = try yard(among: Obstacles([Obstacle(x: 32, z: 30.4, radius: 0.5)])), before = yard.logs.lying
        // From where they are asked there is a way. Then there is none.
        try ask(yard)
        for x in stride(from: 28.0, through: 36, by: 0.5) { yard.obstacles.add(Obstacle(x: x, z: 30.6, radius: 0.35)) }
        yard.go(6)
        #expect(yard.player.errands.isEmpty && !yard.player.isHauling && yard.logs.lying == before && yard.heard.isEmpty)
    }

    /// Whoever walks off on the way has not begun. It is not something that can be taken in passing.
    @Test func whoWalksOffOnTheWayHasNotGotIt() throws {
        let yard = try yard(), before = yard.logs.lying
        try ask(yard)
        yard.go(0.5)
        #expect(yard.player.isHauling)
        yard.go(Yard.frame, input: SIMD2(0, -1))
        #expect(yard.player.errands.isEmpty && !yard.player.isHauling)
        yard.go(1)
        #expect(yard.logs.lying == before && yard.heard.isEmpty)
    }

    /// Whoever has their hands on it gets up with it, whatever the thumb says, and goes as soon as it is off the ground. It is
    /// theirs from then on.
    @Test func whoWalksOffWithItHasIt() throws {
        let yard = try yard(.man, 0.95)
        try ask(yard)
        yard.go(4) { yard.player.carried != nil }
        let place = yard.place
        yard.go(Carrying.free - 0.05, input: SIMD2(0, -1))
        #expect(simd_distance(yard.place, place) < 0.03, "they go \(simd_distance(yard.place, place)) m with it on the ground")
        yard.go(3, input: SIMD2(0, -1))
        #expect(yard.player.carried == Self.name && yard.player.shouldered != nil && simd_distance(yard.place, place) > 1.5, "\(simd_distance(yard.place, place)) m")
        #expect(yard.logs.lying.isEmpty)
    }

    // MARK: - With it

    /// **Nobody walks off in the middle of lifting it.** Whoever is pushed to go from when they have their hands on it gets up with it
    /// first, and goes then.
    @Test(arguments: Person.Who.allCases) func theyGetUpWithItFirst(_ who: Person.Who) throws {
        let yard = try yard(who)
        try ask(yard)
        yard.go(6) { yard.player.carried != nil }
        let from = yard.place, facing = yard.player.facing
        yard.heading = .pi
        yard.go(1.1, input: SIMD2(0, 1))
        #expect(yard.player.carried == Self.name && yard.player.person?.isBusy == true, "they are done with getting up")
        #expect(simd_distance(yard.place, from) < 0.02 && abs(yard.player.facing - facing) < 0.02, "they are \(simd_distance(yard.place, from)) m on")
        // Under a weight that is still on its way to their shoulder nobody strides out.
        yard.go(0.5, input: SIMD2(0, 1))
        #expect(yard.player.shouldered == nil && simd_distance(yard.place, from) < 0.12, "they are \(simd_distance(yard.place, from)) m on, and it is not up yet")
        yard.go(2.5, input: SIMD2(0, 1))
        #expect(yard.player.shouldered != nil && simd_distance(yard.place, from) > 1, "they are only \(simd_distance(yard.place, from)) m on")
    }

    /// **Half as fast as without, and nobody runs**, however far the stick is pushed. They get going slowly, and turn slowly.
    @Test(arguments: Person.Who.allCases) func theyWalkAndDoNotRun(_ who: Person.Who) throws {
        func measure(_ yard: Yard) -> (speed: Double, start: Double, turned: Double) {
            // Away from where it lay.
            yard.heading = yard.player.facing + .pi
            yard.go(2, input: SIMD2(0, 1))
            yard.go(2)
            var from = yard.place
            yard.go(0.2, input: SIMD2(0, 1))
            let start = simd_distance(yard.place, from)
            yard.go(1.5, input: SIMD2(0, 1))
            from = yard.place
            yard.go(1, input: SIMD2(0, 1))
            let speed = simd_distance(yard.place, from), facing = yard.player.facing
            yard.heading += .pi / 2
            yard.go(0.1, input: SIMD2(0, 1))
            return (speed, start, yard.player.facing - facing)
        }
        let with = try yard(who), without = try yard(who)
        try with.lift(Self.name)
        let (a, b) = (measure(with), measure(without))
        #expect(abs(a.speed - LogRules.pace) < 0.02 && abs(b.speed - LocomotionRules.walkSpeed) < 0.02, "\(a.speed) and \(b.speed) m/s")
        #expect(a.start < b.start * 0.4, "\(a.start) m in the first moment, and \(b.start) without")
        #expect(a.turned > 0.1 && a.turned < b.turned * 0.5, "\(a.turned) round, and \(b.turned) without")
    }

    /// **The end in front of them stays out of a trunk.** It keeps them off it, and they go on.
    @Test(arguments: Person.Who.allCases, [0.0, 0.10, 0.2, 0.3, 0.45]) func itsEndStaysOutOfATrunk(_ who: Person.Who, aside: Double) throws {
        let yard = try yard(who)
        try yard.lift(Self.name)
        // Away from where it lay, and past a trunk that the end of it would go through: it is on their left.
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        let trunk = Obstacle(x: yard.place.x - 0.1 - aside, z: yard.place.y - 2.5, radius: 0.16), from = yard.place
        yard.obstacles.add(trunk)
        var nearest = Double.infinity, before = yard.place, most = 0.0
        yard.go(6, input: SIMD2(0, 1)) {
            if let end = end(yard) { nearest = min(nearest, simd_distance(end, SIMD2(trunk.x, trunk.z)) - trunk.radius) }
            most = max(most, simd_distance(yard.place, before) / Yard.frame)
            before = yard.place
            return false
        }
        #expect(nearest > 0.02, "the end of it is \(nearest) m from the bark")
        #expect(most < 4, "they are thrown aside with \(most) m/s")
        #expect(from.y - yard.place.y > 4, "they have got \(from.y - yard.place.y) m on")
    }

    /// Where the end of it is that is in front of somebody who looks to where z is less.
    private func end(_ yard: Yard) -> SIMD2<Double>? {
        guard let node = yard.logs.childNodes.first, let log = yard.logs[Self.name] else { return nil }
        let ends = [-0.5, 0.5].map { (side: Float) -> SIMD2<Double> in
            let at = node.simdTransform * SIMD4(side * log.wood.long, 0, 0, 1)
            return SIMD2(Double(at.x), Double(at.z))
        }
        return ends.first { $0.y < yard.place.y }
    }

    /// Whoever lifts one right next to a tree has the end of it in the trunk all at once. **It takes them back a step, and does not
    /// throw them.**
    @Test(arguments: Person.Who.allCases) func itsEndTakesThemBackAStep(_ who: Person.Who) throws {
        let yard = try yard(who)
        try yard.lift(Self.name)
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        yard.go(1)
        let there = try #require(end(yard)), trunk = Obstacle(x: there.x, z: there.y - 0.02, radius: 0.16), from = yard.place
        yard.obstacles.add(trunk)
        var before = yard.place, most = 0.0
        yard.go(1) {
            most = max(most, simd_distance(yard.place, before) / Yard.frame)
            before = yard.place
            return false
        }
        #expect(simd_distance(yard.place, from) > 0.15 && most < 4, "they go back \(simd_distance(yard.place, from)) m, with \(most) m/s")
        #expect(simd_distance(try #require(end(yard)), SIMD2(trunk.x, trunk.z)) > trunk.radius + 0.02, "it is in the trunk")
    }

    /// **It pushes nobody off a cliff, and nobody into the next trunk.** Where there is no room to go round one they stand still.
    @Test(arguments: Person.Who.allCases, [true, false]) func itPushesNobodyOffACliff(_ who: Person.Who, isACliff: Bool) throws {
        let ground = Ground.drawn { x, _ in isACliff && x > 33 ? 30 : 50 }, yard = try yard(who, on: ground)
        try yard.lift(Self.name)
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        // One on their left that keeps them off it, and what there is on their right.
        let place = yard.place
        yard.obstacles.add(Obstacle(x: place.x - 0.35, z: place.y - 2, radius: 0.16))
        if !isACliff { yard.obstacles.add(Obstacle(x: place.x + 0.55, z: place.y - 1.2, radius: 0.16)) }
        var wrong: [SIMD2<Double>] = []
        yard.go(6, input: SIMD2(0, 1)) {
            let (x, z) = (yard.place.x, yard.place.y)
            if !LocomotionRules.canStand(atX: x, z: z, on: ground) || !yard.obstacles.isClear(x: x, z: z, radius: Obstacles.body - 0.01) { wrong.append(yard.place) }
            return false
        }
        #expect(wrong.isEmpty, "\(wrong.count) times, first at \(String(describing: wrong.first)), from \(place) on")
    }

    // MARK: - Off with it

    private static let ahead = FelledTree.Log(x: 32, z: 29.4, yaw: 0)

    /// It is theirs from when they have their hands on it until they let go, and their hands are full a little longer. On their
    /// shoulder it is as long as they are not asked for anything else.
    @Test func itIsTheirsUntilTheyLetGo() throws {
        let yard = try yard(), player = yard.player
        #expect(!player.isHauling && player.shouldered == nil && player.isThinRight == nil)
        try ask(yard)
        #expect(player.isHauling && player.carried == nil)
        yard.go(6) { player.carried != nil }
        #expect(player.isHauling && player.shouldered == nil && player.isThinRight == false, "its thinner end is toward +x, and that is on their left")
        yard.go(3)
        #expect(player.isHauling && player.shouldered != nil && player.errands.isEmpty && player.getsRid == nil)
        player.see(to: .putting(down: FelledTree.Log(x: yard.place.x, z: yard.place.y + 0.8, yaw: .pi / 2)))
        #expect(player.shouldered == nil)
        yard.go(2) { player.getsRid != nil }
        guard case .puts? = player.getsRid else { Issue.record("\(String(describing: player.getsRid))"); return }
        player.getRid(.down)
        yard.go(2) { player.carried == nil }
        #expect(player.isHauling && player.errands.isEmpty && player.shouldered == nil)
        yard.go(1)
        #expect(!player.isHauling)
    }

    /// If they may not, they keep it: it stays where it is, and they can walk on.
    @Test func whoMayNotKeepsIt() throws {
        let yard = try yard(), player = yard.player
        try yard.lift(Self.name)
        player.see(to: .putting(down: FelledTree.Log(x: yard.place.x, z: yard.place.y + 0.8, yaw: .pi / 2)))
        yard.go(2) { player.getsRid != nil }
        // Nobody has said anything yet, and they wait.
        yard.go(0.5)
        #expect(player.getsRid != nil && player.carried == Self.name)
        player.keepLog()
        #expect(player.getsRid == nil && player.shouldered != nil && player.errands.isEmpty)
        yard.go(0.5)
        #expect(player.shouldered != nil)
    }

    /// **They turn to where it goes, and stop for that.** A tap comes before the thumb, which still says that they go on: for a
    /// moment they do not listen to it.
    @Test(arguments: Person.Who.allCases) func aTapComesBeforeTheThumb(_ who: Person.Who) throws {
        let yard = try yard(who), player = yard.player
        try yard.lift(Self.name)
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        let halt = player.halt, way = player.facing + 0.6, before = yard.place
        player.see(to: .putting(down: FelledTree.Log(x: halt.x + sin(way) * 0.8, z: halt.y + cos(way) * 0.8, yaw: way + .pi / 2)))
        yard.go(0.95, input: SIMD2(0, 1)) { player.getsRid != nil }
        #expect(player.getsRid != nil, "they are at \(yard.place - halt) from where they would come to a stop")
        #expect(simd_distance(yard.place, halt) < 0.09 && simd_distance(yard.place, before) > 0.1, "\(simd_distance(yard.place, halt)) m from where they were to stop")
        #expect(abs(sin(player.facing - way)) < 0.25)
    }

    /// Whoever goes on pushing walks on after that moment, and has it still.
    @Test func whoGoesOnPushingWalksOn() throws {
        let yard = try yard(), player = yard.player
        try yard.lift(Self.name)
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        // It is right behind them, and that takes longer than the moment does.
        let way = player.facing + .pi - 0.2
        player.see(to: .burning(on: FirePosition(id: UUID(), x: yard.place.x + sin(way) * 2.4, z: yard.place.y + cos(way) * 2.4)))
        yard.go(0.9, input: SIMD2(0, 1))
        let place = yard.place
        #expect(!player.errands.isEmpty)
        // They have to turn back again before they can walk on.
        yard.go(2.2, input: SIMD2(0, 1))
        #expect(player.errands.isEmpty && player.shouldered != nil && simd_distance(yard.place, place) > 0.8, "\(simd_distance(yard.place, place)) m from there")
    }

    /// **Onto a fire they throw it from beside the stones**: up to them, no nearer and no farther off, and no faster than they walk
    /// with it.
    @Test(arguments: Person.Who.allCases, [0.0, 1.8]) func theyThrowItFromBesideTheStones(_ who: Person.Who, turned: Double) throws {
        let yard = try yard(who), player = yard.player
        try yard.lift(Self.name)
        yard.heading = .pi
        yard.go(3, input: SIMD2(0, 1))
        yard.go(1)
        let way = player.facing + turned, fire = FirePosition(id: UUID(), x: yard.place.x + sin(way) * 2.6, z: yard.place.y + cos(way) * 2.6), spot = SIMD2(fire.x, fire.z)
        yard.obstacles.add(Obstacle(x: fire.x, z: fire.z, radius: FireKit.radius, top: 0.3))
        player.see(to: .burning(on: fire))
        var nearest = Double.infinity, before = yard.place, most = 0.0
        yard.go(6) {
            nearest = min(nearest, simd_distance(yard.place, spot))
            most = max(most, simd_distance(yard.place, before) / Yard.frame)
            before = yard.place
            return player.getsRid != nil
        }
        guard case .burns(fire.id)? = player.getsRid else { Issue.record("\(String(describing: player.getsRid))"); return }
        let room = try #require(player.person).room
        #expect(abs(simd_distance(yard.place, spot) - FireKit.radius - max(PlayerNode.arm, room) - 0.1) < 0.12 && nearest > FireKit.radius + 0.5, "\(simd_distance(yard.place, spot)) m from it")
        #expect(simd_dot(yard.sight, simd_normalize(spot - yard.place)) > 0.97 && most < LogRules.pace + 0.02)
    }

    /// Too far off it does not get there. If something is in the way they keep it.
    @Test func whoCannotGetToAFireKeepsIt() throws {
        let yard = try yard(), player = yard.player
        try yard.lift(Self.name)
        let way = player.facing + .pi, spot = yard.place + SIMD2(sin(way), cos(way)) * 2.6
        for aside in stride(from: -3.0, through: 3, by: 0.4) {
            let at = yard.place + SIMD2(sin(way), cos(way)) * 0.8 + SIMD2(cos(way), -sin(way)) * aside
            yard.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.3))
        }
        player.see(to: .burning(on: FirePosition(id: UUID(), x: spot.x, z: spot.y)))
        yard.go(6) { player.getsRid != nil }
        #expect(player.getsRid == nil && player.errands.isEmpty && player.shouldered != nil)
    }

    /// With nobody to be seen there are no hands to wait for: it is theirs when they are there, and gone when they let go.
    @Test func withNobodyThereItIsAllTheSame() throws {
        let yard = try yard(nil), player = yard.player
        try ask(yard)
        yard.go(6) { player.carried != nil }
        #expect(player.carried == Self.name)
        yard.go(4) { player.shouldered != nil }
        #expect(player.shouldered != nil && player.errands.isEmpty)
        player.see(to: .putting(down: FelledTree.Log(x: yard.place.x, z: yard.place.y + 0.8, yaw: .pi / 2)))
        yard.go(3) { player.getsRid != nil }
        player.getRid(.down)
        yard.go(3)
        #expect(player.carried == nil && !player.isHauling && player.errands.isEmpty)
    }

    /// Whoever passes out, or is somewhere else all at once, has nothing on their shoulder any more.
    @Test func whoPassesOutHasNoLog() throws {
        for (n, end) in [{ $0.fall() }, { $0.place(x: 20, z: 20, on: Ground.flat()) }].enumerated() as EnumeratedSequence<[(PlayerNode) -> Void]> {
            let yard = try yard()
            try yard.lift(Self.name)
            end(yard.player)
            #expect(yard.player.carried == nil && !yard.player.isHauling && yard.player.shouldered == nil, "\(n)")
            yard.go(0.2)
            #expect(yard.logs.lying.map(\.name) == [Self.name] && yard.player.person?.hands?.lie == nil, "it lies where they took it from")
        }
    }
}
