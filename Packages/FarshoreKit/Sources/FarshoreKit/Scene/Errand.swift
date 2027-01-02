import Foundation
import SceneKit
import simd

/// Something they have been asked to do with their hands, down on one knee or with an axe.
///
/// **As far as the rules go it is done.** What is left is what there is to see of it: they go
/// up to it and get down to it, until their hands are there it lies where it lay, and until
/// they are done with it it is not on their back. Of a fire they put down one thing after the other,
/// or take it back. All of that is read off one list of these, so that no two of them can disagree.
struct Errand {
    /// `nil` for what they do on their feet, with a log on their shoulder.
    var act: Person.Act?
    var spot: SIMD2<Double>
    /// How far its edge is from the middle of it.
    let edge: Double
    /// Where they stand for it, with their face to it. `nil` if one side of it is as good as another.
    var stand: SIMD2<Double>?
    /// Where their hands go: so far in from the edge, so far above the ground, and so far to
    /// either side for what takes both. `nil` for what they do as it was recorded.
    var reach: Reach?
    struct Reach: Equatable {
        let into: Double, above: Double
        var aside = 0.0
    }
    /// What there is to hear of it, and when: how much of it is done by then, 0 to 1.
    var noises: [(what: Noise, at: Double)] = []
    /// What lies there until then, and how the hand takes it, if it is something to be seen in a
    /// hand.
    var thing: Int?
    var grasp: Grasp?
    /// What they had left behind. That is more than a hand can take, and lies there until it is on
    /// their back.
    var heap: Dropped?
    /// What it does to a fire.
    var fire: Fire?
    enum Fire {
        /// Puts a stick on it. It does not have it until their hands are there.
        case feeds(UUID)
        /// Lays it. There is none until then.
        case lays(UUID)
        /// Puts it out and takes it apart. It burns until then, and lies there until they are done.
        case clears(Hearth)
    }
    /// What they need for it. It is on their back until they take it down.
    var uses = Stock.none
    /// What they get by it. It is on their back when they are done with it, and what a fire was made
    /// of as soon as it is out of that: see `missing`.
    var brings = Stock.none

    /// What they make for themselves. It is on their back when they are done with it.
    var tool: Tool?

    /// The tree that they cut down, and how thick it is, from the middle of it to the bark. They do that on
    /// their feet, for as long as it takes, and it is not they who say when it is done.
    var tree: Trunk?
    struct Trunk: Equatable { let name: Int, thick: Double }
    /// What they do to the ground with their spade, and how far they have got with it.
    var digs: Digs?
    struct Digs {
        let all: Dig
        /// How many strokes of it they have done, and whether they are on their way to where the next one is, with the spade in their hands.
        var done = 0, isOnTheWay = false
        var isOver: Bool { done >= all.strokes.count }
        /// The next one, or the last one there was.
        var next: Dig.Stroke { all.strokes[min(done, all.strokes.count - 1)] }
        /// The middle of all that they dig from where they stand for that one. They do not turn from one stroke to the next: their feet stay where they are.
        var middle: SIMD2<Double> {
            let all = all.strokes.filter { $0.stand == next.stand }
            return all.reduce(.zero) { $0 + $1.into } / Double(all.count)
        }
    }
    /// They throw their spear at what they aim at: see `PlayerNode.mark`. It is not they either who say when.
    var isThrow = false
    /// They get it again from there, and take it by that. Until their hand is on it, it is not on them.
    var fetches: Grasp?
    /// They fish, over there. When that is over is up to the fish, and to whoever tells them to: see `Hooking`.
    var isFishing = false
    /// Whether it goes on until they are told that it is enough.
    var goesOn: Bool { tree != nil || digs != nil || isThrow || isFishing }
    /// Whether they have been told that, and whether they have walked off from it. The axe, the spade or the spear
    /// is on its way over their shoulder then, and until it is there they do nothing else.
    var isEnding = false, isLeft = false

    /// What they do with a log.
    var haul: Haul?
    enum Haul {
        /// They take it from where it lies.
        case lifts(LogName, Carrying.Load, lie: simd_float4x4)
        /// The one on their shoulder goes there, or onto that fire, or into a shelter.
        case puts(FelledTree.Log), burns(UUID), builds(Site)
        /// They take the last one out of a shelter again, with that end up.
        case takes(Site, LogName, Carrying.Load, PlayerNode.Seat, isThinUp: Bool)

        var isLifting: Bool { switch self { case .lifts, .takes: true; case .puts, .burns, .builds: false } }
        /// At which shelter that is.
        var site: Site? { switch self { case .builds(let site), .takes(let site, _, _, _, _): site; case .lifts, .puts, .burns: nil } }
    }

    /// What they do at a rack, on their feet in front of it or behind it.
    var rack: AtRack?
    struct AtRack {
        enum What { case builds, clears, stows(Stowing) }
        var what: What
        let rack: Rack
        /// How it stands there as they see it: the other way round for somebody behind it.
        let view: Rack.Place
        var isBehind: Bool { view != rack.place }

        init(_ what: What, _ rack: Rack, from stand: (at: SIMD2<Double>, facing: Double)) {
            (self.what, self.rack) = (what, rack)
            view = rack.own(stand.at).y >= 0 ? rack.place : Rack.Place(x: rack.place.x, z: rack.place.z, yaw: rack.place.yaw + .pi)
        }

        /// How long all of it takes, and how long they have been at it when so much of it is done.
        var seconds: Double { if case .stows(let stowing) = what { stowing.seconds } else { Racking.seconds } }
        func now(_ done: Double?) -> Double { done.map { $0 * seconds } ?? -.infinity }
    }

    /// How much more there is to be seen in that rack than there is in it, or how much less: what they have not got to yet.
    var inRack: Stock {
        guard let rack, case .stows(let stowing) = rack.what else { return .none }
        let left = stowing.stock - stowing.done(at: rack.now(done))
        return stowing.isIn ? .none - left : left
    }

    /// What they take the meat of. Nothing is theirs before they are at it, and what comes of it then is up to somebody else: see `Blink`.
    var prey: Kill?

    /// What they do at a trap, on one knee before the mouth of it: they set it up, take it apart, or take out what is in there.
    var trap: AtTrap?
    struct AtTrap {
        enum What { case sets, folds, empties }
        let what: What, trap: Trap
        /// How they get round to there. `nil` if something stands in their way: then they do it from where they are.
        var way: Site?

        /// How long they have been at it when so much of it is done.
        func now(_ done: Double?) -> Double { done.map { $0 * Trapping.seconds } ?? -.infinity }

        init(_ what: What, _ trap: Trap, from place: SIMD2<Double>, where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) {
            (self.what, self.trap) = (what, trap)
            let own = trap.own(place), near = own.x < 0 ? -1.1 : 1.1
            /// Past one of its corners, or past two of them.
            func round(_ side: Double) -> [SIMD2<Double>] {
                let corners = own.y < -0.3 ? [SIMD2(side, -0.3), SIMD2(side, 0.5)] : own.y < 0.5 ? [SIMD2(side, 0.5)] : []
                return (corners + [SIMD2(0, Trap.front)]).map { trap.spot($0.x, $0.y) }
            }
            // From behind it they can go past the other side as well. From anywhere else the cage itself is in the way there.
            way = [near, -near].map(round).first { way in zip([place] + way, way).allSatisfy { Shelter.shut(from: $0, to: $1, where: isOpen) == 0 } }
                .map { Site(shelter: nil, place: trap.place, way: $0, ahead: trap.middle) }
        }
    }

    /// What they carry off whole. It is theirs when they are done with it, and not before: see `IslandEngine.land`.
    var whole: Catch?
    /// Whether they were on their way somewhere when they were asked to, and still are. Whoever goes after a crab has their thumb on the stick.
    var isInPassing = false

    /// They go to bed in that shelter. What comes of it is up to somebody else: see `Night`.
    var bed: Site?
    /// The shelter or the trap that they go round to the front of, whatever it is that they do there.
    var site: Site? { haul?.site ?? bed ?? trap?.way }

    /// Where they build, or sleep: which shelter, or none if it begins with this log or is a trap, and how they get there. It is a walk round it, from one
    /// of those spots to the next, and at the last one they stand to do it, and look that way.
    struct Site {
        let shelter: UUID?, place: Shelter.Place, way: [SIMD2<Double>], ahead: SIMD2<Double>
    }
    /// How many of those spots they have passed.
    var passed = 0

    /// Where they set a root into the ground. It is not to be seen there before they have.
    var plants: CellIndex?

    /// How near they have got to where they get down for it, and for how many seconds they have got
    /// no nearer.
    var nearest = Double.infinity, stuck = 0.0
    /// How long ago they were asked to.
    var waited = 0.0
    /// Whether they are down at it, and whether what they need for it is off their back.
    var isBegun = false, isDrawn = false
    /// How much of it is done, 0 to 1. `nil` until their hands have got to it.
    private(set) var done: Double?
    var isReached: Bool { done != nil }

    /// So much of it is done now.
    /// - Returns: what there was to hear of it since.
    mutating func go(on to: Double) -> [Noise] {
        let before = done ?? -1
        done = to
        return noises.filter { $0.at > before && $0.at <= to }.map(\.what)
    }

    /// How much less than they have there is on their back because of it. What a fire is made of goes
    /// from there one after the other, and comes back the same way.
    var missing: Stock {
        /// As much of the one as there is of the other.
        func most(_ a: Stock, _ b: Stock) -> Stock { Stock(wood: min(a.wood, b.wood), stone: min(a.stone, b.stone)) }
        if let rack {
            let now = rack.now(done)
            switch rack.what {
            case .builds: return most(uses, Racking.laid(by: now)) - uses
            case .clears: return brings - most(brings, Racking.laid(by: Racking.seconds) - Racking.laid(by: Racking.seconds - now))
            case .stows(let stowing): return stowing.isOffTheirBack(at: now) - (stowing.isIn ? stowing.stock : .none)
            }
        }
        if let trap, trap.what != .empties {
            let now = trap.now(done)
            return trap.what == .sets ? most(uses, Trapping.laid(by: now)) - uses : brings - most(brings, Trapping.laid(by: Trapping.seconds) - Trapping.laid(by: Trapping.seconds - now))
        }
        switch fire {
        case .lays?: return most(uses, Laying.laid(by: done ?? -1)) - uses
        case .clears?: return brings - most(brings, Laying.laid(by: 1) - Laying.laid(by: 1 - (done ?? 0)))
        case .feeds?, nil: return brings - (isDrawn ? .none : uses)
        }
    }

    /// A fire that they have not done laying, and are to take apart again, has never burnt if they
    /// walk off now: it neither catches nor hisses. And meat that they take away from the flames does not
    /// drip into them any more. Whoever had not got to it yet eats it in passing.
    static func quiet(_ errands: inout [Errand]) {
        for i in errands.indices {
            let isReached = errands[i].isReached
            if errands[i].act == .roast { errands[i].noises.removeAll { isReached ? $0.at < 1 : $0.what != .bite } }
            guard case .clears(let hearth)? = errands[i].fire, let laid = errands.firstIndex(where: { if case .lays(hearth.fire.id)? = $0.fire { true } else { false } }) else { continue }
            errands[laid].noises.removeAll { $0.what == .light }
            errands[i].noises.removeAll { $0.what == .hiss }
        }
    }

    /// A log onto their shoulder. They stand there for it, next to the middle of it.
    static func lifting(_ log: Logs.Log, from spot: SIMD2<Double>) -> Errand {
        let lying = log.lying
        return Errand(act: .lift, spot: lying.middle, edge: lying.thick, stand: spot, noises: [(.wood, 0)], haul: .lifts(log.name, log.load, lie: log.lie))
    }

    /// Off their shoulder again, onto the ground there.
    static func putting(down place: FelledTree.Log) -> Errand { Errand(act: nil, spot: SIMD2(place.x, place.z), edge: 0, haul: .puts(place)) }

    /// Or onto that fire.
    static func burning(on fire: FirePosition) -> Errand { Errand(act: nil, spot: SIMD2(fire.x, fire.z), edge: FireKit.radius, haul: .burns(fire.id)) }

    /// Or into a shelter.
    static func building(_ site: Site) -> Errand { Errand(act: nil, spot: site.ahead, edge: 0, haul: .builds(site)) }
    /// And out of one, where it is that part.
    static func taking(_ log: Logs.Log, _ joint: Shelters.Joint, at site: Site) -> Errand {
        Errand(act: nil, spot: site.ahead, edge: 0, haul: .takes(site, log.name, log.load, joint.seat, isThinUp: joint.isThinUp))
    }

    /// To bed in one: they get down in front of it.
    static func sleeping(in site: Site) -> Errand { Errand(act: .bed, spot: site.ahead, edge: 0, bed: site) }

    /// Cutting down that tree, whose trunk is there, and so thick.
    static func felling(_ name: Int, at spot: SIMD2<Double>, thick: Double) -> Errand { Errand(act: .chop, spot: spot, edge: 0, tree: Trunk(name: name, thick: thick)) }

    /// All of those strokes with their spade, each from where that is done.
    static func digging(_ dig: Dig) -> Errand {
        let digs = Digs(all: dig)
        return Errand(act: .dig, spot: digs.middle, edge: 0, stand: digs.next.stand, digs: digs)
    }

    /// Throwing their spear, right where they are.
    static func aiming() -> Errand { Errand(act: .aim, spot: .zero, edge: 0, isThrow: true) }

    /// Fishing right where they are, with their face to that.
    static func fishing(toward spot: SIMD2<Double>) -> Errand { Errand(act: .fish, spot: spot, edge: 0, isFishing: true) }

    /// Getting it again from where that is.
    static func fetching(_ spear: SCNNode, _ way: Fetching) -> Errand {
        Errand(act: way.isLow ? .pick : .fetch, spot: way.ahead, edge: 0, stand: way.stand, noises: [(.pull, 0)],
               fetches: Grasp(node: spear, at: SIMD3(0, Float(way.grip), 0), along: nil, half: .zero))
    }

    /// Taking the meat of a deer that lies there. They kneel beside it for that, on the side of it that they are on. If there is no room there they do it from
    /// where they get to: on the way to its other side it is in their way itself.
    static func carving(_ deer: Deer, from place: SIMD2<Double>, on terrain: Terrain, among obstacles: Obstacles) -> Errand {
        let trunk = deer.trunk, off = place - trunk.middle, beside = SIMD2(trunk.along.y, -trunk.along.x) * (Deer.Trunk.thick + PlayerNode.arm)
        // Between its legs, if that is where they are.
        let spot = trunk.middle + trunk.along * min(max(simd_dot(off, trunk.along), -knees), knees)
        let stand = simd_dot(off, beside) < 0 ? spot - beside : spot + beside
        let hasRoom = LocomotionRules.canStand(atX: stand.x, z: stand.y, on: terrain) && obstacles.isClear(x: stand.x, z: stand.y, radius: Obstacles.body)
        return Errand(act: .gather, spot: spot, edge: Deer.Trunk.thick, stand: hasRoom ? stand : nil, reach: Reach(into: 0.08, above: 0.26, aside: 0.12), noises: [(.cord, 0)], prey: .deer(deer.id))
    }
    /// How far from the middle of it that is at most, in metres.
    private static let knees = 0.08

    /// Taking hold of one that is there, with both hands. A hare comes out of the grass, and of a crab there is something to be heard as well.
    static func catching(_ whole: Catch, at spot: SIMD2<Double>, _ grasp: Grasp?) -> Errand {
        let (body, noise) = switch whole { case .crab: (CrabRules.body, Noise.stone); case .hare: (HareRules.body, Noise.pick) }
        return Errand(act: .stone, spot: spot, edge: body, noises: [(noise, 0)], grasp: grasp, whole: whole)
    }

    /// Making one of those, right where they are: see `PlayerNode.onward`.
    static func making(_ tool: Tool) -> Errand {
        let cord = Making.pulls.map { (what: Noise.cord, at: $0 / Making.seconds) }
        return Errand(act: .make(tool), spot: .zero, edge: 0, noises: [(.wood, 0), (.clack, Making.stone / Making.seconds)] + cord, uses: tool.price, tool: tool)
    }

    /// Roasting one of those over that fire, and eating it.
    static func roasting(_ food: Supply, on fire: FirePosition) -> Errand {
        let drips = Roasting.drips(of: food).map { (what: Noise.sizzle, at: $0 / Roasting.seconds) }
        // A bit of it is off when they have pulled at it for a tenth of a second.
        let bites = Roasting.bites.map { (what: Noise.bite, at: ($0 - 0.1) / Roasting.seconds) }
        return Errand(act: .roast, spot: SIMD2(fire.x, fire.z), edge: FireKit.radius, reach: FireKit.flames, noises: [(.wood, 0)] + drips + bites + [(.wood, 1)], uses: .one(food))
    }

    /// Setting one of those into the ground there, and heaping the earth up over it.
    static func planting(_ crop: Crop, isSand: Bool) -> Errand {
        let point = crop.point(at: crop.since), noises = Planting.noises.map { (what: Noise.earth(isSand: isSand), at: $0 / Planting.seconds) }
        return Errand(act: .plant, spot: crop.spot, edge: point.edge, reach: point.reach, noises: noises, uses: CropRules.price, plants: crop.cell)
    }

    /// Putting up that rack, for so much, and taking it apart for what comes back of it. And putting things into it, or taking them out.
    static func raising(_ rack: Rack, from place: SIMD2<Double>, for price: Stock) -> Errand {
        var errand = there(.builds, rack, place, .putUp, Racking.noises)
        errand.uses = price
        return errand
    }
    static func clearing(_ rack: Rack, from place: SIMD2<Double>, for back: Stock) -> Errand {
        // What lands there on the way up leaves from there on the way down.
        var errand = there(.clears, rack, place, .takeApart, Racking.noises.reversed().map { ($0.what, Racking.seconds - $0.at) })
        errand.brings = back
        return errand
    }
    static func stowing(_ stock: Stock, isIn: Bool, at rack: Rack, from place: SIMD2<Double>) -> Errand {
        let stowing = Stowing(stock, isIn: isIn, isBehind: rack.own(rack.stand(for: place).at).y < 0)
        return there(.stows(stowing), rack, place, .stow(stowing), stowing.noises)
    }
    private static func there(_ what: AtRack.What, _ rack: Rack, _ place: SIMD2<Double>, _ act: Person.Act, _ noises: [(what: Noise, at: Double)]) -> Errand {
        let stand = rack.stand(for: place), there = AtRack(what, rack, from: stand)
        return Errand(act: act, spot: SIMD2(rack.place.x, rack.place.z), edge: 0, stand: stand.at, noises: noises.map { ($0.what, min($0.at / there.seconds, 1)) }, rack: there)
    }

    /// Setting that trap up, for so much, and taking it apart for what comes back of it. And taking the hare out of it: that is as with a deer.
    static func setting(_ trap: Trap, from place: SIMD2<Double>, for price: Stock) -> Errand {
        var errand = there(.sets, trap, place, .set, Trapping.noises)
        errand.uses = price
        return errand
    }
    static func folding(_ trap: Trap, from place: SIMD2<Double>, for back: Stock) -> Errand {
        var errand = there(.folds, trap, place, .fold, Trapping.noises.reversed().map { ($0.what, Trapping.seconds - $0.at) })
        errand.brings = back
        return errand
    }
    static func emptying(_ trap: Trap, from place: SIMD2<Double>, on terrain: Terrain, among obstacles: Obstacles) -> Errand {
        var errand = there(.empties, trap, place, .gather, [(.wood, 0)]) { ShelterRules.canBe($0, on: terrain, among: obstacles) }
        errand.prey = .hare(inTrap: trap.id)
        return errand
    }
    private static func there(_ what: AtTrap.What, _ trap: Trap, _ place: SIMD2<Double>, _ act: Person.Act, _ noises: [(what: Noise, at: Double)], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Errand {
        Errand(act: act, spot: trap.middle, edge: Trap.half, reach: Reach(into: 0.02, above: 0.05, aside: 0.16), noises: noises.map { ($0.what, min($0.at / Trapping.seconds, 1)) }, trap: AtTrap(what, trap, from: place, where: isOpen))
    }

    /// Whatever else of that they want out of that rack they take with the rest of it, as long as they are still there. Whether they are.
    mutating func take(_ more: Errand) -> Bool {
        guard case .stows(let stowing)? = rack?.what, case .stows(let other)? = more.rack?.what, !other.isIn, rack!.rack.id == more.rack!.rack.id,
              let all = stowing.and(other.stock, at: rack!.now(done)) else { return false }
        (act, rack!.what) = (.stow(all), .stows(all))
        noises = all.noises.map { ($0.what, min($0.at / all.seconds, 1)) }
        return true
    }

    /// Laying a fire there, for so much.
    static func laying(_ fire: FirePosition, for price: Stock) -> Errand {
        let stones = Laying.stones.map { (what: Noise.clack, at: ($0 + Laying.fall) / Laying.seconds) }
        return Errand(act: .lay, spot: SIMD2(fire.x, fire.z), edge: FireKit.radius, reach: FireKit.brim,
                      noises: stones + [(.wood, (Laying.wood[0] + Laying.fall) / Laying.seconds), (.light, 1)], fire: .lays(fire.id), uses: price)
    }

    /// Putting one out and taking it apart, for what comes back of it. One that is cold does not hiss.
    static func clearing(_ hearth: Hearth, for back: Stock) -> Errand {
        let stones = Laying.stones.reversed().map { (what: Noise.clack, at: 1 - ($0 + Laying.fall) / Laying.seconds) }
        return Errand(act: .clear, spot: SIMD2(hearth.fire.x, hearth.fire.z), edge: FireKit.radius, reach: FireKit.brim,
                      noises: (hearth.isOut ? [] : [(.hiss, 0)]) + [(.wood, 1 - (Laying.wood.last! + Laying.fall) / Laying.seconds)] + stones, fire: .clears(hearth), brings: back)
    }
}
