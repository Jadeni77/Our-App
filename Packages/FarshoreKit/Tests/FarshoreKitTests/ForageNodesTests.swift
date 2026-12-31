import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What there is to be had, as it is drawn.
@MainActor
struct ForageNodesTests {
    private static let stick = Loose(point: ForagePoint(id: 0, x: 20, z: 30, kind: .loose(.wood)),
                                     thing: IslandThing(kind: .driftwood, x: 20, z: 30, turn: 0.7, scale: 1, variant: 4))
    private static let stone = Loose(point: ForagePoint(id: 1, x: 26, z: 30, kind: .loose(.stone)),
                                     thing: IslandThing(kind: .stone, x: 26, z: 30, turn: 0.7, scale: 0.09, variant: 200))

    private func nodes(on terrain: Terrain = Ground.flat()) throws -> ForageNodes {
        ForageNodes(points: [], loose: [Self.stick, Self.stone], on: terrain, props: try #require(Props(terrain: terrain, in: .module)))
    }

    /// The box round what is drawn there, in metres from the ground under it.
    private func box(_ id: Int, _ nodes: ForageNodes, on terrain: Terrain) throws -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        let loose = [Self.stick, Self.stone][id], foot = SIMD3(Float(loose.point.x), Float(terrain.height(atX: loose.point.x, z: loose.point.z)), Float(loose.point.z))
        let node = try #require(nodes.childNodes.first { simd_distance($0.simdPosition, foot) < 0.01 }, "nothing is there")
        let geometry = try #require(node.geometry), points = try #require(geometry.sources(for: .vertex).first).places
        let at = points.map { simd_make_float3(node.simdTransform * SIMD4($0, 1)) - foot }
        return (at.reduce(at[0], simd_min), at.reduce(at[0], simd_max))
    }

    /// **As long as an arm, and as big as a hand can hold**, on the ground and not over it nor
    /// sunk in, on a slope as on the flat.
    @Test(arguments: [0.0, 0.4]) func whatLiesThereIsDrawnWhereItLies(rising: Double) throws {
        let terrain = Ground.drawn { x, _ in 50 + x * rising }, nodes = try nodes(on: terrain)
        for (id, sizes) in [(0, Float(0.6)...1.6), (1, 0.12...0.42)] {
            let (low, high) = try box(id, nodes, on: terrain), wide = simd_length(SIMD2(high.x - low.x, high.z - low.z))
            #expect(sizes.contains(wide), "\(id) is \(wide) m across")
            #expect(low.x < 0 && high.x > 0 && low.z < 0 && high.z > 0, "\(id) lies beside where it is taken from: \(low), \(high)")
            let slope = Float(rising) * (high.x - low.x)
            #expect(low.y < 0.02 && low.y > -0.12 - slope && high.y > 0.03, "\(id) from \(low.y) to \(high.y)")
        }
    }

    /// **It goes down with the ground**, and lies as that lies, in a hole and on the edge of one. What lies over there stays as it is.
    @Test(arguments: [0.0, 0.9]) func whatLiesThereGoesDownWithTheGround(aside: Double) throws {
        var terrain = Ground.flat()
        let nodes = try nodes(on: terrain), before = nodes.childNodes.map(\.simdTransform)
        terrain.dig(SIMD2(Self.stone.point.x - aside, Self.stone.point.z), deep: 0.3)
        nodes.terrain = terrain
        nodes.hasChanged(at: Set(terrain.earth.plots.keys))
        #expect(nodes.childNodes.map(\.simdTransform) == [before[0], Self.stone.thing.stance(on: terrain)] && nodes.childNodes[1].simdTransform != before[1])
    }

    private static let vine = ForagePoint(id: 7, x: 32, z: 30, kind: .vine)
    /// The one that grows there, from close to and from a few steps off: how high every point of it is over the ground, and how far from where its root is.
    private func vine(_ nodes: ForageNodes, on terrain: Terrain) throws -> [(over: [Float], away: [Float])] {
        let node = try #require(nodes.childNodes.first), shape = try #require(node.geometry), mid = try #require(shape.levelsOfDetail?.first?.geometry)
        return try [shape, mid].map { shape in
            let points = try #require(shape.sources(for: .vertex).first).places.map { $0 + node.simdPosition }
            return (points.map { $0.y - Float(terrain.height(atX: Double($0.x), z: Double($0.z))) }, points.map { hypot($0.x - Float(Self.vine.x), $0.z - Float(Self.vine.z)) })
        }
    }
    /// The same, for what of it is over a hole.
    private func overTheHole(_ nodes: ForageNodes, on terrain: Terrain) throws -> [Float] {
        let node = try #require(nodes.childNodes.first), points = try #require(node.geometry?.sources(for: .vertex).first).places.map { $0 + node.simdPosition }
        return points.map { ($0.y, Float(terrain.height(atX: Double($0.x), z: Double($0.z)))) }.filter { $0.1 < node.simdPosition.y - 0.15 }.map { $0.0 - $0.1 }
    }

    /// A sweet potato that grows wild is as large as they get. **Its leaves lie over the ground round about**, on a slope as on the flat.
    @Test(arguments: [0.0, 0.3]) func aSweetPotatoIsDrawnWhereItGrows(rising: Double) throws {
        let terrain = Ground.drawn { x, _ in 50 + x * rising }, nodes = ForageNodes(points: [], wild: [Self.vine], on: terrain, props: try #require(Props(terrain: terrain, in: .module)))
        for (over, away) in try vine(nodes, on: terrain) {
            #expect(over.min()! > -0.02 && over.max()! < 0.42 && over.filter { $0 < 0.03 }.count > 30, "\(over.min()!) to \(over.max()!)")
            #expect((0.6...1.2).contains(away.max()!) && away.min()! < 0.02, "\(away.max()!)")
        }
        let levels = try #require(nodes.childNodes.first?.geometry?.levelsOfDetail)
        #expect(levels.count == 2 && levels[0].worldSpaceDistance == CGFloat(Greenery.near) && levels[1].geometry == nil && levels[1].worldSpaceDistance == CGFloat(Greenery.far))
    }

    /// It is a heap of leaves that is a good step wide. Without a shadow it hangs over the ground, like whatever else lies there: see `whatLiesNearThemThrowsAShadow`.
    @Test func itThrowsAShadowWhenTheyAreNear() throws {
        let nodes = ForageNodes(points: [], wild: [Self.vine], on: Ground.flat(), props: try #require(Props(terrain: Ground.flat(), in: .module))), plant = try #require(nodes.childNodes.first)
        for (away, isThere) in [(3.0, true), (40, false), (10, true)] {
            nodes.shade(around: SIMD2(Self.vine.x + away, Self.vine.z))
            #expect(plant.castsShadow == isThere, "from \(away) m")
        }
    }

    /// And so does what they have planted themselves.
    @Test func soDoesOneThatTheyHavePlanted() throws {
        let nodes = try bed(), crop = Self.crop(20)
        nodes.tend([crop], now: Self.morning)
        let plant = try #require(nodes.childNodes.first)
        for (away, isThere) in [(3.0, true), (40, false), (10, true)] {
            nodes.shade(around: SIMD2(crop.spot.x + away, crop.spot.y))
            #expect(plant.castsShadow == isThere, "from \(away) m")
        }
    }

    /// **A leaf that is seen from the side is all there.** In a tree there are plenty behind such a one, and it is thinned out. Here there is only the ground behind
    /// it, and it fell to pieces.
    @Test func aLeafIsWholeFromTheSideAsWell() throws {
        let terrain = Ground.flat(), scene = SCNScene(), props = try #require(Props(terrain: terrain, in: .module)), eye = SCNNode(), low = 0.14
        let atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: SCNMaterial(), in: .module), leaves = props.vines(reach: SIMD4(40, 44, 0, 0))
        atmosphere.dress(leaves)
        // A square metre of what the vines are made of: there is no gap in that.
        var mesh = MeshPack.Mesh()
        mesh.points = [SIMD3(-0.5, 0, -0.5), SIMD3(0.5, 0, -0.5), SIMD3(-0.5, 0, 0.5), SIMD3(0.5, 0, 0.5)]
        (mesh.normals, mesh.uvs) = (Array(repeating: SIMD3(0, 1, 0), count: 4), Array(repeating: SIMD2(0.5, 0.975), count: 4))
        (mesh.extras, mesh.indices) = (Array(repeating: SIMD2(0.9, 0), count: 4), [0, 2, 1, 1, 2, 3])
        let sheet = SCNNode(geometry: mesh.geometry()), at = SIMD3<Float>(30, 52, 30)
        sheet.geometry?.materials = [leaves]
        sheet.simdPosition = at
        scene.rootNode.addChildNode(sheet)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.usesOrthographicProjection = true
        eye.camera?.orthographicScale = 0.5
        eye.simdPosition = at + SIMD3(0, Float(sin(low)), Float(cos(low))) * 8
        eye.simdLook(at: at)
        scene.rootNode.addChildNode(eye)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: eye)
        props.apply(eye: eye.simdPosition, player: at + SIMD3(40, 0, 0), seconds: 0, sky: atmosphere.state)
        func photograph() throws -> [UInt8] {
            let size = CGSize(width: 200, height: 200), image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: 200 * 200 * 4)
            CGContext(data: &bytes, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 200 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                .draw(image, in: CGRect(origin: .zero, size: size))
            return bytes
        }
        let with = try photograph()
        sheet.isHidden = true
        let without = try photograph()
        let there = stride(from: 0, to: with.count, by: 4).filter { dot in (dot..<dot + 3).contains { abs(Int(with[$0]) - Int(without[$0])) > 3 } }.count
        // Seen from that low it is a band, as wide as the picture and a seventh as high.
        #expect((0.9...1.15).contains(Double(there) / (200 * 200 * sin(low))), "\(Double(there) / (200 * 200 * sin(low))) of it")
    }

    /// **Whoever digs next to it finds its leaves in the hole**, and not in the air where the ground was. One that is somewhere else stays as it is.
    @Test func itsLeavesGoDownWithTheGround() throws {
        var terrain = Ground.flat()
        let nodes = ForageNodes(points: [], wild: [Self.vine], on: terrain, props: try #require(Props(terrain: terrain, in: .module))), before = try #require(nodes.childNodes.first?.geometry)
        func dig(at x: Double) {
            terrain.dig(SIMD2(x, Self.vine.z), deep: 0.35)
            nodes.terrain = terrain
            nodes.hasChanged(at: Set(terrain.earth.plots.keys))
        }
        dig(at: Self.vine.x - 8)
        #expect(nodes.childNodes.first?.geometry === before)
        dig(at: Self.vine.x - 0.8)
        for (over, _) in try vine(nodes, on: terrain) { #expect(over.min()! > -0.06 && over.max()! < 0.42, "\(over.min()!) to \(over.max()!)") }
        let inside = try overTheHole(nodes, on: terrain)
        #expect(inside.count > 60 && inside.min()! < 0.04 && inside.reduce(0, +) / Float(inside.count) < 0.2, "\(inside.min() ?? 0)")
    }

    // MARK: - What they have planted

    private static let morning = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static func crop(_ x: Int, hours: Double = 0) -> Crop { Crop(CellIndex(x: x, z: 30), plantedAt: morning.addingTimeInterval(-hours * 3600)) }
    /// Nothing but what they have planted.
    private func bed(on terrain: Terrain = Ground.flat()) throws -> ForageNodes { ForageNodes(points: [], on: terrain, props: try #require(Props(terrain: terrain, in: .module))) }
    /// How high that one is over the ground, and how far it gets from where its root is. Nothing at all if it is not there or not to be seen.
    private func size(_ crop: Crop, _ nodes: ForageNodes, on terrain: Terrain = Ground.flat()) -> (high: Float, wide: Float)? {
        let foot = SIMD2<Float>(crop.spot)
        guard let node = nodes.childNodes.first(where: { !$0.isHidden && simd_distance(SIMD2($0.simdPosition.x, $0.simdPosition.z), foot) < 0.01 }), let points = node.geometry?.sources(for: .vertex).first?.places, !points.isEmpty else { return nil }
        let over = points.map { $0 + node.simdPosition }.map { $0.y - Float(terrain.height(atX: Double($0.x), z: Double($0.z))) }
        return (over.max()!, points.map { hypot($0.x, $0.z) }.max()!)
    }

    /// **What they plant is there at once, small, and larger every time that they come by.** When it is ripe it is as large as those that grow wild.
    @Test func whatTheyPlantGrows() throws {
        let nodes = try bed(), crop = Self.crop(20)
        var sizes: [(high: Float, wide: Float)] = []
        for hours in [0.0, 12, 24, 36] {
            nodes.tend([crop], now: Self.morning.addingTimeInterval(hours * 3600))
            sizes.append(try #require(size(crop, nodes), "after \(hours) h"))
        }
        #expect(nodes.childNodes.count == 1)
        #expect(sizes[0].high > 0.06 && (0.08...0.4).contains(sizes[0].wide), "\(sizes)")
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0.wide + 0.05 < $1.wide }, "\(sizes)")
        #expect((0.6...1.2).contains(sizes[3].wide) && sizes[3].high < 0.42, "\(sizes)")
        let id = CropRules.name(of: crop.cell)
        #expect(nodes.plant(id)?.roots == 3)
        // From one minute to the next nobody makes it anew.
        let was = nodes.childNodes[0].geometry
        nodes.tend([crop], now: Self.morning.addingTimeInterval(37 * 3600))
        #expect(nodes.childNodes[0].geometry === was)
    }

    /// In the morning all of them have grown. **It is one of them in each picture**, for to make one takes a moment. What is new is there at once.
    @Test func theyGrowOneAfterTheOther() throws {
        let nodes = try bed(), crops = (20..<26).map { Self.crop($0) }, later = Self.morning.addingTimeInterval(20 * 3600)
        nodes.tend(crops, now: Self.morning)
        #expect(crops.allSatisfy { size($0, nodes) != nil })
        var grown: [Int] = []
        for _ in 0..<8 {
            let was = nodes.childNodes.map { $0.geometry.map(ObjectIdentifier.init) }
            nodes.tend(crops, now: later)
            grown.append(zip(was, nodes.childNodes.map { $0.geometry.map(ObjectIdentifier.init) }).filter { $0 != $1 }.count)
        }
        #expect(grown == [1, 1, 1, 1, 1, 1, 0, 0])
    }

    /// One that nobody's hands have put into the ground yet is not to be seen, and one that somebody has pulled up is there until they have. After that it is gone.
    @Test func itComesAndGoesWithTheirHands() throws {
        let nodes = try bed(), crop = Self.crop(20), other = Self.crop(22, hours: 20), id = CropRules.name(of: crop.cell)
        nodes.tend([crop, other], now: Self.morning, unset: [id])
        #expect(size(crop, nodes) == nil && size(other, nodes) != nil)
        nodes.tend([crop, other], now: Self.morning)
        #expect(size(crop, nodes) != nil)
        nodes.tend([other], now: Self.morning, unreached: [id])
        #expect(size(crop, nodes) != nil && nodes.plant(id) != nil)
        nodes.tend([other], now: Self.morning)
        #expect(size(crop, nodes) == nil && nodes.plant(id) == nil && nodes.childNodes.count == 1)
        // The next one in that place is another one, and as small as they are when they are new.
        let next = Crop(crop.cell, plantedAt: Self.morning.addingTimeInterval(60))
        nodes.tend([other, next], now: next.plantedAt)
        let new = try #require(size(next, nodes)), seed = Plant(crop, at: Self.morning).seed
        #expect(new.wide < 0.4 && nodes.plant(id)?.seed != seed)
    }

    /// **It is on the ground, whatever they do to that**: in the same picture if it is the ground that it stands on, and otherwise soon. Its leaves lie over what is dug beside it.
    @Test(arguments: [0.1, 0.8]) func whatTheyPlantGoesDownWithTheGround(aside: Double) throws {
        var terrain = Ground.flat()
        let nodes = try bed(on: terrain), crop = Self.crop(20, hours: 40)
        nodes.tend([crop], now: Self.morning)
        // On the side where most of its leaves are.
        let leaves = try #require(nodes.childNodes.first?.geometry?.sources(for: .vertex).first).places.map { SIMD2(Double($0.x), Double($0.z)) }
        func side(_ way: Double) -> SIMD2<Double> { SIMD2(sin(way), cos(way)) * aside }
        let most = stride(from: 0.0, to: 6.2, by: 0.4).map { way in (way: way, count: leaves.filter { simd_distance($0, side(way)) < 0.3 }.count) }.max { $0.count < $1.count }!
        terrain.dig(crop.spot + side(most.way), deep: 0.35)
        nodes.terrain = terrain
        nodes.hasChanged(at: Set(terrain.earth.plots.keys))
        func low() throws -> Float {
            let node = try #require(nodes.childNodes.first), points = try #require(node.geometry?.sources(for: .vertex).first).places.map { $0 + node.simdPosition }
            return points.map { $0.y - Float(terrain.height(atX: Double($0.x), z: Double($0.z))) }.max()!
        }
        let atOnce = try low()
        for _ in 0..<2 { nodes.tend([crop], now: Self.morning) }
        let soon = try low(), inside = try overTheHole(nodes, on: terrain)
        #expect((atOnce < 0.42 || aside > 0.2) && soon < 0.42, "\(atOnce) and then \(soon) m over the ground")
        // What hangs over the edge of it lies in it by then.
        #expect(aside < 0.2 || inside.count > 60 && inside.reduce(0, +) / Float(inside.count) < 0.2, "\(inside.count) points, \(inside.reduce(0, +) / Float(max(inside.count, 1))) m over the ground")
    }

    /// Two hundred of them are lying about, and nobody can tell one from the sand from across
    /// the island. Those are not drawn at all.
    @Test func nothingThatSmallIsDrawnFromFarOff() throws {
        let drawn = try nodes().childNodes
        #expect(drawn.count == 2)
        for node in drawn {
            let farthest = try #require(node.geometry?.levelsOfDetail?.max { $0.worldSpaceDistance < $1.worldSpaceDistance })
            #expect(farthest.geometry == nil && farthest.worldSpaceDistance <= CGFloat(Greenery.far))
        }
    }

    /// Every one of them, as it lies on the island: a stick to carry on a shoulder, a stone to
    /// carry in two hands. And wherever a fire may be laid that leaves one lying there, it is
    /// not lying in the fire.
    @Test func everyOneOnTheIslandIsWorthPickingUpAndClearOfAFire() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let things = IslandThings.load(.farshore02, from: .module), pack = try #require(MeshPack(in: .module))
        let loose = ForageField.loose(among: things, besides: ForageField.points(in: terrain, clearOf: Obstacles(things.map(\.obstacle))))
        var long: [Supply: [Double]] = [:]
        for (point, thing) in loose.map({ ($0.point, $0.thing) }) {
            let supply = try #require(thing.supply), entry = try #require(pack.entries[ForageNodes.shape(of: thing)])
            let reach = zip(entry.low, entry.high).map { max(abs($0), abs($1)) * Float(thing.scale) }
            long[supply, default: []].append(Double(max(reach[0], reach[2])) * 2)
            #expect(point.isUnder(fireAtX: point.x + FireKit.radius + Double(max(reach[0], reach[2])) - 0.12, z: point.z), "\(supply) \(point.id)")
        }
        let sticks = try #require(long[.wood]), stones = try #require(long[.stone])
        #expect(sticks.allSatisfy { (0.6...2.3).contains($0) } && sticks.reduce(0, +) / Double(sticks.count) > 1.1)
        #expect(stones.allSatisfy { (0.22...0.6).contains($0) })
    }

    /// Something that lies on the ground and throws no shadow hangs over it. Across the
    /// clearing nobody can tell, and there are two hundred of them. A shadow is only thrown for
    /// certain by what has a shape of its own: see `toItself`.
    @Test func whatLiesNearThemThrowsAShadow() throws {
        let nodes = try nodes(), drawn = nodes.childNodes
        func shaded(from place: SIMD2<Double>) -> [Bool] {
            nodes.shade(around: place)
            return drawn.map(\.castsShadow)
        }
        #expect(shaded(from: SIMD2(20, 31)) == [true, true])
        #expect(shaded(from: SIMD2(8.5, 30)) == [true, false])
        #expect(shaded(from: SIMD2(60, 30)) == [false, false])
        #expect(shaded(from: SIMD2(26, 28)) == [true, true])
        let shapes = drawn.compactMap(\.geometry).map(ObjectIdentifier.init)
        #expect(Set(shapes).count == drawn.count)
        let twins = ForageNodes(points: [], loose: [Self.stick, Loose(point: ForagePoint(id: 2, x: 40, z: 30, kind: .loose(.wood)), thing: Self.stick.thing)],
                                on: Ground.flat(), props: try #require(Props(terrain: Ground.flat(), in: .module))).childNodes
        #expect(try #require(twins.first?.geometry) !== (try #require(twins.last?.geometry)))
    }

    /// Gone when it has been taken, and back when there is another. A fire that is laid on it
    /// is on top of it, and when that is put out it was there all along.
    @Test func whatIsTakenOrUnderAFireIsNotThere() throws {
        let nodes = try nodes(), now = Date(), fire = FirePosition(id: UUID(), x: 26.3, z: 30)
        func seen(_ pickedAt: [Int: Date], _ fires: [FirePosition], after seconds: Double = 0) -> [Bool?] {
            nodes.reconcile(pickedAt: pickedAt, under: fires, now: now.addingTimeInterval(seconds))
            return [0, 1].map { nodes.isHidden(id: $0).map { !$0 } }
        }
        #expect(seen([:], []) == [true, true])
        #expect(seen([0: now], []) == [false, true])
        #expect(seen([0: now], [], after: ForageField.regrowthSeconds + 1) == [true, true])
        #expect(seen([:], [fire]) == [true, false])
        #expect(seen([:], []) == [true, true])
    }
}

extension SCNGeometrySource {
    /// Where every point of it is.
    var places: [SIMD3<Float>] {
        data.withUnsafeBytes { raw in
            (0..<vectorCount).map { i in
                let at = dataOffset + i * dataStride
                return SIMD3(raw.loadUnaligned(fromByteOffset: at, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                             raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
            }
        }
    }
}
