import Foundation
import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import FarshoreKit

/// The look is mostly art, but the parts of it that are *settings* are cheap to
/// pin and expensive to lose: ground silently missing one of its sheets looks
/// merely "a bit flat", which nobody files a bug about.
///
/// On the main thread, as everything here that makes shapes. What can happen on others is said in
/// `OffMainFrames.run`.
@MainActor
struct IslandLookTests {
    private func sheet(_ material: SCNMaterial, _ name: String) -> Any? {
        (material.value(forKey: name) as? SCNMaterialProperty)?.contents
    }

    @Test func theGroundHasEverySheetItIsPaintedFrom() {
        let terrain = Terrain(field: HeightField(width: 2, depth: 2, samples: [0, 0, 0, 0] as [UInt16]), definition: .farshore02)
        let ground = IslandLook.groundMaterial(for: terrain, in: .module)
        #expect(ground.lightingModel == .physicallyBased)
        for name in ["gColors", "gShapes", "gNoise", "gCover"] { #expect(sheet(ground, name) != nil, "\(name)") }
    }

    /// Whatever stands outdoors fades into the same sky the dome draws. One
    /// material that does not is a black cut-out on the horizon at dusk.
    @Test func everythingOutdoorsFadesIntoTheDistance() {
        #expect(IslandLook.plain(.red, roughness: 1).shaderModifiers?[.fragment] == Shaders.outdoors)
        let dressed = IslandLook.outdoors(SCNMaterial(), surface: "a", geometry: "b").shaderModifiers
        #expect(dressed == [.fragment: Shaders.outdoors, .surface: "a", .geometry: "b"])
    }

    /// Grass stands on it, and foam ends where it comes out of the water. So what the
    /// shaders take for the ground has to be the ground, all over the island and not
    /// only in the middle of it.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "nothing here to ask"))
    func theShadersHaveTheGroundWhereItIs() throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let along = stride(from: 0.25, to: terrain.extent, by: 7.3), spots = along.flatMap { x in along.map { z in SIMD2(Float(x), Float(z)) } }
        let answers = try answers(to: "fsHeight(picture, spot, \(terrain.extent), \(terrain.definition.heightScale))", at: spots,
                                  from: Shaders.heights, picture: try #require(Textures.heights(of: terrain.field)))
        // A graphics chip counts in two hundred and fifty-sixths between one point and
        // the next, which on a cliff is a few centimetres.
        var worst = (off: 0.0, at: SIMD2<Float>.zero)
        for (spot, answer) in zip(spots, answers) {
            let off = abs(Double(answer) - terrain.height(atX: Double(spot.x), z: Double(spot.y)))
            if off > worst.off { worst = (off, spot) }
        }
        #expect(worst.off < 0.05, "\(worst)")
    }

    /// And none of them has a reading of its own beside that one.
    @Test func noShaderReadsTheHeightsByItself() {
        for shader in [Shaders.sea, Shaders.seaSwell, Shaders.bladeShape, Shaders.flowerShape] {
            let rest = shader.replacingOccurrences(of: Shaders.heights, with: ""), pictures = Set(rest.matches(of: /fsHeight\((\w+),/).map { String($0.1) })
            #expect(!pictures.isEmpty)
            for picture in pictures { #expect(!rest.contains("\(picture).sample(") && !rest.contains("\(picture).read("), "\(picture)") }
        }
    }

    /// **The hour decides the exposure, never the picture.** Auto-exposure is
    /// there to cancel changes in brightness, and nightfall is one; it is on
    /// unless it is turned off, so "somebody deleted the line" and "nobody ever
    /// wrote it" look the same from here.
    @Test func theCameraDoesNotUndoNightfall() {
        let camera = SCNCamera()
        #expect(camera.wantsExposureAdaptation)
        IslandLook.configure(camera: camera)
        #expect(!camera.wantsExposureAdaptation)
        #expect(camera.wantsHDR)
        #expect(camera.bloomIntensity > 0)
    }

    /// The far end of the view is past the horizon, or the sea has an edge.
    @Test func theCameraSeesToTheHorizon() {
        let camera = SCNCamera()
        IslandLook.configure(camera: camera)
        #expect(camera.zFar > 5000)
        #expect(camera.zNear < 0.3)
    }
}
