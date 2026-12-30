import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The deer on the real island, with somebody else on it.
///
/// What they do is tested where it is decided, in `WildlifeTests`, and what that looks like in `DeerBodyTests`. This is about what they are
/// told, and whether what is to be seen and heard is what has become of it.
@MainActor
@Suite(.fewAtATime)
struct IslandDeerTests: DrivesAnIsland {
    private func isRunning(_ one: Deer) -> Bool { if case .flees = one.doing { true } else { false } }

    private func areRunning(_ wilds: Wilds, _ herd: Int) -> Bool { wilds.deer.filter { $0.herd == herd }.allSatisfy(isRunning) }

    // MARK: - What is to be seen

    /// **What is to be seen is where they are**, on the ground, and nothing else is.
    @Test func everyOneOfThemIsThere() throws {
        let wilds = try wilds(), nodes = try #require(wilds.engine.fauna.nodes), terrain = wilds.isle.terrain
        #expect(wilds.deer.count == 9 && nodes.bodies.count == 9 && nodes.root.parent != nil && !nodes.root.isHidden)
        try wilds.stand(20, from: wilds.middle(of: 0))
        for _ in 0..<40 { wilds.isle.frame() }
        let eye = wilds.engine.camera.simdWorldPosition
        var seen = 0
        for (one, body) in zip(wilds.deer, nodes.bodies) {
            let at = body.node.simdWorldPosition, ground = terrain.height(atX: one.place.x, z: one.place.y)
            #expect(simd_distance(SIMD2(Double(at.x), Double(at.z)), one.place) < 0.01 && abs(Double(at.y) - ground) < 0.01)
            let away = simd_distance(at, eye)
            #expect(body.node.isHidden == (away > DeerBody.gone))
            if !body.node.isHidden { seen += 1 }
        }
        #expect(seen >= 3, "\(seen)")
    }

    /// Everything about them has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutThemIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), nodes = try #require(wilds.engine.fauna.nodes)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            #expect(!nodes.root.isHidden)
            #expect(nodes.bodies.allSatisfy { !$0.node.isHidden && !$0.pelt.near.isHidden && !$0.pelt.far.isHidden && simd_distance($0.node.simdWorldPosition, eye) < 5 })
        }
        for _ in 0..<3 { wilds.isle.frame() }
        #expect(nodes.bodies.allSatisfy { $0.pelt.near.isHidden != $0.pelt.far.isHidden })
        #expect(zip(wilds.deer, nodes.bodies).allSatisfy { simd_distance(SIMD2(Double($1.node.simdWorldPosition.x), Double($1.node.simdWorldPosition.z)), $0.place) < 0.01 && abs($1.node.simdScale.x - 1) < 1e-4 })
    }

    /// Their coat is lit as people are, and for that it asks where the sun is.
    @Test func theirCoatKnowsWhereTheSunIs() throws {
        let wilds = try wilds(), nodes = try #require(wilds.engine.fauna.nodes)
        func sun(_ hour: Double) throws -> SIMD3<Float> {
            wilds.engine.wake(now: wilds.engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            wilds.isle.frame()
            let told = try #require(nodes.coat.value(forKey: "coatSun") as? NSValue).scnVector4Value, sun = SIMD3(told.x, told.y, told.z)
            #expect(simd_distance(sun, SkyState(timeOfDay: hour).key) < 0.02, "at \(hour)")
            return sun
        }
        #expect(try simd_distance(sun(0.1), sun(0.6)) > 0.5)
    }

    // MARK: - What they notice

    /// **Whoever runs at them puts them to flight**, and hears it: one of them snorts, and then their hooves, from where they are.
    @Test func whoeverRunsAtThemPutsThemToFlight() throws {
        let wilds = try wilds(), herd = wilds.middle(of: 0)
        try wilds.stand(38, from: herd)
        for _ in 0..<10 { wilds.isle.frame() }
        #expect(!wilds.deer.contains(where: isRunning))
        wilds.sound.rewind()
        wilds.engine.write { $0.input = SIMD2(0, 1) }
        #expect(wilds.isle.wait(12) { areRunning(wilds, 0) } != nil, "they let them come")
        let off = simd_distance(wilds.middle(of: 0), wilds.isle.place)
        #expect(off > 12, "\(off) m")
        wilds.isle.wait(2) { false }
        #expect(simd_distance(wilds.middle(of: 0), wilds.isle.place) > off + 6)
        let snorts = wilds.sound.sources(of: .snort), hooves = wilds.sound.sources(of: .hooves)
        #expect(snorts.count == 1 && hooves.count > 3, "\(snorts.count) and \(hooves.count)")
        // Ahead of them, and as far away as they were.
        let snort = try #require(snorts.first ?? nil)
        #expect(abs(snort.away - off) < 14 && abs(snort.side) < 0.6, "\(snort) from \(off) m")
    }

    /// And whoever stands still there does not.
    @Test func whoeverStandsStillIsNoTrouble() throws {
        let wilds = try wilds()
        try wilds.stand(16, from: wilds.middle(of: 0))
        wilds.sound.rewind()
        wilds.isle.wait(8) { false }
        #expect(!wilds.deer.contains(where: isRunning))
        #expect(wilds.sound.sources(of: .snort).isEmpty && wilds.sound.sources(of: .hooves).isEmpty)
    }

    /// What a deer sees of somebody is how fast they get on. Whoever pushes against a rock face stands there, however hard they push.
    @Test func whoeverGetsNowhereIsNoTrouble() throws {
        let wilds = try wilds(), isle = wilds.isle, engine = wilds.engine
        // On this ledge there is no way on toward there.
        engine.player.place(x: 294, z: 206, facing: .pi, on: isle.terrain)
        engine.write { $0.heading = .pi }
        isle.wait(0.5) { false }
        engine.write { $0.input = SIMD2(0, 1) }
        isle.wait(3) { false }
        let stood = isle.place
        engine.fauna.pose([Deer(id: 0, kind: .doe, herd: 0, place: stood + SIMD2(12, 0), heading: 0, doing: .grazes(1e6))])
        isle.wait(4) { false }
        try #require(simd_distance(isle.place, stood) < 0.01 && simd_length(engine.player.velocity) > 2, "there they do get on")
        #expect(wilds.deer[0].fear == 0 && !isRunning(wilds.deer[0]), "\(wilds.deer[0])")
    }

    /// A deer that is so near that it would be gone in an instant.
    private func beside(_ wilds: Wilds) -> Deer {
        let place = wilds.isle.place + SIMD2(2.5, 0)
        return Deer(id: 0, kind: .doe, herd: 0, place: place, heading: 0, doing: .grazes(1e6))
    }

    /// **Nobody walks through a deer.** This one is right in front of them, and it is gone before they get any nearer.
    @Test func nobodyWalksThroughADeer() throws {
        let wilds = try wilds(), isle = wilds.isle, engine = wilds.engine
        try wilds.stand(20, from: isle.place)
        isle.wait(0.5) { false }
        let way = player(engine)
        engine.write { $0.input = SIMD2(0, 1) }
        isle.wait(0.5) { false }
        engine.fauna.pose([Deer(id: 0, kind: .buck, herd: 0, place: isle.place + way * 0.7, heading: 0, doing: .grazes(1e6))])
        var nearest = Double.infinity
        isle.wait(2) {
            nearest = min(nearest, simd_distance(isle.place, wilds.deer[0].place))
            return false
        }
        #expect(nearest > 0.6, "\(nearest) m")
        #expect(isRunning(wilds.deer[0]))
    }
    /// Which way they are facing.
    private func player(_ engine: IslandEngine) -> SIMD2<Double> { SIMD2(sin(engine.player.facing), cos(engine.player.facing)) }

    /// Whoever is on the title only stands there, and whoever has gone down is no trouble either.
    @Test func onlyWhoeverIsAboutIsNoticed() throws {
        let title = try wilds(opening: .title)
        title.engine.fauna.pose([beside(title)])
        title.isle.wait(2) { false }
        #expect(!title.deer.contains(where: isRunning) && title.deer.count == 1)

        let down = try wilds()
        down.engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: -100, dt: 1_000_000, isNight: true, now: Date())
        down.isle.wait(3) { false }
        down.engine.fauna.pose([beside(down)])
        down.isle.wait(2) { false }
        #expect(!down.deer.contains(where: isRunning))

        let about = try wilds()
        about.engine.fauna.pose([beside(about)])
        about.isle.wait(1) { false }
        #expect(about.deer.allSatisfy(isRunning))
    }

    /// **An axe is heard a long way.** They look up at the first stroke, and when the tree comes down they are off.
    @Test func whoeverCutsDownATreeIsHeard() throws {
        let wilds = try wilds(), isle = wilds.isle, engine = wilds.engine, trees = try #require(engine.woodcutting).trees
        let tree = try #require(trees.filter { tree in
            !isle.forage.contains { hypot($0.x - tree.thing.x, $0.z - tree.thing.z) < 6 } && !trees.contains { $0 != tree && hypot($0.thing.x - tree.thing.x, $0.thing.z - tree.thing.z) < 7 }
        }.min { $0.thing.scale < $1.thing.scale }), foot = SIMD2(tree.thing.x, tree.thing.z)
        try isle.stand(1.5, from: foot, close: tree.thing.girth + Obstacles.body + 0.05)
        // Farther off than anybody is noticed who does not walk about.
        let far = SIMD2(30.0, 0), away = SIMD2(70.0, 0)
        engine.fauna.pose([foot - far, foot + away].enumerated().map { Deer(id: $0, kind: .doe, herd: $0, place: $1, heading: 0, doing: .grazes(1e6)) })
        for _ in 0..<30 { isle.frame() }
        #expect(wilds.deer.allSatisfy { $0.doing != .looks(0) && $0.fear == 0 })
        engine.ask(.cutDown(tree.name))
        #expect(isle.wait(6) { engine.strokes == 1 } != nil)
        isle.frame()
        func looks(_ one: Deer) -> Bool { if case .looks = one.doing { true } else { false } }
        #expect(looks(wilds.deer[0]) && !looks(wilds.deer[1]), "\(wilds.deer.map(\.doing))")
        // At what they heard.
        #expect(wilds.deer[0].minds.map { simd_distance($0, foot) < 3 } == true)
        #expect(isle.wait(60) { engine.falls == 1 } != nil)
        #expect(isle.wait(1) { isRunning(wilds.deer[0]) } != nil)
        #expect(!isRunning(wilds.deer[1]))
    }

    // MARK: - From the title into the game

    /// How far one of them gets from one picture to the next in all that time, at the most.
    private func leap(_ isle: Isle, _ seconds: Double) -> Double {
        var most = 0.0, before = isle.engine.fauna.life.deer.map(\.place)
        isle.wait(seconds) {
            let now = isle.engine.fauna.life.deer.map(\.place)
            for (a, b) in zip(before, now) { most = max(most, simd_distance(a, b)) }
            before = now
            return false
        }
        return most
    }

    /// **Whoever goes from the title into the game has the deer in view all the way there**, and none of them is all at once somewhere else. The
    /// second time neither.
    @Test func onTheWayIntoTheGameNobodyIsPutSomewhereElse() throws {
        let wilds = try wilds(opening: .title)
        for time in ["first", "second"] {
            wilds.engine.write { ($0.framing, $0.glide) = (.follow, 2) }
            let most = leap(wilds.isle, 3)
            #expect(wilds.engine.cinema.isPlaying && most < 0.4, "the \(time) time one of them gets \(most) m on from one picture to the next")
            wilds.engine.write { ($0.framing, $0.glide) = (.title, 0) }
            wilds.isle.wait(0.5) { false }
        }
    }

    /// The title is always at the same hour, whatever the hour was when the game was left. So are they.
    @Test func onTheTitleTheyAreWhereTheyAreAtThatHour() throws {
        let wilds = try wilds(), herd = wilds.isle.terrain.definition.herds[0], left = 0.55
        try #require(simd_distance(herd.place(at: left), herd.place(at: Cinema.titleHour)) > 30, "they are at the same place at both hours")
        wilds.engine.wake(now: wilds.engine.wallClock().addingTimeInterval(-left * SessionClock.dayLength))
        wilds.engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: left, among: .none, camps: [])
        wilds.isle.wait(0.5) { false }
        let before = simd_distance(wilds.middle(of: 0), herd.place(at: Cinema.titleHour))
        try #require(before > 24, "they are there already")
        wilds.engine.write { ($0.framing, $0.glide) = (.title, 0) }
        wilds.isle.wait(0.2) { false }
        let off = simd_distance(wilds.middle(of: 0), herd.place(at: Cinema.titleHour))
        #expect(!wilds.engine.cinema.isPlaying && off < 24, "\(off) m, and \(before) before")
    }

    /// The first picture of the title already has them where they are with somebody living there.
    @Test func theyKnowFromTheStartWhereSomebodyLives() throws {
        let site = try done(at: { terrain, _ in terrain.definition.herds[0].place(at: 0) }), home = SIMD2(site.place.x, site.place.z)
        let engine = makeEngine(site.isle.terrain, camp: site.camp, opening: .title, isDressed: true)
        let near = engine.fauna.life.deer.map { simd_distance($0.place, home) }.sorted()
        #expect(near.count == 9 && near[0] >= DeerGround.shy, "\(near)")
    }

    /// Whoever opens the game on another day finds them somewhere else.
    @Test func onAnotherDayTheyAreSomewhereElse() throws {
        let terrain = try island()
        func places(on day: Int) -> [SIMD2<Double>] {
            IslandEngine(terrain: terrain, store: nil, worldID: nil, isDressed: false, opening: .title, dawn: Date(timeIntervalSinceReferenceDate: Double(day))).fauna.life.deer.map(\.place)
        }
        let one = places(on: 40), again = places(on: 40), other = places(on: 41)
        #expect(one == again && zip(one, other).allSatisfy { simd_distance($0, $1) > 0.2 })
    }

    // MARK: - Another day

    private func isWhereTheDayBegins(_ wilds: Wilds) -> Bool {
        wilds.deer.allSatisfy { simd_distance($0.place, wilds.isle.terrain.definition.herds[$0.herd].place(at: 0)) < 24 && $0.fear == 0 }
    }

    /// Whoever wakes up finds them where the day begins, whatever has happened to them.
    @Test func anotherDayTheyAreWhereItBegins() throws {
        let wilds = try wilds()
        try wilds.stand(20, from: wilds.middle(of: 0))
        wilds.engine.write { $0.input = SIMD2(0, 1) }
        wilds.isle.wait(6) { false }
        wilds.engine.write { $0.input = .zero }
        #expect(!isWhereTheDayBegins(wilds))
        wilds.engine.wake(now: wilds.engine.wallClock())
        #expect(isWhereTheDayBegins(wilds))
    }

    /// **No morning is like the one before it**, however short the day was. Whoever sleeps the night through has one of a quarter of an hour, and whoever
    /// passes out has less.
    @Test func noMorningIsLikeTheOneBefore() throws {
        let wilds = try wilds(), dawn = wilds.engine.wallClock()
        var last = wilds.deer.map(\.place)
        for minutes in [0.0, 1, 6, 21] {
            wilds.engine.wake(now: dawn + minutes * 60)
            let now = wilds.deer.map(\.place), ways = zip(last, now).map { simd_distance($0, $1) }
            // One of them may well come to stand where it stood before. In three thousand mornings all of them together were never nearer than 2.7 m.
            #expect(ways.reduce(0, +) / Double(ways.count) > 1, "after \(minutes) minutes they stand where they stood the morning before")
            last = now
        }
    }

    /// The night that somebody sleeps through goes by in a few seconds. Nobody sees or hears the deer race about in it, and in the morning they are
    /// where they would be.
    @Test func whoeverSleepsDoesNotNoticeThem() throws {
        let sound = Recorder(), site = try done(sound: sound), engine = site.engine, nodes = try #require(engine.fauna.nodes), herds = site.isle.terrain.definition.herds
        #expect(!nodes.root.isHidden)
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        // Up to the last moment there is one beside them that has just taken fright.
        for _ in 0..<400 where engine.night?.isAsleep != true {
            engine.fauna.pose([Deer(id: 0, kind: .doe, herd: 0, place: site.isle.place + SIMD2(2.5, 0), heading: 0, doing: .grazes(1e6))])
            sound.rewind()
            site.isle.frame()
        }
        #expect(engine.night?.isAsleep == true)
        sound.rewind()
        site.isle.frame()
        let asleep = engine.fauna.life.deer.map(\.place)
        #expect(nodes.root.isHidden)
        site.isle.wait(3) { false }
        #expect(nodes.root.isHidden && engine.fauna.life.deer.map(\.place) == asleep)
        #expect(sound.sources(of: .snort).isEmpty && sound.sources(of: .hooves).isEmpty, "\(sound.sources(of: .snort).count) snorts")
        #expect(site.isle.wait(30) { engine.night?.isAsleep != true } != nil)
        site.isle.frame()
        let deer = engine.fauna.life.deer, home = SIMD2(site.place.x, site.place.z)
        #expect(!nodes.root.isHidden && deer.count == 9)
        #expect(deer.allSatisfy { simd_distance($0.place, herds[$0.herd].place(at: 0)) < 30 }, "\(deer.map(\.place))")
        #expect(deer.allSatisfy { simd_distance($0.place, home) >= DeerGround.shy })
    }

    /// Somebody has built where a group of them comes to eat at dawn. They wake up there, and it is not in their way.
    @Test func whereSomebodyLivesTheyKeepAway() throws {
        let site = try done(at: { terrain, _ in terrain.definition.herds[0].place(at: 0) }), home = SIMD2(site.place.x, site.place.z)
        site.engine.wake(now: site.engine.wallClock())
        site.isle.frame()
        let near = site.engine.fauna.life.deer.map { simd_distance($0.place, home) }.sorted()
        #expect(near.count == 9 && near[0] >= DeerGround.shy && near[2] < DeerGround.afar + 14, "\(near)")
        site.isle.wait(6) { false }
        #expect(!site.engine.fauna.life.deer.contains(where: isRunning))
    }

    /// **As long as a fire burns there they keep away, and once it is out they come back.** Nobody lives there any more.
    @Test func onceAFireIsOutTheyComeBack() throws {
        let terrain = try island(), camp = try camp(), place = terrain.definition.herds[0].place(at: 0)
        try camp.store.place(kind: .campfire, x: place.x, z: place.y, worldID: camp.worldID, now: Date(timeIntervalSinceNow: -50))
        let isle = try Isle(makeEngine(terrain, camp: camp, isDressed: true), terrain, forage(on: terrain)), engine = isle.engine
        isle.keepTime()
        isle.pace = IslandEngine.maxFrameSeconds
        func nearest() -> Double { engine.fauna.life.deer.map { simd_distance($0.place, place) }.min() ?? 0 }
        let came = isle.wait(75) { nearest() < DeerGround.shy - 1 }
        #expect(came == nil, "one of them comes there after \(came ?? 0) s")
        engine.driver.step(playerX: 5_000, playerZ: 5_000, playerHeight: 100, dt: FireRules.full, isNight: false, now: isle.today)
        #expect(engine.driver.hearths.allSatisfy { $0.isOut })
        #expect(isle.wait(150) { nearest() < DeerGround.shy - 10 } != nil, "the nearest one is \(nearest()) m from there")
    }

    /// With nothing to look at they are there all the same, and do the same.
    @Test func withoutAPictureOfThemTheyAreThereAllTheSame() throws {
        let terrain = try island(), engine = try makeEngine(terrain), renderer = frames()
        #expect(engine.fauna.nodes == nil && engine.fauna.life.deer.count == 9)
        for n in 1...20 { engine.renderer(renderer, updateAtTime: Double(n) / 30) }
        let place = SIMD2(engine.player.worldX, engine.player.worldZ)
        engine.fauna.pose([Deer(id: 0, kind: .buck, herd: 0, place: place + SIMD2(2.5, 0), heading: 0, doing: .grazes(1e6))])
        for n in 21...40 { engine.renderer(renderer, updateAtTime: Double(n) / 30) }
        #expect(engine.fauna.life.deer.allSatisfy(isRunning))
    }
}
