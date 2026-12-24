import Metal
import simd
import Testing

/// What a line of the shaders says for each of those spots, asked of the graphics chip
/// itself and not read off a picture.
///
/// - Parameters:
///   - question: it may ask about `spot`, and `picture` if there is one.
///   - shader: what else it takes to answer.
func answers(to question: String, at spots: [SIMD2<Float>], from shader: String, picture: MTLTexture? = nil) throws -> [Float] {
    let device = try #require(MTLCreateSystemDefaultDevice()), library = try device.makeLibrary(source: """
    #include <metal_stdlib>
    using namespace metal;
    \(shader)
    kernel void ask(\(picture == nil ? "" : "texture2d<float> picture [[texture(0)]], ")const device float2 *spots [[buffer(0)]],
                    device float *answers [[buffer(1)]], uint i [[thread_position_in_grid]]) {
        float2 spot = spots[i];
        answers[i] = \(question);
    }
    """, options: nil)
    let asked = try #require(device.makeBuffer(bytes: spots, length: spots.count * MemoryLayout<SIMD2<Float>>.stride))
    let answered = try #require(device.makeBuffer(length: spots.count * MemoryLayout<Float>.stride))
    let commands = try #require(device.makeCommandQueue()?.makeCommandBuffer()), encoder = try #require(commands.makeComputeCommandEncoder())
    encoder.setComputePipelineState(try device.makeComputePipelineState(function: try #require(library.makeFunction(name: "ask"))))
    if let picture { encoder.setTexture(picture, index: 0) }
    encoder.setBuffer(asked, offset: 0, index: 0)
    encoder.setBuffer(answered, offset: 0, index: 1)
    encoder.dispatchThreads(MTLSize(width: spots.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1))
    encoder.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    return Array(UnsafeBufferPointer(start: answered.contents().bindMemory(to: Float.self, capacity: spots.count), count: spots.count))
}
