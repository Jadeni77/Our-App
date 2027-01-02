import Foundation
import simd

/// A fire in the world, reduced to what the rules need to know about it.
/// Deliberately not `FarshorePlacement`: `Rules/` does not import SwiftData,
/// and a pure function that took a `@Model` could not be called without a
/// store.
public struct FirePosition: Equatable, Sendable {
    public let id: UUID
    public let x: Double
    public let z: Double

    public init(id: UUID, x: Double, z: Double) {
        self.id = id
        self.x = x
        self.z = z
    }
}

/// A place a fire might go: a step ahead of you, where you can watch it being
/// laid, and not under your own feet.
public struct BuildSpot: Equatable, Sendable {
    /// Metres ahead of the player. They lay it from where they stand: any nearer they
    /// would have to step back from it first, and any farther off to go up to it.
    public static let ahead: Double = 1.42
    /// Rise over run. Steeper than this and the logs would roll out of it.
    public static let steepest: Double = 0.42

    public let x: Double
    public let z: Double
    /// Of the ground there, in metres.
    public let height: Double
    /// Whether there is room for it: no trunk or stone in the way, nothing to eat
    /// or drink under it, and level enough to lay a fire on.
    public let isOpen: Bool

    public init(x: Double, z: Double, height: Double, isOpen: Bool = true) {
        self.x = x
        self.z = z
        self.height = height
        self.isOpen = isOpen
    }
}

/// One thing the button can do.
public enum ContextualAction: Hashable, Sendable {
    case take(ForagePoint)
    /// Everything that was left where they fell.
    case takeBack
    /// The spear that they have thrown.
    case takeSpear
    /// The meat of that deer (`Deer.id`), and the spear with it if that is what is in there.
    case takeMeat(Int)
    /// That one, and the meat that is on it.
    case takeWhole(Catch)
    /// A stick on the fire. One that is out is lit by it, which is another word on the
    /// button and the same thing done.
    case feed(UUID, isOut: Bool)
    /// One of those over that fire, and then they eat it.
    case roast(UUID, Supply)
    case buildFire
    case putOut(UUID, isOut: Bool)
    /// A sweet potato into the open earth in front of them. And one out of it again that is not ripe.
    case plant
    case uproot(ForagePoint)
    case make(Tool)
    /// The tree that is called that (`Tree.name`). They go on until it falls, or until they are told to stop.
    case cutDown(Int)
    case stop
    /// A log onto their shoulder, off it again, or onto that fire. One that is out is lit by it, as by a stick.
    case lift(LogName)
    case putDown
    case burn(UUID, isOut: Bool)
    /// A shelter with the log on their shoulder as its first, a log into that one, and its last one out of it again.
    case buildShelter
    case placeLog(UUID)
    case takeLog(UUID)
    /// A rack beside the fire. All of that into it, which is what they carry as far as there is room for it. One of those out of it, or as many of them as they can carry.
    /// And the rack itself down again.
    case buildRack
    case putIn(UUID, Stock)
    case takeOut(UUID, Supply)
    case takeLots(UUID, Supply)
    case takeDown(UUID)
    /// A trap ahead of them, where hares live. The hare out of that one, which is set again by then. And one without a hare down again.
    case buildTrap
    case takeFromTrap(UUID)
    case takeTrapDown(UUID)
    /// Into that shelter for the night, and out of it again before that is over.
    case sleep(UUID)
    case getUp
    /// A hole where they look. And the ground round them as high as it is under their feet.
    case dig
    case level
    /// The float out to where they look. Up with it, before whatever has it lets go again. And that out of the water.
    case fish
    case strike
    case haul

    /// **What you take or give is a tap; what you change is a hold.** Drinking twice costs
    /// nothing. A fire is one of three there will ever be, and so is a shelter. Putting out the one and
    /// taking the other apart are the only things on this island that undo what somebody has made — so
    /// all of them ask you to mean it. With a spade it is the bigger piece of work of the two that has to be meant. A hole is dug one
    /// stroke at a time, and they can stop after each.
    public var isHeld: Bool {
        switch self {
        case .take, .takeBack, .takeSpear, .takeMeat, .takeWhole, .feed, .roast, .make, .cutDown, .stop, .lift, .putDown, .burn, .placeLog, .putIn, .takeOut, .buildTrap, .takeFromTrap, .sleep, .getUp, .dig, .plant, .fish, .strike: return false
        case .buildFire, .putOut, .buildShelter, .takeLog, .buildRack, .takeLots, .takeDown, .takeTrapDown, .level, .uproot, .haul: return true
        }
    }

    /// Whether it is done for as long as there is a finger on the button, and not once one has been there for long enough. Nobody has a fish out of the water by leaning on
    /// something for a moment.
    public var goesOn: Bool { self == .haul }

    /// What makes it one button and not another. How much would go into a rack changes with everything that they take out of it, and the button is the same. And the finger that has
    /// pulled up a fish is the one that pulls it in.
    var button: ContextualAction {
        if case .putIn(let rack, _) = self { return .putIn(rack, .none) }
        if self == .haul { return .strike }
        return self
    }

    /// Whether a tap may turn out to be the beginning of a hold. With a log on their shoulder there is something to hold for as soon as they
    /// come to a stop, and by then there can be a finger on the button. And whoever leans on their spade means to make the ground level,
    /// also where it cannot be done.
    public var waits: Bool {
        switch self {
        case .putDown, .burn, .dig: return true
        case .take, .takeBack, .takeSpear, .takeMeat, .takeWhole, .feed, .roast, .make, .cutDown, .stop, .lift, .placeLog, .buildFire, .putOut, .buildShelter, .takeLog, .buildRack, .putIn, .takeOut, .takeLots, .takeDown, .buildTrap, .takeFromTrap, .takeTrapDown, .sleep, .getUp, .level, .plant, .uproot, .fish, .strike, .haul: return false
        }
    }

    /// What it uses up. The button shows it and the engine takes it, and both ask here.
    public var price: Stock {
        switch self {
        case .buildFire: return FireRules.price
        case .feed: return FireRules.helping
        case .roast(_, let food): return .one(food)
        case .plant: return CropRules.price
        case .make(let tool): return tool.price
        case .buildRack: return RackRules.price
        case .buildTrap: return TrapRules.price
        case .take, .takeBack, .takeSpear, .takeMeat, .takeWhole, .putOut, .cutDown, .stop, .lift, .putDown, .burn, .buildShelter, .placeLog, .takeLog, .putIn, .takeOut, .takeLots, .takeDown, .takeFromTrap, .takeTrapDown, .sleep, .getUp, .dig, .level, .uproot, .fish, .strike, .haul: return .none
        }
    }
}

/// Everything the one button can do right now: what a tap on it does, and what leaning on
/// it does. At a fire it can be both.
public struct Offer: Hashable, Sendable {
    public var tap: ContextualAction?
    public var hold: ContextualAction?

    public init(tap: ContextualAction? = nil, hold: ContextualAction? = nil) {
        self.tap = tap
        self.hold = hold
    }

    public static let nothing = Offer()

    /// What the button is about.
    public var main: ContextualAction? { tap ?? hold }
}

/// A deer that they have hit, and that lies there.
public struct Prey: Equatable, Sendable {
    public let id: Int
    /// The nearest that they get to it.
    public let spot: SIMD2<Double>
    /// Whether it is their spear that is in it. Whoever takes the meat has that as well.
    public let hasSpear: Bool

    public init(id: Int, spot: SIMD2<Double>, hasSpear: Bool) { (self.id, self.spot, self.hasSpear) = (id, spot, hasSpear) }
}

/// Where a fire may go, and which verb the player is offered.
public enum PlacementRules {
    /// **Three.** Not a technical limit — a design statement. Unlimited fires
    /// would undo slice 2's whole tension, because "get back to the fire
    /// before dark" means nothing once the island is carpeted in them. Three
    /// makes a camp network something you place deliberately.
    ///
    /// **It stayed when fires came to cost something.** Wood and stone say when the next
    /// one can be built. This says how many places on the island are yours, and one that
    /// has burnt out is still one of them.
    public static let maxCampfires = 3

    /// Fires must sit at least one warmth radius apart, so no fire is ever
    /// placed inside another's warm area. (Their discs still overlap at this
    /// distance, by 39% of each disc, and only touch at two radii; the rule
    /// is "not inside", not "not overlapping".)
    ///
    /// **Referenced, never restated.** `ProximityRules.fireWarmthRadius` is
    /// already the boundary between "this fire keeps you alive" and "it does
    /// not", and spacing measured by the same number is what makes the rule
    /// mean something rather than being an arbitrary distance. A literal here
    /// would be the seventh duplicated-decision defect on this project.
    ///
    /// **Deliberately the complementary boundary to `isNearAnyFire`.** Warmth
    /// is exclusive (`<` — at exactly one radius from a fire, it does NOT warm
    /// you; slice 2 settled that and `isNearAnyFire` keeps it); this spacing
    /// check is inclusive (`>=` — at exactly one radius you MAY build).
    /// Together they let a fire be built exactly on another's warmth boundary
    /// but never inside it. Do not change either to match the other.
    public static var minimumFireSpacing: Double { ProximityRules.fireWarmthRadius }

    /// Whether a fire may be built there: below the cap, on open dry ground,
    /// no closer than `minimumFireSpacing` to any existing fire, and neither in a shelter nor in a rack.
    public static func canBuild(at spot: BuildSpot, seaLevel: Double, fires: [FirePosition], shelters: [Shelter] = [], racks: [Rack] = []) -> Bool {
        guard spot.isOpen, fires.count < maxCampfires else { return false }
        guard !ProximityRules.isInSea(playerHeight: spot.height, seaLevel: seaLevel) else { return false }
        guard ShelterRules.hasRoom(fireAt: SIMD2(spot.x, spot.z), beside: shelters), RackRules.hasRoom(fireAt: SIMD2(spot.x, spot.z), beside: racks) else { return false }
        // Inclusive at exactly one radius: a fire may sit exactly ON another's
        // warmth boundary, never inside it.
        return fires.allSatisfy { hypot(spot.x - $0.x, spot.z - $0.z) >= minimumFireSpacing }
    }

    /// The fire the player is standing at, if putting it out is allowed.
    ///
    /// **Never the last one.** Death wakes you at a fire, so a player with
    /// none has nowhere to wake — and on an island with no meters they would
    /// have no way to find out why.
    public static func fireToPutOut(atX x: Double, z: Double,
                                    fires: [FirePosition]) -> UUID? {
        guard fires.count > 1 else { return nil }
        return ProximityRules.nearestInReach(from: (x: x, z: z), among: fires) {
            (x: $0.x, z: $0.z)
        }?.id
    }

    /// Where death returns you: the oldest surviving fire.
    ///
    /// `fires.first` is correct only because `WorldStore.livePlacements`
    /// guarantees oldest-first ordering, which its tests hold it to. Reorder
    /// that store without preserving this and death silently starts returning
    /// the player somewhere else.
    public static func homeFire(among fires: [FirePosition]) -> FirePosition? {
        fires.first
    }

    /// The fire they are standing at, if there is something to be done for it with wood.
    ///
    /// One that burns well only says so to somebody who has some. One that is running out
    /// says it to everybody, or they would not know what it is that it wants.
    public static func fireToFeed(atX x: Double, z: Double, hearths: [Hearth], carried: Stock) -> Hearth? {
        guard let near = ProximityRules.nearestInReach(from: (x: x, z: z), among: hearths, at: { (x: $0.fire.x, z: $0.fire.z) }),
              FireRules.hasRoom(near.left), carried.covers(FireRules.helping) || FireRules.isLow(near.left) else { return nil }
        return near
    }

    /// The fire that they are standing at, and what they are going to roast on it now: they are hungry, they have some, and it burns. One that
    /// is about to go out gets its stick first, if there is one.
    static func roast(atX x: Double, z: Double, hearths: [Hearth], carried: Stock, isHungry: Bool) -> (fire: FirePosition, food: Supply)? {
        guard isHungry, let food = RoastRules.foods.first(where: { carried[$0] > 0 }) else { return nil }
        return ProximityRules.nearestInReach(from: (x: x, z: z), among: hearths, at: { (x: $0.fire.x, z: $0.fire.z) }) {
            !$0.isOut && !(FireRules.isLow($0.left) && carried.covers(FireRules.helping))
        }.map { ($0.fire, food) }
    }

    /// The shelter they are at that is like that.
    static func shelter(atX x: Double, z: Double, among shelters: [Shelter], where isMeant: (Shelter) -> Bool) -> Shelter? {
        ProximityRules.nearestInReach(from: (x: x, z: z), among: shelters, at: { shelter in
            let near = shelter.nearest(to: SIMD2(x, z))
            return (x: near.x, z: near.y)
        }, where: isMeant)
    }

    /// The rack or the trap that they are at, and look at. Whoever has it at their back wants to build something in front of them, or warms their hands.
    /// - Parameter ahead: a spot a step ahead of them.
    static func seen<Thing: Built>(fromX x: Double, z: Double, ahead: SIMD2<Double>, among all: [Thing]) -> Thing? {
        let here = SIMD2(x, z)
        return ProximityRules.nearestInReach(from: (x: x, z: z), among: all, at: { thing in
            let near = thing.nearest(to: here)
            return (x: near.x, z: near.y)
        }, where: { $0.away(from: ahead) < $0.away(from: here) })
    }

    /// What the button does.
    ///
    /// **What can be taken or given comes before what can be changed.** Standing at a bush
    /// means they meant to eat, and neither putting out a fire nor building one gets to
    /// take that away from them. Of several things that can be taken or given, the nearest
    /// is meant: whoever wants another one takes a step toward it.
    ///
    /// It says what the place allows, and not whether they have what it takes. A button that
    /// was not there could not tell anybody what is missing. What they make for themselves is the exception: whoever
    /// has never had an axe is not waiting for it, and would be told about it wherever they stood.
    ///
    /// **What can be done almost anywhere is only offered to whoever has stopped.** The button would
    /// come and go with every tree that they walk past.
    ///
    /// **A shelter is slept in, or taken apart, by whoever looks at it.** Whoever has it at their back wants a fire in front of it.
    ///
    /// **And into a rack goes everything that they carry.** What they take out of it again is for other buttons: see `RackRules.offers`. It is taken down when there is
    /// nothing in it. Somebody may have been looking forward to that. So it is with a trap: what is in there comes out first.
    ///
    /// **Where hares live a tap sets up a trap,** for whoever has what it takes. Holding the button is for a fire there as well: that can be a matter of life and death, and nobody
    /// should have to find out which of the two they get.
    ///
    /// **Whoever has something ripe in front of them pulls that up,** and plants in what is free then. Open earth is right at their feet: whoever looks at a
    /// fire that wants something, or that they can roast at, is there for that, since they get no nearer to it than to its stones. One that is not ripe comes
    /// after everything else that they could hold the button for.
    ///
    /// - Parameters:
    ///   - point: the nearest thing in reach that there is something to be had from, and
    ///     room for.
    ///   - bed: where they would plant something, if they have anything for that.
    ///   - young: the nearest in reach that somebody has planted, and that is not ripe.
    ///   - dropped: where what they left behind is lying.
    ///   - prey: the nearest deer that they have hit.
    ///   - whole: the nearest that they could carry off whole, and where it is.
    ///   - tools: what they have made, and `thrown` is where the spear is that they have thrown.
    ///   - tree: the nearest in reach that can be cut down.
    ///   - log: the nearest in reach that they can get beside.
    ///   - playerHeight: of the ground that they stand on, and `spot` is where a fire would go.
    ///   - hasRoomForARack: whether there is any ahead of them for one. The same for a trap.
    ///   - hasWater: whether there is water ahead of them that they can fish in.
    ///   - isCutting: whether they are cutting down a tree already.
    ///   - isHungry: hungry enough for something roasted.
    public static func offer(_ point: ForagePoint?, bed: SIMD2<Double>? = nil, young: ForagePoint? = nil, dropped: SIMD2<Double>?, prey: Prey?, whole: (what: Catch, spot: SIMD2<Double>)?, tree: Tree?, log: LyingLog?, playerX: Double, playerZ: Double, playerHeight: Double, spot: BuildSpot,
                             seaLevel: Double, hearths: [Hearth], shelters: [Shelter] = [], racks: [Rack] = [], hasRoomForARack: Bool = false, traps: [Trap] = [], hasRoomForATrap: Bool = false, hasWater: Bool = false, carried: Stock, tools: Set<Tool>, thrown: Belongings.Thrown?, isStanding: Bool, isCutting: Bool,
                             isHungry: Bool) -> Offer {
        guard !isCutting else { return Offer(tap: .stop) }
        func away(_ x: Double, _ z: Double) -> Double { hypot(playerX - x, playerZ - z) }
        let fires = hearths.map(\.fire)
        let out = fireToPutOut(atX: playerX, z: playerZ, fires: fires).flatMap { id in hearths.first { $0.fire.id == id } }
            .map { ContextualAction.putOut($0.fire.id, isOut: $0.isOut) }

        var near: [(offer: Offer, away: Double)] = []
        if let point { near.append((Offer(tap: .take(point)), away(point.x, point.z))) }
        if let dropped, away(dropped.x, dropped.y) <= ProximityRules.reachDistance {
            near.append((Offer(tap: .takeBack), away(dropped.x, dropped.y)))
        }
        let meat = prey.flatMap { away($0.spot.x, $0.spot.y) <= ProximityRules.reachDistance && PackRules.hasRoom(for: .meat, beside: carried) ? $0 : nil }
        if let meat { near.append((Offer(tap: .takeMeat(meat.id)), away(meat.spot.x, meat.spot.y))) }
        if let whole, away(whole.spot.x, whole.spot.y) <= ProximityRules.reachDistance, PackRules.hasRoom(for: .meat, beside: carried) {
            near.append((Offer(tap: .takeWhole(whole.what)), away(whole.spot.x, whole.spot.y)))
        }
        var isLeftBehind = false
        if case .lies(let spot)? = thrown {
            if away(spot.x, spot.y) <= ProximityRules.reachDistance, meat?.hasSpear != true { near.append((Offer(tap: .takeSpear), away(spot.x, spot.y))) }
            isLeftBehind = away(spot.x, spot.y) > SpearRules.reach
        }
        let here = SIMD2(playerX, playerZ), ahead = SIMD2(spot.x, spot.z)
        // Where there is a fire already there is room for something else.
        var held = out ?? (canBuild(at: spot, seaLevel: seaLevel, fires: fires, shelters: shelters, racks: racks) ? .buildFire : hasRoomForARack ? .buildRack : nil)
        var isAtAFire = false
        func tend(_ fire: FirePosition, _ action: ContextualAction) {
            let at = SIMD2(fire.x, fire.z)
            isAtAFire = simd_distance(at, ahead) < simd_distance(at, here)
            near.append((Offer(tap: action, hold: held), simd_distance(at, here)))
        }
        if let (fire, food) = roast(atX: playerX, z: playerZ, hearths: hearths, carried: carried, isHungry: isHungry) {
            tend(fire, .roast(fire.id, food))
        } else if let hearth = fireToFeed(atX: playerX, z: playerZ, hearths: hearths, carried: carried) {
            tend(hearth.fire, .feed(hearth.fire.id, isOut: hearth.isOut))
        }
        let rack = seen(fromX: playerX, z: playerZ, ahead: ahead, among: racks), load = rack.map { RackRules.goesIn(carried, beside: $0.holds) } ?? .none
        if let rack {
            let offer = Offer(tap: load == .none ? nil : .putIn(rack.id, load), hold: rack.holds == .none ? .takeDown(rack.id) : nil)
            if offer != .nothing { near.append((offer, rack.away(from: here))) }
        }
        // One with a hare in it stays as it is, also if they have no room for that.
        if let trap = seen(fromX: playerX, z: playerZ, ahead: ahead, among: traps) {
            let offer = trap.isShut ? Offer(tap: PackRules.hasRoom(for: .meat, beside: carried) ? .takeFromTrap(trap.id) : nil) : Offer(hold: .takeTrapDown(trap.id))
            if offer != .nothing { near.append((offer, trap.away(from: here))) }
        }
        // One without a log is still being worked out: see `Shelters`.
        if let shelter = shelter(atX: playerX, z: playerZ, among: shelters, where: { !$0.logs.isEmpty && $0.away(from: ahead) < $0.away(from: here) }) {
            let fire = hearths.map { away($0.fire.x, $0.fire.z) }.min() ?? .infinity
            if out == nil || shelter.away(from: here) < fire { held = .takeLog(shelter.id) }
            if shelter.isDone { near.append((Offer(tap: .sleep(shelter.id), hold: held), shelter.away(from: here))) }
        }
        if isStanding, held == nil { held = young.map { .uproot($0) } }
        if let bed, point?.kind != .crop(isRipe: true), !isAtAFire { near.append((Offer(tap: .plant, hold: held), away(bed.x, bed.y))) }
        if let tree, tools.contains(.axe), isStanding { near.append((Offer(tap: .cutDown(tree.name), hold: held), away(tree.thing.x, tree.thing.z))) }
        if let log, isStanding {
            let end = log.nearest(to: SIMD2(playerX, playerZ))
            near.append((Offer(tap: .lift(log.name), hold: held), away(end.x, end.y)))
        }
        if let nearest = near.min(by: { $0.away < $1.away }) { return nearest.offer }
        // Nothing of what they have goes in there any more. Without a word about that they would only wonder.
        if let rack, carried != .none { return Offer(tap: .putIn(rack.id, .none), hold: held) }
        // There are few places for that, and few for a trap. What they make for themselves they can make anywhere.
        if isStanding, hasWater { return Offer(tap: .fish, hold: held) }
        guard isStanding, !ProximityRules.isInSea(playerHeight: playerHeight, seaLevel: seaLevel) else { return Offer(hold: held) }
        if hasRoomForATrap, carried.covers(TrapRules.price) { return Offer(tap: .buildTrap, hold: held) }
        let made = isLeftBehind ? tools.subtracting([.spear]) : tools
        return Offer(tap: Tool.allCases.first { !made.contains($0) && carried.covers($0.price) }.map { .make($0) }, hold: held)
    }

    /// The fire they are standing at, if all of a log still goes on it.
    public static func fireToBurnALog(atX x: Double, z: Double, hearths: [Hearth]) -> Hearth? {
        ProximityRules.nearestInReach(from: (x: x, z: z), among: hearths, at: { (x: $0.fire.x, z: $0.fire.z) }) { LogRules.hasRoom($0.left) }
    }

    /// What the button does for somebody with a log on their shoulder. There is nothing to be done with that but
    /// to put it somewhere, and nothing else to be done with both hands on it.
    ///
    /// - Parameters:
    ///   - hasRoom: whether there is anywhere round them to put it down.
    ///   - hasRoomForAShelter: whether there is any ahead of them for one that begins with it.
    public static func offer(withLogAtX x: Double, z: Double, hearths: [Hearth], shelters: [Shelter] = [], hasRoom: Bool, hasRoomForAShelter: Bool = false) -> Offer {
        let fire = fireToBurnALog(atX: x, z: z, hearths: hearths), here = SIMD2(x, z)
        // One without a log is still being worked out: see `Shelters`.
        if let shelter = shelter(atX: x, z: z, among: shelters, where: { !$0.isDone && !$0.logs.isEmpty }) {
            let near = shelter.away(from: here)
            if fire.map({ hypot($0.fire.x - x, $0.fire.z - z) > near }) ?? true { return Offer(tap: .placeLog(shelter.id)) }
        }
        return Offer(tap: fire.map { .burn($0.fire.id, isOut: $0.isOut) } ?? (hasRoom ? .putDown : nil), hold: hasRoomForAShelter ? .buildShelter : nil)
    }
}
