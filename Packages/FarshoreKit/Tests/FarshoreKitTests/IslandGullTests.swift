import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// The gulls on the real island, with somebody else on it.
///
/// What they do is tested where it is decided, in `GullsTests`, and what that looks like in `GullBodyTests`. This is about what they are
/// told, and whether what is to be seen and heard is what has become of it.
@MainActor
@Suite(.fewAtATime)
struct IslandGullTests: DrivesAnIsland {
    private func flock(_ wilds: Wilds, _ n: Int) -> [Gull] { wilds.gulls.filter { $0.flock == n } }
    /// In front of the first of the flocks, one of which is up already, as there always is.
    private func ashore(_ away: Double) throws -> Wilds {
        let wilds = try wilds()
        wilds.engine.fauna.settle(dawn: Date(timeIntervalSinceReferenceDate: 0), hour: 0.3, among: wilds.engine.obstacles, camps: [])
        try wilds.stand(away, from: wilds.middle(ofFlock: 0))
        wilds.isle.frame()
        return wilds
    }

    // MARK: - What is to be seen

    /// **What is to be seen is where they are**, on the sand and in the air, and nothing else is.
    @Test func everyOneOfThemIsThere() throws {
        let wilds = try ashore(24), birds = try #require(wilds.engine.fauna.birds)
        #expect(wilds.gulls.count == 17 && birds.bodies.count == 17 && birds.root.parent != nil && !birds.root.isHidden)
        var off: Float = 0, seen: Set<Int> = [], wrong = 0, isUp = false, isDown = false
        wilds.isle.wait(60) {
            let eye = wilds.engine.camera.simdWorldPosition
            for (one, body) in zip(wilds.gulls, birds.bodies) {
                let at = body.node.simdWorldPosition, meant = SIMD3(Float(one.place.x), Float(one.height), Float(one.place.y))
                // While it folds its wings, those are what says how high it is.
                if one.isAloft || one.isStanding { off = max(off, simd_distance(at, meant)) }
                if one.isAloft || one.isStanding, body.node.isHidden != (simd_distance(meant, eye) > (one.isAloft ? GullBody.onTheWing : GullBody.onFoot).gone) { wrong += 1 }
                if !body.node.isHidden { seen.insert(one.id) }
                if one.isAloft { isUp = true } else { isDown = true }
            }
            return false
        }
        #expect(off < 0.01 && wrong == 0, "\(off) m, \(wrong) of them seen or not seen by mistake")
        #expect(seen.count >= 9 && isUp && isDown, "\(seen.count) of them")
    }

    /// Everything about them has been in a picture before anybody sees one: the first time that the graphics chip meets a thing it stops for a moment.
    @Test func nothingAboutThemIsNewWhenSomebodyLooks() throws {
        let wilds = try wilds(isShown: false), birds = try #require(wilds.engine.fauna.birds)
        for _ in 0..<(IslandEngine.framesUnseen - 1) {
            wilds.isle.frame()
            let eye = wilds.engine.camera.simdWorldPosition
            let isThere = birds.bodies.allSatisfy { body in
                let all = [body.node, body.stands.root, body.stands.near, body.stands.far, body.flies.root, body.flies.near, body.flies.far]
                return all.allSatisfy { !$0.isHidden } && simd_distance(body.node.simdWorldPosition, eye) < 5
            }
            #expect(!birds.root.isHidden && isThere)
        }
        for _ in 0..<3 { wilds.isle.frame() }
        for (one, body) in zip(wilds.gulls, birds.bodies) {
            let at = body.node.simdWorldPosition
            #expect(simd_distance(SIMD2(Double(at.x), Double(at.z)), one.place) < 0.01 && abs(simd_length(body.node.simdWorldTransform.columns.0) - 1) < 1e-4)
            #expect(body.stands.root.isHidden != body.flies.root.isHidden)
        }
    }

    /// Both of their skins are lit as people are, and for that they ask where the sun is. Through open wings it shines as bright as it is.
    @Test func theirFeathersKnowWhereTheSunIs() throws {
        let wilds = try wilds(), birds = try #require(wilds.engine.fauna.birds)
        func told(_ hour: Double, _ paint: SCNMaterial) throws -> (sun: SIMD3<Float>, key: Float) {
            wilds.engine.wake(now: wilds.engine.wallClock().addingTimeInterval(-hour * SessionClock.dayLength))
            wilds.isle.frame()
            let sun = try #require(paint.value(forKey: "coatSun") as? NSValue).scnVector4Value, key = try #require(paint.value(forKey: "coatKey") as? NSValue).scnVector4Value
            #expect(simd_distance(SIMD3(Float(sun.x), Float(sun.y), Float(sun.z)), SkyState(timeOfDay: hour).key) < 0.02, "at \(hour)")
            return (SIMD3(Float(sun.x), Float(sun.y), Float(sun.z)), Float(key.x))
        }
        for paint in [birds.plumage.stands, birds.plumage.flies] {
            let morning = try told(0.1, paint), noon = try told(0.36, paint), night = try told(0.86, paint)
            #expect(simd_distance(morning.sun, noon.sun) > 0.3)
            #expect(noon.key > 0.5 && night.key < 0.2 * noon.key, "\(noon.key) and \(night.key)")
        }
    }

    /// They look round now and then, and each of them when it likes.
    @Test func theyDoNotLookRoundAsOne() throws {
        let wilds = try ashore(16), birds = try #require(wilds.engine.fauna.birds), head = try #require(birds.bodies[0].model.stands.bone("head"))
        var alike = 0, pairs = 0
        wilds.isle.wait(8) {
            let calm = zip(wilds.gulls, birds.bodies).filter { one, _ in if case .stands = one.doing { one.flock == 0 } else { false } }.map { $0.1.stands.bones[head].simdOrientation }
            for (i, one) in calm.enumerated() {
                for other in calm[..<i] {
                    pairs += 1
                    if abs((one.inverse * other).angle) < 0.002 { alike += 1 }
                }
            }
            return false
        }
        #expect(pairs > 100 && Double(alike) < 0.3 * Double(pairs), "\(alike) of \(pairs)")
    }

    /// The wind that they stand in is the one that the leaves move in.
    @Test func itIsTheSameWindForAll() throws {
        let wilds = try ashore(16)
        var winds: [SIMD2<Float>] = []
        wilds.engine.scene.rootNode.enumerateHierarchy { node, _ in
            for material in node.geometry?.materials ?? [] {
                if let wind = (material.value(forKey: "windClock") as? NSValue)?.scnVector4Value { winds.append(SIMD2(Float(wind.z), Float(wind.w))) }
            }
        }
        #expect(winds.count > 5 && winds.allSatisfy { simd_distance($0, SIMD2<Float>(Breeze.way)) < 1e-4 }, "\(winds.count) things in the wind")
    }

    // MARK: - What they notice

    /// **They know what stands on the beach, and where somebody lives**, as every day begins.
    @Test func theyAreToldWhatIsInTheirWay() throws {
        let wilds = try ashore(30), fauna = wilds.engine.fauna, places = IslandDefinition.farshore02.flocks[0].places
        for day in 0..<6 {
            let dawn = Date(timeIntervalSinceReferenceDate: Double(day) * SessionClock.dayLength), camp = places[0].sand
            fauna.settle(dawn: dawn, hour: 0.3, among: wilds.engine.obstacles, camps: [camp])
            let near = flock(wilds, 0).map { simd_distance($0.place, camp) }.min() ?? 0
            #expect(near > 14, "day \(day): one of them \(near) m from a camp")
            // A rock in the middle of every one of their places.
            var obstacles = wilds.engine.obstacles
            for place in places { obstacles.add(Obstacle(x: place.sand.x, z: place.sand.y, radius: 1.6)) }
            fauna.settle(dawn: dawn, hour: 0.3, among: obstacles, camps: [])
            let on = flock(wilds, 0).filter { !$0.isAloft }.map { one in places.map { simd_distance($0.sand, one.place) }.min() ?? 0 }.min() ?? 0
            #expect(on > 1.9, "day \(day): one of them stands in a rock, \(on) m from the middle of it")
        }
    }

    /// **Whoever walks up to them puts them to flight**, first one and then all of it, and hears every one of them go. The other flocks stay where they are.
    @Test func whoeverWalksUpToThemPutsThemToFlight() throws {
        let wilds = try ashore(22), others = [1, 2, 3].map { n in flock(wilds, n).filter(\.isAloft).count }
        let there = flock(wilds, 0).filter { !$0.isAloft }.count
        wilds.sound.rewind()
        #expect(there >= 3)
        wilds.engine.write { $0.input = SIMD2(0, 0.6) }
        #expect(wilds.isle.wait(16) { flock(wilds, 0).allSatisfy { $0.isAloft } } != nil, "they let them come")
        wilds.isle.wait(1) { false }
        let wings = wilds.sound.sources(of: .wings).compactMap { $0 }, near = wings.filter { $0.away < 25 }
        #expect(near.count == there, "\(near)")
        for n in 1...3 { #expect(flock(wilds, n).filter { $0.isAloft }.count <= others[n - 1] + 1) }
    }

    /// And whoever stands there and looks at them does not.
    @Test func whoeverStandsStillIsNoTrouble() throws {
        let wilds = try ashore(13)
        var most = 0
        wilds.isle.wait(25) {
            most = max(most, flock(wilds, 0).filter(\.isAloft).count)
            return false
        }
        // Now and then one of them flies a round.
        #expect(most <= 1, "\(most) of them")
    }

    /// Whoever is on the title only stands there.
    @Test func onlyWhoeverIsAboutIsNoticed() throws {
        for framing in [Cinema.Framing.title, .follow] {
            let wilds = try wilds(opening: framing), first = flock(wilds, 0)[0].place
            wilds.engine.player.place(x: first.x + 2, z: first.y + 1, facing: 0, on: wilds.isle.terrain)
            wilds.isle.wait(2) { false }
            #expect(flock(wilds, 0).allSatisfy { $0.isAloft } == (framing == .follow))
        }
    }

    /// **An axe sends them up**, and so does a tree that comes down, from much farther away.
    @Test func whatIsLoudFrightensThem() throws {
        let wilds = try ashore(30), middle = wilds.middle(ofFlock: 0), fauna = wilds.engine.fauna
        fauna.hear(.chopping, at: middle + SIMD2(40, 0))
        #expect(flock(wilds, 0).filter { $0.isStanding }.count >= 3)
        fauna.hear(.tree, at: middle + SIMD2(40, 0))
        #expect(wilds.isle.wait(2) { flock(wilds, 0).allSatisfy { $0.isAloft } } != nil)
    }

    /// **Whoever throws a spear has them all in the air**, wherever they throw it to.
    @Test func aSpearThatIsThrownSendsThemUp() throws {
        let wilds = try ashore(18), engine = wilds.engine
        // Away from them.
        let back = engine.player.facing + .pi
        engine.player.place(x: wilds.isle.place.x, z: wilds.isle.place.y, facing: back, on: wilds.isle.terrain)
        engine.write { $0.heading = back }
        wilds.isle.wait(0.5) { false }
        engine.ask(.aim)
        try #require(wilds.isle.wait(4) { engine.player.isReady } != nil, "they never drew back")
        #expect(flock(wilds, 0).filter { $0.isAloft }.count <= 1)
        engine.ask(.letGo)
        #expect(wilds.isle.wait(3) { flock(wilds, 0).allSatisfy { $0.isAloft } } != nil)
    }

    // MARK: - What there is to hear

    /// **Every call comes from a gull that is there.**
    @Test func everyCallComesFromAGull() throws {
        let wilds = try ashore(20), isle = wilds.isle
        wilds.sound.rewind()
        var heard = 0, off = 0.0
        isle.wait(100) {
            let calls = wilds.sound.sources(of: .gull)
            for call in calls.dropFirst(heard) {
                guard let call else { off = .infinity; continue }
                off = max(off, wilds.gulls.map { abs(simd_distance($0.place, isle.place) - call.away) }.min() ?? .infinity)
            }
            heard = calls.count
            return false
        }
        #expect(heard > 3 && off < 0.5, "\(heard) calls, \(off) m from any of them")
    }

    // MARK: - Another day

    /// Whoever wakes up finds them on the shore, whatever has happened to them.
    @Test func anotherDayTheyAreOnTheShore() throws {
        let wilds = try ashore(20)
        wilds.engine.fauna.hear(.tree, at: wilds.isle.place)
        wilds.isle.wait(3) { false }
        #expect(wilds.gulls.contains { $0.isAloft })
        wilds.engine.wake(now: wilds.engine.wallClock())
        for (n, flock) in wilds.isle.terrain.definition.flocks.enumerated() {
            let ashore = self.flock(wilds, n).filter { $0.isStanding && $0.minds == nil }, sands = flock.places.map(\.sand)
            #expect(ashore.count == flock.many - 1 && ashore.allSatisfy { gull in sands.contains { simd_distance($0, gull.place) < 5 } })
        }
    }

    /// The night that somebody sleeps through goes by in a few seconds. Nobody sees or hears the gulls in it.
    @Test func whoeverSleepsDoesNotNoticeThem() throws {
        let sound = Recorder(), site = try done(sound: sound), engine = site.engine, birds = try #require(engine.fauna.birds)
        #expect(!birds.root.isHidden)
        engine.ask(.sleep(try #require(site.shelters.all.first).id))
        try #require(site.isle.wait(20) { engine.night?.isAsleep == true } != nil)
        sound.rewind()
        site.isle.frame()
        let asleep = engine.fauna.gulls.all
        #expect(birds.root.isHidden)
        site.isle.wait(3) { false }
        #expect(birds.root.isHidden && engine.fauna.gulls.all.map { $0.place } == asleep.map { $0.place })
        #expect(sound.sources(of: .gull).isEmpty && sound.sources(of: .wings).isEmpty)
        try #require(site.isle.wait(30) { engine.night?.isAsleep != true } != nil)
        site.isle.frame()
        #expect(!birds.root.isHidden)
    }
}
