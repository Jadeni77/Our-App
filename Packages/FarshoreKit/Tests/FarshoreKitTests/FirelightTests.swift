import Metal
import SceneKit
import Testing
import UIKit
@testable import FarshoreKit

/// What a fire does to whatever stands round it, photographed.
///
/// Firelight is the one light SceneKit does not do here (`Firelight` says why),
/// so the only way to know that it falls as it should is to look.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct FirelightTests {
    /// The middle of the night. The camera is as wide open as it ever is.
    nonisolated private static let night = 0.86

    /// Somewhere with nothing in it but the air, a fire that is not drawn, and
    /// whatever is stood in its light. The fire is at the foot of the world:
    /// everything else is measured from there.
    @MainActor private final class Clearing {
        private let scene = SCNScene(), eye = SCNNode(), atmosphere: Atmosphere
        private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        private var built: PlacementNodes?
        private let fire = FirePosition(id: UUID(), x: 0, z: 0)
        /// Seconds there are left in it.
        var left = FireRules.full
        /// How much of it is there, for somebody who is at it, or `nil` if there is nobody.
        var share: Double?
        /// Where they are.
        var somebody = SIMD2(0, -1.3)
        /// When it was last looked at.
        private var last: Double?
        nonisolated static let floor = SIMD3<Float>(0, 40, 0)
        nonisolated static let fire = SIMD4(floor + SIMD3(0, Firelight.height, 0), Firelight.byNight)

        /// - Parameter deep: metres of sea at the foot of the fire, or none at all.
        init(deep: Double? = nil) {
            let level = Double(Self.floor.y), terrain = deep.map { deep in Ground.drawn(seaLevel: level) { _, _ in level - deep } }
            atmosphere = Atmosphere(scene: scene, terrain: terrain ?? Ground.flat(), ground: SCNMaterial(), in: .module)
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            eye.camera?.vignettingIntensity = 0
            eye.camera?.bloomIntensity = 0
            scene.rootNode.addChildNode(eye)
            renderer.scene = scene
            renderer.pointOfView = eye
        }

        /// With its z along there. By hand, because SceneKit's own `look(at:)` does
        /// nothing at all when it is asked to turn right round.
        private static func turned(back: SIMD3<Float>) -> simd_quatf {
            let z = simd_normalize(back), x = simd_normalize(simd_cross(abs(z.y) > 0.9 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0), z))
            return simd_quatf(simd_float3x3(x, simd_cross(z, x), z))
        }

        /// What there is of a fire to look at.
        enum Part { case all, wood, sparks }

        /// A real one, stones and flames and all, where the light comes from.
        ///
        /// - Parameter isNew: laid in front of the camera, and lit just now.
        func build(isNew: Bool = false, only part: Part = .all) throws {
            let kit = FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module)))
            let fires = PlacementNodes(on: Ground.flat(at: Double(Self.floor.y)), kit: kit)
            if isNew { fires.reconcile([]) }
            fires.reconcile([(id: fire.id, kind: .campfire, x: 0, z: 0)])
            fires.enumerateHierarchy { node, _ in
                guard let material = node.geometry?.firstMaterial, material.lightingModel == .constant else { return }
                switch part {
                case .all: break
                case .wood: node.geometry = nil
                case .sparks: if material.shaderModifiers?[.geometry] != Shaders.sparkShape { node.geometry = nil }
                }
            }
            kit.outdoors.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(fires)
            built = fires
            // With nobody at it, that is how long it takes until it is there.
            if isNew, share == nil { fires.burn(seconds: 0, dt: 0.25, eye: .zero, sky: SkyState(timeOfDay: night)) }
        }

        /// A spring, with its middle there.
        func spring(at spot: SIMD3<Float>) throws {
            let point = ForagePoint(id: 0, x: Double(spot.x), z: Double(spot.z), kind: .spring)
            let water = ForageNodes(points: [point], on: Ground.flat(at: Double(Self.floor.y)), props: try #require(Props(terrain: Ground.flat(), in: .module)))
            atmosphere.lightPool(try #require(water.water))
            scene.rootNode.addChildNode(water)
        }

        /// Stands something there, facing that way.
        @discardableResult
        func stand(_ material: SCNMaterial, at spot: SIMD3<Float>, facing: SIMD3<Float>, size: CGFloat = 0.6) -> SCNNode {
            let wall = SCNPlane(width: size, height: size), node = SCNNode(geometry: wall)
            wall.materials = [material]
            node.simdPosition = Self.floor + spot
            node.simdOrientation = Self.turned(back: facing)
            scene.rootNode.addChildNode(node)
            atmosphere.dress(material)
            return node
        }

        /// One stone of a fire, all by itself, so far from where it belongs.
        func put(_ stone: SCNGeometry, of kit: FireKit, off: SIMD3<Float>) {
            let node = SCNNode(geometry: stone)
            node.simdPosition = Self.floor + off
            kit.apply(seconds: 0, eye: .zero, sky: SkyState(timeOfDay: 0.36))
            kit.outdoors.forEach(atmosphere.dress)
            scene.rootNode.addChildNode(node)
        }

        /// That is part of whoever is playing, or what they carry.
        func belong(_ thing: SCNNode, isLoad: Bool) { atmosphere.dress(player: thing, load: isLoad ? thing.geometry?.materials ?? [] : []) }

        /// What is seen there from over there: red, green and blue, where 1 is as
        /// bright as the screen goes.
        func see(_ spot: SIMD3<Float>, from: SIMD3<Float>, hour: Double = night, after seconds: Double = 0, fires: [SIMD4<Float>] = [fire], body: SIMD4<Float> = .zero, facing: Double = 0, across: Int = 32) throws -> SIMD3<Double> {
            let picture = try photograph(spot, from: from, hour: hour, after: seconds, fires: fires, body: body, facing: facing, across: across), near = across / 2 - 2..<across / 2 + 2
            let middle = near.flatMap { y in near.map { x in picture[y * across + x] } }
            return middle.reduce(SIMD3(0, 0, 0), +) / Double(middle.count)
        }

        func photograph(_ spot: SIMD3<Float>, from: SIMD3<Float>, hour: Double = night, after seconds: Double = 0, fires: [SIMD4<Float>] = [fire], body: SIMD4<Float> = .zero, facing: Double = 0, across: Int) throws -> [SIMD3<Double>] {
            eye.simdPosition = Self.floor + from
            eye.simdOrientation = Self.turned(back: from - spot)
            atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
            atmosphere.light(by: Firelight(fires: fires, seenFrom: eye.simdPosition, body: body, facing: facing))
            let work = share.map { PlacementNodes.Work(fire: fire.id, share: $0, from: somebody) }
            built?.burn([Hearth(fire, left: left)], work: work, seconds: seconds, dt: seconds - (last ?? seconds), eye: eye.simdPosition, sky: atmosphere.state)
            last = seconds
            built?.isHidden = fires.isEmpty
            let size = CGSize(width: across, height: across)
            let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage)
            var bytes = [UInt8](repeating: 0, count: across * across * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
            func linear(_ byte: UInt8) -> Double { pow(Double(byte) / 255, 2.2) }
            return stride(from: 0, to: bytes.count, by: 4).map { SIMD3(linear(bytes[$0]), linear(bytes[$0 + 1]), linear(bytes[$0 + 2])) }
        }
    }

    private static let skin = UIColor(red: 0.78, green: 0.62, blue: 0.53, alpha: 1)

    private func solid(_ color: UIColor = skin) -> SCNMaterial { IslandLook.plain(color, roughness: 0.7) }

    /// Lit the way every leaf and blade of grass is, without the picture.
    private func leaf(_ color: UIColor = skin) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.isDoubleSided = true
        material.diffuse.contents = color
        material.shaderModifiers = [.lightingModel: Shaders.leafLight, .fragment: Shaders.outdoors]
        return material
    }

    /// To the eye, which sees green best.
    private func brightness(_ color: SIMD3<Double>) -> Double { color.x * 0.2126 + color.y * 0.7152 + color.z * 0.0722 }

    /// How much of what is seen there is the fire's doing.
    private func firelight(_ clearing: Clearing, _ spot: SIMD3<Float>, from: SIMD3<Float>, body: SIMD4<Float> = .zero, facing: Double = 0) throws -> Double {
        brightness(try clearing.see(spot, from: from, body: body, facing: facing)) - brightness(try clearing.see(spot, from: from, fires: []))
    }

    /// **A face by the fire is still a face.** Burnt out, the cheek turned to the
    /// flames and the cheek turned aside are the same flat yellow.
    @Test(arguments: [Float(1.3), 1.7, 2.6]) func aFaceByTheFireIsNotBurntOut(_ away: Float) throws {
        let spot = SIMD3<Float>(0, 1.5, away), toward = SIMD3<Float>(0, Firelight.height - 1.5, -away)
        let turned = Clearing(), aside = Clearing()
        turned.stand(solid(), at: spot, facing: toward)
        aside.stand(solid(), at: spot, facing: simd_quatf(angle: 1, axis: SIMD3(0, 1, 0)).act(toward))
        let bright = try turned.see(spot, from: SIMD3(0, 1.5, away - 1)), dim = try aside.see(spot, from: SIMD3(0, 1.5, away - 1))
        #expect(bright.x < 0.99, "\(bright)")
        #expect(brightness(bright) > brightness(dim) * 1.08, "\(bright) beside \(dim)")
        #expect(bright.x > bright.y * 1.2 && bright.y > bright.z * 1.2, "by firelight, and not by a lamp: \(bright)")
        #expect(bright.y > 0.12, "and it can be seen: \(bright)")
    }

    /// What can be seen by a fire is what is kept warm by it, and a little more,
    /// because light dies away before it ends.
    @Test func theGlowEndsALittlePastTheWarmth() throws {
        let clearing = Clearing()
        clearing.stand(solid(), at: SIMD3(0, 0, 6), facing: SIMD3(0, 1, 0), size: 40)
        func ground(_ away: Float, _ fires: [SIMD4<Float>]) throws -> Double {
            brightness(try clearing.see(SIMD3(0, 0, away), from: SIMD3(0, 2, away), fires: fires))
        }
        let dark = try ground(3, [])
        let warm = Float(ProximityRules.fireWarmthRadius)
        let lit = try [1, 2, 4, warm, warm + 2.5, warm + 4].map { try ground($0, [Clearing.fire]) }
        for (near, far) in zip(lit, lit.dropFirst()).dropLast() { #expect(near > far * 1.05, "\(lit)") }
        #expect(lit[3] > dark * 1.25, "\(lit[3]) at the edge of the warmth, \(dark) without a fire")
        #expect(lit[4] < dark * 1.15, "\(lit[4]) past it")
        #expect(abs(lit[5] - dark) < dark * 0.03)
        #expect(lit[0] < 0.97, "\(lit[0]) at the edge of the stones")
    }

    /// Bright where people sit round it, and nearly night where they would be cold.
    /// The same light all the way out is a street lamp.
    @Test func aFireIsBrightestWhereYouSitRoundIt() throws {
        let clearing = Clearing()
        clearing.stand(solid(.init(white: 0.45, alpha: 1)), at: SIMD3(0, 0, 6), facing: SIMD3(0, 1, 0), size: 40)
        func ground(_ away: Float) throws -> Double { try firelight(clearing, SIMD3(0, 0, away), from: SIMD3(0, 2, away)) }
        let beside = try ground(1.2), behind = try ground(3.6)
        #expect(beside > behind * 4.7, "\(beside) beside it, \(behind) three steps back: \(beside / behind)")
    }

    // MARK: - The air round it

    /// What a fire that is there does to the picture, `aside` metres to the right of
    /// it. The flames are narrower than that, and the smoke starts higher up.
    private func glow(_ clearing: Clearing, _ aside: Float, up: Float = 0.8, from eye: Float = 5, hour: Double = night) throws -> SIMD3<Double> {
        let spot = SIMD3<Float>(aside, up, 0), from = SIMD3<Float>(aside * 0.5, 1.2, -eye)
        return try clearing.see(spot, from: from, hour: hour, across: 128) - clearing.see(spot, from: from, hour: hour, fires: [], across: 128)
    }

    /// After dark the air round a fire is lit too, near it and no further.
    @Test func thereIsAGlowRoundAFireAfterDark() throws {
        let clearing = Clearing()
        try clearing.build()
        let beside = try glow(clearing, 0.8), further = try glow(clearing, 1.5), away = try glow(clearing, 3.2)
        #expect(beside.x > 0.02, "\(beside)")
        #expect(beside.x > beside.y * 1.5 && beside.y > beside.z, "the colour of the fire: \(beside)")
        #expect(further.x > 0.004 && further.x < beside.x * 0.7, "\(further) beyond \(beside)")
        #expect(abs(away.x) < 0.002, "\(away)")
        let day = try glow(clearing, 0.8, hour: 0.36)
        #expect(abs(day.x) < 0.004, "by day there is none: \(day)")
        let dusk = try glow(clearing, 0.8, hour: 0.73)
        #expect(dusk.x > 0.01 && dusk.x < beside.x * 0.35, "it comes up with the dark: \(dusk) at dusk")
    }

    /// By day it would be five metres of nothing at all, drawn sixty times a second.
    @Test func aGlowThatIsNotThereIsNotDrawn() throws {
        let kit = FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module))), fires = PlacementNodes(on: Ground.flat(), kit: kit)
        fires.reconcile([(id: UUID(), kind: .campfire, x: 0, z: 0)])
        let glow = try #require(fires.childNodes { node, _ in node.geometry === kit.glow }.first)
        for (hour, isDrawn) in [(0.36, false), (Self.night, true), (0.36, false)] {
            fires.burn(seconds: 1, dt: 0, eye: .zero, sky: SkyState(timeOfDay: hour))
            #expect(glow.isHidden != isDrawn, "at \(hour)")
        }
    }

    /// It stands on the ground, and where it did there would be a line.
    @Test func theGlowIsGoneBeforeItGetsToTheGround() throws {
        let clearing = Clearing()
        try clearing.build()
        let up = try glow(clearing, 1.1), down = try glow(clearing, 1.1, up: 0.05)
        #expect(up.x > 0.02 && down.x < up.x * 0.15, "\(down) at its foot, \(up) higher up")
    }

    /// With the fire between them and whoever is playing, the camera would look at
    /// everything through it.
    @Test func theGlowIsNotAFogForWhoeverIsInIt() throws {
        let clearing = Clearing()
        try clearing.build()
        let inIt = try glow(clearing, 0.7, from: 0.9), back = try glow(clearing, 0.7)
        #expect(inIt.x < back.x * 0.1, "\(inIt) from inside it, \(back) from outside")
    }

    /// It is behind whoever stands in front of it.
    @Test func nobodyInFrontOfAFireGlows() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(0.8, 0.8, -1.5), from = SIMD3<Float>(0.8, 0.8, -5)
        try clearing.build()
        clearing.stand(solid(.black), at: spot, facing: SIMD3(0, 0, -1))
        let with = try clearing.see(spot, from: from), without = try clearing.see(spot, from: from, fires: [])
        #expect(abs(with.x - without.x) < 0.002, "\(with), \(without)")
    }

    // MARK: - By day

    /// It is the sun on the sand that a fire is lost in, and not how light the sky is.
    /// Once that is gone it shines as it will at midnight, with the sky still pink; and
    /// from noon until then there is more of it all the time.
    @Test func aFireShinesAsSoonAsTheSunIsOffTheSand() {
        let fires = PlacementNodes(on: Ground.flat())
        fires.reconcile([(id: UUID(), kind: .campfire, x: 0, z: 0)])
        func blaze(_ hour: Double) -> Float {
            fires.burn(seconds: 1, dt: 0, eye: .zero, sky: SkyState(timeOfDay: hour))
            return fires.lights[0].w
        }
        let night = blaze(Self.night), noon = blaze(0.36)
        #expect(noon < night * 0.5, "\(noon) at noon, \(night) at night")
        for hour in [0.0, 0.70, 0.73, 0.765, 0.99] { #expect(blaze(hour) > night * 0.9, "\(blaze(hour)) at \(hour), \(night) at night") }
        let falling = [0.36, 0.60, 0.63, 0.66, 0.70].map(blaze)
        #expect(zip(falling, falling.dropFirst()).allSatisfy { $0 <= $1 } && falling[3] > noon * 1.3, "\(falling)")
    }

    // MARK: - One that has just been lit

    /// Dim at first, and as bright as any other by the time they are on their feet
    /// again. Whatever was alight before the island was there has been for hours.
    @Test func theLightOfANewFireComesUp() {
        let old = PlacementNodes(on: Ground.flat()), new = PlacementNodes(on: Ground.flat()), sky = SkyState(timeOfDay: Self.night)
        let fire = [(id: UUID(), kind: PlacementKind.campfire, x: 3.0, z: 4.0)]
        old.reconcile(fire)
        new.reconcile([])
        new.reconcile(fire)
        let all = (0...45).map { tenth -> Float in
            for fires in [old, new] { fires.burn(seconds: 50 + Double(tenth) / 10, dt: 0.1, eye: .zero, sky: sky) }
            return (new.lights.first?.w ?? 0) / old.lights[0].w
        }
        let share = Array(all.drop { $0 == 0 })
        #expect(all.count - share.count == 2, "it gives light before it is there: \(all.prefix(5))")
        #expect((0.05...0.3).contains(share[0]))
        #expect(zip(share, share.dropFirst()).allSatisfy { $0 <= $1 }, "\(share)")
        #expect((0.3...0.8).contains(share[13]), "half way there after a second or so: \(share[13])")
        #expect(share[30...].allSatisfy { $0 == 1 })
    }

    /// The most there is to see of it at that height in a third of a second: a flame
    /// is not everywhere at once.
    private func flames(_ clearing: Clearing, _ up: Float, after seconds: Double) throws -> Double {
        let spot = SIMD3<Float>(0, up, 0), from = SIMD3<Float>(0, 1, -4), night = brightness(try clearing.see(spot, from: from, fires: []))
        return try (0..<7).map { frame in brightness(try clearing.see(spot, from: from, after: seconds + Double(frame) / 21)) - night }.max()!
    }

    /// Something burns down among the stones, and in a while it is a fire.
    @Test func theFlamesOfANewFireAreLow() throws {
        let old = Clearing(), new = Clearing()
        try old.build()
        try new.build(isNew: true)
        let low = try flames(new, 0.12, after: 0), high = try flames(new, 0.7, after: 0), usual = try flames(old, 0.7, after: 0)
        #expect(low > 0.05, "\(low)")
        #expect(usual > 0.1 && high < usual * 0.15, "\(high), and \(usual) is usual")
        let caught = try flames(new, 0.7, after: 3), then = try flames(old, 0.7, after: 3)
        #expect(abs(caught - then) < then * 0.05, "\(caught), and \(then) is usual")
    }

    /// Smoke takes its time. By day, against the sky.
    @Test func theSmokeOfANewFireHasToClimb() throws {
        let old = Clearing(), new = Clearing()
        try old.build()
        try new.build(isNew: true)
        func smoke(_ clearing: Clearing, after seconds: Double) throws -> Double {
            let spot = SIMD3<Float>(1, 7, -0.6), from = SIMD3<Float>(1, 5, -12)
            return try (0..<7).map { turn in
                let when = seconds + Double(turn) * 0.4
                return abs(brightness(try clearing.see(spot, from: from, hour: 0.36, after: when)) - brightness(try clearing.see(spot, from: from, hour: 0.36, after: when, fires: [])))
            }.max()!
        }
        _ = try smoke(new, after: 0)
        let early = try smoke(new, after: 3), usual = try smoke(old, after: 3), late = try smoke(new, after: 20), then = try smoke(old, after: 20)
        #expect(usual > 0.004, "or there is none to look for: \(usual)")
        #expect(early < usual * 0.2, "\(early), and \(usual) is usual")
        #expect(abs(late - then) < then * 0.2, "\(late), and \(then) is usual")
    }

    /// Nothing in it is red hot yet, and there is no more light in the air than there
    /// is on the ground.
    @Test func aNewFireDoesNotGlowYet() throws {
        let old = Clearing(), new = Clearing(), elsewhere = [SIMD4<Float>(500, 0, 0, 1)]
        try old.build(only: .wood)
        try new.build(isNew: true, only: .wood)
        func embers(_ clearing: Clearing, after seconds: Double) throws -> Double {
            let seen = try clearing.photograph(SIMD3(0, 0.2, 0), from: SIMD3(0, 1.4, -2), after: seconds, fires: elsewhere, across: 96)
            return seen.map { max($0.x - $0.z, 0) }.reduce(0, +) / Double(seen.count)
        }
        let cold = try embers(new, after: 0), hot = try embers(old, after: 0)
        #expect(hot > 0.005 && cold < hot * 0.2, "\(cold), and \(hot) is usual")
        // The wood glows as soon as it has caught, and what lies under it only once there are coals.
        let soon = try embers(new, after: 3), usual = try embers(old, after: 3)
        #expect(soon > usual * 0.4 && soon < usual * 0.9, "\(soon), and \(usual) is usual")
        let later = try embers(new, after: 13), then = try embers(old, after: 13)
        #expect(abs(later - then) < then * 0.05, "\(later), and \(then) is usual")

        let lit = Clearing(), justLit = Clearing()
        try lit.build()
        try justLit.build(isNew: true)
        let much = try glow(lit, 0.8).x, first = try glow(justLit, 0.8).x
        #expect(much > 0.02 && first < much * 0.3, "\(first), and \(much) is usual")
    }

    /// **Wood that is only being laid does not glow**, on its way there as little as when it lies
    /// there. And what they take out of a fire glows no more than it did in there.
    @Test(arguments: [SIMD2(0, -1.3), SIMD2(-1.3, 0)]) func whatIsInTheirHandsDoesNotGlow(somebody: SIMD2<Double>) throws {
        let usual = Clearing(), laying = Clearing(), clearing = Clearing(), elsewhere = [SIMD4<Float>(500, 0, 0, 1)]
        laying.share = 0
        for one in [laying, clearing] { one.somebody = somebody }
        try usual.build(only: .wood)
        try laying.build(isNew: true, only: .wood)
        try clearing.build(only: .wood)
        func embers(_ clearing: Clearing, after seconds: Double) throws -> Double {
            let seen = try clearing.photograph(SIMD3(0, 0.25, 0), from: SIMD3(0.6, 1.4, -2), after: seconds, fires: elsewhere, across: 96)
            return seen.map { max($0.x - $0.z, 0) }.reduce(0, +) / Double(seen.count)
        }
        let hot = try embers(usual, after: 0)
        #expect(hot > 0.005, "or there is nothing to look for: \(hot)")
        laying.left = 0
        var before = try embers(clearing, after: 0)
        clearing.left = 0
        for time in stride(from: 0.1, to: Laying.seconds, by: 0.1) {
            laying.share = time / Laying.seconds
            clearing.share = 1 - time / Laying.seconds
            let cold = try embers(laying, after: time), now = try embers(clearing, after: time)
            #expect(cold < hot * 0.05, "\(time) s: \(cold), and \(hot) is usual once it burns")
            #expect(now < before * 1.05 + hot * 0.02, "\(time) s: \(before), and then \(now)")
            before = now
        }
    }

    /// **Wood does not glow like a lamp, it glows in its cracks.** What is between them is black, and
    /// by day there is more of that to be seen than of the glow.
    @Test(arguments: [0.36, night]) func embersGlowInTheCracks(hour: Double) throws {
        let clearing = Clearing(), across = 256
        try clearing.build(only: .wood)
        let seen = try clearing.photograph(SIMD3(0, 0.2, 0), from: SIMD3(0, 0.9, -1.3), hour: hour, fires: [SIMD4<Float>(500, 0, 0, 1)], across: across)
        let glows = seen.map { $0.x > 0.15 && $0.x > $0.z * 4 }, black = seen.filter { max($0.x, $0.y, $0.z) < 0.06 }.count, many = glows.filter { $0 }.count
        let share = Double(many) / Double(many + black)
        /// How often one turns into the other, from left to right, for as much as there is of it.
        let turns = Double(zip(glows, glows.dropFirst()).filter { $0 != $1 }.count) / Double(max(many, 1))
        #expect(share > 0.05 && share < 0.35, "\(share) of what has burnt glows")
        #expect(turns > 0.25, "it is one flat patch: \(turns)")
    }

    /// They fly up out of the flames, so they get no higher than those do.
    @Test func noSparksFlyFromANewFireYet() throws {
        let old = Clearing(), new = Clearing()
        try old.build(only: .sparks)
        try new.build(isNew: true, only: .sparks)
        /// The brightest there is in the picture above the height of a flame, and below
        /// it. All of the fire is in the picture: what is not is not drawn at all.
        func sparks(_ clearing: Clearing) throws -> (high: Double, low: Double) {
            let across = 320, spot = SIMD3<Float>(0, 1.3, 0), from = SIMD3<Float>(0, 1.3, -5)
            let seen = zip(try clearing.photograph(spot, from: from, across: across), try clearing.photograph(spot, from: from, fires: [], across: across)).map { ($0 - $1).x }
            return (seen[..<(seen.count / 2)].max()!, seen[(seen.count / 2)...].max()!)
        }
        let first = try sparks(new), usual = try sparks(old)
        #expect(usual.high > 0.05 && first.low > 0.05, "\(usual), \(first): or there are none to look for")
        #expect(first.high < 0.005, "\(first), and \(usual) is usual")
    }

    /// **Wood is not black before it has burnt.** By day, and only what lies there.
    @Test func theWoodOfANewFireIsNotBurntYet() throws {
        let old = Clearing(), new = Clearing()
        try old.build(only: .wood)
        try new.build(isNew: true, only: .wood)
        /// How much of the picture is black, or red hot. In neither of them is there any blue.
        func black(_ clearing: Clearing, after seconds: Double) throws -> Double {
            let seen = try clearing.photograph(SIMD3(0, 0.25, 0), from: SIMD3(0, 1.1, -1.1), hour: 0.36, after: seconds, across: 96)
            return Double(seen.filter { $0.z < 0.06 }.count) / Double(seen.count)
        }
        let fresh = try black(new, after: 0), usual = try black(old, after: 0)
        #expect(usual > 0.05 && fresh < usual * 0.4, "\(fresh), and \(usual) is usual")
        let later = try black(new, after: 12), then = try black(old, after: 12)
        #expect(abs(later - then) < then * 0.05, "\(later), and \(then) is usual")
    }

    // MARK: - One that runs out

    /// A fire with nothing drawn of it but what a frame says of it.
    @MainActor private final class Burning {
        let fires: PlacementNodes, kit: FireKit?
        private let fire = FirePosition(id: UUID(), x: 0, z: 0), sky = SkyState(timeOfDay: night)
        private var time = 10.0

        init(isDrawn: Bool = false, isNew: Bool = false) throws {
            kit = isDrawn ? FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module))) : nil
            fires = PlacementNodes(on: Ground.flat(), kit: kit)
            if isNew { fires.reconcile([]) }
            fires.reconcile([(id: fire.id, kind: .campfire, x: 0, z: 0)])
        }

        /// So long with that much left in it.
        func go(_ seconds: Double, left: Double) {
            for _ in 0..<Int((seconds * 30).rounded()) {
                time += 1.0 / 30
                fires.burn([Hearth(fire, left: left)], seconds: time, dt: 1.0 / 30, eye: .zero, sky: sky)
            }
        }

        /// The rest of it burns while somebody sleeps next to it, or down to that much.
        func runOut(from left: Double, to end: Double = 0, haste: Double) {
            var left = left
            while left > end {
                time += 1.0 / 30
                left = max(left - haste / 30, 0)
                fires.burn([Hearth(fire, left: left)], seconds: time, dt: 1.0 / 30, spent: haste / 30, eye: .zero, sky: sky)
            }
        }

        /// They have taken it apart.
        func takeApart() { fires.reconcile([]) }
        var isThere: Bool { fires.isPresent(id: fire.id) }

        /// What there is of it for anybody to see.
        var drawn: [SCNGeometry] { fires.childNodes { node, _ in node.geometry != nil && !node.isHidden }.compactMap(\.geometry) }

        /// How bright it is now, whatever the flicker, beside one that burns well.
        func bright() -> Float {
            let usual = PlacementNodes(on: Ground.flat())
            usual.reconcile([(id: fire.id, kind: .campfire, x: 0, z: 0)])
            usual.burn(seconds: time, dt: 0, eye: .zero, sky: sky)
            return (fires.lights.first?.w ?? 0) / usual.lights[0].w
        }

        /// How big that part of it is drawn, up and across, or `nil` if it is not drawn at all.
        func size(_ part: KeyPath<FireKit, SCNGeometry>) -> SIMD2<Float>? {
            fires.childNodes { node, _ in node.geometry === kit?[keyPath: part] }.first.flatMap { $0.isHidden ? nil : SIMD2($0.simdScale.y, $0.simdScale.x) }
        }

        func wood() throws -> SIMD2<Float> {
            let logs = try #require(kit?.logs?.materials.first)
            let burnt = fires.childNodes { node, _ in node.geometry?.materials.contains(logs) == true }, pile = try #require(burnt.first)
            return SIMD2(pile.simdScale.y, pile.simdScale.x)
        }
    }

    /// There are no numbers on the screen, so this is all that says how long it will last. It
    /// burns as high as ever until there is some reason to look for wood, and never so low that
    /// it could be taken for one that is out.
    @Test func aFireThatRunsOutBurnsLower() throws {
        let bright = try [FireRules.full, FireRules.low + 1, FireRules.low / 2, 5].map { left -> Float in
            let burning = try Burning()
            burning.go(6, left: left)
            return burning.bright()
        }
        #expect(abs(bright[0] - 1) < 0.02 && abs(bright[1] - 1) < 0.02, "\(bright)")
        #expect(bright[2] < 0.75 && bright[3] < bright[2] - 0.2 && bright[3] > 0.25, "\(bright)")
        // And it does not drop from one frame to the next.
        let sinking = try Burning()
        sinking.go(1, left: FireRules.full)
        sinking.go(0.1, left: 5)
        #expect(sinking.bright() > 0.85)
    }

    @Test func theWoodOfAFireBurnsDown() throws {
        let sizes = try [FireRules.full, FireRules.low, 5, 0].map { left -> SIMD2<Float> in
            let burning = try Burning(isDrawn: true)
            burning.go(8, left: left)
            return try burning.wood()
        }
        #expect(sizes[0].x > 0.99 && sizes[0].y > 0.99, "\(sizes)")
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0.x > $1.x + 0.05 && $0.y >= $1.y }, "\(sizes)")
        #expect(sizes[3].x > 0.3 && sizes[3].y > 0.6, "there is still something lying there: \(sizes)")
    }

    /// Dark, cold, and black: no flames, no light, no glow in the air or in the coals.
    @Test func aFireThatIsOutIsOnlyAshes() throws {
        let burning = try Burning(isDrawn: true)
        burning.go(1, left: 3)
        #expect(burning.fires.lights.count == 1 && burning.size(\.flames) != nil && burning.size(\.glow) != nil)
        burning.go(5, left: 0)
        #expect(burning.fires.lights.isEmpty)
        #expect(burning.size(\.flames) == nil && burning.size(\.sparks) == nil && burning.size(\.glow) == nil)

        let elsewhere = [SIMD4<Float>(500, 0, 0, 1)]
        func embers(_ left: Double) throws -> Double {
            let clearing = Clearing()
            try clearing.build(only: .wood)
            clearing.left = left
            _ = try clearing.photograph(SIMD3(0, 0.2, 0), from: SIMD3(0, 1.4, -2), after: 0, fires: elsewhere, across: 32)
            let seen = try clearing.photograph(SIMD3(0, 0.2, 0), from: SIMD3(0, 1.4, -2), after: 8, fires: elsewhere, across: 96)
            return seen.map { max($0.x - $0.z, 0) }.reduce(0, +) / Double(seen.count)
        }
        let usual = try embers(FireRules.full), low = try embers(30), out = try embers(0)
        #expect(usual > 0.005 && out < usual * 0.02, "\(out), and \(usual) is usual")
        #expect(low > usual * 0.3, "one that is nearly out is a heap of coals: \(low), and \(usual) is usual")
    }

    /// **Nothing glows any more in a fire that they have put out**, however short it had been burning:
    /// not by the time that they take the wood out of it.
    @Test(arguments: [0.5, 1.2, 2, 5]) func whatIsPutOutGoesDark(after seconds: Double) throws {
        let usual = Clearing(), clearing = Clearing(), elsewhere = [SIMD4<Float>(500, 0, 0, 1)]
        try usual.build(only: .wood)
        try clearing.build(isNew: true, only: .wood)
        func embers(_ clearing: Clearing, after seconds: Double, across: Int = 96) throws -> Double {
            let seen = try clearing.photograph(SIMD3(0, 0.2, 0), from: SIMD3(0, 1.4, -2), after: seconds, fires: elsewhere, across: across)
            return seen.map { max($0.x - $0.z, 0) }.reduce(0, +) / Double(seen.count)
        }
        for when in [0, seconds] { _ = try embers(clearing, after: when, across: 8) }
        clearing.left = 0
        let out = try embers(clearing, after: seconds + 2), much = try embers(usual, after: 0)
        #expect(much > 0.005 && out < much * 0.1, "\(out), and \(much) is usual")
    }

    /// **A stone is the same stone in their hand as in its place.** What it goes over on the way there
    /// makes it no lighter and no darker.
    @Test func nothingChangesItsShadeOnTheWay() throws {
        let kit = FireKit(props: try #require(Props(terrain: Ground.flat(), in: .module))), stone = try #require(kit.stones.first)
        let shades = try [0, 0.4, 0.8, 1.2, 1.6].map { (off: Float) -> Double in
            let clearing = Clearing(), away = SIMD3(off, 0, off / 2), spot = stone.at + away
            clearing.put(stone.shape, of: kit, off: away)
            let seen = try clearing.photograph(spot, from: spot + SIMD3(0, 0.5, -0.5), hour: 0.36, fires: [], across: 48), across = 48
            let middle = seen.indices.filter { hypot(Double($0 % across - across / 2), Double($0 / across - across / 2)) < 5 }
            return middle.map { brightness(seen[$0]) }.reduce(0, +) / Double(middle.count)
        }
        #expect(shades[0] > 0.01 && shades.max()! < shades.min()! * 1.02, "\(shades)")
    }

    /// **Ashes are pale.** From where they stand it is to be seen that it is out, by day as well, when
    /// it threw no light before either.
    @Test func aFireThatIsOutIsPale() throws {
        /// How much of the ground inside the ring is grey, and not dark.
        func pale(_ left: Double) throws -> Double {
            let clearing = Clearing(), across = 128
            try clearing.build(only: .wood)
            clearing.left = left
            _ = try clearing.photograph(SIMD3(0, 0, 0), from: SIMD3(0, 2.2, -0.5), hour: 0.36, after: 0, across: 32)
            let seen = try clearing.photograph(SIMD3(0, 0, 0), from: SIMD3(0, 2.2, -0.5), hour: 0.36, after: 8, across: across)
            let inside = seen.indices.filter { hypot(Double($0 % across - across / 2), Double($0 / across - across / 2)) < Double(across) * 0.13 }.map { seen[$0] }
            return Double(inside.filter { $0.y > 0.10 && $0.x < $0.z * 1.8 }.count) / Double(inside.count)
        }
        let burning = try pale(FireRules.full), low = try pale(30), out = try pale(0)
        #expect(out > 0.06 && out > burning * 4 && out > low * 4, "\(burning) of it when it burns, \(low) when it is low, and \(out) when it is out")
    }

    /// It has caught, and it says so. A moment later it burns as it does with that much in it.
    @Test func aStickMakesAFireLeapUp() throws {
        let burning = try Burning(isDrawn: true), usual = try Burning(isDrawn: true)
        usual.go(8, left: 180)
        burning.go(8, left: 105)
        let before = try #require(burning.size(\.flames)), pile = try burning.wood(), then = try #require(usual.size(\.flames))
        burning.go(0.4, left: 180)
        let up = try #require(burning.size(\.flames))
        #expect(up.x > then.x * 1.12 && up.x > before.x * 1.25, "\(before), \(up), and \(then) in the end")
        burning.go(5, left: 180)
        #expect(abs(try #require(burning.size(\.flames)).x - then.x) < 0.02)
        #expect(try burning.wood().x > pile.x)
        // It is the stick that does it, and not that somebody has looked at it again.
        burning.go(0.4, left: 180)
        #expect(abs(try #require(burning.size(\.flames)).x - then.x) < 0.02)
    }

    /// **One that is put out is out** by the time that they have taken it apart. One that has run
    /// out of wood takes longer about it.
    @Test func aFireThatIsPutOutIsOutAtOnce() throws {
        let doused = try Burning(isDrawn: true), spent = try Burning(isDrawn: true)
        doused.go(8, left: 600)
        spent.go(8, left: 0.5)
        for fire in [doused, spent] { fire.go(0.4, left: 0) }
        #expect(doused.bright() < 0.12 && spent.bright() > 0.15, "\(doused.bright()), \(spent.bright())")
        for fire in [doused, spent] { fire.go(1.5, left: 0) }
        #expect(doused.fires.lights.isEmpty && doused.size(\.flames) == nil)
        // At night it runs out in a few pictures, and nobody has put it out for that.
        let slept = try Burning(isDrawn: true)
        slept.go(8, left: 0.5)
        slept.runOut(from: 3.9, haste: 40)
        slept.go(0.4, left: 0)
        #expect(slept.bright() > 0.15, "\(slept.bright())")
        // And a new one is black by the morning, however short that was for them.
        let young = try [1.0, 40].map { haste -> Float in
            let burning = try Burning(isDrawn: true, isNew: true)
            burning.go(1, left: 300)
            burning.runOut(from: 300, to: 260, haste: haste)
            let logs = try #require(burning.kit?.logs?.materials.first), parts = burning.fires.childNodes { node, _ in node.geometry?.materials.contains(logs) == true }, wood = try #require(parts.first)
            return (wood.simdScale.z / wood.simdScale.x - 1) * 50
        }
        #expect(abs(young[0] - 1) < 0.01 && abs(young[1] - 1) < 0.01, "\(young)")
    }

    /// **Its smoke does not go with the stones.** All that is left of it then is what was in the air
    /// already, and that goes on up until there is none of it.
    @Test func theSmokeOfAFireOutlastsIt() throws {
        let burning = try Burning(isDrawn: true), smoke = try #require(burning.kit?.smoke)
        burning.go(8, left: 600)
        burning.go(2, left: 0)
        #expect(burning.drawn.count > 2, "the ring, and what is left of the wood")
        burning.takeApart()
        burning.go(0.4, left: 0)
        #expect(!burning.isThere && burning.drawn == [smoke])
        let much = try #require(burning.size(\.smoke))
        burning.go(6, left: 0)
        let less = try #require(burning.size(\.smoke))
        #expect(burning.drawn == [smoke] && less.x == much.x && less.y < much.y * 0.8 && less.y > much.y * 0.4, "\(much), and then \(less)")
        burning.go(10, left: 0)
        #expect(burning.fires.childNodes.isEmpty)
    }

    /// Off again before their hands were at it, it has been put out all the same: within a second,
    /// and not from one picture to the next.
    @Test func aFireThatIsGoneBurnsNoMore() throws {
        let burning = try Burning(isDrawn: true), smoke = try #require(burning.kit?.smoke)
        burning.go(8, left: 600)
        burning.takeApart()
        burning.go(1.0 / 30, left: 600)
        #expect(!burning.isThere && burning.bright() > 0.7)
        burning.go(0.9, left: 600)
        #expect(burning.fires.lights.isEmpty && burning.drawn == [smoke])
    }

    /// It takes no longer to be gone than it took to get up there.
    @Test func thereIsLessSmokeOverANewFire() throws {
        let burning = try Burning(isDrawn: true, isNew: true)
        burning.go(4, left: 300)
        burning.takeApart()
        burning.go(3, left: 0)
        #expect(!burning.drawn.isEmpty)
        burning.go(1.5, left: 0)
        #expect(burning.fires.childNodes.isEmpty)
    }

    /// Nothing smokes that went out long ago, whether they saw it or not.
    @Test func coldAshesDoNotSmoke() throws {
        let burning = try Burning(isDrawn: true), found = try Burning(isDrawn: true)
        burning.go(20, left: 0)
        found.go(1.0 / 30, left: 0)
        #expect(burning.size(\.smoke) == nil && found.size(\.smoke) == nil)
        for fire in [burning, found] {
            fire.takeApart()
            fire.go(0.3, left: 0)
        }
        #expect(burning.fires.childNodes.isEmpty && found.fires.childNodes.isEmpty)
    }

    /// What there was of it goes on up, and nothing comes after it.
    @Test func theLastOfTheSmokeDriftsAway() throws {
        let clearing = Clearing()
        try clearing.build()
        func smoke(_ up: Float, after seconds: Double) throws -> Double {
            let spot = SIMD3<Float>(up * 0.12, up, -up * 0.07), from = SIMD3<Float>(up * 0.12, up * 0.7, -12)
            return try (0..<5).map { turn in
                let when = seconds + Double(turn) * 0.3
                return abs(brightness(try clearing.see(spot, from: from, hour: 0.36, after: when)) - brightness(try clearing.see(spot, from: from, hour: 0.36, after: when, fires: [])))
            }.max()!
        }
        let low = try smoke(2.6, after: 1), high = try smoke(7, after: 3)
        #expect(low > 0.004 && high > 0.004, "or there is none to look for: \(low), \(high)")
        // It has run out of wood, and nobody has put it out.
        clearing.left = 0.5
        _ = try clearing.see(SIMD3(0, 2, 0), from: SIMD3(0, 2, -12), hour: 0.36, after: 4.6)
        clearing.left = 0
        _ = try smoke(2.6, after: 5)
        #expect(try smoke(7, after: 7) > high * 0.4, "what was up there still is")
        #expect(try smoke(2.6, after: 9) < low * 0.15, "and none comes off it any more")
        #expect(try smoke(7, after: 24) < high * 0.05)
        #expect(try smoke(2.6, after: 26) < low * 0.05)
    }

    /// Cold wood takes as long to catch the second time.
    @Test func litAgainItCatchesLikeANewOne() throws {
        let burning = try Burning(isDrawn: true)
        burning.go(30, left: 0)
        burning.go(0.1, left: 75)
        #expect(burning.bright() < 0.25 && burning.fires.lights.count == 1)
        burning.go(1, left: 75)
        let half = burning.bright()
        burning.go(5, left: 75)
        #expect(half > 0.1 && burning.bright() > half * 1.5 && abs(burning.bright() - Float(FireRules.strength(75))) < 0.03, "\(half), \(burning.bright())")
    }

    /// The stick lies on what is left of the last one, and that has not gone anywhere: from
    /// picture to picture there is a little more of it and never any less.
    @Test func aStickOnAshesDoesNotMakeThemLess() throws {
        let burning = try Burning(isDrawn: true)
        burning.go(30, left: 0)
        let ashes = try burning.wood()
        var before = ashes
        for picture in 1...90 {
            burning.go(1.0 / 30, left: 75)
            let now = try burning.wood()
            #expect(now.x >= before.x && now.y >= before.y && now.x < before.x + 0.06, "picture \(picture): \(before), and then \(now)")
            before = now
        }
        #expect(before.x > ashes.x * 1.4, "\(ashes), and \(before) once it burns")
    }

    /// Another morning. Whatever it was last night, it has been burning since before they
    /// opened their eyes.
    @Test func inTheMorningItHasBeenBurningForHours() throws {
        let burning = try Burning(isDrawn: true)
        burning.go(30, left: 0)
        burning.fires.settle()
        burning.go(1.0 / 30, left: FireRules.full)
        let wood = try burning.wood()
        #expect(burning.bright() == 1 && wood == SIMD2(1, 1))
        #expect(burning.size(\.flames) == SIMD2(1, 1) && burning.size(\.smoke) == SIMD2(1, 1))
    }

    /// Nor is there anything in the air of one that they took apart the day before.
    @Test func inTheMorningTheAirIsClear() throws {
        let burning = try Burning(isDrawn: true)
        burning.go(8, left: 600)
        burning.takeApart()
        burning.fires.settle()
        #expect(burning.fires.childNodes.isEmpty)
    }

    /// SceneKit lights a leaf by another law than a stone, and left to it the
    /// grass round a fire is black.
    @Test(arguments: [Float(1.5), 3, 5]) func grassIsLitLikeTheGroundItGrowsOutOf(_ away: Float) throws {
        let spot = SIMD3<Float>(0, Firelight.height, away), earth = Clearing(), grass = Clearing()
        earth.stand(solid(.init(white: 0.45, alpha: 1)), at: spot, facing: SIMD3(0, 0, -1))
        grass.stand(leaf(.init(white: 0.45, alpha: 1)), at: spot, facing: SIMD3(0, 0, -1))
        let one = brightness(try earth.see(spot, from: spot - SIMD3(0, 0, 1))), other = brightness(try grass.see(spot, from: spot - SIMD3(0, 0, 1)))
        #expect(other > one * 0.7 && other < one * 1.4, "\(other) beside \(one)")
        #expect(brightness(try grass.see(spot, from: spot - SIMD3(0, 0, 1), fires: [])) < other * 0.5, "and it is the fire that lights them")
    }

    /// Light comes through a leaf, and not through a wall.
    @Test func aLeafGlowsWithAFireBehindIt() throws {
        let spot = SIMD3<Float>(0, Firelight.height, 2.5), over = spot + SIMD3(0, 0, 1)
        let wall = Clearing(), green = Clearing()
        wall.stand(solid(), at: spot, facing: SIMD3(0, 0, 1))
        green.stand(leaf(), at: spot, facing: SIMD3(0, 0, 1))
        #expect(brightness(try green.see(spot, from: over)) > brightness(try green.see(spot, from: over, fires: [])) * 2)
        #expect(brightness(try wall.see(spot, from: over)) < brightness(try wall.see(spot, from: over, fires: [])) * 1.05)
    }

    /// Nobody polished it. Seen from just where a mirror would show the fire, it is no
    /// brighter than from the side.
    @Test func aLeafDoesNotGlint() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(0, Firelight.height, 2)
        clearing.stand(leaf(.init(white: 0.2, alpha: 1)), at: spot, facing: SIMD3(0, 0, -1))
        let straight = brightness(try clearing.see(spot, from: spot - SIMD3(0, 0, 1))), aside = brightness(try clearing.see(spot, from: spot + SIMD3(0.8, 0, -0.8)))
        #expect(aside > 0.02 && straight < aside * 1.08, "\(straight), \(aside) from the side")
    }

    /// Whoever stands in the light keeps it off what is behind them, as far up as
    /// they are tall, and no wider than they are.
    @Test func whoeverStandsInTheLightThrowsAShadow() throws {
        let clearing = Clearing(), tall: Float = 1.75
        clearing.stand(solid(), at: SIMD3(0, 2, 4), facing: SIMD3(0, 0, -1), size: 8)
        func wall(_ x: Float, _ y: Float, _ height: Float) throws -> Double {
            try firelight(clearing, SIMD3(x, y, 4), from: SIMD3(x, y, 2.6), body: SIMD4(Clearing.floor + SIMD3(0, 0, 2), height))
        }
        let open = try wall(0, 1, 0)
        #expect(try wall(0, 1, tall) < open * 0.1, "straight behind them")
        #expect(try wall(1.3, 1, tall) > open * 0.8, "to one side")
        // Twice as far off as they are, so twice as high as their head is over the flames.
        let top = Firelight.height + (tall - Firelight.height) * 2
        #expect(try wall(0, top + 0.5, tall) > (try wall(0, top + 0.5, 0)) * 0.9, "over their head")
        #expect(try wall(0, 2.2, tall) < (try wall(0, 2.2, 0)) * 0.3)
        #expect(try wall(0, 2.2, 1) > (try wall(0, 2.2, 0)) * 0.9, "and kneeling, they are out of the way of that")
    }

    /// In front of them, and on the fire's other side, there is none.
    @Test func aShadowFallsAwayFromTheFire() throws {
        let clearing = Clearing(), body = SIMD4(Clearing.floor + SIMD3(0, 0, 3), 1.75)
        clearing.stand(solid(), at: SIMD3(0, 0, 0), facing: SIMD3(0, 1, 0), size: 30)
        for spot in [SIMD3<Float>(0, 0, 1.8), SIMD3(0, 0, -3), SIMD3(2, 0, 3)] {
            let with = try firelight(clearing, spot, from: spot + SIMD3(0, 2, 0), body: body), without = try firelight(clearing, spot, from: spot + SIMD3(0, 2, 0))
            #expect(with > without * 0.95, "\(spot): \(with), \(without)")
        }
        let behind = SIMD3<Float>(0, 0, 4)
        #expect(try firelight(clearing, behind, from: behind + SIMD3(0, 2, 0), body: body) < (try firelight(clearing, behind, from: behind + SIMD3(0, 2, 0))) * 0.1)
    }

    /// **On their knees they are as wide down there as those are from their feet.** The shadow of whoever knelt at a fire began a step behind them.
    @Test func whoeverKneelsDarkensTheGroundTheyKneelOn() throws {
        let clearing = Clearing(), place = SIMD3<Float>(0, 0, 2)
        clearing.stand(solid(), at: .zero, facing: SIMD3(0, 1, 0), size: 30)
        /// How much of the light there is left on the ground that far from their middle.
        func light(_ away: SIMD3<Float>, _ tall: Float) throws -> Double {
            let spot = place + away, from = spot + SIMD3(0, 2, 0), body = SIMD4(Clearing.floor + place, tall)
            return try firelight(clearing, spot, from: from, body: body) / firelight(clearing, spot, from: from)
        }
        let kneeling: Float = 1.15, standing: Float = 1.75
        for away in [SIMD3<Float>(0.2, 0, 0.05), SIMD3(-0.2, 0, 0.05), SIMD3(0, 0, 0.22)] {
            let left = try light(away, kneeling)
            #expect(left < 0.35, "\(away): \(left)")
        }
        let beside = try light(SIMD3(0.2, 0, 0.05), standing), ahead = try light(SIMD3(0, 0, -0.45), kneeling)
        #expect(beside > 0.75, "whoever stands is no wider than their legs: \(beside)")
        #expect(ahead > 0.9, "and the fire is in front of them: \(ahead)")
    }

    /// **Nobody stands in their own light, and what is on their back does.** By night a bundle
    /// had bright seams in it, from a fire on the other side of whoever carried it. But when
    /// they turn round, there is nothing between the fire and what they carry, however close to
    /// them it lies.
    @Test func whatTheyCarryIsInTheirShadow() throws {
        let body = SIMD4(Clearing.floor + SIMD3(0, 0, 2), 1.75), high: Float = 1.2
        /// Something a hand's breadth behind them, looking at the fire.
        func lit(isLoad: Bool, facing: Double) throws -> Double {
            let spot = SIMD3(0, high, 2 - 0.17 * Float(cos(facing))), clearing = Clearing()
            clearing.belong(clearing.stand(solid(), at: spot, facing: SIMD3(0, 0, -1), size: 0.3), isLoad: isLoad)
            let from = spot - SIMD3(0, 0, 1)
            return try firelight(clearing, spot, from: from, body: body, facing: facing) / firelight(clearing, spot, from: from)
        }
        #expect(try lit(isLoad: true, facing: .pi) < 0.1, "the fire is in front of them")
        #expect(try lit(isLoad: true, facing: 0) > 0.9, "and now it is behind them")
        #expect(try lit(isLoad: false, facing: .pi) > 0.99)
    }

    /// A wall is as bright from one side as it is from the front, all the way to its
    /// edge. Darker there, and whoever stands beside a fire has a black outline.
    @Test func whatIsTurnedToTheFireIsBrightToItsVeryEdge() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(0, Firelight.height, 2)
        clearing.stand(solid(.init(white: 0.45, alpha: 1)), at: spot, facing: SIMD3(0, 0, -1), size: 4)
        let front = brightness(try clearing.see(spot, from: spot + SIMD3(0, 0.2, -1)))
        let side = brightness(try clearing.see(spot, from: spot + SIMD3(1, 0, -0.1)))
        #expect(side > front * 0.8, "\(side) from the side, \(front) from the front")
    }

    /// With the fire behind it, the top of a fold in somebody's clothes shines without
    /// end: it is seen edge-on, a pixel here and a pixel there, and is a row of
    /// sparks.
    @Test func aFoldWithAFireBehindItDoesNotGlint() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(0, Firelight.height - 0.1, 1.6), from = spot + SIMD3(0, 0.12, 2.4)
        clearing.stand(IslandLook.plain(.init(white: 0.05, alpha: 1), roughness: 0.35), at: spot, facing: SIMD3(0, 1, 0))
        func picture(_ fires: [SIMD4<Float>]) throws -> [SIMD3<Double>] { try clearing.photograph(spot, from: from, fires: fires, across: 200) }
        let lit = zip(try picture([Clearing.fire]), try picture([])).map { brightness($0 - $1) }
        #expect(lit.max() ?? 1 < 0.05, "\(lit.max() ?? 1)")
    }

    // MARK: - On water

    /// The whole of what is seen from there, with the fire and without it.
    private func water(_ clearing: Clearing, _ spot: SIMD3<Float>, from: SIMD3<Float>) throws -> (lit: SIMD3<Double>, dark: SIMD3<Double>) {
        func look(_ fires: [SIMD4<Float>]) throws -> SIMD3<Double> {
            let picture = try clearing.photograph(spot, from: from, fires: fires, across: 64)
            return picture.reduce(.zero, +) / Double(picture.count)
        }
        return (try look([Clearing.fire]), try look([]))
    }

    /// Foam is as white as anything on the beach, and is lit like it. Left out, it
    /// is a cold blue line round every fire by the sea.
    @Test func aFireLightsTheFoamBesideIt() throws {
        let edge = Clearing(deep: 0.12), seen = try water(edge, SIMD3(1.6, 0, 1.6), from: SIMD3(2.6, 1.6, 2.6)), added = seen.lit - seen.dark
        #expect(brightness(seen.lit) > brightness(seen.dark) * 2, "\(seen)")
        #expect(added.x > added.z * 3, "and by the fire, not by a lamp: \(added)")
    }

    /// Deep water has next to no colour of its own to light. What it has is a mirror:
    /// the flames lie on it in pieces, where you and they are at the same slant.
    @Test func aFireIsMirroredInTheWaterBesideIt() throws {
        let bay = Clearing(deep: 6)
        func added(_ spot: SIMD3<Float>, from: SIMD3<Float>) throws -> SIMD3<Double> {
            let seen = try water(bay, spot, from: from)
            return seen.lit - seen.dark
        }
        let across = try added(SIMD3(1.3, 0, 1.3), from: SIMD3(3.6, 1.5, 3.6)), away = try added(SIMD3(3.4, 0, 3.4), from: SIMD3(1.2, 1.5, 1.2))
        #expect(across.x > 0.02 && across.x > across.z * 2, "\(across)")
        #expect(across.x > away.x * 2, "\(across), \(away) with the fire behind them")
        // In pieces: a dull floor would be lit there too, but evenly.
        func dots(_ fires: [SIMD4<Float>]) throws -> [SIMD3<Double>] { try bay.photograph(SIMD3(1.3, 0, 1.3), from: SIMD3(3.6, 1.5, 3.6), fires: fires, across: 96) }
        let bits = zip(try dots([Clearing.fire]), try dots([])).map { brightness($0 - $1) }.sorted(), mean = bits.reduce(0, +) / Double(bits.count)
        #expect(bits[bits.count * 98 / 100] > mean * 8, "\(bits[bits.count * 98 / 100]) in the brightest places, \(mean) in all")
    }

    @Test func aFireLightsTheSpringBesideIt() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(1.8, 0, 1.8)
        try clearing.spring(at: spot)
        let seen = try water(clearing, spot, from: spot + SIMD3(0.7, 1.1, 0.7))
        #expect(seen.lit.x > seen.dark.x * 1.5, "\(seen)")
        #expect(seen.lit.x - seen.dark.x > (seen.lit.z - seen.dark.z) * 2, "\(seen)")
    }

    // MARK: - As much light as a picture has room for

    /// What no fire falls on is left exactly as the sky lit it, up to dry sand at
    /// noon, which is as bright as anything on the island.
    @Test(arguments: [0.4, 0.55, 0.65, 0.7]) func whatNoFireFallsOnIsLeftAlone(_ white: CGFloat) throws {
        let plain = SCNMaterial(), spot = SIMD3<Float>(0, 1, 0), over = SIMD3<Float>(0, 1, 1)
        plain.lightingModel = .physicallyBased
        plain.diffuse.contents = UIColor(white: white, alpha: 1)
        plain.roughness.contents = 0.7
        let bare = Clearing(), dressed = Clearing()
        bare.stand(plain, at: spot, facing: SIMD3(0, 0, 1))
        dressed.stand(solid(.init(white: white, alpha: 1)), at: spot, facing: SIMD3(0, 0, 1))
        let one = try bare.see(spot, from: over, hour: 0.36, fires: []), other = try dressed.see(spot, from: over, hour: 0.36, fires: [])
        #expect(brightness(one) > 0.1 && brightness(one) < 0.99)
        #expect(abs(brightness(one) - brightness(other)) < 0.012, "\(one), \(other)")
    }

    /// Nor is there anything to be seen, on bright sand at noon, of where the light of a
    /// fire stops.
    @Test func thereIsNoRimToTheFirelightByDay() throws {
        let clearing = Clearing()
        clearing.stand(solid(.init(white: 0.52, alpha: 1)), at: SIMD3(0, 0, 6), facing: SIMD3(0, 1, 0), size: 40)
        let last = SIMD3<Float>(0, 0, Firelight.reach - 0.4), over = last + SIMD3(0, 2, 0), glow = SIMD4(Clearing.fire.x, Clearing.fire.y, Clearing.fire.z, Firelight.byDay)
        let lit = try clearing.see(last, from: over, hour: 0.36, fires: [glow]), plain = try clearing.see(last, from: over, hour: 0.36, fires: [])
        #expect(brightness(plain) > 0.7 && brightness(plain) < 0.99, "\(plain)")
        #expect(abs(brightness(lit) - brightness(plain)) < 0.01, "\(lit) just inside it, \(plain) without a fire")
    }

    /// Whatever is drawn outdoors knows all it needs to from the start: that there is no fire,
    /// and how bright white is, which goes by the hour. It used to hear of both together with
    /// the first fires, and was drawn without them until then.
    @Test func aMaterialIsToldEverythingBeforeThereIsAFire() throws {
        let scene = SCNScene(), eye = SCNNode(), wall = IslandLook.plain(.gray, roughness: 1)
        let atmosphere = Atmosphere(scene: scene, terrain: Ground.flat(), ground: SCNMaterial(), in: .module)
        func white() -> Float { (wall.value(forKey: "outdoorLook") as? NSValue)?.scnVector4Value.x ?? 0 }
        eye.camera = SCNCamera()
        atmosphere.dress(wall)
        #expect(white() > 0)
        #expect((wall.value(forKey: "fires") as? NSValue)?.scnMatrix4Value.m14 == 0)
        for hour in [0.36, 0.86] {
            atmosphere.apply(timeOfDay: hour, seconds: 0, clouds: 0, camera: eye)
            let open = try #require(eye.camera?.exposureOffset)
            #expect(abs(white() - exp2(-Float(open))) < 1e-4, "\(white()) at \(hour), and the camera is open by \(open)")
        }
    }

    /// And what is far too bright for it is still the colour it is.
    @Test func whatDoesNotFitKeepsItsColour() throws {
        let clearing = Clearing(), spot = SIMD3<Float>(0, Firelight.height, 1)
        clearing.stand(solid(.white), at: spot, facing: SIMD3(0, 0, -1))
        let glare = SIMD4(Clearing.fire.x, Clearing.fire.y, Clearing.fire.z, Firelight.byNight * 6)
        let seen = try clearing.see(spot, from: spot - SIMD3(0, 0, 0.6), fires: [glare])
        #expect(seen.x > 0.9)
        #expect(seen.y < seen.x * 0.95 && seen.z < seen.y * 0.8, "\(seen)")
    }

    // MARK: - Which fires

    /// There is room for three, and the ones that count are the ones you are near.
    @Test func theNearestThreeAreTheOnesThatShine() {
        let fires = [40, 5, 90, 20, 10].map { SIMD4<Float>($0, 0, 0, 1) }
        let light = Firelight(fires: fires, seenFrom: .zero, body: .zero)
        #expect(light.fires.map(\.x) == [5, 10, 20])
        #expect(Firelight(fires: [], seenFrom: .zero, body: .zero).fires.isEmpty)
    }
}
