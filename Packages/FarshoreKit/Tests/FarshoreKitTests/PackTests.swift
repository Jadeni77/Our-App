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

/// Sticks in a bundle, and stones, meat and roots in a sack, as they look.
@MainActor
struct PackKitTests {
    /// **There are no numbers, so what is seen has to be right**: with each stick there is one
    /// more in the bundle, and those that were there lie as they lay.
    @Test func oneMoreStickIsOneMoreInTheBundle() throws {
        let kit = PackKit(try props(), in: .module)
        #expect(kit.geometry(.bundle, 0) == nil && kit.geometry(.sack, 0) == nil)
        // The sticks are the first thing it is made of, and the cords the second.
        func sticks(_ count: Int) throws -> [SIMD3<Float>] {
            let geometry = try #require(kit.geometry(.bundle, count)), all = try places(geometry)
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

    /// Each stone makes the sack hang rounder, and so does each piece of meat, each fish and each root. **With all of them in it it is no wider than their back.**
    @Test func oneMoreStoneIsMoreInTheSack() throws {
        let kit = PackKit(try props(), in: .module)
        var before: Float = 0
        for count in 1...PackKit.Load.sack.most {
            let points = try places(kit.geometry(.sack, count)).filter { $0.y < -0.03 }
            let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max), room = (high.x - low.x) * (high.z - low.z)
            #expect(room > before, "\(count) stones take up \(room), one less \(before)")
            before = room
            #expect(high.x - low.x < 0.35, "\(count) of them are \(high.x - low.x) m wide")
        }
        #expect(kit.geometry(.sack, 40) === kit.geometry(.sack, PackKit.Load.sack.most))
    }

    /// What goes where, and how much of it that can be.
    @Test func sticksGoIntoTheBundleAndTheRestIntoTheSack() {
        let all = Stock(wood: 3, stone: 2, meat: 4, fish: 6, root: 5)
        #expect(PackKit.Load.bundle.count(in: all) == 3 && PackKit.Load.sack.count(in: all) == 17)
        #expect(PackKit.Load.bundle.most == PackRules.most && PackKit.Load.sack.most == 4 * PackRules.most)
    }

    /// **Nothing is made while somebody is looking.** What the first of them was made of is what
    /// every other is made of. But it is a shape of its own with its own paint, because what is
    /// wet on the one is dry on the other.
    @Test(arguments: PackKit.Load.allCases) func aSecondOneCostsNothing(_ load: PackKit.Load) throws {
        let one = PackKit(try props(), in: .module), other = PackKit(try props(), in: .module)
        for count in 1...load.most {
            let a = try #require(one.geometry(load, count)), b = try #require(other.geometry(load, count))
            #expect(a !== b && a.sources(for: .vertex)[0] === b.sources(for: .vertex)[0])
            #expect(zip(a.materials, b.materials).allSatisfy { $0 !== $1 } && a.materials.count == a.elements.count)
        }
    }

    /// It is made to lie on a back, or on the ground.
    @Test(arguments: PackKit.Load.allCases, [1, 4, 8, 16, 24, 32]) func itLiesAgainstWhatIsBehindIt(_ load: PackKit.Load, _ count: Int) throws {
        let points = try places(PackKit(try props(), in: .module).geometry(load, count)), back = points.map(\.z).max()!
        #expect(back < 0.025 && back > -0.02, "\(back)")
        #expect(points.map(\.z).min()! < -0.03)
        let long = points.map(\.y)
        #expect(load == .bundle ? long.max()! < PackKit.half + 0.05 && long.min()! > -PackKit.half - 0.05 : long.min()! > -PackKit.deep - 0.02)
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
        // Asked for once: the skin makes them anew each time, all of them.
        let shares = skin.boneWeights, bones = skin.boneIndices
        let undone = try #require(skin.boneInverseBindTransforms).map { simd_float4x4($0.scnMatrix4Value) }, moves = zip(skin.bones, undone).map { $0.simdWorldTransform * $1 }
        func numbers<T>(_ source: SCNGeometrySource, as: T.Type, _ i: Int) -> [T] {
            source.data.withUnsafeBytes { raw in (0..<4).map { raw.loadUnaligned(fromByteOffset: source.dataOffset + i * source.dataStride + $0 * MemoryLayout<T>.size, as: T.self) } }
        }
        return stride(from: 0, to: points.count, by: every).map { i in
            let weights = numbers(shares, as: Float.self, i), which = numbers(bones, as: UInt16.self, i)
            let at = zip(weights, which).reduce(SIMD4<Float>.zero) { $0 + moves[Int($1.1)] * SIMD4(points[i], 1) * $1.0 }
            return SIMD3(at.x, at.y, at.z)
        }
    }

    private func body(_ person: Person) throws -> SCNNode {
        try #require(person.node.childNodes.first { $0.skinner != nil && $0.castsShadow })
    }

    /// The stone that they bring for it is the one that is in it afterwards.
    @Test(arguments: Tool.allCases) func theStoneTheyBringIsTheOneThatGoesIn(tool: Tool) throws {
        let harness = try someone(.woman).harness
        harness.making = (tool, 1)
        let stone = try #require(harness.chip(of: tool)), whole = try #require(harness.node(of: tool).geometry), (one, other) = (try places(stone), try places(whole))
        #expect(whole.elements.count == 2 && stone.elements.map(\.data) == whole.elements.suffix(1).map(\.data))
        #expect(one == other)
    }

    /// Whoever goes to bed wet is dry when they get up: it is a whole night for their clothes as well.
    @Test func theyDryInTheirSleep() throws {
        let (person, _) = try someone(.woman), sea = Ground.drawn(seaLevel: 50.9) { x, _ in x < 40 ? 50 : 60 }, player = PlayerNode()
        player.wear(person)
        func wet() throws -> Float { try #require(person.materials.first { $0.name != Person.hair }?.value(forKey: "personLook") as? NSValue).scnVector4Value.z }
        player.place(x: 32, z: 32, on: sea)
        for _ in 0..<3 { player.step(input: .zero, heading: 0, dt: 0.1, terrain: sea) }
        #expect(try wet() > 0.9)
        player.lie(at: SIMD2(50, 32), facing: 0, on: sea)
        for _ in 0..<20 { player.step(input: .zero, heading: 0, dt: 0.1, spent: 4, terrain: sea) }
        #expect(try wet() == 0)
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
        for (load, side) in [(PackKit.Load.bundle, Float(1)), (.sack, -1)] {
            let points = try posed(try #require(harness.straps[load]))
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
        for load in PackKit.Load.allCases {
            let gaps = try posed(try #require(harness.straps[load]), every: 41).map { place in skin.map { simd_distance_squared($0, place) }.min()!.squareRoot() }
            #expect(gaps.max()! < 0.13, "the strap of the \(load) is \(gaps.max()!) m off")
        }
    }

    /// The bundle and the sack are behind them, and neither is in their back.
    @Test(arguments: Person.Who.allCases, [0, PackRules.most]) func whatTheyCarryIsOnTheirBack(_ who: Person.Who, meat: Int) throws {
        let (person, harness) = try someone(who)
        harness.show(Stock(wood: PackRules.most, stone: PackRules.most, meat: meat, root: meat))
        let skin = try posed(try body(person), every: 3)
        for load in PackKit.Load.allCases {
            let at = try whole(harness.loads[load]), middle = at.reduce(.zero, +) / Float(at.count)
            let back = try #require(skin.filter { abs($0.x - middle.x) < 0.07 && abs($0.y - middle.y) < 0.07 }.map(\.z).min())
            #expect(middle.z < back - 0.02, "the \(load) is at \(middle), their back at \(back)")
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
        let strap = try #require(harness.straps[.sack]), sack = try #require(harness.loads[.sack])
        func seen() -> [Bool] { [harness.axe, harness.loop, strap, sack].map { !$0.isHidden } }
        #expect(seen() == [false, false, false, false])
        harness.show(.none, tools: [.axe])
        #expect(seen() == [true, true, true, false])
        harness.show(Stock(stone: 2), tools: [.axe])
        #expect(seen() == [true, true, true, true])
        // It holds everything else as well, which needs no loop.
        for tool in [Tool.spear, .spade, .rod] {
            harness.show(.none, tools: [tool])
            #expect(seen() == [false, false, true, false])
        }
        harness.show(Stock(stone: 2), tools: [])
        #expect(seen() == [false, false, true, true])
        harness.show(.none, tools: [])
        #expect(seen() == [false, false, false, false])
    }

    /// Where every so many of the points of something are.
    private func some(_ node: SCNNode, every: Int) throws -> [SIMD3<Float>] {
        let at = try places(node.geometry), lies = node.simdWorldTransform
        return stride(from: 0, to: at.count, by: every).map { simd_make_float3(lies * SIMD4(at[$0], 1)) }
    }

    /// **The spear lies on whatever is under it**, their back or as many sticks as there are, and is in none of it. A hand can get
    /// round it over their shoulder, and its lower end is well above the ground.
    @Test(arguments: Person.Who.allCases, [0, 1, PackRules.most]) func theSpearIsOnWhatIsThere(_ who: Person.Who, _ wood: Int) throws {
        let (person, harness) = try someone(who)
        harness.show(Stock(wood: wood), tools: [.axe, .spear])
        let lies = harness.spear.simdWorldTransform, foot = simd_make_float3(lies.columns.3), along = simd_make_float3(lies.columns.1)
        let shoulder = person.bones[try #require(person.figure.bone("R UpperArm"))].simdWorldPosition, grip = foot + along * Harness.taken
        let up = grip.y - shoulder.y, tall = Float(person.tall)
        #expect(up > 0.12 && up < 0.26, "\(up) m above their shoulder")
        #expect(grip.x > shoulder.x && grip.x < 0, "\(grip), their shoulder at \(shoulder)")
        #expect(foot.y > tall * 0.3 && along.y > 0.9, "from \(foot) that way: \(along)")
        // What there is right under it, and how far off that it is.
        let under = try posed(try body(person)) + (wood > 0 ? try some(try #require(harness.loads[.bundle]), every: 1) : [])
        let gaps = under.map { gap($0, foot, foot + along * Spear.long) - Spear.thick / 2 }.sorted()
        #expect(gaps[0] > -0.002 && gaps[0] < 0.015, "\(gaps[0]) m off")
    }

    /// Nor is it in the axe, which hangs beside it.
    @Test(arguments: Person.Who.allCases, [0, 1, 4, PackRules.most]) func theSpearIsBesideTheAxe(_ who: Person.Who, _ wood: Int) throws {
        let (_, harness) = try someone(who)
        harness.show(Stock(wood: wood), tools: [.axe, .spear])
        let lies = harness.spear.simdWorldTransform, foot = simd_make_float3(lies.columns.3), top = simd_make_float3(lies * SIMD4(0, Spear.long, 0, 1))
        for (node, name) in [(harness.axe, "axe"), (harness.loop, "loop")] {
            let least = try some(node, every: 3).map { gap($0, foot, top) }.min()! - Spear.thick / 2
            #expect(least > 0.002, "\(least) m from the \(name)")
        }
    }

    /// How near the middle of an arm, the middle of a leg and the skin of their head come to that, as they go along and look about.
    /// - Parameter spots: where it is then, as it lies there. The first and the last of them are its ends.
    private func room(for person: Person, at speed: Double, _ spots: (simd_float4x4) -> [SIMD3<Float>], of node: () -> SCNNode) throws -> (arm: Float, leg: Float, head: Float) {
        var limbs: [[Int]] = []
        for side in ["R", "L"] {
            for names in [["UpperArm", "Forearm", "Hand", "Finger2"], ["Thigh", "Calf", "Foot"]] { limbs.append(try names.map { try #require(person.figure.bone("\(side) \($0)")) }) }
        }
        // What moves with their head, as that has it.
        let figure = person.figure, head = try #require(figure.bone("Head"))
        let skull = figure.points.indices.filter { i in (0..<4).contains { figure.holds[i][$0] == UInt16(head) && figure.weights[i][$0] > 0.6 } }.map { simd_make_float3(figure.unposed[head] * SIMD4(figure.points[$0], 1)) }
        #expect(skull.count > 500)
        var least = (arm: Float.infinity, leg: Float.infinity, head: Float.infinity)
        for i in 0..<75 {
            person.live(travelled: speed / 30, seconds: 1.0 / 30, gaze: sin(Double(i) / 12) * 1.2) { _ in 0 }
            guard i > 30 else { continue }
            let spots = spots(node().simdWorldTransform)
            for (n, limb) in limbs.enumerated() {
                let joints = limb.map { person.bones[$0].simdWorldPosition }
                let near = zip(joints, joints.dropFirst()).flatMap { a, b in spots.map { gap($0, a, b) } }.min()!
                if n % 2 == 0 { least.arm = min(least.arm, near) } else { least.leg = min(least.leg, near) }
            }
            if i % 5 == 0 {
                let back = person.bones[head].simdWorldTransform.inverse, there = spots.map { simd_make_float3(back * SIMD4($0, 1)) }
                least.head = min(least.head, skull.map { point in zip(there, there.dropFirst()).map { gap(point, $0, $1) }.min()! }.min()!)
            }
        }
        return least
    }

    /// **It is in nobody's way**: not in that of their arms or their legs, however they go along, and not in that of their head, wherever they look.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4, LocomotionRules.walkSpeed]) func theSpearIsInNobodysWay(_ who: Person.Who, at speed: Double) throws {
        let (person, harness) = try someone(who)
        for wood in [0, PackRules.most] {
            harness.show(Stock(wood: wood), tools: [.axe, .spear])
            let least = try room(for: person, at: speed) { lies in stride(from: Float(0), through: Spear.long, by: 0.06).map { simd_make_float3(lies * SIMD4(0, $0, 0, 1)) } } of: { harness.spear }
            #expect(least.arm - Spear.thick / 2 > 0.05, "\(least.arm) m from the middle of an arm, with \(wood) sticks")
            #expect(least.leg - Spear.thick / 2 > 0.065, "\(least.leg) m from the middle of a leg, with \(wood) sticks")
            #expect(least.head - Spear.thick / 2 > 0.01, "\(least.head) m from their head, with \(wood) sticks")
        }
    }

    /// It is seen on whoever has one, and does not jump when they put a stick to the others: it is over there a moment later.
    @Test(arguments: [Tool.spear, .spade, .rod]) func oneMoreStickLiftsIt(_ tool: Tool) throws {
        let (person, harness) = try someone(.man), node = harness.node(of: tool)
        person.harness = harness
        #expect(node.isHidden)
        harness.show(Stock(wood: 2), tools: [tool])
        #expect(!node.isHidden && harness.axe.isHidden)
        func at() -> SIMD3<Float> { simd_make_float3(node.simdTransform * SIMD4(0, Harness.taken, 0, 1)) }
        // Whoever has just been seen for the first time has it where it belongs.
        let low = at()
        person.live(travelled: 0, seconds: 1.0 / 30, gaze: 0) { _ in 0 }
        #expect(at() == low)
        harness.show(Stock(wood: PackRules.most), tools: [tool])
        var way = [low]
        for _ in 0..<60 {
            person.live(travelled: 0, seconds: 1.0 / 30, gaze: 0) { _ in 0 }
            way.append(at())
        }
        let steps = zip(way, way.dropFirst()).map { simd_distance($0, $1) }
        #expect(steps.max()! < 0.02 && steps.reduce(0, +) > 0.03, "\(steps.max()!) m in one picture, \(steps.reduce(0, +)) m in all")
        #expect(steps.suffix(20).allSatisfy { $0 == 0 })
        harness.show(.none, tools: [])
        #expect(node.isHidden)
    }

    // MARK: - The rod

    /// **The rod lies over everything else that they have on their back**, and is in none of it, nor is its float. By itself it lies on their back. A hand gets round it over their
    /// shoulder, as with the spear, and its lower end is well above the ground.
    @Test(arguments: Person.Who.allCases, [0, 1, 4, PackRules.most]) func theRodIsOnWhatIsThere(_ who: Person.Who, _ many: Int) throws {
        let own: [(stone: Int, tools: Set<Tool>)] = [(0, [Tool.rod]), (PackRules.most, [Tool.axe, Tool.rod]), (PackRules.most, Set(Tool.allCases))]
        for (stone, tools) in own {
            let (person, harness) = try someone(who)
            harness.show(Stock(wood: many, stone: stone, meat: stone), tools: tools)
            let lies = harness.rod.simdWorldTransform, foot = simd_make_float3(lies.columns.3), along = simd_make_float3(lies.columns.1)
            let shoulder = person.bones[try #require(person.figure.bone("R UpperArm"))].simdWorldPosition, grip = foot + along * Harness.taken
            #expect(grip.y > shoulder.y + 0.12 && grip.y < shoulder.y + 0.26 && grip.x > shoulder.x && grip.x < 0, "\(grip), and their shoulder is at \(shoulder)")
            #expect(foot.y > Float(person.tall) * 0.3 && along.y > 0.9, "from \(foot) that way: \(along)")
            // What is under it, and what is beside it.
            let on = try posed(try body(person)) + posed(try #require(harness.straps[.sack]))
            func all(of load: PackKit.Load) throws -> [SIMD3<Float>] { try harness.loads[load].flatMap { $0.isHidden ? nil : try some($0, every: 1) } ?? [] }
            let sticks = try all(of: .bundle), sack = try all(of: .sack), others = try [harness.axe, harness.loop, harness.spear, harness.spade].filter { !$0.isHidden }.flatMap { try some($0, every: 1) }
            let gaps = [on, sticks, others, sack].map { all in all.map { gap($0, foot, foot + along * Rod.long) }.min().map { $0 - Rod.thick / 2 } ?? .infinity }
            #expect(gaps[..<3].min()! > -0.001 && gaps[..<3].min()! < 0.02 && gaps[3] > -0.02, "\(tools.count) tools: \(gaps) m off them, the sticks, what else is there and the sack")
            let float = Rod.parts[1].points.enumerated().filter { $0.offset % 5 == 0 }.map { simd_make_float3(lies * SIMD4($0.element, 1)) }
            let off = (on + sticks + others).map { spot in float.map { simd_distance_squared($0, spot) }.min()! }.min()!.squareRoot()
            #expect(off > 0.004, "\(tools.count) tools: the float is \(off) m off what is there")
        }
    }

    /// **It is in nobody's way**, neither in that of their arms and legs nor in that of their head, wherever they look.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4, LocomotionRules.walkSpeed]) func theRodIsInNobodysWay(_ who: Person.Who, at speed: Double) throws {
        let own: [(wood: Int, tools: Set<Tool>)] = [(0, [Tool.rod]), (0, Set(Tool.allCases)), (PackRules.most, [Tool.rod])]
        for (wood, tools) in own {
            let (person, harness) = try someone(who)
            harness.show(Stock(wood: wood), tools: tools)
            let least = try room(for: person, at: speed) { lies in stride(from: Float(0), through: Rod.long, by: 0.05).map { simd_make_float3(lies * SIMD4(0, $0, 0, 1)) } } of: { harness.rod }
            #expect(least.arm - Rod.thick / 2 > 0.05, "\(least.arm) m from the middle of an arm, with \(wood) sticks and \(tools.count) tools")
            #expect(least.leg - Rod.thick / 2 > 0.065, "\(least.leg) m from the middle of a leg, with \(wood) sticks and \(tools.count) tools")
            #expect(least.head - Rod.thick / 2 > 0.01, "\(least.head) m from their head, with \(wood) sticks and \(tools.count) tools")
        }
    }

    /// Whoever has made a spear or a spade has it under the rod, and that makes room for it: it does not jump either.
    @Test(arguments: [Tool.spear, .spade]) func theRodMakesRoomForTheOthers(_ tool: Tool) throws {
        let (person, harness) = try someone(.woman)
        person.harness = harness
        harness.show(.none, tools: [.rod])
        var was = harness.rod.simdTransform, steps: [Float] = []
        func moved() -> Float {
            let now = harness.rod.simdTransform
            defer { was = now }
            return [Float(0), Harness.taken, Rod.long].map { simd_distance(now * SIMD4(0, $0, 0, 1), was * SIMD4(0, $0, 0, 1)) }.max()!
        }
        harness.show(.none, tools: [.rod, tool])
        for _ in 0..<60 {
            person.live(travelled: 0, seconds: 1.0 / 30, gaze: 0) { _ in 0 }
            steps.append(moved())
        }
        #expect(steps.max()! < 0.03 && steps.reduce(0, +) > 0.03 && steps.suffix(20).allSatisfy { $0 == 0 }, "\(steps.max()!) m in one picture, \(steps.reduce(0, +)) m in all")
        // And back again, as if it had never been there.
        let (_, other) = try someone(.woman)
        other.show(.none, tools: [.rod, tool])
        #expect(simd_distance(other.rod.simdTransform.columns.3, was.columns.3) < 0.001)
    }

    // MARK: - The spade

    /// Where the spade is as they stand there: the end of it, which way it goes, and every third corner of it.
    private func spade(_ harness: Harness) throws -> (foot: SIMD3<Float>, along: SIMD3<Float>, face: SIMD3<Float>, points: [SIMD3<Float>]) {
        let lies = harness.spade.simdWorldTransform
        return (simd_make_float3(lies.columns.3), simd_make_float3(lies.columns.1), simd_make_float3(lies.columns.0), try some(harness.spade, every: 3))
    }

    /// **The spade lies on whatever is under it**, with its stone up behind their left shoulder and the end of it at their right hip: a hand
    /// gets round it there from below. It is in nothing that they have on, however much that is, and only presses against the cloth of a full sack.
    @Test(arguments: Person.Who.allCases, [0, 1, 4, PackRules.most]) func theSpadeIsOnWhatIsThere(_ who: Person.Who, _ many: Int) throws {
        let (person, harness) = try someone(who)
        for (wood, stone, tools) in [(many, 0, [.axe, .spade]), (many, PackRules.most, Set(Tool.allCases))] as [(Int, Int, Set<Tool>)] {
            harness.show(Stock(wood: wood, stone: stone, meat: stone), tools: tools)
            let (foot, along, face, points) = try spade(harness), shoulder = person.bones[try #require(person.figure.bone("R UpperArm"))].simdWorldPosition, left = person.bones[try #require(person.figure.bone("L UpperArm"))].simdWorldPosition
            let grip = foot + along * Harness.low, arm = simd_length(person.figure.bones[try #require(person.figure.bone("R Forearm"))].offset) + simd_length(person.figure.bones[try #require(person.figure.bone("R Hand"))].offset)
            // Their palm is farther out than their wrist.
            #expect(grip.x < -0.03 && grip.x > shoulder.x && grip.y < shoulder.y - 0.35 && simd_distance(grip, shoulder) < arm + 0.07, "\(grip), and their shoulder is at \(shoulder)")
            let stone = foot + along * Spade.head
            #expect(stone.x > 0.10 && stone.x < left.x + 0.12 && stone.y > left.y + 0.2 && face.z < -0.9, "\(stone), and their left shoulder is at \(left). It faces \(face)")
            // What is under it, and what is beside it.
            let on = try posed(try body(person)) + posed(try #require(harness.straps[.sack]))
            func all(of load: PackKit.Load) throws -> [SIMD3<Float>] { try harness.loads[load].flatMap { $0.isHidden ? nil : try some($0, every: 1) } ?? [] }
            let sticks = try all(of: .bundle), sack = try all(of: .sack), others = try [harness.axe, harness.loop, harness.spear].filter { !$0.isHidden }.flatMap { try some($0, every: 1) }
            let gaps = [on, sticks, others, sack].map { all in all.map { gap($0, foot, foot + along * Spade.head) }.min().map { $0 - Spade.thick / 2 } ?? .infinity }
            #expect(gaps[..<3].min()! > -0.001 && gaps[3] > -0.02, "\(who), \(wood) sticks: \(gaps) m off them, the sticks, what else is there and the sack")
            // Without a spear there is room for one under it.
            #expect(gaps[..<3].min()! < (tools.contains(.spear) ? 0.02 : 0.04), "\(who), \(wood) sticks: \(gaps) m off them, the sticks, what else is there and the sack")
            let off = points.map { point in on.map { simd_distance_squared($0, point) }.min()! }.min()!.squareRoot()
            #expect(off > 0.004, "\(who): some of it is \(off) m off them")
        }
    }

    /// **It is in nobody's way**, neither in that of their arms and legs nor in that of their head, wherever they look.
    @Test(arguments: Person.Who.allCases, [0.0, 1.4, LocomotionRules.walkSpeed]) func theSpadeIsInNobodysWay(_ who: Person.Who, at speed: Double) throws {
        for wood in [0, PackRules.most] {
            let (person, harness) = try someone(who)
            harness.show(Stock(wood: wood), tools: Set(Tool.allCases))
            let least = try room(for: person, at: speed) { lies in stride(from: Float(0), through: Spade.long, by: 0.05).map { simd_make_float3(lies * SIMD4(0, $0, 0, 1)) } + [-1, 1].map { simd_make_float3(lies * SIMD4(0, Spade.long - 0.1, $0 * Spade.wide / 2, 1)) } } of: { harness.spade }
            #expect(least.arm - Spade.thick / 2 > 0.05, "\(least.arm) m from the middle of an arm, with \(wood) sticks")
            #expect(least.leg - Spade.thick / 2 > 0.065, "\(least.leg) m from the middle of a leg, with \(wood) sticks")
            #expect(least.head - Spade.thick / 2 > 0.01, "\(least.head) m from their head, with \(wood) sticks")
        }
    }

    /// The loop is round the handle and on the strap, or the axe would be held by nothing.
    @Test(arguments: Person.Who.allCases) func theAxeHangsFromTheStrap(_ who: Person.Who) throws {
        let (_, harness) = try someone(who), loop = try whole(harness.loop), strap = try posed(try #require(harness.straps[.sack]))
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
        func isSeen(_ load: PackKit.Load) throws -> Bool {
            let nodes = [try #require(harness.straps[load]), try #require(harness.loads[load])]
            #expect(nodes[0].isHidden == nodes[1].isHidden)
            return !nodes[0].isHidden
        }
        #expect(try !isSeen(.bundle) && !isSeen(.sack))
        harness.show(Stock(wood: 2))
        #expect(try isSeen(.bundle) && !isSeen(.sack))
        for one in [Stock(stone: 1), Stock(meat: 1)] {
            harness.show(one)
            #expect(try !isSeen(.bundle) && isSeen(.sack))
            harness.show(.none)
            #expect(try !isSeen(.bundle) && !isSeen(.sack))
        }
    }

    /// A piece of meat, a fish or a root instead of a stone is as much in the sack, and one more of any of them is more.
    @Test func whatIsInTheSackIsSeenOnIt() throws {
        let (_, harness) = try someone(.woman)
        func shape(_ stock: Stock) -> SCNGeometry? {
            harness.show(stock)
            return harness.loads[.sack]?.geometry
        }
        let two = shape(Stock(stone: 2)), three = shape(Stock(stone: 2, meat: 1))
        #expect(two !== three && three === shape(Stock(meat: 3)) && three === shape(Stock(stone: 1, fish: 2)) && two === shape(Stock(stone: 1, meat: 1)) && three === shape(Stock(stone: 1, meat: 1, root: 1)))
    }

    /// Two phones can use the last of it before they hear of each other, and old stores can hold
    /// more than fits.
    @Test func itShowsWhatThereIsRoomFor() throws {
        let (_, harness) = try someone(.woman)
        harness.show(Stock(wood: -2, stone: 40, meat: 9))
        #expect(harness.shown == Stock(wood: 0, stone: PackRules.most, meat: PackRules.most))
    }
}

/// What somebody left where they went down.
@MainActor
struct HeapTests {
    private func heap(on terrain: Terrain) throws -> Heap { Heap(PackKit(try props(), in: .module), on: terrain) }

    /// Beside each other, on the ground and not in it, on a slope as on the flat.
    @Test(arguments: [0.0, 0.4]) func itLiesWhereTheyFell(rising: Double) throws {
        let terrain = Ground.drawn { x, _ in 50 + x * rising }, heap = try heap(on: terrain)
        #expect(heap.isHidden)
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 5, stone: 4)))
        #expect(!heap.isHidden)
        try checkThatItLiesThere(heap)
    }
    private func checkThatItLiesThere(_ heap: Heap) throws {
        for load in PackKit.Load.allCases {
            let at = try whole(heap.loads[load]), middle = at.reduce(.zero, +) / Float(at.count)
            #expect(simd_distance(SIMD2(middle.x, middle.z), SIMD2(20, 30)) < 0.5)
            let over = at.map { Double($0.y) - heap.terrain.height(atX: Double($0.x), z: Double($0.z)) }
            #expect(over.min()! > -0.04 && over.min()! < 0.02 && over.max()! < 0.25, "\(over.min()!) to \(over.max()!) over it")
        }
    }

    /// **And when somebody digs there it is on the ground as that is now**, and not where that was.
    @Test(arguments: [0.6, -0.6]) func itGoesDownWithTheGround(deep: Double) throws {
        let heap = try heap(on: Ground.flat())
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 5, stone: 4)))
        heap.terrain.dig(SIMD2(20, 30), deep: deep, flat: 1.2)
        heap.hasChanged(at: Set(heap.terrain.earth.plots.keys))
        try checkThatItLiesThere(heap)
    }

    /// None of their tools is part of it, unless somebody says where that is.
    @Test(arguments: Tool.allCases) func aToolIsWhereItIsPut(_ tool: Tool) throws {
        let kit = PackKit(try props(), in: .module), heap = Heap(kit, on: Ground.flat()), there = simd_float4x4(translation: SIMD3(21, 51, 30)), dropped = Dropped(x: 20, z: 30, stock: Stock(wood: 5))
        heap.show(dropped)
        #expect(heap.tools.values.allSatisfy(\.isHidden) && !heap.isHidden)
        heap.show(dropped, tools: [tool: there])
        let node = try #require(heap.tools[tool])
        #expect(!node.isHidden && node.simdWorldTransform == there && heap.tools.values.filter { !$0.isHidden }.count == 1)
        #expect(node.geometry === kit.whole(tool), "there is not all of it")
        heap.show(dropped)
        #expect(node.isHidden && !heap.isHidden)
    }

    /// Whoever drowns leaves it on the sea, where it can be got at.
    @Test func onTheSeaItIsOnTheSea() throws {
        let heap = try heap(on: Ground.drawn(seaLevel: 12) { _, _ in 8 })
        heap.show(Dropped(x: 20, z: 30, stock: Stock(wood: 5)))
        let bundle = try #require(heap.loads[.bundle])
        #expect(abs(bundle.simdWorldPosition.y - 12) < 0.05)
    }

    @Test func thereIsNothingInItThatTheyDidNotHave() throws {
        let heap = try heap(on: Ground.flat())
        heap.show(Dropped(x: 20, z: 30, stock: Stock(stone: 2)))
        #expect(heap.loads[.bundle]?.isHidden == true && heap.loads[.sack]?.isHidden == false)
        heap.show(Dropped(x: 25, z: 30, stock: Stock(wood: 2)))
        #expect(heap.loads[.bundle]?.isHidden == false && heap.loads[.sack]?.isHidden == true)
    }

    /// They have it again, and then it is left there once more.
    @Test func itIsThereForAsLongAsItLiesThere() throws {
        let heap = try heap(on: Ground.flat()), things = Dropped(x: 20, z: 30, stock: Stock(wood: 5, stone: 4))
        for _ in 0..<2 {
            heap.show(things)
            #expect(!heap.isHidden)
            heap.show(nil)
            #expect(heap.isHidden)
        }
    }
}
