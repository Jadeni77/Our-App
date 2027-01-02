import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Somebody on the island with the animals that it has, as a session begins.
@MainActor struct Wilds {
    let isle: Isle, sound: Recorder, heard: Heard, camp: Camp
    var engine: IslandEngine { isle.engine }
    var deer: [Deer] { engine.fauna.life.deer }
    var gulls: [Gull] { engine.fauna.gulls.all }
    var crabs: [Crab] { engine.fauna.crabs.all }
    var hares: [Hare] { engine.fauna.hares.all }
    var fish: [Fish] { engine.fauna.shoals.all }

    /// Where some of them are, about.
    func middle(of herd: Int) -> SIMD2<Double> { Self.middle(deer.filter { $0.herd == herd }.map(\.place)) }
    func middle(ofFlock flock: Int) -> SIMD2<Double> { Self.middle(gulls.filter { $0.flock == flock && !$0.isAloft }.map(\.place)) }
    private static func middle(_ all: [SIMD2<Double>]) -> SIMD2<Double> { all.reduce(.zero, +) / Double(max(all.count, 1)) }

    /// They are so far from there, on the side where there is room for it, and look at it.
    func stand(_ away: Double, from spot: SIMD2<Double>) throws {
        let ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1)
        func at(_ way: Double, _ off: Double) -> SIMD2<Double> { spot - SIMD2(sin(way), cos(way)) * off }
        let way = try #require(ways.first { way in
            stride(from: 1.0, through: away, by: 0.5).allSatisfy { off in
                let there = at(way, off)
                return isle.terrain.height(atX: there.x, z: there.y) > isle.terrain.definition.seaLevel + 0.3 && engine.obstacles.isClear(x: there.x, z: there.y, radius: 0.5)
            }
        }, "there is no way there"), place = at(way, away)
        engine.player.place(x: place.x, z: place.y, facing: way, on: isle.terrain)
        engine.write { $0.heading = way }
    }
}

extension DrivesAnIsland {
    @MainActor func wilds(opening framing: Cinema.Framing = .follow, with stock: Stock = Stock(wood: 40, stone: 40), tools: Set<Tool> = Set(Tool.allCases), isShown: Bool = true) throws -> Wilds {
        let terrain = try island(), sound = Recorder(), heard = Heard(), camp = try camp(with: stock, tools: tools)
        let isle = try Isle(makeEngine(terrain, camp: camp, opening: framing, isDressed: true, sound: sound, heard: heard), terrain, forage(on: terrain), isShown: isShown)
        isle.keepTime()
        if isShown { isle.frame() }
        return Wilds(isle: isle, sound: sound, heard: heard, camp: camp)
    }
}
