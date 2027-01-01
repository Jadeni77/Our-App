import Foundation
import simd

/// Where somebody is at home: there they wake up, there a day begins, and that is what the title shows.
///
/// **It is the shelter that they finished or slept in last.** Of two on one island each has a bed of their own. Whoever has none yet is at home in the shelter that anybody
/// was at last, and as long as none is done at the oldest fire, which is the one at the landing unless somebody has put that out.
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
    ///   - bed: the shelter that they finished or slept in last themselves.
    ///   - used: when somebody was at each of them last.
    ///   - fires: oldest first.
    static func among(_ shelters: [Shelter], bed: UUID?, used: [UUID: Date], fires: [FirePosition], on terrain: Terrain) -> Home {
        func leadsAnywhere(_ spot: SIMD2<Double>) -> Bool { LocomotionRules.leadsAnywhere(fromX: spot.x, z: spot.y, on: terrain, trying: 0.5) }
        let done = shelters.filter { $0.isDone && leadsAnywhere($0.spot(0, Shelter.front)) }
        if let own = done.first(where: { $0.id == bed }) { return .shelter(own) }
        if let last = done.max(by: { (used[$0.id] ?? .distantPast) < (used[$1.id] ?? .distantPast) }) { return .shelter(last) }
        if let first = PlacementRules.homeFire(among: fires.filter { leadsAnywhere(SIMD2($0.x, $0.z)) }) { return .fire(first) }
        return .landing(SIMD2(terrain.landing.x, terrain.landing.z))
    }}
