import Foundation
import simd

/// What trees, rocks and fallen trunks are to something that flies at them: as they are to be seen, and not the round that somebody walks
/// into. A trunk is half as thick as that and bends away from it, a rock is longer than it is wide, and a bush stops nothing.
struct Skins: Sendable {
    static let none = Skins()

    /// The surface of one of them, in its own space.
    struct Shape: Sendable {
        private typealias Face = (at: SIMD3<Float>, one: SIMD3<Float>, two: SIMD3<Float>)
        /// All of its faces, by how high up they are. One that goes through more than one of those bands is in each of them.
        private var bands: [[Face]] = []
        private let low: Float
        private static let high: Float = 0.12
        /// How far it reaches from where it stands.
        let reach: Float

        init(_ points: [SIMD3<Float>], _ indices: [UInt32]) {
            low = points.map(\.y).min() ?? 0
            reach = points.map { simd_length(SIMD2($0.x, $0.z)) }.max() ?? 0
            bands = Array(repeating: [], count: Int(((points.map(\.y).max() ?? 0) - low) / Self.high) + 1)
            for n in stride(from: 0, to: indices.count - 2, by: 3) {
                let (a, b, c) = (points[Int(indices[n])], points[Int(indices[n + 1])], points[Int(indices[n + 2])])
                for band in self.bands(from: min(a.y, b.y, c.y), to: max(a.y, b.y, c.y)) { bands[band].append((a, b - a, c - a)) }
            }
        }

        private func bands(from a: Float, to b: Float) -> Range<Int> {
            let first = max(Int(((a - low) / Self.high).rounded(.down)), 0), last = min(Int(((b - low) / Self.high).rounded(.down)), bands.count - 1)
            return first..<max(last + 1, first)
        }

        /// - Returns: after how much of the way from the one spot to the other it is got into, and which way is out of it there.
        func hit(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> (part: Float, out: SIMD3<Float>)? {
            let way = to - from
            var first: (part: Float, out: SIMD3<Float>)?
            for band in bands(from: min(from.y, to.y), to: max(from.y, to.y)) {
                for face in bands[band] {
                    let across = simd_cross(way, face.two), size = simd_dot(face.one, across)
                    guard abs(size) > 1e-12 else { continue }
                    let off = from - face.at, u = simd_dot(off, across) / size
                    guard u >= 0, u <= 1 else { continue }
                    let turned = simd_cross(off, face.one), v = simd_dot(way, turned) / size, part = simd_dot(face.two, turned) / size
                    guard v >= 0, u + v <= 1, part >= 0, part <= first?.part ?? 1 else { continue }
                    let out = simd_cross(face.one, face.two)
                    first = (part, simd_dot(out, way) > 0 ? -out : out)
                }
            }
            return first
        }
    }

    private struct Thing {
        /// `nil` for what stops nothing.
        let shape: Int?, what: SpearRules.Hit
        /// From its own space into the world, and back.
        let stance: simd_float4x4, own: simd_float4x4
        /// What it is to somebody who walks. As long as there is that, there is it.
        let obstacle: Obstacle
    }
    private var shapes: [Shape] = [], things: [Thing] = []
    /// Which of them there are in every square: where they are, and as far as they reach.
    private var squares: [SIMD2<Int>: [Int]] = [:]
    private var known: [SIMD2<Double>: Obstacle] = [:]
    private static let square = 4.0

    private init() {}

    /// - Parameters:
    ///   - things: with how each of them stands, and what it is to get into. One without a shape stops nothing.
    init(_ things: [(thing: IslandThing, stance: simd_float4x4, what: SpearRules.Hit, shape: Int?)], shapes: [Shape]) {
        self.shapes = shapes
        for (thing, stance, what, shape) in things {
            self.things.append(Thing(shape: shape, what: what, stance: stance, own: stance.inverse, obstacle: thing.obstacle))
            if thing.girth > 0 { known[SIMD2(thing.x, thing.z)] = thing.obstacle }
            guard let shape else { continue }
            let reach = Double(shapes[shape].reach) * thing.scale, low = Self.square(thing.x - reach, thing.z - reach), high = Self.square(thing.x + reach, thing.z + reach)
            for i in low.x...high.x { for j in low.y...high.y { squares[SIMD2(i, j), default: []].append(self.things.count - 1) } }
        }
    }

    private static func square(_ x: Double, _ z: Double) -> SIMD2<Int> { SIMD2(Int((x / square).rounded(.down)), Int((z / square).rounded(.down))) }

    /// Whether what somebody walks into there is one of these.
    func knows(_ obstacle: Obstacle) -> Bool { known[SIMD2(obstacle.x, obstacle.z)] == obstacle }

    /// The first of them that is got into on that short way, where, and after how much of it.
    /// - Parameters:
    ///   - obstacles: what there is just now. One of these that is not among them has been cut down.
    ///   - earth: what somebody has done to the ground. What is too small to walk into is not among those, and has gone from where somebody has dug.
    func hit(_ from: SIMD3<Double>, _ to: SIMD3<Double>, among obstacles: Obstacles, in earth: Earthwork) -> (part: Double, into: SpearRules.Landing)? {
        let (a, b) = (Self.square(from.x, from.z), Self.square(to.x, to.z))
        var first: (part: Double, into: SpearRules.Landing)?
        for n in (squares[a] ?? []) + (a == b ? [] : squares[b] ?? []) {
            let thing = things[n]
            let known = thing.obstacle, isThere = known.radius > 0 ? obstacles.has(known) : !earth.isTorn(atX: known.x, z: known.z)
            guard let shape = thing.shape, isThere else { continue }
            func own(_ at: SIMD3<Double>) -> SIMD3<Float> { simd_make_float3(thing.own * SIMD4(SIMD3<Float>(at), 1)) }
            guard let hit = shapes[shape].hit(own(from), own(to)), Double(hit.part) <= first?.part ?? 1 else { continue }
            let out = simd_normalize(simd_make_float3(thing.stance * SIMD4(hit.out, 0)))
            first = (Double(hit.part), SpearRules.Landing(what: thing.what, at: from + (to - from) * Double(hit.part), out: SIMD3<Double>(out)))
        }
        return first
    }
}

extension Skins {
    /// All that stands or lies on the island and is as hard as wood or stone.
    init(_ things: [IslandThing], on terrain: Terrain, _ pack: MeshPack) {
        var shapes: [Shape] = [], names: [String: Int] = [:]
        /// Of a tree only the trunk: its twigs give way.
        func shape(_ name: String, isTree: Bool) -> Int? {
            if let known = names[name] { return known }
            guard let mesh = pack.mesh(name), let whole = isTree ? mesh.pieces().max(by: { $0.points.count < $1.points.count }) : mesh else { return nil }
            shapes.append(Shape(whole.points, whole.indices))
            names[name] = shapes.count - 1
            return shapes.count - 1
        }
        let all = things.compactMap { thing -> (IslandThing, simd_float4x4, SpearRules.Hit, Int?)? in
            let stance = thing.stance(on: terrain)
            switch thing.kind {
            case .tall: return (thing, stance, .wood, shape("tall-wood", isTree: true))
            case .windbent: return (thing, stance, .wood, shape("windbent-wood", isTree: true))
            case .rock: return (thing, stance, .stone, shape("rock\(thing.variant % 6)", isTree: false))
            case .log: return (thing, stance, .wood, shape("log", isTree: false))
            case .bush: return (thing, stance, .wood, nil)
            case .shrub, .fern, .driftwood, .shell, .stone: return nil
            }
        }
        self.init(all.map { (thing: $0.0, stance: $0.1, what: $0.2, shape: $0.3) }, shapes: shapes)
    }
}
