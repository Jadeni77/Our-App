import Foundation
import simd

/// A tree that somebody has put an axe to: how many strokes it has had, from which side, and what there
/// is of it now.
///
/// It stands until the last one, however long that takes, and whoever comes back to it goes on where
/// they were. Only for the session: a notch is not written down, and a tree that is gone is.
struct Felling {
    let tree: Tree
    /// How many strokes it takes, and how many it has had, from wherever.
    let many: Int
    private(set) var strokes = 0
    var isThrough: Bool { strokes >= many }

    /// A notch: which way they strike, as a heading, how high up the tree it begins, in metres, and how
    /// many of the strokes went into it.
    private struct Cut {
        let way: Double, high: Double
        var strokes = 0
    }
    /// All of them, and the one that they struck last is the last. That is the one that it breaks behind.
    private var cuts: [Cut] = []
    private let timber: Timber, stance: simd_float4x4, ground: Double
    /// What there would be of it without that one.
    private var before: [Timber.Mesh]

    /// How high above their feet they strike first. The roof of the notch gets higher from there, and all
    /// of that is where whoever was recorded had their hands: see `Chopping.high`.
    private static let high = 0.73
    /// On a tree that stands far above them or below them it is as high as this at least, and at most.
    private static let reach = 0.42...1.2
    /// From as nearly the same side as this it is the same notch.
    private static let near = 0.5

    init(_ tree: Tree, _ timber: Timber, on terrain: Terrain) {
        (self.tree, self.timber) = (tree, timber)
        many = FellingRules.strokes(for: tree.thing.scale)
        stance = tree.thing.stance(on: terrain)
        ground = terrain.height(atX: tree.thing.x, z: tree.thing.z)
        before = [timber.wood]
    }

    /// Where the middle of the trunk is where they strike it, and how far it is from there to the bark, in
    /// metres. No trunk goes straight up from its foot.
    var spot: SIMD2<Double> {
        let at = stance * SIMD4(timber.middle(at: Self.own(Self.high, tree.thing)), 1)
        return SIMD2(Double(at.x), Double(at.z))
    }
    var thick: Double { Double(timber.radius(at: Self.own(Self.high, tree.thing))) * tree.thing.scale }

    /// The notch, for as long as there is one, and what stands there now.
    var notch: Timber.Notch? { cuts.last.map { notch($0) } }
    var wood: [Timber.Mesh] { notch.map { timber.notched(before, $0) } ?? before }

    /// What becomes of it, once it is through.
    var felled: Timber.Felled? { notch.map { timber.fell(before, behind: $0, size: Float(tree.thing.scale)) } }

    /// Where the edge of the axe goes in, in the world: where it did with the last stroke, and where it
    /// will with the next one.
    /// - Parameters:
    ///   - way: which way they strike, as a heading.
    ///   - height: of the ground that they stand on.
    func edge(from way: Double, standing height: Double) -> (last: SIMD3<Float>, next: SIMD3<Float>) {
        let now = cut(from: way, standing: height), next = edge(Cut(way: now.way, high: now.high, strokes: now.strokes + 1))
        return (now.strokes > 0 ? edge(now) : next, next)
    }

    /// One more.
    mutating func strike(from way: Double, standing height: Double) {
        let now = cut(from: way, standing: height)
        if now.way != cuts.last?.way {
            cuts.removeAll { $0.way == now.way }
            before = cuts.reduce([timber.wood]) { timber.notched($0, notch($1)) }
            cuts.append(now)
        }
        cuts[cuts.count - 1].strokes += 1
        strokes += 1
    }

    /// The notch that they strike into from there. There may be none yet.
    private func cut(from way: Double, standing height: Double) -> Cut {
        cuts.last { cos($0.way - way) > cos(Self.near) } ?? Cut(way: way, high: min(max(Self.high + height - ground, Self.reach.lowerBound), Self.reach.upperBound))
    }

    private func edge(_ cut: Cut) -> SIMD3<Float> { simd_make_float3(stance * SIMD4(notch(cut).hit(deep: Chopping.deep / Float(tree.thing.scale)), 1)) }
    private func notch(_ cut: Cut) -> Timber.Notch { Self.notch(from: cut.way, at: cut.high, in: tree.thing, timber, done: Float(cut.strokes) / Float(many)) }

    private static func notch(from way: Double, at high: Double, in tree: IslandThing, _ timber: Timber, done share: Float) -> Timber.Notch {
        let turned = way - tree.turn
        return timber.notch(from: SIMD3(Float(sin(turned)), 0, Float(cos(turned))), at: own(high, tree), done: share)
    }
    /// So many metres above the ground, in the tree's own space. Its foot is in the ground.
    private static func own(_ high: Double, _ tree: IslandThing) -> Float { Float(high / tree.scale + IslandThing.rooted) }

    // MARK: - What is written down

    /// Where the notch is, in two numbers that look like a place: on the side that was struck, and as far out
    /// from the middle of the trunk as it is high up. A record has room for these, and for which way it fell.
    var mark: SIMD2<Double>? { cuts.last.map(mark) }
    /// And where it will be if it breaks with a stroke from there.
    func mark(from way: Double, standing height: Double) -> SIMD2<Double> { mark(cut(from: way, standing: height)) }
    private func mark(_ cut: Cut) -> SIMD2<Double> { SIMD2(tree.thing.x, tree.thing.z) - SIMD2(sin(cut.way), cos(cut.way)) * cut.high }

    /// The notch that it broke behind, from what was written down of it.
    static func notch(at mark: SIMD2<Double>, in tree: IslandThing, _ timber: Timber) -> Timber.Notch {
        let off = SIMD2(tree.x, tree.z) - mark
        return notch(from: atan2(off.x, off.y), at: min(max(simd_length(off), reach.lowerBound), reach.upperBound), in: tree, timber, done: 1)
    }
}
