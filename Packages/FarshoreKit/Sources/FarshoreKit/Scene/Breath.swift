import SceneKit
import UIKit

/// Something soft in the air: breath, or dust.
struct Puff {
    /// Turned to the camera, and `cloud` on it, which can be turned as well: there is one drawing, and
    /// it is never the same way up twice running.
    let node = SCNNode()
    let cloud: SCNNode
    /// How old it is, in seconds. All of them are gone long before they are as old as this.
    var age = 10.0
    var from = SIMD3<Float>.zero
    var toward = SIMD3<Float>.zero

    init(_ paint: SCNMaterial) {
        let plane = SCNPlane(width: 1, height: 1)
        plane.firstMaterial = paint
        cloud = SCNNode(geometry: plane)
        node.constraints = [SCNBillboardConstraint()]
        node.opacity = 0
        cloud.castsShadow = false
        cloud.renderingOrder = 57
        node.addChildNode(cloud)
    }

    static func paint() -> SCNMaterial {
        let paint = SCNMaterial()
        paint.lightingModel = .constant
        paint.diffuse.contents = drawn
        paint.writesToDepthBuffer = false
        paint.isDoubleSided = true
        return paint
    }

    /// What colour all of those are that have this paint.
    static func tint(_ paint: SCNMaterial, _ light: SIMD3<Float>) {
        paint.multiply.contents = UIColor(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                                                           components: [CGFloat(light.x), CGFloat(light.y), CGFloat(light.z), 1])!)
    }

    /// Many small wisps and not one round one, or it is a ball.
    private static let drawn: UIImage = {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { context in
            var random = SeededRandom(seed: 0xB2EA)
            for _ in 0..<90 {
                let way = random.nextDouble() * 2 * .pi, far = 44 * random.nextDouble(), r = 5 + random.nextDouble() * 13
                let x = 64 + cos(way) * far, y = 64 + sin(way) * far * 0.8 + sin(way * 3) * 7
                let colors = [UIColor(white: 1, alpha: 0.17 * (1 - far / 58)).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray
                let blob = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
                context.cgContext.drawRadialGradient(blob, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
            }
        }
    }()
}

/// Breath, when the air is cold enough to see it.
final class Breath: SCNNode {
    private var puffs: [Puff] = []
    private var next = 0
    private var since = 0.0
    private let paint = Puff.paint()
    /// Seconds one of them hangs in the air.
    private static let life = 1.7

    override init() {
        super.init()
        puffs = (0..<3).map { _ in Puff(paint) }
        for puff in puffs { addChildNode(puff.node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// How cold the air is, 0 to 1: not at all by day, and at its worst before
    /// dawn.
    nonisolated static func bite(at hour: Double) -> Double {
        let dusk = SessionClock.duskFraction
        if hour < dusk { return max(1 - hour / 0.09, 0) * 0.7 }
        return min((hour - dusk) / 0.08, 1)
    }

    /// One frame. `mouth` is where it comes from and `ahead` which way it goes.
    func breathe(from mouth: SIMD3<Float>, ahead: SIMD3<Float>, bite: Double, chill: Double, isHard: Bool, sky: SkyState, dt: Double) {
        let strength = max(bite, chill)
        since += dt
        if strength > 0.05, since > (isHard ? 1.15 : 3.1 - 1.2 * chill) {
            since = 0
            puffs[next].age = 0
            puffs[next].from = mouth
            puffs[next].toward = ahead
            puffs[next].cloud.eulerAngles.z += 2.1
            next = (next + 1) % puffs.count
        }
        // Far brighter than the ground beside it: it is water, and what light
        // there is goes through it instead of stopping at it.
        let around = sky.ambient * (sky.ambientIntensity / 1000), sun = sky.keyColor * (sky.keyIntensity / 1000 * 0.12)
        Puff.tint(paint, (around + sun + sky.horizon * 0.25) * 4)
        for i in puffs.indices {
            puffs[i].age += dt
            let t = Float(min(puffs[i].age / Self.life, 1)), node = puffs[i].node
            guard t < 1 else { node.opacity = 0; continue }
            // Out quickly, and then hanging.
            let out = 1 - exp(-t * 3.2)
            node.simdPosition = puffs[i].from + puffs[i].toward * (0.10 + 0.34 * out) + SIMD3(0, 0.14 * t * t, 0)
            node.simdScale = SIMD3(repeating: 0.09 + 0.40 * out)
            puffs[i].cloud.eulerAngles.z += Float(dt) * 0.25
            node.opacity = CGFloat(Float(strength) * 0.70 * min(t * 9, 1) * pow(1 - t, 1.5))
        }
    }
}
