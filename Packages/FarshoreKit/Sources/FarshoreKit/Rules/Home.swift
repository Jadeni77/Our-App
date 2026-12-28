import Foundation
import simd

/// Where somebody is at home: there they wake up, there a day begins, and that is what the title shows.
///
/// **It is the shelter that they finished or slept in last.** As long as none is done it is their oldest fire, which is the one at the
/// landing unless they have put that out.
enum Home: Equatable {
    case shelter(Shelter)
    case fire(FirePosition)
    /// There is neither, because nothing can be kept. Somebody has to be put somewhere.
    case landing(SIMD2<Double>)

    /// The middle of it.
    var spot: SIMD2<Double> {
        switch self {
        case .shelter(let shelter): return SIMD2(shelter.place.x, shelter.place.z)
        case .fire(let fire): return SIMD2(fire.x, fire.z)
        case .landing(let spot): return spot
        }
    }

    /// A place on a ledge in the cliffs is not one of those. People could walk up there once and there is no way off any more: whoever woke
    /// there would be shut in for good.
    ///
    /// - Parameters:
    ///   - used: when each of the shelters was built at or slept in last.
    ///   - fires: oldest first.
    static func among(_ shelters: [Shelter], used: [UUID: Date], fires: [FirePosition], on terrain: Terrain) -> Home {
        func leadsAnywhere(_ spot: SIMD2<Double>) -> Bool { LocomotionRules.leadsAnywhere(fromX: spot.x, z: spot.y, on: terrain, trying: 0.5) }
        let done = shelters.filter { $0.isDone && leadsAnywhere($0.spot(0, Shelter.front)) }
        if let last = done.max(by: { (used[$0.id] ?? .distantPast) < (used[$1.id] ?? .distantPast) }) { return .shelter(last) }
        if let first = PlacementRules.homeFire(among: fires.filter { leadsAnywhere(SIMD2($0.x, $0.z)) }) { return .fire(first) }
        return .landing(SIMD2(terrain.landing.x, terrain.landing.z))
    }

    /// The date for whoever is at one of the shelters now. It is later than any other there is, even if somebody has set the clock back since then.
    static func next(after used: [UUID: Date], now: Date) -> Date { used.values.max().map { max(now, $0 + 0.001) } ?? now }
}
