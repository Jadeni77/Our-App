import Foundation
import SceneKit
import simd
import SwiftData
import Testing
@testable import FarshoreKit

/// Somebody with a spade out in the open, and what becomes of the ground there.
@MainActor private final class Worker {
    let isle: Isle, heard: Heard, sound: Recorder, camp: Camp
    /// Where they stand to begin with, and which way they look.
    let place: SIMD2<Double>, facing: Double
    var engine: IslandEngine { isle.engine }
    var player: PlayerNode { engine.player }
    var spadework: Spadework { engine.spadework }
    /// How the ground is now, for everybody.
    var ground: Terrain { engine.heap.terrain }
    /// The blade of their spade: the middle of what lies on it.
    var blade: SIMD3<Double> { SIMD3<Double>(simd_make_float3(isle.harness.spade.simdWorldTransform * SIMD4(Spade.load, 1))) }
    /// Whether it is in front of them, and not on their back or on its way there.
    var hasItInHand: Bool { player.person?.hands?.strokes.map { $0.tool == .spade && $0.drawn == 1 } ?? false }
    /// The loads of earth that there are to be seen.
    var seen: [Spadeful] { spadework.spadefuls.filter { !$0.node.isHidden } }

    init(_ isle: Isle, _ heard: Heard, _ sound: Recorder, _ camp: Camp, at place: SIMD2<Double>, facing: Double) {
        (self.isle, self.heard, self.sound, self.camp, self.place, self.facing) = (isle, heard, sound, camp, place, facing)
        isle.keepTime()
        stand(at: place, facing)
    }

    func stand(at place: SIMD2<Double>, _ facing: Double) {
        player.place(x: place.x, z: place.y, facing: facing, on: ground)
        look(facing)
        for _ in 0..<10 { isle.frame() }
    }
    func look(_ way: Double) {
        let finger = way - engine.vantage.turned
        engine.write { $0.heading = finger }
    }

    /// Where the earth goes that they are at, or were at last.
    private(set) var onto: SIMD2<Double>?
    /// Whether their spade is on their back again, and all of the earth has come down.
    var isDone: Bool { player.errands.isEmpty && !spadework.isAtWork }
    /// All of what they have been asked for, from now on.
    /// - Returns: in which pictures the blade went into the ground, counted from now, and how many there were.
    @discardableResult func work(_ seconds: Double = 40, _ look: (Int) -> Void = { _ in }) throws -> (hits: [Int], pictures: Int) {
        var hits: [Int] = [], n = 0
        try #require(isle.wait(seconds) {
            n += 1
            if player.heard.hasStruck { hits.append(n) }
            if let digs = player.errands.first?.digs { onto = digs.next.onto }
            look(n)
            return n > 3 && isDone
        } != nil, "they are still at it")
        return (hits, n)
    }
    /// Until the blade has gone in so many times.
    func work(until hits: Int) throws {
        var left = hits
        try #require(isle.wait(30) {
            if player.heard.hasStruck { left -= 1 }
            return left == 0
        } != nil, "they do not dig")
    }

    /// The model of that shrub, for as long as there is one.
    func model(of shrub: IslandThing) -> SCNNode? {
        engine.scene.rootNode.childNodes { node, stop in
            let foot = node.simdWorldTransform.columns.3, isIt = node.childNodes.count == 2 && hypot(Double(foot.x) - shrub.x, Double(foot.z) - shrub.z) < 0.01
            stop.pointee = ObjCBool(isIt)
            return isIt
        }.first
    }

    /// As whoever opens the island next will find it.
    func written() throws -> Earthwork { try WorldStore(context: ModelContext(camp.container)).earth(worldID: camp.worldID, within: Int(ground.extent)) }

    /// Which way that is from them, and how far.
    func off(_ spot: SIMD2<Double>) -> (turn: Double, away: Double) {
        let way = spot - isle.place
        return (atan2(way.x, way.y) - player.facing, simd_length(way))
    }
}

/// How much earth is gone from the ground round there, and how much more there is of it, in cubic metres.
private func moved(_ from: Terrain, _ to: Terrain, round spot: SIMD2<Double>) -> (out: Double, down: Double) {
    var (out, down) = (0.0, 0.0)
    for i in -32...32 {
        for j in -32...32 {
            let at = SIMD2((spot.x * 4).rounded(), (spot.y * 4).rounded()) / 4 + SIMD2(Double(i), Double(j)) / 4
            let much = to.height(atX: at.x, z: at.y) - from.height(atX: at.x, z: at.y)
            if much < 0 { out -= much / 16 } else { down += much / 16 }
        }
    }
    return (out, down)
}

/// Digging, with everything on the island that has a part in it: from the tap to the hole that is there tomorrow.
///
/// What a hole is like is in `DiggingRulesTests`, how somebody digs in `DiggingTests`, and what becomes of everybody who stands on the ground in
/// `IslandGroundTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandDiggingTests: DrivesAnIsland {
    /// - Parameter slope: how steep the ground is where they stand. Without one it is about level.
    private func worker(slope: ClosedRange<Double>? = nil, tools: Set<Tool> = Set(Tool.allCases), with stock: Stock = .none, facing: Double = 0.7) throws -> Worker {
        let terrain = try island(), sound = Recorder(), heard = Heard(), camp = try camp(with: stock, tools: tools), points = forage(on: terrain)
        let things = IslandThings.load(terrain.definition, from: .module)
        let place = try slope.map { try hillside($0, on: terrain, things, points) } ?? clearing(on: terrain, things, points)
        let engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard)
        return Worker(try Isle(engine, terrain, points), heard, sound, camp, at: place, facing: facing)
    }

    /// The same as `clearing`, on a slope.
    private func hillside(_ slope: ClosedRange<Double>, on terrain: Terrain, _ things: [IslandThing], _ points: [ForagePoint]) throws -> SIMD2<Double> {
        let solid = Obstacles(things.map(\.obstacle)), cover = GroundCover.load(for: terrain, from: .module)
        for away in stride(from: 15.0, to: 160, by: 2) {
            for turn in stride(from: 0.0, to: 6.28, by: 0.1) {
                let spot = SIMD2(terrain.landing.x + cos(turn) * away, terrain.landing.z + sin(turn) * away)
                guard slope.contains(terrain.steepness(atX: spot.x, z: spot.y, within: 1.5)), slope.contains(terrain.steepness(atX: spot.x, z: spot.y, within: 3)),
                      terrain.height(atX: spot.x, z: spot.y) > terrain.definition.seaLevel + 3, solid.isClear(x: spot.x, z: spot.y, radius: 4.5),
                      [GroundCover.Kind.grass, .leaves].contains(cover?.kind(atX: spot.x, z: spot.y, on: terrain)),
                      !points.contains(where: { hypot($0.x - spot.x, $0.z - spot.y) < 4.5 }) else { continue }
                return spot
            }
        }
        throw Nowhere()
    }

    // MARK: - A hole

    /// A tap, and there is a hole in front of them, a little to the left, and what came out of it lies behind it. It is like that for everybody, and tomorrow as well.
    @Test func theyDigAHole() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        let (hits, pictures) = try one.work()
        #expect((4...7).contains(hits.count), "\(hits.count) strokes")
        #expect(Double(pictures) * one.isle.pace < Double(hits.count) * 1.6 + 3.5, "it takes \(Double(pictures) * one.isle.pace) s")

        let (out, down) = moved(before, one.ground, round: one.place)
        #expect(out > 0.25 && abs(out - down) < 0.02 * out, "\(out) m³ came out, and \(down) lie there")
        func change(_ turn: Double, _ away: Double) -> Double {
            let at = one.place + SIMD2(sin(one.facing + turn), cos(one.facing + turn)) * away
            return one.ground.height(atX: at.x, z: at.y) - before.height(atX: at.x, z: at.y)
        }
        let (hole, heap, under) = (change(DiggingRules.aside, DiggingRules.ahead), change(DiggingRules.aside, DiggingRules.ahead + DiggingRules.beyond), change(0, 0))
        #expect(hole < -0.3 && heap > 0.15 && under == 0, "\(hole) m in it, \(heap) m behind it, \(under) m under them")
        #expect(simd_distance(one.isle.place, one.place) < 0.05, "they have moved")

        let written = try one.written()
        #expect(written == one.ground.earth && written != Earthwork())
        #expect(one.seen.isEmpty && one.player.person?.isBusy == false)
        #expect(one.player.person?.hands?.isAtWork == false && one.isle.harness.spade.isHidden == false, "it is not on their back")
    }

    /// Where they look, and not where they happen to face.
    @Test func theyDigWhereTheyLook() throws {
        let one = try worker(), before = one.ground, way = one.facing + 2.4
        one.look(way)
        one.isle.wait(1) { false }
        one.engine.ask(.dig)
        try one.work(until: 1)
        let into = try #require(one.player.errands.first?.digs?.all.strokes.first?.into), off = one.off(into)
        #expect(abs(remainder(off.turn - DiggingRules.aside, 2 * .pi)) < 0.05, "it is \(off.turn) rad to their left")
        #expect(abs(remainder(one.player.facing - way, 2 * .pi)) < 0.25, "they face \(one.player.facing), and it was to be \(way)")
        try one.work()
        #expect(before.height(atX: into.x, z: into.y) - one.ground.height(atX: into.x, z: into.y) > 0.3)
    }

    /// **The earth is somewhere all the time**: in the ground, on the blade, in the air, on the heap. It goes down where the blade comes out of it, and nothing is on the heap
    /// before it has come down there.
    @Test func theEarthIsAlwaysSomewhere() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        var was = (out: 0.0, down: 0.0), last: [SIMD3<Double>] = [], wrong: [String] = [], thrown = 0, longest = 0.0, hit = 0
        let (hits, _) = try one.work { n in
            if one.player.heard.hasStruck { hit = n }
            let now = moved(before, one.ground, round: one.place), loads = one.spadework.loads
            if now.out < was.out - 1e-6 || now.down < was.down - 1e-6 { wrong.append("\(n): some of it is back") }
            if now.down > now.out + 1e-3 { wrong.append("\(n): \(now.down) m³ lie there, and only \(now.out) have come out") }
            for (i, load) in loads.enumerated() {
                guard let look = load.look else { wrong.append("\(n): nobody sees it"); continue }
                if i > 0, look === loads[i - 1].look { wrong.append("\(n): it is two of them at once") }
                // The older one of two was the only one there was in the last picture, or the older one then as well.
                let before = last.count > i ? last[i] : nil
                if load.isInTheAir {
                    if !look.isInTheAir || look.node.isHidden { wrong.append("\(n): it is not to be seen in the air") }
                    if let before, last.count == loads.count, simd_distance(before, load.spot) > 0.3 { wrong.append("\(n): it goes \(simd_distance(before, load.spot)) m in one picture") }
                } else if load.down == 0 {
                    if simd_distance(load.spot, one.blade) > 0.02 { wrong.append("\(n): it is \(simd_distance(load.spot, one.blade)) m off the blade") }
                    longest = max(longest, Double(n - hit) * one.isle.pace)
                    if load.out > 0.5, look.node.isHidden || look.much < 0.4 { wrong.append("\(n): there is nothing on the blade") }
                } else if let onto = one.onto, simd_distance(SIMD2(load.spot.x, load.spot.z), onto) > 0.05 { wrong.append("\(n): it comes down somewhere else") }
            }
            (was, last) = ((now.out, now.down), loads.map(\.spot))
        }
        #expect(wrong.isEmpty, "\(wrong.count): \(wrong.prefix(6))")
        #expect(longest > 0.6 && longest < 1.2, "they have it on the blade for \(longest) s")
        #expect(hits.count > 3)
    }

    /// **It leaves the blade as fast as that goes up**, and what has come down goes on into the heap: it is not gone in the picture in which it gets there.
    @Test func itFliesOnFromTheBladeAndIntoTheHeap() throws {
        let one = try worker()
        one.engine.ask(.dig)
        var highs: [Double] = [], wasInTheAir = false, jumps: [Double] = [], sinking: [Int] = []
        try one.work { _ in
            guard let load = one.spadework.loads.last else { return highs = [] }
            highs.append(load.spot.y)
            if load.isInTheAir, !wasInTheAir, highs.count > 2 {
                let last = highs.suffix(3).map { $0 / one.isle.pace }
                jumps.append((last[2] - last[1]) - (last[1] - last[0]))
                sinking.append(0)
            }
            if !load.isInTheAir, load.down > 0, load.look?.node.isHidden == false { sinking[sinking.count - 1] += 1 }
            wasInTheAir = load.isInTheAir
        }
        #expect(jumps.count > 3 && jumps.allSatisfy { abs($0) < 0.6 }, "it is so much faster all at once, in metres a second: \(jumps)")
        #expect(sinking.allSatisfy { (0.1...0.2).contains(Double($0) * one.isle.pace) }, "pictures until it is gone: \(sinking)")
    }

    /// From every place they stand at for it they face the middle of what they dig there, and reach all of it with the blade. **They do not turn before
    /// the earth is off it**, not even when the next stroke is somewhere else: it would be dragged through the ground, and the earth would go anywhere.
    @Test func theyFaceWhatTheyDig() throws {
        let one = try worker(slope: 0.18...0.3)
        one.engine.ask(.level)
        var worst = (turn: 0.0, off: 0.0, slip: 0.0, round: 0.0), next: Dig.Stroke?, isIn: SIMD3<Double>?, way = 0.0
        try one.work { _ in
            // It goes on to the next spot once it is out of there. In the ground it stays where it is.
            if let isIn { worst.slip = max(worst.slip, simd_distance(isIn, one.blade)) }
            isIn = one.player.heard.hasStruck ? one.blade : nil
            if one.player.heard.hasStruck { way = one.player.facing }
            if let load = one.spadework.loads.last, !load.isInTheAir, load.down == 0 { worst.round = max(worst.round, abs(one.player.facing - way)) }
            if one.player.heard.hasStruck, let into = next?.into {
                worst.turn = max(worst.turn, abs(remainder(one.off(into).turn - DiggingRules.aside, 2 * .pi)))
                worst.off = max(worst.off, simd_distance(SIMD2(one.blade.x, one.blade.z), into))
            }
            next = one.player.errands.first?.digs?.next
        }
        #expect(worst.turn < 0.4 && worst.off < 0.3, "\(worst)")
        #expect(worst.slip < 0.06 && worst.round < 0.05, "\(worst)")
    }

    /// Down a slope it falls farther, and the last of it is still on its way into the heap as the blade goes in again. Then there are two of them to be seen.
    @Test func thereCanBeTwoOfThemAtOnce() throws {
        let one = try worker(slope: 0.34...0.5)
        one.engine.ask(.level)
        var both = 0, most = 0
        try one.work { _ in
            let loads = one.spadework.loads
            most = max(most, loads.count)
            if loads.count == 2, let first = loads[0].look, let next = loads[1].look, first !== next, !first.node.isHidden { both += 1 }
        }
        #expect(both > 0 && most == 2, "\(both) pictures, \(most) at once")
    }

    /// The first of it has on it what grew there, and the farther down it comes from the lighter it is. On a beach it is sand.
    @Test(arguments: [true, false]) func whatIsOnTheBladeIsWhatWasThere(isSand: Bool) throws {
        let one = try isSand ? worker() : worker(slope: 0.18...0.3)
        one.engine.ask(.dig)
        var kinds: [Spadeful.Kind] = []
        try one.work { _ in if one.player.heard.hasStruck, let look = one.spadework.loads.last?.look { kinds.append(look.kind) } }
        let first = try #require(kinds.first), last = try #require(kinds.last), lows = kinds.map(\.low)
        #expect(first.turf > 0.9 && first.low < 0.05 && last.turf < 0.1 && last.low > 0.6, "\(first), and at last \(last)")
        #expect(lows == lows.sorted() && kinds.allSatisfy { $0.sand == (isSand ? 1 : 0) && ($0.ground == .sand) == isSand }, "\(kinds)")
    }

    /// The ground gives way as the blade goes in, and not before. It is down before they throw what they have on it.
    @Test func itGoesDownAsTheBladeComesOut() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        var outs: [(since: Double, out: Double, down: Double)] = [], hit: Int?, n = 0
        try #require(one.isle.wait(8) {
            n += 1
            if one.player.heard.hasStruck { if hit != nil { return true }; hit = n }
            let now = moved(before, one.ground, round: one.place)
            outs.append((hit.map { Double(n - $0) * one.isle.pace } ?? -1, now.out, now.down))
            return false
        } != nil)
        let load = try #require(outs.last?.out)
        #expect(outs.filter { $0.since < 0 }.allSatisfy { $0.out == 0 }, "it gives way before they are in it")
        #expect(load > 0.03 && outs.filter { $0.since > 0.3 }.allSatisfy { abs($0.out - load) < 1e-6 }, "it is still going down after 0.3 s")
        #expect(outs.filter { $0.since > 0 && $0.since < 0.3 && $0.out > 0.001 && $0.out < load * 0.98 }.count > 2, "it goes down all at once")
        #expect(outs.filter { $0.down > 0 }.allSatisfy { $0.since > 1.0 }, "it is on the heap after \(outs.first { $0.down > 0 }?.since ?? 0) s")
        #expect(abs((outs.last?.down ?? 0) - load) < 0.02 * load, "\(outs.last?.down ?? 0) m³ are on the heap by the next stroke")
    }

    /// **What was dug on another day stays there** when they dig again somewhere else.
    @Test func whatWasDugBeforeStaysThere() throws {
        let terrain = try island(), camp = try camp(with: .none), points = forage(on: terrain), place = try clearing(on: terrain, IslandThings.load(terrain.definition, from: .module), points)
        var old = Earthwork()
        for i in 0..<12 { for j in 0..<12 { old[Int(place.x * 4) + 32 + i, Int(place.y * 4) + j] = -0.2 } }
        try camp.store.dig(old, at: old.changed(from: Earthwork()), worldID: camp.worldID, now: Date())
        let engine = makeEngine(terrain, camp: camp, isDressed: true), one = Worker(try Isle(engine, terrain, points), Heard(), Recorder(), camp, at: place, facing: 0.7)
        #expect(one.ground.earth == old)
        engine.ask(.dig)
        try one.work(until: 1)
        let all = try #require(one.player.errands.first?.digs?.all)
        try one.work()
        #expect(one.ground.earth == all.earth(old, after: all.strokes.count))
        #expect(try one.written() == one.ground.earth)
    }

    /// And if a load is still in the air as they begin somewhere else, that is not lost either.
    @Test func whatIsInTheAirByThenIsNotLost() throws {
        let one = try worker(), before = one.ground.earth
        one.engine.ask(.dig)
        try one.work(until: 2)
        try #require(one.isle.wait(2) { one.spadework.loads.last?.isInTheAir == true } != nil)
        let all = try #require(one.player.errands.first?.digs?.all), next = Dig(strokes: [all.strokes[0]], points: [Dig.Point(i: 40, j: 40, isCut: true, heights: [nil, -0.1])])
        var kept: Earthwork?
        one.spadework.strike(1, of: next, on: one.ground.earth) { earth, _ in kept = earth; return true }
        let both = next.earth(all.earth(before, after: 2), after: 1)
        #expect(kept == both && one.ground.earth != all.earth(before, after: 2))
    }

    /// On another day all of it is down, and nothing hangs in the air.
    @Test func onAnotherDayAllOfItIsDown() throws {
        let one = try worker(), before = one.ground.earth
        one.engine.ask(.dig)
        try one.work(until: 2)
        try #require(one.isle.wait(2) { one.spadework.loads.last?.isInTheAir == true } != nil)
        let all = try #require(one.player.errands.first?.digs?.all)
        one.engine.wake(now: one.engine.wallClock().addingTimeInterval(-0.3 * SessionClock.dayLength))
        one.isle.frame()
        #expect(!one.spadework.isAtWork && one.seen.isEmpty, "\(one.spadework.loads.count) loads, \(one.seen.count) of them to be seen")
        #expect(one.ground.earth == all.earth(before, after: 2))
    }

    // MARK: - Enough

    /// Told to stop, they finish the stroke that they are at. What is in the ground and what lies there are as they are after a whole number of strokes.
    @Test func theyStopWhenTheyAreTold() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        try one.work(until: 2)
        let all = try #require(one.player.errands.first?.digs?.all)
        #expect(one.engine.player.isDigging)
        one.isle.wait(0.3) { false }
        one.engine.ask(.stop)
        one.isle.frame()
        #expect(!one.engine.player.isDigging)
        let more = try one.work().hits.count
        #expect(more == 0)
        #expect(one.ground.earth == all.earth(before.earth, after: 2))
        #expect(try one.written() == one.ground.earth)
    }

    /// **One stroke can be on its way in still when they are told to stop**, and after that the ground is not what it was. So there is nothing to be had
    /// before the spade is on their back again, and whoever asks for a hole meanwhile does not get one that was worked out for the ground before it.
    @Test(arguments: [20, 35, 45, 50]) func untilTheSpadeIsOnTheirBackThereIsNothingToBeHad(after pictures: Int) throws {
        let worker = try worker(), engine = worker.engine
        engine.ask(.dig)
        for _ in 0..<pictures { worker.isle.frame() }
        #expect(worker.player.isDigging && worker.player.errands.first?.digs?.done == 0)
        engine.ask(.stop)
        var n = 0, hits = 0, offered = 0
        try #require(worker.isle.wait(20) {
            n += 1
            if worker.player.heard.hasStruck { hits += 1 }
            if !worker.player.errands.isEmpty, engine.spade.offer != .nothing { offered += 1 }
            if n < 6 { engine.ask(.dig) }
            return n > 15 && worker.isDone
        } != nil)
        #expect(hits <= 1, "\(hits) strokes")
        #expect(offered == 0, "in \(offered) pictures")
        // And then there is.
        #expect(worker.isle.wait(2) { engine.spade.offer.tap == .dig } != nil)
    }

    /// Whoever walks off does not take the earth along: it goes where it was to go.
    @Test func whoWalksOffLeavesTheEarthThere() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        try one.work(until: 2)
        let all = try #require(one.player.errands.first?.digs?.all)
        one.isle.wait(0.15) { false }
        one.engine.write { $0.input = SIMD2(0, -1) }
        var gone = 0
        try one.work { n in if one.spadework.loads.contains(where: { !$0.isInTheAir && $0.down == 0 }) { gone = n } }
        #expect(Double(gone) * one.isle.pace < 0.25, "they walk about with it for \(Double(gone) * one.isle.pace) s")
        #expect(simd_distance(one.isle.place, one.place) > 0.5)
        #expect(one.ground.earth == all.earth(before.earth, after: 2))
        #expect(try one.written() == one.ground.earth)
    }

    /// Whoever goes down in the middle of it leaves a whole hole.
    @Test func whoGoesDownLeavesItWhole() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        try one.work(until: 1)
        let all = try #require(one.player.errands.first?.digs?.all)
        one.isle.wait(0.4) { false }
        one.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        one.isle.wait(2) { false }
        #expect(one.seen.isEmpty && !one.spadework.isAtWork)
        #expect(one.ground.earth == all.earth(before.earth, after: 1))
        one.engine.ask(.wake)
        one.isle.wait(0.5) { false }
        #expect(one.ground.earth == all.earth(before.earth, after: 1))
        #expect(try one.written() == one.ground.earth)
    }

    /// Once more in the same place, and it gets deeper.
    @Test func theyCanGoOnWithIt() throws {
        let one = try worker(), before = one.ground
        one.engine.ask(.dig)
        try one.work()
        let once = one.ground, into = one.place + SIMD2(sin(one.facing + DiggingRules.aside), cos(one.facing + DiggingRules.aside)) * DiggingRules.ahead
        one.stand(at: into, one.facing)
        #expect(Double(one.player.position.y) < before.height(atX: into.x, z: into.y) - 0.3, "they do not stand in it")
        one.engine.ask(.dig)
        let hits = try one.work().hits.count
        #expect(hits > 2 && one.ground.earth != once.earth)
        #expect(try one.written() == one.ground.earth)
    }

    // MARK: - A level place

    /// Held, and it is level all round where they stood, as high as it was under their feet. They go round it for that with the spade in their hands.
    @Test func theyMakeAPlaceLevel() throws {
        let one = try worker(slope: 0.18...0.3), before = one.ground, level = before.height(atX: one.place.x, z: one.place.y)
        one.engine.ask(.level)
        try #require(one.isle.wait(3) { one.player.errands.first?.digs != nil } != nil, "they are not asked to")
        let all = try #require(one.player.errands.first?.digs?.all), places = Set(all.strokes.map { "\($0.stand)" }).count
        #expect(places > 1, "it is all done from one place")
        var away: [Double] = [], walked = 0, onTheirBack = 0, hasBegun = false
        let (hits, pictures) = try one.work(60) { _ in
            guard let digs = one.player.errands.first?.digs else { return }
            if one.player.heard.hasStruck {
                hasBegun = true
                away.append(simd_distance(one.isle.place, all.strokes[digs.done - 1].stand))
            }
            guard hasBegun, digs.isOnTheWay else { return }
            walked += 1
            if !one.hasItInHand { onTheirBack += 1 }
        }
        #expect(hits.count == all.strokes.count, "\(hits.count) of \(all.strokes.count)")
        #expect(away.allSatisfy { $0 < 0.2 }, "they stand \(away) m from where they were to")
        #expect(walked > 10 && onTheirBack == 0, "\(onTheirBack) of \(walked) pictures without it")
        #expect(Double(pictures) * one.isle.pace < Double(hits.count) * 1.6 + Double(places) * 3 + 6, "it takes \(Double(pictures) * one.isle.pace) s")
        var worst = 0.0
        for i in -6...6 { for j in -6...6 where hypot(Double(i), Double(j)) <= 6 {
            worst = max(worst, abs(one.ground.height(atX: one.place.x + Double(i) / 4, z: one.place.y + Double(j) / 4) - level))
        } }
        #expect(worst < 0.06, "it is \(worst) m off")
        #expect(try one.written() == one.ground.earth)
    }

    /// On the way from one place to the next they can walk off as well, and be told that it is enough.
    @Test(arguments: [true, false]) func onTheWayTheyCanLeaveIt(_ isTold: Bool) throws {
        let one = try worker(slope: 0.18...0.3), before = one.ground
        one.engine.ask(.level)
        try #require(one.isle.wait(20) { one.player.errands.first?.digs?.isOnTheWay == true && one.player.person?.hasItAlong == true } != nil, "they do not go anywhere")
        let digs = try #require(one.player.errands.first?.digs)
        one.isle.wait(0.2) { false }
        if isTold { one.engine.ask(.stop) } else { one.engine.write { $0.input = SIMD2(1, 0) } }
        one.isle.wait(0.2) { false }
        #expect(!one.player.isDigging)
        let more = try one.work(6).hits.count
        #expect(more == 0 && one.ground.earth == digs.all.earth(before.earth, after: digs.done))
        #expect(!one.hasItInHand)
        #expect(try one.written() == one.ground.earth)
    }

    // MARK: - What keeps its ground

    /// Of all that is dug or filled up in that plan, how near to a spot it comes. Nothing at all is as far off as can be.
    private func nearest(_ dig: Dig, to spot: SIMD2<Double>) -> Double {
        dig.points.filter { $0.heights.last != $0.heights.first }.map { simd_distance($0.at, spot) }.min() ?? .infinity
    }

    /// A shrub does not keep its ground. It goes over while the earth goes from under it, and is not there in one picture and gone in the next.
    @Test func aShrubGoesOverAsTheyDig() throws {
        let worker = try worker(), place = SIMD2(259.8, 247.6)
        worker.stand(at: place, 0.1)
        let shrub = try #require(IslandThings.load(worker.ground.definition, from: .module).first { $0.kind == .shrub && hypot($0.x - place.x, $0.z - place.y) < 2 })
        let stood = try #require(worker.model(of: shrub)).simdWorldTransform
        func tip(_ stance: simd_float4x4) -> SIMD3<Float> { simd_make_float3(stance * SIMD4<Float>(0, 1, 0, 1)) }
        var last = tip(stood), leap: Float = 0, going = 0
        worker.engine.ask(.level)
        try worker.work { _ in
            guard let now = worker.model(of: shrub)?.simdWorldTransform else { return }
            if now != stood { going += 1 }
            leap = max(leap, simd_distance(tip(now), last))
            last = tip(now)
        }
        #expect(worker.model(of: shrub) == nil)
        #expect(going > 15, "\(going) pictures")
        #expect(leap < 0.2, "\(leap) metres from one picture to the next")
    }

    /// **A berry bush, a spring and a sweet potato that grows wild keep the ground that they have.** Anybody can walk there, so they are in nobody's way otherwise.
    @Test(arguments: [(.berries, 0), (.spring, ForageField.bank), (.vine, 0.3)] as [(ForagePoint.Kind, Double)]) func whatTheyLiveOnIsNotDugUp(kind: ForagePoint.Kind, wide: Double) throws {
        let one = try worker()
        var asked = 0, worst = (off: Double.infinity, what: "")
        for thing in one.engine.forage where thing.kind == kind {
            let edge = max(wide, thing.edge), spot = SIMD2(thing.x, thing.z)
            for n in 0..<8 where asked < 6 {
                // It is right where the hole would be, or not much more than a step away.
                let way = Double(n) * .pi / 4, at = spot - SIMD2(sin(way), cos(way)) * (DiggingRules.ahead + edge * 0.5)
                guard one.engine.obstacles.isClear(x: at.x, z: at.y, radius: 0.5) else { continue }
                one.stand(at: at, way - DiggingRules.aside)
                one.engine.ask(n % 2 == 0 ? .dig : .level)
                for _ in 0..<2 { one.isle.frame() }
                guard let dig = one.player.errands.first?.digs?.all else { continue }
                asked += 1
                let off = nearest(dig, to: spot) - edge
                if off < worst.off { worst = (off, "\(off) m from the edge of the one at \(spot), from \(at)") }
            }
        }
        #expect(asked == 6 && worst.off > 0.1, "\(asked) times, \(worst.what)")
    }

    /// And nobody digs up the floor that they sleep on, not even from a hollow in front of it, to have all of it as low as that. As long as there are only
    /// the first logs of a shelter, there is nothing else to keep them from it.
    @Test(arguments: [1, 8]) func whatIsUnderTheRoofIsNotDugUp(logs: Int) throws {
        let site = try site(built: logs, tools: Set(Tool.allCases)), engine = site.engine
        var asked = 0, worst = (under: 0, what: ""), ground = engine.heap.terrain
        ground.dig(site.bare.spot(0, 1.3), deep: 0.35, flat: 0.5)
        engine.reshape(to: ground.earth)
        for (x, z) in [(0, 1.0), (0, 1.3), (0.5, 0.9), (-0.5, 0.9), (0, 1.6), (1.9, -0.4), (-1.9, -0.4), (1.7, 0.6), (-1.7, 0.6)] {
            for what in [IslandEngine.Request.dig, .level] {
                try site.stand(at: x, z)
                engine.ask(what)
                for _ in 0..<2 { site.isle.frame() }
                guard let dig = engine.player.errands.first?.digs?.all else { continue }
                asked += 1
                let under = dig.points.filter { point in
                    let own = site.bare.own(point.at)
                    return point.heights.last != point.heights.first && abs(own.x) < 1 && own.y < 0 && own.y > -1.2
                }.count
                if under > worst.under { worst = (under, "\(under) spots under the roof, as they \(what) at \(x), \(z)") }
            }
        }
        #expect(asked > 2 && worst.under == 0, "\(asked) times, \(worst.what)")
    }

    // MARK: - When they can

    /// They need the spade for it, both hands, and to stand still, and there has to be ground that can be dug.
    @Test func whatItTakes() async throws {
        let one = try worker()
        let both = Offer(tap: .dig, hold: .level)
        #expect(one.engine.spade.offer == both && one.engine.spade.notLevelled == .already, "\(one.engine.spade)")
        one.engine.write { $0.input = SIMD2(0, 1) }
        one.isle.wait(0.5) { false }
        #expect(one.engine.spade.offer == .nothing, "they walk")
        one.engine.write { $0.input = .zero }
        one.isle.wait(1) { false }
        #expect(one.engine.spade.offer == both)
        one.engine.ask(.dig)
        for _ in 0..<3 { one.isle.frame() }
        #expect(one.engine.spade.offer == .nothing && one.player.isDigging, "they are at it")
        await landed()
        #expect(one.heard.last.aim == .none, "both hands are at the spade")
        #expect(one.heard.last.offer == Offer(tap: .stop) && one.heard.last.spade == .nothing)
        #expect(one.heard.last.offer(beside: .stop) == Offer(tap: .stop) && one.heard.last.offer(beside: .dig) == .nothing && one.heard.last.offer(beside: .level) == .nothing)
        try one.work()
        one.isle.wait(0.3) { false }
        await landed()
        #expect(one.heard.last.aim == .atHand && one.heard.last.spade == Offer(hold: .level))
        // From there it does not get any deeper. But it can be filled again.
        #expect(one.engine.spade.offer == Offer(hold: .level) && one.engine.spade.notLevelled == nil, "\(one.engine.spade)")
        // In the sea there is nothing to dig.
        let terrain = one.ground, landing = SIMD2(terrain.landing.x, terrain.landing.z), low = terrain.definition.seaLevel - 0.3
        var sea: SIMD2<Double>?
        for n in 0..<1200 where sea == nil {
            let spot = landing + SIMD2(sin(Double(n) * 0.5), cos(Double(n) * 0.5)) * Double(n) * 0.1
            if terrain.height(atX: spot.x, z: spot.y) < low { sea = spot }
        }
        one.stand(at: try #require(sea), 0)
        #expect(one.engine.spade.offer == .nothing, "they stand in the sea")
    }

    /// The button is about where they look now. Beside a rock there is a hole to be dug on the one side and none on the other.
    @Test func whatCanBeDoneIsAboutWhereTheyLook() throws {
        let one = try worker(), terrain = one.ground, cover = GroundCover.load(for: terrain, from: .module), landing = SIMD2(terrain.landing.x, terrain.landing.z)
        func isAHole(_ at: SIMD2<Double>, _ facing: Double) -> Bool {
            DiggingRules.hole(from: at, facing: facing, on: terrain, among: one.engine.obstacles) { cover?.kind(atX: $0, z: $1, on: terrain) ?? .water } != nil
        }
        var place: (at: SIMD2<Double>, facing: Double)?
        for n in 0..<6000 where place == nil {
            let way = Double(n) * 0.5, at = landing + SIMD2(sin(way), cos(way)) * (6 + Double(n) * 0.02)
            guard ShelterRules.canBe(at, on: terrain, among: one.engine.obstacles), !one.engine.forage.contains(where: { hypot($0.x - at.x, $0.z - at.y) < 5 }),
                  let facing = [0, 1.6, 3.2, 4.8].first(where: { isAHole(at, $0) && !isAHole(at, $0 + .pi) }) else { continue }
            place = (at, facing)
        }
        let there = try #require(place)
        one.stand(at: there.at, there.facing)
        #expect(one.engine.spade.offer.tap == .dig)
        for (turn, tap) in [(Double.pi, nil), (0, ContextualAction.dig)] {
            one.look(there.facing + turn)
            // While the view comes round as well, and not only when it would be asked again anyway.
            var late = 0
            for _ in 0..<30 {
                one.isle.frame()
                let sight = one.engine.camera.simdWorldFront, isThere = isAHole(one.isle.place, Double(atan2(sight.x, sight.z)))
                if (one.engine.spade.offer.tap == .dig) != isThere { late += 1 }
            }
            #expect(one.engine.spade.offer.tap == tap && late < 4, "\(turn): \(late) pictures late")
        }
    }

    /// And about what is there by now, also for whoever has not moved since. Only not in every picture: it takes some working out.
    @Test func whatCanBeDoneIsAskedAgain() throws {
        let one = try worker(slope: 0.18...0.3)
        // Until the view has come to rest.
        one.isle.wait(2) { false }
        #expect(one.engine.spade.offer.hold == .level && one.engine.spade.notLevelled == nil)
        let before = one.ground, dig = try DiggingRules.level(round: one.isle.place, facing: 0, on: before, among: .none) { _, _ in .grass }.get()
        one.engine.reshape(to: dig.earth(before.earth, after: dig.strokes.count))
        try #require(one.isle.wait(0.7) { one.engine.spade.notLevelled == .already } != nil, "nobody asks again")
        // That was just now.
        one.engine.reshape(to: before.earth)
        for _ in 0..<8 { one.isle.frame() }
        #expect(one.engine.spade.notLevelled == .already)
        #expect(one.isle.wait(0.5) { one.engine.spade.notLevelled == nil } != nil)
    }

    /// As long as a load is in the air there is nothing to be had: how the ground will be is not there to be seen yet.
    @Test func untilAllOfItIsDownThereIsNothingToBeHad() throws {
        let one = try worker()
        one.engine.ask(.dig)
        try one.work(until: 2)
        try #require(one.isle.wait(2) { one.spadework.loads.last?.isInTheAir == true } != nil)
        // They walk off, and think better of it at once.
        one.engine.write { $0.input = SIMD2(0, 1) }
        for _ in 0..<2 { one.isle.frame() }
        one.engine.write { $0.input = .zero }
        var pictures = 0
        while one.spadework.isAtWork, pictures < 90 {
            one.isle.frame()
            if one.spadework.isAtWork { #expect(one.engine.spade.offer == .nothing, "after \(pictures) pictures") }
            pictures += 1
        }
        #expect(pictures > 8)
        one.isle.wait(1) { false }
        #expect(one.engine.spade.offer != .nothing)
    }

    /// Nor with a log on their shoulder.
    @Test func withALogTheyDoNotDig() throws {
        let site = try site(built: 0, lying: 1, tools: Set(Tool.allCases)), engine = site.engine
        #expect(engine.spade.offer != .nothing)
        try site.lift(0)
        try site.walk(to: 0, 1.9)
        #expect(engine.player.isHauling && engine.spade.offer == .nothing)
        engine.ask(.dig)
        for _ in 0..<3 { site.isle.frame() }
        #expect(!engine.player.isDigging)
    }

    /// Nor with their spear in it, until they put that away.
    @Test func withTheirSpearInHandTheyDoNotDig() throws {
        let one = try worker(), engine = one.engine
        #expect(engine.spade.offer != .nothing)
        engine.ask(.aim)
        for _ in 0..<3 { one.isle.frame() }
        #expect(one.player.isToThrow && engine.spade.offer == .nothing)
        engine.ask(.dig)
        for _ in 0..<3 { one.isle.frame() }
        #expect(!one.player.isDigging)
        engine.ask(.lower)
        #expect(one.isle.wait(3) { engine.spade.offer != .nothing } != nil)
    }

    /// Without one there is nothing to be asked for, and nothing comes of it.
    @Test func withoutASpadeTheyDoNotDig() throws {
        let one = try worker(tools: [.axe, .spear])
        #expect(one.engine.spade.offer == .nothing)
        one.engine.ask(.dig)
        one.isle.wait(1) { false }
        #expect(one.player.errands.isEmpty && one.ground.earth == Earthwork())
    }

    /// On a slope it can be made level. Once it is there is nothing left of that to be done.
    @Test func onASlopeItCanBeMadeLevel() throws {
        let one = try worker(slope: 0.18...0.3)
        #expect(one.engine.spade.offer.hold == .level && one.engine.spade.notLevelled == nil)
        one.engine.ask(.level)
        try one.work(60)
        one.stand(at: one.place, one.facing)
        #expect(one.engine.spade.notLevelled == .already)
        one.engine.ask(.level)
        one.isle.wait(1) { false }
        #expect(one.player.errands.isEmpty, "there is nothing left of that to be done")
    }

    /// **While they lean on the button, a ring on the ground shows how much of it that is.** Nothing else has one then, whatever there is on the other button.
    @Test func aRingShowsWhatWillBeLevel() throws {
        let one = try worker(slope: 0.18...0.3)
        let marks = try #require(one.engine.scene.rootNode.childNodes.compactMap { $0 as? Marks }.first), ring = marks.ring
        one.isle.wait(0.5) { false }
        #expect(ring.opacity < 0.02)
        one.engine.write { $0.held = .level }
        one.isle.wait(0.8) { false }
        #expect(ring.opacity > 0.9)
        let hoop = try #require(ring.geometry?.sources(for: .vertex).first), points = hoop.places, far = points.map { simd_distance(SIMD2(Double($0.x), Double($0.z)), one.isle.place) }
        #expect(abs(far.min()! - DiggingRules.round) < 0.1 && abs(far.max()! - DiggingRules.round) < 0.1, "\(far.min()!) … \(far.max()!)")
        let ground = one.ground, over = points.map { Double($0.y) - ground.height(atX: Double($0.x), z: Double($0.z)) }
        #expect(over.min()! > 0.02 && over.max()! < 0.12, "\(over.min()!) … \(over.max()!)")
        one.engine.write { $0.held = nil }
        one.isle.wait(1) { false }
        #expect(ring.opacity < 0.02)
        // It is on the button of the spade that they lean, and what the other one can be held for is not what they mean.
        one.engine.write { $0.held = .putOut(UUID(), isOut: false) }
        one.isle.wait(0.5) { false }
        #expect(ring.opacity < 0.02)
    }

    /// It is there before anybody looks, once: or the first stroke is what the picture stands still for.
    @Test func theEarthIsMadeReadyBeforeAnybodyLooks() throws {
        let camp = try camp(with: .none, tools: [.spade]), terrain = try island(), engine = makeEngine(terrain, camp: camp, isDressed: true), forage = engine.forage, isle = try Isle(engine, terrain, forage, isShown: false)
        var seen: [Bool] = []
        for _ in 0..<(IslandEngine.framesUnseen + 3) {
            isle.frame()
            seen.append(engine.spadework.spadefuls.allSatisfy { !$0.node.isHidden && $0.node.parent != nil && $0.node.opacity > 0 })
        }
        #expect(seen.prefix(IslandEngine.framesUnseen - 1).allSatisfy { $0 }, "\(seen)")
        #expect(engine.spadework.spadefuls.allSatisfy { $0.node.isHidden })
    }

    // MARK: - What is told of it

    /// Every stroke can be heard and felt, and then what comes down, one after the other. It sounds of what is dug there.
    @Test(arguments: [true, false]) func whatThereIsToHearAndToFeel(isSand: Bool) async throws {
        // The first open place there is, from the landing on, is on the beach.
        let one = try isSand ? worker() : worker(slope: 0.18...0.3)
        one.isle.wait(0.5) { false }
        let felt = one.heard.last.digs, from = one.sound.noises.count
        one.engine.ask(.dig)
        let hits = try one.work().hits.count
        /// One after the other.
        let noises = one.sound.noises.dropFirst(from).filter { [.dig(isSand: isSand), .earth(isSand: isSand)].contains($0) }
        await landed()
        #expect(hits > 2 && noises == (0..<hits).flatMap { _ in [.dig(isSand: isSand), .earth(isSand: isSand)] }, "\(noises)")
        #expect(one.heard.last.digs - felt == hits)
    }

    /// **Deer hear a spade**, and look up to see what that was. Those that are farther off go on grazing.
    @Test func whoeverDigsIsHeard() throws {
        let one = try worker(), terrain = one.ground
        /// On dry land, so far from there.
        func off(_ away: Double) throws -> SIMD2<Double> {
            let spots = (0..<24).map { Double($0) * .pi / 12 }.map { one.place + SIMD2(sin($0), cos($0)) * away }
            return try #require(spots.first { terrain.height(atX: $0.x, z: $0.y) > terrain.definition.seaLevel + 1 })
        }
        let places = [try off(20), try off(45)]
        one.engine.fauna.pose(places.enumerated().map { Deer(id: $0, kind: .doe, herd: $0, place: $1, heading: 0, doing: .grazes(1e6)) })
        func looks(_ n: Int) -> Bool { if case .looks = one.engine.fauna.life.deer[n].doing { true } else { false } }
        one.isle.wait(1) { false }
        #expect(!looks(0) && !looks(1))
        one.engine.ask(.dig)
        try one.work(until: 1)
        one.isle.frame()
        #expect(looks(0) && !looks(1), "\(one.engine.fauna.life.deer.map(\.doing))")
    }

    // MARK: - Kept

    /// **What could not be written down is written with the next stroke**, and if that was the last one there, with the first one somewhere else. What they
    /// dig is there all the same.
    @Test func whatCouldNotBeWrittenIsKept() throws {
        let one = try worker()
        one.engine.ask(.dig)
        try one.work(until: 1)
        #expect(try one.written() != Earthwork())
        let all = try #require(one.player.errands.first?.digs?.all), count = all.strokes.count, none = Earthwork(), done = all.earth(none, after: count)
        /// One stroke, a long way from there.
        func elsewhere(_ i: Int) -> Dig { Dig(strokes: [all.strokes[0]], points: [Dig.Point(i: i, j: 40, isCut: true, heights: [nil, -0.1])]) }
        let spadework = Spadework(nil)
        var asked: [Set<CellIndex>] = [], now = none
        func strike(_ n: Int, of dig: Dig, isSafe: Bool) { spadework.strike(n, of: dig, on: now) { earth, cells in asked.append(cells); now = earth; return isSafe } }
        // Whoever keeps it says no for a while.
        for n in 1...count { strike(n, of: all, isSafe: n < 3) }
        #expect(asked[2] == all.earth(none, after: 3).changed(from: all.earth(none, after: 2)) && asked[count - 1] == done.changed(from: all.earth(none, after: 2)))
        strike(1, of: elsewhere(40), isSafe: true)
        let first = elsewhere(40).earth(none, after: 1).changed(from: none), second = elsewhere(80).earth(none, after: 1).changed(from: none)
        #expect(asked.last == asked[count - 1].union(first) && first.isDisjoint(with: asked[count - 1]), "\(asked.last?.count ?? 0) square metres")
        // Once is enough.
        strike(1, of: elsewhere(80), isSafe: true)
        #expect(asked.last == second)
        #expect(now == elsewhere(80).earth(elsewhere(40).earth(done, after: 1), after: 1))
    }
}
