import Foundation
import SceneKit
import SwiftData
import Testing
@testable import FarshoreKit

/// What the island says there is to hear, frame by frame, to somebody who writes
/// it all down.
@MainActor
@Suite(.fewAtATime)
struct IslandSoundTests {
    /// An island with a body on it and nothing to look at.
    @MainActor private final class Isle {
        let terrain: Terrain
        let engine: IslandEngine
        let sound = Recorder()
        private let renderer = SCNRenderer(device: nil, options: nil)
        private var time: TimeInterval = 100
        private var now: Date

        init(with stock: Stock = Stock(wood: 40, stone: 40), opening framing: Cinema.Framing = .follow, isKept: Bool = true) throws {
            terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
            let container = try oneAtATime { try ModelContainer(for: Schema(FarshoreStore.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) }
            let store = WorldStore(context: ModelContext(container)), world = try store.world(islandAsset: IslandDefinition.farshore02.assetName)
            if stock != .none { try store.gather(stock, worldID: world.id, now: Date()) }
            engine = IslandEngine(terrain: terrain, store: isKept ? store : nil, worldID: isKept ? world.id : nil, isDressed: false, opening: framing, sound: sound)
            // The camp's own fire is as old as the island, and what is done here comes after it.
            now = Date()
            engine.wallClock = { [unowned self] in now }
            engine.player.wear(try #require(Person(.woman, in: .module)))
        }

        /// - Returns: what was heard in each frame.
        @discardableResult
        func go(_ seconds: Double, by step: Double = 1.0 / 30) -> [[Noise]] {
            (0..<Int((seconds / step).rounded())).map { _ in
                time += step
                now += step
                sound.rewind()
                engine.draw(renderer, at: time)
                return sound.own
            }
        }

        func stand(_ x: Double, _ z: Double, facing: Double = 0) { engine.player.place(x: x, z: z, facing: facing, on: terrain) }

        /// A heading along which there is nothing between it and five metres off.
        func way(to thing: ForagePoint) -> Double? {
            stride(from: 0.0, to: 2 * .pi, by: 0.1).first { way in
                stride(from: 1.5, through: 5, by: 0.25).allSatisfy { away in
                    engine.obstacles.isClear(x: thing.x - sin(way) * away, z: thing.z - cos(way) * away, radius: Obstacles.body + 0.1)
                }
            }
        }
    }

    private func steps(_ heard: [[Noise]]) -> [(kind: GroundCover.Kind, hurry: Double)] {
        heard.joined().compactMap { if case .step(let kind, let hurry) = $0 { (kind, hurry) } else { nil } }
    }

    /// What their hands did. Whoever has it at their side turns to it first, and that is heard as well.
    private func work(_ heard: [[Noise]]) -> [Noise] { heard.joined().filter { if case .step = $0 { false } else { true } } }

    // MARK: - Feet

    /// Down the beach and into the sea: sand, and then water.
    @Test func aStepSoundsOfTheGroundItIsOn() throws {
        let isle = try Isle(), landing = isle.terrain.landing
        isle.stand(landing.x, landing.z + 6)
        isle.engine.write { ($0.input, $0.heading) = (SIMD2(0, 1), IslandDefinition.farshore02.outlook) }
        isle.go(0.5)
        let heard = steps(isle.go(9)), kinds = heard.map(\.kind)
        #expect(heard.count > 14)
        #expect(Set(kinds) == [.sand, .water], "\(kinds)")
        #expect(kinds.first == .sand && kinds.last == .water)
        let wet = try #require(kinds.firstIndex(of: .water))
        #expect(kinds[wet...].allSatisfy { $0 == .water }, "in and out again: \(kinds)")
    }

    /// Two feet and two sounds to a stride, and both of them hurrying when they do.
    @Test func howFastTheyGoIsHeard() throws {
        let isle = try Isle(), landing = isle.terrain.landing
        func pushed(_ far: Double) -> [(kind: GroundCover.Kind, hurry: Double)] {
            isle.stand(landing.x, landing.z + 6)
            isle.engine.write { ($0.input, $0.heading) = (SIMD2(0, far), 0) }
            isle.go(1)
            return steps(isle.go(4))
        }
        let slow = pushed(0.36), fast = pushed(1)
        #expect((5...8).contains(slow.count), "\(slow.count)")
        #expect((9...12).contains(fast.count), "\(fast.count)")
        #expect(slow.allSatisfy { $0.hurry < 0.1 } && fast.allSatisfy { $0.hurry > 0.8 })
    }

    @Test func nobodyIsHeardWalkingBehindTheTitle() throws {
        let isle = try Isle(opening: .title)
        isle.engine.write { $0.input = SIMD2(0, 1) }
        #expect(isle.go(3).joined().isEmpty)
        #expect(!isle.sound.ears.isEmpty, "but the sea is")
    }

    // MARK: - Hands

    /// At the moment their hands are there, and not at the press.
    @Test(arguments: [(ForagePoint.Kind.spring, Noise.drink), (.berries, .pick), (.loose(.wood), .stick), (.loose(.stone), .stone)])
    func whatIsTakenIsHeardWhenTheHandsGetThere(kind: ForagePoint.Kind, as noise: Noise) throws {
        let isle = try Isle(with: .none), point = try #require(isle.engine.forage.first { $0.kind == kind })
        isle.stand(point.x, point.z)
        isle.go(0.2)
        isle.engine.ask(.take(point))
        let heard = isle.go(4), when = heard.indices.filter { !heard[$0].isEmpty }
        #expect(Array(heard.joined()) == [noise])
        #expect((18...33).contains(when.first ?? 0), "after \(when) frames")
    }

    /// Letting go of the stick with one thumb and pressing with the other is one
    /// movement, and the legs take a step or two longer about it. They go down all the same.
    @Test func whoPressesWhileStoppingStillKneels() throws {
        let isle = try Isle(), spring = try #require(isle.engine.forage.first { $0.kind == .spring }), body = isle.engine.player
        let way = try #require(isle.way(to: spring))
        isle.stand(spring.x - sin(way) * 5, spring.z - cos(way) * 5, facing: way)
        isle.engine.write { ($0.input, $0.heading) = (SIMD2(0, 1), way) }
        while hypot(body.worldX - spring.x, body.worldZ - spring.z) > 2.1 { isle.go(1.0 / 30) }
        #expect(simd_length(body.velocity) > 2, "or they are standing still")
        let upright = try #require(body.person?.mouth).y - body.simdPosition.y
        isle.engine.write { $0.input = .zero }
        isle.engine.ask(.take(spring))
        let heard = isle.go(1.4)
        #expect(Array(heard.joined()).filter { $0 == .drink } == [.drink])
        #expect((18...33).contains(heard.firstIndex { $0.contains(.drink) } ?? 0))
        #expect(try #require(body.person?.mouth).y - body.simdPosition.y < upright - 0.4)
    }

    /// And without stopping, it is a handful on the way past.
    @Test func whoPressesWithoutStoppingIsHeardAtOnce() throws {
        let isle = try Isle(), bush = try #require(isle.engine.forage.first { $0.kind == .berries }), body = isle.engine.player
        isle.stand(bush.x, bush.z)
        isle.engine.write { $0.input = SIMD2(0, 1) }
        isle.go(0.3)
        isle.engine.ask(.take(bush))
        let heard = isle.go(2)
        #expect(Array(heard.joined()).filter { $0 == .pick } == [.pick])
        #expect((heard.firstIndex { $0.contains(.pick) } ?? 99) < 3)
        #expect(body.person?.isBusy == false)
        #expect(hypot(body.worldX - bush.x, body.worldZ - bush.z) > 4, "they never broke their step")
    }

    /// They have walked off it by the time the island hears of the press.
    @Test func whatIsRefusedIsNotHeard() throws {
        let isle = try Isle(), point = try #require(isle.engine.forage.first { $0.kind == .spring })
        isle.stand(isle.terrain.landing.x, isle.terrain.landing.z + 6)
        isle.go(0.2)
        isle.engine.ask(.take(point))
        isle.engine.ask(.putOut(UUID()))
        #expect(isle.go(3).joined().isEmpty)
    }

    /// They put down stone after stone, and then the wood, and it catches: as their hands do it, and
    /// not at the press.
    @Test func aFireIsHeardToCatch() throws {
        let isle = try Isle(), landing = isle.terrain.landing
        isle.stand(landing.x, landing.z + 14)
        isle.go(0.2)
        isle.engine.ask(.build)
        let heard = isle.go(5), when = heard.indices.filter { !heard[$0].isEmpty }, all = Array(heard.joined())
        #expect(isle.engine.fires.count == 2)
        #expect(all.filter { $0 == .clack }.count == Laying.stones.count && all.filter { $0 != .clack } == [.wood, .light] && all.last == .light, "\(all)")
        #expect((25...41).contains(when[0]) && abs(Double(when.last! - when[0]) / 30 - Laying.seconds + Laying.fall) < 0.05, "after \(when) frames")

        // And there is nothing to hear where there may not be one.
        isle.engine.ask(.build)
        #expect(isle.go(3).joined().isEmpty)
        #expect(isle.engine.fires.count == 2)
    }

    /// **An axe is heard as it is made**: the stick off their back, the stone into the end of it, and then the cord
    /// every time that it goes round, and as it is pulled tight.
    @Test func anAxeIsHeardAsItIsMade() throws {
        let isle = try Isle(), landing = isle.terrain.landing
        isle.stand(landing.x, landing.z + 14)
        isle.go(0.2)
        isle.engine.ask(.make(.axe))
        let heard = isle.go(6), when = heard.indices.filter { !heard[$0].isEmpty }, all = Array(heard.joined())
        #expect(all == [.wood, .clack] + Array(repeating: .cord, count: 5), "\(all)")
        let times = when.map { Double($0 - when[0]) / 30 }, cord = times.dropFirst(2)
        #expect(abs(times[1] - Making.stone) < 0.05 && cord.allSatisfy { Making.cord.contains($0) }, "\(times)")
        #expect(zip(cord, cord.dropFirst()).allSatisfy { $1 - $0 > 0.3 } && abs(cord.last! - Making.cord.upperBound) < 0.1, "\(times)")
    }

    /// Wood knocks on wood, when their hands get there; and one that was out catches.
    @Test func aStickIsHeardGoingOnAFire() throws {
        let isle = try Isle(), home = try #require(isle.engine.fires.first)
        func feed(after seconds: Double) -> [Noise] {
            isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: seconds, isNight: false, now: Date())
            isle.stand(home.x + 1.5, home.z)
            isle.go(0.2)
            isle.engine.ask(.feed(home.id))
            let heard = isle.go(4)
            #expect(heard[0].isEmpty, "not before they have bent down")
            return work(heard)
        }
        #expect(feed(after: 300) == [.feed])
        #expect(feed(after: FireRules.full) == [.light])
        // It is full, and nothing has been done to it.
        isle.engine.driver.rekindle()
        #expect(feed(after: 0).isEmpty)
    }

    /// When they have gone up to it and their hands are there, and then they take it apart. One that is
    /// cold already does not hiss.
    @Test(arguments: [(0.0, true), (FireRules.full, false)]) func aFirePutOutHisses(after seconds: Double, does isBurning: Bool) throws {
        let isle = try Isle(), landing = isle.terrain.landing
        isle.stand(landing.x, landing.z + 14)
        isle.go(0.2)
        isle.engine.ask(.build)
        isle.go(5)
        isle.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: seconds, isNight: false, now: Date())
        isle.go(0.1)
        isle.engine.ask(.putOut(try #require(isle.engine.fires.last).id))
        let heard = isle.go(6), all = work(heard)
        #expect(isle.engine.fires.count == 1)
        #expect(heard[0].isEmpty, "not before they are there")
        let first: [Noise] = isBurning ? [.hiss, .wood] : [.wood], stones = [Noise](repeating: .clack, count: Laying.stones.count)
        #expect(all == first + stones, "\(all)")

        // The last one stays, and says nothing.
        isle.stand(landing.x, landing.z)
        isle.go(0.2)
        isle.engine.ask(.putOut(try #require(isle.engine.fires.first).id))
        #expect(isle.go(3).joined().isEmpty)
    }

    /// They lay one, are to take it apart again, and walk off before either is done. It has never burnt:
    /// it neither catches nor hisses.
    @Test(arguments: [0.2, 2.0]) func whatHasNeverBurntDoesNotHiss(offAfter seconds: Double) throws {
        let isle = try Isle(), landing = isle.terrain.landing
        isle.stand(landing.x, landing.z + 14)
        isle.go(0.2)
        isle.engine.ask(.build)
        isle.go(0.1)
        isle.engine.ask(.putOut(try #require(isle.engine.fires.last).id))
        let before = isle.go(seconds)
        #expect(isle.engine.fires.count == 1 && isle.engine.player.errands.count == 2)
        isle.engine.write { $0.input = SIMD2(0, -1) }
        let all = (before + isle.go(2)).joined()
        #expect(all.contains(.clack) && !all.contains(.light) && !all.contains(.hiss), "\(all)")
    }

    // MARK: - Ears

    /// Every frame, from where the player is and the way the picture faces.
    @Test func theEarsAreWhereThePlayerIs() throws {
        let isle = try Isle(), landing = isle.terrain.landing, out = IslandDefinition.farshore02.outlook
        func ear(looking heading: Double) throws -> SoundMix.Ear {
            isle.engine.write { $0.heading = heading }
            isle.go(2)
            return try #require(isle.sound.ears.last)
        }
        isle.stand(landing.x + 3, landing.z)
        let left = try ear(looking: out - .pi / 2), right = try ear(looking: out + .pi / 2)
        #expect(left.sea.side < -0.5 && right.sea.side > 0.5)
        #expect(abs(try #require(left.fire).away - 3) < 0.01)
        #expect(left.height > 0)
        #expect(left.swimming == 0)

        let spring = try #require(isle.engine.forage.first { $0.kind == .spring })
        isle.stand(spring.x + 2, spring.z)
        isle.go(1.0 / 30)
        #expect(abs(try #require(isle.sound.ears.last?.spring).away - 2) < 0.01)
    }

    @Test func theHourIsHeardAsItIsSeen() throws {
        let isle = try Isle()
        isle.go(1)
        #expect(try #require(isle.sound.ears.last).hour < 0.01)
        isle.go(300, by: 0.1)
        #expect(abs(try #require(isle.sound.ears.last).hour - 301 / SessionClock.dayLength) < 0.002)
        let title = try Isle(opening: .title)
        title.go(1)
        #expect(title.sound.ears.last?.hour == title.engine.cinema.hour)
    }

    /// The nearer to going out, the more it is heard through water. Not on the way
    /// back to the title.
    @Test func aboutToGoOutTheEarsSwim() throws {
        let isle = try Isle(), driver = isle.engine.driver
        isle.go(0.1)
        while driver.state.value(of: driver.state.lowest) > 0.04 {
            #expect(isle.sound.ears.last?.swimming == 0)
            driver.step(playerX: 0, playerZ: 0, playerHeight: 100, dt: 10, isNight: true, now: Date())
        }
        #expect(!driver.state.isDead)
        isle.go(0.1)
        #expect(try #require(isle.sound.ears.last).swimming > 0.5)
        isle.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        isle.go(0.2)
        #expect(isle.sound.ears.last?.swimming == 0)
    }
}
