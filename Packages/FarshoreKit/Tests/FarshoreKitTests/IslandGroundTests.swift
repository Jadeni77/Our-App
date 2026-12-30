import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What somebody does to the ground is so for all of the island.
///
/// How the ground is kept is in `EarthworkTests`, and how it is drawn in `DugGroundTests` and `DugLookTests`.
@MainActor
@Suite(.fewAtATime)
struct IslandGroundTests: DrivesAnIsland {
    /// Every ground that is kept anywhere in something, by the way that leads there from it. What a closure has caught nobody sees from outside.
    private func grounds(in whole: AnyObject) -> [(where: String, terrain: Terrain)] {
        var found: [(where: String, terrain: Terrain)] = [], seen: Set<ObjectIdentifier> = [], next: [(way: String, thing: Any)] = [("", whole)]
        while let (way, thing) = next.popLast() {
            if let terrain = thing as? Terrain { found.append((way, terrain)); continue }
            // Long lists of numbers, which is what shapes and pictures are.
            if thing is String || thing is Data || thing is any Numeric || thing is any SIMD { continue }
            let mirror = Mirror(reflecting: thing)
            if mirror.displayStyle == .class {
                guard seen.insert(ObjectIdentifier(thing as AnyObject)).inserted else { continue }
            }
            if mirror.displayStyle == .collection, let first = mirror.children.first?.value, first is any Numeric || first is any SIMD { continue }
            var kind: Mirror? = mirror
            while let known = kind {
                for (n, child) in known.children.enumerated() { next.append(("\(way).\(child.label ?? "\(n)")", child.value)) }
                kind = known.superclassMirror
            }
            if let node = thing as? SCNNode { next += node.childNodes.map { ("\(way)/\(type(of: $0))", $0) } }
        }
        return found
    }

    /// **Nobody keeps the ground as it was.** Whoever is forgotten puts a log onto ground that is not there any more, or lets an animal walk over a hole.
    @Test func everybodyIsGivenTheNewGround() throws {
        let site = try site(built: 4, lying: 2, sound: Recorder()), engine = site.engine
        try site.lift(4)
        try site.walk(to: 5, 3)
        site.isle.wait(1) { false }
        let before = grounds(in: engine)
        #expect(before.count > 12, "\(before.map(\.where))")
        #expect(before.allSatisfy { $0.terrain.earth == Earthwork() })

        var earth = Earthwork()
        earth[Int(site.place.x * 4) + 24, Int(site.place.z * 4) + 24] = -0.3
        engine.reshape(to: earth)
        let after = grounds(in: engine), forgotten = after.filter { $0.terrain.earth != earth }.map(\.where)
        #expect(forgotten.isEmpty, "\(forgotten)")
        #expect(after.count >= before.count - 1)
    }
}
