import Foundation
import simd
import Testing
@testable import FarshoreKit

/// Hares and traps: which one goes into which, and when.
struct HareTrapTests {
    private static let middle = SIMD2(150.0, 150.0), picture = 1.0 / 30
    private static let set = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// So far from there, and open that way.
    private static func trap(_ off: SIMD2<Double> = SIMD2(2, 1), from home: SIMD2<Double> = middle, open yaw: Double = 0.6, isShut: Bool = false, _ n: Int = 1) -> Trap {
        Trap(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", n))!, place: Trap.Place(x: home.x + off.x, z: home.y + off.y, yaw: yaw), since: set, isShut: isShut)
    }
    /// The meadow, or the island, with those on it.
    private static func ground(_ traps: [Trap], on ground: DeerGround = HaresTests.meadow, camps: [SIMD2<Double>] = []) -> DeerGround {
        var ground = ground
        ground.obstacles.built = traps.flatMap(\.obstacles)
        ground.camps = camps
        return ground
    }
    private static func middle(of trap: Trap) -> SIMD2<Double> { SIMD2(trap.place.x, trap.place.z) }
    private static func isIn(_ trap: Trap, _ hare: Hare) -> Bool { if case .isCaught(trap.id) = hare.doing { true } else { false } }

    /// What goes on round those traps for so long, with somebody standing there or walking, and whatever comes down stays down. `nil` ends it.
    /// - Returns: which of them have come down, and after how many seconds.
    @discardableResult
    private static func live(_ hares: inout Hares, _ traps: inout [Trap], seconds: Double, picture: Double = picture, now: Date, on ground: DeerGround, somebody: (Hares, Double) -> Wildlife.Somebody?, each: (Hares) -> Bool = { _ in true }) -> [(trap: UUID, at: Double)] {
        var down: [(trap: UUID, at: Double)] = []
        for n in 0..<Int(seconds / picture) {
            let at = Double(n) * picture
            for id in hares.step(picture, near: somebody(hares, at), traps: traps, now: now + at, on: ground) {
                down.append((id, at))
                for i in traps.indices where traps[i].id == id { traps[i].isShut = true }
            }
            if !each(hares) { break }
        }
        return down
    }

    // MARK: - Nobody there

    /// **It happens while nobody is there,** and at once: one of them is in it, and the other one is not.
    @Test func itGoesInWhileNobodyIsThere() {
        var traps = [Self.trap()]
        let ground = Self.ground(traps), due = TrapRules.due(traps[0])
        var hares = Hares([Self.middle, Self.middle + SIMD2(3, 0)], day: 1, on: ground)
        #expect(Self.live(&hares, &traps, seconds: 60, now: due - 61, on: ground) { _, _ in nil }.isEmpty)
        #expect(Self.live(&hares, &traps, seconds: 30, now: due, on: ground) { _, _ in nil }.map(\.at) == [0])
        #expect(hares.all.filter { Self.isIn(traps[0], $0) }.count == 1)
        #expect(hares.all.contains { Self.isIn(traps[0], $0) && $0.place == Self.middle(of: traps[0]) && $0.speed == 0 })
    }

    /// **One that has been taken is back by the real clock,** because a trap goes by that: a day later, also if there has been no picture since. Then it can go in there itself, and at
    /// once. Nobody gets it sooner by putting the clock back, and nobody waits longer for it.
    @Test(arguments: [0, -5_000.0]) func oneThatWasTakenIsBackInTime(putBack: Double) {
        var traps = [Self.trap()], begin = TrapRules.due(traps[0]) - 900
        let ground = Self.ground(traps)
        var hares = Hares([Self.middle], day: 1, on: ground)
        func look(_ seconds: Double) -> Bool { !Self.live(&hares, &traps, seconds: 0.1, now: begin + seconds, on: ground) { _, _ in nil }.isEmpty }
        #expect(!look(0))
        hares.take(0)
        #expect(!look(SessionClock.dayLength - 60) && hares.all[0].isGone, "it was time for that trap long ago, but there is none yet")
        begin += putBack
        #expect(!look(SessionClock.dayLength - 60) && hares.all[0].isGone)
        #expect(look(SessionClock.dayLength + 1) == (putBack == 0) && !hares.all[0].isGone)
    }

    /// Somebody who is so far away sees nothing of it. Whoever is nearer would see it disappear from the grass.
    @Test func whoIsFarAwaySeesNothingOfIt() {
        for (far, isUnseen) in [(HareRules.unseen + 8, true), (HareRules.unseen - 8, false)] {
            var traps = [Self.trap()]
            let ground = Self.ground(traps), due = TrapRules.due(traps[0])
            var hares = Hares([Self.middle], day: 1, on: ground)
            #expect(Self.live(&hares, &traps, seconds: 0.1, now: due, on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, far), speed: 0) }.isEmpty != isUnseen, "\(far) m")
        }
    }

    /// Nor does it happen at once for somebody who sees the trap and not the hare, or the hare and not the trap. Something would vanish there, or come down over nothing.
    @Test(arguments: [true, false]) func whoSeesOneOfTheTwoSeesIt(isTheTrap: Bool) {
        var traps = [Self.trap()]
        let trap = traps[0], ground = Self.ground(traps)
        var hares = Hares([Self.middle], day: 1, on: ground)
        let (near, far) = isTheTrap ? (trap.middle, hares.all[0].place) : (hares.all[0].place, trap.middle), eye = near + simd_normalize(near - far) * (HareRules.unseen - 0.5)
        #expect(simd_distance(eye, far) > HareRules.unseen + 0.2)
        #expect(Self.live(&hares, &traps, seconds: 0.1, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: eye, speed: 0) }.isEmpty)
    }

    /// None that is being carried off or lies there, and none that lives somewhere else.
    @Test func onlyOneThatLivesThereAndIsAbout() {
        var traps = [Self.trap()]
        let ground = Self.ground(traps), due = TrapRules.due(traps[0])
        var hares = Hares([Self.middle, Self.middle + SIMD2(3, 0), Self.middle + SIMD2(0, 60)], day: 1, on: ground)
        hares.take(0)
        hares.strike(1)
        #expect(Self.live(&hares, &traps, seconds: 90, now: due, on: ground) { _, _ in nil }.isEmpty)
        // **It waits for them.** There is one again a day later.
        let down = Self.live(&hares, &traps, seconds: SessionClock.dayLength, now: due, on: ground) { _, _ in nil }
        #expect(down.count == 1 && Self.isIn(traps[0], hares.all[0]) && down[0].at > SessionClock.dayLength - 92, "\(down)")
    }

    /// Where somebody lives no hare comes any more, whenever the trap was set.
    @Test func whereSomebodyLivesNothingComes() {
        var traps = [Self.trap()]
        let at = Self.middle(of: traps[0])
        for (far, comes) in [(HareRules.shy - 1, false), (HareRules.shy + 1, true)] {
            let ground = Self.ground(traps, camps: [at + SIMD2(far, 0)])
            var hares = Hares([Self.middle], day: 1, on: ground)
            traps[0].isShut = false
            #expect(Self.live(&hares, &traps, seconds: 5, now: TrapRules.due(traps[0]), on: ground) { _, _ in nil }.isEmpty != comes, "somebody lives \(far) m from it")
        }
    }

    // MARK: - Before their eyes

    /// **Whoever keeps away sees it go in:** to the mouth in hops, a look round, in, and a bite. It never goes through the sticks, and it is not in there from one picture to the next.
    @Test(arguments: [0.0, 1.3, 2.5, 3.7, 5.1]) func whoKeepsAwaySeesItGoIn(open yaw: Double) throws {
        for (n, off) in [SIMD2(2.0, 1.0), SIMD2(-1.5, 2.5), SIMD2(0.5, -3)].enumerated() {
            var traps = [Self.trap(off, open: yaw)], trail: [(at: SIMD2<Double>, doing: Hare.Doing, speed: Double)] = []
            let trap = traps[0], ground = Self.ground(traps)
            var hares = Hares([Self.middle], day: n, on: ground)
            let down = Self.live(&hares, &traps, seconds: 120, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 22), speed: 0) } each: { hares in
                trail.append((trap.own(hares.all[0].place), hares.all[0].doing, hares.all[0].speed))
                return !Self.isIn(trap, hares.all[0])
            }
            #expect(down.count == 1 && down[0].at > 2 && down[0].at < 60, "\(down.map(\.at)) s, open to \(yaw)")
            // Where it was each time that it came into the square that the cage stands on, or went out of it.
            let half = Trap.half, within = trail.map { abs($0.at.x) < half && abs($0.at.y) < half }
            let over = zip(trail.indices, within).filter { $0.0 > 0 && within[$0.0 - 1] != $0.1 }.map { trail[$0.0].at }
            #expect(over.count == 1 && abs(over[0].x) < 0.12 && over[0].y > half - 0.05, "over its edge at \(over)")
            #expect(zip(trail, trail.dropFirst()).allSatisfy { simd_distance($0.at, $1.at) < 1.2 * HareRules.hop * Self.picture }, "it is somewhere else all at once")
            // It looks before it goes in, and it eats in there.
            let entry = try #require(within.firstIndex(of: true))
            #expect(trail[..<entry].suffix(60).contains { if case .listens = $0.doing { abs($0.at.x) < 0.2 && $0.at.y > half + 0.2 } else { false } })
            let eats = trail[entry...].filter { if case .nibbles = $0.doing { simd_length($0.at) < 0.1 } else { false } }.count
            #expect((20...90).contains(eats), "it eats in there for \(eats) pictures")
        }
    }

    /// **However few pictures there are, it gets to the middle of it** and does not go round and round in there. The longest step is the longest one that the game takes.
    @Test(arguments: [IslandEngine.maxFrameSeconds, 1 / 13.0, 1 / 30.0, 1 / 120.0]) func howeverFewPicturesThereAre(picture: Double) {
        var long: [String] = []
        for n in 0..<24 {
            let trap = Self.trap(SIMD2(sin(Double(n)), cos(Double(n))) * 2.5, open: Double(n) * 0.9), ground = Self.ground([trap])
            var traps = [trap], under = 0.0, hares = Hares([Self.middle], day: n, on: ground)
            let down = Self.live(&hares, &traps, seconds: 120, picture: picture, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 22), speed: 0) } each: { hares in
                if trap.covers(hares.all[0].place) { under += picture }
                return !Self.isIn(trap, hares.all[0])
            }
            if down.isEmpty || under > 3 { long.append("\(n): \(under) s") }
        }
        #expect(long.isEmpty, "\(long.count) of 24: \(long.prefix(6))")
    }

    /// Whoever comes too near frightens it off, and the trap stays as it is. Once they have gone it goes in after all.
    @Test func whoComesTooNearFrightensItOff() {
        for stage in 0..<3 {
            var traps = [Self.trap()]
            let trap = traps[0], ground = Self.ground(traps), due = TrapRules.due(trap)
            var hares = Hares([Self.middle], day: 1, on: ground), came: Double?
            /// On its way there, right before it, and looking round there.
            func isFar(_ hare: Hare) -> Bool {
                let own = trap.own(hare.place)
                return switch stage { case 0: simd_length(own) < 1.6; case 1: own.y > 0.6 && own.y < 1.2 && abs(own.x) < 0.3; default: if case .listens = hare.doing { simd_length(own) < 1.1 } else { false } }
            }
            let down = Self.live(&hares, &traps, seconds: 60, now: due, on: ground) { hares, at in
                if came == nil, at > 1, isFar(hares.all[0]) { came = at }
                // At a run, from twenty metres away.
                let gone = came.map { min((at - $0) * 5, 16) } ?? 0
                return .init(place: Self.middle + SIMD2(0, 20 - gone), speed: gone > 0 && gone < 16 ? 5 : 0)
            }
            #expect(came != nil && down.isEmpty && !traps[0].isShut, "stage \(stage): \(down)")
            #expect(simd_distance(hares.all[0].place, Self.middle(of: trap)) > 5)
            #expect(Self.live(&hares, &traps, seconds: 1, now: due + 60, on: ground) { _, _ in nil }.count == 1)
        }
    }

    /// **One that does not find its way home does not come for it either:** somebody has lit a fire where it ran. It is back when nobody sees that, and then there is one in there.
    @Test func oneThatCannotGetHomeDoesNotComeForIt() {
        var traps = [Self.trap()], ground = Self.ground(traps)
        let due = TrapRules.due(traps[0]), watch = Self.middle - SIMD2(0, 25)
        var hares = Hares([Self.middle], day: 1, on: ground)
        // Somebody runs at it before it is time, and looks on from farther away then.
        Self.live(&hares, &traps, seconds: 12, now: due - 12, on: ground, somebody: { _, at in
            at < 6 ? .init(place: Self.middle - SIMD2(0, 12 - 2 * at), speed: 2 * LocomotionRules.walkSpeed) : .init(place: watch, speed: 0)
        })
        let off = hares.all[0].place
        ground.camps = [(off + Self.middle) / 2]
        #expect(simd_distance(off, Self.middle) > 2 * HareRules.shy + 1 && TrapRules.isWild(traps[0], on: ground), "it is only \(simd_distance(off, Self.middle)) m away")
        #expect(Self.live(&hares, &traps, seconds: 240, now: due, on: ground, somebody: { _, _ in .init(place: watch, speed: 0) }).isEmpty)
        #expect(Self.live(&hares, &traps, seconds: 1, now: due + 240, on: ground, somebody: { _, _ in nil }).count == 1)
    }

    /// Nor does it go there with somebody near the trap. They would only see it turn back again and again.
    @Test func withSomebodyAtTheTrapItStaysAway() {
        var traps = [Self.trap(SIMD2(4, 0))], nearest = Double.infinity
        let trap = traps[0], ground = Self.ground(traps), at = Self.middle(of: trap)
        var hares = Hares([Self.middle], day: 1, on: ground)
        // It does not notice them from where it is.
        let down = Self.live(&hares, &traps, seconds: 90, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: at + SIMD2(9, 0), speed: 0) } each: { hares in
            nearest = min(nearest, simd_distance(hares.all[0].place, trap.spot(0, 0.9)))
            return true
        }
        #expect(down.isEmpty && nearest > 0.5, "it was \(nearest) m from its mouth")
    }

    /// **Where something lies before the mouth of it, it tries a few times and goes on eating then,** and does not run up and down beside it all day.
    @Test func whereItDoesNotGetInItGoesOnEating() {
        var traps = [Self.trap()], ground = Self.ground(traps), eats = 0.0
        let due = TrapRules.due(traps[0]), front = traps[0].spot(0, Trap.half + 0.55), watch = Self.middle - SIMD2(0, 25)
        ground.obstacles.built += (0..<8).map { let way = Double($0) * .pi / 4; return Obstacle(x: front.x + 0.25 * cos(way), z: front.y + 0.25 * sin(way), radius: 0.25) }
        var hares = Hares([Self.middle], day: 1, on: ground)
        let down = Self.live(&hares, &traps, seconds: 120, now: due, on: ground, somebody: { _, _ in .init(place: watch, speed: 0) }) { all in
            if case .nibbles = all.all[0].doing { eats += Self.picture }
            return true
        }
        #expect(down.isEmpty && eats > 20, "it eats for \(eats) s of 120")
    }

    /// **Once it is under the cage there is no way back.** It jumps up, and the stick is gone.
    @Test func whoFrightensOneThatIsInThereHasCaughtIt() {
        var traps = [Self.trap()], inside: Double?
        let trap = traps[0], ground = Self.ground(traps)
        var hares = Hares([Self.middle], day: 1, on: ground)
        let down = Self.live(&hares, &traps, seconds: 60, now: TrapRules.due(trap), on: ground) { hares, at in
            if inside == nil, simd_length(trap.own(hares.all[0].place)) < 0.15 { inside = at }
            return .init(place: Self.middle + SIMD2(0, inside == nil ? 22 : 6), speed: 0)
        }
        #expect(inside != nil && down.count == 1 && down[0].at - inside! < 0.15, "\(down) s, and it was in there after \(inside ?? 0)")
        #expect(simd_length(trap.own(hares.all[0].place)) < 0.3)
        // The same if something comes down there.
        var others = [Self.trap()], again = Hares([Self.middle], day: 1, on: ground), isHeard = false
        Self.live(&again, &others, seconds: 60, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 22), speed: 0) } each: { simd_length(trap.own($0.all[0].place)) > 0.15 }
        again.hear(.tree, at: Self.middle + SIMD2(0, 22))
        Self.live(&again, &others, seconds: 0.2, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 22), speed: 0) }
        isHeard = others[0].isShut
        #expect(isHeard && simd_length(trap.own(again.all[0].place)) < 0.3)
    }

    /// From wherever it was under there it is in the middle with a leap, and not from one picture to the next.
    @Test func itLeapsIntoTheMiddle() {
        var traps = [Self.trap()], isUnder = false, most = 0.0
        let trap = traps[0], ground = Self.ground(traps)
        var hares = Hares([Self.middle], day: 1, on: ground), was = hares.all[0].place
        Self.live(&hares, &traps, seconds: 60, now: TrapRules.due(trap), on: ground) { hares, _ in
            isUnder = isUnder || simd_length(trap.own(hares.all[0].place)) < 0.38
            return .init(place: Self.middle + SIMD2(0, isUnder ? 6 : 22), speed: 0)
        } each: { hares in
            (most, was) = (max(most, simd_distance(hares.all[0].place, was)), hares.all[0].place)
            return true
        }
        #expect(traps[0].isShut && hares.all[0].place == trap.middle && most < HareRules.leap * Self.picture + 0.01, "\(most) m from one picture to the next")
    }

    /// What is going on when one of them has just got to the mouth of it, with somebody looking on from far away. That one is not in there yet.
    private static func atTheMouth(_ homes: [SIMD2<Double>], of traps: inout [Trap], on ground: DeerGround) throws -> (hares: Hares, id: Int) {
        var hares = Hares(homes, day: 1, on: ground), id: Int?
        let trap = traps[0], front = trap.spot(0, Trap.half + 0.55)
        live(&hares, &traps, seconds: 90, now: TrapRules.due(trap), on: ground, somebody: { _, _ in .init(place: middle + SIMD2(0, 24), speed: 0) }) { all in
            id = all.all.first { simd_distance($0.place, front) < 0.2 }?.id
            return id == nil
        }
        return (hares, try #require(id, "none of them has come"))
    }

    /// One that a spear hits before it is in there goes nowhere. The other one that lives there goes then.
    @Test func whenOneIsHitTheOtherOneGoes() throws {
        var traps = [Self.trap()]
        let trap = traps[0], ground = Self.ground(traps)
        var (hares, id) = try Self.atTheMouth([Self.middle, Self.middle + SIMD2(3, 1)], of: &traps, on: ground)
        hares.strike(id)
        let down = Self.live(&hares, &traps, seconds: 120, now: TrapRules.due(trap) + 90, on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 24), speed: 0) }
        #expect(down.count == 1 && !Self.isIn(trap, hares.all[id]) && hares.all.contains { Self.isIn(trap, $0) })
    }

    /// Somebody takes the trap down, or there is another hare in it by now, when one is about to go in there. It goes on eating.
    @Test(arguments: [false, true]) func whenThereIsNoneToGoIntoItGoesOnEating(isShut: Bool) throws {
        var traps = [Self.trap()], most = 0.0
        let trap = traps[0], ground = Self.ground(traps)
        var (hares, id) = try Self.atTheMouth([Self.middle, Self.middle + SIMD2(3, 1)], of: &traps, on: ground)
        if isShut { traps[0].isShut = true } else { traps = [] }
        let down = Self.live(&hares, &traps, seconds: 60, now: TrapRules.due(trap) + 90, on: Self.ground(traps)) { _, _ in .init(place: Self.middle + SIMD2(0, 24), speed: 0) } each: { all in
            most = max(most, Double(all.all.filter(\.isGone).count))
            return true
        }
        #expect(down.isEmpty && most == 0 && hares.all.filter { $0.trap != nil }.count == (isShut ? 1 : 0))
        if !isShut { #expect(hares.all[id].trap == nil && !hares.all[id].isGone) }
    }

    /// Of two that live side by side one goes, and the other one goes on with what it was at.
    @Test func onlyOneOfThemGoes() {
        var traps = [Self.trap()], most = 0
        let trap = traps[0], ground = Self.ground(traps)
        var hares = Hares([Self.middle, Self.middle + SIMD2(3, 1)], day: 1, on: ground)
        let down = Self.live(&hares, &traps, seconds: 90, now: TrapRules.due(trap), on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 24), speed: 0) } each: { hares in
            most = max(most, hares.all.filter { simd_length(trap.own($0.place)) < 0.45 }.count)
            return true
        }
        #expect(down.count == 1 && most == 1 && hares.all.filter { Self.isIn(trap, $0) }.count == 1)
    }

    // MARK: - In it

    /// It stays in there, whatever goes on round it and however near somebody comes. Nobody hits it with a spear.
    @Test func itStaysInThere() {
        var traps = [Self.trap(isShut: true)], pictures = 0
        let trap = traps[0], ground = Self.ground(traps), at = Self.middle(of: trap)
        var hares = Hares([Self.middle], day: 1, on: ground)
        for racket in [DeerRules.Racket.tree, .spear, .chopping, .digging] { hares.hear(racket, at: at + SIMD2(0, 2)) }
        Self.live(&hares, &traps, seconds: 60, now: Self.set, on: ground) { _, seconds in .init(place: at + SIMD2(0, abs(30 - seconds) + 1), speed: 1) } each: { hares in
            guard Self.isIn(trap, hares.all[0]), hares.all[0].place == at else { return false }
            pictures += 1
            return true
        }
        #expect(pictures == 1_800, "only for \(pictures) pictures")
        #expect(hares.all[0].parts(on: ground.terrain).isEmpty && !hares.all[0].isDown && hares.nearest(to: at) == nil)
    }

    /// **Whoever has it has it.** It is gone from the trap in the very next picture, and from the grass for a day.
    @Test func whoHasTakenItOutHasIt() {
        var traps = [Self.trap(isShut: true)]
        let ground = Self.ground(traps)
        var hares = Hares([Self.middle], day: 1, on: ground)
        Self.live(&hares, &traps, seconds: 1, now: Self.set, on: ground) { _, _ in .init(place: Self.middle + SIMD2(0, 1), speed: 0) }
        #expect(Self.isIn(traps[0], hares.all[0]))
        traps[0].isShut = false
        hares.step(Self.picture, near: .init(place: Self.middle + SIMD2(0, 1), speed: 0), traps: traps, now: Self.set, on: ground)
        #expect(hares.all[0].isGone)
        Self.live(&hares, &traps, seconds: SessionClock.dayLength - 5, now: Self.set - 9e5, on: ground) { _, _ in nil }
        #expect(hares.all[0].isGone)
        Self.live(&hares, &traps, seconds: 10, now: Self.set - 9e5, on: ground) { _, _ in nil }
        #expect(!hares.all[0].isGone)
        // And so it is if the whole trap is not there any more.
        var others = [Self.trap(isShut: true)]
        Self.live(&hares, &others, seconds: 1, now: Self.set, on: ground) { _, _ in nil }
        #expect(Self.isIn(others[0], hares.all[0]))
        hares.step(Self.picture, near: nil, traps: [], now: Self.set, on: ground)
        #expect(hares.all[0].isGone)
    }

    /// **There is one in every trap that is down,** when the game is opened, in the morning, and when the other one has slept. It is the one that lives nearest to it, if that is not
    /// somewhere else already.
    @Test func thereIsOneInEveryTrapThatIsShut() {
        let homes = [Self.middle, Self.middle + SIMD2(3, 0), Self.middle + SIMD2(0, 60)]
        var traps = [Self.trap(SIMD2(3.5, 1), isShut: true), Self.trap(SIMD2(1, 62), isShut: true, 2)]
        let ground = Self.ground(traps)
        var hares = Hares(homes, day: 1, on: ground)
        for day in 1...3 {
            #expect(Self.live(&hares, &traps, seconds: 0.1, now: Self.set, on: ground) { _, _ in nil }.isEmpty, "that is nothing new")
            #expect(Self.isIn(traps[0], hares.all[1]) && Self.isIn(traps[1], hares.all[2]) && !hares.all[0].isGone, "day \(day): \(hares.all.map(\.doing))")
            hares.settle(day: day + 1, on: ground)
        }
        // The one whose place it is has been taken. Then it is the other one that is in there.
        hares.take(1)
        Self.live(&hares, &traps, seconds: 0.1, now: Self.set, on: ground) { _, _ in nil }
        #expect(Self.isIn(traps[0], hares.all[0]))
        // And nothing happens where there are none at all.
        var none = Hares([], day: 1, on: ground)
        #expect(none.step(Self.picture, near: nil, traps: traps, now: Self.set, on: ground).isEmpty)
    }

    // MARK: - On the island

    /// **They find their way in wherever somebody can set one up,** and with somebody watching from where they do not mind them. Also where a rock stands beside it.
    @MainActor @Test(arguments: [3, 6]) func theyFindTheirWayInOnTheIsland(day: Int) {
        let island = HaresTests.island, homes = island.terrain.definition.hares, places = TrappingTests.places()
        var slow: [String] = [], whose = Set<Int>()
        for (k, place) in places.enumerated() {
            let trap = Trap(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", k + 1))!, place: place, since: Self.set, isShut: false), ground = Self.ground([trap], on: island)
            let round = Double(k) * 2, from = Wildlife.Somebody(place: trap.middle + SIMD2(sin(round), cos(round)) * 30, speed: 0)
            var traps = [trap], hares = Hares(homes, day: day * 11 + k, on: ground)
            let down = Self.live(&hares, &traps, seconds: 75, now: TrapRules.due(trap), on: ground) { _, _ in from } each: { !$0.all.contains { Self.isIn(trap, $0) } }
            if let who = hares.all.first(where: { Self.isIn(trap, $0) }) { whose.insert(who.id) }
            if down.isEmpty { slow.append("\(place)") }
        }
        #expect(places.count > 150 && whose.count == homes.count && slow.isEmpty, "not at \(slow.count) of \(places.count), \(slow.prefix(3)), and who lives there: \(whose.sorted())")
    }
}
