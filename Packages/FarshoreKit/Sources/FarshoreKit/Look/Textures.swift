import Foundation
import Metal
import MetalKit
import os
import SceneKit

/// Pictures from the bundle, as the GPU wants them.
///
/// Loaded by hand rather than handed to SceneKit as images, because a custom
/// shader has to know whether a texture is *colour* or *data*: SceneKit treats
/// every image as colour and bends it accordingly, which quietly ruins a
/// normal map or a noise field and leaves it looking almost right.
enum Textures {
    static let device = MTLCreateSystemDefaultDevice()
    private static let log = Logger(subsystem: "FarshoreKit", category: "Textures")
    /// What has been read once is there for every island that comes after it: nobody changes a picture.
    private static let cache = OSAllocatedUnfairLock<[String: MTLTexture]>(uncheckedState: [:])

    static func color(_ name: String, _ ext: String = "jpg", in bundle: Bundle = .module) -> Any? {
        load(name, ext, isColor: true, in: bundle)
    }

    static func data(_ name: String, _ ext: String = "jpg", in bundle: Bundle = .module) -> Any? {
        load(name, ext, isColor: false, in: bundle)
    }

    private static func load(_ name: String, _ ext: String, isColor: Bool, in bundle: Bundle) -> MTLTexture? {
        if let held = cache.withLockUnchecked({ $0[name] }) { return held }
        guard let device, let url = bundle.url(forResource: name, withExtension: ext) else {
            log.error("no picture called \(name, privacy: .public).\(ext, privacy: .public)")
            return nil
        }
        do {
            let texture = try MTKTextureLoader(device: device).newTexture(URL: url, options: [
                .SRGB: isColor, .generateMipmaps: true,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue,
                .textureStorageMode: MTLStorageMode.private.rawValue])
            cache.withLockUnchecked { $0[name] = texture }
            return texture
        } catch {
            log.error("could not load \(name, privacy: .public): \(error.localizedDescription)")
            return nil
        }
    }

    /// Several pictures as one texture with layers. A SceneKit material may
    /// carry eight textures of its own and no more, and the ground alone wants
    /// that many.
    static func layers(_ names: [String], isColor: Bool, in bundle: Bundle) -> MTLTexture? {
        let all = names.joined(separator: "+")
        if let held = cache.withLockUnchecked({ $0[all] }) { return held }
        let pictures = names.compactMap { load($0, "jpg", isColor: isColor, in: bundle) }
        guard let first = pictures.first, pictures.count == names.count,
              pictures.allSatisfy({ $0.width == first.width && $0.height == first.height && $0.pixelFormat == first.pixelFormat })
        else { return nil }
        let shape = MTLTextureDescriptor()
        shape.textureType = .type2DArray
        shape.pixelFormat = first.pixelFormat
        shape.width = first.width
        shape.height = first.height
        shape.mipmapLevelCount = first.mipmapLevelCount
        shape.arrayLength = pictures.count
        shape.usage = .shaderRead
        shape.storageMode = .private
        guard let stack = device?.makeTexture(descriptor: shape),
              let commands = device?.makeCommandQueue()?.makeCommandBuffer(),
              let copy = commands.makeBlitCommandEncoder() else { return nil }
        for (layer, picture) in pictures.enumerated() {
            copy.copy(from: picture, sourceSlice: 0, sourceLevel: 0, to: stack, destinationSlice: layer,
                      destinationLevel: 0, sliceCount: 1, levelCount: first.mipmapLevelCount)
        }
        copy.endEncoding()
        commands.commit()
        cache.withLockUnchecked { held in
            names.forEach { held[$0] = nil }
            held[all] = stack
        }
        return stack
    }

    /// One tall picture, cut into equal squares and stacked as layers.
    static func stack(_ name: String, _ ext: String, layers: Int, isColor: Bool, in bundle: Bundle) -> MTLTexture? {
        let cut = "\(name)/\(layers)"
        if let held = cache.withLockUnchecked({ $0[cut] }) { return held }
        guard let device, let tall = load(name, ext, isColor: isColor, in: bundle) else { return nil }
        let shape = MTLTextureDescriptor()
        shape.textureType = .type2DArray
        shape.pixelFormat = tall.pixelFormat
        shape.width = tall.width
        shape.height = tall.height / layers
        shape.mipmapLevelCount = Int(log2(Double(max(shape.width, shape.height)))) + 1
        shape.arrayLength = layers
        shape.usage = .shaderRead
        shape.storageMode = .private
        guard let stack = device.makeTexture(descriptor: shape),
              let commands = device.makeCommandQueue()?.makeCommandBuffer(),
              let copy = commands.makeBlitCommandEncoder() else { return nil }
        for layer in 0..<layers {
            copy.copy(from: tall, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: layer * shape.height, z: 0),
                      sourceSize: MTLSize(width: shape.width, height: shape.height, depth: 1),
                      to: stack, destinationSlice: layer, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        copy.generateMipmaps(for: stack)
        copy.endEncoding()
        commands.commit()
        cache.withLockUnchecked { ($0[name], $0[cut]) = (nil, stack) }
        return stack
    }

    /// The island's heights, for shaders that need to know how deep the water
    /// is or how high the ground.
    static func heights(of field: HeightField) -> MTLTexture? {
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: field.width,
                                                             height: field.depth, mipmapped: false)
        shape.usage = .shaderRead
        guard let texture = device?.makeTexture(descriptor: shape) else { return nil }
        field.samples.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, field.width, field.depth), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: field.width * 2)
        }
        return texture
    }

    static func property(_ contents: Any?) -> SCNMaterialProperty {
        let property = SCNMaterialProperty(contents: contents as Any)
        property.wrapS = .repeat
        property.wrapT = .repeat
        property.mipFilter = .linear
        property.maxAnisotropy = 8
        return property
    }
}
