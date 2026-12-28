import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// An island with somebody on it who can be seen, run frame by frame.
@MainActor final class Isle {
    let engine: IslandEngine, terrain: Terrain, forage: [ForagePoint], harness: Harness
    private let renderer = SCNRenderer(device: nil, options: nil)
    private var time = 1.0
    /// How long a picture is.
    var pace = 1.0 / 30
    /// What time it is, once their day goes by as the pictures do, and not by how long the computer takes for one.
    private(set) var today = Date()
    func keepTime() { engine.wallClock = { [unowned self] in today } }
    var place: SIMD2<Double> { SIMD2(engine.player.worldX, engine.player.worldZ) }
    /// Whether there is something in their hand for everybody to see.
    var isHolding: Bool { engine.player.person?.hands?.thing.map { $0.parent != nil && !$0.isHidden && $0.geometry != nil } == true }
    /// How far each of their hands is from the middle of something, across the ground, and
    /// how high over it.
    func hands(from spot: SIMD2<Double>) -> [(away: Double, above: Double)] {
        guard let person = engine.player.person else { return [] }
        return ["R Finger1", "L Finger1"].compactMap { person.figure.bone($0) }.map { bone in
            let at = person.bones[bone].simdWorldPosition
            return (simd_distance(SIMD2(Double(at.x), Double(at.z)), spot), Double(at.y) - terrain.height(atX: Double(at.x), z: Double(at.z)))
        }
    }
    /// The middle of their palms, the right one first.
    var palms: [SIMD3<Float>] {
        guard let person = engine.player.person else { return [] }
        return ["R Hand", "L Hand"].compactMap { person.figure.bone($0) }.map { person.bones[$0].simdConvertPosition(SIMD3(0.095, 0.02, 0), to: nil) }
    }
    /// How much is left in the fire at home as far as anybody can see.
    var fuel: Double { engine.seen.first?.left ?? 0 }

    /// - Parameter isShown: whether the pictures that nobody sees are over.
    init(_ engine: IslandEngine, _ terrain: Terrain, _ forage: [ForagePoint], isShown: Bool = true) throws {
        (self.engine, self.terrain, self.forage) = (engine, terrain, forage)
        harness = try #require(engine.player.person?.harness)
        if isShown { for _ in 0...IslandEngine.framesUnseen { frame() } }
    }

    func frame() {
        engine.renderer(renderer, updateAtTime: time)
        time += pace
        today += pace
    }

    /// Beside it, that far off, with nothing in between.
    /// - Parameter close: how near to it there may be something, because that is what it is.
    func stand(_ away: Double, from spot: SIMD2<Double>, close: Double = FireKit.radius + 0.5) throws {
        func place(_ way: Double, _ off: Double) -> SIMD2<Double> { spot - SIMD2(sin(way), cos(way)) * off }
        func isOpen(_ way: Double) -> Bool {
            stride(from: close, through: away + 0.2, by: 0.1).allSatisfy { (off: Double) -> Bool in
                let at = place(way, off)
                return engine.obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body)
            }
        }
        let ways: StrideTo<Double> = stride(from: 0, to: 2 * .pi, by: 0.1), way = try #require(ways.first(where: isOpen)), at = place(way, away)
        engine.player.place(x: at.x, z: at.y, facing: way, on: terrain)
        frame()
    }

    /// What there is to see, and what comes after it, for so long.
    func watch<What: Equatable>(_ seconds: Double, _ look: () -> What) -> [What] {
        var seen = [look()]
        for _ in 0..<Int(seconds / pace) {
            frame()
            if look() != seen.last { seen.append(look()) }
        }
        return seen
    }

    /// Frame by frame until that is so.
    /// - Returns: after how many seconds, or `nil` if it never was.
    @discardableResult func wait(_ seconds: Double = 6, until isSo: () -> Bool) -> Double? {
        for i in 1...Int(seconds / pace) {
            frame()
            if isSo() { return Double(i) * pace }
        }
        return nil
    }
}
