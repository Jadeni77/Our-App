import SceneKit
import simd

/// The animals of the island: what they are about, and what there is to be seen of it.
///
/// What the deer do is up to `Wildlife`, what the gulls do to `Gulls`, what the crabs do to `Crabs`, what the hares do to `Hares` and what the fish do to `Shoals`. This
/// tells them what there is to be noticed, and shows what comes of that.
final class Fauna: Grounded {
    private(set) var life: Wildlife
    private(set) var gulls: Gulls
    private(set) var crabs: Crabs
    private(set) var hares: Hares
    private(set) var shoals: Shoals
    /// `nil` where there is nothing to be looked at.
    let nodes: WildlifeNodes?, birds: GullNodes?, shells: CrabNodes?, furs: HareNodes?, fins: FishNodes?
    private var ground: DeerGround, shore: Shore
    var terrain: Terrain {
        get { ground.terrain }
        set { (ground.terrain, shore.terrain) = (newValue, newValue) }
    }
    /// What there has been to hear of them since the last picture, and where.
    private(set) var noises: [(what: Noise, at: SIMD2<Double>)] = []
    /// Where a fish has come out of the sea since then or gone back into it, and how hard.
    var splashes: [(at: SIMD2<Double>, hard: Double, isDown: Bool)] { shoals.splashes }
    /// Which of them somebody has taken, and when.
    private var taken: [Int: Date]

    /// - Parameters:
    ///   - camps: where somebody lives.
    ///   - dawn: when the day begins.
    init(on terrain: Terrain, cover: GroundCover?, among obstacles: Obstacles, camps: [SIMD2<Double>], dawn: Date, hour: Double, taken: [Int: Date], isDressed: Bool, in bundle: Bundle) {
        ground = DeerGround(terrain: terrain, cover: cover, obstacles: obstacles, camps: camps)
        shore = Shore(terrain: terrain, obstacles: obstacles, camps: camps)
        life = Wildlife(terrain.definition.herds, day: SessionClock.number(of: dawn), hour: hour, on: ground)
        gulls = Gulls(terrain.definition.flocks, day: SessionClock.number(of: dawn), hour: hour, on: shore)
        crabs = Crabs(terrain.definition.crabs, day: SessionClock.number(of: dawn), on: shore)
        hares = Hares(terrain.definition.hares, day: SessionClock.number(of: dawn), on: ground.forAHare)
        shoals = Shoals(terrain.definition.shoals, day: SessionClock.number(of: dawn), on: shore)
        self.taken = taken
        nodes = isDressed ? WildlifeNodes(life.deer, in: bundle) : nil
        birds = isDressed ? GullNodes(gulls.all, in: bundle) : nil
        shells = isDressed ? CrabNodes(crabs.all, in: bundle) : nil
        furs = isDressed ? HareNodes(hares.all, in: bundle) : nil
        fins = isDressed ? FishNodes(in: bundle) : nil
        if !DeerRules.missing(taken, at: dawn).isEmpty { settle(dawn: dawn, hour: hour, among: obstacles, camps: camps) }
    }

    /// They are where they are at that hour, and nothing has frightened them yet. Those that somebody has taken lately are not there.
    /// - Parameter isMorning: whether another day has begun. Every crab, every hare and every fish is there again then, and not before.
    func settle(dawn: Date, hour: Double, isMorning: Bool = true, among obstacles: Obstacles, camps: [SIMD2<Double>]) {
        know(obstacles, camps)
        life.settle(day: SessionClock.number(of: dawn), hour: hour, without: DeerRules.missing(taken, at: dawn), on: ground)
        gulls.settle(day: SessionClock.number(of: dawn), hour: hour, on: shore)
        guard isMorning else { return }
        crabs.settle(day: SessionClock.number(of: dawn), on: shore)
        hares.settle(day: SessionClock.number(of: dawn), on: ground.forAHare)
        shoals.settle(day: SessionClock.number(of: dawn), on: shore)
    }

    /// What is in their way, and where somebody lives.
    private func know(_ obstacles: Obstacles, _ camps: [SIMD2<Double>]) {
        (ground.obstacles, ground.camps) = (obstacles, camps)
        (shore.obstacles, shore.camps) = (obstacles, camps)
    }

    /// - Returns: the traps that have come down over a hare just now: see `Hares.step`.
    func step(_ seconds: Double, hour: Double, near somebody: Wildlife.Somebody?, among obstacles: Obstacles, camps: [SIMD2<Double>], traps: [Trap], late: Set<UUID> = [], now: Date) -> [UUID] {
        know(obstacles, camps)
        noises = life.step(seconds, hour: hour, near: somebody, on: ground).map { (.snort, $0) }
        noises += gulls.step(seconds, hour: hour, near: somebody, on: shore)
        crabs.step(seconds, near: somebody, on: shore)
        shoals.step(seconds, near: somebody, on: shore)
        noises += shoals.splashes.map { (.leap(isDown: $0.isDown), $0.at) }
        return hares.step(seconds, near: somebody, traps: traps, late: late, now: now, on: ground.forAHare)
    }

    #if DEBUG
    /// Some of them where somebody wants a picture of them, at what they do for as long as that takes: see `Stage`.
    func pose(_ deer: [Deer]) { life.put(deer) }
    #endif

    func hear(_ racket: DeerRules.Racket, at place: SIMD2<Double>) {
        life.hear(racket, at: place)
        gulls.hear(racket, at: place)
        crabs.hear(racket, at: place, on: shore)
        hares.hear(racket, at: place)
        shoals.hear(racket, at: place, on: shore)
    }

    /// Somebody there throws a spear. Any gull that sees that takes it as meant for itself.
    func seeThrow(from place: SIMD2<Double>) { gulls.startle(within: GullRules.throwing, of: place) }

    /// All that a spear can hit.
    var quarry: [any Quarry] { life.deer + hares.all }
    /// A spear from there has hit that deer.
    func strike(_ id: Int, from place: SIMD2<Double>) { life.strike(id, from: place) }
    /// And one has hit that hare.
    func strike(hare id: Int) { hares.strike(id) }

    /// Somebody has it now.
    func take(_ id: Int, _ now: Date) {
        life.take(id)
        taken[id] = now
    }

    /// For whoever has a hook in the water.
    func angle<Said>(_ what: (inout Shoals, Shore) -> Said) -> Said { what(&shoals, shore) }

    /// The nearest that somebody who stands there can carry off whole: a crab that they can get hold of, or a hare that lies there.
    /// - Parameter reached: what they reach for already.
    func whole(near place: SIMD2<Double>, besides reached: [Catch] = []) -> (what: Catch, spot: SIMD2<Double>)? {
        let crab = crabs.nearest(to: place, on: shore).map { (what: Catch.crab($0.id), spot: $0.place) }
        let hare = hares.nearest(to: place) { !reached.contains(.hare($0)) }.map { (what: Catch.hare($0.id), spot: $0.place) }
        return [crab, hare].compactMap { $0 }.min { simd_distance($0.spot, place) < simd_distance($1.spot, place) }
    }
    /// How somebody takes hold of it. `nil` where there is nothing to be looked at.
    func grasp(of whole: Catch) -> Grasp? { switch whole { case .crab(let id): shells?.grasp(of: id); case .hare(let id): furs?.grasp(of: id) } }
    /// They reach for that one, and a crab stays where it is then. And after that they have it, or have gone away.
    func reach(for whole: Catch) { if case .crab(let id) = whole { crabs.reach(for: id) } }
    func release(_ whole: Catch, isTaken: Bool) {
        switch whole {
        case .crab(let id): if isTaken { crabs.take(id) } else { crabs.letGo(id) }
        case .hare(let id): if isTaken { hares.take(id) }
        }
    }

    /// - Parameters:
    ///   - held: the one that they have in their hands, and where that is.
    ///   - isSeen: nobody sees any of them asleep.
    ///   - sea: how high it stands there, and how deep it is.
    func show(seconds: Double, eye: SIMD3<Float>, held: (what: Catch, at: simd_float4x4)?, isSeen: Bool, sea: (SIMD2<Double>) -> (high: Double, deep: Double)) {
        guard let nodes else { return }
        nodes.root.isHidden = !isSeen
        birds?.root.isHidden = !isSeen
        shells?.root.isHidden = !isSeen
        furs?.root.isHidden = !isSeen
        fins?.root.isHidden = !isSeen
        // What there was to hear was in the last picture, and nothing has happened since.
        guard isSeen else { return noises = [] }
        let high = { [terrain = ground.terrain] (at: SIMD2<Double>) in terrain.height(atX: at.x, z: at.y) }
        birds?.show(gulls.all, seconds: seconds, eye: eye)
        shells?.show(crabs.all, seconds: seconds, eye: eye, held: held, on: high)
        furs?.show(hares.all, seconds: seconds, eye: eye, held: held, on: high)
        fins?.show(shoals.all, eye: eye, sea: sea)
        noises += nodes.show(life.deer, seconds: seconds, eye: eye, ground: high)
    }
}
