import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// Which version of the ground is drawn from where. SceneKit chooses between them as
/// it draws, so the only way to know is to look.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct TerrainNodeTests {
    private let terrain: Terrain
    private let ground: TerrainNode
    private let scene = SCNScene(), eye = SCNNode()
    private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)

    /// The island, green where all of it is there and red where it is drawn from only
    /// some of its points.
    init() throws {
        func paint(_ color: UIColor) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = color
            return material
        }
        terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        ground = TerrainNode(terrain: terrain, material: SCNMaterial())
        // Copies, because the ground is made on many threads at once, and a shape that was
        // made on another one keeps the colour it was given there.
        func painted(_ shape: SCNGeometry?, _ material: SCNMaterial) throws -> SCNGeometry {
            let copy = try #require(shape?.copy() as? SCNGeometry)
            copy.materials = [material]
            copy.name = shape?.name
            return copy
        }
        let green = paint(.green), red = paint(.red)
        for piece in ground.childNodes where piece.geometry != nil {
            let whole = try painted(piece.geometry, green)
            whole.levelsOfDetail = try whole.levelsOfDetail?.map { SCNLevelOfDetail(geometry: try painted($0.geometry, red), worldSpaceDistance: $0.worldSpaceDistance) }
            piece.geometry = whole
        }
        eye.camera = SCNCamera()
        eye.camera?.zNear = 0.1
        eye.camera?.zFar = 2000
        scene.background.contents = UIColor.black
        scene.rootNode.addChildNode(ground)
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
    }

    /// How many dots of each there are in what is seen from so high above that spot,
    /// turned that way and looking so far down.
    ///
    /// - Parameter isNearOnly: only the lower half of it, which is what is at your feet.
    private func look(from spot: SIMD2<Double>, up: Double, turned: Double, down: Double, isNearOnly: Bool = false) throws -> (green: Int, red: Int) {
        let across = 32
        eye.simdPosition = SIMD3(Float(spot.x), Float(terrain.height(atX: spot.x, z: spot.y) + up), Float(spot.y))
        eye.simdOrientation = simd_quatf(angle: Float(turned), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -Float(down), axis: SIMD3(1, 0, 0))
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: across, height: across), antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: across))
        let dots = stride(from: isNearOnly ? bytes.count / 2 : 0, to: bytes.count, by: 4)
        return (dots.count { bytes[$0 + 1] > 128 && bytes[$0] < 128 }, dots.count { bytes[$0] > 128 && bytes[$0 + 1] < 128 })
    }

    /// **All of the ground near you is there, whichever way you look.** Drawn as it is
    /// for somebody two hundred metres off, it is four metres from one point to the
    /// next: it covers half a spring and the grass with it, and runs along the sea in
    /// straight lines.
    @Test(arguments: [SIMD2(240.0, 262.0), SIMD2(150.0, 170.0), SIMD2(350.0, 330.0)])
    func theGroundNearYouIsDrawnInFull(_ spot: SIMD2<Double>) throws {
        for turn in 0..<8 {
            let seen = try look(from: spot, up: 1.7, turned: Double(turn) * .pi / 4, down: 0.65, isNearOnly: true)
            #expect(seen.green > 500 && seen.red == 0, "\(seen) from \(spot), turned \(turn)")
        }
    }

    /// Not only at your feet. Grass stands up to forty metres off, and it stands on the
    /// ground as it is when all of it is there.
    @Test func theGroundIsDrawnInFullAsFarAsTheGrassGoes() throws {
        for piece in ground.childNodes {
            guard let whole = piece.geometry else { continue }
            let reach = Self.points(of: whole).map(simd_length).max() ?? 0, first = try #require(whole.levelsOfDetail?.map(\.worldSpaceDistance).min())
            #expect(first - CGFloat(reach) > 50, "\(whole.name ?? ""): from \(first) m, and \(reach) m across to its corner")
        }
    }

    /// And from far enough away it is not, which is what an island this size is
    /// affordable by.
    @Test func theGroundFarAwayIsDrawnFromFewerPoints() throws {
        for turn in 0..<4 {
            let seen = try look(from: SIMD2(256, 256), up: 60, turned: Double(turn) * .pi / 2, down: 0.2)
            #expect(seen.red > 40, "\(seen), turned \(turn)")
        }
    }

    /// It is where whoever walks on it believes it to be. All that is missing is what
    /// lies too deep to be seen.
    @Test func everyPieceOfGroundIsInItsPlace() throws {
        let pieces = ground.childNodes.filter { $0.geometry != nil }, missing = ground.childNodes.filter { $0.geometry == nil }
        #expect(pieces.count > 100 && missing.count > 20, "\(pieces.count) pieces, \(missing.count) missing")
        for hole in missing {
            // All of it, because a rock can stand up out of the deep.
            let half = ChunkGrid.cellsPerChunk / 2, middle = hole.simdPosition
            var highest = 0.0
            for x in -half...half {
                for z in -half...half { highest = max(highest, terrain.height(atX: Double(middle.x) + Double(x), z: Double(middle.z) + Double(z))) }
            }
            #expect(highest <= terrain.definition.seaLevel - TerrainNode.unseen, "\(highest) m high at \(middle)")
        }
        for piece in pieces {
            let points = Self.points(of: try #require(piece.geometry)), across = ChunkGrid.cellsPerChunk + 1
            let there = [0, across - 1, across * across / 2, across * across - 1].map { piece.simdConvertPosition(points[$0], to: nil) }
            for point in there { #expect(abs(Double(point.y) - terrain.height(atX: Double(point.x), z: Double(point.z))) < 0.01, "\(piece.geometry?.name ?? "")") }
            #expect(piece.geometry?.name == "chunk-\(Int(there[0].x) / ChunkGrid.cellsPerChunk)-\(Int(there[0].z) / ChunkGrid.cellsPerChunk)")
        }
    }

    /// Two pieces side by side are each measured from their own middle, and do not
    /// always round to the same dot. What shows between them then is a skirt, and
    /// without one it is the sky.
    @Test func everyPieceOfGroundHasASkirt() throws {
        for piece in ground.childNodes {
            guard let whole = piece.geometry else { continue }
            let versions = [whole] + (whole.levelsOfDetail?.compactMap(\.geometry) ?? []), steps = [1] + TerrainNode.coarser.map(\.everyNth)
            #expect(versions.count == steps.count)
            for (version, step) in zip(versions, steps) {
                let across = ChunkGrid.cellsPerChunk / step + 1
                #expect(Self.points(of: version).count == across * across + 4 * across, "\(version.name ?? ""), every \(step)")
            }
        }
    }

    /// **Rebuilding only what changed is what this rests on.** Whoever digs does that many times a second.
    @Test func onlyWhatSomebodyHasBeenAtIsMadeAgain() throws {
        var hills = Ground.drawn { x, z in 30 + sin(x * 0.21) * 3 + cos(z * 0.17) * 3 }
        let node = TerrainNode(terrain: hills, material: SCNMaterial()), pieces = node.childNodes
        #expect(pieces.count == 4)
        let before = pieces.map(\.geometry), places = pieces.map(\.simdPosition)
        hills.dig(SIMD2(10, 12), deep: 0.5)
        hills.dig(SIMD2(21, 23), deep: 0.5)
        node.terrain = hills
        node.hasChanged(at: hills.earth.changed(from: Earthwork()))
        let isNew = zip(pieces, before).map { $0.geometry !== $1 }, names = pieces.map { $0.geometry?.name ?? "" }
        #expect(zip(names, isNew).filter(\.1).map(\.0) == ["chunk-0-0"])
        #expect(pieces.map(\.simdPosition) == places)
        let piece = try #require(pieces.first { $0.geometry?.name == "chunk-0-0" }), shape = try #require(piece.geometry)
        let there = Self.points(of: shape).map { piece.simdConvertPosition($0, to: nil) }.first { $0.x == 10 && $0.z == 12 }
        #expect(abs(Double(try #require(there).y) - hills.height(atX: 10, z: 12)) < 0.001)
        #expect(shape.materials == before[0]?.materials)
        // A hole between two of the points that there are from far off is there for longer.
        let far = try #require(shape.levelsOfDetail?.first).worldSpaceDistance
        #expect(far > 120, "\(far) m")
    }

    /// Lumps of earth are there up close, and not from eighty metres off.
    @Test func crumbsAreThereUpCloseOnly() throws {
        var hills = Ground.flat()
        hills.dig(SIMD2(12, 12), deep: 0.5)
        let node = TerrainNode(terrain: hills, material: SCNMaterial())
        let shape = try #require(node.childNodes.compactMap(\.geometry).first { $0.name == "chunk-0-0" })
        let versions = [shape] + (shape.levelsOfDetail?.compactMap(\.geometry) ?? [])
        let crumbs = zip(versions, [1, 2, 4]).map { version, step in
            Self.points(of: version).count - TerrainMeshBuilder.mesh(for: ChunkIndex(x: 0, z: 0), in: hills, everyNth: step, skirt: 1).points.count
        }
        #expect(crumbs[0] > 100, "\(crumbs)")
        #expect(crumbs.dropFirst() == [0, 0], "\(crumbs)")
    }

    private static func points(of shape: SCNGeometry) -> [SIMD3<Float>] {
        guard let source = shape.sources(for: .vertex).first else { return [] }
        return source.data.withUnsafeBytes { raw in
            (0..<source.vectorCount).map { SIMD3(raw.loadUnaligned(fromByteOffset: source.dataOffset + $0 * source.dataStride, as: SCNVector3.self)) }
        }
    }
}
