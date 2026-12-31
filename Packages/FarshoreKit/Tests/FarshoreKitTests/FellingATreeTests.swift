import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Somebody cuts down a tree: from when they are asked to until its logs lie there, and what is left to
/// walk into.
///
/// How they strike it is in `WoodcuttingTests`, and what there is to see of the tree in `TimberNodesTests`.
@MainActor
struct FellingATreeTests {
    /// Two trees in a meadow, and somebody with an axe.
    @MainActor private final class Glade {
        static let frame = 1.0 / 60
        let terrain = Ground.flat(), player = PlayerNode(), harness: Harness, woodcutting: Woodcutting, greenery: Greenery
        let trees = [Tree(name: 7, thing: IslandThing(kind: .tall, x: 32, z: 32, turn: 1, scale: 1.6, variant: 0)),
                     Tree(name: 9, thing: IslandThing(kind: .tall, x: 34.5, z: 32, turn: 2, scale: 2, variant: 0))]
        var obstacles: Obstacles
        /// Where they look, and what it must not come down on.
        var looking = 0.0, spared: [SIMD2<Double>] = []
        /// Whether what is written down is safe, and what was.
        var isSafe = true
        private(set) var records: [FelledTree] = [], tried = 0
        private(set) var events: [(what: Woodcutting.Event, at: Int)] = []
        private(set) var pictures = 0

        var strokes: Int { events.filter { $0.what == .strikes }.count }
        func has(_ event: Fall.Event) -> Bool { events.contains { $0.what == .falls(event) } }
        /// The first of the two, and how many strokes it takes.
        var tree: Tree { trees[0] }
        var many: Int { FellingRules.strokes(for: tree.thing.scale) }

        /// - Parameter felled: what was cut down here before, by somebody whose camp was there.
        init(after felled: [FelledTree] = [], near camp: SIMD2<Double> = SIMD2(32, 20)) throws {
            let props = try #require(Handy.island), person = try #require(Person(.woman, in: .module))
            harness = try #require(Harness(props, on: person, in: .module))
            harness.show(.none, tools: [.axe])
            person.harness = harness
            player.wear(person)
            greenery = Greenery(things: trees.map(\.thing), terrain: terrain, props: props, in: .module)
            woodcutting = try #require(Woodcutting(trees, props, among: greenery, on: terrain))
            obstacles = Obstacles(trees.map(\.thing.obstacle))
            if !felled.isEmpty { woodcutting.lay(felled, near: camp, among: &obstacles) }
            player.place(x: 32, z: 31.1, facing: 0, on: terrain)
            go(0.3)
        }

        /// How many trees there are to be seen in the meadow.
        var standing: Int { (Mirror(reflecting: greenery).descendant("plants") as? [Any])?.count ?? 0 }

        func cutDown(_ tree: Tree? = nil) { woodcutting.begin((tree ?? self.tree).name, by: player) }

        func go(_ seconds: Double, input: SIMD2<Double> = .zero, until isSo: () -> Bool = { false }) {
            for _ in 0..<max(Int((seconds / Self.frame).rounded()), 1) {
                player.step(input: input, heading: 0, dt: Self.frame, terrain: terrain, obstacles: obstacles)
                let eye = SIMD3(Float(player.worldX), 51.7, Float(player.worldZ) - 4)
                let news = woodcutting.step(player, looking: looking, dt: Self.frame, eye: eye, sky: SkyState(timeOfDay: 0.3), sparing: spared, among: &obstacles) { record in
                    tried += 1
                    if isSafe { records.append(record) }
                    return isSafe
                }
                events += news.map { ($0, pictures) }
                pictures += 1
                if isSo() { return }
            }
        }

        /// Whether somebody could stand in the middle of it.
        func isOpen(_ log: FelledTree.Log) -> Bool { obstacles.isClear(x: log.x, z: log.z, radius: Obstacles.body - 0.02) }

        /// How far they are from the middle of a log that lies there, to the side of it.
        func aside(_ log: FelledTree.Log) -> Double {
            let off = SIMD2(player.worldX - log.x, player.worldZ - log.z)
            return abs(off.x * cos(log.yaw) - off.y * sin(log.yaw))
        }
    }

    /// **From the first stroke to the last log.** So many strokes as it takes, then it falls, and it is one
    /// thing after the other.
    @Test func theyCutDownATree() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(30) { glade.has(.settles) && glade.player.errands.isEmpty }
        #expect(glade.strokes == glade.many && glade.has(.settles), "\(glade.strokes) strokes: \(glade.events)")
        let last = try #require(glade.events.last { $0.what == .strikes }).at, falls = try #require(glade.events.first { $0.what == .falls(.cracks) }).at
        #expect(falls >= last && glade.events.filter { $0.what != .strikes }.allSatisfy { $0.at >= last }, "it falls before they are through")
        // And the axe is where it was.
        #expect(glade.player.errands.isEmpty && (glade.player.person?.hands?.strokes?.drawn ?? 0) == 0)
        #expect(glade.woodcutting.trees == [glade.trees[1]], "it can be cut down again")
        glade.cutDown()
        glade.go(1)
        #expect(glade.player.errands.isEmpty && glade.strokes == glade.many)
    }

    /// **The edge goes in where the notch is**, with every stroke: into the roof of it, which gets higher.
    @Test func theyStrikeTheNotch() throws {
        let glade = try Glade()
        glade.cutDown()
        var off: [Float] = [], high: [Float] = []
        for n in 1..<glade.many {
            glade.go(20) { glade.strokes == n }
            let there = try #require(glade.player.edge).last, edge = glade.harness.axe.simdConvertPosition(SIMD3(Axe.edge, Axe.head, 0), to: nil)
            off.append(simd_distance(edge, there))
            high.append(there.y)
        }
        #expect(off.allSatisfy { $0 < 0.04 }, "\(off)")
        #expect(zip(high, high.dropFirst()).allSatisfy { $1 > $0 }, "\(high)")
    }

    /// **It is written down with the last stroke and not before**, once, and with all that there is to know
    /// of it. Whoever closes the game while it falls finds it lying there.
    @Test func itIsWrittenDownWithTheLastStroke() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(30) { glade.strokes == glade.many - 1 }
        #expect(glade.records.isEmpty)
        glade.go(3) { glade.strokes == glade.many }
        let record = try #require(glade.records.first)
        #expect(record.tree == glade.tree.name && !glade.has(.touches))
        #expect(abs(simd_distance(record.mark, SIMD2(32, 32)) - 0.75) < 0.1, "\(record.mark)")
        glade.go(8) { glade.has(.settles) }
        #expect(glade.records.count == 1 && glade.tried == 1)
        #expect(record.logs.count == left(in: glade) - 1, "a stump, and so many logs: \(record.logs)")
        let along = SIMD2(sin(record.way), cos(record.way))
        for (n, log) in record.logs.compactMap({ $0 }).enumerated() { #expect(simd_dot(SIMD2(log.x - 32, log.z - 32), along) > 0.6 + Double(n), "\(log) and it fell to \(record.way)") }
    }

    /// **If it cannot be kept it stands**, with its notch. They go on, and every stroke tries again.
    @Test func whatCannotBeKeptDoesNotHappen() throws {
        let glade = try Glade()
        glade.isSafe = false
        glade.cutDown()
        glade.go(40) { glade.strokes == glade.many + 2 }
        #expect(glade.tried == 3 && glade.woodcutting.trees.count == 2 && glade.events.allSatisfy { $0.what == .strikes })
        #expect(glade.player.isFelling)
        glade.isSafe = true
        glade.go(12) { glade.has(.settles) }
        #expect(glade.strokes == glade.many + 3 && glade.records.count == 1 && glade.has(.settles))
    }

    /// Whoever walks off and comes back goes on where they were.
    @Test func theNotchStays() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { glade.strokes == 4 }
        glade.go(1.5, input: SIMD2(0, -1))
        #expect(!glade.player.isFelling)
        let done = glade.strokes
        glade.go(1)
        glade.cutDown()
        glade.go(20) { glade.has(.touches) }
        #expect(glade.strokes == glade.many && done < glade.many, "\(done) and then \(glade.strokes) of \(glade.many)")
    }

    /// Told to stop while the last stroke is on its way, they have struck it all the same, and it falls. They watch
    /// that like anybody else.
    @Test func theLastStrokeCounts() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { glade.strokes == glade.many - 1 }
        glade.go(0.95)
        glade.player.stop()
        glade.go(2) { glade.strokes == glade.many }
        let struck = glade.pictures
        glade.go(8) { glade.player.errands.isEmpty }
        #expect(Double(glade.pictures - struck) * Glade.frame > 2.8, "they turn away after \(Double(glade.pictures - struck) * Glade.frame) s")
        glade.go(8) { glade.has(.settles) }
        #expect(glade.strokes == glade.many && glade.has(.settles) && glade.player.errands.isEmpty)
    }

    /// **What becomes of it is worked out once**, although they still turn when they have come round to another
    /// side of it, and every picture has them strike it from a little farther round.
    @Test func itIsWorkedOutOnce() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { glade.strokes == glade.many - 1 }
        glade.player.stop()
        glade.go(6) { glade.player.errands.isEmpty }
        func notch() -> String? { Mirror(reflecting: glade.woodcutting).descendant("asked", "some", "mark", "some").map { "\($0)" } }
        let one = notch()
        // On its other side, with one stroke to go.
        glade.player.place(x: 32.9, z: 32.4, facing: 0, on: glade.terrain)
        glade.go(0.5)
        glade.cutDown()
        var others: Set<String> = []
        glade.go(12) {
            if let now = notch(), now != one { others.insert(now) }
            return glade.strokes == glade.many
        }
        #expect(one != nil && glade.strokes == glade.many && others.count == 1, "\(others.count) times")
        #expect(try #require(glade.records.first).mark.x > 32.4, "and it broke behind the other notch: \(glade.records)")
    }

    /// **They watch it fall for as long as nobody wants anything else of them.** Whoever is asked for something then
    /// puts the axe away and goes about it.
    @Test func nobodyWaitsForThemToWatchIt() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { !glade.records.isEmpty }
        glade.go(0.4)
        #expect(!glade.player.errands.isEmpty)
        glade.player.see(to: Errand(act: .gather, spot: SIMD2(glade.player.worldX, glade.player.worldZ + 0.5), edge: 0))
        let asked = glade.pictures
        glade.go(6) { glade.player.errands.first?.isReached == true }
        #expect(glade.player.errands.first?.act == .gather && Double(glade.pictures - asked) * Glade.frame < 2.4, "after \(Double(glade.pictures - asked) * Glade.frame) s")
    }

    // MARK: - Which way

    /// **Where they look when there is one stroke left.** From then on it is being worked out, which takes
    /// longer than there is for a picture: nobody is to wait for it with the last stroke.
    @Test func itFallsWhereTheyLook() throws {
        for (isLate, way) in [(false, 0.5), (true, -0.6)] {
            let glade = try Glade()
            glade.looking = 0.7
            // Nobody gets to it in time.
            if isLate { glade.woodcutting.workshop.suspend() }
            glade.cutDown()
            glade.go(20) { glade.strokes == glade.many - 1 }
            glade.go(0.9)
            if !isLate { glade.woodcutting.workshop.sync {} }
            glade.looking = -0.4
            glade.go(3) { !glade.records.isEmpty }
            if isLate { glade.woodcutting.workshop.resume() }
            let record = try #require(glade.records.first)
            #expect(abs(record.way - way) < 0.16, "to \(record.way), and not \(way)")
        }
    }

    /// Whoever goes round it and puts a fire where it was to fall has it fall somewhere else.
    @Test func itIsWorkedOutAgainWhenTheyComeBack() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { glade.strokes == glade.many - 1 }
        glade.go(0.3)
        glade.go(0.6, input: SIMD2(0, -1))
        glade.go(1.5)
        try #require(glade.records.isEmpty)
        glade.spared = [SIMD2(31.6, 35)]
        glade.cutDown()
        glade.go(12) { !glade.records.isEmpty }
        let record = try #require(glade.records.first), along = SIMD2(sin(record.way), cos(record.way)), off = glade.spared[0] - SIMD2(32, 32)
        #expect(abs(off.x * along.y - off.y * along.x) > 1.5, "it falls to \(record.way), on what is theirs")
    }

    /// **And what was worked out for the time before does not count any more**, although it only gets done now,
    /// because there was so much else to do.
    @Test func whatGetsDoneTooLateDoesNotCount() throws {
        let glade = try Glade(), workshop = glade.woodcutting.workshop, first = DispatchSemaphore(value: 0), later = DispatchSemaphore(value: 0)
        workshop.suspend()
        glade.cutDown()
        glade.go(20) { glade.strokes == glade.many - 1 }
        glade.go(0.3)
        workshop.async {
            first.signal()
            later.wait()
        }
        glade.go(0.6, input: SIMD2(0, -1))
        glade.go(1.5)
        glade.spared = [SIMD2(31.6, 35)]
        glade.cutDown()
        glade.go(6) { glade.player.errands.first?.isBegun == true }
        glade.go(0.2)
        workshop.resume()
        first.wait()
        glade.go(12) { !glade.records.isEmpty }
        later.signal()
        let record = try #require(glade.records.first), along = SIMD2(sin(record.way), cos(record.way)), off = glade.spared[0] - SIMD2(32, 32)
        #expect(abs(off.x * along.y - off.y * along.x) > 1.5, "it falls to \(record.way), on what is theirs")
    }

    // MARK: - What is in the way

    /// **A stump is as much in the way as the tree was, and so are its logs**, once they lie there. Nobody
    /// walks through them.
    @Test func nobodyWalksThroughWhatIsLeft() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(30) { !glade.records.isEmpty }
        let logs = try #require(glade.records.first).logs.compactMap { $0 }, size = glade.tree.thing.scale
        #expect(logs.allSatisfy(glade.isOpen), "there is something in the way where the tree is still in the air")
        glade.go(30) { glade.has(.settles) && glade.player.errands.isEmpty }
        // Up to the stump, on through it if they could.
        glade.player.place(x: 32.02, z: 30.6, facing: 0, on: glade.terrain)
        var nearest = Double.infinity
        for _ in 0..<150 {
            glade.go(Glade.frame, input: SIMD2(0, 1))
            nearest = min(nearest, hypot(glade.player.worldX - 32, glade.player.worldZ - 32))
        }
        #expect(nearest > glade.tree.thing.girth + 0.25, "\(nearest) m from the middle of the stump")
        // At every log from the side, along all of it.
        for log in logs {
            for along in stride(from: -0.55, through: 0.55, by: 0.11) {
                let at = SIMD2(log.x, log.z) + SIMD2(sin(log.yaw), cos(log.yaw)) * along * size * 0.6, side = SIMD2(cos(log.yaw), -sin(log.yaw))
                let from = at + side * 1.0
                glade.player.place(x: from.x, z: from.y, facing: 0, on: glade.terrain)
                // Straight at it. The stick goes by where the camera looks, and that is along z.
                let way = -side
                var least = Double.infinity
                for _ in 0..<25 {
                    glade.go(Glade.frame, input: SIMD2(-way.x, way.y))
                    least = min(least, glade.aside(log))
                }
                #expect(least > 0.3, "\(least) m from the middle of the log, \(along) along it")
            }
        }
    }

    /// The camera looks over a stump, and does not go through it. A tree it never looked over.
    @Test func theCameraSeesOverAStump() throws {
        let glade = try Glade()
        #expect(!glade.obstacles.isInStone(x: 32, z: 32, above: 0.5, margin: 0.3), "a trunk thins out for it")
        glade.cutDown()
        glade.go(30) { glade.has(.breaks) }
        // As near as that there is none of its logs.
        #expect(glade.obstacles.isInStone(x: 32, z: 32, above: 0.5, margin: 0.05))
        #expect(!glade.obstacles.isInStone(x: 32, z: 32, above: 1.5, margin: 0.3))
    }

    /// Its stump is all that there is of it to walk into where it stood.
    @Test func nothingElseIsThere() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(20) { !glade.records.isEmpty }
        let stump = try #require(Mirror(reflecting: glade.woodcutting).descendant("down", "some", "remains", "stumpInTheWay") as? Obstacle)
        #expect(stump.x == 32 && stump.z == 32 && stump.top < 1.5, "\(stump)")
        var others = glade.obstacles
        #expect(!others.isClear(x: 32, z: 32, radius: 0.1))
        others.remove(stump)
        #expect(others.isClear(x: 32, z: 32, radius: 0.1), "its trunk is still there")
    }

    /// **Nobody is caught under it.** Whoever has run to where a log comes down can walk off, and it is in
    /// the way from then on.
    @Test func nobodyIsCaughtUnderALog() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(30) { glade.has(.touches) }
        let log = try #require(glade.records.first?.logs.compactMap { $0 }.first)
        glade.player.place(x: log.x, z: log.z, facing: 0, on: glade.terrain)
        glade.go(8) { glade.has(.settles) }
        #expect(hypot(glade.player.worldX - log.x, glade.player.worldZ - log.z) < 0.05, "they were pushed off it")
        // Off to the side of it, and back.
        let side = SIMD2(cos(log.yaw), -sin(log.yaw))
        var most = 0.0
        for _ in 0..<60 {
            let before = SIMD2(glade.player.worldX, glade.player.worldZ)
            glade.go(Glade.frame, input: SIMD2(-side.x, side.y))
            most = max(most, hypot(glade.player.worldX - before.x, glade.player.worldZ - before.y))
        }
        #expect(glade.aside(log) > 0.9, "\(glade.aside(log)) m, and they cannot get away from it")
        #expect(most < LocomotionRules.walkSpeed * Glade.frame * 1.1, "they are thrown \(most) m off it")
        var least = Double.infinity
        for _ in 0..<60 {
            glade.go(Glade.frame, input: SIMD2(side.x, -side.y))
            least = min(least, glade.aside(log))
        }
        #expect(least > 0.3, "\(least)")
    }

    /// **Where its logs will lie is known from the last stroke on**, until they are in the way there. There is no moment in between, and it can be a long
    /// one if somebody stands right there.
    @Test func whereItsLogsWillLieIsKnownAllAlong() throws {
        let glade = try Glade()
        #expect(glade.woodcutting.coming.isEmpty)
        glade.cutDown()
        glade.go(30) { !glade.woodcutting.coming.isEmpty }
        let all = glade.woodcutting.coming, log = try #require(glade.records.first?.logs.compactMap { $0 }.first)
        #expect(all.count > 4 && all.contains { hypot($0.x - log.x, $0.z - log.z) < 0.3 }, "\(all.count) pieces")
        glade.player.place(x: log.x, z: log.z, facing: 0, on: glade.terrain)
        var most = 0
        func look() -> Bool {
            let coming = glade.woodcutting.coming
            most = max(most, all.filter { piece in !coming.contains(piece) && !glade.obstacles.near(SIMD2(piece.x, piece.z), within: 0.1).contains(piece) }.count)
            return false
        }
        glade.go(8) { look() || glade.has(.settles) }
        glade.go(1) { look() }
        #expect(most == 0, "\(most) of \(all.count) pieces of them")
        let left = glade.woodcutting.coming.count
        #expect(left > 0 && left < all.count, "\(left) of \(all.count) with somebody in the middle of one")
        glade.go(2, input: SIMD2(-cos(log.yaw), -sin(log.yaw))) { look() }
        #expect(most == 0 && glade.woodcutting.coming.isEmpty)
    }

    /// The next one can be begun while the last one is on its way, and what is left of both is in the way.
    @Test func theNextOneCanBeBegunAtOnce() throws {
        let glade = try Glade()
        glade.spared = [SIMD2(32, 34)]
        glade.cutDown()
        glade.go(30) { !glade.records.isEmpty }
        glade.player.place(x: 34.5, z: 31.1, facing: 0, on: glade.terrain)
        glade.cutDown(glade.trees[1])
        glade.go(40) { glade.records.count == 2 && glade.has(.settles) && glade.events.last?.what == .falls(.settles) }
        #expect(glade.records.count == 2 && glade.woodcutting.trees.isEmpty)
        for record in glade.records { for log in record.logs.compactMap({ $0 }) { #expect(!glade.isOpen(log), "one can walk through \(log) of \(record.tree)") } }
    }

    /// However soon it comes down after the last one: that one lies there then, and is in the way.
    @Test func theOneBeforeIsNotForgotten() throws {
        let glade = try Glade(), other = glade.trees[1]
        glade.spared = [SIMD2(32, 34)]
        // This one has had all of its strokes but one.
        glade.player.place(x: 34.5, z: 31.1, facing: 0, on: glade.terrain)
        glade.cutDown(other)
        glade.go(30) { glade.strokes == FellingRules.strokes(for: other.thing.scale) - 1 }
        glade.player.place(x: 32, z: 31.1, facing: 0, on: glade.terrain)
        glade.cutDown()
        glade.go(30) { glade.records.count == 1 }
        glade.player.place(x: 34.5, z: 31.1, facing: 0, on: glade.terrain)
        glade.cutDown(other)
        glade.go(10) { glade.records.count == 2 }
        #expect(glade.records.count == 2 && !glade.has(.breaks), "the first one is down already")
        glade.go(10) { glade.has(.settles) }
        for record in glade.records { for log in record.logs.compactMap({ $0 }) { #expect(!glade.isOpen(log), "one can walk through \(log) of \(record.tree)") } }
    }

    // MARK: - On another day

    /// How many shapes there are of what lies there, and stands there.
    private func left(in glade: Glade) -> Int {
        let nodes = glade.woodcutting.nodes
        return (nodes.childNodes + nodes.logs.childNodes).filter { !$0.isHidden && $0.geometry != nil }.count
    }

    /// **They come back tomorrow, and it is as they left it**: a stump where the tree was, its logs, and all of
    /// that as much in the way as it was. It is not to be cut down again.
    @Test func whatWasCutDownBeforeLiesThere() throws {
        let before = try Glade()
        before.cutDown()
        before.go(30) { before.has(.settles) }
        let glade = try Glade(after: before.records), logs = before.records[0].logs.compactMap { $0 }
        #expect(glade.woodcutting.trees == [glade.trees[1]])
        // In the first picture there is.
        #expect(left(in: glade) == left(in: before) && left(in: glade) == logs.count + 1)
        for log in logs { #expect(!glade.isOpen(log), "one can walk through \(log)") }
        #expect(!glade.obstacles.isClear(x: 32, z: 32, radius: 0.05) && glade.obstacles.isInStone(x: 32, z: 32, above: 0.5, margin: 0.3))
        glade.cutDown()
        glade.go(1)
        #expect(glade.player.errands.isEmpty && glade.events.isEmpty)
    }

    /// **Nobody waits for what they cannot see.** Of a tree far from their camp there is nothing yet when they
    /// come, and neither is the tree. As long as that is so, something is in the way where it stood.
    @Test func whatIsFarOffComesLater() throws {
        let before = try Glade()
        before.cutDown()
        before.go(30) { before.has(.settles) }
        let far = SIMD2(32.0, 32 - Double(Greenery.far) - 13)
        for camp in [far, far + SIMD2(0, 2)] {
            let glade = try Glade(after: [], near: camp)
            glade.woodcutting.yard.suspend()
            glade.woodcutting.lay(before.records, near: camp, among: &glade.obstacles)
            glade.go(Glade.frame)
            #expect(left(in: glade) == (camp == far ? 0 : left(in: before)) && glade.woodcutting.trees.count == 1)
            #expect(glade.standing == 1, "it stands there again")
            #expect(!glade.obstacles.isClear(x: 32, z: 32, radius: 0.05))
            glade.woodcutting.yard.resume()
            glade.woodcutting.yard.sync {}
            glade.go(Glade.frame)
            #expect(left(in: glade) == left(in: before))
            for log in before.records[0].logs.compactMap({ $0 }) { #expect(!glade.isOpen(log), "one can walk through \(log)") }
            #expect(!glade.obstacles.isClear(x: 32, z: 32, radius: 0.05) && glade.obstacles.isInStone(x: 32, z: 32, above: 0.5, margin: 0.3), "there is only one thing there: the stump")
        }
    }

    /// Another day: nothing is in the air any more, and what was on its way lies there. It is in the way before anybody is put
    /// anywhere.
    @Test func onAnotherDayItLiesThere() throws {
        let glade = try Glade()
        glade.cutDown()
        glade.go(30) { !glade.records.isEmpty }
        glade.woodcutting.settle(among: &glade.obstacles)
        for log in glade.records[0].logs.compactMap({ $0 }) { #expect(!glade.isOpen(log), "one can walk through \(log)") }
        glade.player.place(x: 32, z: 20, facing: 0, on: glade.terrain)
        glade.go(6)
        #expect(!glade.has(.settles) && !glade.has(.touches))
    }
}
