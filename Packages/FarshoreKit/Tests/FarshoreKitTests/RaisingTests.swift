import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody puts logs where they belong in a shelter, and takes them out again: see `Plot`.
@MainActor
struct RaisingTests {
    /// How many logs there are in a shelter whose next one is one of those.
    private func before(_ kind: Raising.Kind) -> Int {
        switch kind {
        case .post: return 1
        case .beam: return 2
        case .roof: return 5
        }
    }
    /// Somebody whose hands are about to begin with one of those, there or back.
    private func plot(_ who: Person.Who? = .woman, _ kind: Raising.Kind, isBack: Bool = false, of sizes: [Double] = Yard.sizes, on terrain: Terrain = Ground.flat()) throws -> Plot {
        let plot = try Plot(who, built: before(kind) + (isBack ? 1 : 0), of: sizes, on: terrain)
        if isBack { try plot.take() } else { try plot.lift(from: SIMD2(0.3, 2.0)); try plot.begin() }
        // From the next picture on they have it in their hands.
        plot.go(Plot.frame)
        return plot
    }
    /// Whether they are at it still.
    private func isAtIt(_ plot: Plot, isBack: Bool) -> Bool { isBack ? plot.player.carried != nil && plot.player.shouldered == nil : plot.player.carried != nil }

    /// Whether fingers lie on the bark, or a hand does, that are so far off it: see `CarryingTests`.
    private func lieOnIt(_ tips: [Float]) -> Bool { tips.allSatisfy { $0 > -0.055 && $0 < 0.04 } }

    // MARK: - Their hands

    /// **Their hands are on the bark for as long as it is in them**, and it goes through nothing of them on the way: not their head, not their
    /// chest, and not their arms.
    @Test(arguments: Person.Who.allCases, Raising.Kind.allCases) func theyHaveItInTheirHands(_ who: Person.Who, _ kind: Raising.Kind) throws {
        for (size, isBack) in Yard.sizes.flatMap({ [($0, false), ($0, true)] }) {
            let plot = try plot(who, kind, isBack: isBack, of: [size])
            var n = 0, palms: [Float] = []
            func say(_ what: String) -> Comment { "\(what), \(n) pictures after, with \(size) \(isBack ? "back" : "there")" }
            while isAtIt(plot, isBack: isBack), n < 260 {
                let hands = try #require(plot.player.person?.hands?.log), look = try #require(plot.look)
                for (i, part) in [hands.right, hands.left].enumerated() where n % 5 == 0 && part > 0.999 {
                    let palm = look.bark(look.palms[i]), tips = look.tips[i].map(look.bark)
                    palms.append(palm)
                    #expect(palm > -0.035 && palm < 0.02, say("palm \(i) is \(palm) off it"))
                    #expect(lieOnIt(tips), say("their fingers \(i) are \(tips) off it"))
                }
                if n % 6 == 0 {
                    let near = look.nearest
                    for part in [Yard.Look.Part.head, .body, .legs, .arms] { #expect(near[part]! > -0.055, say("their \(part) is \(near[part]!) off it")) }
                    #expect(near[.hands]! > -0.06, say("their hands are \(near[.hands]!) off it"))
                    for spot in look.palms + look.tips.flatMap({ $0 }) { #expect(plot.off(spot) > -0.03, say("a hand is \(plot.off(spot)) off another one")) }
                }
                plot.go(Plot.frame)
                n += 1
            }
            #expect(palms.count > 12, say("only \(palms.count) times"))
        }
    }

    // MARK: - Where it goes

    /// **It ends exactly where it is a part of it**, on any ground and whichever of its ends was behind them. It is not somewhere else all at once
    /// when that takes over.
    @Test(arguments: Raising.Kind.allCases, 0..<5) func itEndsWhereItBelongs(_ kind: Raising.Kind, ground: Int) throws {
        let grounds = [Ground.flat(), Ground.drawn { x, _ in 40 + 0.15 * x }, Ground.drawn { x, _ in 60 - 0.15 * x }, Ground.drawn { _, z in 40 + 0.15 * z }, Ground.drawn { _, z in 60 - 0.15 * z }]
        let plot = try plot(ground % 2 == 0 ? .woman : .man, kind, of: [Yard.sizes[ground % 3], Yard.sizes[(ground + 1) % 3]], on: grounds[ground]), name = try #require(plot.player.carried), joint = try #require(plot.joint)
        var last = simd_float4x4(1)
        plot.go(5) {
            if let node = plot.node { last = node.simdTransform }
            return plot.player.carried == nil
        }
        let built = try #require(plot.shelters.logs.last)
        #expect(built.name == name && plot.shelters.logs.count == before(kind) + 1)
        func off(_ lie: simd_float4x4) -> Float { [-1, 0, 1].map { x in simd_distance(lie * SIMD4(Float(x), 0, 0, 1), joint.lie * SIMD4(Float(x), 0, 0, 1)) }.max()! }
        #expect(off(built.lie) < 1e-4, "it is \(off(built.lie)) m from where it belongs")
        #expect(off(last) < 0.02, "it was \(off(last)) m from there just before")
        #expect(plot.player.shouldered == nil && plot.logs[name] == nil)
    }

    /// **It is heavy**, and nowhere somewhere else all at once, or turned round: not on the way there, not on the way back, and not when they have
    /// it on their shoulder again.
    @Test(arguments: Person.Who.allCases, Raising.Kind.allCases) func itNeverJumps(_ who: Person.Who, _ kind: Raising.Kind) throws {
        for isBack in [false, true] {
            let plot = try plot(who, kind, isBack: isBack), node = try #require(plot.node), start = node.simdTransform
            if isBack, let joint = plot.joint { #expect(simd_distance(start.columns.3, joint.lie.columns.3) < 0.01, "it is \(simd_distance(start.columns.3, joint.lie.columns.3)) m from where it was") }
            var before = start, most: (speed: Float, turn: Float) = (0, 0), way: Float = 0
            plot.go(isBack ? 5 : 3.2) {
                let now = node.simdWorldTransform, turn = simd_dot(simd_normalize(simd_make_float3(now.columns.0)), simd_normalize(simd_make_float3(before.columns.0)))
                let round = simd_dot(simd_normalize(simd_make_float3(now.columns.1)), simd_normalize(simd_make_float3(before.columns.1)))
                most = (max(most.speed, simd_distance(now.columns.3, before.columns.3) / Float(Plot.frame)), max(most.turn, acos(min(max(min(turn, round), -1), 1)) / Float(Plot.frame)))
                way += simd_distance(now.columns.3, before.columns.3)
                before = now
                return false
            }
            // They ram a post down.
            #expect(most.speed < (kind == .post && !isBack ? 5.5 : 3.2), "\(most.speed) m/s, \(isBack ? "back" : "there")")
            #expect(most.turn < 6, "\(most.turn) round, \(isBack ? "back" : "there")")
            #expect(way > 0.4 && (plot.player.shouldered != nil) == isBack)
        }
    }

    // MARK: - What it hits

    /// **It is heard when it hits something, and only then**: a post goes deeper into the ground with every thrust, the beam comes down on two of
    /// those, and one of the roof first touches the beam and then the ground. What they take out comes off that again.
    @Test(arguments: Raising.Kind.allCases) func itIsHeardWhenItHits(_ kind: Raising.Kind) throws {
        let plot = try plot(.man, kind), joint = try #require(plot.joint), name = try #require(plot.player.carried), load = try #require(plot.logs[name]).load
        var heard: [Raising.Hit] = [], lows: [Float] = [], offs: [Float] = [], low = Float.infinity
        plot.go(5) {
            guard let node = plot.node else { return true }
            low = min(low, [-load.half, load.half].map { (node.simdTransform * SIMD4(load.at($0).at, 1)).y }.min()!)
            for case .hits(let hit) in plot.events.dropFirst(heard.count).map(\.what) {
                heard.append(hit)
                lows.append(low)
                offs.append(simd_distance(node.simdTransform.columns.3, joint.lie.columns.3))
            }
            return false
        }
        switch kind {
        case .post:
            #expect(heard == [.ground, .ground, .ground] && lows[0] < 49.9 && lows[1] < lows[0] - 0.05 && lows[2] < lows[1] - 0.05 && offs[2] < 0.02, "\(heard), \(lows), \(offs)")
        case .beam: #expect(heard == [.wood] && offs[0] < 0.02, "\(heard), \(offs)")
        case .roof: #expect(heard == [.wood, .ground] && offs[0] > 0.5 && offs[1] < 0.02, "\(heard), \(offs)")
        }
        let back = try self.plot(.man, kind, isBack: true)
        back.go(5) { back.player.shouldered != nil }
        #expect(back.events.map(\.what) == (kind == .post ? [.hits(.ground), .hits(.ground)] : [.hits(.wood)]), "\(back.events)")
    }

    // MARK: - How they get there

    /// **They walk round it to its open side**, and stand in front of where the log goes, looking that way. Whatever there is of it already is in
    /// their way.
    @Test(arguments: Raising.Kind.allCases, [SIMD2(0.0, -2.6), SIMD2(2.6, -0.4), SIMD2(-2.6, -0.8), SIMD2(0.9, 0.9), SIMD2(-0.4, 4.6)]) func theyGoRoundIt(_ kind: Raising.Kind, from spot: SIMD2<Double>) throws {
        let plot = try Plot(.woman, built: before(kind))
        try plot.lift()
        if spot.y < 0 { try plot.carry(to: SIMD2(spot.x < 0 ? -2.7 : 2.7, 0.8)) }
        try plot.carry(to: spot)
        plot.build()
        plot.go(14) { plot.player.getsRid != nil }
        guard case .builds(let site)? = plot.player.getsRid else { Issue.record("they do not get there: \(plot.own)"); return }
        let joint = try #require(plot.woodcutting.joint(for: plot.player, in: site.shelter, at: site.place)), stand = Shelter.stand(for: joint.part)
        #expect(simd_distance(plot.own, stand) < 0.13, "they stand at \(plot.own) and not at \(stand)")
        #expect(plot.sight.y < -0.98, "they look \(plot.sight)")
    }

    /// **What they have just put there they can take out again**, from right where they are.
    @Test(arguments: Raising.Kind.allCases) func whatTheyHaveJustPutThereComesOutAgain(_ kind: Raising.Kind) throws {
        let plot = try plot(.woman, kind), name = try #require(plot.player.carried), before = plot.shelters.logs.count
        plot.go(6) { plot.player.carried == nil && !plot.player.isHauling }
        try #require(plot.shelters.logs.count == before + 1)
        plot.woodcutting.take(from: plot.id, by: plot.player, among: plot.obstacles)
        var nearest = plot.own.y
        plot.go(4) {
            nearest = min(nearest, plot.own.y)
            return plot.player.carried != nil
        }
        #expect(plot.player.carried == name && plot.shelters.logs.count == before, "they are at \(plot.own)")
        #expect(nearest > 0.35, "they went into it, as far as \(nearest)")
    }

    /// Whoever walks off on the way there has it still. And who was to take one out has not touched it.
    @Test func whoWalksOffKeepsIt() throws {
        let plot = try Plot(built: 5)
        try plot.lift(from: SIMD2(0, 4.5))
        plot.build()
        plot.go(1.2)
        #expect(!plot.player.errands.isEmpty)
        plot.go(1.5, input: SIMD2(0, 1), heading: plot.player.facing + .pi)
        #expect(plot.player.errands.isEmpty && plot.player.shouldered != nil && plot.shelters.logs.count == 5)

        let other = try Plot(built: 5, from: SIMD2(0, 2.4))
        other.woodcutting.take(from: other.id, by: other.player, among: other.obstacles)
        other.go(0.5)
        #expect(!other.player.errands.isEmpty)
        other.go(1.5, input: SIMD2(0, 1), heading: other.player.facing + .pi)
        #expect(other.player.errands.isEmpty && other.player.carried == nil && !other.player.isHauling && other.shelters.logs.count == 5)
    }

    /// And if there is no way to get there they keep it, and are not at it for ever.
    @Test func whoCannotGetThereKeepsIt() throws {
        let plot = try Plot(built: 5)
        try plot.lift(from: SIMD2(0, 3.4))
        for x in stride(from: -3.0, through: 3, by: 0.4) {
            let at = plot.bare.spot(x, 1.9)
            plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.3))
        }
        plot.build()
        plot.go(12) { plot.player.getsRid != nil }
        #expect(plot.player.getsRid == nil && plot.player.errands.isEmpty && plot.player.shouldered != nil)
    }

    /// As long as it is in both of their hands they stay where they are, however hard somebody pushes.
    @Test(arguments: Raising.Kind.allCases) func theyStayThereForIt(_ kind: Raising.Kind) throws {
        for isBack in [false, true] {
            let plot = try plot(.woman, kind, isBack: isBack), at = plot.own
            plot.go(4, input: SIMD2(0, 1), heading: plot.player.facing + .pi) { !isAtIt(plot, isBack: isBack) }
            #expect(simd_distance(plot.own, at) < 0.1, "\(isBack): they are \(simd_distance(plot.own, at)) m from there")
            #expect((plot.player.shouldered != nil) == isBack && plot.shelters.logs.count == before(kind) + (isBack ? 0 : 1))
        }
    }

    /// With nobody to be seen it is all the same.
    @Test(arguments: Raising.Kind.allCases) func withNobodyThereItIsAllTheSame(_ kind: Raising.Kind) throws {
        let plot = try plot(nil, kind)
        plot.go(5) { plot.player.carried == nil }
        #expect(plot.shelters.logs.count == before(kind) + 1 && plot.player.errands.isEmpty)
        let back = try self.plot(nil, kind, isBack: true)
        back.go(5) { back.player.shouldered != nil }
        #expect(back.player.shouldered != nil && back.shelters.logs.count == before(kind))
    }

    // MARK: - What is in the way

    /// **What is there is in the way**, but nobody gets stuck in it: only once they have stepped back from there. And what is taken out is not.
    @Test func whatIsThereIsInTheWay() throws {
        let plot = try plot(.woman, .post), joint = try #require(plot.joint), at = SIMD2(Double(joint.lie.columns.3.x), Double(joint.lie.columns.3.z)), room = Obstacles.body
        plot.go(5) { plot.player.carried == nil && !plot.player.isHauling }
        #expect(plot.shelters.logs.count == 2 && plot.obstacles.isClear(x: plot.player.worldX, z: plot.player.worldZ, radius: room - 0.02), "they are in it")
        plot.go(1.2, input: SIMD2(0, 1), heading: plot.player.facing + .pi)
        #expect(!plot.obstacles.isClear(x: at.x, z: at.y, radius: 0.05), "they can walk through a post")

        let back = try self.plot(.woman, .post, isBack: true), spot = try #require(back.joint).lie.columns.3
        back.go(5) { back.player.shouldered != nil }
        #expect(back.obstacles.isClear(x: Double(spot.x), z: Double(spot.z), radius: 0.05), "there is something where the post was")
    }

    /// One out of its last log is none any more.
    @Test func withItsLastLogItIsGone() throws {
        let plot = try Plot(built: 1)
        #expect(plot.shelters.all.map(\.id) == [plot.id])
        try plot.take()
        plot.go(5) { plot.player.shouldered != nil }
        #expect(plot.player.carried == plot.names[0] && plot.shelters.all.isEmpty && plot.shelters.last(of: plot.id) == nil)
    }
}
