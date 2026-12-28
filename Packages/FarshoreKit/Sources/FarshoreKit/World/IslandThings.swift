import Foundation

/// A tree, a bush, a stone: something the island was drawn with.
public struct IslandThing: Equatable, Sendable {
    /// In the order `Tools/farshore-assets/island.py` writes them.
    public enum Kind: UInt8, CaseIterable, Sendable {
        case tall, windbent, bush, shrub, fern, rock, driftwood, log, shell, stone
    }

    public let kind: Kind
    public let x: Double
    public let z: Double
    /// Radians about the vertical.
    public let turn: Double
    public let scale: Double
    /// Picks between shapes of the same kind.
    public let variant: Int

    /// How far from its centre it is solid, in metres. Zero is walked through.
    public var girth: Double {
        switch kind {
        case .tall: return 0.17 * scale
        case .windbent: return 0.30 * scale
        case .rock: return scale > 0.35 ? 0.95 * scale : 0
        case .bush: return 0.28 * scale
        case .log: return 0.45 * scale
        case .shrub, .fern, .driftwood, .shell, .stone: return 0
        }
    }

    /// How far from its centre its leaves reach, if it is something low that grows.
    var spread: Double { 0.55 * scale }

    /// How far from its centre its leaves hide what is behind them, and from how high over the ground to how high. A fern hides nothing but that.
    var leaves: (wide: Double, from: Double, to: Double)? {
        switch kind {
        case .tall: return (1.7 * scale, 2.1 * scale, 4.7 * scale)
        case .windbent: return (2.1 * scale, 1.5 * scale, 3.4 * scale)
        case .bush: return (0.95 * scale, 0, 2.3 * scale)
        case .shrub: return (0.6 * scale, 0, 1.4 * scale)
        case .fern, .rock, .driftwood, .log, .shell, .stone: return nil
        }
    }

    /// What it is good for, if it can be picked up.
    public var supply: Supply? {
        switch kind {
        case .driftwood: return .wood
        case .stone: return .stone
        case .tall, .windbent, .bush, .shrub, .fern, .rock, .log, .shell: return nil
        }
    }

    /// The same, as something to walk into.
    public var obstacle: Obstacle {
        switch kind {
        case .rock: return Obstacle(x: x, z: z, radius: girth, top: 0.9 * scale)
        case .log: return Obstacle(x: x, z: z, radius: girth, top: 0.5 * scale)
        default: return Obstacle(x: x, z: z, radius: girth)
        }
    }
}

/// Everything that was placed on the island by hand or by the island tool, in
/// file order — so a thing's place in the list can one day be its name.
enum IslandThings {
    private static let stride = 12

    /// Missing or malformed is an empty island, not an error: bare ground can
    /// still be walked on.
    static func load(_ definition: IslandDefinition, from bundle: Bundle) -> [IslandThing] {
        guard let url = bundle.url(forResource: definition.assetName, withExtension: "things"),
              let data = try? Data(contentsOf: url) else { return [] }
        return read(data)
    }

    static func read(_ data: Data) -> [IslandThing] {
        data.withUnsafeBytes { raw in
            (0..<(raw.count / stride)).compactMap { i in
                let at = i * stride
                guard let kind = IslandThing.Kind(rawValue: raw[at]) else { return nil }
                let x = raw.loadUnaligned(fromByteOffset: at + 4, as: Float32.self)
                let z = raw.loadUnaligned(fromByteOffset: at + 8, as: Float32.self)
                return IslandThing(kind: kind, x: Double(x), z: Double(z), turn: Double(raw[at + 1]) / 255 * 2 * .pi,
                                   scale: Double(raw[at + 2]) / 64, variant: Int(raw[at + 3]))
            }
        }
    }
}
