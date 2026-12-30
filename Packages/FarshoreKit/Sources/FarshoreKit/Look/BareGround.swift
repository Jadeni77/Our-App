import Metal
import SceneKit

/// Where nothing grows any more because somebody has been at the ground, for the shaders that make grass: a picture with a dot for every point
/// of `Earthwork`.
///
/// How high the ground is does not say so. A hole that has been filled is as high as the meadow round it, and as bare as any.
final class BareGround {
    let picture: SCNMaterialProperty
    private let dots: MTLTexture?

    /// Nothing is marked in it so far.
    init(for terrain: Terrain) {
        let wide = terrain.field.width * Earthwork.fine, deep = terrain.field.depth * Earthwork.fine
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: wide, height: deep, mipmapped: false)
        shape.usage = .shaderRead
        let dots = Textures.device?.makeTexture(descriptor: shape)
        [UInt8](repeating: 0, count: wide * deep).withUnsafeBytes { none in
            dots?.replace(region: MTLRegionMake2D(0, 0, wide, deep), mipmapLevel: 0, withBytes: none.baseAddress!, bytesPerRow: wide)
        }
        self.dots = dots
        picture = SCNMaterialProperty(contents: dots as Any)
    }

    func mark(_ cells: some Sequence<CellIndex>, as earth: Earthwork) {
        guard let dots else { return }
        let fine = Earthwork.fine
        for cell in cells where cell.x >= 0 && cell.z >= 0 && (cell.x + 1) * fine <= dots.width && (cell.z + 1) * fine <= dots.height {
            let plot = earth.plots[cell], there = (0..<16).map { n -> UInt8 in (plot?[n] ?? Earthwork.untouched) == Earthwork.untouched ? 0 : 255 }
            dots.replace(region: MTLRegionMake2D(cell.x * fine, cell.z * fine, fine, fine), mipmapLevel: 0, withBytes: there, bytesPerRow: fine)
        }
    }
}
