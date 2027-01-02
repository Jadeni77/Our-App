import Foundation

/// Which authored island this is, and how its pixels become metres.
///
/// The island is **authored, not generated** (F2): at the fidelity this game
/// targets, art direction beats procedural variety. The asset is the source of
/// truth — it is a plain grayscale PNG anyone can open and edit — and the
/// property that mattered survives untouched: nothing about the terrain ever
/// travels between devices, because every device loads the same file.
public struct IslandDefinition: Sendable, Equatable {
    /// Base name of the heightmap in the package bundle, without extension.
    public let assetName: String
    /// Metres between adjacent heightmap samples.
    public let cellSize: Double
    /// Metres represented by a fully white sample.
    public let heightScale: Double
    /// Metres. Anything below this is under water.
    public let seaLevel: Double
    /// Where you wash ashore, in metres `(x, z)`. `nil` for an island that has
    /// no authored landing, which is every test island.
    public let landing: SIMD2<Double>?
    /// Which way you look when you first open your eyes there: a heading, as
    /// `LocomotionRules` has them.
    public let outlook: Double
    /// The deer that live there, group by group.
    public let herds: [Herd]
    /// And the gulls.
    public let flocks: [Flock]
    /// And where at the edge of the water there is a crab.
    public let crabs: [SIMD2<Double>]
    /// Where each of the hares lives.
    public let hares: [SIMD2<Double>]
    /// Where each of the schools of fish lives.
    public let shoals: [SIMD2<Double>]

    public init(assetName: String, cellSize: Double, heightScale: Double, seaLevel: Double,
                landing: SIMD2<Double>? = nil, outlook: Double = 0, herds: [Herd] = [], flocks: [Flock] = [], crabs: [SIMD2<Double>] = [],
                hares: [SIMD2<Double>] = [], shoals: [SIMD2<Double>] = []) {
        self.assetName = assetName
        self.cellSize = cellSize
        self.heightScale = heightScale
        self.seaLevel = seaLevel
        self.landing = landing
        self.outlook = outlook
        self.herds = herds
        self.flocks = flocks
        self.crabs = crabs
        self.hares = hares
        self.shoals = shoals
    }

    /// A crescent bay that faces the sunset, a headland either side of it,
    /// forest behind, and a mountain with cliffs at its back. About 350 m
    /// across, so nowhere is more than a few minutes' walk from anywhere.
    ///
    /// These numbers and the picture are one decision: they are the constants
    /// at the top of `Tools/farshore-assets/island.py`, which draws it.
    ///
    /// **The name is also what a player's fires are kept under.** Move the coast
    /// and some of them are at sea, out of reach and still counted, so an island
    /// that has been redrawn needs a name nobody has built on.
    public static let farshore02 = IslandDefinition(assetName: "farshore-02",
                                                    cellSize: 1.0,
                                                    heightScale: 64.0,
                                                    seaLevel: 12.0,
                                                    landing: SIMD2(240, 262),
                                                    outlook: -1.45,
                                                    herds: [
                                                        // On the grass behind the beach, in sight of the landing.
                                                        Herd([.doe, .doe, .doe], open: [SIMD2(252, 308), SIMD2(240, 338)], shade: [SIMD2(268, 338), SIMD2(272, 356)]),
                                                        // The meadow inland.
                                                        Herd([.buck, .doe, .doe], open: [SIMD2(294, 250), SIMD2(340, 258)], shade: [SIMD2(330, 236), SIMD2(310, 236)]),
                                                        // The north end of the bay.
                                                        Herd([.buck], open: [SIMD2(178, 170), SIMD2(160, 169)], shade: [SIMD2(172, 152)]),
                                                        // The southern headland.
                                                        Herd([.doe, .doe], open: [SIMD2(188, 430), SIMD2(166, 436)], shade: [SIMD2(172, 404)]),
                                                    ],
                                                    flocks: [
                                                        // Both arms of the bay, in sight of the landing.
                                                        Flock(4, places: [.init(sand: SIMD2(214, 236), sea: SIMD2(178, 256)), .init(sand: SIMD2(190, 210), sea: SIMD2(160, 238)),
                                                                          .init(sand: SIMD2(168, 190), sea: SIMD2(140, 220))]),
                                                        Flock(5, places: [.init(sand: SIMD2(223, 304), sea: SIMD2(184, 292)), .init(sand: SIMD2(214, 330), sea: SIMD2(174, 322)),
                                                                          .init(sand: SIMD2(203, 350), sea: SIMD2(164, 337))]),
                                                        // The beach in the south.
                                                        Flock(4, places: [.init(sand: SIMD2(257, 400), sea: SIMD2(262, 441)), .init(sand: SIMD2(230, 405), sea: SIMD2(236, 446)),
                                                                          .init(sand: SIMD2(210, 422), sea: SIMD2(228, 459))]),
                                                        // And the one in the southeast.
                                                        Flock(4, places: [.init(sand: SIMD2(388, 334), sea: SIMD2(421, 359)), .init(sand: SIMD2(372, 347), sea: SIMD2(386, 386)),
                                                                          .init(sand: SIMD2(356, 356), sea: SIMD2(362, 397))]),
                                                    ],
                                                    crabs: [
                                                        // Along the bay, the first of them where somebody comes to the water from the landing.
                                                        SIMD2(208, 255), SIMD2(222, 297), SIMD2(198, 236), SIMD2(210, 314),
                                                        // The two beaches on the other side.
                                                        SIMD2(379, 353), SIMD2(229, 413),
                                                    ],
                                                    hares: [
                                                        // Two of them on the slope behind the landing, and one in the north of the bay.
                                                        SIMD2(283, 267.5), SIMD2(286, 268.5), SIMD2(224.5, 205),
                                                        // Two inland, where the woods begin, and one in the south.
                                                        SIMD2(354, 249), SIMD2(354, 252), SIMD2(231, 352.5),
                                                    ],
                                                    shoals: [
                                                        // One in the bay, close to the landing, and then all the way round: at the nearest place to the one before, more than sixty
                                                        // metres on, that is just over a metre deep, even, and a few steps from the sand.
                                                        SIMD2(198.5, 249.5), SIMD2(154.5, 201.5), SIMD2(198.5, 319.5), SIMD2(153.5, 372.5), SIMD2(130.5, 435.5),
                                                        SIMD2(196.5, 448.5), SIMD2(252.5, 414.5), SIMD2(315.5, 394.5), SIMD2(378.5, 360.5), SIMD2(418.5, 303.5),
                                                        SIMD2(98.5, 163.5), SIMD2(72.5, 103.5), SIMD2(138.5, 83.5), SIMD2(453.5, 239.5), SIMD2(220.5, 108.5),
                                                        SIMD2(280.5, 75.5), SIMD2(370.5, 97.5), SIMD2(427.5, 76.5), SIMD2(481.5, 126.5),
                                                    ])
}
