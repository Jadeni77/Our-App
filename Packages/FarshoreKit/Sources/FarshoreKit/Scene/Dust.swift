import SceneKit

/// Dust, where something heavy has come down.
final class Dust: SCNNode {
    private var puffs: [(puff: Puff, hard: Float)] = []
    private var next = 0
    private let paint = Puff.paint()
    /// Seconds until the last of it is gone.
    private static let life = 2.4

    override init() {
        super.init()
        puffs = (0..<16).map { _ in (Puff(paint), 0) }
        for each in puffs { addChildNode(each.puff.node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// From each of those places on the ground, and more of it the harder it was hit, 0 to 1.
    func rise(from places: [SIMD3<Float>], hard: Float) {
        for (n, place) in places.enumerated() {
            let way = Float(n) * 2.4
            (puffs[next].puff.age, puffs[next].puff.from, puffs[next].puff.toward, puffs[next].hard) = (0, place, SIMD3(sin(way), 0, cos(way)), hard)
            puffs[next].puff.cloud.eulerAngles.z += 2.1
            next = (next + 1) % puffs.count
        }
    }

    /// One picture.
    func step(_ dt: Double, sky: SkyState) {
        let here = puffs.indices.filter { puffs[$0].puff.node.opacity > 0 || puffs[$0].puff.age == 0 }
        guard !here.isEmpty else { return }
        // Dry earth, in the light that everything else stands in.
        let light: SIMD3<Float> = sky.ambient * (sky.ambientIntensity / 1000) + sky.keyColor * (sky.onTheGround * 0.8)
        Puff.tint(paint, light * SIMD3(0.40, 0.32, 0.22))
        for i in here {
            puffs[i].puff.age += dt
            let (puff, hard) = puffs[i], t = Float(min(puff.age / Self.life, 1)), out = 1 - exp(-t * 5), wide = (0.35 + 1.5 * out) * (0.45 + 0.55 * hard)
            puff.node.simdScale = SIMD3(repeating: wide)
            // To every side, up as far as it is wide, and off with the wind.
            puff.node.simdPosition = puff.from + puff.toward * (0.3 * out) + SIMD3(0.35 * t, 0.36 * wide + 0.3 * t, -0.2 * t)
            puff.cloud.eulerAngles.z += Float(dt) * 0.2
            puff.node.opacity = CGFloat(0.62 * hard * min(t * 14, 1) * pow(1 - t, 1.7))
        }
    }

    /// Another day, with clear air.
    func settle() {
        for each in puffs { each.puff.node.opacity = 0 }
    }
}
