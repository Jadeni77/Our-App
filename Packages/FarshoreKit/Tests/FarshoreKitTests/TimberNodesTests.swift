import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// What there is to see of a tree that is cut down: the notch in it, how it falls, and what is left.
///
/// What it does then is `FallTests`' question, and what it is cut into `TimberTests`'.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct TimberNodesTests {
    /// A tree in a meadow, and whoever looks at it.
    @MainActor private final class Grove {
        static let frame = 1.0 / 60, way = 0.3
        let terrain: Terrain, greenery: Greenery, nodes: TimberNodes, props: Props, timber: Timber
        let tree = Tree(name: 7, thing: IslandThing(kind: .tall, x: 32, z: 32, turn: 1, scale: 2, variant: 0))
        let beside = IslandThing(kind: .tall, x: 40, z: 32, turn: 1, scale: 2, variant: 0)
        var felling: Felling, eye = SIMD3<Float>(31, 51.6, 27)
        private(set) var events: [Fall.Event] = []
        private let scene = SCNScene(), camera = SCNNode(), atmosphere: Atmosphere
        private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        /// Nobody is anywhere near.
        private let nobody = PlayerNode()
        private var obstacles = Obstacles.none

        init(on terrain: Terrain = Ground.flat()) throws {
            self.terrain = terrain
            props = try #require(Handy.island)
            greenery = Greenery(things: [tree.thing, beside], terrain: terrain, props: props, in: .module)
            timber = try #require(Timber(props.pack))
            nodes = TimberNodes(timber, props, among: greenery, on: terrain)
            felling = Felling(tree, timber, on: terrain)
            atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: SCNMaterial(), in: .module)
            (greenery.materials + nodes.outdoors).forEach(atmosphere.dress)
            for node in [greenery.root, nodes, camera] { scene.rootNode.addChildNode(node) }
            camera.camera = SCNCamera()
            IslandLook.configure(camera: camera.camera!)
            renderer.scene = scene
            renderer.pointOfView = camera
            go(0)
        }

        func strike(_ n: Int = 1) {
            for _ in 0..<n {
                felling.strike(from: Self.way, standing: 50)
                nodes.strike(felling, from: Self.way, standing: 50)
            }
        }

        /// It falls that way: to the right of where they look.
        func fallen() throws -> TimberNodes.Fallen { try #require(nodes.cut(felling, toward: Self.way - 0.5, on: terrain)) }

        /// One picture after the other. With none it is only looked at from there.
        func go(_ seconds: Double, until isSo: () -> Bool = { false }) {
            for _ in 0..<Int((seconds / Self.frame).rounded()) {
                events += nodes.step(Self.frame, eye: eye, sky: atmosphere.state)
                _ = nodes.logs.step(nobody, Self.frame, eye: eye, among: &obstacles)
                if isSo() { break }
            }
            greenery.apply(eye: eye, player: eye, fires: [], bare: [], dt: seconds)
        }

        /// What there is to see from there, without a wind and without anything in the air.
        func photograph(toward aim: SIMD3<Float> = SIMD3(32, 52.5, 32), alone: Bool = true) throws -> [UInt8] {
            camera.simdPosition = eye
            camera.simdLook(at: aim, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: camera)
            // Nobody is there, so that nothing has to part for them.
            props.apply(eye: eye, player: eye + SIMD3(0, 0, -40), seconds: 0, sky: atmosphere.state)
            atmosphere.light(by: Firelight(fires: [], seenFrom: eye, body: .zero))
            for node in nodes.childNodes where node is Bits || node is Dust { node.isHidden = alone }
            defer { for node in nodes.childNodes { if node is Bits || node is Dust { node.isHidden = false } } }
            let dots = 300, image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: dots, height: dots), antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: dots * dots * 4)
            CGContext(data: &bytes, width: dots, height: dots, bitsPerComponent: 8, bytesPerRow: dots * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: dots, height: dots))
            return bytes
        }

        /// What is to be seen of its shapes: everything that is not hidden, and neither is anything it is part of. The logs
        /// that lie there come last.
        var shown: [SCNNode] {
            var all: [SCNNode] = []
            func look(_ node: SCNNode) {
                guard !node.isHidden, !(node is Bits), !(node is Dust) else { return }
                if node.geometry != nil { all.append(node) }
                node.childNodes.forEach(look)
            }
            (nodes.childNodes.filter { !($0 is Logs) } + [nodes.logs]).forEach(look)
            return all
        }
        var bits: [SCNNode] { nodes.childNodes.first { $0 is Bits }!.childNodes.filter { !$0.isHidden } }
        var dust: [SCNNode] { nodes.childNodes.first { $0 is Dust }!.childNodes.filter { $0.opacity > 0.01 } }
        /// The tree, as long as it stands among the others.
        var standing: SCNNode? {
            let foot = tree.thing.stance(on: terrain).columns.3
            return greenery.root.childNodes.first { $0.childNodes.count == 2 && simd_distance($0.simdTransform.columns.3, foot) < 0.01 }
        }
    }

    /// How much of the picture is another than it was, by more than that much of what there can be.
    private func changed(_ a: [UInt8], _ b: [UInt8], by much: Int = 14) -> Double {
        var some = 0
        func isOther(_ at: Int) -> Bool { abs(Int(a[at]) - Int(b[at])) > much }
        for dot in stride(from: 0, to: a.count, by: 4) where isOther(dot) || isOther(dot + 1) || isOther(dot + 2) { some += 1 }
        return Double(some) / Double(a.count / 4)
    }
    private func corners(_ node: SCNNode) -> Int { node.geometry?.sources(for: .vertex).first?.vectorCount ?? 0 }

    // MARK: - Strokes

    /// **A stroke is to be seen**: in the tree, in what flies out of it, and in how it trembles.
    @Test func aStrokeIsSeen() throws {
        let grove = try Grove(), still = try #require(grove.standing).simdTransform
        let whole = corners(grove.standing!.childNodes[0])
        grove.strike()
        let cut = corners(try #require(grove.standing).childNodes[0])
        #expect(cut != whole && cut == (grove.felling.wood + [grove.timber.twigs]).reduce(0) { $0 + $1.points.count })
        var far: Float = 0
        for _ in 0..<12 {
            grove.go(Grove.frame)
            far = max(far, simd_distance(grove.standing!.simdTransform * SIMD4(0, 4, 0, 1), still * SIMD4(0, 4, 0, 1)))
        }
        #expect(far > 0.02 && far < 0.2, "its top goes \(far) m to one side")
        // Out of the notch, to where they stand, and with bark on them.
        let edge = grove.felling.edge(from: Grove.way, standing: 50).last, out = SIMD3(Float(-sin(Grove.way)), 0, Float(-cos(Grove.way)))
        let chips = grove.bits.filter { simd_distance($0.simdPosition, edge) < 1.2 }
        #expect(chips.count == 12 && chips.allSatisfy { simd_dot($0.simdPosition - edge, out) > 0 }, "\(chips.map(\.simdPosition))")
        // And a leaf or two, from where there are leaves.
        let leaves = grove.bits.filter { $0.simdPosition.y > 52 }
        #expect((2...6).contains(leaves.count), "\(leaves.count)")
        grove.go(1)
        #expect(grove.standing!.simdTransform == still, "it does not stand as it stood")
    }

    /// Whoever looks at the bark of a tree does not see it change where nobody has struck it.
    @Test func onlyTheNotchChanges() throws {
        let grove = try Grove()
        // From behind, and from the side of the notch.
        for (eye, isSeen) in [(SIMD3<Float>(33.5, 51, 35.5), false), (SIMD3(31.2, 51.2, 29.5), true)] {
            grove.eye = eye
            grove.go(0)
            let whole = try grove.photograph(toward: SIMD3(32, 50.9, 32))
            grove.felling = Felling(grove.tree, grove.timber, on: grove.terrain)
            grove.strike(5)
            grove.go(1)
            let part = changed(whole, try grove.photograph(toward: SIMD3(32, 50.9, 32)))
            #expect(isSeen ? part > 0.004 : part < 0.001, "\(part) of the picture from \(eye)")
            grove.greenery.wear([grove.timber.wood, grove.timber.twigs], on: grove.tree.thing)
        }
    }

    // MARK: - Down

    /// **It begins to fall as it stood there.** In that picture another tree takes the place of the one
    /// that they cut, and nobody may see that.
    @Test func itBeginsAsItStood() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.go(3)
        let before = try grove.photograph()
        grove.nodes.fell(try grove.fallen())
        grove.go(0)
        #expect(grove.standing == nil, "there are two of them")
        let after = try grove.photograph(), part = changed(before, after)
        #expect(part < 0.004, "\(part) of the picture is another")
        // Or it was not to be seen at all.
        grove.nodes.isHidden = true
        #expect(changed(before, try grove.photograph()) > 0.2)
    }

    /// Where it stood and what it comes down on is said to its paint from the start, and not only once
    /// something falls: a shader that has not been told complains with every picture.
    @Test func itsPaintKnowsEverythingItNeeds() throws {
        let grove = try Grove(), falling = grove.nodes.outdoors.filter { $0.shaderModifiers?.values.contains { $0.contains("plantFloor") } == true }
        #expect(falling.count == 2)
        for paint in falling { #expect(paint.value(forKey: "plantRoot") is NSValue && paint.value(forKey: "plantFloor") is NSValue) }
    }

    /// **Its twigs come down with it**, and stay for as long as there are leaves on them. What is in pieces is not
    /// there in one piece as well.
    @Test func whatComesDownIsAllOfIt() throws {
        let grove = try Grove(), twig = try #require(grove.timber.twigs.points.max { $0.y < $1.y })
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        /// The one that has the twigs on it.
        func trunk() -> SCNNode? { grove.shown.first { $0.geometry?.sources(for: .vertex).first?.places.contains(twig) == true } }
        let whole = corners(try #require(trunk())), felled = try #require(grove.felling.felled)
        #expect(whole == felled.stem.points.count + grove.timber.twigs.points.count)
        grove.go(9) { grove.events.contains(.breaks) }
        #expect(corners(try #require(trunk())) == felled.rest.points.count + grove.timber.twigs.points.count, "the trunk is still there")
        grove.go(9) { grove.events.contains(.settles) }
        #expect(trunk() == nil)
    }

    /// Down it goes, and there is a stump, and its logs lie where they are to lie. Nothing else of it is
    /// left.
    @Test func whatIsLeftIsAStumpAndLogs() throws {
        let grove = try Grove(), stance = grove.tree.thing.stance(on: grove.terrain)
        grove.strike(grove.felling.many)
        let fallen = try grove.fallen(), fall = fallen.fall
        grove.nodes.fell(fallen)
        // The stump, the trunk with its twigs, and the leaves.
        #expect(grove.shown.count == 3)
        grove.go(9) { grove.events.contains(.breaks) }
        #expect(grove.shown.count == 3 + fall.places.count, "\(grove.shown.count)")
        grove.go(9) { grove.events.contains(.settles) }
        #expect(grove.events.filter { $0 == .thuds }.count == fall.places.count && grove.events.last == .settles, "\(grove.events)")
        #expect(grove.shown.count == 1 + fall.places.count && fall.places.count >= 2, "\(grove.shown.count)")
        #expect(grove.shown.contains { $0.simdWorldTransform == stance }, "there is no stump")
        for (place, lie) in zip(fall.places, fall.resting) {
            #expect(grove.shown.contains { simd_distance($0.simdWorldTransform.columns.3, lie.columns.3) < 1e-4 }, "there is no log at \(place)")
        }
        #expect(grove.standing == nil && grove.greenery.root.childNodes.contains { $0.childNodes.count == 2 }, "the one beside it still stands")
        let lying = grove.shown.map(\.simdWorldTransform)
        grove.go(3)
        #expect(grove.shown.map(\.simdWorldTransform) == lying)
    }

    /// Where it breaks into logs nobody sees that either. They have the colour that it had, and are
    /// where it was.
    @Test func theLogsLookLikeTheTrunkDid() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        let fallen = try grove.fallen()
        grove.nodes.fell(fallen)
        // In the middle of where it comes to lie, looked at from the side.
        let middle = fallen.fall.places[0]
        grove.eye = SIMD3(Float(middle.x) - 2.5, 51.6, Float(middle.z) + 1)
        var before: [UInt8] = [], aim = SIMD3(Float(middle.x), 50.2, Float(middle.z))
        aim.y = 50.2
        while !grove.events.contains(.breaks), grove.events.count < 60 {
            before = try grove.events.contains(.lands) ? grove.photograph(toward: aim) : before
            grove.go(Grove.frame)
        }
        let part = changed(before, try grove.photograph(toward: aim), by: 26)
        #expect(!before.isEmpty && part < 0.05, "\(part) of the picture is another")
        // What a log is painted with goes by where it lies, if nobody says otherwise. This is by where the tree stood.
        let tint = Shaders.tint(ofRoot: grove.tree.thing.stance(on: grove.terrain).columns.3.xyz)
        grove.go(6)
        for node in grove.shown {
            let own = try #require(node.geometry?.sources(for: .texcoord).last).pairs.map(\.y)
            #expect(own.allSatisfy { $0 == tint }, "\(Set(own)), and not \(tint)")
        }
    }

    /// **Where it is cut it looks like wood with the sun on it, too**: it has the colour of it, and one can
    /// see the grain. It used to be as white as paper there.
    @Test func whereItIsCutItIsTheColourOfWood() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        grove.go(20) { grove.events.contains(.settles) }
        // One of its logs stood on end, looked at from above.
        let log = try #require(grove.shown.last), size = simd_length(log.simdWorldTransform.columns.0), corners = try #require(log.geometry?.sources(for: .vertex).first?.places)
        let end = corners.reduce(0) { max($0, $1.x) } * size, foot = SIMD3<Float>(29, 51, 25)
        log.simdWorldTransform = simd_float4x4(translation: foot) * simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))) * simd_float4x4(diagonal: SIMD4(size, size, size, 1))
        let top = foot + SIMD3(0, end, 0)
        grove.eye = top + SIMD3(0, 1.9, 0.02)
        let picture = try grove.photograph(toward: top)
        var dots: [SIMD3<Double>] = []
        for y in 139..<161 {
            for x in 139..<161 {
                let at = (y * 300 + x) * 4
                dots.append(SIMD3(Double(picture[at]), Double(picture[at + 1]), Double(picture[at + 2])))
            }
        }
        let colour = dots.reduce(.zero, +) / Double(dots.count), lights = dots.map { ($0.x + $0.y + $0.z) / 3 }, light = (colour.x + colour.y + colour.z) / 3
        let grain = (lights.reduce(0) { $0 + ($1 - light) * ($1 - light) } / Double(lights.count)).squareRoot()
        #expect(colour.y < 230 && colour.x - colour.z > 80, "it is \(colour)")
        #expect(grain > 7, "it is flat: \(grain)")
    }

    /// **It loses its leaves twig by twig**, each at a moment of its own, and not all of them at once like a
    /// ghost: a twig gets smaller as it drops, and is gone when all of it is over. Until then it is where
    /// it was.
    @Test func itsLeavesComeOffOneTwigAfterTheOther() throws {
        // Where a corner is of a twig in the middle of it, how long after the first one it comes off, and how much is gone.
        func corner(_ gone: Float, of when: Float) throws -> SIMD3<Float> {
            let spot = [SIMD2(gone, when)]
            let parts = try ["x", "y", "z"].map { try answers(to: "fsLoose(float3(1.2, 5.0, 3.1), float3(1.0, 4.6, 3.0), spot.y, spot.x).\($0)", at: spot, from: Shaders.loosening)[0] }
            return SIMD3(parts[0], parts[1], parts[2])
        }
        for when in [Float(0), 0.5, 1] {
            #expect(try corner(0, of: when) == SIMD3(1.2, 5, 3.1))
            let end = try corner(1, of: when)
            #expect(simd_distance(SIMD2(end.x, end.z), SIMD2(1, 3)) < 1e-4 && end.y < 4, "\(end)")
        }
        let first = try corner(0.3, of: 0), last = try corner(0.3, of: 1)
        #expect(first.y < 4.8 && last == SIMD3(1.2, 5, 3.1), "\(first), \(last)")

        // Which of them a corner belongs to, it knows.
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        let crown = try #require(grove.shown.compactMap(\.geometry).first { $0.sources(for: .texcoord).count == 4 })
        let points = try #require(crown.sources(for: .vertex).first).places, more = crown.sources(for: .texcoord).suffix(2).map(\.pairs)
        let leaves = try #require(grove.props.pack.mesh("tall-leaves"))
        #expect(points == leaves.points)
        var twigs: [SIMD4<Float>: [SIMD3<Float>]] = [:]
        for i in points.indices { twigs[SIMD4(more[0][i].x, more[0][i].y, more[1][i].x, more[1][i].y), default: []].append(points[i]) }
        #expect(twigs.count > 200, "\(twigs.count)")
        for (knot, own) in twigs {
            let middle = own.reduce(.zero, +) / Float(own.count)
            #expect(simd_distance(middle, knot.xyz) < 1e-4 && own.allSatisfy { simd_distance($0, middle) < 1.6 })
        }
        let whens = twigs.keys.map(\.w).sorted()
        #expect(whens[0] >= 0 && whens[whens.count - 1] <= 1 && abs(whens[whens.count / 2] - 0.5) < 0.1 && whens[whens.count / 10] < 0.2, "\(whens)")
    }

    /// **And what there is of it still goes down to the ground**, however that slopes. Nothing goes further
    /// than that.
    @Test func itsCrownGoesDownToTheGround() throws {
        // How high over a hillside something is that was so high over it.
        let up = simd_normalize(SIMD3<Float>(-0.3, 1, 0)), high = simd_dot(up, SIMD3(0, 50, 0))
        func over(_ way: SIMD2<Float>, sunk: Float) throws -> Float {
            let at = SIMD2(way.x, 50 + 0.3 * way.x + way.y), floor = "float4(\(up.x), \(up.z), \(high), \(sunk))"
            let parts = try ["x", "y", "z"].map { try answers(to: "fsDown(float3(spot, 3.0), \(floor)).\($0)", at: [at], from: Shaders.loosening)[0] }
            #expect(parts[2] == 3)
            return parts[1] - 50 - 0.3 * parts[0]
        }
        for x in [Float(-4), 0, 5] {
            #expect(abs(try over(SIMD2(x, 4), sunk: 0) - 4) < 1e-4)
            #expect(abs(try over(SIMD2(x, 4), sunk: 0.75) - 1) < 1e-3)
            #expect(abs(try over(SIMD2(x, 4), sunk: 1)) < 1e-3)
            #expect(abs(try over(SIMD2(x, -0.4), sunk: 1) + 0.4) < 1e-4, "it comes up out of the ground")
        }

        // A twig goes down as it is. It is not pressed flat.
        let floor = "float4(\(up.x), \(up.z), \(high), 1.0)", knot = SIMD3<Float>(1, 54, 3), corners = [SIMD2<Float>(1.4, 54.6), SIMD2(0.7, 53.8)]
        let down = try answers(to: "fsTwig(float3(spot, 3.0), float3(\(knot.x), \(knot.y), \(knot.z)), 0.5, 0.0, \(floor)).y", at: corners, from: Shaders.loosening)
        #expect(abs((down[0] - down[1]) - 0.8) < 1e-3 && down.allSatisfy { $0 < 51.4 }, "\(down)")

        // It is the ground under that crown.
        let grove = try Grove(on: Ground.drawn { x, z in 50 + (x - 32) * 0.2 - (z - 32) * 0.1 })
        grove.strike(grove.felling.many)
        let fallen = try grove.fallen()
        grove.nodes.fell(fallen)
        func floors() -> [SCNVector4] { grove.shown.compactMap { ($0.geometry?.firstMaterial?.value(forKey: "plantFloor") as? NSValue)?.scnVector4Value } }
        grove.go(9) { grove.events.contains(.breaks) }
        #expect(floors().count == 2 && floors().allSatisfy { $0.w == 0 })
        let ground = try #require(floors().first), n = SIMD3(ground.x, (1 - ground.x * ground.x - ground.y * ground.y).squareRoot(), ground.y)
        for (x, z) in [(32.0, 40.0), (35, 38), (30, 41)] {
            let spot = SIMD3(Float(x), Float(grove.terrain.height(atX: x, z: z)), Float(z))
            #expect(abs(simd_dot(n, spot) - ground.z) < 0.02, "\(ground) at \(spot)")
        }
        grove.go(9) { grove.events.contains(.settles) || (floors().first?.w ?? 0) > 0.5 }
        #expect(!grove.events.contains(.settles) && floors().allSatisfy { $0.w > 0.5 })
    }

    /// Its leaves and its branches are gone from the ground in the end, and not before they are there.
    @Test func itsCrownThinsOut() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        func left() -> Float {
            let roots = grove.shown.compactMap { ($0.geometry?.firstMaterial?.value(forKey: "plantRoot") as? NSValue)?.scnVector4Value }.filter { $0.w > 0 }
            #expect(Set(roots.map(\.w)).count <= 1)
            return roots.first.map { 2 - $0.w } ?? 0
        }
        grove.go(9) { grove.events.contains(.touches) }
        #expect(left() > 0.99)
        grove.go(1.2)
        #expect(left() > 0.2 && left() < 0.8, "\(left()) of it")
        grove.go(3)
        #expect(left() == 0)
    }

    /// Leaves are thrown about where it hits the ground, and there is dust.
    @Test func itIsHeavy() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.go(9)
        let fallen = try grove.fallen(), before = Set(grove.bits.map { $0.simdPosition.x })
        grove.nodes.fell(fallen)
        grove.go(9) { grove.events.filter { $0 == .cracks }.count == 3 }
        #expect(grove.dust.isEmpty)
        grove.go(9) { grove.events.contains(.touches) }
        grove.go(0.05)
        let light = grove.dust.count
        #expect(light >= 4, "\(light)")
        grove.go(0.25)
        let fresh = grove.bits.filter { !before.contains($0.simdPosition.x) }, way = SIMD2(Float(sin(Grove.way - 0.5)), Float(cos(Grove.way - 0.5)))
        #expect(fresh.count >= 130, "\(fresh.count) leaves")
        let along = fresh.map { simd_dot(SIMD2($0.simdPosition.x - 32, $0.simdPosition.z - 32), way) }
        #expect(along.filter { $0 > 1.5 && $0 < 11 }.count > fresh.count * 9 / 10, "\(along)")
        // Not only down on the ground.
        #expect(fresh.filter { $0.simdPosition.y > 52 }.count > fresh.count / 3, "\(fresh.map(\.simdPosition.y))")
        // The trunk is heavier than the leaves are, and raises dust of its own, nearer to the stump.
        grove.go(9) { grove.events.contains(.lands) }
        grove.go(0.1)
        let near = grove.dust.filter { hypot($0.simdPosition.x - 32, $0.simdPosition.z - 32) < 5.2 }
        #expect(grove.dust.count >= light + 4 && near.count >= 4, "\(grove.dust.count) puffs, \(near.count) of them near by, and \(light) before")
        grove.go(9)
        #expect(grove.dust.isEmpty)
        #expect(grove.bits.allSatisfy { abs($0.simdPosition.y - 50) < 0.05 }, "they are in the air still")
    }

    // MARK: - Afterwards

    /// From far away there is nothing of it, as with everything else that is on the ground, and only what
    /// is near throws a shadow.
    @Test func whatIsLeftIsForWhoeverIsNear() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        grove.go(9)
        let all = grove.shown.count
        #expect(all >= 3 && grove.shown.allSatisfy(\.castsShadow))
        grove.eye = SIMD3(32, 53, 4)
        grove.go(Grove.frame)
        #expect(grove.shown.count == all && !grove.shown.contains(where: \.castsShadow))
        grove.eye = SIMD3(32, 53, -30)
        grove.go(Grove.frame)
        #expect(grove.shown.isEmpty)
        grove.eye = SIMD3(31, 51.6, 27)
        grove.go(Grove.frame)
        #expect(grove.shown.count == all && grove.shown.allSatisfy(\.castsShadow))
    }

    /// What is written down of one that falls.
    private func record(_ fallen: TimberNodes.Fallen, _ felling: Felling) throws -> FelledTree {
        FelledTree(tree: fallen.tree.name, mark: try #require(felling.mark), way: fallen.way, logs: fallen.fall.places.map { .init(x: $0.x, z: $0.z, yaw: $0.yaw) })
    }

    /// **One that was felled on another day lies there as they left it**: the same stump, and the same logs
    /// where they were, whichever side of them is up. All there is to go by is what was written down.
    @Test func oneThatWasFelledBeforeLiesAsItDid() throws {
        let hill = Ground.drawn { x, z in 45 + 0.12 * x - 0.07 * z }, grove = try Grove(on: hill), again = try Grove(on: hill)
        for _ in 0..<grove.felling.many { grove.felling.strike(from: Grove.way, standing: hill.height(atX: 31.8, z: 31.1)) }
        let fallen = try grove.fallen()
        grove.nodes.fell(fallen)
        grove.go(9)
        again.nodes.lay(again.nodes.remains(of: again.tree, try record(fallen, grove.felling), on: again.terrain))
        again.go(Grove.frame)
        #expect(again.standing == nil && again.events.isEmpty && again.bits.isEmpty && again.dust.isEmpty)
        #expect(again.shown.count == grove.shown.count && again.shown.count >= 3)
        #expect(again.shown[0].simdWorldTransform == grove.shown[0].simdWorldTransform && corners(again.shown[0]) == corners(grove.shown[0]))
        for (a, b) in zip(again.shown, grove.shown).dropFirst() {
            #expect(corners(a) == corners(b))
            for end in [-0.3, 0, 0.3] as [Float] {
                let (here, there) = (a.simdConvertPosition(SIMD3(end, 0, 0), to: nil), b.simdConvertPosition(SIMD3(end, 0, 0), to: nil))
                #expect(simd_distance(here, there) < 0.04, "\(here), and it was at \(there)")
            }
        }
    }

    /// One of its logs is gone. The others are still the ones they were, and there is nothing where it lay.
    @Test func aLogThatIsGoneIsNotThere() throws {
        let grove = try Grove(), again = try Grove()
        while !grove.felling.isThrough { grove.felling.strike(from: Grove.way, standing: 50) }
        let whole = try record(try grove.fallen(), grove.felling), less = FelledTree(tree: whole.tree, mark: whole.mark, way: whole.way, logs: [nil] + whole.logs.dropFirst())
        let all = grove.nodes.remains(of: grove.tree, whole, on: grove.terrain), left = again.nodes.remains(of: again.tree, less, on: again.terrain)
        grove.nodes.lay(all)
        again.nodes.lay(left)
        #expect(again.shown.count == grove.shown.count - 1)
        #expect(corners(again.shown[1]) == corners(grove.shown[2]) && again.shown[1].simdWorldTransform == grove.shown[2].simdWorldTransform)
        let (some, every) = (left.logs.flatMap(\.pieces), all.logs.flatMap(\.pieces))
        #expect(some.count < every.count && left.stumpInTheWay == all.stumpInTheWay)
        #expect(some.allSatisfy { every.contains($0) })
    }

    /// The next one can come down while the last one is still about it.
    @Test func theNextOneCanFallAtOnce() throws {
        let grove = try Grove()
        grove.strike(grove.felling.many)
        let first = try grove.fallen()
        grove.nodes.fell(first)
        grove.go(1)
        var other = Felling(Tree(name: 8, thing: grove.beside), grove.timber, on: grove.terrain)
        while !other.isThrough { other.strike(from: 0.2, standing: 50) }
        let second = try #require(grove.nodes.cut(other, toward: 0.2, on: grove.terrain))
        grove.nodes.fell(second)
        grove.go(9)
        #expect(grove.shown.count == 2 + first.fall.places.count + second.fall.places.count)
        #expect(grove.greenery.root.childNodes.allSatisfy { $0.childNodes.count != 2 })
    }

    /// Everything here fades into the same air as the rest of the island, and is drawn before anybody
    /// is looking: the first time the graphics chip meets a thing is a stutter. So is what shows where a log would go, which is in no air at all.
    @Test func everythingIsReadyBefore() throws {
        let grove = try Grove(), known = Set(grove.nodes.outdoors.map(ObjectIdentifier.init)), glass = ObjectIdentifier(grove.nodes.outlines.glass)
        func paints(_ nodes: [SCNNode]) -> Set<ObjectIdentifier> { Set(nodes.flatMap { $0.geometry?.materials ?? [] }.map(ObjectIdentifier.init)) }
        #expect(grove.shown.isEmpty && grove.bits.isEmpty && grove.dust.isEmpty)
        grove.nodes.rehearse(at: SIMD3(32, 50, 34))
        #expect(!known.contains(glass) && paints(grove.shown + grove.bits) == known.union([glass]), "\(grove.shown.count) of its shapes")
        #expect(!grove.dust.isEmpty)
        let there = grove.shown + grove.bits
        #expect(there.allSatisfy { simd_distance($0.simdWorldPosition, SIMD3(32, 50, 34)) < 3 })
        grove.nodes.settle()
        #expect(grove.shown.isEmpty && grove.bits.isEmpty && grove.dust.isEmpty)
        grove.strike(grove.felling.many)
        grove.nodes.fell(try grove.fallen())
        grove.go(4.2)
        #expect(paints(grove.shown + grove.bits).isSubset(of: known))
    }
}
