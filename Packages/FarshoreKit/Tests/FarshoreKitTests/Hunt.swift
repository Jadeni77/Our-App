import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody with a spear, in the open, and as many deer as a test wants, over there.
@MainActor final class Hunt {
    let isle: Isle, heard: Heard, sound: Recorder, camp: Camp?
    /// Where the deer are, and which way that is from whoever hunts them.
    private(set) var spot = SIMD2<Double>.zero, way = 0.0
    var engine: IslandEngine { isle.engine }
    var player: PlayerNode { engine.player }
    var deer: [Deer] { engine.fauna.life.deer }
    var spear: ThrownSpear { engine.spearing.thrown }
    /// Where it is, if it is not on their back.
    var thrown: Belongings.Thrown? { engine.driver.belongings.thrown }
    var lies: SIMD2<Double>? { if case .lies(let spot)? = thrown { spot } else { nil } }
    /// How far the camera is from their back.
    var away: Double { simd_distance(SIMD3<Double>(engine.camera.simdWorldPosition), SIMD3(player.worldX, Double(player.position.y) + 1.5, player.worldZ)) }

    init(_ isle: Isle, _ heard: Heard, _ sound: Recorder, _ camp: Camp? = nil) {
        (self.isle, self.heard, self.sound, self.camp) = (isle, heard, sound, camp)
        isle.keepTime()
    }

    /// So many deer in the meadow, with their side to somebody who stands so far from there, and there is nothing between them.
    func stand(_ away: Double, from many: Int, _ doing: Deer.Doing = .grazes(1e6)) throws {
        let solid = engine.obstacles, terrain = isle.terrain
        func at(_ way: Double, _ off: Double) -> SIMD2<Double> { spot - SIMD2(sin(way), cos(way)) * off }
        spot = deer[0].place
        let ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1)
        way = try #require(ways.first { way in
            stride(from: -6.0, through: away + 1, by: 0.5).allSatisfy { (off: Double) -> Bool in
                let there = at(way, off)
                return terrain.height(atX: there.x, z: there.y) > terrain.definition.seaLevel + 0.4 && solid.isClear(x: there.x, z: there.y, radius: 0.7)
            }
        }, "there is no way there")
        // As if none of them had ever noticed anybody.
        engine.fauna.pose(deer.prefix(many).enumerated().map { n, one in
            Deer(id: one.id, kind: one.kind, herd: one.herd, place: spot + SIMD2(cos(way), -sin(way)) * 3 * Double(n), heading: way + .pi / 2, doing: doing)
        })
        let place = at(way, away)
        player.place(x: place.x, z: place.y, facing: way, on: terrain)
        engine.write { [way] in ($0.heading, $0.pitch) = (way, 0) }
        isle.wait(0.5) { false }
    }

    /// Turns the view until that is in the middle of it, as somebody does with their thumb.
    func look(at there: () -> SIMD3<Double>, for seconds: Double = 1.2) {
        isle.wait(seconds) {
            let off = simd_normalize(there() - SIMD3<Double>(engine.camera.simdWorldPosition))
            engine.write { ($0.heading, $0.pitch, $0.isLooking) = (atan2(off.x, off.z), -asin(off.y), true) }
            return false
        }
    }
    /// They aim at that, and have drawn back.
    func aim(at there: () -> SIMD3<Double>) throws {
        engine.ask(.aim)
        look(at: there, for: 0.6)
        try #require(isle.wait(3) { player.isReady } != nil, "they never drew back")
        look(at: there, for: 0.6)
    }
    /// It has come down over there, where nobody is, and they stand two metres from it, on one of the four sides of it that there is room on.
    func lose(side: Int) throws {
        try stand(12, from: 0)
        try aim { self.ground(0) }
        engine.ask(.letGo)
        try #require(isle.wait(3) { lies != nil } != nil)
        try come(side: side)
    }
    /// They have hit one, it lies there with the spear in it, and they stand two metres from that.
    func kill(from side: Int = 0) throws -> Deer {
        try stand(9, from: 1)
        try aim { SpearRules.middle(of: self.deer[0], on: self.isle.terrain) }
        engine.ask(.letGo)
        try #require(isle.wait(5) { deer[0].isDown } != nil, "it never fell")
        try come(side: side)
        return deer[0]
    }
    func come(side: Int) throws {
        let spot = try #require(lies), solid = engine.obstacles
        func isOpen(_ way: Double) -> Bool {
            [0.5, 1, 1.5, 2].allSatisfy { (off: Double) -> Bool in
                let at = spot + SIMD2(sin(way), cos(way)) * off
                return solid.isClear(x: at.x, z: at.y, radius: Obstacles.body)
            }
        }
        let all: [Double] = (0..<32).map { Double($0) * .pi / 16 }, ways = all.filter(isOpen)
        try #require(ways.count > 8, "there is no room round it")
        let way = ways[side * ways.count / 4]
        player.place(x: spot.x + 2 * sin(way), z: spot.y + 2 * cos(way), facing: way + .pi, on: isle.terrain)
        engine.write { ($0.heading, $0.pitch) = (way + .pi, 0) }
        isle.wait(0.5) { false }
    }
    /// Where its two ends are, over there or on them, whichever there is to see. It is never in both places, and never in neither.
    func ends() throws -> [SIMD3<Double>] {
        let own = isle.harness.spear
        try #require(own.isHidden != spear.isHidden, own.isHidden ? "it is nowhere" : "there are two of it")
        let lie = own.isHidden ? spear.lie : own.simdWorldTransform
        return [0, Spear.long].map { SIMD3<Double>(simd_make_float3(lie * SIMD4(0, $0, 0, 1))) }
    }
    /// How far either of its ends gets from one picture to the next at most until it hangs on their back.
    func watch(_ seconds: Double = 8) throws -> (jump: Double, after: Double?) {
        var last = try ends(), most = 0.0, time = 0.0
        while time < seconds {
            isle.frame()
            time += isle.pace
            let now = try ends()
            most = max(most, zip(now, last).map { simd_distance($0, $1) }.max()!)
            last = now
            if spear.isHidden, isle.harness.held == nil, player.errands.isEmpty { return (most, time) }
        }
        return (most, nil)
    }
    /// So far beyond the deer, or before them, on the ground.
    func ground(_ off: Double) -> SIMD3<Double> {
        let at = spot + SIMD2(sin(way), cos(way)) * off
        return SIMD3(at.x, isle.terrain.height(atX: at.x, z: at.y), at.y)
    }
}

extension DrivesAnIsland {
    func hunt(tools: Set<Tool> = [.axe, .spear], with stock: Stock = Stock(wood: 2)) throws -> Hunt {
        let terrain = try island(), sound = Recorder(), heard = Heard(), camp = try camp(with: stock, tools: tools)
        let engine = makeEngine(terrain, camp: camp, isDressed: true, sound: sound, heard: heard)
        return Hunt(try Isle(engine, terrain, forage(on: terrain)), heard, sound, camp)
    }
}
