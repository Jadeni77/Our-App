import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Where the logs are: on the ground, on somebody's shoulder, and on their way from there.
@MainActor
struct LogsTests {
    private static let name = LogName(tree: 7, n: 0), other = LogName(tree: 7, n: 1)

    /// Somebody beside a log, with another one that lies a few steps from there.
    private func yard() throws -> Yard {
        try Yard(.woman, x: 32, z: 31, [try Yard.log(1.97, at: 32, 32, yaw: .pi / 2), try Yard.log(1.97, n: 1, at: 36, 32, yaw: 0.4)])
    }
    /// Whether somebody could stand there.
    private func isOpen(_ yard: Yard, _ x: Double, _ z: Double) -> Bool { yard.obstacles.isClear(x: x, z: z, radius: 0.2) }
    /// The same somebody with that log on their shoulder, who has said where it goes and lets go of it.
    private func rid(_ goal: Logs.Goal?, _ way: Carrying.Way = .down) throws -> Yard {
        let yard = try yard()
        try yard.lift(Self.name)
        if let goal { yard.logs.send(to: goal) }
        yard.player.getRid(way)
        return yard
    }

    // MARK: - On the ground

    /// **What lies there is in the way, from one end to the other**, and can be asked for by its name.
    @Test func whatLiesThereIsInTheWay() throws {
        let yard = try yard(), log = try #require(yard.logs[Self.name])
        #expect(yard.logs.lying.map(\.name) == [Self.name, Self.other] && yard.logs[LogName(tree: 8, n: 0)] == nil)
        let half = log.lying.long / 2
        for far in stride(from: -half + 0.05, through: half - 0.05, by: 0.1) { #expect(!yard.obstacles.isClear(x: 32 + far, z: 32, radius: 0.1), "one can walk through it at \(far)") }
        for (x, z) in [(32 + half + 0.25, 32.0), (32 - half - 0.25, 32), (32, 32.4), (32, 31.6)] { #expect(isOpen(yard, x, z), "there is nothing at (\(x), \(z))") }
        // Whoever stands on the stones of a fire can see over it, and so can the camera.
        #expect(log.pieces.allSatisfy { abs($0.top - 2 * log.lying.thick) < 1e-9 && $0.radius == log.lying.thick })
    }

    /// Of what is far off nothing is drawn, and it has no shadow long before that.
    @Test func whatIsFarOffIsNotDrawn() throws {
        let yard = try yard(), node = try #require(yard.logs.childNodes.first)
        var none = Obstacles.none
        func see(from away: Double) -> (isHidden: Bool, castsShadow: Bool) {
            _ = yard.logs.step(yard.player, 1.0 / 60, eye: SIMD3(32, 51, 32 - Float(away)), among: &none)
            return (node.isHidden, node.castsShadow)
        }
        #expect(see(from: 5) == (false, true) && see(from: Double(Greenery.near) + 3) == (false, false) && see(from: Double(Greenery.far) + 3) == (true, false) && see(from: 5) == (false, true))
    }

    // MARK: - On a shoulder

    /// **It is in one place at a time.** From when somebody has their hands on it it does not lie there any more, and is not in
    /// the way. It goes where they go.
    @Test func whatTheyHaveDoesNotLieThere() throws {
        let yard = try yard(), node = try #require(yard.logs.childNodes.first { $0.simdPosition.x < 34 })
        yard.player.see(to: .lifting(try #require(yard.logs[Self.name]), from: try yard.stand(at: Self.name)))
        yard.go(5) { yard.player.carried != nil }
        #expect(yard.logs.lying.map(\.name) == [Self.other] && isOpen(yard, 32, 32) && isOpen(yard, 32.5, 32) && !isOpen(yard, 36, 32))
        #expect(yard.logs[Self.name] != nil && !yard.logs.isSent && yard.logs.bound == nil)
        yard.go(3)
        yard.heading = .pi
        for _ in 0..<90 {
            yard.go(Yard.frame, input: SIMD2(0, 1))
            let lie = try #require(yard.player.logLie)
            #expect(node.simdTransform == lie && simd_distance(SIMD2(Double(lie.columns.3.x), Double(lie.columns.3.z)), yard.place) < 0.5)
        }
        #expect(yard.events.isEmpty && yard.logs.childNodes.count == 2)
    }

    // MARK: - From there to the ground

    private static let there = FelledTree.Log(x: 32.1, z: 32.15, yaw: 1.9)

    /// **It comes down where it was to**, once, and from then on it lies there as if it had never been anywhere else: to be seen, in
    /// the way, and for somebody to lift.
    @Test func itComesDownWhereItWasTo() throws {
        let yard = try rid(.ground(Self.there)), logs = yard.logs, node = try #require(yard.node), log = try #require(logs[Self.name])
        #expect(logs.isSent && logs.bound == nil && log.place == Self.there)
        yard.go(2) { yard.player.carried == nil }
        #expect(yard.events.isEmpty && !logs.isSent && logs.lying.map(\.name) == [Self.other], "it is in the air")
        var before = node.simdTransform, most: Float = 0
        yard.go(1) {
            most = max(most, simd_distance(before.columns.3, node.simdTransform.columns.3) / Float(Yard.frame))
            before = node.simdTransform
            return !yard.events.isEmpty
        }
        #expect(yard.events.map(\.what) == [.lands(log)])
        #expect(most < 5, "\(most) m/s")
        yard.go(1)
        #expect(yard.events.count == 1 && logs.lying.map(\.name) == [Self.other, Self.name] && logs.lying.last?.place == Self.there)
        #expect(node.simdTransform == log.lie && !isOpen(yard, 32.1, 32.15) && node.parent === logs)
        // One of its ends was there.
        #expect(isOpen(yard, 31.2, 31.9))
        // Down the middle it goes the way that was written down, as it was, thin end and all.
        let way = simd_normalize(simd_make_float3(log.lie.columns.0))
        #expect(abs(Double(way.x) - sin(1.9)) < 0.02 && abs(Double(way.z) - cos(1.9)) < 0.02)
        try yard.lift(Self.name)
        #expect(logs.lying.map(\.name) == [Self.other] && isOpen(yard, 32.1, 32.15))
    }

    /// **It does not stop in the air where they let go of it**: it goes on down as fast as it was in their hands.
    @Test func itGoesOnAsFastAsItWas() throws {
        let yard = try rid(.ground(Self.there)), node = try #require(yard.node)
        var ways = [node.simdPosition]
        yard.go(2) {
            ways.append(node.simdPosition)
            return yard.player.carried == nil
        }
        let speeds = zip(ways, ways.dropFirst()).map { ($1 - $0) / Float(Yard.frame) }
        try #require(speeds.count > 10)
        let before = speeds[speeds.count - 2], after = speeds[speeds.count - 1]
        #expect(before.y < -0.8 && abs(after.y - before.y) < 0.4, "\(before) m/s, and then \(after)")
    }

    /// **The side of it is up that was up before**: it does not roll over on its way down.
    @Test(arguments: Yard.sizes) func itDoesNotRollOver(_ size: Double) throws {
        let log = try Yard.log(size, at: 32, 32, yaw: 0.4), side = Fall.place(of: log.lie).roll
        for yaw in stride(from: 0.0, to: 2 * .pi, by: 0.7) {
            let off = Fall.place(of: log.moved(to: FelledTree.Log(x: 40, z: 37, yaw: yaw), on: Ground.flat()).lie).roll - side
            #expect(abs(atan2(sin(off), cos(off))) < 0.1, "it is rolled over by \(off) with \(yaw)")
        }
    }

    /// If nobody has said where, it is where they took it from.
    @Test func withNowhereToGoItIsWhereItWas() throws {
        let yard = try rid(nil), lay = try #require(yard.logs[Self.name]).lie
        yard.go(1.5)
        #expect(yard.logs.lying.last?.name == Self.name && yard.node != nil && yard.logs.childNodes.contains { $0.simdTransform == lay })
        #expect(yard.events.isEmpty && !isOpen(yard, 32.4, 32))
    }

    /// **Nobody is caught in it.** As long as somebody stands where it comes down it is not in the way there, and they get out.
    /// Nobody lays anything else there either.
    @Test func nobodyIsCaughtInIt() throws {
        let yard = try yard(), place = yard.place
        try yard.lift(Self.name)
        yard.player.place(x: place.x, z: place.y, on: yard.terrain)
        // It goes back to where it was, and they are there by then.
        yard.player.place(x: 32.3, z: 32, on: yard.terrain)
        yard.go(Yard.frame)
        #expect(yard.logs.lying.map(\.name) == [Self.other, Self.name] && isOpen(yard, 32.3, 32) && yard.logs.comes(onX: 32.3, z: 32.05) && !yard.logs.comes(onX: 32.3, z: 32.5))
        yard.heading = 0
        yard.go(1.5, input: SIMD2(0, 1))
        #expect(yard.place.y > 33 && !isOpen(yard, 32.3, 32) && !yard.logs.comes(onX: 32.3, z: 32.05), "they are at \(yard.place)")
    }

    // MARK: - Onto a fire

    /// **On a fire it is no longer one of these.** It gets there once, and until then it is on its way to that one.
    @Test func onAFireItIsNoLongerOneOfThem() throws {
        let fire = UUID(), lie = simd_float4x4(translation: SIMD3(32, 50.5, 28.5)) * simd_float4x4(diagonal: SIMD4(1.97, 1.97, 1.97, 1)), yard = try rid(.fire(fire, lie), .onFire), logs = yard.logs, log = try #require(logs[Self.name])
        #expect(logs.isSent && logs.bound == fire)
        yard.go(2) { yard.player.carried == nil }
        #expect(logs.bound == fire && yard.events.isEmpty)
        let node = try #require(yard.node)
        yard.go(1) { !yard.events.isEmpty }
        #expect(yard.events.map(\.what) == [.burns(fire, log)] && logs.bound == nil && node.parent == nil && logs.childNodes.count == 1)
        #expect(simd_distance(node.simdTransform.columns.3, lie.columns.3) < 0.01, "it was at \(node.simdTransform.columns.3)")
        yard.go(1)
        #expect(yard.events.count == 1 && logs.lying.map(\.name) == [Self.other] && logs[Self.name] == nil && isOpen(yard, 32, 32))
    }

    // MARK: - Another day

    /// On another day nothing is in the air, and nobody has anything on their shoulder. What was on its way lies where it was to, or
    /// burns, and what somebody had lies where they took it from.
    @Test func onAnotherDayNothingIsInTheAir() throws {
        let fire = UUID(), high = simd_float4x4(translation: SIMD3(32, 50.5, 28.5))
        for (goal, hasLetGo) in [(nil, false), (.ground(Self.there), false), (.ground(Self.there), true), (.fire(fire, high), false), (.fire(fire, high), true)] as [(Logs.Goal?, Bool)] {
            let yard = try yard(), logs = yard.logs
            try yard.lift(Self.name)
            if let goal { logs.send(to: goal) }
            if hasLetGo {
                yard.player.getRid(.down)
                yard.go(2) { yard.player.carried == nil }
            }
            logs.settle()
            yard.player.place(x: 25, z: 25, on: yard.terrain)
            yard.go(0.1)
            let isBurnt = logs.lying.count == 1
            if case .fire? = goal { #expect(isBurnt && logs.childNodes.count == 1) } else {
                let place = goal == nil ? FelledTree.Log(x: 32, z: 32, yaw: .pi / 2) : Self.there
                #expect(logs.lying.last?.place == place && logs.childNodes.count == 2 && !isOpen(yard, place.x, place.z), "\(String(describing: goal)), \(hasLetGo)")
            }
            #expect(!logs.isSent && logs.bound == nil && yard.events.isEmpty)
        }
    }
}
