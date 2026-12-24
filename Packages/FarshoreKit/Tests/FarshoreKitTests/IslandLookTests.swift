import Foundation
import SceneKit
import Testing
import UIKit
@testable import FarshoreKit

/// The look is mostly art, but the parts of it that are *settings* are cheap to
/// pin and expensive to lose: ground silently missing one of its sheets looks
/// merely "a bit flat", which nobody files a bug about.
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
