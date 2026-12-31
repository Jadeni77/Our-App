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
                    for spot in look.palms + look.tips.flatMap({ $0 }) { #expect(plot.off(spot) > -0.035, say("a hand is \(plot.off(spot)) off another one")) }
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
        // A post is still on its way down then.
        #expect(off(last) < (kind == .post ? 0.02 : 0.004), "it was \(off(last)) m from there just before")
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
    /// those, and one of the roof first touches the beam and then the ground. What they take out comes off that again. There is dust where the
    /// ground is hit.
    @Test(arguments: Raising.Kind.allCases) func itIsHeardWhenItHits(_ kind: Raising.Kind) throws {
        let plot = try plot(.man, kind), joint = try #require(plot.joint), name = try #require(plot.player.carried), load = try #require(plot.logs[name]).load
        let dust = try #require(plot.woodcutting.nodes.childNodes.first { $0 is Dust })
        var heard: [Raising.Hit] = [], lows: [Float] = [], offs: [Float] = [], low = Float.infinity, puffs: [SIMD3<Float>] = []
        plot.go(5) {
            for puff in dust.childNodes where puff.opacity > 0.01 { puffs.append(puff.simdWorldPosition) }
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
        let ends = [load.half, -load.half].map { joint.lie * SIMD4(load.at($0).at, 1) }, deep = ends[0].y < ends[1].y ? ends[0] : ends[1], foot = SIMD2(deep.x, deep.z)
        #expect(puffs.isEmpty == (kind == .beam) && puffs.allSatisfy { simd_distance(SIMD2($0.x, $0.z), foot) < 0.6 }, "\(puffs.count), \(puffs.first ?? .zero), and it is at \(foot)")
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

    /// **From wherever in front of it they come they get to where they want to be**, and nobody stands next to that for ever. The ends of the logs that
    /// are there stick out in front of the beam, and they have to go past them.
    @Test(arguments: [[1.55, 1.97, 2.45], [2.45, 1.55, 1.97], [1.6, 2.1, 1.7], [2.2, 2.0, 1.5]]) func theyGetThereFromAnywhereInFrontOfIt(sizes: [Double]) throws {
        for built in [4, 6] {
            let plot = try Plot(built: built, of: sizes)
            try plot.lift()
            for spot in [SIMD2(-1.5, 2.0), SIMD2(-0.2, 1.2), SIMD2(1.4, 1.7), SIMD2(0.7, 1.0)] {
                try plot.carry(to: spot)
                plot.build()
                plot.go(8) { plot.player.getsRid != nil || plot.player.errands.isEmpty }
                try #require(plot.player.getsRid != nil, "from \(spot) to the next one of \(built) logs: they are at \(plot.own), \(plot.player.errands.count)")
                #expect(plot.sight.y < -0.98)
                plot.player.keepLog()
            }
        }
    }

    /// **What they carry goes past what stands there, and not through it.** The log on their shoulder is as long as all of it is wide, and for whoever
    /// turns round right in front of it that sweeps through a post.
    @Test(arguments: [(4, [1.55, 1.97, 2.45]), (5, [2.2, 2.0, 1.5]), (6, [2.45, 1.55, 1.97])]) func whatTheyCarryGoesPastWhatIsThere(built: Int, sizes: [Double]) throws {
        for spot in [SIMD2(-1.5, 2.0), SIMD2(-0.2, 1.2), SIMD2(1.4, 1.7), SIMD2(0.7, 1.0), SIMD2(1.8, 0.9), SIMD2(-1.8, 0.9)] {
            let plot = try Plot(built: built, of: sizes)
            try plot.lift(from: spot)
            plot.build()
            var deepest: Float = 0
            plot.go(9) {
                guard plot.player.getsRid == nil else { return true }
                for piece in plot.look?.line ?? [] { deepest = max(deepest, piece.thick - plot.off(piece.at)) }
                return false
            }
            try #require(plot.player.getsRid != nil, "from \(spot) they do not get there")
            // Two logs lie in each other by that much for a tenth of a second, and nobody sees it.
            try #require(deepest < 0.08, "from \(spot) it goes \(deepest) m into it")
        }
    }

    /// Without one they look where they go, and only for the last step at what they are going to do: nobody walks along a shelter sideways.
    @Test(arguments: [SIMD2(-1.6, 1.2), SIMD2(1.7, 0.9), SIMD2(1.8, 0.5), SIMD2(-1.9, 0.5)]) func theyLookWhereTheyGo(from spot: SIMD2<Double>) throws {
        let plot = try Plot(built: 5)
        try plot.stand(at: spot)
        plot.woodcutting.take(from: plot.id, by: plot.player, among: plot.obstacles)
        var last = plot.own, sideways = 0.0
        plot.go(8) {
            let way = plot.own - last, far = simd_length(way)
            last = plot.own
            if far > 1e-6, simd_dot(way / far, plot.sight) < 0.7 { sideways += far }
            return plot.player.carried != nil
        }
        #expect(plot.player.carried != nil && sideways < 0.22, "\(sideways) m")
    }

    /// A fire may burn right in front of it, as near as the rules let somebody make one. They go round that, and past it.
    @Test(arguments: [ShelterRules.toAFire + 0.02, 2.0, 2.3]) func aFireInFrontOfItIsNotInTheirWay(far: Double) throws {
        for built in [1, 4] {
            let plot = try Plot(built: built, from: SIMD2(2.8, 2.2), next: SIMD2(2.9, 3.3)), fire = plot.bare.spot(0, far)
            #expect(ShelterRules.hasRoom(fireAt: fire, beside: [plot.bare]))
            plot.obstacles.fires = [Obstacle(x: fire.x, z: fire.y, radius: FireKit.radius, top: 0.3)]
            try plot.lift()
            for spot in [SIMD2(1.6, 1.2), SIMD2(2.2, 2.4), SIMD2(1.0, 3.6), SIMD2(-1.0, 3.6), SIMD2(-2.2, 2.4), SIMD2(-1.6, 1.2)] {
                try plot.carry(to: spot)
                plot.build()
                plot.go(9) { plot.player.getsRid != nil || plot.player.errands.isEmpty }
                try #require(plot.player.getsRid != nil, "from \(spot) to the next one of \(built) logs: they are at \(plot.own), \(plot.player.errands.count)")
                plot.player.keepLog()
            }
        }
    }

    /// **Where nobody can walk they do not go round it**: over the edge of a cliff, or through a tree at one end of it.
    @Test(arguments: [(1.0, false), (-1, false), (1, true)]) func theyGoRoundTheEndWhereSomebodyCanWalk(side: Double, isCliff: Bool) throws {
        let it = Shelter(id: UUID(), place: Shelter.Place(x: 32, z: 32, yaw: 0.6), logs: []), tree = it.spot(1.6 * side, -0.5)
        // The ground is a grid of a metre, and it falls away up to that far before the edge.
        let edge = Ground.drawn { x, z in
            let own = it.own(SIMD2(x, z))
            return own.x * side > 1.9 && own.y < -1.2 ? 30 : 45
        }
        let plot = try Plot(built: 4, from: SIMD2(-side * 0.4, 2.2), next: SIMD2(-side * 0.6, 3.3), among: isCliff ? [] : [Obstacle(x: tree.x, z: tree.y, radius: 0.35)], on: isCliff ? edge : Ground.flat())
        try plot.lift()
        // Behind it. The way round that end would be the shorter one.
        for spot in [SIMD2(-side * 2.6, 0.8), SIMD2(-side * 2.6, -2.2), side > 0 ? SIMD2(0.2, -2.2) : SIMD2(-1.7, -1.9)] { try plot.carry(to: spot) }
        plot.build()
        let way = try #require(plot.player.errands.first?.haul?.site).way.map(plot.bare.own)
        #expect(way.count == 4 && way[0].x * side < -1 && way[1].x * side < -1, "\(way)")
        plot.go(14) { plot.player.getsRid != nil || plot.player.errands.isEmpty }
        #expect(plot.player.getsRid != nil, "they are at \(plot.own)")
    }

    /// **A little off will do.** The end of a log can be right where they want to stand, and then they put the next one there from beside it. They look at
    /// where it goes, and their hands are not quite as well on it as they are otherwise.
    @Test(arguments: Person.Who.allCases, [SIMD2(0.0, -0.1), SIMD2(0.12, 0.06), SIMD2(-0.12, 0.06)]) func aLittleOffWillDo(_ who: Person.Who, _ way: SIMD2<Double>) throws {
        let plot = try Plot(who, built: 4)
        try plot.lift(from: SIMD2(0.3, 2.0))
        let log = try #require(plot.logs.carried), stand = Shelter.stand(for: plot.shelters.all[0].part(for: log.length)), at = plot.bare.spot(stand.x + way.x, stand.y + way.y)
        // As wide as it takes for them to be so far off it, and as low as a log is that lies there.
        plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.24 + simd_length(way) - Obstacles.body, top: 0.3))
        try plot.begin()
        let off = simd_distance(plot.own, stand)
        #expect(off > 0.21 && off < 0.3 && plot.sight.y < -0.85, "they are \(off) m from there, and look to \(plot.sight)")
        var palms: [Float] = []
        for n in 0..<260 where plot.player.carried != nil {
            plot.go(Plot.frame)
            guard n % 5 == 0, let hands = plot.player.person?.hands?.log, let look = plot.look else { continue }
            for (i, part) in [hands.right, hands.left].enumerated() where part > 0.999 { palms.append(look.bark(look.palms[i])) }
        }
        #expect(plot.shelters.logs.count == 5 && palms.count > 12)
        #expect(palms.allSatisfy { $0 > -0.07 && $0 < 0.02 }, "\(palms.min()!) to \(palms.max()!)")
    }

    /// And so does whoever is right up against it, with nothing on their shoulder. They step back for it, and do not turn their back to it.
    @Test(arguments: [1, 5, 7]) func fromRightAtItTheyGetToTheLastOne(built: Int) throws {
        let plot = try Plot(built: built)
        for x in stride(from: -0.8, through: 0.8, by: 0.2) {
            try plot.stand(at: SIMD2(x, 1.4), facing: SIMD2(x, 0))
            plot.go(1, input: SIMD2(0, 1))
            plot.go(0.5)
            let from = plot.own
            plot.woodcutting.take(from: plot.id, by: plot.player, among: plot.obstacles)
            var most = -1.0
            plot.go(5) {
                most = max(most, plot.sight.y)
                return plot.player.carried != nil || plot.player.errands.isEmpty
            }
            try #require(plot.player.carried != nil, "from \(from) to the last one of \(built) logs: they are at \(plot.own), \(plot.player.errands.count)")
            if from.y > 0 { #expect(most < 0.5, "from \(from) to the last one of \(built) logs they turn round to \(most)") }
        }
    }

    /// **As long as it has only half a roof somebody can walk into it from behind.** They come out again where there is none yet, and go round it.
    /// They do not walk against the beam until they give up.
    @Test(arguments: [3, 4, 5, 6]) func whoeverIsInItComesOutBehindIt(built: Int) throws {
        let plot = try Plot(built: built)
        try plot.lift()
        for x in [-0.6, -0.35] {
            for spot in [SIMD2(-2.6, 0.8), SIMD2(-2.6, -1.9), SIMD2(x, -1.9)] { try plot.carry(to: spot) }
            // Up to the beam, from behind.
            plot.go(1.6, input: SIMD2(0, 1), heading: plot.place.yaw)
            plot.go(0.6)
            let from = plot.own
            try #require(from.y > -0.6 && from.y < 0, "they are not in it: \(from)")
            plot.build()
            plot.go(12) { plot.player.getsRid != nil || plot.player.errands.isEmpty }
            try #require(plot.player.getsRid != nil, "from \(from) to the next one of \(built) logs: they are at \(plot.own), \(plot.player.errands.count)")
            plot.player.keepLog()
        }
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

    /// The upper end of a log of the roof comes out over the beam, and they stand right under it when they have put it there. It is not in their way before
    /// they are out of it, and then it is.
    @Test(arguments: [3, 4, 6], [[2.45], [2.45, 1.55], [2.0]]) func nobodyStandsInWhatTheyHaveJustPutThere(built: Int, sizes: [Double]) throws {
        let plot = try Plot(built: built, of: sizes)
        try plot.lift()
        try plot.begin()
        plot.go(6) { plot.player.carried == nil && !plot.player.isHauling }
        let log = try #require(plot.shelters.logs.last), part = try #require(plot.joint).part, all = Carpentry(plot.place, on: plot.terrain).pieces(of: part, log.load, lying: log.lie)
        #expect(plot.shelters.logs.count == built + 1)
        #expect(plot.obstacles.isClear(x: plot.player.worldX, z: plot.player.worldZ, radius: Obstacles.body - 0.001), "they are in it, at \(plot.own)")
        plot.go(1.5, input: SIMD2(0, 1), heading: plot.place.yaw)
        #expect(all.count > 3 && all.allSatisfy { !plot.obstacles.isClear(x: $0.x, z: $0.z, radius: 0.01) }, "there is a hole in it")
    }

    /// They have put the next one there from nearer than they usually do, because something is in the way, and stand in it now.
    /// - Returns: what is solid about it.
    private func putNear(_ plot: Plot, aside: Double) throws -> [Obstacle] {
        try plot.lift(from: SIMD2(0.3, 2))
        let log = try #require(plot.logs.carried), part = (plot.shelters.all.first ?? plot.bare).part(for: log.length), stand = Shelter.stand(for: part)
        let at = plot.bare.spot(stand.x + aside, stand.y + 0.06)
        plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.24 + hypot(aside, 0.06) - Obstacles.body, top: 0.3))
        try plot.begin()
        plot.go(6) { plot.player.carried == nil && !plot.player.isHauling }
        let put = try #require(plot.shelters.logs.last), all = Carpentry(plot.place, on: plot.terrain).pieces(of: part, put.load, lying: put.lie)
        let room = all.map { hypot($0.x - plot.player.worldX, $0.z - plot.player.worldZ) - $0.radius - Obstacles.body }.min() ?? 1
        try #require(room < -0.05, "they stand \(room) m from it")
        return all
    }

    /// **Whoever had to stand nearer because something is in the way stands in what they have just put there.** It holds nobody until they have stepped
    /// out of it, and from then on it does.
    @Test(arguments: [0, 1], [0.12, -0.12]) func whoeverStandsInItIsNotHeldByIt(built: Int, aside: Double) throws {
        let plot = try Plot(built: built), all = try putNear(plot, aside: aside)
        let here = SIMD2(plot.player.worldX, plot.player.worldZ), from = plot.own
        #expect(plot.obstacles.isClear(x: here.x, z: here.y, radius: Obstacles.body - 0.001), "it holds them, at \(from)")
        plot.go(0.6)
        #expect(simd_distance(plot.own, from) < 0.01, "it has moved them from \(from) to \(plot.own)")
        plot.go(1.5, input: SIMD2(0, 1), heading: plot.place.yaw)
        #expect(plot.own.y > from.y + 0.8, "they are still at \(plot.own)")
        #expect(!all.isEmpty && all.allSatisfy { !plot.obstacles.isClear(x: $0.x, z: $0.z, radius: 0.01) }, "there is a hole in it")
    }

    /// When they are somewhere else at once, because it is another day, it is as solid as all the rest.
    @Test func onAnotherDayAllOfItIsSolid() throws {
        let plot = try Plot(built: 0), all = try putNear(plot, aside: 0.12)
        #expect(!all.isEmpty && all.allSatisfy { plot.obstacles.isClear(x: $0.x, z: $0.z, radius: 0.01) })
        plot.woodcutting.settle(among: &plot.obstacles)
        #expect(all.allSatisfy { !plot.obstacles.isClear(x: $0.x, z: $0.z, radius: 0.01) }, "there is a hole in it")
    }

    /// And if they take it out again before they have moved, there is nothing there that anybody could walk into.
    @Test(arguments: [0, 1], [0.12, -0.12]) func whatIsOutAgainIsInNobodysWay(built: Int, aside: Double) throws {
        let plot = try Plot(built: built), all = try putNear(plot, aside: aside), last = try #require(plot.shelters.logs.last)
        #expect(plot.shelters.take(last.name, among: &plot.obstacles) != nil && plot.shelters.logs.count == built)
        plot.go(1.5, input: SIMD2(0, 1), heading: plot.place.yaw)
        #expect(!all.isEmpty && all.allSatisfy { plot.obstacles.isClear(x: $0.x, z: $0.z, radius: 0.01) }, "something is still there")
    }

    /// **Nobody puts a log down in one**, not even whoever passes out in there. The rest of the roof goes there, and then nobody gets at it.
    @Test func noLogIsPutDownInIt() throws {
        let plot = try Plot(built: 4)
        try plot.lift()
        for spot in [SIMD2(-2.6, 0.8), SIMD2(-2.6, -1.9), SIMD2(-0.5, -1.9)] { try plot.carry(to: spot) }
        var places = 0
        for far in [0.5, 1.6] {
            plot.go(far, input: SIMD2(0, 1), heading: plot.place.yaw)
            plot.go(0.6)
            for turned in stride(from: 0.0, to: 6.2, by: 0.5) {
                guard let place = plot.woodcutting.room(for: plot.player, turned: turned, among: plot.obstacles, clearOf: []), let log = plot.logs.carried?.lying else { continue }
                places += 1
                let there = LyingLog(name: log.name, place: place, long: log.long, thick: log.thick)
                let off = stride(from: -0.5, through: 0.5, by: 0.05).map { t in
                    let at = there.middle + there.along * (log.long * t)
                    return simd_distance(plot.bare.nearest(to: at), at)
                }.min()!
                #expect(off > log.thick - 0.01, "\(off) m from it, turned by \(turned), and they are at \(plot.own)")
            }
        }
        #expect(plot.own.y > -0.6 && places > 5, "they are at \(plot.own), \(places)")
    }

    /// **And the way into it stays free.** Somebody comes to one that is done with a log that is left over, puts that down and wants to sleep: with it right in
    /// front they would not get in, or not out again. Only whoever has no room for it anywhere else puts it there.
    @Test func noLogIsPutDownInFrontOfIt() throws {
        var found: Plot?
        for built in 7..<13 where found?.shelters.all.first?.isDone != true { found = try Plot(built: built) }
        let plot = try #require(found)
        try plot.lift()
        var places = 0
        for spot in [SIMD2(0, 2.6), SIMD2(0, 1.9), SIMD2(-0.8, 1.6), SIMD2(0.9, 1.4), SIMD2(0, 1.2)] {
            try plot.carry(to: spot)
            for turned in stride(from: 0.0, to: 6.2, by: 0.5) {
                let place = try #require(plot.woodcutting.room(for: plot.player, turned: turned, among: plot.obstacles, clearOf: []), "nowhere from \(spot)"), log = try #require(plot.logs.carried?.lying)
                places += 1
                let there = LyingLog(name: log.name, place: place, long: log.long, thick: log.thick)
                for t in stride(from: -0.5, through: 0.5, by: 0.05) {
                    let own = plot.bare.own(there.middle + there.along * (log.long * t))
                    try #require(own.y > Shelter.before + log.thick || abs(own.x) > Shelter.half + log.thick || own.y < 0, "it lies at \(own), put down from \(spot), turned by \(turned)")
                }
            }
        }
        #expect(places == 65)

        // With a tree on either side and one behind them there is nowhere else.
        try plot.carry(to: SIMD2(0, 1.3))
        for x in stride(from: -2.4, through: 2.4, by: 0.4) { let at = plot.bare.spot(x, 2.3); plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.25)) }
        for side in [-1.5, 1.5] { for z in [0.4, 1.1, 1.8] { let at = plot.bare.spot(side, z); plot.obstacles.add(Obstacle(x: at.x, z: at.y, radius: 0.25)) } }
        #expect(plot.woodcutting.room(for: plot.player, among: plot.obstacles, clearOf: []) != nil)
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
