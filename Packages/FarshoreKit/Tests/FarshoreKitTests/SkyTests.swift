import Metal
import SceneKit
import Testing
import UIKit
@testable import FarshoreKit

/// The sky at night, photographed.
@MainActor
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to draw with"))
struct SkyTests {
    /// How bright it is in each square of a picture, with the stars left out.
    private struct Seen {
        static let squares = 32, dots = 8
        let bright: [Double]
        /// Dots that stand out from the square they are in.
        var stars = 0

        subscript(_ x: Int, _ y: Int) -> Double { bright[y * Self.squares + x] }

        /// What is left once everything that is wider than a few squares is taken away.
        var fine: Seen {
            func around(_ x: Int, _ y: Int) -> Double {
                let near = (-3...3).flatMap { dy in (-3...3).map { (x + $0, y + dy) } }.filter { (0..<Self.squares).contains($0.0) && (0..<Self.squares).contains($0.1) }
                return near.map { self[$0.0, $0.1] }.reduce(0, +) / Double(near.count)
            }
            return Seen(bright: (0..<Self.squares * Self.squares).map { bright[$0] - around($0 % Self.squares, $0 / Self.squares) })
        }

        /// How much it changes from one square to the next, that way.
        func change(_ dx: Int, _ dy: Int) -> Double {
            var sum = 0.0
            for y in 0..<Self.squares - dy {
                for x in 0..<Self.squares - dx { sum += abs(self[x + dx, y + dy] - self[x, y]) }
            }
            return sum
        }
    }

    /// Looking that way, that far up, in the middle of a night without a cloud.
    private func look(_ heading: Float, up: Float) throws -> Seen {
        let scene = SCNScene(), eye = SCNNode(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        let atmosphere = Atmosphere(scene: scene, terrain: Ground.flat(), ground: SCNMaterial(), in: .module)
        eye.camera = SCNCamera()
        IslandLook.configure(camera: eye.camera!)
        eye.camera?.vignettingIntensity = 0
        eye.camera?.bloomIntensity = 0
        eye.camera?.fieldOfView = 44
        eye.simdPosition = SIMD3(0, 60, 0)
        // Along (sin, cos), which is half a turn from where SceneKit starts.
        eye.simdOrientation = simd_quatf(angle: heading + .pi, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: up, axis: SIMD3(1, 0, 0))
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
        atmosphere.apply(timeOfDay: 0.86, seconds: 0, clouds: 0, camera: eye)
        for material in scene.rootNode.childNodes(passingTest: { node, _ in node.geometry != nil }).flatMap({ $0.geometry!.materials }) {
            if let lit = (material.value(forKey: "skyLit") as? NSValue)?.scnVector4Value { material.setValue(NSValue(scnVector4: SCNVector4(lit.x, lit.y, lit.z, 0)), forKey: "skyLit") }
        }
        let across = Seen.squares * Seen.dots, size = CGSize(width: across, height: across)
        let image = try #require(renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage)
        var bytes = [UInt8](repeating: 0, count: across * across * 4)
        CGContext(data: &bytes, width: across, height: across, bitsPerComponent: 8, bytesPerRow: across * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
        var stars = 0
        let bright = (0..<Seen.squares * Seen.squares).map { square -> Double in
            let left = square % Seen.squares * Seen.dots, top = square / Seen.squares * Seen.dots
            let dots = (0..<Seen.dots * Seen.dots).map { dot -> Int in
                let at = ((top + dot / Seen.dots) * across + left + dot % Seen.dots) * 4
                return Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2])
            }
            // A star is a dot or two, so the one in the middle is never part of one.
            let middle = dots.sorted()[dots.count / 2]
            // The band is cloudy, and that is not a star: one stands out by an eighth
            // of all there is.
            stars += dots.count { $0 > middle + 96 }
            return Double(middle) / 765
        }
        return Seen(bright: bright, stars: stars)
    }

    /// Toward where the Milky Way goes down behind the island.
    private static let down: Float = 0.96

    /// It is as finely drawn low down as it is overhead. Drawn by which way it is and
    /// not how high up, it is a curtain of streaks from there to the horizon.
    @Test func theMilkyWayIsNotACurtain() throws {
        let low = try look(Self.down, up: 0.45).fine
        let across = low.change(1, 0), up = low.change(0, 1)
        #expect(across > 0.5, "or there is nothing there: \(across)")
        #expect(up > across * 0.7 && up < across * 1.4, "\(up) going up, \(across) going across: \(up / across)")
    }

    /// It is made of stars, most of them too small to be seen one by one.
    @Test func theMilkyWayIsFullOfStars() throws {
        let inIt = try look(Self.down, up: 0.45), beside = try look(Self.down + 1.6, up: 0.45)
        func average(_ seen: Seen) -> Double { seen.bright.reduce(0, +) / Double(seen.bright.count) }
        #expect(average(inIt) > average(beside) * 1.1, "\(average(inIt)), \(average(beside)) beside it")
        #expect(beside.stars > 40, "\(beside.stars): or it is not a clear night")
        #expect(inIt.stars > beside.stars * 6 / 5, "\(inIt.stars), \(beside.stars) beside it")
    }
}
