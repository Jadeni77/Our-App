import CoreGraphics
import Foundation
import ImageIO
import os
import simd

/// What the ground is, metre by metre: how wooded, how bare, how wet.
///
/// Drawn with the island by the same tool, because it is the same decision:
/// trees stand where the soil is deep and the slope is kind, and the shaders
/// that paint the forest floor under them and grow the grass between them have
/// to agree about where that is. So does what is heard underfoot, which is the
/// one thing outside a shader that asks.
struct GroundCover: Sendable {
    /// `<asset>-cover.png`: wood in red, bare rock in green, run-off in blue.
    static func assetName(for definition: IslandDefinition) -> String { definition.assetName + "-cover" }

    /// What there is to walk on.
    enum Kind: String, CaseIterable, Sendable { case sand, grass, leaves, rock, water }

    /// Where one kind of ground gives way to the next, from none of it to nothing
    /// else: metres above the sea, how far from level, how wooded. **The shaders
    /// that paint the ground and grow the grass are written with the same numbers**,
    /// so nobody walks on sand that sounds of leaves. They fray the edges as well,
    /// which a foot knows nothing of: for a step or two between one kind and the next
    /// it may be on the other already.
    static let sand = (none: 3.0, all: 1.5)
    static let rock = (none: 0.20, all: 0.34)
    static let wood = (none: 0.30, all: 0.62)
    /// How much steeper ground counts for being drawn bare all over, and less steep
    /// for not being bare at all, half of it each way.
    static let bare = 0.10

    private let width: Int
    /// Metres from one side of it to the other.
    private let reach: Double
    private let wood: [UInt8]
    private let rock: [UInt8]

    init(width: Int, reach: Double, wood: [UInt8], rock: [UInt8]) {
        precondition(wood.count == width * width && rock.count == wood.count, "it is square")
        self.width = width
        self.reach = reach
        self.wood = wood
        self.rock = rock
    }

    /// `nil` when there is no such picture, and then the whole island is taken
    /// for grass and sand.
    static func load(for terrain: Terrain, from bundle: Bundle) -> GroundCover? {
        let name = assetName(for: terrain.definition)
        guard let url = bundle.url(forResource: name, withExtension: "png"), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == image.height else {
            Logger(subsystem: "FarshoreKit", category: "Island").error("no ground cover called \(name, privacy: .public)")
            return nil
        }
        let width = image.width
        var pixels = [UInt8](repeating: 0, count: width * width * 4)
        // In the picture's own colours, so that drawing it is copying it.
        let colors = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let isDrawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: width, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: colors, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: width))
            return true
        }
        guard isDrawn else { return nil }
        return GroundCover(width: width, reach: terrain.extent, wood: stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] },
                           rock: stride(from: 1, to: pixels.count, by: 4).map { pixels[$0] })
    }

    /// 0 in the open, 1 under the trees.
    func wood(atX x: Double, z: Double) -> Double { read(wood, x, z) }

    /// What a foot comes down on. The shader mixes these where they meet; a foot
    /// is on one or the other. It goes by how the island was made: a hole in a meadow has steep sides, and no rock comes of that.
    func kind(atX x: Double, z: Double, on terrain: Terrain) -> Kind {
        let terrain = terrain.untouched
        let above = terrain.height(atX: x, z: z) - terrain.definition.seaLevel
        guard above > -Self.puddle else { return .water }
        let rise = terrain.steepness(atX: x, z: z, within: 1), steep = 1 - 1 / (1 + rise * rise).squareRoot()
        func isMostly(_ edge: (none: Double, all: Double), _ value: Double) -> Bool { simd_smoothstep(edge.none, edge.all, value) > 0.5 }
        if isMostly(Self.rock, steep + (read(rock, x, z) - 0.5) * Self.bare) { return .rock }
        if isMostly(Self.sand, above) { return .sand }
        return isMostly(Self.wood, wood(atX: x, z: z)) ? .leaves : .grass
    }

    /// Metres of water that make a splash.
    private static let puddle = 0.05

    private func read(_ layer: [UInt8], _ x: Double, _ z: Double) -> Double {
        func cell(_ at: Double) -> Int { min(max(Int(at / reach * Double(width)), 0), width - 1) }
        return Double(layer[cell(z) * width + cell(x)]) / 255
    }
}
