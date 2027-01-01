import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What there is to be seen and heard of a trap: while it stands there, when it comes down, and while somebody puts it together or takes it apart.
///
/// When something leaves a hand is in `TrappingTests`, and who is asked for it in `IslandTrapTests`.
@MainActor @Suite struct TrapsTests {
    /// One that stands on level ground, or on that, and somebody in front of it with their hands somewhere.
    @MainActor private final class Stand {
        static let kit = Handy.island.map { TrapKit($0, in: .module) }, frame = 1.0 / 30
        let kit: TrapKit, traps: Traps
        var trap: Trap, errand: Errand?
        /// The palm of each hand, in the space of the trap.
        var palms = [SIMD3<Float>(0.3, 0.3, 0.55), SIMD3(-0.3, 0.3, 0.55)]
        private(set) var now = 0.0

        init(on ground: Terrain = Ground.flat(), isShut: Bool = false) throws {
            kit = try #require(Self.kit)
            traps = Traps(kit, on: ground)
            trap = Trap(id: UUID(), place: Trap.Place(x: 20, z: 30, yaw: 0.7), since: Date(), isShut: isShut)
        }
        var lie: simd_float4x4 { Traps.lie(of: trap, on: traps.terrain) }
        /// One picture. Whoever is at it has got on with it by so much, unless they are still on their way there.
        func show(_ dt: Double = frame, _ all: [Trap]? = nil, isThere: Bool = true) {
            if errand != nil, isThere {
                _ = errand!.go(on: now / Trapping.seconds)
                now += dt
                if now > Trapping.seconds { (errand, now) = (nil, 0) }
            }
            traps.show(all ?? [trap], with: errand.map { [$0] } ?? [], grips: errand == nil ? [] : palms.map { lie * simd_float4x4(translation: $0) }, dt)
        }
        var node: SCNNode? { traps.childNodes.first }
        var cage: SCNNode? { node?.childNodes[0] }
        var prop: SCNNode? { node?.childNodes[1] }
        var seen: [SCNNode] { node?.childNodes.filter { !$0.isHidden && $0.geometry != nil } ?? [] }
        /// Each of its sticks that can be seen by itself: where the middle of that is in the space of the trap.
        var sticks: [Int: SIMD3<Float>] { lies.mapValues(\.middle) }
        /// And which way it lies there.
        var lies: [Int: (middle: SIMD3<Float>, way: SIMD3<Float>)] {
            var found: [Int: (middle: SIMD3<Float>, way: SIMD3<Float>)] = [:]
            for node in seen {
                for (n, shape) in kit.sticks.enumerated() where node.geometry?.sources.first === shape.sources.first {
                    let stick = TrapKit.sticks[n], from = simd_make_float3(node.simdTransform * SIMD4(stick.from, 1)), to = simd_make_float3(node.simdTransform * SIMD4(stick.to, 1))
                    found[n] = ((from + to) / 2, simd_normalize(to - from))
                }
            }
            return found
        }
        var hasCord: Bool { seen.contains { $0.geometry?.sources.first === kit.cord.sources.first } }
        /// How far the front of it is up.
        var angle: Float { cage.map { -asin($0.simdTransform.columns.1.z) } ?? .nan }
        var isWhole: Bool { cage.map { !$0.isHidden } ?? false }
        /// Where the ends of the last stick are, in the space of the trap.
        var ends: [SIMD3<Float>] { prop.map { node in [TrapKit.prop.from, TrapKit.prop.to].map { simd_make_float3(node.simdTransform * SIMD4($0, 1)) } } ?? [] }
    }

    // MARK: - Where it stands

    /// **It lies on the ground as that is,** with each of its corners, whichever way it goes down there. And when somebody has dug there it comes down with it.
    @Test func itLiesOnTheGround() throws {
        for way in stride(from: 0.0, to: 6.28, by: 0.7) {
            let stand = try Stand(on: Ground.drawn { x, z in 50 + 0.3 * (x * sin(way) + z * cos(way)) }), ground = stand.traps.terrain
            stand.show()
            let node = try #require(stand.node)
            for (x, z) in [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1), (0, 0)] {
                let corner = node.simdConvertPosition(SIMD3(Float(x * Trap.half), 0, Float(z * Trap.half)), to: nil)
                let off = Double(corner.y) - ground.height(atX: Double(corner.x), z: Double(corner.z))
                #expect(abs(off) < 0.01, "the corner \(x), \(z) is \(off) m above the ground")
            }
            // It looks out of its mouth, and its right is theirs.
            let front = node.simdConvertVector(SIMD3(0, 0, 1), to: nil), right = node.simdConvertVector(SIMD3(1, 0, 0), to: nil), own = stand.trap.spot(0, 1) - stand.trap.middle, side = stand.trap.spot(1, 0) - stand.trap.middle
            #expect(simd_dot(SIMD2(Double(front.x), Double(front.z)), own) > 0.9 && simd_dot(SIMD2(Double(right.x), Double(right.z)), side) > 0.9 && node.simdWorldUp.y > 0.9)
        }
        let stand = try Stand()
        stand.show()
        stand.traps.terrain = Ground.flat(at: 49)
        stand.traps.hasChanged(at: [])
        #expect(abs((stand.node?.simdPosition.y ?? 0) - 49) < 0.01)
    }

    // MARK: - Coming down

    /// **It stands there until there is something in it, and comes down once:** faster and faster, with a sound of its own, and then nothing of it moves any more.
    @Test func itComesDownOnce() throws {
        let stand = try Stand()
        var noises: [(what: Noise, at: SIMD2<Double>)] = []
        func show() { stand.show(); noises += stand.traps.noises }
        for _ in 0..<60 { show() }
        #expect(abs(stand.angle - TrapKit.open) < 1e-4 && noises.isEmpty && stand.seen.count == 2)
        #expect(zip(stand.ends, [TrapKit.prop.from, TrapKit.prop.to]).allSatisfy { simd_distance($0, $1) < 1e-4 })
        stand.trap.isShut = true
        var angles: [Float] = [stand.angle], lands: Int?
        for n in 0..<45 {
            show()
            angles.append(stand.angle)
            if lands == nil, !noises.isEmpty { lands = n + 1 }
        }
        let down = try #require(lands), falls = angles.prefix(down), faster = zip(falls, falls.dropFirst()).map { $0 - $1 }
        #expect(down > 4 && down < 12 && zip(faster, faster.dropFirst()).allSatisfy { $0 < $1 } && faster.allSatisfy { $0 > 0 }, "\(angles.prefix(12))")
        #expect(Set(noises.map(\.what)) == [.wood, .pole] && noises.count == 2 && noises.allSatisfy { simd_distance($0.at, stand.trap.middle) < 1e-9 })
        #expect(angles.dropFirst(down).max()! > 0.02 && angles.dropFirst(down).max()! < 0.1, "it jumps up from the ground a little")
        #expect(angles.suffix(15).allSatisfy { abs($0) < 1e-5 }, "and then it lies there")
    }

    /// The stick is out from under it before it is down, and lies before it on the ground, and not in any of the others.
    @Test func whatItStoodOnLiesBeforeIt() throws {
        let stand = try Stand()
        stand.show()
        stand.trap.isShut = true
        var through = Float.infinity
        for _ in 0..<45 {
            stand.show()
            let ends = stand.ends, up = try #require(stand.cage).simdTransform
            for stick in TrapKit.sticks {
                let (from, to) = (simd_make_float3(up * SIMD4(stick.from, 1)), simd_make_float3(up * SIMD4(stick.to, 1)))
                let near = stride(from: Float(0), through: 1, by: 0.05).map { distance(simd_mix(ends[0], ends[1], SIMD3(repeating: $0)), from, to) }.min()!
                through = min(through, near - (stick.thick + TrapKit.prop.thick) / 2)
            }
        }
        #expect(through > -0.012, "it is \(through) m from the nearest of the others on its way")
        let ends = stand.ends
        #expect(ends.allSatisfy { $0.y > 0.005 && $0.y < 0.05 && $0.z > Float(Trap.half) + 0.01 && $0.z < 1.1 && abs($0.x) < 0.7 }, "it lies from \(ends[0]) to \(ends[1])")
        #expect(abs(simd_distance(ends[0], ends[1]) - simd_distance(TrapKit.prop.from, TrapKit.prop.to)) < 0.001)
    }

    /// **What has come down while nobody was looking lies there,** and nothing is to be heard of it: at the first sight of the island, and when they have slept.
    @Test func whatHasComeDownBeforeLiesThere() throws {
        let stand = try Stand(isShut: true)
        stand.show()
        #expect(abs(stand.angle) < 1e-5 && stand.traps.noises.isEmpty && stand.ends.allSatisfy { $0.y < 0.05 })

        let other = try Stand()
        other.show()
        (other.trap.isShut, other.traps.isUnseen) = (true, true)
        other.show()
        #expect(abs(other.angle) < 1e-5 && other.traps.noises.isEmpty && other.ends.allSatisfy { $0.y < 0.05 })
        // Only then. The next one they see.
        other.trap.isShut = false
        other.show()
        #expect(abs(other.angle - TrapKit.open) < 1e-4 && other.ends[1].y > 0.4, "and when it is empty it is up again")
        other.trap.isShut = true
        other.show()
        #expect(other.angle > TrapKit.open / 2)
    }

    /// Each of them is for itself: one comes down, and the others stay as they are. And none shares a shape with another one: see `SCNGeometry.toItself`.
    @Test func eachOfThemIsForItself() throws {
        let stand = try Stand()
        var all = (0..<3).map { Trap(id: UUID(), place: Trap.Place(x: 20 + 9 * Double($0), z: 30, yaw: Double($0)), since: Date(), isShut: false) }
        stand.show(Stand.frame, all)
        all[1].isShut = true
        for _ in 0..<30 { stand.show(Stand.frame, all) }
        let nodes = stand.traps.childNodes, angles = nodes.map { -asin($0.childNodes[0].simdTransform.columns.1.z) }
        #expect(nodes.count == 3 && abs(angles[1]) < 1e-5 && abs(angles[0] - TrapKit.open) < 1e-4 && abs(angles[2] - TrapKit.open) < 1e-4, "\(angles)")
        let shapes = nodes.flatMap(\.childNodes).compactMap(\.geometry)
        #expect(shapes.count == 6 && Set(shapes.map(ObjectIdentifier.init)).count == 6)
        #expect(shapes.flatMap(\.materials).allSatisfy { material in stand.traps.outdoors.contains { $0 === material } })
    }

    // MARK: - Putting it together

    /// **Stick by stick, out of their hands:** each of them is in the hand that has it, then on its way, and then where it belongs. It is taken apart in the same way, and the hand
    /// that lifts the front of it has that in it.
    @Test(arguments: [true, false]) func stickByStick(goesUp: Bool) throws {
        let stand = try Stand(), from = stand.trap.spot(0, Trap.front)
        stand.errand = goesUp ? .setting(stand.trap, from: from, for: TrapRules.price) : .folding(stand.trap, from: from, for: TrapRules.price)
        stand.show(0, goesUp ? nil : [], isThere: false)
        if goesUp { #expect(stand.seen.isEmpty, "nobody has touched it") } else { #expect(stand.isWhole && stand.seen.count == 2 && abs(stand.angle - TrapKit.open) < 1e-4, "nobody has touched it") }
        var wrong: [String] = [], ways: [Int: [(laid: Double, at: SIMD3<Float>)]] = [:], held = 0
        while true {
            let laid = goesUp ? stand.now : Trapping.seconds - stand.now
            for hand in 0...1 { stand.palms[hand] = SIMD3((hand == 0 ? 1 : -1) * 0.3, 0.3 + 0.02 * Float(sin(laid * 7)), 0.55) }
            stand.show(Stand.frame, goesUp ? nil : [])
            guard stand.errand != nil else { break }
            // So near to a moment of the clock it may be the one or the other.
            func isNear(_ time: Double) -> Bool { abs(laid - time) < 1e-6 }
            let sticks = stand.sticks, isWhole = laid >= Trapping.lifts
            if !isNear(Trapping.lifts), stand.isWhole != isWhole { wrong.append("whole at \(laid)") }
            if isWhole {
                if !sticks.isEmpty || stand.hasCord || abs(stand.angle - Trapping.angle(at: laid)) > 1e-3 { wrong.append("\(sticks.count) sticks and \(stand.angle) up at \(laid)") }
                continue
            }
            if !isNear(Trapping.cord), stand.hasCord != (laid > Trapping.cord) { wrong.append("the cord at \(laid)") }
            for step in Trapping.steps {
                for n in step.sticks {
                    let at = step.at + Trapping.apart * Double(n - step.sticks.lowerBound), home = (TrapKit.sticks[n].from + TrapKit.sticks[n].to) / 2
                    if !isNear(step.has), (sticks[n] != nil) != (laid > step.has) { wrong.append("stick \(n) at \(laid)") }
                    guard let spot = sticks[n] else { continue }
                    ways[n, default: []].append((laid, spot))
                    if laid < at - 1e-6 {
                        held += 1
                        if simd_distance(spot, stand.palms[step.hand]) > 0.06 { wrong.append("stick \(n) is \(simd_distance(spot, stand.palms[step.hand])) m from the hand that has it at \(laid)") }
                    } else if laid > at + Trapping.fall + 1e-6, simd_distance(spot, home) > 1e-4 { wrong.append("stick \(n) is \(simd_distance(spot, home)) m from where it belongs at \(laid)") }
                }
            }
        }
        #expect(wrong.isEmpty && held > 100, "\(wrong.count): \(wrong.prefix(4))")
        for (n, way) in ways {
            let steps = zip(way, way.dropFirst()).map { simd_distance($0.at, $1.at) }.max() ?? 1
            #expect(steps < 0.2, "stick \(n) goes \(steps) m in a picture")
        }
        // Then it is a trap like any other, or there is nothing of it.
        for _ in 0..<12 { stand.show(Stand.frame, goesUp ? nil : []) }
        if goesUp { #expect(stand.isWhole && stand.seen.count == 2 && abs(stand.angle - TrapKit.open) < 1e-4 && stand.ends[1].y > 0.4) } else { #expect(stand.node == nil) }
    }

    /// **Beside their knee they lean, one next to the other, and on the way from there they come round to how they will lie:** none of them does that from one picture to the next.
    @Test(arguments: [true, false]) func theyTurnOnTheirWay(goesUp: Bool) throws {
        let stand = try Stand(), from = stand.trap.spot(0, Trap.front)
        stand.errand = goesUp ? .setting(stand.trap, from: from, for: TrapRules.price) : .folding(stand.trap, from: from, for: TrapRules.price)
        func angle(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { acos(min(max(simd_dot(a, b), -1), 1)) }
        var last: [Int: SIMD3<Float>] = [:], leans: [Int: Float] = [:], fast: (turn: Float, n: Int) = (0, 0), near = Float.infinity
        while stand.errand != nil {
            let laid = goesUp ? stand.now : Trapping.seconds - stand.now, dt = 1.0 / 60
            stand.show(dt, goesUp ? nil : [])
            let lies = stand.lies
            for (n, lie) in lies {
                leans[n] = max(leans[n] ?? 0, abs(lie.way.y))
                if let was = last[n], angle(was, lie.way) > fast.turn { fast = (angle(was, lie.way), n) }
            }
            for step in Trapping.steps where laid > step.has && laid < step.at {
                for (a, b) in zip(step.sticks, step.sticks.dropFirst()) { if let a = lies[a], let b = lies[b] { near = min(near, simd_distance(a.middle, b.middle)) } }
            }
            last = lies.mapValues(\.way)
        }
        #expect(leans.count == TrapKit.sticks.count && leans.values.allSatisfy { $0 > 0.3 }, "one of them leans by \(leans.values.min() ?? 0) at the most")
        #expect(fast.turn < 0.25, "stick \(fast.n) turns by \(fast.turn) in a picture")
        #expect(near > 0.025 && near < 0.05, "two of them are \(near) m apart in one hand")
    }

    /// **Once it has left their hand it goes its own way.** That hand is off for the next one by then.
    @Test func whatTheyHaveLetGoOfFlies() throws {
        let still = try Stand(), off = try Stand(), first = Trapping.steps[0]
        for stand in [still, off] { stand.errand = .setting(stand.trap, from: stand.trap.spot(0, Trap.front), for: TrapRules.price) }
        var flies = 0, apart: Float = 0
        while still.now < first.at + Trapping.fall {
            if off.now > first.at { off.palms[first.hand] += SIMD3(0.03, -0.02, 0.04) }
            for stand in [still, off] { stand.show(1.0 / 60) }
            guard let a = still.sticks[first.sticks.lowerBound], let b = off.sticks[first.sticks.lowerBound] else { continue }
            if off.now > first.at { flies += 1 }
            apart = max(apart, simd_distance(a, b))
        }
        #expect(flies > 10 && apart < 1e-5, "it is \(apart) m from there")
    }

    /// **They lift it over what lies there by then,** so far that no bark of it scrapes along.
    @Test func theyLiftItOverWhatLiesThere() throws {
        let looks = try Handy(.man).go(.set, seconds: Trapping.seconds), stand = try Stand(), turn = Handy.trap.inverse
        stand.errand = .setting(stand.trap, from: stand.trap.spot(0, Trap.front), for: TrapRules.price)
        func half(_ n: Int) -> Float { simd_distance(TrapKit.sticks[n].from, TrapKit.sticks[n].to) / 2 }
        var near = (off: Float.infinity, at: 0.0), times = 0
        for look in looks where look.time >= 0 && stand.errand != nil {
            stand.palms = look.palms.map { simd_make_float3(turn * SIMD4($0, 1)) }
            let now = stand.now
            stand.show(Handy.frame)
            let lies = stand.lies, inHand = Trapping.steps.filter { $0.has <= now && now < $0.at - 0.06 }.flatMap(\.sticks), there = Trapping.steps.filter { $0.at + Trapping.fall + 0.1 < now }.flatMap(\.sticks)
            for n in inHand {
                let it = try #require(lies[n])
                for m in there {
                    let low = try #require(lies[m]), a = low.middle - low.way * half(m), b = low.middle + low.way * half(m)
                    for part in stride(from: Float(-1), through: 1, by: 0.125) {
                        let off = distance(it.middle + it.way * (part * half(n)), a, b)
                        (near, times) = (off < near.off ? (off, now) : near, times + 1)
                    }
                }
            }
        }
        #expect(times > 1_000 && near.off > 0.065, "\(near.off) m from one of them to another at \(near.at)")
    }

    /// The last one comes out of their right hand as well, and stands there when that lets go of it.
    @Test func theLastOneGoesUnderIt() throws {
        let stand = try Stand()
        stand.errand = .setting(stand.trap, from: stand.trap.spot(0, Trap.front), for: TrapRules.price)
        var wrong: [String] = []
        while stand.errand != nil {
            let laid = stand.now
            stand.show()
            guard stand.errand != nil, let prop = stand.prop, abs(laid - Trapping.takes) > 1e-6 else { continue }
            if prop.isHidden != (laid < Trapping.takes) { wrong.append("at \(laid)") }
            let middle = stand.ends.reduce(.zero, +) / 2, home = (TrapKit.prop.from + TrapKit.prop.to) / 2
            if laid > Trapping.takes, laid < Trapping.prop, simd_distance(middle, stand.palms[0]) > 0.02 { wrong.append("\(simd_distance(middle, stand.palms[0])) m from their hand at \(laid)") }
            if laid > Trapping.prop + Trapping.fall, simd_distance(middle, home) > 1e-4 { wrong.append("\(simd_distance(middle, home)) m from where it belongs at \(laid)") }
        }
        #expect(wrong.isEmpty, "\(wrong.count): \(wrong.prefix(4))")
    }

    /// **What somebody else has set up is there at once,** and what they have taken down is gone in no time. So is the rest of one whose builder has walked off.
    @Test func nobodyHasToBeAtIt() throws {
        let stand = try Stand()
        stand.show()
        #expect(stand.isWhole && abs(stand.angle - TrapKit.open) < 1e-4)
        stand.show(Stand.frame, [])
        #expect(stand.node != nil, "but not from one picture to the next")
        for _ in 0..<8 { stand.show(Stand.frame, []) }
        #expect(stand.node == nil)

        let other = try Stand()
        other.errand = .setting(other.trap, from: other.trap.spot(0, Trap.front), for: TrapRules.price)
        while other.now < 1.7 { other.show() }
        #expect(!other.isWhole && other.sticks.count > 6)
        other.errand = nil
        var there: [Int] = []
        for _ in 0..<2 { other.show(); there.append(other.sticks.count) }
        #expect(!other.isWhole && there[0] < there[1], "one after the other, only faster: \(there)")
        for _ in 0..<7 { other.show() }
        #expect(other.isWhole && other.seen.count == 2 && abs(other.angle - TrapKit.open) < 1e-4)
    }

    /// **It stands until they have got to it,** also if there is none any more as it is written down. And nobody who takes a hare out takes it apart.
    @Test func itStandsUntilTheyAreAtIt() throws {
        let stand = try Stand(), from = stand.trap.spot(0, Trap.front)
        stand.show()
        stand.errand = .folding(stand.trap, from: from, for: TrapRules.price)
        for _ in 0..<30 { stand.show(Stand.frame, [], isThere: false) }
        #expect(stand.isWhole && abs(stand.angle - TrapKit.open) < 1e-4, "they are still on their way there")

        let other = try Stand(isShut: true)
        other.errand = .emptying(other.trap, from: from, on: other.traps.terrain, among: Obstacles([]))
        for _ in 0..<30 { other.show() }
        #expect(other.isWhole && other.seen.count == 2 && abs(other.angle) < 1e-5)
    }

    /// Without anybody to see it there is nothing to be made, and it is heard all the same.
    @Test func nobodyHasToSeeIt() {
        let traps = Traps(nil, on: Ground.flat())
        var trap = Trap(id: UUID(), place: Trap.Place(x: 20, z: 30, yaw: 0), since: Date(), isShut: false), heard = 0
        traps.show([trap], 1.0 / 30)
        trap.isShut = true
        for _ in 0..<30 {
            traps.show([trap], 1.0 / 30)
            heard += traps.noises.count
        }
        #expect(heard == 2 && traps.outdoors.isEmpty)
    }
}
