import Foundation

/// Where the sea meets the island, which is what the surf is heard from.
///
/// A shore is a line and not a spot. Twice as far away it is only half as loud,
/// where a fire would be a quarter, and out on a spit it is on both sides at
/// once. So all of it is added up, a few metres at a time, and what comes out is
/// how far away one long straight beach would have to be to sound the same.
struct Shoreline: Sendable {
    /// A piece of it: x, z, and how many metres of shore it stands for.
    private let pieces: [SIMD3<Double>]

    /// Metres between the places it is looked for.
    private static let spacing = 4.0
    /// A wave is as big as this, and nobody gets nearer to all of it.
    private static let nearest = 3.0

    init(of terrain: Terrain) {
        let sea = terrain.definition.seaLevel, spacing = Self.spacing, count = Int(terrain.extent / spacing)
        func above(_ x: Double, _ z: Double) -> Double { terrain.height(atX: x, z: z) - sea }
        var found: [SIMD3<Double>] = []
        for i in 0..<count {
            for j in 0..<count {
                let x = Double(i) * spacing, z = Double(j) * spacing, here = above(x, z)
                // Along each side of the square in turn: under water at one end of
                // it and dry at the other, the shore goes across.
                for along in [SIMD2(spacing, 0), SIMD2(0, spacing)] {
                    let there = above(x + along.x, z + along.y)
                    guard (here > 0) != (there > 0) else { continue }
                    let at = SIMD2(x, z) + along * (here / (here - there))
                    let uphill = SIMD2(above(at.x + 1, at.y) - above(at.x - 1, at.y), above(at.x, at.y + 1) - above(at.x, at.y - 1))
                    // A shore that runs across the squares at an angle is found
                    // on more of their sides, each worth less of it.
                    let straight = abs((uphill * along).sum()) / max((uphill * uphill).sum().squareRoot() * spacing, 1e-9)
                    found.append(SIMD3(at.x, at.y, spacing * straight))
                }
            }
        }
        pieces = found
    }

    /// - Returns: metres, and which way it mostly is, in the world: as long as 1
    ///   if all of it is that way and 0 if it is all around.
    func heard(fromX x: Double, z: Double, height: Double) -> (away: Double, toward: SIMD2<Double>) {
        var loud = 0.0, toward = SIMD2<Double>.zero
        let least = height * height + Self.nearest * Self.nearest
        for piece in pieces {
            let off = SIMD2(piece.x - x, piece.y - z), flat = (off * off).sum(), share = piece.z / (flat + least)
            loud += share
            toward += off / max(flat.squareRoot(), 1) * share
        }
        guard loud > 0 else { return (.infinity, .zero) }
        // An endless straight shore adds up to pi over how far away it is.
        let away = .pi / loud
        return (max(away * away - Self.nearest * Self.nearest, 0).squareRoot(), toward / loud)
    }
}
