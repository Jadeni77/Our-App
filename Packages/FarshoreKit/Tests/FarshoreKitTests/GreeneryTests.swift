import Metal
import SceneKit
import Testing
import UIKit
@testable import FarshoreKit

/// What stands where, photographed.
///
/// The grass is worked out by the GPU, blade by blade, and nothing else knows where
/// it is. So the only way to ask whether there is any somewhere is to look.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct GreeneryTests {
    /// Ground, what grows on it, and whatever was put there.
    @MainActor private final class Field {
        enum View {
            case above, farOff, beside
            /// From above, just over the tips of the tallest grass there is.
            case close
            /// From as low as the camera gets, at the sky.
            case upwards
            /// From there as well, but up a hillside, and no more of it than is within
            /// arm's reach.
            case uphill

            var stand: SIMD3<Float> {
                switch self {
                case .above: SIMD3(0, 8, 0)
                case .farOff: SIMD3(0, 0.6, 58)
                case .beside: SIMD3(0, 0.6, 12)
                case .close: SIMD3(0, 1.3, 0)
                case .upwards, .uphill: SIMD3(0, Float(FollowCamera.clearance), 0)
                }
            }
            var tilt: Float {
                switch self {
                case .above, .close: -.pi / 2
                case .farOff, .beside, .uphill: 0
                case .upwards: 0.5
                }
            }
            /// The ground rises to the right.
            var turn: Float { self == .uphill ? -.pi / 2 : 0 }
        }
        /// Whether there is anything to be seen at each dot of a picture that is so many metres wide.
        struct Seen {
            let isThere: [Bool], wide: Float

            /// How much of the ground is covered, that many metres from a spot that is
            /// so far from the middle of the picture.
            func covered(_ away: Range<Float>, of aside: SIMD2<Float> = .zero) -> Double {
                covered { away.contains(simd_distance($0, aside)) }
            }

            /// And in a strip right across it, that many metres from the middle that way.
            func covered(_ away: Range<Float>, towards way: SIMD2<Float>) -> Double {
                covered { away.contains(simd_dot($0, way)) }
            }

            /// And so far off the edge of a floor that has its middle there. Less than nothing is on it.
            func covered(_ away: Range<Float>, off floor: Floor, of aside: SIMD2<Float> = .zero) -> Double {
                let wide = simd_length(floor.side), along = floor.side / wide, out = SIMD2(-along.y, along.x)
                return covered {
                    let over = SIMD2(abs(simd_dot($0 - aside, along)) - wide, abs(simd_dot($0 - aside, out)) - floor.deep)
                    return away.contains(over.max() < 0 ? over.max() : simd_length(simd_max(over, .zero)))
                }
            }

            private func covered(where isMeant: (SIMD2<Float>) -> Bool) -> Double {
                var (all, some) = (0, 0)
                for (i, isThere) in isThere.enumerated() {
                    let at = (SIMD2(Float(i % Field.dots), Float(i / Field.dots)) + 0.5) * (wide / Float(Field.dots)) - wide / 2
                    guard isMeant(at) else { continue }
                    all += 1
                    if isThere { some += 1 }
                }
                return Double(some) / Double(all)
            }

            /// Where the lowest of it is, from the side: so many metres above the middle of
            /// the picture, that many dots from its left edge.
            func lowest(_ x: Int) -> Float? {
                guard let row = (0..<Field.dots).last(where: { isThere[$0 * Field.dots + x] }) else { return nil }
                return wide / 2 - Float(row + 1) * (wide / Float(Field.dots))
            }

            /// How many squares of seven dots by seven there are, no farther than that from the middle, with no gap in them at all.
            func sheets(within far: Float) -> Int {
                let half = 3, middle = Field.dots / 2, n = Int(far / wide * Float(Field.dots))
                return (middle - n...middle + n).reduce(0) { sum, row in
                    sum + (middle - n...middle + n).filter { column in
                        (row - half...row + half).allSatisfy { y in (column - half...column + half).allSatisfy { isThere[y * Field.dots + $0] } }
                    }.count
                }
            }

            /// How much of the whole picture that is.
            var share: Double { Double(isThere.filter { $0 }.count) / Double(isThere.count) }
        }

        /// Metres from side to side of a picture, and how many dots that is.
        nonisolated static let wide: Float = 5, dots = 250
        let greenery: Greenery
        private(set) var terrain: Terrain
        private let scene = SCNScene(), eye = SCNNode(), atmosphere: Atmosphere, props: Props
        private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)

        /// - Parameters:
        ///   - lawns: where what grows is short, and how far round that.
        ///   - high: metres above the sea. At half of one there is only sand.
        ///   - rising: and how many more for every metre to the right.
        ///   - ground: or how high it is everywhere, if it is not as simple as that.
        ///   - earth: what somebody has done to it on another day.
        init(_ things: [IslandThing] = [], springs: [SIMD2<Float>] = [], lawns: [SIMD2<Float>] = [], wide: Double = HareRules.wide, high: Double = 50, rising: Double = 0,
             ground: ((_ x: Double, _ z: Double) -> Double)? = nil, earth: Earthwork = Earthwork()) throws {
            terrain = Ground.drawn(ground ?? { x, _ in high + x * rising })
            terrain.earth = earth
            props = try #require(Props(terrain: terrain, in: .module))
            greenery = Greenery(things: things, springs: springs, lawns: lawns.map { SIMD3($0, Float(wide)) }, terrain: terrain, props: props, in: .module)
            atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: SCNMaterial(), in: .module)
            greenery.materials.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(greenery.root)
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            eye.camera?.usesOrthographicProjection = true
            scene.rootNode.addChildNode(eye)
            renderer.scene = scene
            renderer.pointOfView = eye
        }

        /// They are there now, and nobody takes a picture.
        func walk(to eye: SIMD3<Float>) { greenery.apply(eye: eye, player: eye, fires: [], bare: [], dt: 1) }

        /// Somebody does that to the ground.
        func dig(_ work: (inout Terrain) -> Void) {
            let before = terrain.earth
            work(&terrain)
            greenery.terrain = terrain
            greenery.hasChanged(at: terrain.earth.changed(from: before))
        }

        /// The model that stands for it, if there is one: its wood and its leaves.
        func model(of thing: IslandThing) -> SCNNode? {
            let foot = thing.stance(on: terrain).columns.3
            return greenery.root.childNodes.first { $0.childNodes.count == 2 && simd_distance($0.simdTransform.columns.3, foot) < 0.01 }
        }

        /// Leaves only what is shaped like that.
        func only(_ shape: String) {
            greenery.root.enumerateHierarchy { node, _ in
                if let material = node.geometry?.firstMaterial, material.shaderModifiers?[.geometry] != shape { node.isHidden = true }
            }
        }

        /// - Parameters:
        ///   - wide: how many metres of it are to be seen, from side to side.
        ///   - somebody: where whoever is playing stands, if that is to be seen.
        ///   - seconds: how long after the last one that is.
        func look(_ view: View = .above, at spot: SIMD2<Float>, wide: Float = Field.wide, somebody: SIMD2<Float>? = nil, fires: [SIMD2<Float>] = [], shelters: [Shelter] = [], floors: [Floor] = [],
                  after seconds: Double = 1) throws -> Seen {
            // As it was before anybody dug there, so that a picture is of the same place whatever they do.
            let ground = SIMD3(spot.x, Float(terrain.original(atX: Double(spot.x), z: Double(spot.y))), spot.y)
            // Leaves part for the camera, and between it and whoever is playing: so it
            // is a good way off, and they are somewhere else.
            eye.simdPosition = ground + view.stand
            eye.simdEulerAngles = SIMD3(view.tilt, view.turn, 0)
            eye.camera?.usesOrthographicProjection = view != .upwards && view != .uphill
            eye.camera?.orthographicScale = Double(wide / 2)
            eye.camera?.fieldOfView = 40
            eye.camera?.zFar = view == .uphill ? 0.6 : 200
            let player = somebody.map { SIMD3($0.x, ground.y, $0.y) } ?? ground + SIMD3(40, 0, 0)
            atmosphere.apply(timeOfDay: 0.36, seconds: 0, clouds: 0, camera: eye)
            props.apply(eye: eye.simdPosition, player: player, seconds: 0, sky: atmosphere.state)
            greenery.apply(eye: eye.simdPosition, player: player, fires: fires.map { FirePosition(id: UUID(), x: Double($0.x), z: Double($0.y)) },
                           bare: fires.map { SIMD3($0.x, $0.y, FireKit.bare(1)) }, shelters: shelters, floors: floors, dt: seconds)
            atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
            let with = try photograph()
            greenery.root.isHidden = true
            let without = try photograph()
            greenery.root.isHidden = false
            func isThere(_ dot: Int) -> Bool {
                for i in dot..<dot + 3 where abs(Int(with[i]) - Int(without[i])) > 3 { return true }
                return false
            }
            return Seen(isThere: stride(from: 0, to: with.count, by: 4).map(isThere), wide: wide)
        }

        private func photograph() throws -> [UInt8] {
            let size = CGSize(width: Self.dots, height: Self.dots)
            let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: Self.dots * Self.dots * 4)
            CGContext(data: &bytes, width: Self.dots, height: Self.dots, bitsPerComponent: 8, bytesPerRow: Self.dots * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
            return bytes
        }
    }

    enum Growing: CaseIterable {
        case grass, flowers
        var shape: String { self == .grass ? Shaders.bladeShape : Shaders.flowerShape }
    }

    /// In the middle of a drift of flowers. What stands here stands here on every device:
    /// see `DiceTests`.
    private static let meadow = SIMD2<Float>(26, 30)

    /// Where nothing grows there is nothing, on the whole of a beach. There used to be grass
    /// in the sea.
    @Test(arguments: Growing.allCases) func nothingGrowsOnBareSand(_ kind: Growing) throws {
        let beach = try Field(high: 0.5), across = stride(from: Float(8), through: 56, by: 12)
        beach.only(kind.shape)
        let grown = try across.flatMap { x in across.map { SIMD2(x, $0) } }.filter { try beach.look(at: $0).covered(0..<2.5) > 0 }
        #expect(grown.isEmpty, "at \(grown)")
    }

    /// Nor on a cliff, and at the foot of one no more than further up. What grows on sand did
    /// not ask whether there was any: there was grass on the bare rock, and flowers hung down it.
    @Test(arguments: Growing.allCases) func nothingGrowsOnBareRock(_ kind: Growing) throws {
        // Out of the sea where the flowers are, and two metres up for every one to the right.
        let cliff = try Field(high: 2.5 - Double(Self.meadow.x) * 2, rising: 2)
        cliff.only(kind.shape)
        let along = stride(from: Float(-8), through: 8, by: 2).map { Self.meadow + SIMD2(0, $0) }
        let grown = try along.filter { try cliff.look(at: $0).covered(0..<2.5) > 0 }
        #expect(grown.isEmpty, "at \(grown)")
    }

    /// Hares keep it short where they live. There is some, but far less of it, and a few steps on it is as high as anywhere. There are more of those places
    /// than can be told at once, and the nearest of them count.
    @Test(arguments: Growing.allCases) func itIsShortWhereHaresLive(_ kind: Growing) throws {
        func covered(_ lawns: [SIMD2<Float>]) throws -> Double {
            let field = try Field(lawns: lawns)
            field.only(kind.shape)
            return try field.look(at: Self.meadow).covered(0..<2.5)
        }
        let much = try covered([]), others = [SIMD2<Float>(2, 2), SIMD2(62, 2), SIMD2(2, 62), SIMD2(62, 62)]
        let little = try covered(others + [Self.meadow]), asEver = try covered([Self.meadow + SIMD2(Float(HareRules.wide + HareRules.edge) + 4.5, 0)])
        #expect(little > much / 30 && little < much / 2, "\(little) and not \(much)")
        #expect(asEver == much, "\(asEver) and not \(much)")
    }

    /// Round a sweet potato as well, only not as far: that is lower than the grass, and nobody would find it.
    @Test(arguments: Growing.allCases) func itIsShortRoundASweetPotato(_ kind: Growing) throws {
        func covered(_ away: Double) throws -> Double {
            let field = try Field(lawns: [Self.meadow + SIMD2(Float(away), 0)], wide: ForageField.lawn)
            field.only(kind.shape)
            return try field.look(at: Self.meadow).covered(0..<1.2)
        }
        let much = try covered(30), little = try covered(0), asEver = try covered(ForageField.lawn + HareRules.edge + 3.5)
        #expect(much > 0.02 && little < much / 2, "\(little) and not \(much)")
        #expect(asEver == much, "\(asEver) and not \(much)")
    }

    /// Where several of them live round whoever looks, it is short in all of those places, and not only in the nearest.
    @Test(arguments: Growing.allCases) func itIsShortInAllOfThosePlaces(_ kind: Growing) throws {
        let last = SIMD2<Float>(8.5, 0), four = [SIMD2<Float>(-6, 0), SIMD2(-3, 6), SIMD2(-3, -6), last].map { Self.meadow + $0 }
        func covered(_ lawns: [SIMD2<Float>]) throws -> Double {
            let field = try Field(lawns: lawns)
            field.only(kind.shape)
            return try field.look(at: Self.meadow, wide: 22).covered(0..<1.5, of: last)
        }
        let much = try covered(four.dropLast()), short = try covered(four)
        #expect(much > 0.02 && short < much / 2, "\(short) and not \(much)")
    }

    /// Grass ends where rock begins, whichever way a cliff looks. It was asked to the east and
    /// to the south only how steep the ground is. Above a drop to the west it stood on the bare
    /// rock up to the edge, and above one to the east it left the ground bare long before.
    @Test func grassEndsAtTheTopOfACliff() throws {
        let level = try Field()
        level.only(Shaders.bladeShape)
        for inland in [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)] {
            // Level up to the middle of the picture, and three metres down for every one from there.
            let cliff = try Field { x, z in 50 + 3 * min(Double(simd_dot(SIMD2(Float(x), Float(z)) - Self.meadow, inland)), 0) }
            cliff.only(Shaders.bladeShape)
            let along = SIMD2(-inland.y, inland.x), spots = [Float(-6), 0, 6].map { Self.meadow + along * $0 }
            let there = try spots.map { try cliff.look(at: $0) }, usual = try spots.map { try level.look(at: $0) }
            /// How much of the grass that would grow that far from the edge does.
            func left(_ away: Range<Float>) -> Double {
                let some = there.map { $0.covered(away, towards: inland) }.reduce(0, +), all = usual.map { $0.covered(away, towards: inland) }.reduce(0, +)
                return some / all
            }
            #expect(left(0..<0.25) < 0.25, "\(left(0..<0.25)) of it on the rock, inland is \(inland)")
            #expect(left(0.4..<0.8) > 0.37, "\(left(0.4..<0.8)) of it beside the rock, inland is \(inland)")
        }
    }

    /// It stands on the ground, by the rim of the island as well as in the middle. The
    /// shader looks the ground up in a picture of it, and read that half a dot wrong: on a
    /// hillside by the sea the grass was in the air, or up to its tips in the ground.
    @Test(arguments: [Float(5), 32, 59]) func grassStandsOnTheGround(_ x: Float) throws {
        let steep: Float = 0.5, hill = try Field(rising: Double(steep))
        hill.only(Shaders.bladeShape)
        let seen = try hill.look(.beside, at: SIMD2(x, 32))
        // From the side, where the grass begins is a line, and it is the ground.
        let over = (0..<Field.dots).compactMap { dot -> Float? in
            let aside = (Float(dot) + 0.5) * (Field.wide / Float(Field.dots)) - Field.wide / 2
            return seen.lowest(dot).map { $0 + 0.6 - aside * steep }
        }.sorted()
        #expect(over.count > Field.dots / 2)
        #expect(abs(over[over.count / 2]) < 0.05, "\(over[over.count / 2]) m over the ground")
    }

    /// It gives way to whoever stands in it, and every blade stays in one piece. The two edges of a blade right under them went to both sides of them: in nearly
    /// every other place one of them was twice as wide as it is or more, and now and then a pale sheet as wide as a hand.
    @Test func grassGivesWayInOnePiece() throws {
        let field = try Field(), spots = (0..<48).map { Self.meadow + SIMD2(Float($0 % 8), Float($0 / 8)) * 0.37 }
        field.only(Shaders.bladeShape)
        let there = try spots.map { try field.look(at: $0, wide: 1.25, somebody: $0) }, usual = try spots.map { try field.look(at: $0, wide: 1.25) }
        let sheets = there.map { $0.sheets(within: 0.5) }
        // A few blades that lie across one another have no gap between them either.
        #expect(sheets.max()! < 30, "\(sheets), and with nobody there \(usual.map { $0.sheets(within: 0.5) }.max()!)")
        func under(_ seen: [Field.Seen]) -> Double { seen.map { $0.covered(0..<0.12) }.reduce(0, +) }
        #expect(under(there) < under(usual) * 0.85, "\(under(there)) of \(under(usual))")
    }

    /// Looking up at the stars brings the camera down to where the grass is, and a blade
    /// of it right in front of the lens is a bar across the whole of the sky. None that
    /// near is left standing, and two metres off there is as much of it as ever.
    ///
    /// On a dune, where it stands as high as a waist. In a meadow it never gets that far.
    @Test func noGrassStandsInFrontOfTheLens() throws {
        let dune = try Field(high: 1.5), across = stride(from: Float(8), through: 56, by: 12), spots = across.flatMap { x in across.map { SIMD2(x, $0) } }
        dune.only(Shaders.bladeShape)
        let inTheWay = try spots.map { try dune.look(.upwards, at: $0).share }
        #expect(inTheWay.max()! < 0.0005, "\(inTheWay.max()!) of the sky at the worst of them, at \(inTheWay.filter { $0 >= 0.0005 }.count) of \(spots.count)")
        func further(_ view: Field.View) throws -> Double { try spots.map { try dune.look(view, at: $0).covered(1.9..<2.4) }.reduce(0, +) / Double(spots.count) }
        let (all, left) = (try further(.above), try further(.close))
        #expect(all > 0.1 && abs(left - all) < all * 0.1, "\(left) of \(all) further off")
    }

    /// On a hillside there is something growing in front of the lens whichever way it looks,
    /// and that is what is being looked at. Nothing of it stands within arm's reach: a blade
    /// there is a bar across the picture, and one flower was a fifth of it.
    @Test(arguments: Growing.allCases) func nothingStandsWithinReachOfTheLens(_ kind: Growing) throws {
        let hill = try Field(rising: 0.6), across = stride(from: Float(8), through: 56, by: 12), close = stride(from: Float(-3), through: 3, by: 1.5)
        let spots = across.flatMap { x in across.map { SIMD2(x, $0) } } + close.flatMap { x in close.map { Self.meadow + SIMD2(x, $0) } }
        hill.only(kind.shape)
        let near = try spots.map { try hill.look(.uphill, at: $0).share }
        #expect(near.max()! < 0.02, "\(near.max()!) of the picture at the worst of \(spots.count), \(near.filter { $0 >= 0.02 }.count) of them")
        #expect(try hill.look(at: Self.meadow).share > 0.01, "or there is nothing to keep away")
    }

    /// Not a blade among the stones or in the flames. Past them, all of it.
    @Test(arguments: Growing.allCases) func nothingGrowsInAFire(_ kind: Growing) throws {
        let field = try Field(), fire = Self.meadow
        field.only(kind.shape)
        let before = try field.look(at: fire), after = try field.look(at: fire, fires: [fire])
        #expect(before.covered(0..<0.75) > 0.05, "\(before.covered(0..<0.75)): or there is nothing to clear")
        #expect(after.covered(0..<0.75) < 0.002, "\(after.covered(0..<0.75))")
        let (was, still) = (before.covered(1.6..<2.4), after.covered(1.6..<2.4))
        #expect(was > 0.02 && abs(still - was) < was * 0.02, "\(still) of \(was) beside it")
    }

    /// Nor in the water, however many fires there are beside it.
    @Test(arguments: Growing.allCases) func nothingGrowsInASpring(_ kind: Growing) throws {
        let dry = try Field(), wet = try Field(springs: [Self.meadow + SIMD2(0, 60), Self.meadow])
        for field in [dry, wet] { field.only(kind.shape) }
        let fires = [SIMD2<Float>(0, 9), SIMD2(9, 0), SIMD2(0, -9)].map { Self.meadow + $0 }
        let before = try dry.look(at: Self.meadow, fires: fires), after = try wet.look(at: Self.meadow, fires: fires)
        #expect(before.covered(0..<0.95) > 0.05)
        #expect(after.covered(0..<0.95) < 0.002, "\(after.covered(0..<0.95))")
        let (was, still) = (before.covered(1.8..<2.4), after.covered(1.8..<2.4))
        #expect(was > 0.01 && abs(still - was) < was * 0.02, "\(still) of \(was) beside it")
    }

    /// There can be three of them, and more than that once two people have each built
    /// their own. The ones you are near are the ones you can see into.
    @Test func nothingGrowsInAnyOfTheFires() throws {
        let field = try Field(springs: [Self.meadow + SIMD2(0, 60)]), aside: [SIMD2<Float>] = [SIMD2(0.2, 0), SIMD2(-1.6, 0.8), SIMD2(1.5, 1.2)]
        field.only(Shaders.bladeShape)
        let elsewhere = [SIMD2<Float>(0, 9), SIMD2(12, 0)]
        let before = try field.look(at: Self.meadow), after = try field.look(at: Self.meadow, fires: (elsewhere + aside).map { Self.meadow + $0 })
        for fire in aside {
            #expect(before.covered(0..<0.75, of: fire) > 0.01, "\(fire)")
            #expect(after.covered(0..<0.75, of: fire) < 0.002, "\(fire): \(after.covered(0..<0.75, of: fire))")
        }
    }

    /// Whatever can be walked through is cleared away before a fire is laid there, if
    /// only its leaves are in the way, and is where it was if the fire is put out.
    /// Nothing else can be in the way: a fire is never laid on it.
    @Test(arguments: [IslandThing.Kind.fern, .shrub, .shell, .rock]) func aFireIsLaidOnClearGround(_ kind: IslandThing.Kind) throws {
        let fire = SIMD2<Float>(32, 32), scale = kind == .rock ? 0.3 : 1, edge = FireKit.radius + 0.4 * scale
        let things = [edge, -1.9].map { IslandThing(kind: kind, x: 32 + $0, z: 32, turn: 0.4, scale: scale, variant: 0) }
        #expect(things[0].girth == 0)
        // On sand, where there is no grass to look for it in.
        let beach = try Field(things, high: 0.5)
        func covered(_ fires: [SIMD2<Float>]) throws -> [Double] {
            let seen = try beach.look(at: fire, fires: fires)
            return [Float(edge), -1.9].map { seen.covered(0..<0.55, of: SIMD2($0, 0)) }
        }
        let before = try covered([]), burning = try covered([fire]), out = try covered([])
        #expect(before[0] > 0.002 && before[1] > 0.002, "\(before): or there is nothing to clear")
        #expect(burning[0] == 0 && burning[1] == before[1], "\(burning), \(before) before")
        #expect(out == before, "\(out), \(before) before")
    }

    /// From across the island a plant is a picture of itself, and a fire is what they
    /// look for.
    @Test func aFireSeenFromFarOffHasNoShrubInIt() throws {
        let fire = SIMD2<Float>(32, 32)
        let beach = try Field([IslandThing(kind: .shrub, x: 32.3, z: 32, turn: 0, scale: 1.2, variant: 0),
                               IslandThing(kind: .tall, x: 33.4, z: 32, turn: 0, scale: 1.9, variant: 0)], high: 0.5)
        let before = try beach.look(.farOff, at: fire), after = try beach.look(.farOff, at: fire, fires: [fire])
        #expect(before.covered(0..<0.4) > 0.1)
        #expect(after.covered(0..<0.4) < 0.002, "\(after.covered(0..<0.4))")
        let tree = SIMD2<Float>(1.4, -1.5)
        #expect(after.covered(0..<0.3, of: tree) > 0.02 && after.covered(0..<0.3, of: tree) == before.covered(0..<0.3, of: tree), "a tree is not")
    }

    /// Nothing grows on the floor of a shelter, whichever way that is turned. Beside it, all of it.
    @Test(arguments: Growing.allCases) func nothingGrowsUnderARoof(_ kind: Growing) throws {
        let field = try Field()
        field.only(kind.shape)
        let before = try field.look(at: Self.meadow)
        for turn in [Float(0.5), 1.9] {
            let floor = Floor(middle: Self.meadow, side: SIMD2(cos(turn), -sin(turn)) * 0.95, deep: 0.6), after = try field.look(at: Self.meadow, floors: [floor])
            #expect(before.covered(-1 ..< -0.15, off: floor) > 0.05, "or there is nothing to clear")
            #expect(after.covered(-1 ..< -0.15, off: floor) < 0.01, "\(after.covered(-1 ..< -0.15, off: floor)) of it, turned by \(turn)")
            let (was, still) = (before.covered(0.9..<1.3, off: floor), after.covered(0.9..<1.3, off: floor))
            #expect(was > 0.02 && abs(still - was) < was * 0.02, "\(still) of \(was) beside it, turned by \(turn)")
        }
    }

    /// If there are more of them than anybody can build, those that they are near are the ones that they can see into.
    @Test func nothingGrowsUnderAnyOfTheRoofs() throws {
        let field = try Field(), aside: [SIMD2<Float>] = [SIMD2(-1.3, -1), SIMD2(1.2, 0.2), SIMD2(-0.9, 1.4)], elsewhere = [SIMD2<Float>(0, 9), SIMD2(12, 0), SIMD2(-30, 4)]
        field.only(Shaders.bladeShape)
        let floors = (elsewhere + aside).map { Floor(middle: Self.meadow + $0, side: SIMD2(0.5, 0.3), deep: 0.5) }
        let before = try field.look(at: Self.meadow), after = try field.look(at: Self.meadow, floors: floors)
        for spot in aside {
            #expect(before.covered(-1 ..< -0.15, off: floors[0], of: spot) > 0.01, "\(spot)")
            #expect(after.covered(-1 ..< -0.15, off: floors[0], of: spot) < 0.005, "\(spot): \(after.covered(-1 ..< -0.15, off: floors[0], of: spot))")
        }
    }

    /// Whatever can be walked through makes way for a shelter as it does for a fire, and is there again when that is gone.
    @Test(arguments: [IslandThing.Kind.fern, .shrub, .shell, .rock]) func aShelterIsBuiltOnClearGround(_ kind: IslandThing.Kind) throws {
        let scale = kind == .rock ? 0.3 : 1, edge = Shelter.half + 0.4 * scale, off = -Shelter.half - 0.95
        let things = [edge, off].map { IslandThing(kind: kind, x: 32 + $0, z: 31.4, turn: 0.4, scale: scale, variant: 0) }, beach = try Field(things, high: 0.5)
        let shelter = Shelter(id: UUID(), place: Shelter.Place(x: 32, z: 32, yaw: 0), logs: [])
        func covered(_ shelters: [Shelter]) throws -> [Double] {
            let seen = try beach.look(at: SIMD2(32, 32), shelters: shelters)
            return [Float(edge), Float(off)].map { seen.covered(0..<0.45, of: SIMD2($0, -0.6)) }
        }
        let before = try covered([]), built = try covered([shelter]), gone = try covered([])
        #expect(before[0] > 0.002 && before[1] > 0.002, "\(before): or there is nothing to clear")
        #expect(built[0] == 0 && built[1] == before[1], "\(built), \(before) before")
        #expect(gone == before, "\(gone), \(before) before")
    }

    // MARK: - Ground that somebody digs up

    /// Nothing grows where somebody has dug, nor when that is filled again. Beside it, all of it, and it goes on like that hole after hole.
    @Test(arguments: Growing.allCases) func nothingGrowsWhereSomebodyHasDug(_ kind: Growing) throws {
        let field = try Field(), aside = SIMD2<Float>(-1.2, -0.8)
        field.only(kind.shape)
        let before = try field.look(at: Self.meadow)
        #expect(before.covered(0..<0.5) > 0.03 && before.covered(0..<0.3, of: aside) > 0.1, "or there is nothing to clear")
        field.dig { $0.dig(SIMD2<Double>(Self.meadow), deep: 0.6) }
        let after = try field.look(at: Self.meadow)
        #expect(after.covered(0..<0.5) < 0.01, "\(after.covered(0..<0.5)) of it")
        let (was, still) = (before.covered(1.3..<2.2), after.covered(1.3..<2.2))
        #expect(was > 0.02 && abs(still - was) < was * 0.02, "\(still) of \(was) beside it")
        field.dig { $0.dig(SIMD2<Double>(Self.meadow + aside), deep: 0.4) }
        field.dig { $0.fill() }
        let filled = try field.look(at: Self.meadow)
        #expect(filled.covered(0..<0.5) < 0.01 && filled.covered(0..<0.3, of: aside) < 0.01, "\(filled.covered(0..<0.5)) and \(filled.covered(0..<0.3, of: aside)) of it")

        let another = try Field(earth: field.terrain.earth)
        another.only(kind.shape)
        let next = try another.look(at: Self.meadow)
        #expect(next.covered(0..<0.5) < 0.01 && next.covered(1.3..<2.2) > 0.02, "\(next.covered(0..<0.5)) of it on the next day")
    }

    /// Whatever can be walked through is dug up with the ground that it stands on, and does not come back.
    @Test(arguments: [IslandThing.Kind.fern, .shrub, .shell, .rock]) func aHoleIsDugOnClearGround(_ kind: IslandThing.Kind) throws {
        let scale = kind == .rock ? 0.3 : 1, places = [0.45, -1.9], things = places.map { IslandThing(kind: kind, x: 32 + $0, z: 31, turn: 0.4, scale: scale, variant: 0) }
        #expect(things[0].girth == 0)
        // On sand, where there is no grass to look for it in.
        let beach = try Field(things, high: 0.5)
        func covered(_ beach: Field) throws -> [Double] {
            let seen = try beach.look(at: SIMD2(32, 31))
            return places.map { seen.covered(0..<0.55, of: SIMD2(Float($0), 0)) }
        }
        let before = try covered(beach)
        beach.dig { $0.dig(SIMD2(32, 31), deep: 0.5) }
        let after = try covered(beach)
        #expect(before[0] > 0.002 && before[1] > 0.002, "\(before): or there is nothing to clear")
        #expect(after[0] == 0 && after[1] == before[1], "\(after), \(before) before")
        #expect(try covered(Field(things, high: 0.5, earth: beach.terrain.earth)) == after, "on the next day")
    }

    /// How bare the ground is at a spot is up to the four points round it, and those can be in the next square metre. So what stands right
    /// beside one that has been dug goes with it, to the west of it, to the north, and in the corner between.
    @Test func whatStandsAtTheEdgeOfAHoleGoesWithIt() throws {
        let places = [SIMD2(31.88, 31.6), SIMD2(32.6, 30.88), SIMD2(31.92, 30.92), SIMD2(31.6, 32.4)], beach = try Field(places.map { IslandThing(kind: .fern, x: $0.x, z: $0.y, turn: 0.4, scale: 0.5, variant: 0) }, high: 0.5)
        func covered() throws -> [Double] {
            let seen = try beach.look(at: SIMD2(32, 31))
            return places.map { seen.covered(0..<0.12, of: SIMD2<Float>($0 - SIMD2(32, 31))) }
        }
        let before = try covered()
        #expect(before.allSatisfy { $0 > 0.01 }, "\(before): or there is nothing to clear")
        beach.dig { ground in
            for j in 124...132 { for i in 128...136 { ground.earth[i, j] = -0.1 } }
        }
        #expect(beach.terrain.earth.isTorn(atX: places[2].x, z: places[2].y) && !beach.terrain.earth.isTorn(atX: places[3].x, z: places[3].y))
        let after = try covered()
        #expect(after[0] == 0 && after[1] == 0 && after[2] == 0, "\(after)")
        #expect(after[3] == before[3], "a step farther off it stays")
    }

    /// **What grows goes over as it makes way**, away from whoever is there, and it is gone before it has come to lie. It is never there in one
    /// picture and not in the next.
    @Test(arguments: [IslandThing.Kind.fern, .shrub], [false, true]) func whatGrowsGoesOver(_ kind: IslandThing.Kind, isForAFire: Bool) throws {
        let spot = SIMD2<Float>(32, 31), away = SIMD2<Float>(-1, 0), things = [IslandThing(kind: kind, x: 32, z: 31, turn: 0.4, scale: 1, variant: 0)]
        // On sand, where there is no grass to look for it in. Whoever is there stands far off to the right: see `look`.
        let beach = try Field(things, high: 0.5), before = try beach.look(at: spot)
        if !isForAFire { beach.dig { $0.dig(SIMD2<Double>(spot), deep: 0.5) } }
        let seen = [before] + (try (1...26).map { _ in try beach.look(at: spot, fires: isForAFire ? [spot] : [], after: 1.0 / 30) })
        let all = seen.map { $0.covered(0..<2.4) }, over = seen.map { $0.covered(0..<1.5, towards: away) - $0.covered(0..<1.5, towards: -away) }
        #expect(all[0] > 0.01, "or there is nothing to clear")
        #expect(all[1] > all[0] * 0.9, "\(all[1]) of \(all[0]) in the first picture")
        let most = zip(all, all.dropFirst()).map { $0 - $1 }.max() ?? 1
        #expect(most < all[0] * 0.25, "\(most) of \(all[0]) from one picture to the next")
        #expect(all[24...].allSatisfy { $0 == 0 }, "\(all[24...]) after eight tenths of a second")
        // Half way down. A fern is as flat as that anyway.
        if kind == .shrub { #expect(over[11] > over[0] + 0.03, "\(over[11]), \(over[0]) before") }
        guard !isForAFire else { return }
        // Whoever comes the next day has never seen it.
        let next = try Field(things, high: 0.5, earth: beach.terrain.earth).look(at: spot, after: 1.0 / 30)
        #expect(next.covered(0..<2.4) == 0)
    }

    /// And its model is lent to the next one then, which stands as straight as any.
    @Test func whateverGoesOverIsLentAgain() throws {
        let places = [31.0, 100], things = places.map { IslandThing(kind: .shrub, x: 32, z: $0, turn: 0.4, scale: 1, variant: 0) }, beach = try Field(things, high: 0.5)
        beach.walk(to: SIMD3(32, 2, 28))
        let model = try #require(beach.model(of: things[0]))
        beach.dig { $0.dig(SIMD2(32, 31), deep: 0.5) }
        beach.walk(to: SIMD3(32, 2, 28))
        #expect(beach.model(of: things[0]) == nil && model.parent == nil)
        beach.walk(to: SIMD3(32, 2, 97))
        #expect(beach.model(of: things[1]) === model)
        #expect(model.simdTransform == things[1].stance(on: beach.terrain))
    }

    /// Nor is it there in the picture of it that stands for it from across the island. A tree is, however near somebody digs.
    @Test func aHoleSeenFromFarOffHasNoShrubInIt() throws {
        let beach = try Field([IslandThing(kind: .shrub, x: 32.3, z: 31, turn: 0, scale: 1.2, variant: 0),
                               IslandThing(kind: .tall, x: 33.4, z: 31, turn: 0, scale: 1.9, variant: 0)], high: 0.5)
        let before = try beach.look(.farOff, at: SIMD2(32, 31))
        beach.dig { $0.dig(SIMD2(32, 31), deep: 1.4) }
        let after = try beach.look(.farOff, at: SIMD2(32, 31)), tree = SIMD2<Float>(1.4, -1.5)
        #expect(before.covered(0..<0.4) > 0.1)
        #expect(after.covered(0..<0.4) < 0.002, "\(after.covered(0..<0.4))")
        #expect(after.covered(0..<0.3, of: tree) > 0.02, "a tree is")
    }

    // MARK: - Trees that are cut down

    private static let trees = [SIMD2(32.0, 32.0), SIMD2(36, 32), SIMD2(32, 60)].map { IslandThing(kind: .tall, x: $0.x, z: $0.y, turn: 1, scale: 2, variant: 0) }
    /// Something to tell from a trunk.
    private static let notched: MeshPack.Mesh = {
        var mesh = MeshPack.Mesh()
        mesh.points = [SIMD3(0, 0, 0), SIMD3(0.1, 0, 0), SIMD3(0, 1, 0)]
        mesh.normals = Array(repeating: SIMD3(0, 0, 1), count: 3)
        (mesh.uvs, mesh.extras, mesh.indices) = (Array(repeating: .zero, count: 3), Array(repeating: .zero, count: 3), [0, 1, 2])
        return mesh
    }()
    private static func corners(_ node: SCNNode?) -> Int? { node?.childNodes.first?.geometry?.sources(for: .vertex).first?.vectorCount }

    /// **A notch stays with its tree**, however near they are, and however long they were away. The models
    /// are lent from one tree to the next, and the next one has none.
    @Test func aNotchStaysWithItsTree() throws {
        let field = try Field(Self.trees), (tree, beside, far) = (Self.trees[0], Self.trees[1], Self.trees[2])
        func see(from z: Float) -> SIMD3<Float> { SIMD3(32, 51.5, z) }
        field.walk(to: see(from: 30))
        let whole = try #require(Self.corners(field.model(of: tree)))
        #expect(whole > 100)
        field.greenery.wear([Self.notched], on: tree)
        #expect(Self.corners(field.model(of: tree)) == 3, "at once")
        #expect(Self.corners(field.model(of: beside)) == whole)
        // A little way off, where every other trunk is a plainer one; out of sight; and back.
        field.walk(to: see(from: 62))
        #expect(Self.corners(field.model(of: tree)) == 3)
        #expect(try #require(Self.corners(field.model(of: beside))) < whole)
        // Whose model is free now is lent to the third.
        field.walk(to: see(from: 100))
        #expect(field.model(of: tree) == nil && field.model(of: far) != nil)
        for z in stride(from: Float(100), through: 60, by: -10) {
            field.walk(to: see(from: z))
            #expect(try #require(Self.corners(field.model(of: far))) > 100, "from \(z)")
        }
        field.walk(to: see(from: 30))
        #expect(Self.corners(field.model(of: tree)) == 3)
        #expect(Self.corners(field.model(of: beside)) == whole)
        let paint = field.model(of: beside)?.childNodes.first?.geometry?.firstMaterial
        #expect(field.model(of: tree)?.childNodes.first?.geometry?.firstMaterial === paint, "it is painted like the others")
    }

    /// It trembles when it is struck, about its foot, and then stands as it stood.
    @Test func aTreeTrembles() throws {
        let field = try Field(Self.trees), tree = Self.trees[0]
        field.walk(to: SIMD3(32, 51.5, 30))
        let still = try #require(field.model(of: tree)).simdTransform
        field.greenery.lean(tree, simd_quatf(angle: 0.01, axis: SIMD3(1, 0, 0)))
        let leaning = try #require(field.model(of: tree)).simdTransform
        #expect(leaning.columns.3 == still.columns.3)
        // Its top is as far off as that, and to the side that the turn is to.
        let (top, was) = (leaning * SIMD4(0, 4, 0, 1), still * SIMD4(0, 4, 0, 1))
        #expect(abs(top.z - was.z - 0.08) < 0.001 && abs(top.x - was.x) < 0.001, "\(top - was)")
        field.greenery.lean(tree, simd_quatf(angle: 0, axis: SIMD3(1, 0, 0)))
        #expect(try #require(field.model(of: tree)).simdTransform == still)
        // Nobody has to be there.
        field.walk(to: SIMD3(32, 51.5, 400))
        field.greenery.lean(tree, simd_quatf(angle: 0.01, axis: SIMD3(1, 0, 0)))
    }

    /// **One that was felled is gone**: up close, and in the picture that they have of it from across the
    /// island. The one beside it is not.
    @Test func aTreeThatWasFelledIsGone() throws {
        let gone = IslandThing(kind: .tall, x: 32, z: 32, turn: 0, scale: 1.9, variant: 0), left = IslandThing(kind: .tall, x: 34, z: 32, turn: 0, scale: 1.9, variant: 0)
        let beach = try Field([gone, left], high: 0.5), spot = SIMD2<Float>(33, 32), before = try beach.look(.farOff, at: spot)
        beach.walk(to: SIMD3(32, 2, 30))
        #expect(beach.model(of: gone) != nil && beach.model(of: left) != nil)
        beach.greenery.take([gone])
        #expect(beach.model(of: gone) == nil && beach.model(of: left) != nil, "at once")
        beach.walk(to: SIMD3(32, 2, 26))
        #expect(beach.model(of: gone) == nil && beach.model(of: left) != nil)
        let after = try beach.look(.farOff, at: spot)
        for (tree, isThere) in [(SIMD2<Float>(-1, -1.5), false), (SIMD2(1, -1.5), true)] {
            let was = before.covered(0..<0.3, of: tree), still = after.covered(0..<0.3, of: tree)
            #expect(was > 0.02)
            #expect(still == (isThere ? was : 0), "\(still) of \(was) at \(tree)")
        }
    }
}
