import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Where logs would go is to be seen before they are there.
@MainActor
struct OutlinesTests {
    private func off(_ one: simd_float4x4, _ other: simd_float4x4) -> Float { [-1, 0, 1].map { x in simd_distance(one * SIMD4(Float(x), 0, 0, 1), other * SIMD4(Float(x), 0, 0, 1)) }.max()! }

    // MARK: - What is to be seen

    /// **A whole shelter is there before its first log**, one after the other, as long as somebody holds the button. It is as big as one out of
    /// logs like that would be, and its first post is where they put it then.
    @Test func aWholeOneIsThereBeforeItsFirstLog() throws {
        let plot = try Plot(built: 0)
        try plot.lift(from: SIMD2(0, 1.9))
        let offer = Offer(tap: .putDown, hold: .buildShelter), log = try #require(plot.logs.carried)
        #expect(plot.woodcutting.outlines(offer, for: plot.player, isHolding: false, at: plot.place).isEmpty, "nobody has asked for that")
        #expect(plot.woodcutting.outlines(offer, for: plot.player, isHolding: true, at: nil).isEmpty, "there is no room for it")
        var seen: [Outlines.Outline] = [], counts: [Int] = []
        for _ in 0..<16 {
            seen = plot.woodcutting.outlines(offer, for: plot.player, isHolding: true, at: plot.place)
            counts.append(seen.count)
        }
        var shelter = plot.bare
        while !shelter.isDone { shelter.logs.append(log.length) }
        #expect(seen.count == shelter.logs.count && seen.count > 6 && counts == (1...16).map { min($0, seen.count) }, "\(counts)")
        #expect(seen.map(\.of) == (0..<seen.count).map { .new($0) } && seen.allSatisfy { $0.clear == 1 && $0.log.name == log.name })

        // They let go of the button, and walk there with it.
        plot.build()
        plot.go(0.3)
        let first = plot.woodcutting.outlines(.nothing, for: plot.player, isHolding: false, at: nil)
        #expect(first.map(\.of) == [.new(0)])
        try plot.begin()
        let joint = try #require(plot.joint)
        #expect(off(seen[0].lie, joint.lie) < 1e-4 && off(first[0].lie, joint.lie) < 1e-4)
    }

    /// If they turn round meanwhile it is another place, and they begin again there.
    @Test func itGoesWhereTheyLook() throws {
        let plot = try Plot(built: 0)
        try plot.lift()
        let offer = Offer(hold: .buildShelter), other = Shelter.Place(x: plot.place.x + 1, z: plot.place.z, yaw: plot.place.yaw)
        for _ in 0..<12 { _ = plot.woodcutting.outlines(offer, for: plot.player, isHolding: true, at: plot.place) }
        let there = plot.woodcutting.outlines(offer, for: plot.player, isHolding: true, at: other)
        #expect(there.count == 1 && abs(there[0].lie.columns.3.x - Float(plot.bare.spot(0.6, 0).x) - 1) < 0.1)
    }

    /// **The place of the next log is there for whoever has one**: in every shelter that is not done, clear at the one that the button is about, and the
    /// fainter the farther away. It stays until the log is there.
    @Test(arguments: [1, 2, 5]) func thePlaceOfTheNextLogIsThere(built: Int) throws {
        let plot = try Plot(built: built), offer = Offer(tap: .placeLog(plot.id))
        func seen(_ offer: Offer) -> [Outlines.Outline] { plot.woodcutting.outlines(offer, for: plot.player, isHolding: false, at: nil) }
        #expect(seen(.nothing).isEmpty, "they have none")
        try plot.lift(from: SIMD2(0, 2))
        let there = try #require(seen(offer).first), joint = try #require(plot.woodcutting.joint(for: plot.player, in: plot.id, at: plot.place))
        #expect(seen(offer).count == 1 && there.of == .next(plot.id) && there.clear == 1 && off(there.lie, joint.lie) < 1e-4)
        #expect(seen(.nothing).map(\.clear) == [0.5])

        try plot.begin()
        #expect(seen(.nothing).map(\.of) == [.next(plot.id)] && seen(.nothing)[0].clear == 1, "they are at it")
        plot.go(5) { plot.player.carried == nil }
        #expect(plot.shelters.logs.count == built + 1 && seen(.nothing).isEmpty)
    }

    /// It is worked out once, and again for another log and with one more in it.
    @Test func everyLogHasAPlaceOfItsOwn() throws {
        let plot = try Plot(built: 3, of: [1.55, 2.45]), logs = try [3, 4].map { try #require(plot.logs[plot.names[$0]]) }
        func isItsOwn(_ log: Logs.Log) throws -> Bool {
            let shelter = try #require(plot.shelters.all.first)
            let next = try #require(plot.shelters.next(for: log, isThinRight: true, in: shelter)), joint = try #require(plot.shelters.joint(for: log, isThinRight: true, in: plot.id, at: plot.place))
            return off(next.lie, joint.lie) < 1e-4
        }
        #expect(try isItsOwn(logs[0]))
        #expect(try isItsOwn(logs[1]), "it is where the other one would go")
        plot.shelters.add(logs[0], SCNNode(geometry: logs[0].shape), Logs.Built(shelter: plot.id, place: plot.place, isThinUp: true))
        #expect(try plot.shelters.all.map(\.logs.count) == [4] && isItsOwn(logs[1]), "it is where the last one is")
    }

    /// **And on the ground as it is by then**, in one that there is and in one that they could begin there.
    @Test func aPlaceIsOnTheGroundAsItIs() throws {
        let plot = try Plot(built: 1), log = try #require(plot.logs[plot.names[1]]), shelter = try #require(plot.shelters.all.first)
        func next() throws -> SIMD3<Float> { try #require(plot.shelters.next(for: log, isThinRight: true, in: shelter)).on }
        func begun() throws -> SIMD4<Float> { try #require(plot.shelters.plan(at: plot.place, with: log, isThinRight: true).first).columns.3 }
        let post = try next(), first = try begun()
        var terrain = plot.terrain
        for foot in [SIMD2(post.x, post.z), SIMD2(first.x, first.z)] { terrain.dig(SIMD2<Double>(foot), deep: 0.4, flat: 0.5) }
        plot.woodcutting.terrain = terrain
        let down = try [next().y - post.y, begun().y - first.y]
        #expect(down.allSatisfy { abs($0 + 0.4) < 0.01 }, "\(down)")
    }

    @Test func farAwayThereIsLessAndLessOfIt() throws {
        let plot = try Plot(built: 3, from: SIMD2(0, 2.2))
        try plot.lift()
        var clear: [Double] = []
        for away in [6.0, 14, 20, 25] {
            try plot.carry(to: SIMD2(0, away))
            clear.append(plot.woodcutting.outlines(.nothing, for: plot.player, isHolding: false, at: nil).first?.clear ?? 0)
        }
        #expect(clear[0] == 0.5 && zip(clear, clear.dropFirst()).allSatisfy { $0 > $1 } && clear[3] < 0.05, "\(clear)")
    }

    /// One that is done has no room for another.
    @Test func aWholeOneHasNoPlaceForMore() throws {
        var shelter = Shelter(id: UUID(), place: Shelter.Place(x: 0, z: 0, yaw: 0), logs: [])
        let size = try Yard.log(1.97, at: 0, 0).length
        while !shelter.isDone { shelter.logs.append(size) }
        let plot = try Plot(built: shelter.logs.count, of: [1.97])
        #expect(plot.shelters.all.first?.isDone == true)
        try plot.lift()
        #expect(plot.woodcutting.outlines(.nothing, for: plot.player, isHolding: false, at: nil).isEmpty)
    }

    /// **Which one they would take out again is to be seen as well**, from when the button is held until they have it.
    @Test func theOneThatTheyTakeOutIsMeant() throws {
        let plot = try Plot(built: 4), offer = Offer(hold: .takeLog(plot.id)), last = try #require(plot.shelters.last(of: plot.id))
        #expect(plot.woodcutting.outlines(offer, for: plot.player, isHolding: false, at: nil).isEmpty)
        let there = plot.woodcutting.outlines(offer, for: plot.player, isHolding: true, at: nil)
        #expect(there.map(\.of) == [.last(plot.id)] && there[0].log.name == plot.names[3] && off(there[0].lie, last.joint.lie) < 1e-4 && there[0].clear == 1)
        plot.woodcutting.take(from: plot.id, by: plot.player, among: plot.obstacles)
        #expect(plot.woodcutting.outlines(.nothing, for: plot.player, isHolding: false, at: nil).map(\.of) == [.last(plot.id)], "they are on their way")
        plot.go(8) { plot.player.carried != nil }
        #expect(plot.woodcutting.outlines(.nothing, for: plot.player, isHolding: false, at: nil).allSatisfy { $0.of == .next(plot.id) })
    }

    // MARK: - How it comes and goes

    private func outline(_ of: Outlines.Of, _ clear: Double = 1) throws -> Outlines.Outline {
        let log = try Yard.log(1.97, at: 3, 4)
        return Outlines.Outline(of: of, log: log, lie: log.lie, clear: clear)
    }
    private func there(_ outlines: Outlines) -> [SCNNode] { outlines.childNodes.filter { !$0.isHidden } }

    /// They fade in, and out again where they were. Nothing is left of them then.
    @Test func theyFadeInAndOut() throws {
        let outlines = Outlines(), one = try outline(.new(0)), two = try outline(.new(1), 0.5)
        outlines.show([one, two], light: 1, 0.05)
        #expect(there(outlines).count == 2 && there(outlines).allSatisfy { $0.opacity > 0.1 && $0.opacity < 0.5 && !$0.castsShadow }, "\(there(outlines).map(\.opacity))")
        for _ in 0..<60 { outlines.show([one, two], light: 1, 1.0 / 60) }
        #expect(there(outlines).map { ($0.opacity * 10).rounded() }.sorted() == [5, 10] && off(there(outlines)[0].simdTransform, one.lie) < 1e-4)
        outlines.show([two], light: 1, 0.05)
        #expect(there(outlines).count == 2 && there(outlines).map(\.opacity).max()! < 0.8)
        for _ in 0..<60 { outlines.show([two], light: 1, 1.0 / 60) }
        #expect(there(outlines).count == 1)
        outlines.settle()
        #expect(there(outlines).isEmpty)
    }

    /// At night they are as dim as all the rest, and still to be seen.
    @Test func atNightTheyAreDim() throws {
        let outlines = Outlines(), one = try outline(.new(0))
        func bright(_ light: Float) throws -> Float {
            outlines.show([one], light: light, 1)
            return try #require(there(outlines).first?.geometry?.firstMaterial?.value(forKey: "outlineLight") as? NSValue).scnVector4Value.w
        }
        let day = try bright(1), dusk = try bright(0.4), night = try bright(0)
        #expect(day == 1 && dusk < 0.7 && night < 0.35 && night > 0.15, "\(day), \(dusk), \(night)")
    }

    /// It is made of something else than the log is, which stays as it was.
    @Test func theLogIsStillMadeOfWood() throws {
        let outlines = Outlines(), one = try outline(.new(0)), wood = try #require(one.log.shape.firstMaterial)
        outlines.show([one, Outlines.Outline(of: .new(1), log: one.log, lie: one.lie, clear: 1)], light: 1, 0.1)
        let shapes = there(outlines).compactMap(\.geometry)
        #expect(shapes.count == 2 && shapes[0] === shapes[1] && shapes[0] !== one.log.shape && one.log.shape.firstMaterial === wood && shapes[0].firstMaterial !== wood)
        #expect(shapes[0].firstMaterial?.writesToDepthBuffer == false)
    }
}
