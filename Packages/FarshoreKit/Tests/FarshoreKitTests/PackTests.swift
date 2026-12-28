import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Once for all of them: it is a hundred megabytes of pictures.
@MainActor private let island = Props(terrain: Ground.flat(), in: .module)
@MainActor private func props() throws -> Props { try #require(island) }

private func places(_ geometry: SCNGeometry?) throws -> [SIMD3<Float>] {
    let points = try #require(geometry?.sources(for: .vertex).first)
    return points.places
}

/// Where all of it is, from the foot of the world.
@MainActor private func whole(_ load: SCNNode?) throws -> [SIMD3<Float>] {
    let load = try #require(load)
    return try places(load.geometry).map { simd_make_float3(load.simdWorldTransform * SIMD4($0, 1)) }
}

/// Sticks in a bundle and stones in a sack, as they look.
@MainActor
struct PackKitTests {
    /// **There are no numbers, so what is seen has to be right**: with each stick there is one
    /// more in the bundle, and those that were there lie as they lay.
    @Test func oneMoreStickIsOneMoreInTheBundle() throws {
        let kit = PackKit(try props(), in: .module)
        #expect(kit.geometry(.wood, 0) == nil && kit.geometry(.stone, 0) == nil)
        // The sticks are the first thing it is made of, and the cords the second.
        func sticks(_ count: Int) throws -> [SIMD3<Float>] {
            let geometry = try #require(kit.geometry(.wood, count)), all = try places(geometry)
            #expect(geometry.elements.count == 2)
            let faces = geometry.elements[0], used = faces.data.withUnsafeBytes { raw in Set((0..<faces.primitiveCount * 3).map { raw.loadUnaligned(fromByteOffset: $0 * faces.bytesPerIndex, as: UInt32.self) }) }
            return all.enumerated().filter { used.contains(UInt32($0.offset)) }.map(\.element)
        }
        let one = try sticks(1)
        var before = one
        for count in 2...PackRules.most {
            let now = try sticks(count)
            #expect(now.count == one.count * count)
            #expect(Array(now.prefix(before.count)) == before)
            // The new one is somewhere else than all of them.
            let middle = now.suffix(one.count).reduce(.zero, +) / Float(one.count)
            for other in 0..<(count - 1) {
                let there = now[(other * one.count)..<((other + 1) * one.count)].reduce(.zero, +) / Float(one.count)
                #expect(simd_length(SIMD2(middle.x - there.x, middle.z - there.z)) > 0.025, "stick \(count) is in stick \(other + 1)")
            }
            before = now
        }
    }

    /// Each stone makes the sack hang rounder.
    @Test func oneMoreStoneIsMoreInTheSack() throws {
        let kit = PackKit(try props(), in: .module)
        var before: Float = 0
        for count in 1...PackRules.most {
            let points = try places(kit.geometry(.stone, count)).filter { $0.y < -0.03 }
            let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max), room = (high.x - low.x) * (high.z - low.z)
            #expect(room > before, "\(count) stones take up \(room), one less \(before)")
            before = room
        }
    }

    /// **Nothing is made while somebody is looking.** What the first of them was made of is what
    /// every other is made of. But it is a shape of its own with its own paint, because what is
    /// wet on the one is dry on the other.
    @Test(arguments: Supply.allCases) func aSecondOneCostsNothing(_ supply: Supply) throws {
        let one = PackKit(try props(), in: .module), other = PackKit(try props(), in: .module)
        for count in 1...PackRules.most {
            let a = try #require(one.geometry(supply, count)), b = try #require(other.geometry(supply, count))
            #expect(a !== b && a.sources(for: .vertex)[0] === b.sources(for: .vertex)[0])
            #expect(zip(a.materials, b.materials).allSatisfy { $0 !== $1 } && a.materials.count == a.elements.count)
        }
    }

    /// It is made to lie on a back, or on the ground.
    @Test(arguments: Supply.allCases, [1, 4, PackRules.most]) func itLiesAgainstWhatIsBehindIt(_ supply: Supply, _ count: Int) throws {
        let points = try places(PackKit(try props(), in: .module).geometry(supply, count)), back = points.map(\.z).max()!
        #expect(back < 0.025 && back > -0.02, "\(back)")
        #expect(points.map(\.z).min()! < -0.03)
        let long = points.map(\.y)
        #expect(supply == .wood ? long.max()! < PackKit.half + 0.05 && long.min()! > -PackKit.half - 0.05 : long.min()! > -PackKit.deep - 0.02)
    }
}

/// What somebody has on their back.
@MainActor
struct HarnessTests {
    private func someone(_ who: Person.Who) throws -> (person: Person, harness: Harness) {
        let person = try #require(Person(who, in: .module)), harness = try #require(Harness(try props(), on: person, in: .module))
        person.live(travelled: 0, seconds: 1.0 / 30, gaze: 0) { _ in 0 }
        return (person, harness)
    }

    /// Where something with a skin has every so many of its points, from their feet.
    private func posed(_ node: SCNNode, every: Int = 1) throws -> [SIMD3<Float>] {
        let skin = try #require(node.skinner), points = try places(skin.baseGeometry)
        let undone = try #require(skin.boneInverseBindTransforms).map { simd_float4x4($0.scnMatrix4Value) }, moves = zip(skin.bones, undone).map { $0.simdWorldTransform * $1 }
        func numbers<T>(_ source: SCNGeometrySource, as: T.Type, _ i: Int) -> [T] {
            source.data.withUnsafeBytes { raw in (0..<4).map { raw.loadUnaligned(fromByteOffset: source.dataOffset + i * source.dataStride + $0 * MemoryLayout<T>.size, as: T.self) } }
        }
        return stride(from: 0, to: points.count, by: every).map { i in
            let weights = numbers(skin.boneWeights, as: Float.self, i), which = numbers(skin.boneIndices, as: UInt16.self, i)
            let at = zip(weights, which).reduce(SIMD4<Float>.zero) { $0 + moves[Int($1.1)] * SIMD4(points[i], 1) * $1.0 }
            return SIMD3(at.x, at.y, at.z)
        }
    }

    private func body(_ person: Person) throws -> SCNNode {
        try #require(person.node.childNodes.first { $0.skinner != nil && $0.castsShadow })
    }

    /// Up to where the water was, the straps and the sack are as wet as the clothes they lie on, and
    /// they dry as fast.
    @Test func whatTheyCarryGetsWetWithThem() throws {
        let (person, harness) = try someone(.woman), sea = Ground.drawn(seaLevel: 50.9) { x, _ in x < 40 ? 50 : 60 }, player = PlayerNode()
        person.harness = harness
        player.wear(person)
        /// How high and how wet each of them is, clothes first.
        func looks() throws -> [SIMD2<Float>] {
            try (person.materials.filter { $0.name != Person.hair } + harness.cloth).map { material in
                let look = try #require(material.value(forKey: "personLook") as? NSValue).scnVector4Value
                return SIMD2(Float(look.y), Float(look.z))
            }
        }
        for (x, seconds, isWet) in [(32.0, 0.1, true), (50, 10, true), (50, 60, false)] {
            player.place(x: x, z: 32, on: sea)
            for _ in 0..<Int(seconds * 10) { player.step(input: .zero, heading: 0, dt: 0.1, terrain: sea) }
            let all = try looks()
            #expect(all.count == person.materials.count - 1 + 2 && all.allSatisfy { $0 == all[0] }, "\(all)")
            #expect((all[0].y > 0.5) == isWet, "\(all[0]) after \(seconds) s")
        }
    }

    /// The one from over the left shoulder down to the right hip, and the other the other way,
    /// so that the bundle and the sack are not in each other's way.
    @Test(arguments: Person.Who.allCases) func eachStrapGoesOverAShoulderToTheOtherHip(_ who: Person.Who) throws {
        let (person, harness) = try someone(who), tall = Float(person.tall)
        for (supply, side) in [(Supply.wood, Float(1)), (.stone, -1)] {
            let points = try posed(try #require(harness.straps[supply]))
            let top = try #require(points.max { $0.y < $1.y }), bottom = try #require(points.min { $0.y < $1.y })
            #expect(top.x * side > 0.04 && bottom.x * side < -0.08, "\(top), \(bottom)")
            #expect(top.y > tall * 0.76 && top.y < tall * 0.88 && bottom.y > tall * 0.44 && bottom.y < tall * 0.62, "\(top.y / tall), \(bottom.y / tall)")
        }
    }

    /// **It stays on them, whatever they do.** Never far from what it lies on, standing or on
    /// their knees.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4]) func aStrapGoesAlongWithThem(_ who: Person.Who, kneeling seconds: Double) throws {
        let (person, harness) = try someone(who)
        if seconds > 0 { person.perform(.gather) }
        for _ in 0..<Int(seconds * 30) { person.live(travelled: 0, seconds: 1.0 / 30, gaze: 0) { _ in 0 } }
        let skin = try posed(try body(person), every: 5)
        for supply in Supply.allCases {
            let gaps = try posed(try #require(harness.straps[supply]), every: 41).map { place in skin.map { simd_distance_squared($0, place) }.min()!.squareRoot() }
            #expect(gaps.max()! < 0.13, "the strap of the \(supply) is \(gaps.max()!) m off")
        }
    }

    /// The bundle and the sack are behind them, and neither is in their back.
    @Test(arguments: Person.Who.allCases) func whatTheyCarryIsOnTheirBack(_ who: Person.Who) throws {
        let (person, harness) = try someone(who)
        harness.show(Stock(wood: PackRules.most, stone: PackRules.most))
        let skin = try posed(try body(person), every: 3)
        for supply in Supply.allCases {
            let at = try whole(harness.loads[supply]), middle = at.reduce(.zero, +) / Float(at.count)
            let back = try #require(skin.filter { abs($0.x - middle.x) < 0.07 && abs($0.y - middle.y) < 0.07 }.map(\.z).min())
            #expect(middle.z < back - 0.02, "the \(supply) is at \(middle), their back at \(back)")
            #expect(middle.y > Float(person.tall) * 0.35 && middle.y < Float(person.tall) * 0.8)
        }
    }

    /// How far a spot is from the line between two others.
    private func gap(_ spot: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let way = b - a, part = min(max(simd_dot(spot - a, way) / simd_length_squared(way), 0), 1)
        return simd_distance(spot, a + way * part)
    }

    /// The axe is behind them as well, and not in their back. The end of its handle is a hand's
    /// breadth above the shoulder: any lower, and a hand could not get round it.
    @Test(arguments: Person.Who.allCases) func theAxeIsOnTheirBack(_ who: Person.Who) throws {
        let (person, harness) = try someone(who), tall = Float(person.tall)
        let skin = try posed(try body(person), every: 2), axe = try whole(harness.axe)
        let low = axe.map(\.y).min()!, high = axe.map(\.y).max()!, shoulder = person.bones[try #require(person.figure.bone("R UpperArm"))].simdWorldPosition
        #expect(high > shoulder.y + 0.18 && high < shoulder.y + 0.26 && low > tall * 0.46, "from \(low) to \(high), their shoulder at \(shoulder.y)")
        var off: [(high: Float, gap: Float)] = []
        for point in stride(from: 0, to: axe.count, by: 7).map({ axe[$0] }) {
            guard let back = skin.filter({ abs($0.x - point.x) < 0.025 && abs($0.y - point.y) < 0.025 }).map(\.z).min() else { continue }
            off.append((point.y, back - point.z))
        }
        #expect(off.map(\.gap).min()! > -0.004, "\(off.min { $0.gap < $1.gap }!) in their back")
        // Nor does it stand off from it, above or below.
        for part in [off.filter { $0.high > shoulder.y - 0.2 }, off.filter { $0.high < shoulder.y - 0.2 }] { #expect(part.map(\.gap).min()! < 0.03) }
    }

    /// **Their arm goes past it**, however they go along.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4, 4.5]) func theAxeIsNotInTheWayOfTheirArm(_ who: Person.Who, at speed: Double) throws {
        let (person, harness) = try someone(who), arm = try ["R UpperArm", "R Forearm", "R Hand", "R Finger2"].map { try #require(person.figure.bone($0)) }
        var least = Float.infinity
        // The lower part of it. Over the shoulder is where the hand comes for it.
        let axe = try places(harness.axe.geometry).enumerated().filter { $0.offset % 11 == 0 && $0.element.y > 0.25 }.map(\.element)
        for i in 0..<75 {
            person.live(travelled: speed / 30, seconds: 1.0 / 30, gaze: 0) { _ in 0 }
            guard i > 30 else { continue }
            let joints = arm.map { person.bones[$0].simdWorldPosition }, lies = harness.axe.simdWorldTransform
            for point in axe {
                let at = simd_make_float3(lies * SIMD4(point, 1))
                for (a, b) in zip(joints, joints.dropFirst()) { least = min(least, gap(at, a, b)) }
            }
        }
        #expect(least > 0.05, "\(least) m from the middle of their arm at \(speed) m/s")
    }

    /// **It is seen on whoever has one**, and hangs from the strap of the sack. That is there for the
    /// one as for the other.
    @Test func whoHasAnAxeIsSeenToHaveOne() throws {
        let (_, harness) = try someone(.woman)
        let strap = try #require(harness.straps[.stone]), sack = try #require(harness.loads[.stone])
        func seen() -> [Bool] { [harness.axe, harness.loop, strap, sack].map { !$0.isHidden } }
        #expect(seen() == [false, false, false, false])
        harness.show(.none, hasAxe: true)
        #expect(seen() == [true, true, true, false])
        harness.show(Stock(stone: 2), hasAxe: true)
        #expect(seen() == [true, true, true, true])
        harness.show(Stock(stone: 2), hasAxe: false)
        #expect(seen() == [false, false, true, true])
        harness.show(.none, hasAxe: false)
        #expect(seen() == [false, false, false, false])
    }

    /// The loop is round the handle and on the strap, or the axe would be held by nothing.
    @Test(arguments: Person.Who.allCases) func theAxeHangsFromTheStrap(_ who: Person.Who) throws {
        let (_, harness) = try someone(who), loop = try whole(harness.loop), strap = try posed(try #require(harness.straps[.stone]))
        let lies = harness.axe.simdWorldTransform, foot = simd_make_float3(lies.columns.3), top = simd_make_float3(lies * SIMD4(0, Axe.long, 0, 1))
        let middle = loop.reduce(.zero, +) / Float(loop.count)
        // Below the hand that takes it from there.
        #expect(gap(middle, foot, top) < 0.01 && simd_distance(middle, foot) > 0.14 && simd_distance(middle, foot) < Axe.long / 2, "\(middle)")
        let off = loop.map { spot in strap.map { simd_distance(spot, $0) }.min()! }.min()!
        #expect(off < 0.02, "it is \(off) m off the strap")
    }

    /// Nobody who carries nothing has an empty sack on them.
    @Test func nothingOfItIsSeenWithNothingInIt() throws {
        let (_, harness) = try someone(.woman)
        func isSeen(_ supply: Supply) throws -> Bool {
            let nodes = [try #require(harness.straps[supply]), try #require(harness.loads[supply])]
            #expect(nodes[0].isHidden == nodes[1].isHidden)
            return !nodes[0].isHidden
        }
        #expect(try !isSeen(.wood) && !isSeen(.stone))
        harness.show(Stock(wood: 2))
        #expect(try isSeen(.wood) && !isSeen(.stone))
        harness.show(Stock(stone: 1))
        #expect(try !isSeen(.wood) && isSeen(.stone))
        harness.show(.none)
        #expect(try !isSeen(.wood) && !isSeen(.stone))
    }

    /// Two phones can use the last of it before they hear of each other, and old stores can hold
    /// more than fits.
    @Test func itShowsWhatThereIsRoomFor() throws {
        let (_, harness) = try someone(.woman)
        harness.show(Stock(wood: -2, stone: 40))
        #expect(harness.shown == Stock(wood: 0, stone: PackRules.most))
    }
}

/// What somebody left where they went down.
@MainActor
struct HeapTests {
    private func heap() throws -> Heap { Heap(PackKit(try props(), in: .module)) }

    /// Beside each other, on the ground and not in it, on a slope as on the flat.
    @Test(arguments: [0.0, 0.4]) func itLiesWhereTheyFell(rising: Double) throws {
        let heap = try heap(), terrain = Ground.drawn { x, _ in 50 + x * rising }
        #expect(heap.isHidden)
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 5, stone: 4)), on: terrain)
        #expect(!heap.isHidden)
        for supply in Supply.allCases {
            let at = try whole(heap.loads[supply]), middle = at.reduce(.zero, +) / Float(at.count)
            #expect(simd_distance(SIMD2(middle.x, middle.z), SIMD2(20, 30)) < 0.5)
            let over = at.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
            #expect(over.min()! > -0.04 && over.min()! < 0.02 && over.max()! < 0.25, "\(over.min()!) to \(over.max()!) over it")
        }
    }

    /// **And so does the axe**, next to the sticks and in none of them. It is on its stone and on the end of its handle, whichever way the ground goes.
    @Test(arguments: [0.0, 0.4]) func theAxeLiesBesideThem(rising: Double) throws {
        let heap = try heap(), terrain = Ground.drawn { x, _ in 50 + x * rising }
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 8, stone: 8)), on: terrain)
        #expect(heap.axe.isHidden)
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 8, stone: 8)), hasAxe: true, on: terrain)
        #expect(!heap.axe.isHidden && !heap.isHidden)
        let at = try whole(heap.axe), over = at.map { Double($0.y) - terrain.height(atX: Double($0.x), z: Double($0.z)) }
        #expect(over.min()! > -0.012 && over.min()! < 0.003 && over.max()! < 0.12, "\(over.min()!) to \(over.max()!) over it")
        // Along it, from one end to the other.
        let foot = simd_make_float3(heap.axe.simdWorldTransform * SIMD4(0, 0, 0, 1)), top = simd_make_float3(heap.axe.simdWorldTransform * SIMD4(0, Axe.long, 0, 1))
        for (end, name) in [(foot, "handle"), (top, "stone")] {
            let near = zip(at, over).filter { simd_distance($0.0, end) < 0.14 }.map(\.1)
            #expect(near.min()! < 0.004, "its \(name) is \(near.min()!) m over the ground")
        }
        let middle = at.reduce(.zero, +) / Float(at.count)
        #expect(simd_distance(SIMD2(middle.x, middle.z), SIMD2(20, 30)) < 0.4)
        let others = try whole(heap.loads[.wood]) + whole(heap.loads[.stone])
        var least = Float.infinity
        for point in at { for other in others { least = min(least, simd_distance(point, other)) } }
        #expect(least > 0.015, "it is \(least) m from the rest")
        heap.show(nil, on: terrain)
        #expect(heap.isHidden && heap.axe.isHidden)
    }

    /// Whoever drowns leaves it on the sea, where it can be got at.
    @Test func onTheSeaItIsOnTheSea() throws {
        let heap = try heap(), terrain = Ground.drawn(seaLevel: 12) { _, _ in 8 }
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 5)), on: terrain)
        let bundle = try #require(heap.loads[.wood])
        #expect(abs(bundle.simdWorldPosition.y - 12) < 0.05)
    }

    @Test func thereIsNothingInItThatTheyDidNotHave() throws {
        let heap = try heap(), terrain = Ground.flat()
        heap.show(Dropped(x: 20, z: 30, stock: Stock(stone: 2)), on: terrain)
        #expect(heap.loads[.wood]?.isHidden == true && heap.loads[.stone]?.isHidden == false)
        heap.show(Dropped(x: 25, z: 30, stock: Stock(wood: 2)), on: terrain)
        #expect(heap.loads[.wood]?.isHidden == false && heap.loads[.stone]?.isHidden == true)
    }

    /// They have it again, and then it is left there once more.
    @Test func itIsThereForAsLongAsItLiesThere() throws {
        let heap = try heap(), terrain = Ground.flat(), things = Dropped(x: 20, z: 30, stock: Stock(wood: 5, stone: 4))
        for _ in 0..<2 {
            heap.show(things, on: terrain)
            #expect(!heap.isHidden)
            heap.show(nil, on: terrain)
            #expect(heap.isHidden)
        }
    }
}
