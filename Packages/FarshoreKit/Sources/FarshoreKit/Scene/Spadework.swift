import Foundation
import SceneKit
import simd

/// Digging, from when the blade is in the ground until the earth lies somewhere else.
///
/// What is dug where, and how the ground is after every stroke, is up to `DiggingRules`, what their hands do for it is in `PlayerNode`, and what a
/// load of earth looks like in `Spadeful`. Here it comes together: the ground goes down where the blade comes out of it, what was there is on
/// the blade then, and it is on the heap once it has come down there.
///
/// **As far as the rules go a stroke is over as soon as the blade is in the ground**, and that is when it is written down. What is left is what there is
/// to see of it.
final class Spadework {
    /// What there is to hear of it, and to feel, and where that is.
    enum Event: Equatable { case strikes(SIMD2<Double>, isSand: Bool), lands(SIMD2<Double>, isSand: Bool) }

    /// One load, from when the blade is in the ground until all of it lies on the heap.
    struct Load {
        /// What there is to see of it.
        let look: Spadeful?
        /// Where the earth goes, and after how many strokes it leaves the blade.
        fileprivate let onto: SIMD2<Double>, toss: Double, isSand: Bool
        /// How many seconds it takes until the ground is as it will be where the blade has been, and where the earth comes down.
        fileprivate let long: (out: Double, down: Double)
        /// Seconds since the blade went in, and since the earth left it.
        fileprivate var since = 0.0, flown = 0.0
        fileprivate var flight: Dig.Load?
        /// Where the middle of it is, in the world, and how fast that goes up.
        fileprivate(set) var spot: SIMD3<Double>
        fileprivate var rising = 0.0
        var isInTheAir: Bool { flight.map { flown < $0.seconds } ?? false }

        /// How much of it is out of the ground, and how much of it is on the heap, 0 to 1.
        var out: Double { simd_smoothstep(0.05, 0.05 + long.out, since) }
        var down: Double { flight.map { simd_smoothstep(0, long.down, flown - $0.seconds) } ?? 0 }
        /// Seconds from when it comes down until the last of it is in the heap.
        fileprivate static let sinking = 0.15
        /// Seconds that it takes for so many metres.
        fileprivate static func long(_ reach: Double) -> Double { 0.11 + 0.11 * reach }
        /// The last crumb is in there, and the ground is where it will be.
        fileprivate var hasSunk: Bool { flight.map { flown >= $0.seconds + Self.sinking } ?? false }
        fileprivate var isOver: Bool { hasSunk && out == 1 && down == 1 }
    }
    /// The ones that are under way, the oldest first.
    private(set) var loads: [Load] = []
    var isAtWork: Bool { !loads.isEmpty }

    /// What they are at, how the ground was before that, and how many strokes of it they have done.
    private var work: (dig: Dig, before: Earthwork, done: Int)?
    /// How the ground is with all of those done, and which square metres of that could not be written down so far.
    private var after = Earthwork(), unwritten: Set<CellIndex> = []
    /// The first of that, for as long as there is something of it under way.
    var whole: Earthwork? { isAtWork ? after : nil }

    /// One is on the blade while the one before it still comes down.
    let spadefuls: [Spadeful]
    private let cover: GroundCover?

    /// - Parameter ground: what the ground is painted with, if there is somebody to see it.
    init(_ ground: SCNMaterial?, cover: GroundCover? = nil) {
        spadefuls = ground.map { ground in (0..<2).map { _ in Spadeful(like: ground) } } ?? []
        self.cover = cover
    }

    /// How the ground is now, if any of it has moved in the last picture: what comes out of it goes down, and what comes down on it gets higher.
    private(set) var earth: Earthwork?
    private func ground() -> Earthwork? {
        guard let (dig, before, done) = work else { return nil }
        let over = Double(done - loads.count)
        return dig.earth(before, cut: loads.reduce(over) { $0 + $1.out }, filled: loads.reduce(over) { $0 + $1.down })
    }

    /// The blade is in the ground, for that stroke of all of those, counted from one.
    ///
    /// - Parameters:
    ///   - earth: how the ground is before the first one.
    ///   - keep: writes down how those square metres are now, and says whether that is safe. What is not is written with the next stroke.
    func strike(_ n: Int, of dig: Dig, on earth: Earthwork, keep: (Earthwork, Set<CellIndex>) -> Bool) {
        if n == 1 {
            if settle() == nil { after = earth }
            work = (dig, after, 0)
        }
        guard let before = work?.before else { return }
        work?.done = n
        let now = dig.earth(before, after: n)
        unwritten.formUnion(now.changed(from: after))
        after = now
        if keep(now, unwritten) { unwritten = [] }
    }

    /// What has become of all that since the last picture.
    func step(_ dt: Double, _ player: PlayerNode, on terrain: Terrain, keep: (Earthwork, Set<CellIndex>) -> Bool) -> [Event] {
        let wasAtWork = isAtWork
        defer { self.earth = wasAtWork ? ground() : nil }
        var events: [Event] = []
        let strokes = player.person?.hands?.strokes, blade = player.person?.harness?.spade.simdWorldTransform
        for i in loads.indices {
            loads[i].since += dt
            if loads[i].flight == nil {
                if let blade, let strokes, strokes.tool == .spade, !strokes.isLeaving, strokes.beat < loads[i].toss {
                    let spot = Self.middle(on: blade)
                    if dt > 0 { loads[i].rising = (spot.y - loads[i].spot.y) / dt }
                    loads[i].spot = spot
                    loads[i].look?.lie(on: blade, Float(loads[i].out))
                    continue
                }
                let onto = loads[i].onto
                loads[i].flight = Dig.Load(from: loads[i].spot, to: SIMD3(onto.x, terrain.height(atX: onto.x, z: onto.y), onto.y), rising: loads[i].rising)
            }
            guard let flight = loads[i].flight else { continue }
            let wasInTheAir = loads[i].isInTheAir
            loads[i].flown += dt
            if wasInTheAir, !loads[i].isInTheAir { events.append(.lands(loads[i].onto, isSand: loads[i].isSand)) }
            loads[i].spot = flight.place(min(loads[i].flown, flight.seconds))
            // The last of it goes into the heap as fast as it came.
            if loads[i].hasSunk { loads[i].look?.hide() } else { loads[i].look?.fly(flight, after: loads[i].flown) }
        }
        while loads.first?.isOver == true { loads.removeFirst() }
        if player.heard.hasStruck, let digs = player.errands.first?.digs, digs.done > 0 {
            strike(digs.done, of: digs.all, on: terrain.earth, keep: keep)
            events.append(begin(digs.all, digs.done, on: terrain, blade, strokes))
        }
        return events
    }

    /// One more load.
    private func begin(_ dig: Dig, _ n: Int, on terrain: Terrain, _ blade: simd_float4x4?, _ strokes: Strokes?) -> Event {
        let stroke = dig.strokes[n - 1], into = stroke.into, kind = cover?.kind(atX: into.x, z: into.y, on: terrain) ?? .grass, isSand = kind == .sand
        let look = spadefuls.isEmpty ? nil : spadefuls[n % spadefuls.count]
        look?.hide()
        look?.kind = Spadeful.Kind(sand: isSand ? 1 : 0, low: Float(min(max(-terrain.earth.change(atX: into.x, z: into.y) / 0.4, 0), 1)), turf: Float(1 - terrain.earth.bare(atX: into.x, z: into.y)), ground: kind)
        loads.append(Load(look: look, onto: stroke.onto, toss: (strokes?.beat.rounded(.down) ?? 0) + Digging.toss, isSand: isSand,
                          long: (Load.long(dig.reach(of: n - 1, isCut: true)), Load.long(dig.reach(of: n - 1, isCut: false))), spot: blade.map(Self.middle) ?? SIMD3(into.x, 0, into.y)))
        return .strikes(into, isSand: isSand)
    }
    private static func middle(on blade: simd_float4x4) -> SIMD3<Double> {
        let own = SIMD4<Float>(Spade.load, 1), at: SIMD4<Float> = blade * own
        return SIMD3<Double>(simd_make_float3(at))
    }

    /// All of it is down at once: another day.
    /// - Returns: how the ground is then, if any of it was under way.
    @discardableResult func settle() -> Earthwork? {
        guard isAtWork else { return nil }
        for load in loads { load.look?.hide() }
        loads = []
        return after
    }
}
