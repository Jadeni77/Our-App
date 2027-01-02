import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What there is to be seen of a rack: while somebody puts it up, and while things go into it and come out of it.
///
/// When something leaves a hand is in `RackingTests`, and who is asked for it in `IslandRackTests`.
@MainActor @Suite struct RacksTests {
    /// One that stands on level ground, or on that, and somebody in front of it, or behind it, with their hands somewhere.
    @MainActor private final class Stand {
        static let kit = Handy.island.map { RackKit($0, in: .module) }
        let kit: RackKit, racks: Racks, id = UUID(), place = Rack.Place(x: 20, z: 30, yaw: 0.7)
        var rack: Rack, errand: Errand?
        /// What they have been asked for after that.
        var next: [Errand] = []
        /// The palm of each hand, in the space of the rack.
        var palms = [SIMD3<Float>(0.35, 1.05, 0.5), SIMD3(-0.35, 1.0, 0.5)]
        private(set) var now = 0.0

        init(_ holds: Stock = .none, on ground: Terrain = Ground.flat()) throws {
            kit = try #require(Self.kit)
            racks = Racks(kit, on: ground)
            rack = Rack(id: id, place: place, holds: holds)
        }
        /// One picture. Whoever is at it has got on with it by so much, unless they are still on their way there.
        func show(_ dt: Double = 1.0 / 30, _ all: [Rack]? = nil, isThere: Bool = true) {
            if errand != nil, isThere {
                _ = errand!.go(on: now / errand!.rack!.seconds)
                now += dt
                if now > errand!.rack!.seconds { (errand, now) = (next.isEmpty ? nil : next.removeFirst(), 0) }
            }
            let lie = Racks.lie(of: place, level: RackRules.level(of: place, on: racks.terrain))
            racks.show(all ?? [rack], with: (errand.map { [$0] } ?? []) + next, grips: errand == nil ? [] : palms.map { lie * simd_float4x4(translation: $0) }, dt)
        }
        var node: SCNNode? { racks.childNodes.first { !$0.childNodes.isEmpty } }
        /// What of it can be seen. The stones at its feet come right after the frame, and then what lies there of each kind.
        var seen: [SCNNode] { node?.childNodes.filter { !$0.isHidden && $0.geometry != nil } ?? [] }
        var feet: [SCNNode] { Array(node?.childNodes.dropFirst().prefix(4) ?? []) }
        /// What they have in their right hand and in their left one.
        var hands: [SCNNode] { Array(racks.childNodes.prefix(2)) }
        private var heaps: [SCNNode] { Array(node?.childNodes.dropFirst(1 + 4).prefix(Supply.allCases.count) ?? []) }
        static func triangles(_ shape: SCNGeometry?) -> Int { shape?.elements.map(\.primitiveCount).reduce(0, +) ?? 0 }

        /// How many of each lie there, and how many are on their way.
        var things: (lying: Stock, flying: Stock) {
            var (lying, flying) = (Stock.none, Stock.none)
            for (supply, heap) in zip(Supply.allCases, heaps) where !heap.isHidden { lying[supply] = Self.piles[supply]?[Self.triangles(heap.geometry)] ?? 0 }
            for flight in flights { flying[flight.supply] += 1 }
            return (lying, flying)
        }
        /// Each of those that are on their way, and how far it is from the hand that it comes from, or goes to.
        var flights: [(node: SCNNode, supply: Supply, away: Float)] {
            (node?.childNodes.dropFirst(1 + 4 + Supply.allCases.count) ?? []).filter { !$0.isHidden }.flatMap { node in
                Supply.allCases.filter { node.geometry?.firstMaterial === kit.piece($0, 0)?.shape.firstMaterial }.map { (node, $0, simd_distance(Self.middle(node), palms[Stowing.hand(for: $0)])) }
            }
        }
        /// How many of its stones, its poles, its twigs and its cords are to be seen by themselves, and whether all of it is there in one.
        var parts: (stones: Int, poles: Int, twigs: Int, cords: Int, isWhole: Bool) {
            func count(_ like: SCNGeometry) -> Int { seen.filter { $0.geometry!.firstMaterial === like.firstMaterial && Self.triangles($0.geometry) == Self.triangles(like) }.count }
            return (feet.filter { !$0.isHidden }.count, count(kit.poles[0]), count(kit.twigs[0]), seen.filter { $0.geometry!.firstMaterial === kit.cord }.count, node.map { !$0.childNodes[0].isHidden } ?? false)
        }
        /// Where the middle of something is, in the space of the rack.
        static func middle(_ node: SCNNode) -> SIMD3<Float> {
            let (low, high) = node.boundingBox
            return simd_make_float3(node.simdTransform * SIMD4((SIMD3<Float>(low) + SIMD3<Float>(high)) / 2, 1))
        }
        /// How many of them it is that have so many triangles.
        private static let piles: [Supply: [Int: Int]] = Dictionary(uniqueKeysWithValues: Supply.allCases.map { supply in
            (supply, Dictionary(uniqueKeysWithValues: (1...RackRules.room[supply]).map { (triangles(kit?.geometry(supply, $0)), $0) }))
        })
    }

    private static let few = Stock(wood: 5, stone: 7, meat: 3, fish: 3, root: 4)

    // MARK: - What is in it

    /// **As much is to be seen as there is in it,** and each time something comes in from the other phone it is there at once.
    @Test func whatIsInItIsToBeSeen() throws {
        let stand = try Stand(Self.few)
        for holds in [Self.few, .none, RackRules.room, Stock(wood: 1, stone: 1, meat: 1, fish: 1, root: 1)] {
            stand.rack.holds = holds
            stand.show()
            let there = stand.things
            #expect(there.lying == holds && there.flying == .none, "\(there) of \(holds)")
        }
        // Two phones have put in more than there is room for.
        stand.rack.holds = RackRules.room + RackRules.room
        stand.show()
        #expect(stand.things.lying == RackRules.room)
    }

    /// **By hand it comes one after the other,** and each of them is either there, or on its way, or in the hand that brings it. Each of them goes that way once.
    @Test(arguments: [true, false], [true, false]) func oneAfterTheOther(isIn: Bool, isBehind: Bool) throws {
        let stand = try Stand(Self.few), load = Stock(wood: 4, stone: 3, meat: 3, fish: 2, root: 2), at = stand.rack.spot(0, isBehind ? -1 : 1), before = stand.rack.holds
        stand.show()
        stand.rack.holds = isIn ? before + load : before - load
        let errand = Errand.stowing(load, isIn: isIn, at: stand.rack, from: at)
        guard case .stows(let stowing)? = errand.rack?.what else { return #expect(Bool(false), "they do nothing there") }
        #expect(stowing.isBehind == isBehind)
        stand.errand = errand
        var wrong: [String] = [], flew = Stock.none, ways: [SCNNode: [Float]] = [:]
        while stand.errand != nil {
            let now = stand.now
            stand.show()
            guard stand.errand != nil else { break }
            let there = stand.things, done = stowing.done(at: now)
            for supply in Supply.allCases {
                flew[supply] = max(flew[supply], there.flying[supply])
                let seen = there.lying[supply] + (isIn ? there.flying[supply] : 0), should = before[supply] + (isIn ? done[supply] : -done[supply])
                if seen != should { wrong.append("\(supply) at \(now): \(seen) and not \(should)") }
                // A picture later at the most.
                let landed = stowing.done(at: now - Stowing.fall - 0.04)[supply]
                if isIn, there.lying[supply] < before[supply] + landed { wrong.append("\(supply) at \(now): \(there.lying[supply]) lie there, and \(landed) more have been on their way for long enough") }
            }
            for flight in stand.flights { ways[flight.node, default: []].append(flight.away) }
            for (i, hand) in stand.hands.enumerated() {
                let holds = stowing.inHand(i, at: now).flatMap { stand.kit.handful($0.supply, $0.many) }, off = stand.node.map { simd_distance($0.simdConvertPosition(hand.simdPosition, from: stand.racks), stand.palms[i]) } ?? 1
                if hand.geometry !== holds || off > 0.001 { wrong.append("hand \(i) at \(now): \(off) m from where it is") }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count): \(wrong.prefix(3))")
        #expect(Supply.allCases.allSatisfy { flew[$0] > 1 }, "\(flew)")
        let all = ways.values.filter { $0.count > 2 }, astray = all.filter { ($0.last! > $0.first!) != isIn }
        #expect(all.count > 8 && astray.isEmpty, "\(astray.count) of \(all.count) go the wrong way")
        for _ in 0..<12 { stand.show() }
        #expect(stand.things.lying == stand.rack.holds && stand.seen.count == 1 + 4 + Supply.allCases.filter { stand.rack.holds[$0] > 0 }.count)
    }

    /// Those that were there before stay where they are when one more comes, and by itself each of them lies as it does among the others.
    @Test func whatLiesThereStaysWhereItIs() throws {
        let kit = try #require(Stand.kit)
        func corners(_ shape: SCNGeometry, _ lie: simd_float4x4 = matrix_identity_float4x4, from: Int = 0) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
            let places = shape.sources(for: .vertex).first!.places, part = shape.elements[0], all = part.data.withUnsafeBytes { bytes in (from..<part.data.count / 4).map { Int(bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) } }
            let there = all.map { simd_make_float3(lie * SIMD4(places[$0], 1)) }
            return (there.reduce(there[0], simd_min), there.reduce(there[0], simd_max))
        }
        for supply in Supply.allCases {
            var before = Data()
            for n in 0..<RackRules.room[supply] {
                let all = try #require(kit.geometry(supply, n + 1)), data = all.elements[0].data, piece = try #require(kit.piece(supply, n))
                #expect(all.elements[0].bytesPerIndex == 4 && data.count > before.count && data.prefix(before.count) == before, "\(supply) \(n)")
                let there = corners(all, from: before.count / 4), alone = corners(piece.shape, piece.lie)
                #expect(simd_distance(there.low, alone.low) < 0.002 && simd_distance(there.high, alone.high) < 0.002, "\(supply) \(n): \(there) and \(alone)")
                before = data
            }
        }
    }

    // MARK: - Putting it up

    /// **It goes up piece by piece, as each of them leaves their hands,** and comes down in the same way. Each pole comes out of their hand, or ends up in it, and a cord is there when
    /// all that it goes round is.
    @Test(arguments: [true, false], [true, false]) func pieceByPiece(goesUp: Bool, isBehind: Bool) throws {
        let stand = try Stand(), kit = stand.kit, at = stand.rack.spot(0, isBehind ? -1 : 1)
        func count(_ laid: Double, _ isIt: (Racking.Piece) -> Bool) -> Int { Racking.steps.filter { $0.at <= laid && isIt($0.what) }.count }
        stand.errand = goesUp ? .raising(stand.rack, from: at, for: RackRules.price) : .clearing(stand.rack, from: at, for: Stock(stone: 4))
        stand.show(0, goesUp ? nil : [], isThere: false)
        let begun = stand.parts
        if goesUp { #expect(stand.seen.isEmpty, "nobody has touched it") } else { #expect(begun.isWhole && begun.stones == 4, "nobody has touched it") }
        var wrong: [String] = [], middles: [Int: [SIMD3<Float>]] = [:], most = 0
        while true {
            let laid = goesUp ? stand.now : Racking.seconds - stand.now
            stand.show(1.0 / 30, goesUp ? nil : [])
            guard stand.errand != nil else { break }
            let parts = stand.parts
            guard laid < Racking.seconds else { continue }
            let stones = count(laid) { if case .foot = $0 { true } else { false } }, poles = count(laid) { if case .pole = $0 { true } else { false } }, twigs = count(laid) { if case .twigs = $0 { true } else { false } }
            if parts.stones != stones || parts.poles != poles || parts.isWhole || (twigs == 0) != (parts.twigs == 0) || parts.twigs < twigs { wrong.append("\(parts) at \(laid)") }
            let landed = Set(Racking.steps.filter { $0.at + Racking.fall <= laid + 1e-6 }.compactMap { step -> Int? in if case .pole(let n) = isBehind ? Racking.behind(step.what) : step.what { n } else { nil } })
            if parts.cords != kit.cords.filter({ $0.needs.allSatisfy(landed.contains) }).count { wrong.append("\(parts.cords) cords at \(laid)") }
            for node in stand.seen { if let n = kit.poles.firstIndex(where: { SIMD3<Float>($0.boundingBox.min) == SIMD3<Float>(node.geometry!.boundingBox.min) }) { middles[n, default: []].append(Stand.middle(node)) } }
            most = max(most, parts.twigs)
        }
        #expect(wrong.isEmpty && most == kit.twigs.count, "\(wrong.count): \(wrong.prefix(3)), \(most) twigs")
        for step in Racking.steps {
            guard case .pole(let n) = isBehind ? Racking.behind(step.what) : step.what else { continue }
            let way = try #require(middles[n]), (hand, place) = goesUp ? (way.first!, way.last!) : (way.last!, way.first!), palm = step.hand.map { stand.palms[$0] } ?? (stand.palms[0] + stand.palms[1]) / 2
            let home = (RackKit.poles[n].from + RackKit.poles[n].to) / 2
            #expect(simd_distance(hand, palm) < simd_distance(home, palm) * 0.3 + 0.03 && simd_distance(place, home) < 0.06, "pole \(n) goes from \(hand) to \(place)")
        }
        // Then it is a rack like any other, or there is nothing of it.
        for _ in 0..<12 { stand.show(1.0 / 30, goesUp ? nil : []) }
        let after = stand.parts, pieces = [kit.poles, kit.twigs, kit.cords.map(\.shape)].flatMap { $0 }, all = pieces.map { Stand.triangles($0) }.reduce(0, +)
        if goesUp { #expect(after == (4, 0, 0, 0, true)) } else { #expect(stand.node == nil) }
        #expect(Stand.triangles(kit.frame) == all, "in pieces there is as much of it as in one")
    }

    /// **What somebody else has built is there at once,** and what they have taken down is gone in no time. So is the rest of one whose builder has walked off.
    @Test func nobodyHasToBeAtIt() throws {
        let stand = try Stand(Self.few)
        stand.show()
        #expect(stand.parts.isWhole && stand.things.lying == Self.few)
        for _ in 0..<9 { stand.show(1.0 / 30, []) }
        #expect(stand.node == nil)

        let other = try Stand()
        other.errand = .raising(other.rack, from: other.rack.spot(0, 1), for: RackRules.price)
        while other.now < 2 { other.show() }
        #expect(!other.parts.isWhole && other.parts.poles > 0)
        other.errand = nil
        for _ in 0..<9 { other.show() }
        #expect(other.parts == (4, 0, 0, 0, true), "\(other.parts)")
    }

    /// **It stands until they are through with it,** also if there is none any more as it is written down. Somebody else can have taken it down while there was still something in it, and
    /// whoever takes the last thing out can have asked for the rack as well by then.
    @Test(arguments: [false, true]) func itStandsUntilTheyAreThroughWithIt(comesDown: Bool) throws {
        let stand = try Stand(.one(.stone)), at = stand.rack.spot(0, 1)
        stand.show()
        stand.errand = .stowing(.one(.stone), isIn: false, at: stand.rack, from: at)
        if comesDown { stand.next = [.clearing(stand.rack, from: at, for: .none)] }
        for _ in 0..<20 { stand.show(1.0 / 30, [], isThere: false) }
        #expect(stand.things.lying == .one(.stone) && stand.parts.isWhole, "they are still on their way there")
        var least = 1, gone = 0
        while case .stows? = stand.errand?.rack?.what {
            stand.show(1.0 / 30, [])
            if case .stows? = stand.errand?.rack?.what, !stand.parts.isWhole { gone += 1 }
            least = min(least, stand.things.lying.stone)
        }
        #expect(least == 0 && gone == 0, "it is not whole in \(gone) pictures")
        for _ in 0..<12 { stand.show(1.0 / 30, []) }
        #expect(comesDown ? stand.parts.poles > 0 : stand.node == nil, "\(stand.parts)")
    }

    /// And so it goes up to the last twig before it comes down again, if that is what they want by then.
    @Test func itGoesUpBeforeItComesDown() throws {
        let stand = try Stand(), at = stand.rack.spot(0, 1)
        stand.errand = .raising(stand.rack, from: at, for: RackRules.price)
        stand.next = [.clearing(stand.rack, from: at, for: .none)]
        var poles: [Int] = []
        while !stand.next.isEmpty {
            stand.show(1.0 / 30, [])
            if !stand.next.isEmpty, stand.now < Racking.seconds { poles.append(stand.parts.isWhole ? 99 : stand.parts.poles) }
        }
        #expect(poles.first == 0 && poles.last == stand.kit.poles.count && zip(poles, poles.dropFirst()).allSatisfy { $0 <= $1 }, "\(poles)")
        while stand.errand != nil { stand.show(1.0 / 30, []) }
        for _ in 0..<12 { stand.show(1.0 / 30, []) }
        #expect(stand.node == nil)
    }

    /// **What hangs in it hangs from one of its poles,** on a loop that goes over that, and not down to the ground. And no fish is in the one beside it.
    @Test(arguments: [Supply.meat, .fish]) func whatHangsInItHangsFromAPole(_ supply: Supply) throws {
        let kit = try #require(Stand.kit)
        var all: [[SIMD3<Float>]] = []
        for n in 0..<RackRules.room[supply] {
            let piece = try #require(kit.piece(supply, n))
            all.append(piece.shape.sources(for: .vertex)[0].places.map { simd_make_float3(piece.lie * SIMD4($0, 1)) })
        }
        /// How far something is from the outside of the nearest pole that is lower than it.
        func over(_ at: SIMD3<Float>) -> Float {
            var least = Float.infinity
            for pole in RackKit.poles {
                let long = pole.to - pole.from, part = simd_clamp(simd_dot(at - pole.from, long) / simd_length_squared(long), 0, 1), way = at - pole.from - long * part
                if way.y > 0 { least = min(least, abs(simd_length(way) - pole.thick / 2)) }
            }
            return least
        }
        let tops = all.map { piece in over(piece.max { $0.y < $1.y }!) }, low = all.map { piece in piece.map(\.y).min()! }
        #expect(tops.max()! < 0.016, "\(tops.max()!) m off it")
        #expect(low.min()! > 0.15, "\(low.min()!) m over the ground")
    }

    /// The fish hang close together, and no two of them are in each other, not even by the tip of a fin.
    @Test func noFishIsInTheNext() throws {
        let kit = try #require(Stand.kit)
        /// What the outside of a fish is made of, and points all over it.
        var all: [(sides: [[SIMD3<Float>]], skin: [SIMD3<Float>])] = []
        for n in 0..<RackRules.room.fish {
            let piece = try #require(kit.piece(.fish, n)), places = piece.shape.sources(for: .vertex)[0].places.map { simd_make_float3(piece.lie * SIMD4($0, 1)) }, part = piece.shape.elements[0]
            let order = part.data.withUnsafeBytes { bytes in (0..<part.primitiveCount * 3).map { Int(bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) } }
            let sides = stride(from: 0, to: order.count, by: 3).map { side in (0..<3).map { places[order[side + $0]] } }
            all.append((sides, places + sides.map { ($0[0] + $0[1] + $0[2]) / 3 }))
        }
        /// Whether a point is inside one of them: whatever goes straight up from there comes out of it once more than it goes in.
        func isIn(_ point: SIMD3<Float>, _ sides: [[SIMD3<Float>]]) -> Bool {
            var ways = 0
            for side in sides {
                let a = side[0] - point, b = side[1] - point, c = side[2] - point
                let ab = a.x * b.z - a.z * b.x, bc = b.x * c.z - b.z * c.x, ca = c.x * a.z - c.z * a.x, all = ab + bc + ca
                guard (ab > 0) == (bc > 0), (bc > 0) == (ca > 0), abs(all) > 1e-12 else { continue }
                let high = a.y * bc + b.y * ca + c.y * ab
                if high / all > 0 { ways += 1 }
            }
            return ways % 2 == 1
        }
        var inside = 0, near = Float.infinity
        for (n, one) in all.enumerated() {
            for (m, other) in all.enumerated() where m != n && simd_distance(one.skin[0], other.skin[0]) < 0.25 {
                for point in one.skin {
                    if isIn(point, other.sides) { inside += 1 }
                    for spot in other.skin { near = min(near, simd_distance_squared(point, spot)) }
                }
            }
        }
        #expect(inside == 0 && near.squareRoot() > 0.01, "\(inside) points of one are in another, and the nearest two are \(near.squareRoot()) m apart")
    }

    // MARK: - Where it stands

    /// It stands upright, as high as the ground is on the average, and its stones lie on the ground. When that changes they go along.
    @Test func itStandsOnTheGroundAsItIs() throws {
        let stand = try Stand(on: Ground.drawn { x, _ in 50 + x * 0.12 })
        func check(_ what: String) throws {
            let node = try #require(stand.node), ground = stand.racks.terrain
            #expect(abs(Double(node.simdPosition.y) - RackRules.level(of: stand.place, on: ground)) < 1e-4 && node.simdWorldUp.y > 0.9999, "\(what)")
            for stone in stand.feet {
                let at = stone.simdWorldPosition, high = Double(at.y) - ground.height(atX: Double(at.x), z: Double(at.z))
                #expect((0.0...0.06).contains(high), "\(what): a stone is \(high) m over the ground")
            }
        }
        stand.show()
        try check("on a slope")
        let before = try #require(stand.node).simdPosition.y
        stand.racks.terrain.dig(stand.rack.spot(0.74, 0.46), deep: 0.2, flat: 0.4)
        stand.racks.hasChanged(at: [])
        try check("after somebody has dug there")
        #expect(try #require(stand.node).simdPosition.y < before - 0.02)
    }

    /// **Everything in the picture has a shape of its own,** or some of the shadows are left out: see `SCNGeometry.toItself`.
    @Test func everyShadowIsThere() throws {
        let stand = try Stand(Self.few), other = Rack(id: UUID(), place: Rack.Place(x: 24, z: 30, yaw: 0), holds: Self.few)
        stand.show(0, [stand.rack, other])
        let shapes = stand.racks.childNodes { node, _ in node.geometry != nil }.compactMap(\.geometry)
        let apart = Set(shapes.map { ObjectIdentifier($0) }), paints = stand.racks.outdoors, dark = shapes.flatMap(\.materials).filter { paint in !paints.contains { $0 === paint } }
        #expect(shapes.count == 2 * (1 + 4 + Supply.allCases.count) && apart.count == shapes.count)
        #expect(dark.isEmpty, "one of them is not as bright as the day is")
    }
}
