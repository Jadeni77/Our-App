import SceneKit
import simd

/// The animals of the island: what they are about, and what there is to be seen of it.
///
/// What they do is up to `Wildlife`. This tells it what there is to be noticed, and shows what comes of that.
final class Fauna {
    private(set) var life: Wildlife
    /// `nil` where there is nothing to be looked at.
    let nodes: WildlifeNodes?
    private var ground: DeerGround
    /// What there has been to hear of them since the last picture, and where.
    private(set) var noises: [(what: Noise, at: SIMD2<Double>)] = []
    /// Which of them somebody has taken, and when.
    private var taken: [Int: Date]

    /// - Parameters:
    ///   - camps: where somebody lives.
    ///   - dawn: when the day begins.
    init(on terrain: Terrain, cover: GroundCover?, among obstacles: Obstacles, camps: [SIMD2<Double>], dawn: Date, hour: Double, taken: [Int: Date], isDressed: Bool, in bundle: Bundle) {
        ground = DeerGround(terrain: terrain, cover: cover, obstacles: obstacles, camps: camps)
        life = Wildlife(terrain.definition.herds, day: SessionClock.number(of: dawn), hour: hour, on: ground)
        self.taken = taken
        nodes = isDressed ? WildlifeNodes(life.deer, in: bundle) : nil
        if !DeerRules.missing(taken, at: dawn).isEmpty { settle(dawn: dawn, hour: hour, among: obstacles, camps: camps) }
    }

    /// They are where they are at that hour, and nothing has frightened them yet. Those that somebody has taken lately are not there.
    func settle(dawn: Date, hour: Double, among obstacles: Obstacles, camps: [SIMD2<Double>]) {
        (ground.obstacles, ground.camps) = (obstacles, camps)
        life.settle(day: SessionClock.number(of: dawn), hour: hour, without: DeerRules.missing(taken, at: dawn), on: ground)
    }

    func step(_ seconds: Double, hour: Double, near somebody: Wildlife.Somebody?, among obstacles: Obstacles, camps: [SIMD2<Double>]) {
        (ground.obstacles, ground.camps) = (obstacles, camps)
        noises = life.step(seconds, hour: hour, near: somebody, on: ground).map { (.snort, $0) }
    }

    #if DEBUG
    /// Some of them where somebody wants a picture of them, at what they do for as long as that takes: see `Stage`.
    func pose(_ deer: [Deer]) { life.put(deer) }
    #endif

    func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) { life.hear(racket, at: place) }

    /// A spear from there has hit that one.
    func strike(_ id: Int, from place: SIMD2<Double>) { life.strike(id, from: place) }

    /// Somebody has it now.
    func take(_ id: Int, _ now: Date) {
        life.take(id)
        taken[id] = now
    }

    /// - Parameter isSeen: nobody sees any of them asleep.
    func show(seconds: Double, eye: SIMD3<Float>, isSeen: Bool) {
        guard let nodes else { return }
        nodes.root.isHidden = !isSeen
        // What there was to hear was in the last picture, and nothing has happened since.
        guard isSeen else { return noises = [] }
        noises += nodes.show(life.deer, seconds: seconds, eye: eye) { [terrain = ground.terrain] in terrain.height(atX: $0.x, z: $0.y) }
    }
}
