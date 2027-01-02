import SceneKit
import simd

/// Where something has come down in the sea, or out of it: rings on it, and drops in the air.
final class Splashes: SCNNode {
    private(set) var ripples = Ripples()
    let sprays = (0..<4).map { _ in Spray() }
    private var next = 0

    override init() {
        super.init()
        for spray in sprays { addChildNode(spray.node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameters:
    ///   - hard: 0 to 1. Something that hardly moves the water throws nothing up.
    ///   - sea: how high it stands there.
    func rise(from place: SIMD2<Double>, hard: Double, sea: Double) {
        ripples.spread(from: place, hard: hard)
        guard hard > Self.least else { return }
        sprays[next].rise(from: SIMD3(Float(place.x), Float(sea), Float(place.y)), hard: Float(hard), wide: 0.04 + 0.10 * Float(hard))
        next = (next + 1) % sprays.count
    }
    static let least = 0.15

    func step(_ seconds: Double) {
        ripples.step(seconds)
        for spray in sprays { spray.step(seconds) }
    }

    func rehearse(at place: SIMD3<Float>) {
        for spray in sprays { spray.rehearse(at: place) }
    }
}
