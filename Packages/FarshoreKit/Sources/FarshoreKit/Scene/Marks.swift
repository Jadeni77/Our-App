import SceneKit
import UIKit

/// Shows, on the island and not on the glass, what the button is about.
///
/// A light over the bush or the spring it would take from, so that with three
/// bushes in front of you there is no guessing which; and, only while the button
/// is being held, a ring on the ground where a fire would go or round the one
/// that would go out. A fire is one of three there will ever be. It should not
/// be a surprise where it lands.
final class Marks: SCNNode {
    let glint = SCNNode()
    let ring = SCNNode()
    private let glow: SCNMaterial
    private var seen = (glint: 0.0, ring: 0.0)
    private var ringed: SIMD2<Double>?

    /// Metres above the ground, over each kind of thing.
    private static func height(over kind: ForagePoint.Kind) -> Double {
        switch kind {
        case .berries: return 1.42
        case .spring: return 0.72
        case .loose: return 0.38
        }
    }

    override init() {
        glow = Self.paint(UIColor(red: 1, green: 0.72, blue: 0.42, alpha: 1))
        super.init()
        let plane = SCNPlane(width: 1, height: 1), mark = Self.paint(.white)
        mark.diffuse.contents = Self.drawn()
        mark.readsFromDepthBuffer = false
        plane.firstMaterial = mark
        glint.geometry = plane
        glint.constraints = [SCNBillboardConstraint()]
        glint.renderingOrder = 90
        ring.renderingOrder = 55
        for node in [glint, ring] {
            node.opacity = 0
            node.castsShadow = false
            addChildNode(node)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// One frame. `ground` is how high the island is at a spot.
    func show(_ offer: Offer, at spot: BuildSpot, fires: [FirePosition], isHolding: Bool,
              eye: SIMD3<Float>, seconds: Double, dt: Double, ground: (Double, Double) -> Double) {
        var wanted = (glint: 0.0, ring: 0.0)
        var around: SIMD2<Double>?
        if case .take(let point) = offer.tap {
            wanted.glint = 1
            glint.simdPosition = SIMD3(Float(point.x), Float(ground(point.x, point.z) + Self.height(over: point.kind)), Float(point.z))
        }
        switch offer.hold {
        case .buildFire where isHolding: around = SIMD2(spot.x, spot.z)
        case .putOut(let id, _) where isHolding: around = fires.first { $0.id == id }.map { SIMD2($0.x, $0.z) }
        default: break
        }
        if let around {
            wanted.ring = 1
            if ringed.map({ abs($0.x - around.x) + abs($0.y - around.y) > 0.02 }) ?? true {
                ringed = around
                ring.geometry = Self.band(at: around, ground)
                ring.geometry?.firstMaterial = glow
            }
        }
        seen.glint += (wanted.glint - seen.glint) * (1 - exp(-dt * 9))
        seen.ring += (wanted.ring - seen.ring) * (1 - exp(-dt * 7))
        glint.opacity = CGFloat(seen.glint * (0.80 + 0.20 * sin(seconds * 2.6)))
        ring.opacity = CGFloat(seen.ring)
        // The same size to the eye from wherever it is seen.
        let away = simd_distance(eye, glint.simdWorldPosition)
        glint.simdScale = SIMD3(repeating: away * (0.036 + 0.012 * Float(1 - seen.glint)))
    }

    // MARK: - What they look like

    private static func paint(_ color: UIColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        return material
    }

    /// A point of light in a thin circle.
    private static func drawn() -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { context in
            let c = context.cgContext, middle = CGPoint(x: 64, y: 64)
            c.setShadow(offset: .zero, blur: 9, color: UIColor.black.withAlphaComponent(0.55).cgColor)
            c.setStrokeColor(UIColor(white: 1, alpha: 0.85).cgColor)
            c.setLineWidth(6)
            c.addArc(center: middle, radius: 44, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            c.strokePath()
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: CGRect(x: 48, y: 48, width: 32, height: 32))
        }
    }

    /// A hoop laid on whatever shape the ground is.
    private static func band(at middle: SIMD2<Double>, _ ground: (Double, Double) -> Double) -> SCNGeometry {
        let around = 72, radius = FireKit.radius + 0.12
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for i in 0..<around {
            let angle = Double(i) / Double(around) * 2 * .pi
            for r in [radius - 0.028, radius + 0.028] {
                let x = middle.x + cos(angle) * r, z = middle.y + sin(angle) * r
                points.append(SIMD3(Float(x), Float(ground(x, z) + 0.07), Float(z)))
            }
            let a = UInt32(i * 2), b = UInt32((i + 1) % around * 2)
            indices += [a, a + 1, b, b, a + 1, b + 1]
        }
        return SCNGeometry(sources: [.points(points), .normals(Array(repeating: SIMD3(0, 1, 0), count: points.count))],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
}
