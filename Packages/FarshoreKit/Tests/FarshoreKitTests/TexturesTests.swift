import Metal
import SceneKit
import Testing
@testable import FarshoreKit

/// **What has been read once is there for every island that comes after it.** The pictures of the ground, the trees and the rocks are most of
/// what an island is made of, and nobody changes them. Reading them anew for each island took a third of the time of all tests together.
@MainActor @Suite struct TexturesTests {
    @Test func picturesAreLaidOnTopOfEachOtherOnce() throws {
        let names = ["sand", "grass", "soil", "rock"].map { "ground-" + $0 }
        let one = try #require(Textures.layers(names, isColor: true, in: .module)), again = try #require(Textures.layers(names, isColor: true, in: .module))
        #expect(one === again && one.arrayLength == 4)
        // The same ones the other way round are another picture.
        let turned = try #require(Textures.layers(names.reversed(), isColor: true, in: .module))
        #expect(turned !== one)
    }

    @Test func aTallPictureIsCutUpOnce() throws {
        let one = try #require(Textures.stack("stone", "jpg", layers: 3, isColor: true, in: .module)), again = try #require(Textures.stack("stone", "jpg", layers: 3, isColor: true, in: .module))
        #expect(one === again && again.arrayLength == 3 && again.width == again.height)
    }

    /// The island is made of the very same ones.
    @Test func allIslandsHaveTheSamePictures() throws {
        let terrain = WildlifeTests.island.terrain
        func pictures() throws -> [ObjectIdentifier] {
            let props = try #require(Props(terrain: terrain, in: .module)), ground = IslandLook.groundMaterial(for: terrain, in: .module)
            let all = [props.leaves, props.pictures, props.noise, props.ripples] + ["gColors", "gShapes", "gNoise", "gCover"].compactMap { ground.value(forKey: $0) as? SCNMaterialProperty }
            return try all.map { ObjectIdentifier(try #require($0.contents as? MTLTexture)) }
        }
        let one = try pictures()
        #expect(try one.count == 8 && one == pictures())
    }
}
