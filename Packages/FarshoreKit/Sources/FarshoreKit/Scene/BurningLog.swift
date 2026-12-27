import os
import SceneKit
import simd

/// A log on a fire, from when it lands there until there is nothing left of it.
///
/// It lies across the stones. In the middle, where the fire is, it gets thinner until it is through, and then it is two
/// pieces that come down into the coals with their thin ends. They burn on from there, and slide in after that as whatever
/// leans does. Once they are too short to lie on a stone they are in the coals altogether, and in the end there is
/// nothing left of them.
///
/// **How much of it is burnt is how much deeper than wide it is drawn**, by a fiftieth at most, and how hot it is how much
/// higher: `Shaders.burningShape` takes it from there, as it does with everything in a `CampfireNode`. So all logs on all
/// fires are made of the same thing, and nothing has to be made for one of them.
final class BurningLog {
    /// Whatever has lost its hold falls until it has one again.
    private static func fall(_ value: inout Float, _ speed: inout Float, to goal: Float, by pull: Float, _ seconds: Float) {
        speed += pull * seconds
        let left = goal - value
        if abs(left) <= speed * seconds { (value, speed) = (goal, 0) } else { value += left < 0 ? -speed * seconds : speed * seconds }
    }

    /// One half of it, in metres: out from the middle of it, and up from the bottom of the fire.
    struct Half {
        /// How far out its end is, and how far it is from the middle of it down to the bark where it lies on the stone.
        let long: Float, thick: Float
        /// The top of the stone that it lies on: how far out, and how high.
        let stone: SIMD2<Float>
        /// How much of it has burnt, 0 to 1.
        private(set) var gone: Float = 0
        /// How far it has slid in, how far its inner end is down, as an angle, and how high the middle of it is over that stone.
        private(set) var slid: Float, lean: Float, high: Float
        private var speed = SIMD2<Float>.zero

        /// Over how much of its length it goes from nothing to as thick as it was, and by how much it gets thinner all over.
        static let point: Float = 0.34, thins: Float = 0.30
        /// How high the coals are, and how near to the middle of them what burns of it stays.
        private static let coals: Float = 0.07, heart: Float = 0.05
        /// How far in over the stone its end has to be for it to slip off.
        private static let hold: Float = 0.08

        /// - Parameters:
        ///   - high: how high the middle of it is over the stone when it lands there.
        ///   - lean: and how far its inner end is down then.
        ///   - slid: how far beyond the middle of the fire that is.
        init(long: Float, thick: Float, on stone: SIMD2<Float>, high: Float, lean: Float = 0, slid: Float = 0) {
            (self.long, self.thick, self.stone, self.high, self.lean, self.slid) = (long, thick, stone, high, lean, slid)
        }

        /// How far out there is nothing left of it. Less than nothing as long as it is not through.
        var end: Float { (long + Self.point) * gone - Self.point }
        /// How much of its thickness is left there.
        func left(at far: Float) -> Float { simd_smoothstep(end, end + Self.point, far) * (1 - Self.thins * gone) }

        /// How high the middle of it is over the stone if it lies on that.
        var rests: Float { stone.y + thick * left(at: stone.x + slid) }

        /// Where the middle of it is so far out along it: out from the middle of the fire, and up from the bottom of that. It goes
        /// over its stone however much it leans, and unless it has slid its inner end is over the middle of the fire.
        func spot(_ far: Float) -> SIMD2<Float> { SIMD2((far - slid) * cos(lean), high + (far - slid) * sin(lean) - stone.x * tan(lean)) }

        /// How it would lie in the end if no more of it burnt.
        private var still: (slid: Float, lean: Float, high: Float) {
            let slid = max(end - Self.heart, self.slid), high = rests
            if end <= 0 { return (slid, 0, high) }
            guard long - slid > stone.x - Self.hold else { return (slid, 0, Self.coals + thick * (1 - Self.thins * gone) * 0.8) }
            // Its thin end lies in the coals.
            return (slid, atan2(high - Self.coals - 0.03, stone.x - (end - slid)), high)
        }

        mutating func burn(to gone: Float) { self.gone = min(max(gone, self.gone), 1) }

        /// As long as it is in one piece with the other one it lies as that does.
        mutating func lie(lean: Float, high: Float) { (self.lean, self.high) = (lean, high) }

        /// By itself, so much later.
        mutating func go(_ seconds: Float) {
            let goal = still
            slid = min(goal.slid, slid + 0.4 * seconds)
            BurningLog.fall(&lean, &speed.x, to: goal.lean, by: 6, seconds)
            // Nothing lifts it up again.
            if goal.high < high { BurningLog.fall(&high, &speed.y, to: goal.high, by: 4, seconds) } else { speed.y = 0 }
        }
    }

    private struct Part {
        let node: SCNNode
        /// Which way it goes out from the middle of the fire, and how much its inner end was down when it landed.
        let out: SIMD3<Float>, was: Float
        var half: Half
    }

    let node = SCNNode()
    private var parts: [Part] = []
    /// How it landed: from its own space into that of the fire.
    private let lie: simd_float4x4
    /// As long as it is in one piece: how high the line between its ends is over each of its stones, the one at its heavier end
    /// first, and how fast that comes down.
    private var ends: [Float] = [], speeds: [Float] = [0, 0]
    /// Seconds for which it still burns.
    private(set) var rest = LogRules.seconds

    /// How far it is from the middle of it to the bark. And from the line between its ends, up and down.
    let thick: Float
    private let reach: (up: Float, down: Float)
    /// Which way it goes, as an angle round the fire.
    var angle: Float { atan2(lie.columns.0.z, lie.columns.0.x) }

    /// - Parameters:
    ///   - lie: where it has landed, in the space of the fire.
    init(_ log: Logs.Log, at lie: simd_float4x4, on kit: FireKit) {
        let turned = simd_float3x3(simd_make_float3(lie.columns.0), simd_make_float3(lie.columns.1), simd_make_float3(lie.columns.2)) * (1 / log.size)
        let along = turned.columns.0, out = simd_normalize(along * SIMD3(1, 0, 1)), rise = asin(along.y)
        let shift = -simd_dot(simd_make_float3(lie.columns.3), out) / cos(rise), middle = lie.columns.3.y + along.y * shift
        (self.lie, thick, reach) = (lie, log.load.thick, log.load.reach(shift, turned))
        for (shape, side) in zip(log.halves.shapes, [Float(-1), 1]) {
            let seat = kit.seat(of: log.load, turned: turned, toward: side, shifted: shift), node = SCNNode(geometry: shape)
            shape.materials = [kit.log]
            let half = Half(long: log.wood.long * log.size / 2, thick: seat.thick, on: SIMD2(seat.far, seat.high), high: middle + tan(rise * side) * seat.far, lean: rise * side, slid: shift * side)
            parts.append(Part(node: node, out: out * side, was: half.lean, half: half))
            self.node.addChildNode(node)
        }
        ends = parts.map(\.half.high)
        show(hot: 1)
    }

    /// How high the top of it is in the middle of the fire, over the bottom of that. `nil` once it is through.
    var top: Float? {
        guard parts[0].half.end <= 0 else { return nil }
        return simd_mix(parts[0].half.high, parts[1].half.high, share) + reach.up * parts[0].half.left(at: 0)
    }
    /// How far out along it the middle of the fire is, from the one stone to the other.
    private var share: Float { parts[0].half.stone.x / (parts[0].half.stone.x + parts[1].half.stone.x) }

    /// How high the line between its ends is over each of its stones, the one at its heavier end first. If there is something
    /// under the middle of it that is higher, it lies on that and comes down on its heavier end.
    static func rests(on stones: [Float], share: Float, over middle: Float) -> [Float] {
        [stones[0], middle > simd_mix(stones[0], stones[1], share) ? stones[0] + (middle - stones[0]) / share : stones[1]]
    }

    /// One picture.
    /// - Parameters:
    ///   - seconds: how much more of it has burnt.
    ///   - under: how high that is which is under the middle of it.
    ///   - most: how much of it there can be at most, for whoever takes the fire apart.
    ///   - hot: how much of it glows, 0 to 1.
    func burn(for seconds: Double, over under: Float, most: Float = 1, hot: Float, _ dt: Double) {
        rest = max(rest - seconds, 0)
        for i in parts.indices { parts[i].half.burn(to: max(Float(1 - rest / LogRules.seconds), 1 - most)) }
        if parts[0].half.end <= 0 {
            // All of it comes down together.
            let goals = Self.rests(on: parts.map(\.half.rests), share: share, over: under + reach.down * parts[0].half.left(at: 0))
            for i in parts.indices { Self.fall(&ends[i], &speeds[i], to: min(goals[i], ends[i]), by: 4, Float(dt)) }
            let rise = atan2(ends[1] - ends[0], parts[0].half.stone.x + parts[1].half.stone.x)
            for i in parts.indices { parts[i].half.lie(lean: i == 0 ? -rise : rise, high: ends[i]) }
        } else {
            for i in parts.indices { parts[i].half.go(Float(dt)) }
        }
        show(hot: hot)
    }

    /// Whether there is nothing left of it.
    var isGone: Bool { parts.allSatisfy { $0.half.gone >= 1 } }

    private func show(hot: Float) {
        let up = SIMD3<Float>(0, 1, 0)
        for part in parts {
            let half = part.half, inner = half.spot(0)
            var place = simd_float4x4(simd_quatf(angle: half.lean - part.was, axis: simd_cross(part.out, up))) * lie
            place.columns.3 = SIMD4(part.out * inner.x + up * inner.y, 1)
            part.node.simdTransform = place * simd_float4x4(diagonal: SIMD4(1, 1 + hot / 50, 1 + half.gone / 50, 1))
        }
    }
}

/// The two halves of a log as a fire has them, cut up when somebody first asks for them. That takes longer than there is for a picture,
/// so `Woodcutting` asks for them as soon as somebody is to lift it.
final class Halves: @unchecked Sendable {
    private let cut: () -> [SCNGeometry], made = OSAllocatedUnfairLock<[SCNGeometry]?>(uncheckedState: nil)

    init(_ cut: @escaping () -> [SCNGeometry]) { self.cut = cut }

    var shapes: [SCNGeometry] {
        made.withLockUnchecked { made in
            let shapes = made ?? cut()
            made = shapes
            return shapes
        }
    }
    var isMade: Bool { made.withLockUnchecked { $0 != nil } }
}

extension Timber.Log {
    /// The two halves of it, the thicker one first, with as many corners along them as it takes for a fire to eat away the
    /// middle of it. At every corner there is how far it is from there to its end: `Shaders.burningShape` asks for that.
    /// - Parameter tint: the shade of its tree.
    func halves(size: Float, tint: Float) -> [SCNGeometry] {
        let slices = max(Int((long * size / 0.06).rounded(.up)), 1), along = SIMD3<Float>(1, 0, 0)
        let planes = (1 - slices..<slices).map { Timber.Plane(at: along * (long / 2 * Float($0) / Float(slices)), up: along) }
        func half(_ of: MeshPack.Mesh, _ planes: ArraySlice<Timber.Plane>) -> SCNGeometry {
            var mesh = of.sliced(by: planes)
            for i in mesh.extras.indices { mesh.extras[i].y = tint }
            return SCNGeometry(sources: [.points(mesh.points), .normals(mesh.normals), .uvs(mesh.uvs), .uvs(mesh.extras), .uvs(Array(repeating: SIMD2(long / 2, 0), count: mesh.points.count))],
                               elements: [SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)])
        }
        let (above, below) = wood.cut(by: planes[slices - 1], nil)
        return [half(below, planes[..<(slices - 1)]), half(above, planes[slices...])]
    }
}

extension MeshPack.Mesh {
    /// The same, with corners wherever one of those goes through it.
    fileprivate func sliced(by planes: ArraySlice<Timber.Plane>) -> Self {
        guard !planes.isEmpty, !points.isEmpty else { return self }
        let middle = (planes.startIndex + planes.endIndex) / 2, (above, below) = cut(by: planes[middle], nil)
        var all = below.sliced(by: planes[..<middle])
        all.add(above.sliced(by: planes[(middle + 1)...]), matrix_identity_float4x4)
        return all
    }
}
