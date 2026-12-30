import Foundation
import SceneKit
import simd

/// Their spear, as far as it is the island's business: what they aim it at and how that is looked at, that it flies, and what it is in then.
///
/// What their body does for it is in `PlayerNode`, how it flies and what it hits in `SpearRules`, and what there is to be seen of it then in
/// `ThrownSpear`. Here it comes together.
final class Spearing: Grounded {
    let thrown: ThrownSpear
    private var ground: SpearRules.Ground
    var terrain: Terrain {
        get { ground.terrain }
        set { ground.terrain = newValue }
    }
    func hasChanged(at cells: Set<CellIndex>) { thrown.settle(on: terrain) }
    /// What there has been to hear of it since the last picture, and where. Not in their hands: that is `Cast`.
    private(set) var noises: [(what: Noise, at: SIMD2<Double>)] = []
    /// Which of the deer it is in.
    private(set) var prey: Int?
    /// What is in the middle of the picture, as long as they aim.
    private(set) var sight: SpearRules.Hit?

    /// How much of the view is over their shoulder and close to it, 0 to 1.
    var closeness: Double { Double(view.at) }
    private var view = Slide()
    /// For how many seconds it stays there still. Whoever has thrown it wants to see where it goes.
    private var stays = 0.0
    private static let lingers = 0.7, closes = 0.45, opens = 0.7

    /// Whether the thumb on the stick has been there since before they were asked to aim, and whether the spear has only just left their hand.
    private var isHeldBack = false, isNew = false

    /// - Parameters:
    ///   - shape: what it looks like, if anybody looks at it.
    ///   - things: what grows and lies on the island, and `pack` how that looks.
    init(_ shape: SCNGeometry?, on terrain: Terrain, _ things: [IslandThing], _ pack: MeshPack?, cover: GroundCover?) {
        thrown = ThrownSpear(shape)
        ground = SpearRules.Ground(terrain: terrain, obstacles: .none, skins: pack.map { Skins(things, on: terrain, $0) } ?? .none, cover: cover)
    }

    /// They are to aim it.
    /// - Parameter stick: where the thumb on the stick is just now.
    func begin(_ player: PlayerNode, stick: SIMD2<Double>) {
        player.aim()
        isHeldBack = stick != .zero
    }

    /// What of that thumb is for their feet. Whoever was walking stops, and stands there for as long as they aim, wherever it stays. To walk off it has to
    /// push once more. And nobody walks off while their arm is on its way.
    func feet(_ stick: SIMD2<Double>, of player: PlayerNode) -> SIMD2<Double> {
        if stick == .zero || !player.isToThrow { isHeldBack = false }
        return isHeldBack || player.isThrowing ? .zero : stick
    }

    /// It has just left their hand.
    func fly(from player: PlayerNode) {
        guard let lie = player.person?.hands?.aimed, let mark = player.mark else { return }
        thrown.fly(from: lie, toward: mark, by: SIMD2(player.worldX, player.worldZ))
        (isNew, prey) = (true, nil)
    }

    /// One picture of it, once everybody is where they are in that.
    /// - Parameter shot: from where, and which way, that is seen.
    /// - Returns: what has become of it since the last one.
    func step(_ seconds: Double, _ player: PlayerNode, seen shot: Shot, among quarry: [any Quarry], _ obstacles: Obstacles) -> [ThrownSpear.Event] {
        ground.obstacles = obstacles
        // In the one in which it leaves their hand it is still there.
        let events = isNew ? [] : thrown.step(seconds, on: ground, among: quarry)
        isNew = false
        noises = events.compactMap(Self.noise)
        for case .hits(let into) in events { if case .deer(let id) = into.what { prey = id } }
        let isAtIt = player.isAiming || player.isThrowing
        stays = player.isThrowing || thrown.isInTheAir ? Self.lingers : player.velocity == .zero ? max(stays - seconds, 0) : 0
        let isClose = isAtIt || stays > 0
        view.go(to: isClose ? 1 : 0, in: isClose ? Self.closes : Self.opens, on: seconds)
        guard isAtIt else {
            (sight, player.mark) = (nil, nil)
            return events
        }
        let seen = SpearRules.sight(from: shot.eye, along: simd_normalize(shot.aim - shot.eye), past: SIMD2(player.worldX, player.worldZ), on: ground, among: quarry)
        (sight, player.mark) = (seen.on, seen.at)
        return events
    }

    static func noise(of event: ThrownSpear.Event) -> (what: Noise, at: SIMD2<Double>)? {
        switch event {
        case .hits(let into):
            let what: Noise = switch into.what { case .ground: .stab; case .wood: .thunk; case .stone: .clatter; case .sea: .splash; case .deer, .hare: .struck }
            return (what, SIMD2(into.at.x, into.at.z))
        case .drops(let at): return (.pole, SIMD2(at.x, at.z))
        case .comesOff, .lies: return nil
        }
    }

    /// Somebody has it again.
    func take() {
        thrown.take()
        prey = nil
    }

    /// The animal that it was in is not there any more.
    /// - Returns: where it lies now, if it was in one.
    func drop() -> SIMD2<Double>? {
        guard prey != nil else { return nil }
        prey = nil
        return thrown.lie(on: ground)
    }

    /// How they get it from where it is.
    func way(for player: PlayerNode, on terrain: Terrain, among obstacles: Obstacles) -> Fetching {
        Fetching(blunt: thrown.blunt, point: thrown.point, from: SIMD2(player.worldX, player.worldZ), on: terrain, among: obstacles)
    }

    /// It is in that one from now on, and goes wherever it goes. What counts as a hit is a little more than there is of a deer, and one that is only just in
    /// that is moved into its body.
    func stay(in body: DeerBody) {
        let spine = Self.spine.compactMap(body.model.figure.bone).map { body.pelt.bones[$0] }
        var best: (bone: SCNNode, off: SIMD3<Double>, most: Double)?
        for (n, (bone, next)) in zip(spine, spine.dropFirst()).enumerated() {
            let from = SIMD3<Double>(bone.simdWorldPosition), way = SIMD3<Double>(next.simdWorldPosition) - from
            let part = min(max(simd_dot(thrown.point - from, way) / max(simd_dot(way, way), 1e-9), 0), 1), off = from + way * part - thrown.point
            if best.map({ simd_length(off) < simd_length($0.off) }) ?? true { best = (bone, off, n < 4 ? 0.10 : 0.05) }
        }
        guard let best else { return }
        let far = simd_length(best.off)
        if far > best.most { thrown.move(by: best.off * (1 - best.most / far)) }
        thrown.stay(in: best.bone)
    }
    private static let spine = ["hips", "loin", "back", "chest", "neck1", "neck2", "neck3", "head"]
}
