import Foundation
import simd

/// The rings that go out on the sea from wherever something has come down in it, or out of it.
///
/// **What they look like is up to the sea**, see `Shaders.rings`. This is only which there are.
struct Ripples: Sendable {
    /// How hard it came down, 0 to 1, and how many seconds ago.
    struct Ring: Sendable, Equatable { let at: SIMD2<Double>, hard: Double; var age = 0.0 }
    /// The last one first.
    private(set) var all: [Ring] = []
    /// As many as there is room for in the sea, and seconds until nothing is left of one.
    static let most = 8, life = 2.8

    /// If there are too many of them, the oldest one goes.
    mutating func spread(from place: SIMD2<Double>, hard: Double) {
        all.insert(Ring(at: place, hard: hard), at: 0)
        if all.count > Self.most { all.removeLast() }
    }

    mutating func step(_ seconds: Double) {
        for i in all.indices { all[i].age += seconds }
        all.removeAll { $0.age >= Self.life }
    }

    /// As the sea takes them: where, for how long, and how hard. None of them comes after one that is not there.
    var columns: [simd_float4x4] {
        let rings = (0..<Self.most).map { n in n < all.count ? SIMD4(Float(all[n].at.x), Float(all[n].at.y), Float(all[n].age), Float(all[n].hard)) : .zero }
        return [simd_float4x4(rings[0], rings[1], rings[2], rings[3]), simd_float4x4(rings[4], rings[5], rings[6], rings[7])]
    }
}
