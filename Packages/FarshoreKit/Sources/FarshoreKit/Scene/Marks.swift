import SceneKit
import UIKit

/// Shows, on the island and not on the glass, what the button is about.
///
/// A light over the bush or the spring it would take from, or on the tree that it
/// would cut down, so that with three of them in front of you there is no guessing
/// which; and, only while the button
/// is being held, a ring on the ground where a fire would go or round the one
/// that would go out. A fire is one of three there will ever be. It should not
/// be a surprise where it lands. Round somebody who is about to make the ground level there
/// is a bigger one: that much of it.
///
/// And what you left where you fell has a sign over it, from wherever on the island you
/// are. You did not choose the place, and it was dark. Your spear has one as well, where it has come down.
final class Marks: SCNNode {
    let glint = SCNNode()
    let ring = SCNNode()
    let sign = SCNNode()
    let spear = SCNNode()
    private let glow: SCNMaterial
    private var seen = (glint: 0.0, ring: 0.0, sign: 0.0, spear: 0.0)
    private var ringed: (at: SIMD2<Double>, far: Double)?

    /// Metres above the ground, over each kind of thing.
    private static func height(over kind: ForagePoint.Kind) -> Double {
        switch kind {
        case .berries: return 1.42
        case .spring: return 0.72
        case .vine, .crop(isRipe: true): return 0.56
        // There is less of it.
        case .crop(isRipe: false): return 0.40
        case .loose: return 0.38
        }
    }
    /// Over a fire that is out, and over what lies where they fell. The sign hangs higher: it
    /// is to be seen over grass and from far off. And on a trunk, above where they strike it.
    private static let overAshes = 0.62, overTheBundle = 0.50, overADeer = 0.62, overACrab = 0.32, overAHare = 0.42, overALog = 0.16, overABed = 0.22, overATrap = 0.52, signed = 1.0, onATrunk = 1.25
    /// Over the upper end of a spear, and how far off they are at most for whom there is a sign there. Nobody throws it as far as that.
    private static let overASpear = (glint: 0.20, sign: 0.42), farthest = 60.0

    override init() {
        glow = Self.paint(UIColor(red: 1, green: 0.72, blue: 0.42, alpha: 1))
        super.init()
        for (node, picture) in [(glint, Self.drawn()), (sign, Self.signpost { SticksInABundle().path(in: $0).cgPath }), (spear, Self.signpost(Self.leaning))] {
            let plane = SCNPlane(width: 1, height: 1), mark = Self.paint(.white)
            mark.diffuse.contents = picture
            mark.readsFromDepthBuffer = false
            plane.firstMaterial = mark
            node.geometry = plane
            node.constraints = [SCNBillboardConstraint()]
        }
        (sign.renderingOrder, spear.renderingOrder) = (89, 89)
        glint.renderingOrder = 90
        ring.renderingOrder = 55
        for node in [glint, ring, sign, spear] {
            node.opacity = 0
            node.castsShadow = false
            addChildNode(node)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// One frame.
    ///
    /// - Parameters:
    ///   - tree: the one that they are at.
    ///   - log: where the one is that they are at, and how thick.
    ///   - dropped: where what they left behind is lying.
    ///   - prey: the deer that lies there.
    ///   - whole: where the animal is that they could carry off.
    ///   - bed: where they would plant something.
    ///   - spear: where theirs is, if that is not on them: the middle of it, and how high its upper end is.
    ///   - rack: where one would be, or where the one is that they would take down.
    ///   - trap: where one would be, or where the one is that they are at.
    ///   - water: where their float would come down.
    ///   - level: where they stand who are about to make the ground round them level.
    ///   - ground: how high the island is at a spot, or the sea where that is higher.
    func show(_ offer: Offer, at spot: BuildSpot, fires: [FirePosition], tree: IslandThing? = nil, log: (at: SIMD2<Double>, thick: Double)? = nil, dropped: SIMD2<Double>? = nil,
              prey: Prey? = nil, whole: SIMD2<Double>? = nil, bed: SIMD2<Double>? = nil, spear lying: SIMD3<Double>? = nil, isHolding: Bool, rack: SIMD2<Double>? = nil, trap: SIMD2<Double>? = nil, water: SIMD2<Double>? = nil, level: SIMD2<Double>? = nil,
              eye: SIMD3<Float>, seconds: Double, dt: Double, ground: (Double, Double) -> Double) {
        var wanted = (glint: 0.0, ring: 0.0, sign: 0.0, spear: 0.0)
        var around: (at: SIMD2<Double>, far: Double)?
        func hang(_ node: SCNNode, _ height: Double, over at: SIMD2<Double>) {
            node.simdPosition = SIMD3(Float(at.x), Float(ground(at.x, at.y) + height), Float(at.y))
        }
        var about: (at: SIMD2<Double>, height: Double)?
        switch offer.tap {
        case .take(let point): about = (SIMD2(point.x, point.z), Self.height(over: point.kind))
        case .takeBack: about = dropped.map { ($0, Self.overTheBundle) }
        case .takeMeat: about = prey.map { ($0.spot, Self.overADeer) }
        case .takeWhole(.crab): about = whole.map { ($0, Self.overACrab) }
        case .takeWhole(.hare): about = whole.map { ($0, Self.overAHare) }
        // A fire that burns can be seen to be what is meant.
        case .feed(let id, isOut: true), .burn(let id, isOut: true): about = fires.first { $0.id == id }.map { (SIMD2($0.x, $0.z), Self.overAshes) }
        case .plant: about = bed.map { ($0, Self.overABed) }
        // Where there is none yet it is the ground that is meant.
        case .buildTrap: about = trap.map { ($0, Self.overABed) }
        case .takeFromTrap: about = trap.map { ($0, Self.overATrap) }
        case .fish: about = water.map { ($0, Self.overABed) }
        case .cutDown: about = tree.map { (SIMD2($0.x, $0.z), Self.onATrunk) }
        case .lift: about = log.map { ($0.at, 2 * $0.thick + Self.overALog) }
        case .takeSpear: about = lying.map { (SIMD2($0.x, $0.z), $0.y - ground($0.x, $0.z) + Self.overASpear.glint) }
        // And of a shelter there is more to be seen than a light: see `Outlines`.
        case .feed, .roast, .buildFire, .putOut, .make, .stop, .putDown, .burn, .buildShelter, .placeLog, .takeLog, .buildRack, .putIn, .takeOut, .takeLots, .takeDown, .takeTrapDown, .sleep, .getUp, .dig, .level, .uproot, .strike, .haul, nil: break
        }
        // One that is not ripe comes out for whoever means it, and it is good to know which one that is. As long as a tap is about something else, that is what is shown.
        if case .uproot(let point)? = offer.hold, isHolding || offer.tap == nil { about = (SIMD2(point.x, point.z), Self.height(over: point.kind)) }
        if let about {
            wanted.glint = 1
            hang(glint, about.height, over: about.at)
        }
        // At the thing itself the button says what it is.
        if let dropped {
            wanted.sign = offer.tap == .takeBack ? 0 : 1
            hang(sign, Self.signed, over: dropped)
        }
        if let lying, simd_distance(SIMD3<Double>(eye), lying) < Self.farthest {
            // What is in a deer that they are at is part of that.
            let isMeant = if case .takeMeat? = offer.tap { prey?.hasSpear == true } else { offer.tap == .takeSpear }
            wanted.spear = isMeant ? 0 : 1
            spear.simdPosition = SIMD3(Float(lying.x), Float(lying.y + Self.overASpear.sign), Float(lying.z))
        }
        switch offer.hold {
        case .buildFire where isHolding: around = (SIMD2(spot.x, spot.z), Self.roundAFire)
        case .putOut(let id, _) where isHolding: around = fires.first { $0.id == id }.map { (SIMD2($0.x, $0.z), Self.roundAFire) }
        case .buildRack where isHolding, .takeDown where isHolding: around = rack.map { ($0, Self.roundARack) }
        case .takeTrapDown where isHolding: around = trap.map { ($0, Self.roundATrap) }
        default: break
        }
        if let level { around = (level, DiggingRules.round) }
        if let around {
            wanted.ring = 1
            if ringed.map({ $0.far != around.far || simd_distance($0.at, around.at) > 0.02 }) ?? true {
                ringed = around
                ring.geometry = Self.band(at: around.at, around.far, ground)
                ring.geometry?.firstMaterial = glow
            }
        }
        seen.glint += (wanted.glint - seen.glint) * (1 - exp(-dt * 9))
        seen.ring += (wanted.ring - seen.ring) * (1 - exp(-dt * 7))
        seen.sign += (wanted.sign - seen.sign) * (1 - exp(-dt * 5))
        seen.spear += (wanted.spear - seen.spear) * (1 - exp(-dt * 5))
        glint.opacity = CGFloat(seen.glint * (0.80 + 0.20 * sin(seconds * 2.6)))
        ring.opacity = CGFloat(seen.ring)
        sign.opacity = CGFloat(seen.sign * 0.92)
        spear.opacity = CGFloat(seen.spear * 0.92)
        // The same size to the eye from wherever they are seen.
        glint.simdScale = SIMD3(repeating: simd_distance(eye, glint.simdWorldPosition) * (0.036 + 0.012 * Float(1 - seen.glint)))
        for node in [sign, spear] { node.simdScale = SIMD3(repeating: simd_distance(eye, node.simdWorldPosition) * 0.068) }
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

    private static func picture(_ side: CGFloat, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, false)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { draw($0.cgContext) }
    }

    /// A point of light in a thin circle.
    private static func drawn() -> UIImage {
        picture(128) { c in
            c.setShadow(offset: .zero, blur: 9, color: UIColor.black.withAlphaComponent(0.55).cgColor)
            c.setStrokeColor(UIColor(white: 1, alpha: 0.85).cgColor)
            c.setLineWidth(6)
            c.addArc(center: CGPoint(x: 64, y: 64), radius: 44, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            c.strokePath()
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: CGRect(x: 48, y: 48, width: 32, height: 32))
        }
    }

    /// What it is about, as that is on the button, on a dark disc and with a point under it that says
    /// where: against the sky, sand and the night alike.
    private static func signpost(_ shape: (CGRect) -> CGPath) -> UIImage {
        picture(192) { c in
            let bone = UIColor(red: 0.972, green: 0.945, blue: 0.898, alpha: 1).cgColor, disc = CGRect(x: 34, y: 16, width: 124, height: 124)
            c.setFillColor(UIColor(white: 0.04, alpha: 0.58).cgColor)
            c.fillEllipse(in: disc)
            c.setShadow(offset: .zero, blur: 7, color: UIColor.black.withAlphaComponent(0.5).cgColor)
            c.setStrokeColor(bone.copy(alpha: 0.75) ?? bone)
            c.setLineWidth(4)
            c.strokeEllipse(in: disc)
            c.setFillColor(bone)
            c.addPath(shape(disc.insetBy(dx: 27, dy: 27)))
            c.fillPath()
            c.addLines(between: [CGPoint(x: 84, y: 152), CGPoint(x: 108, y: 152), CGPoint(x: 96, y: 168)])
            c.fillPath()
        }
    }

    /// A spear from one corner of that to the other.
    private static func leaning(in box: CGRect) -> CGPath {
        let long = box.height * 1.36, wide = long * StoneSpear.shape * 1.25
        return StoneSpear().path(in: CGRect(x: -wide / 2, y: -long / 2, width: wide, height: long)).applying(CGAffineTransform(translationX: box.midX, y: box.midY).rotated(by: 0.72)).cgPath
    }

    private static let roundAFire = FireKit.radius + 0.12, roundARack = Rack.half + 0.30, roundATrap = Trap.half + 0.43

    /// A hoop laid on whatever shape the ground is.
    private static func band(at middle: SIMD2<Double>, _ radius: Double, _ ground: (Double, Double) -> Double) -> SCNGeometry {
        let around = 72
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
