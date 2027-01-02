import Foundation
import Metal
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// Rings on the sea and drops in the air, where something has come down in it.
@MainActor
struct SplashesTests {
    // MARK: - Rings

    /// The last ones are kept, each of them gets older, and at some time there is nothing left of it.
    @Test func thereIsRoomForSoManyOfThem() {
        var ripples = Ripples()
        #expect(ripples.columns == [simd_float4x4(), simd_float4x4()])
        for n in 0..<10 {
            ripples.step(0.1)
            ripples.spread(from: SIMD2(Double(n), 5), hard: 0.5)
        }
        #expect(ripples.all.map(\.at.x) == [9, 8, 7, 6, 5, 4, 3, 2])
        let first = ripples.columns[0].columns.1, last = ripples.columns[1].columns.3
        #expect(simd_distance(first, SIMD4(8, 5, 0.1, 0.5)) < 1e-5 && simd_distance(last, SIMD4(2, 5, 0.7, 0.5)) < 1e-5, "\(first), \(last)")
        ripples.step(Ripples.life - 0.35)
        #expect(ripples.all.map(\.at.x) == [9, 8, 7, 6])
        ripples.step(1)
        #expect(ripples.all.isEmpty && ripples.columns == [simd_float4x4(), simd_float4x4()])
    }

    /// What the sea makes of the ring that is the nth of them, at so many places.
    private func rings(_ n: Int = 0, hard: Double = 1, age: Double, _ what: String, at spots: [SIMD2<Float>]) throws -> [Float] {
        let none = "float4(0.0, 0.0, 9.0, 0.00001)", one = "float4(10.0, 20.0, \(age), \(hard))", all = (0..<8).map { $0 == n ? one : none }
        return try answers(to: "fsRings(spot, float4x4(\(all[0..<4].joined(separator: ", "))), float4x4(\(all[4..<8].joined(separator: ", "))))\(what)", at: spots, from: Shaders.rings)
    }

    private func steep(age: Double, at spots: [SIMD2<Float>]) throws -> [Float] {
        let (x, y) = (try rings(age: age, ".x", at: spots), try rings(age: age, ".y", at: spots))
        return zip(x, y).map { simd_length(SIMD2($0, $1)) }
    }

    /// **A ring goes out and gets lower**, and where it has not got to yet the sea is as it was. All round it is the same, and it slopes toward its middle or away from it.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to ask")) func aRingGoesOut() throws {
        let far = (1...150).map { Float($0) * 0.02 }
        var fronts: [Float] = [], heights: [Float] = []
        for age in [0.2, 0.7, 1.4, 2.2] {
            let ways = [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(-0.6, 0.8)], spots = ways.map { way in far.map { SIMD2(10, 20) + way * $0 } }
            let (x, y) = (try rings(age: age, ".x", at: spots[0]), try rings(age: age, ".y", at: spots[0]))
            let all = try spots.map { try steep(age: age, at: $0) }
            #expect(zip(all[0], all[1]).allSatisfy { abs($0 - $1) < 0.01 } && zip(all[0], all[2]).allSatisfy { abs($0 - $1) < 0.01 }, "it is not round")
            #expect(y.allSatisfy { abs($0) < 1e-4 } && x.contains { $0 > 0.01 } && x.contains { $0 < -0.01 }, "it slopes to the side")
            let most = try #require(all[0].max()), at = try #require(all[0].firstIndex(of: most))
            (fronts, heights) = (fronts + [far[at]], heights + [most])
            let ahead = zip(far, all[0]).filter { $0.0 > far[at] + 0.55 }.map(\.1)
            #expect(ahead.allSatisfy { $0 < 0.005 }, "\(ahead.max() ?? 0) where it has not got to")
        }
        #expect(zip(fronts, fronts.dropFirst()).allSatisfy { $1 > $0 + 0.15 } && fronts[3] < 1.5, "\(fronts) m")
        #expect(zip(heights, heights.dropFirst()).allSatisfy { $1 < $0 * 0.8 } && heights[0] > 0.25 && heights[3] < 0.06, "\(heights)")
    }

    /// There is room for eight, and every one of them is drawn. Something heavy leaves froth where it came down, and something light does not.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to ask")) func allOfThemAreDrawn() throws {
        let spots = (1...40).map { SIMD2<Float>(10 + Float($0) * 0.02, 20) }, first = try rings(0, age: 0.5, ".x", at: spots)
        for n in 1..<8 {
            let other = try rings(n, age: 0.5, ".x", at: spots)
            #expect(zip(first, other).allSatisfy { abs($0 - $1) < 1e-3 }, "the one after \(n) others")
        }
        let (heavy, light) = (try rings(hard: 1, age: 0.1, ".z", at: [SIMD2(10, 20), SIMD2(11.5, 20)]), try rings(hard: 0.2, age: 0.1, ".z", at: [SIMD2(10, 20)]))
        #expect(heavy[0] > 0.7 && heavy[1] < 0.01 && light[0] == 0, "\(heavy), \(light)")
        let later = try rings(hard: 1, age: 2, ".z", at: [SIMD2(10, 20)])
        #expect(later[0] < 0.1)
        #expect(Shaders.sea.contains(Shaders.rings), "the sea is drawn without them")
    }

    // MARK: - Drawn

    /// A bay that is a metre deep, and what somebody sees of it.
    @MainActor private struct Bay {
        static let level = 50.0
        let scene = SCNScene(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), eye = SCNNode(), atmosphere: Atmosphere, splashes = Splashes(), size: CGSize
        init(from place: SIMD3<Float>, to other: SIMD3<Float>, high: Double = 300) {
            size = CGSize(width: high * 4 / 3, height: high)
            let terrain = Ground.drawn(seaLevel: Self.level) { _, _ in Self.level - 1 }, ground = IslandLook.groundMaterial(for: terrain, in: .module)
            atmosphere = Atmosphere(scene: scene, terrain: terrain, ground: ground, in: .module)
            splashes.sprays.map(\.paint).forEach(atmosphere.lightPool)
            eye.camera = SCNCamera()
            IslandLook.configure(camera: eye.camera!)
            eye.simdPosition = place
            eye.simdLook(at: other)
            for node in [eye, splashes, TerrainNode(terrain: terrain, material: ground)] { scene.rootNode.addChildNode(node) }
            (renderer.scene, renderer.pointOfView) = (scene, eye)
            atmosphere.apply(timeOfDay: 0.36, seconds: 3, clouds: 0, camera: eye)
            atmosphere.light(by: Firelight(fires: [], seenFrom: eye.simdPosition, body: .zero))
        }
        func picture() throws -> [UInt8] {
            SCNTransaction.flush()
            let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage), (wide, high) = (Int(size.width), Int(size.height))
            var bytes = [UInt8](repeating: 0, count: wide * high * 4)
            CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
            return bytes
        }
        /// Where the two are not the same: in dots from the middle of the picture, to the right and up.
        func changes(_ one: [UInt8], _ other: [UInt8]) -> [SIMD2<Double>] {
            let wide = Int(size.width)
            var all: [SIMD2<Double>] = []
            for dot in 0..<one.count / 4 {
                var change = 0
                for colour in dot * 4..<dot * 4 + 3 { change += abs(Int(one[colour]) - Int(other[colour])) }
                let right = Double(dot % wide) + 0.5 - Double(size.width) / 2, up = Double(size.height) / 2 - Double(dot / wide) - 0.5
                if change > 24 { all.append(SIMD2(right, up)) }
            }
            return all
        }
    }

    /// **Whoever stands on the beach sees the rings**, and the sea beside them is as it was.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with")) func whoeverIsThereSeesTheRings() throws {
        let level = Float(Bay.level), bay = Bay(from: SIMD3(32, level + 2, 38), to: SIMD3(32, level, 32), high: 900), before = try bay.picture()
        bay.splashes.rise(from: SIMD2(32, 32), hard: 0.1, sea: Bay.level)
        for _ in 0..<24 { bay.splashes.step(1.0 / 60) }
        bay.atmosphere.spread(bay.splashes.ripples)
        let seen = bay.changes(before, try bay.picture()), wide = (seen.map { abs($0.x) }.max() ?? 0), metre = 450 / tan(Double(bay.eye.camera!.fieldOfView) / 2 * .pi / 180) / Double(40).squareRoot()
        #expect(seen.count > 150, "\(seen.count) dots")
        #expect(wide / metre > 0.15 && wide / metre < 0.6, "\(wide / metre) m to either side")
    }

    /// The sea is a mirror, and a ring bends what is seen in it. That is all there is to see of one that has no side in the sun, as by night or with the sun high up.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with")) func aRingBendsWhatIsSeenInTheSea() throws {
        let level = Float(Bay.level), bay = Bay(from: SIMD3(32, level + 2, 38), to: SIMD3(32, level, 32), high: 900)
        func sunIsOverhead() {
            bay.scene.rootNode.enumerateHierarchy { node, _ in
                for paint in node.geometry?.materials ?? [] where paint.value(forKey: "seaKey") != nil {
                    paint.setValue(NSValue(scnVector4: SCNVector4(0, 1, 0, 0)), forKey: "seaKey")
                    paint.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "seaKeyColor")
                }
            }
        }
        sunIsOverhead()
        let before = try bay.picture()
        bay.splashes.rise(from: SIMD2(32, 32), hard: 0.1, sea: Bay.level)
        for _ in 0..<24 { bay.splashes.step(1.0 / 60) }
        bay.atmosphere.spread(bay.splashes.ripples)
        sunIsOverhead()
        let seen = bay.changes(before, try bay.picture())
        #expect(seen.count > 40, "\(seen.count) dots")
    }

    /// **Drops fly up and come down again.** The harder it was the higher they get, none of them is seen under the sea, and something light throws none up.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with")) func dropsFlyUp() throws {
        let level = Float(Bay.level)
        func heights(hard: Double, after seconds: Double) throws -> [Double] {
            let bay = Bay(from: SIMD3(32, level + 0.3, 35), to: SIMD3(32, level + 0.3, 32)), before = try bay.picture()
            bay.splashes.rise(from: SIMD2(32, 32), hard: hard, sea: Bay.level)
            // The rings are not what this is about.
            for _ in 0..<Int((seconds * 60).rounded()) { bay.splashes.step(1.0 / 60) }
            let metre = 150 / tan(Double(bay.eye.camera!.fieldOfView) / 2 * .pi / 180) / 3
            return bay.changes(before, try bay.picture()).map { 0.3 + $0.y / metre }
        }
        let (soon, later, low, last) = (try heights(hard: 1, after: 0.05), try heights(hard: 1, after: 0.3), try heights(hard: 0.3, after: 0.3), try heights(hard: 1, after: Spray.life + 0.05))
        #expect(soon.count > 20 && (soon.max() ?? 0) < 0.25, "\(soon.count) dots, up to \(soon.max() ?? 0) m")
        #expect((later.max() ?? 0) > 0.30 && (later.max() ?? 9) < 0.62, "up to \(later.max() ?? 0) m")
        #expect((low.max() ?? 0) < 0.22 && low.count < later.count, "up to \(low.max() ?? 0) m, \(low.count) and \(later.count) dots")
        // And there are fewer of them.
        let (few, many) = (try heights(hard: 0.3, after: 0.15), try heights(hard: 1, after: 0.15))
        #expect(few.count * 3 < many.count * 1, "\(few.count) and \(many.count) dots")
        #expect((soon + later + low).allSatisfy { $0 > -0.06 }, "\((soon + later + low).min() ?? 0) m over the sea")
        #expect(last.isEmpty, "\(last.count) dots are still there")
        let none = try heights(hard: Splashes.least, after: 0.1)
        #expect(none.isEmpty, "\(none.count) dots")
    }

    /// There is room for four at a time, and then the first one goes.
    @Test func eachOfThemHasItsOwn() {
        let splashes = Splashes()
        for n in 0..<5 {
            splashes.rise(from: SIMD2(Double(n), 0), hard: 0.5, sea: 7)
            splashes.step(0.01)
        }
        let there = splashes.sprays.filter { !$0.node.isHidden }.map(\.node.simdPosition).sorted { $0.x < $1.x }
        #expect(there == [1, 2, 3, 4].map { SIMD3(Float($0), 7, 0) })
        #expect(splashes.ripples.all.count == 5)
        for _ in 0..<120 { splashes.step(1.0 / 30) }
        #expect(splashes.sprays.allSatisfy(\.node.isHidden) && splashes.ripples.all.isEmpty)
    }
}
