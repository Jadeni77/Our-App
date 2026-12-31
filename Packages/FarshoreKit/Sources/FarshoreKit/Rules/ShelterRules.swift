import Foundation
import simd

/// How big a log is, in metres: from end to end, and from the middle of it to the bark.
public struct LogSize: Equatable, Sendable {
    public let long: Double, thick: Double

    public init(long: Double, thick: Double) { (self.long, self.thick) = (long, thick) }
}

/// A lean-to that somebody builds of logs, one after the other: two posts, a beam across them, and a roof
/// that leans on the beam from behind.
///
/// **What a log becomes is not up to anybody.** It is the next part there is, and where that goes comes from
/// how big it is and from the ones that are there. So all that has to be known of a shelter is where it is,
/// and which logs went into it in which order.
///
/// In its own space the middle between the posts is 0, +z is out of its open side, and +x to the left of
/// whoever looks out there, as in somebody's own.
public struct Shelter: Equatable, Sendable {
    public let id: UUID, place: Place
    /// In the order in which they were put there.
    public var logs: [LogSize]

    public init(id: UUID, place: Place, logs: [LogSize]) { (self.id, self.place, self.logs) = (id, place, logs) }

    /// The middle between its posts, and which way it is open, as a heading.
    public struct Place: Equatable, Sendable {
        public let x: Double, z: Double, yaw: Double

        public init(x: Double, z: Double, yaw: Double) { (self.x, self.z, self.yaw) = (x, z, yaw) }
    }

    /// What a log is in it, and how far along the beam.
    public enum Part: Equatable, Sendable { case post(at: Double), beam, roof(at: Double) }

    // MARK: - How big it is

    /// From the middle of one post to that of the other. The shortest log there is lies on both.
    static let apart = 1.2
    /// How high the middle of the beam is. Any higher and the shortest logs would not get over it.
    static let high = 1.10
    /// How high that is over the sea, where the ground is so high: under each of the posts, and where the roof comes down on it. Where
    /// it falls away behind, the beam is lower, for the same reason.
    static func beam(posts: (left: Double, right: Double), feet: [Double]) -> Double {
        let level = (posts.left + posts.right) / 2
        return min(level + high, (feet.min() ?? level) + high + 0.06)
    }
    /// How far it goes to either side with its roof on, and how far back.
    static let half = 0.98, deep = 1.25
    /// Where the roof comes down on the ground, more or less: that of short logs, and that of the others.
    static let feet = [SIMD2(0.8, -0.75), SIMD2(-0.8, -0.75), SIMD2(0.8, -1.15), SIMD2(-0.8, -1.15)]

    // MARK: - What it is made of

    /// How far from the end of the beam the middle of the first log of the roof is, and how much room there is between two of
    /// them. The beam gets thin toward its end, or has the cut of the axe there.
    private static let margin = 0.08, gap = 0.012
    /// With less than that left on the beam there may be nothing under the next one.
    private static let least = 0.21

    /// Where on the beam the roof ends so far.
    private var edge: Double {
        guard logs.count > 3 else { return logs.count > 2 ? logs[2].long / 2 : 0 }
        return logs.dropFirst(4).reduce(logs[2].long / 2 - Self.margin - logs[3].thick) { $0 - Self.gap - 2 * $1.thick }
    }
    /// Which part of the beam has a roof on it. With nothing on it yet that is none of it, and without a beam there is nothing to have one.
    var roofed: ClosedRange<Double>? {
        guard logs.count > 2 else { return nil }
        let start = logs[2].long / 2 - Self.margin + (logs.count > 3 ? logs[3].thick : 0)
        return (logs.count > 3 ? edge : start)...start
    }
    /// Whether nothing is missing any more.
    public var isDone: Bool { logs.count > 3 && edge + logs[2].long / 2 < Self.least }

    /// What that log is going to be if it is the next one.
    ///
    /// The roof grows from the right to the left of whoever stands in front of it and builds: they have the next log on
    /// their left shoulder, and it must not go through the ones that lie there.
    func part(for log: LogSize) -> Part {
        switch logs.count {
        case 0: return .post(at: Self.apart / 2)
        case 1: return .post(at: -Self.apart / 2)
        case 2: return .beam
        case 3: return .roof(at: edge - Self.margin)
        default: return .roof(at: edge - Self.gap - log.thick)
        }
    }

    // MARK: - How a log leans

    /// How a log of the roof lies: how steep, where the middle of its lower end is, so far out of the open side (that is less than
    /// nothing: it is behind) and so high, and how far up from there it touches the beam.
    struct Lean: Equatable { let angle: Double, foot: Double, low: Double, up: Double }

    /// As a roof should be, and as steep as a log can get.
    private static let slant = 0.92, steepest = 1.4
    /// How much of a log there is above the beam at least, and how deep its foot is in the ground.
    private static let over = 0.06, sunk = 0.02

    /// Not as steep as a log can stand, but as much as it takes: a short one has to get over the beam.
    ///
    /// - Parameters:
    ///   - foot: how far its bark is from its middle at the lower end, and `over` where it lies on the beam.
    ///   - beam: how high the middle of that is there, and how far its bark is from it.
    ///   - ground: how high it is, so far out of the open side.
    static func lean(long: Double, foot: Double, over: Double, beam: (height: Double, thick: Double), ground: (Double) -> Double) -> Lean {
        func lean(_ angle: Double) -> Lean {
            let (sine, cosine) = (sin(angle), cos(angle)), apart = beam.thick + over
            var low = ground(-1) + foot * cosine, at = -1.0
            // The ground is not level, and where on it the foot is depends on that.
            for _ in 0..<6 {
                at = -(apart + (beam.height - low) * cosine) / sine
                low = ground(at + foot * sine) + foot * cosine - Self.sunk
            }
            return Lean(angle: angle, foot: at, low: low, up: (beam.height - low) * sine - at * cosine)
        }
        func isOver(_ lean: Lean) -> Bool { lean.up + Self.over <= long }
        let usual = lean(slant)
        guard !isOver(usual) else { return usual }
        var (low, high) = (slant, steepest)
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if isOver(lean(middle)) { high = middle } else { low = middle }
        }
        return lean(high)
    }

    // MARK: - Where it is

    /// Out of its own space into the world, and back.
    func spot(_ x: Double, _ z: Double) -> SIMD2<Double> {
        let (sine, cosine) = (sin(place.yaw), cos(place.yaw))
        return SIMD2(place.x + x * cosine + z * sine, place.z - x * sine + z * cosine)
    }
    func own(_ spot: SIMD2<Double>) -> SIMD2<Double> {
        let (sine, cosine) = (sin(place.yaw), cos(place.yaw)), way = spot - SIMD2(place.x, place.z)
        return SIMD2(way.x * cosine - way.y * sine, way.x * sine + way.y * cosine)
    }

    /// The spot of it that is nearest to there. Somebody behind it is at it as much as somebody in front of it.
    func nearest(to spot: SIMD2<Double>) -> SIMD2<Double> {
        let own = own(spot)
        return self.spot(min(max(own.x, -Self.half), Self.half), min(max(own.y, -Self.deep), 0))
    }

    // MARK: - What makes way for it

    /// Whether a plant would be standing in it. Whatever can be walked through makes way, as for a fire.
    func covers(_ plant: IslandThing) -> Bool { isNear(plant.x, plant.z, within: plant.spread) }
    /// And whether that would be lying in it. A branch is about a metre long.
    func covers(_ point: ForagePoint) -> Bool { point.makesWay && isNear(point.x, point.z, within: point.supply == .wood ? 0.5 : 0.15) }
    private func isNear(_ x: Double, _ z: Double, within far: Double) -> Bool { simd_distance(nearest(to: SIMD2(x, z)), SIMD2(x, z)) < far }

    // MARK: - Building it

    /// How far in front of the beam whoever builds stands.
    static let front = 0.5
    /// And how far in front of it they are when they turn to it with a log on their shoulder.
    static let before = 1.15
    /// How far to the left of their middle a log is that they have on their shoulder, more or less.
    private static let shoulder = 0.2
    /// Where that is for each of its parts, in its own space. They look right into it from there, and have a log of the roof straight
    /// behind where it goes: that one does not come off their shoulder before it is on the beam.
    static func stand(for part: Part) -> SIMD2<Double> {
        switch part {
        case .post(let at): return SIMD2(at, front)
        case .beam: return SIMD2(0, front)
        case .roof(let at): return SIMD2(at + shoulder, front)
        }
    }

    /// How far off it they turn a corner of it.
    private static let round = 0.42

    /// The way to a spot in front of it from anywhere around it, or from in it: straight there, or round the one end of it or the other, one corner
    /// after the other.
    ///
    /// - Parameter isFree: whether somebody can be there, for all that there is: this one as far as it is built, a tree next to it, or a fire.
    ///   Where they cannot they do not go, unless there is something in the way everywhere.
    func way(from start: SIMD2<Double>, to goal: SIMD2<Double>, where isFree: (SIMD2<Double>) -> Bool) -> [SIMD2<Double>] {
        let front = max(own(goal).y, Self.round), wide = Self.half + Self.round
        var ways = [[goal]]
        for side in [wide, -wide] {
            let before = spot(side, front), behind = spot(side, -Self.deep - Self.round)
            ways += [[before, goal], [behind, before, goal]]
        }
        /// How long it is. What is in the way makes it longer by far.
        func long(_ way: [SIMD2<Double>]) -> Double {
            zip([start] + way, way).reduce(0) { $0 + simd_distance($1.0, $1.1) + 10 * Double(Self.shut(from: $1.0, to: $1.1, where: isFree)) }
        }
        return ways.map { (way: $0, long: long($0)) }.min { $0.long < $1.long }?.way ?? [goal]
    }

    /// Whether something there that reaches so far would be in it, or right in front of it, in the way of whoever builds it or goes in and out.
    func isBlocked(by spot: SIMD2<Double>, reaching far: Double) -> Bool {
        let own = own(spot)
        return abs(own.x) < Self.half + far && own.y > -Self.deep - far && own.y < Self.before + far
    }

    /// Where they get up in front of it, the best spot first.
    var fronts: [SIMD2<Double>] { [0, 0.4, -0.4].map { spot($0, Self.front) } }

    /// Where somebody gets up in front of it who has slept in it, and which way they look then: in the middle and out of it, or as near to that
    /// as there is room for them and for their boots. They can get there from where they knelt down in the evening, and if there is no room
    /// anywhere else they get up right there.
    ///
    /// - Parameter isClear: whether there is nothing within so many metres of a spot.
    func rising(from knelt: SIMD2<Double>, where isClear: (SIMD2<Double>, Double) -> Bool) -> (at: SIMD2<Double>, facing: Double) {
        let spots = fronts.filter { Self.shut(from: knelt, to: $0) { isClear($0, Obstacles.body - 0.02) } == 0 } + [knelt]
        for turn in [0, 45.0, -45, 90, -90] {
            let facing = place.yaw + turn * .pi / 180, boot = SIMD2(sin(facing), cos(facing)) * 0.5
            if let at = spots.first(where: { isClear($0 + boot, 0.2) }) { return (at, facing) }
        }
        return (knelt, place.yaw)
    }

    /// How often there is something in the way of whoever walks straight from there to there.
    static func shut(from start: SIMD2<Double>, to end: SIMD2<Double>, where isFree: (SIMD2<Double>) -> Bool) -> Int {
        let steps = max(Int(simd_distance(start, end) / 0.1), 1)
        return (1...steps).filter { !isFree(start + (end - start) * (Double($0) / Double(steps))) }.count
    }
}

/// A shelter as it is written down: where it is, and which logs it is made of.
public struct BuiltShelter: Equatable, Sendable {
    public let id: UUID, place: Shelter.Place
    /// In the order in which they were put there.
    public let logs: [Log]
    /// When somebody built at it or slept in it last.
    public let used: Date

    /// One of them, and which way round it is: whether its thinner end is up, or, for the beam, on the left of whoever looks out.
    public struct Log: Equatable, Sendable {
        public let name: LogName, isThinUp: Bool

        public init(name: LogName, isThinUp: Bool) { (self.name, self.isThinUp) = (name, isThinUp) }
    }

    public init(id: UUID, place: Shelter.Place, logs: [Log], used: Date = .distantPast) { (self.id, self.place, self.logs, self.used) = (id, place, logs, used) }
}

/// Where a shelter can stand, and how many of them there are.
public enum ShelterRules {
    /// **Three,** as with fires, and for the same reason (`PlacementRules.maxCampfires`): so many places on the
    /// island are theirs.
    public static let most = 3
    /// How many logs one takes, more or less, as the game says it. How many it is comes from how big they are.
    static let usual = 9
    /// How far it is at least from the middle of one to that of the next, and from the edge of one to the middle of a
    /// fire: somebody has to stand between them.
    static let between = 4.0, toAFire = FireKit.radius + 0.9

    /// Whether somebody can be there on their way to one. They may touch what they stand at.
    static func canBe(_ at: SIMD2<Double>, on terrain: Terrain, among obstacles: Obstacles) -> Bool {
        obstacles.isClear(x: at.x, z: at.y, radius: Obstacles.body - 0.02) && LocomotionRules.canStand(atX: at.x, z: at.y, on: terrain)
    }

    /// Whether there is room for a fire there, as far as this one goes.
    static func hasRoom(fireAt spot: SIMD2<Double>, beside shelters: [Shelter]) -> Bool { shelters.allSatisfy { simd_distance($0.nearest(to: spot), spot) >= toAFire } }

    /// How far ahead of them the middle of it is: they walk up to it with the first log, and see all of it until then.
    private static let ahead = 1.9
    /// How much farther than that, how far to either side, and how far from looking right at them it is tried, the best first.
    private static let tries: [(turn: Double, farther: Double, slant: Double)] = {
        let degree = Double.pi / 180
        var all: [(turn: Double, farther: Double, slant: Double, worse: Double)] = []
        for turn in stride(from: -30.0, through: 30, by: 15) {
            for farther in [0, 0.35, 0.7] {
                for slant in stride(from: -45.0, through: 45, by: 15) {
                    let worse = abs(turn) / 15 + farther * 2 + abs(slant) / 20
                    all.append((turn * degree, farther, slant * degree, worse))
                }
            }
        }
        all.sort { $0.worse < $1.worse }
        return all.map { (turn: $0.turn, farther: $0.farther, slant: $0.slant) }
    }()

    /// How much room there is to be round it, and how far apart the spots are where that is looked at.
    private static let room = 0.3, spots: [SIMD2<Double>] = {
        let wide = Shelter.half + 0.27, back = -Shelter.deep - 0.3, front = 0.95
        var all: [SIMD2<Double>] = []
        for i in 0...6 {
            for j in 0...6 {
                let x: Double = (Double(i) / 3 - 1) * wide, z: Double = back + Double(j) / 6 * (front - back)
                all.append(SIMD2(x, z))
            }
        }
        return all
    }()
    /// How much higher one of the posts may stand than the other, and how much lower and higher than those the ground may be
    /// where the roof comes down on it.
    private static let aslant = 0.28, lower = 0.28, higher = 0.35

    /// Where somebody starts one: in front of them, and open toward them, or as near to that as there is room for it. `nil` if there
    /// is none, or if there are as many as there can be.
    ///
    /// - Parameters:
    ///   - food: what it does not stand on, unless that only lies about.
    ///   - isOpen: whether nothing else is about to be there.
    static func place(from player: SIMD2<Double>, facing: Double, on terrain: Terrain, among obstacles: Obstacles, fires: [FirePosition], shelters: [Shelter],
                      clearOf food: [ForagePoint] = [], where isOpen: (SIMD2<Double>) -> Bool = { _ in true }) -> Shelter.Place? {
        guard shelters.count < most else { return nil }
        let sea = terrain.definition.seaLevel, near = food.filter { !$0.makesWay && hypot($0.x - player.x, $0.z - player.y) < 7 }
        func height(_ spot: SIMD2<Double>) -> Double { terrain.height(atX: spot.x, z: spot.y) }
        func isFree(_ shelter: Shelter) -> Bool {
            let middle = SIMD2(shelter.place.x, shelter.place.z)
            guard shelters.allSatisfy({ hypot($0.place.x - middle.x, $0.place.z - middle.y) >= between }), fires.allSatisfy({ hasRoom(fireAt: SIMD2($0.x, $0.z), beside: [shelter]) }) else { return false }
            guard spots.allSatisfy({ spot in
                let at = shelter.spot(spot.x, spot.y)
                return obstacles.isClear(x: at.x, z: at.y, radius: room) && height(at) > sea + 0.1 && isOpen(at)
            }) else { return false }
            guard near.allSatisfy({ let at = SIMD2($0.x, $0.z); return simd_distance(shelter.nearest(to: at), at) > $0.ground + room }) else { return false }
            let left = height(shelter.spot(Shelter.apart / 2, 0)), right = height(shelter.spot(-Shelter.apart / 2, 0)), level = (left + right) / 2
            guard abs(left - right) <= aslant else { return false }
            guard Shelter.feet.allSatisfy({ let off = height(shelter.spot($0.x, $0.y)) - level; return off >= -lower && off <= higher }) else { return false }
            guard [-Shelter.apart / 2, 0, Shelter.apart / 2].allSatisfy({ x in
                let stand = shelter.spot(x, Shelter.front)
                return LocomotionRules.canStand(atX: stand.x, z: stand.y, on: terrain) && abs(height(stand) - level) <= higher
            }) else { return false }
            // They have to get to where the first log of it goes, and what lies at their feet may be in the way.
            return Shelter.shut(from: player, to: shelter.spot(Shelter.apart / 2, Shelter.before)) { canBe($0, on: terrain, among: obstacles) } == 0
        }
        for (turn, farther, slant) in tries {
            let way = facing + turn, at = player + SIMD2(sin(way), cos(way)) * (ahead + farther)
            let place = Shelter.Place(x: at.x, z: at.y, yaw: way + .pi + slant)
            if isFree(Shelter(id: UUID(), place: place, logs: [])) { return place }
        }
        return nil
    }
}
