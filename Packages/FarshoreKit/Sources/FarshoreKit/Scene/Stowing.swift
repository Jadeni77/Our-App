import Foundation
import simd

/// How somebody puts things into a rack, or takes them out of it: the right hand does what goes over their shoulder, and the left one what goes into the sack, one kind
/// of it after the other.
///
/// **This is the only clock there is for that:** see `Racking`. What is where at any moment is read off it, so that nothing is in two places, or in none.
struct Stowing: Equatable {
    /// How much of what, whether it goes in, and whether they stand behind the rack.
    let stock: Stock, isIn: Bool, isBehind: Bool
    /// Once to the rack with one kind of it, and to their back before that, or after it. In seconds from when they began.
    struct Trip: Equatable {
        let supply: Supply, many: Int
        /// When that hand is at their back, and from when to when it is at the rack.
        let pack: Double, from: Double, to: Double
        var hand: Int { Stowing.hand(for: supply) }
    }
    let trips: [Trip]
    /// When they are done with it, and can go on with something else.
    let seconds: Double

    /// How long it takes from a hand to where it belongs, and how much later the next one leaves the same hand.
    static let fall = 0.25, apart = 0.055
    /// How long a hand stays at their back, and until it lets go of the last one.
    private static let stays = 0.05, rests = 0.08

    static func hand(for supply: Supply) -> Int { supply == .wood ? 0 : 1 }

    init(_ stock: Stock, isIn: Bool, isBehind: Bool = false) {
        (self.stock, self.isIn, self.isBehind) = (stock, isIn, isBehind)
        // The left hand begins a little later than the right one, if both have something to do.
        var trips: [Trip] = [], free = [0.0, stock.wood > 0 ? 0.12 : 0]
        for supply in Supply.allCases where stock[supply] > 0 {
            let hand = Self.hand(for: supply), many = stock[supply], isFirst = !trips.contains { $0.hand == hand }, over = hand == 0 ? 0.47 : 0.42
            let pack: Double, from: Double, to: Double
            if isIn {
                pack = free[hand] + (isFirst ? 0.36 : 0.40)
                from = pack + Self.stays + over
                to = from + Double(many - 1) * Self.apart + Self.rests
                free[hand] = to
            } else {
                from = free[hand] + (isFirst ? 0.42 : 0.45)
                to = from + Double(many - 1) * Self.apart + Self.fall
                pack = to + over + 0.08
                free[hand] = pack + Self.stays
            }
            trips.append(Trip(supply: supply, many: many, pack: pack, from: from, to: to))
        }
        self.trips = trips
        seconds = free.max()!
    }

    /// How many of them have left where they were by then: their hand, if it goes in, and the rack, if it comes out.
    private func gone(_ trip: Trip, at now: Double) -> Int { now < trip.from ? 0 : min(Int((now - trip.from) / Self.apart + 1e-6) + 1, trip.many) }

    /// So much of it has been put there, or taken from there, by then.
    func done(at now: Double) -> Stock { trips.reduce(into: .none) { $0[$1.supply] = gone($1, at: now) } }
    /// And so much is not on their back: what has been taken from there, or has not got there yet.
    func isOffTheirBack(at now: Double) -> Stock { trips.reduce(into: .none) { $0[$1.supply] = (now >= $1.pack) == isIn ? $1.many : 0 } }
    /// What is to be seen in that hand, and how many of them.
    func inHand(_ hand: Int, at now: Double) -> (supply: Supply, many: Int)? {
        for trip in trips where trip.hand == hand {
            if isIn, now >= trip.pack, case let left = trip.many - gone(trip, at: now), left > 0 { return (trip.supply, left) }
            // They are in it when they get there, and not when they set off.
            if !isIn, now < trip.pack, case let has = gone(trip, at: now - Self.fall), has > 0 { return (trip.supply, has) }
        }
        return nil
    }

    /// The same and more of it, for as long as they have not got away from there, as if they had been asked for all of it in the first place. `nil` if it is too late for that.
    func and(_ more: Stock, at now: Double) -> Stowing? {
        guard !isIn, trips.count == 1, let trip = trips.first, Supply.allCases.allSatisfy({ ($0 == trip.supply) == (more[$0] > 0) }), now < trip.from + Double(trip.many) * Self.apart else { return nil }
        return Stowing(stock + more, isIn: false, isBehind: isBehind)
    }

    /// Where the palm is when it is there with one of those, as they see it: see `Racking`. Behind it everything is on the other side, but each of their hands stays on
    /// its own, and what it lets go of has farther to go.
    func palm(for supply: Supply) -> SIMD3<Float> {
        let at: SIMD3<Float> = switch supply {
        case .wood: SIMD3(0.375, 1.00, 0.30)
        case .stone: SIMD3(-0.035, 0.93, 0.26)
        case .meat: SIMD3(-0.16, 1.27, 0.14)
        case .fish: SIMD3(-0.16, 0.78, 0.33)
        case .root: SIMD3(-0.405, 0.93, 0.26)
        }
        let right: Float = Self.hand(for: supply) == 0 ? 1 : -1
        return SIMD3(right * max(right * (isBehind ? -at.x : at.x), 0.08), at.y, at.z)
    }

    /// What there is to hear of it, and when. Of many that land close together not every one is heard.
    var noises: [(what: Noise, at: Double)] {
        trips.flatMap { trip -> [(what: Noise, at: Double)] in
            guard isIn else { return [(trip.supply == .wood ? .stick : .stone, trip.pack)] }
            let first = trip.from + Self.fall
            switch trip.supply {
            case .wood: return [(trip.many > 1 ? .wood : .feed, first)]
            case .stone: return stride(from: 0, to: trip.many, by: 3).map { (.clack, first + Double($0) * Self.apart) }
            case .meat, .fish: return [(.cord, first)]
            case .root: return [(.stone, first)]
            }
        }
    }
}
