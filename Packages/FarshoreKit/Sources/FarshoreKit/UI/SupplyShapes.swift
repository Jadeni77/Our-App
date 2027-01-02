import SwiftUI

/// A stick, standing up: thicker at the bottom, a bend in it, and what is left of a twig.
struct Stick: Shape {
    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var path = Path()
        path.move(to: at(0.34, 1))
        path.addQuadCurve(to: at(0.37, 0.60), control: at(0.30, 0.80))
        path.addLine(to: at(0.02, 0.36))
        path.addLine(to: at(0.14, 0.29))
        path.addLine(to: at(0.43, 0.46))
        path.addQuadCurve(to: at(0.66, 0.01), control: at(0.46, 0.24))
        path.addQuadCurve(to: at(0.94, 0.03), control: at(0.80, -0.02))
        path.addQuadCurve(to: at(0.74, 0.56), control: at(0.78, 0.26))
        path.addQuadCurve(to: at(0.76, 0.99), control: at(0.68, 0.80))
        path.addQuadCurve(to: at(0.34, 1), control: at(0.55, 1.03))
        path.closeSubpath()
        return path
    }
}

/// A stone the size of two fists, lying as it would.
struct Stone: Shape {
    /// With the edge where its top meets its side let out of it. Too fine to be seen in a small one.
    var hasEdge = false

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        let corners = [at(0.02, 0.72), at(0.12, 0.34), at(0.42, 0.10), at(0.76, 0.16), at(0.98, 0.56), at(0.88, 0.90), at(0.18, 0.94)]
        var path = Path()
        // Corners that have been rolled about.
        path.move(to: CGPoint(x: (corners[6].x + corners[0].x) / 2, y: (corners[6].y + corners[0].y) / 2))
        for i in corners.indices { path.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % corners.count], radius: box.width * 0.10) }
        path.closeSubpath()
        guard hasEdge else { return path }
        var edge = Path()
        edge.move(to: at(0.16, 0.42))
        edge.addLine(to: at(0.40, 0.54))
        edge.addLine(to: at(0.74, 0.22))
        edge.move(to: at(0.40, 0.54))
        edge.addLine(to: at(0.44, 0.86))
        return path.subtracting(edge.strokedPath(StrokeStyle(lineWidth: box.width * 0.055, lineCap: .round, lineJoin: .round)))
    }
}

/// A stone bound to the end of a stick, standing up, with its edge to the left.
struct StoneAxe: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 0.66

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var handle = Path()
        handle.move(to: at(0.54, 0.02))
        handle.addQuadCurve(to: at(0.75, 0.02), control: at(0.65, -0.03))
        handle.addQuadCurve(to: at(0.72, 0.55), control: at(0.735, 0.28))
        handle.addQuadCurve(to: at(0.81, 0.98), control: at(0.72, 0.80))
        handle.addQuadCurve(to: at(0.59, 1), control: at(0.70, 1.03))
        handle.addQuadCurve(to: at(0.54, 0.55), control: at(0.53, 0.80))
        handle.closeSubpath()
        var stone = Path()
        stone.move(to: at(0.07, 0.05))
        stone.addQuadCurve(to: at(0.09, 0.45), control: at(-0.06, 0.26))
        stone.addQuadCurve(to: at(0.52, 0.335), control: at(0.33, 0.345))
        stone.addLine(to: at(0.90, 0.335))
        stone.addQuadCurve(to: at(1, 0.245), control: at(1, 0.32))
        stone.addQuadCurve(to: at(0.89, 0.155), control: at(1, 0.16))
        stone.addLine(to: at(0.52, 0.16))
        stone.addQuadCurve(to: at(0.07, 0.05), control: at(0.32, 0.15))
        stone.closeSubpath()
        // The cord goes over the stone from corner to corner, and round the handle under it.
        var cord = Path()
        for (from, to) in [(at(0.49, 0.125), at(0.80, 0.37)), (at(0.47, 0.42), at(0.84, 0.42)), (at(0.47, 0.49), at(0.84, 0.49))] {
            cord.move(to: from)
            cord.addLine(to: to)
        }
        return handle.union(stone).subtracting(cord.strokedPath(StrokeStyle(lineWidth: box.height * 0.036)))
    }
}

/// A long straight stick with a stone point bound to it, standing up.
struct StoneSpear: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 0.155

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var stick = Path()
        stick.move(to: at(0.33, 0.2))
        stick.addLine(to: at(0.67, 0.2))
        stick.addQuadCurve(to: at(0.70, 0.99), control: at(0.60, 0.62))
        stick.addQuadCurve(to: at(0.32, 0.99), control: at(0.51, 1.01))
        stick.addQuadCurve(to: at(0.33, 0.2), control: at(0.25, 0.62))
        stick.closeSubpath()
        // Knapped: its edges are nearly straight, and it is not the same on either side.
        var point = Path()
        point.move(to: at(0.54, 0))
        point.addQuadCurve(to: at(1, 0.178), control: at(0.86, 0.085))
        point.addLine(to: at(0.72, 0.255))
        point.addLine(to: at(0.28, 0.255))
        point.addLine(to: at(0, 0.165))
        point.addQuadCurve(to: at(0.54, 0), control: at(0.20, 0.08))
        point.closeSubpath()
        // The cord that holds it, twice round.
        var cord = Path()
        for y in [0.262, 0.314] {
            cord.move(to: at(-0.1, y + 0.012))
            cord.addLine(to: at(1.1, y - 0.012))
        }
        return stick.union(point).subtracting(cord.strokedPath(StrokeStyle(lineWidth: box.height * 0.02)))
    }
}

/// The same from corner to corner, and a little beyond: it is long and thin, and as high as an axe it would be hard to see.
struct SpearAcross: View {
    var body: some View {
        GeometryReader { box in
            let high = min(box.size.width, box.size.height) * 1.36
            StoneSpear().frame(width: high * StoneSpear.shape, height: high).rotationEffect(.degrees(42)).position(x: box.size.width / 2, y: box.size.height / 2)
        }
    }
}

/// The same as it lies on the ground, and an arrow that says that it is taken up: see `LogBelow`.
struct SpearBelow: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height), high = side * 1.30
            ZStack {
                Image(systemName: "arrow.up").resizable().fontWeight(.bold).scaledToFit().frame(height: side * 0.46).offset(x: -side * 0.08, y: -side * 0.22)
                StoneSpear().frame(width: high * StoneSpear.shape, height: high).rotationEffect(.degrees(76)).offset(y: side * 0.26)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// A stick with a flat stone bound to the end of it, standing on that.
struct StoneSpade: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 0.36

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var stick = Path()
        stick.move(to: at(0.43, 0.02))
        stick.addQuadCurve(to: at(0.60, 0.01), control: at(0.52, -0.015))
        stick.addQuadCurve(to: at(0.60, 0.70), control: at(0.54, 0.36))
        stick.addQuadCurve(to: at(0.41, 0.70), control: at(0.505, 0.725))
        stick.addQuadCurve(to: at(0.43, 0.02), control: at(0.37, 0.36))
        stick.closeSubpath()
        // Broad at the shoulders, and it comes to an edge that nobody has made quite even.
        var stone = Path()
        stone.move(to: at(0.10, 0.615))
        stone.addQuadCurve(to: at(0.90, 0.60), control: at(0.52, 0.565))
        stone.addQuadCurve(to: at(0.97, 0.80), control: at(1.03, 0.68))
        stone.addQuadCurve(to: at(0.54, 1), control: at(0.86, 0.96))
        stone.addQuadCurve(to: at(0.04, 0.815), control: at(0.18, 0.975))
        stone.addQuadCurve(to: at(0.10, 0.615), control: at(-0.03, 0.69))
        stone.closeSubpath()
        // The cord that holds it, twice round.
        var cord = Path()
        for y in [0.565, 0.645] {
            cord.move(to: at(0.24, y + 0.012))
            cord.addLine(to: at(0.77, y - 0.012))
        }
        return stick.union(stone).subtracting(cord.strokedPath(StrokeStyle(lineWidth: box.height * 0.026)))
    }
}

/// The same as somebody holds it who is about to dig.
struct SpadeAcross: View {
    var body: some View {
        GeometryReader { box in
            let high = min(box.size.width, box.size.height) * 1.2
            StoneSpade().frame(width: high * StoneSpade.shape, height: high).rotationEffect(.degrees(34)).position(x: box.size.width / 2, y: box.size.height / 2)
        }
    }
}

/// The same over ground that is level.
struct SpadeOnALine: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height), high = side * 0.98
            ZStack {
                StoneSpade().frame(width: high * StoneSpade.shape, height: high).rotationEffect(.degrees(34)).offset(y: -side * 0.10)
                Capsule().frame(width: side * 1.02, height: side * 0.085).offset(y: side * 0.50)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// A slim tree on its way down, and its stump.
struct FallingTree: Shape {
    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), corner = CGPoint(x: box.midX - side / 2, y: box.midY - side / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * side, y: corner.y + y * side) }
        var stump = Path()
        stump.move(to: at(0.10, 0.80))
        stump.addLine(to: at(0.30, 0.74))
        stump.addQuadCurve(to: at(0.36, 1), control: at(0.31, 0.92))
        stump.addLine(to: at(0.02, 1))
        stump.addQuadCurve(to: at(0.10, 0.80), control: at(0.09, 0.93))
        stump.closeSubpath()
        // Standing up, with its foot at the origin.
        func own(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * side, y: y * side) }
        var tree = Path()
        tree.addLines([own(-0.05, 0.02), own(0.05, -0.03), own(0.035, -0.5), own(-0.035, -0.5)])
        tree.closeSubpath()
        for (x, y, r) in [(-0.19, -0.47, 0.12), (-0.13, -0.62, 0.13), (0.02, -0.71, 0.14), (0.16, -0.60, 0.13), (0.19, -0.45, 0.11), (0, -0.55, 0.15)] as [(CGFloat, CGFloat, CGFloat)] {
            tree = tree.union(Path(ellipseIn: CGRect(x: (x - r) * side, y: (y - r) * side, width: 2 * r * side, height: 2 * r * side)))
        }
        // The trunk goes on into the crown, and there is a branch to it. Without them it is a club.
        var wood = Path()
        wood.addLines([own(0, -0.34), own(0, -0.60)])
        wood.addLines([own(0, -0.45), own(0.083, -0.558)])
        tree = tree.subtracting(wood.strokedPath(StrokeStyle(lineWidth: side * 0.034)))
        let foot = at(0.31, 0.72)
        return stump.union(tree.applying(CGAffineTransform(translationX: foot.x, y: foot.y).rotated(by: 42 * .pi / 180)))
    }
}

/// A log with the stub of a branch on it. The end that was cut is to the left, with a ring to be seen in it.
struct CutLog: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 1.72

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        /// The end, or as much of it as that from its middle.
        func end(_ share: CGFloat, and more: CGFloat = 0) -> Path {
            let wide = (0.145 * share + more) * box.width, high = (0.375 * share + more * 1.2) * box.height, middle = at(0.145, 0.625)
            return Path(ellipseIn: CGRect(x: middle.x - wide, y: middle.y - high, width: 2 * wide, height: 2 * high))
        }
        var wood = Path()
        wood.move(to: at(0.145, 0.25))
        wood.addLine(to: at(0.60, 0.267))
        wood.addLine(to: at(0.675, 0.005))
        wood.addLine(to: at(0.815, 0.07))
        wood.addLine(to: at(0.80, 0.275))
        wood.addLine(to: at(0.895, 0.31))
        wood.addCurve(to: at(0.895, 0.93), control1: at(1.035, 0.36), control2: at(1.035, 0.88))
        wood.addLine(to: at(0.145, 1))
        wood.closeSubpath()
        return wood.subtracting(end(1, and: 0.043)).union(end(1).subtracting(end(0.68)).union(end(0.38)))
    }
}

/// The head of a buck, looking at whoever looks at it.
struct Buck: Shape {
    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), corner = CGPoint(x: box.midX - side / 2, y: box.midY - side / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * side, y: corner.y + y * side) }
        var head = Path()
        head.move(to: at(0.385, 0.50))
        head.addQuadCurve(to: at(0.615, 0.50), control: at(0.50, 0.445))
        head.addQuadCurve(to: at(0.645, 0.655), control: at(0.655, 0.57))
        head.addCurve(to: at(0.582, 0.88), control1: at(0.633, 0.76), control2: at(0.588, 0.79))
        head.addCurve(to: at(0.418, 0.88), control1: at(0.572, 1.0), control2: at(0.428, 1.0))
        head.addCurve(to: at(0.355, 0.655), control1: at(0.412, 0.79), control2: at(0.367, 0.76))
        head.addQuadCurve(to: at(0.385, 0.50), control: at(0.345, 0.57))
        head.closeSubpath()
        // One side of it. The other is the same the other way round.
        var ear = Path()
        ear.move(to: at(0.36, 0.585))
        ear.addQuadCurve(to: at(0.045, 0.475), control: at(0.17, 0.44))
        ear.addQuadCurve(to: at(0.345, 0.675), control: at(0.13, 0.665))
        ear.closeSubpath()
        var antler = Path()
        antler.move(to: at(0.435, 0.50))
        antler.addCurve(to: at(0.255, 0.035), control1: at(0.40, 0.36), control2: at(0.055, 0.40))
        antler.move(to: at(0.245, 0.315))
        antler.addQuadCurve(to: at(0.395, 0.135), control: at(0.375, 0.27))
        antler.move(to: at(0.185, 0.245))
        antler.addQuadCurve(to: at(0.045, 0.13), control: at(0.085, 0.225))
        let half = ear.union(antler.strokedPath(StrokeStyle(lineWidth: side * 0.07, lineCap: .round, lineJoin: .round)))
        let other = half.applying(CGAffineTransform(translationX: 2 * box.midX, y: 0).scaledBy(x: -1, y: 1))
        return head.union(half).union(other)
    }
}

/// A crab from above, with its claws ahead.
struct CrabAbove: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 1.24

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        let line = box.height
        var shell = Path()
        shell.move(to: at(0.255, 0.555))
        shell.addCurve(to: at(0.745, 0.555), control1: at(0.33, 0.375), control2: at(0.67, 0.375))
        shell.addCurve(to: at(0.60, 0.86), control1: at(0.79, 0.68), control2: at(0.70, 0.83))
        shell.addQuadCurve(to: at(0.40, 0.86), control: at(0.50, 0.885))
        shell.addCurve(to: at(0.255, 0.555), control1: at(0.30, 0.83), control2: at(0.21, 0.68))
        shell.closeSubpath()
        // One side of it. The other is the same the other way round.
        var legs = Path()
        for (from, knee, foot) in [((0.27, 0.60), (0.095, 0.475), (0.015, 0.60)), ((0.27, 0.68), (0.075, 0.625), (0.025, 0.79)), ((0.31, 0.77), (0.125, 0.775), (0.10, 0.955))] as [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))] {
            legs.move(to: at(from.0, from.1))
            legs.addQuadCurve(to: at(foot.0, foot.1), control: at(knee.0, knee.1))
        }
        var arm = Path()
        arm.move(to: at(0.32, 0.50))
        arm.addQuadCurve(to: at(0.175, 0.27), control: at(0.165, 0.45))
        // It is open toward the other one.
        var claw = Path()
        claw.move(to: at(0.13, 0.32))
        claw.addCurve(to: at(0.335, 0.015), control1: at(0.06, 0.13), control2: at(0.17, -0.02))
        claw.addQuadCurve(to: at(0.235, 0.16), control: at(0.245, 0.06))
        claw.addQuadCurve(to: at(0.385, 0.115), control: at(0.30, 0.165))
        claw.addCurve(to: at(0.13, 0.32), control1: at(0.375, 0.27), control2: at(0.24, 0.36))
        claw.closeSubpath()
        let half = claw.union(arm.strokedPath(StrokeStyle(lineWidth: line * 0.085, lineCap: .round)))
            .union(legs.strokedPath(StrokeStyle(lineWidth: line * 0.062, lineCap: .round, lineJoin: .round)))
        let other = half.applying(CGAffineTransform(translationX: 2 * box.midX, y: 0).scaledBy(x: -1, y: 1))
        return shell.union(half).union(other)
    }
}

/// A post, and logs that lean side by side on what it holds up.
struct LeanTo: Shape {
    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), corner = CGPoint(x: box.midX - side / 2, y: box.midY - side / 2)
        func line(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat, _ wide: CGFloat) -> Path {
            var line = Path()
            line.addLines([CGPoint(x: corner.x + x * side, y: corner.y + y * side), CGPoint(x: corner.x + endX * side, y: corner.y + endY * side)])
            return line.strokedPath(StrokeStyle(lineWidth: wide * side, lineCap: .round))
        }
        var all = line(0.09, 0.30, 0.09, 0.95, 0.095)
        for i in 0..<4 {
            let x = 0.07 + 0.145 * CGFloat(i), y = 0.21 - 0.045 * CGFloat(i)
            all = all.subtracting(line(x, y, x + 0.44, y + 0.71, 0.175)).union(line(x, y, x + 0.44, y + 0.71, 0.105))
        }
        return all
    }
}

/// The rack beside the fire, from in front: two pairs of legs, the pole over them, and the floor.
struct StorageRack: Shape {
    /// With stones on the floor, or with room over it for what goes in there, or struck out.
    var look = Look.full
    enum Look { case full, open, gone }

    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), corner = CGPoint(x: box.midX - side / 2, y: box.midY - side / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * side, y: corner.y + y * side) }
        func line(_ from: CGPoint, _ to: CGPoint, _ wide: CGFloat) -> Path {
            var line = Path()
            line.addLines([from, to])
            return line.strokedPath(StrokeStyle(lineWidth: wide * side, lineCap: .round))
        }
        // Two legs on either side, one of them a little farther away. They cross where the pole lies.
        var all = Path()
        for (foot, top) in [(0.17, 0.11), (0.05, 0.23)] as [(CGFloat, CGFloat)] {
            for isRight in [false, true] {
                func x(_ x: CGFloat) -> CGFloat { isRight ? 1 - x : x }
                all = all.union(line(at(x(foot), 0.955), at(x(top), 0.05), 0.072))
            }
        }
        if look != .open { all = all.union(line(at(0.05, 0.20), at(0.95, 0.20), 0.072)) }
        all = all.union(line(at(0.02, 0.665), at(0.98, 0.665), 0.085))
        if look == .gone { return all.subtracting(line(at(0.04, 0.98), at(0.96, 0.02), 0.31)).union(line(at(0.04, 0.98), at(0.96, 0.02), 0.085)) }
        guard look == .full else { return all }
        for (x, wide) in [(0.245, 0.235), (0.49, 0.225), (0.735, 0.24)] as [(CGFloat, CGFloat)] {
            let low = at(x - wide / 2, 0.60), box = CGRect(x: low.x, y: low.y - wide * side * 0.80, width: wide * side, height: wide * side * 0.80)
            all = all.union(Stone().path(in: box))
        }
        return all
    }
}

/// A trap for hares from its side: sticks on one another, and one more that keeps its front up. Or struck out.
struct HareTrap: Shape {
    var isGone = false

    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), corner = CGPoint(x: box.midX - side / 2, y: box.midY - side / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * side, y: corner.y + y * side) }
        func line(_ from: CGPoint, _ to: CGPoint, _ wide: CGFloat) -> Path {
            var line = Path()
            line.addLines([from, to])
            return line.strokedPath(StrokeStyle(lineWidth: wide * side, lineCap: .round))
        }
        // It leans on the edge at its back: so far along its floor, and so far up from there.
        let lean: CGFloat = 0.42, wide: CGFloat = 0.95
        func cage(_ along: CGFloat, _ up: CGFloat) -> CGPoint { at(0.075 + along * cos(lean) - up * sin(lean), 0.90 - along * sin(lean) - up * cos(lean)) }
        var all = line(at(0.90, 0.955), cage(wide * 0.84, 0), 0.072)
        for (layer, thick) in [(0, 0.085), (1, 0.066), (2, 0.066), (3, 0.075)] as [(CGFloat, CGFloat)] {
            all = all.union(line(cage(layer * 0.072, layer * 0.168), cage(wide - layer * 0.072, layer * 0.168), thick))
        }
        for isFront in [false, true] { all = all.union(line(cage(isFront ? wide : 0, 0), cage(isFront ? wide - 0.216 : 0.216, 0.504), 0.075)) }
        if isGone { return all.subtracting(line(at(0.04, 0.98), at(0.96, 0.02), 0.27)).union(line(at(0.04, 0.98), at(0.96, 0.02), 0.085)) }
        return all
    }
}

/// The same with an arrow onto the floor of it.
struct IntoTheRack: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                StorageRack(look: .open).frame(width: side, height: side)
                Image(systemName: "arrow.down").resizable().fontWeight(.bold).scaledToFit().frame(height: side * 0.50).offset(y: -side * 0.20)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// One of them, as large as there is room for it, or as many as there are to be had.
struct FromTheRack: View {
    let supply: Supply, isAll: Bool

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                if !isAll { one(side) } else if supply == .wood { SticksInABundle() } else {
                    ForEach([SIMD2(-0.28, 0.24), SIMD2(0.27, 0.22), SIMD2(0, -0.25)], id: \.self) { at in one(side * 0.54).offset(x: side * at.x, y: side * at.y) }
                }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }

    @ViewBuilder private func one(_ side: CGFloat) -> some View {
        switch supply {
        case .wood: Stick().frame(width: side * 0.42, height: side).rotationEffect(.degrees(38))
        case .stone: Stone(hasEdge: !isAll).frame(width: side, height: side / 1.18)
        case .meat: Haunch().frame(width: side * 1.14, height: side * 1.14 / Haunch.shape).rotationEffect(.degrees(32))
        case .fish: Bass(hasMarks: !isAll).frame(width: side * 1.22, height: side * 1.22 / Bass.shape).rotationEffect(.degrees(38))
        case .root: Root(hasCreases: true).frame(width: side * 1.06 * Root.shape, height: side * 1.06).rotationEffect(.degrees(36))
        }
    }
}

/// Sticks tied together. What somebody was carrying, where they fell.
struct SticksInABundle: Shape {
    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height)
        func stick(_ degrees: CGFloat, to across: CGFloat, isTurned: Bool = false) -> Path {
            let place = CGAffineTransform(translationX: box.midX + across * side, y: box.midY).rotated(by: degrees * .pi / 180).scaledBy(x: isTurned ? -1 : 1, y: 1)
            return Stick().path(in: CGRect(x: -side * 0.18, y: -side * 0.49, width: side * 0.36, height: side * 0.98)).applying(place)
        }
        let cord = Path(CGRect(x: box.midX - side * 0.3, y: box.midY + side * 0.13, width: side * 0.6, height: side * 0.075))
        return stick(-24, to: -0.05).union(stick(22, to: 0.05, isTurned: true)).union(stick(0, to: 0)).subtracting(cord)
    }
}

/// A log, and over it what becomes of it: a flame, or an arrow to the ground.
struct LogBelow: View {
    let symbol: String
    var weight = Font.Weight.regular
    /// How high that is, as a share of all of it.
    let high: CGFloat

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height), low = side / CutLog.shape
            ZStack {
                // Beside the stub of the branch.
                Image(systemName: symbol).resizable().fontWeight(weight).scaledToFit().frame(height: side * high).offset(x: -side * 0.06, y: -side * (1 - high) / 2)
                CutLog().frame(width: side, height: low).offset(y: (side - low) / 2)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// A flame over crossed sticks. With one stick it is what goes on a fire, and with no flame
/// it is what is left of one.
struct Campfire: View {
    var sticks = 2
    var hasFlame = true
    /// Drawn in thin line, for a place where there is room to look at it.
    var isLine = false

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                if hasFlame {
                    Image(systemName: isLine ? "flame" : "flame.fill").resizable().fontWeight(isLine ? .ultraLight : .regular).scaledToFit()
                        .frame(height: side * 0.66).offset(y: -side * 0.17)
                }
                ForEach(0..<sticks, id: \.self) { i in
                    stick.frame(width: side * 0.30, height: side * 0.98).scaleEffect(x: i == 0 ? 1 : -1).rotationEffect(.degrees(i == 0 ? 70 : -70))
                        .offset(y: side * (hasFlame ? 0.35 : 0.1))
                }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }

    @ViewBuilder private var stick: some View { if isLine { Stick().stroke(lineWidth: 1) } else { Stick() } }
}

/// The leg of a deer as it is carried off: the face that it was cut off at, and the bone at the other end.
struct Haunch: Shape {
    /// Its width by its height, lying down.
    static let shape: CGFloat = 1.62

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        let line = box.height
        var meat = Path()
        meat.move(to: at(0.16, 0.02))
        meat.addCurve(to: at(0.74, 0.42), control1: at(0.40, -0.02), control2: at(0.56, 0.36))
        meat.addLine(to: at(0.74, 0.62))
        meat.addCurve(to: at(0.16, 0.98), control1: at(0.60, 0.80), control2: at(0.40, 1.04))
        meat.addCurve(to: at(0.16, 0.02), control1: at(-0.05, 0.98), control2: at(-0.05, 0.02))
        meat.closeSubpath()
        var shaft = Path()
        shaft.move(to: at(0.70, 0.52))
        shaft.addLine(to: at(0.93, 0.52))
        var bone = shaft.strokedPath(StrokeStyle(lineWidth: line * 0.15))
        for y in [0.40, 0.64] as [CGFloat] {
            let middle = at(0.945, y), r = line * 0.125
            bone = bone.union(Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r)))
        }
        // The face has a line round it, and the bone in the middle.
        var face = Path()
        face.move(to: at(0.175, 0.06))
        face.addCurve(to: at(0.175, 0.94), control1: at(0.345, 0.10), control2: at(0.345, 0.90))
        let core = Path(ellipseIn: CGRect(x: at(0.105, 0).x, y: at(0, 0.41).y, width: box.width * 0.085, height: box.height * 0.18))
        let gap = meat.strokedPath(StrokeStyle(lineWidth: line * 0.11, lineJoin: .round))
        return meat.subtracting(face.strokedPath(StrokeStyle(lineWidth: line * 0.065, lineCap: .round))).subtracting(core)
            .union(bone.subtracting(meat).subtracting(gap))
    }
}

/// A sweet potato, standing on its tail.
struct Root: Shape {
    /// Its width by its height.
    static let shape: CGFloat = 0.54
    /// With the creases in its skin let out of it. Too fine to be seen in a small one.
    var hasCreases = false

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var root = Path()
        root.move(to: at(0.44, 0))
        root.addCurve(to: at(1, 0.36), control1: at(0.80, 0), control2: at(1, 0.15))
        root.addCurve(to: at(0.57, 0.84), control1: at(1, 0.60), control2: at(0.68, 0.70))
        root.addQuadCurve(to: at(0.60, 1), control: at(0.53, 0.92))
        root.addQuadCurve(to: at(0.38, 0.84), control: at(0.42, 0.98))
        root.addCurve(to: at(0, 0.34), control1: at(0.26, 0.70), control2: at(0, 0.58))
        root.addCurve(to: at(0.44, 0), control1: at(0, 0.13), control2: at(0.14, 0))
        root.closeSubpath()
        guard hasCreases else { return root }
        // From its sides inward.
        var creases = Path()
        for (from, to, y) in [(-0.1, 0.30, 0.27), (1.1, 0.66, 0.40), (-0.1, 0.36, 0.53)] as [(CGFloat, CGFloat, CGFloat)] {
            creases.move(to: at(from, y - 0.02))
            creases.addQuadCurve(to: at(to, y), control: at((from + to) / 2, y + 0.02))
        }
        return root.subtracting(creases.strokedPath(StrokeStyle(lineWidth: box.width * 0.08, lineCap: .round)))
    }
}

/// One with its leaves on it, as somebody has pulled it up.
struct RootWithLeaves: Shape {
    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height), high = side * 0.72, lean: CGFloat = 0.70
        // Where the stalks come out of it. It hangs from there down to the left, and they go up to the right.
        let top = CGAffineTransform(translationX: box.midX + side * 0.10, y: box.midY - side * 0.06).rotated(by: lean)
        let root = Root(hasCreases: true).path(in: CGRect(x: -high * Root.shape * 0.46, y: 0, width: high * Root.shape, height: high)).applying(top)
        var stalks = Path(), leaves = Path()
        for (turn, stalk, long) in [(-1.16, 0.12, 0.35), (-0.02, 0.17, 0.37), (1.14, 0.12, 0.35)] as [(CGFloat, CGFloat, CGFloat)] {
            let way = top.rotated(by: turn)
            stalks.move(to: CGPoint(x: 0, y: side * 0.03).applying(top))
            stalks.addLine(to: CGPoint(x: 0, y: -side * (stalk + 0.03)).applying(way))
            leaves.addPath(Self.leaf.applying(way.translatedBy(x: 0, y: -side * stalk).scaledBy(x: side * long, y: side * long)))
        }
        return root.union(stalks.strokedPath(StrokeStyle(lineWidth: side * 0.05, lineCap: .round))).union(leaves)
    }

    /// A leaf like a heart, one long, with its stalk at nought and its tip straight up.
    fileprivate static let leaf: Path = {
        var leaf = Path()
        leaf.move(to: .zero)
        leaf.addCurve(to: CGPoint(x: 0.40, y: -0.22), control1: CGPoint(x: 0.10, y: 0.12), control2: CGPoint(x: 0.38, y: 0.06))
        leaf.addCurve(to: CGPoint(x: 0, y: -1), control1: CGPoint(x: 0.42, y: -0.54), control2: CGPoint(x: 0.12, y: -0.68))
        leaf.addCurve(to: CGPoint(x: -0.40, y: -0.22), control1: CGPoint(x: -0.12, y: -0.68), control2: CGPoint(x: -0.42, y: -0.54))
        leaf.addCurve(to: .zero, control1: CGPoint(x: -0.38, y: 0.06), control2: CGPoint(x: -0.10, y: 0.12))
        leaf.closeSubpath()
        return leaf
    }()
}

/// One that has gone into the ground, and what comes up from it.
struct RootInTheEarth: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height), high = side * 0.70
            ZStack {
                // It lies there, a little aslant.
                Root(hasCreases: true).frame(width: high * Root.shape, height: high).rotationEffect(.degrees(-76)).offset(y: side * 0.30)
                Capsule().frame(width: side * 1.02, height: side * 0.075).offset(y: side * 0.03)
                Sprout().frame(width: side, height: side * 0.62).offset(y: -side * 0.29)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }

    /// Two leaves on one stalk, from the bottom of the box up.
    private struct Sprout: Shape {
        func path(in box: CGRect) -> Path {
            let foot = CGAffineTransform(translationX: box.midX, y: box.maxY)
            var stalk = Path(), leaves = Path()
            stalk.move(to: CGPoint.zero.applying(foot))
            stalk.addLine(to: CGPoint(x: 0, y: -box.height * 0.42).applying(foot))
            for (turn, long) in [(-1.02, 0.62), (0.80, 0.72)] as [(CGFloat, CGFloat)] {
                leaves.addPath(RootWithLeaves.leaf.applying(foot.translatedBy(x: 0, y: -box.height * 0.36).rotated(by: turn).scaledBy(x: box.height * long, y: box.height * long)))
            }
            return stalk.strokedPath(StrokeStyle(lineWidth: box.width * 0.055, lineCap: .round)).union(leaves)
        }
    }
}

/// What is done with each of them.
struct OverAFire: View {
    let food: Supply

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height), wide = side * 0.98
            ZStack {
                Image(systemName: "flame.fill").resizable().scaledToFit().frame(height: side * 0.48).offset(x: -side * 0.13, y: side * 0.33)
                Group {
                    switch food {
                    case .root: Root(hasCreases: true).frame(width: wide * Root.shape, height: wide).rotationEffect(.degrees(-82))
                    case .fish: Bass(hasMarks: true).frame(width: wide * 1.06, height: wide * 1.06 / Bass.shape).rotationEffect(.degrees(-6))
                    case .meat, .wood, .stone: Haunch().frame(width: wide, height: wide / Haunch.shape).rotationEffect(.degrees(-6))
                    }
                }
                .offset(y: -side * 0.25)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// So many sticks, stones, pieces of meat, fish and roots, drawn and not counted: one for each that is there, and
/// the outline of one for each that is wanting.
struct StockRow: View {
    let have: Stock
    /// How many there are places for.
    let places: Stock
    /// The side from which the lines begin, where there may be two of them.
    private var side: HorizontalAlignment?

    /// Everything they have, and no more than could be carried.
    init(_ carried: Stock) {
        have = carried
        places = Supply.allCases.reduce(into: .none) { $0[$1] = min(carried[$1], PackRules.most) }
    }

    /// What the button has to show for what it uses up. For something that is built from so
    /// many of each, that many places. For a stick on a fire, all the sticks there are to put
    /// on it, or the one that is missing. For something to eat over it, or to go into the ground, all that there is of that. And what goes into a rack.
    init?(about action: ContextualAction, carried: Stock) {
        switch action {
        case .buildFire, .make, .buildRack, .buildTrap: (have, places) = (carried, action.price)
        case .putIn(_, let load):
            guard load != .none else { return nil }
            (have, places) = (load, load)
        case .feed: (have, places) = (Stock(wood: carried.wood), Stock(wood: min(max(carried.wood, action.price.wood), PackRules.most)))
        case .roast(_, let food):
            have = carried
            places = Supply.allCases.reduce(into: .none) { $0[$1] = $1 == food ? min(carried[$1], PackRules.most) : 0 }
        case .plant: (have, places) = (carried, Stock(root: min(carried.root, PackRules.most)))
        case .take, .takeBack, .takeSpear, .takeMeat, .takeWhole, .putOut, .cutDown, .stop, .lift, .putDown, .burn, .buildShelter, .placeLog, .takeLog, .takeOut, .takeLots, .takeDown, .takeFromTrap, .takeTrapDown, .fish, .strike, .haul, .sleep, .getUp, .dig, .level, .uproot: return nil
        }
    }

    /// The same in more than one line if there are many of them: what one builds with, and what one eats. All that somebody can carry is wider in one line than the smallest phone.
    func inLines(from side: HorizontalAlignment) -> StockRow {
        var row = self
        row.side = side
        return row
    }

    var isLong: Bool { Supply.allCases.reduce(0) { $0 + places[$1] } > 10 }
    var lines: [[Supply]] {
        let all = Supply.allCases.filter { places[$0] > 0 }
        guard side != nil, isLong else { return [all] }
        var lines: [[Supply]] = []
        for supply in all {
            if let last = lines.last, last[0].isFood == supply.isFood, width(of: last + [supply]) <= Self.widest { lines[lines.count - 1].append(supply) } else { lines.append([supply]) }
        }
        return lines
    }
    /// How wide a line can be: with more in it, it would get under the small buttons of a rack on the smallest phone.
    private static let widest: CGFloat = 295, apart: CGFloat = 10
    private static func apart(_ supply: Supply) -> CGFloat { supply == .wood ? 2.5 : 3 }
    private func width(of line: [Supply]) -> CGFloat {
        line.reduce(-Self.apart) { $0 + Self.apart + CGFloat(places[$1]) * (SupplyMark.size(of: $1).width + Self.apart($1)) - Self.apart($1) }
    }

    var body: some View {
        VStack(alignment: side ?? .center, spacing: 7) {
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .bottom, spacing: Self.apart) {
                    ForEach(line, id: \.self) { supply in
                        HStack(alignment: .bottom, spacing: Self.apart(supply)) {
                            ForEach(0..<places[supply], id: \.self) { i in
                                SupplyMark(supply: supply, isThere: i < have[supply]).transition(.scale(scale: 0.3).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.35), value: have)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: places)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: said))
    }

    /// The same in words, for whoever has the screen read to them.
    var said: String {
        Supply.allCases.filter { places[$0] > 0 }.map { supply in
            let isShort = have[supply] < places[supply], name = "farshore.pack.\(supply.rawValue)" + (isShort ? ".of" : "")
            let words = Bundle.module.localizedString(forKey: name, value: nil, table: nil)
            return isShort ? String(format: words, have[supply], places[supply]) : String(format: words, have[supply])
        }.joined(separator: ", ")
    }
}

private struct SupplyMark: View {
    let supply: Supply
    let isThere: Bool

    static func size(of supply: Supply) -> CGSize {
        switch supply {
        case .wood: CGSize(width: 7.5, height: 18)
        case .stone: CGSize(width: 14, height: 12)
        case .meat: CGSize(width: 12.5 * Haunch.shape, height: 12.5)
        // As it hangs there. Eight of them side by side would be wider than all the rest.
        case .fish: CGSize(width: 16.5, height: 18)
        case .root: CGSize(width: 17 * Root.shape, height: 17)
        }
    }

    var body: some View {
        let size = Self.size(of: supply)
        Group {
            switch supply {
            case .wood: mark(Stick())
            case .stone: mark(Stone())
            case .meat: mark(Haunch())
            case .fish: mark(Bass()).frame(width: 22, height: 22 / Bass.shape).rotationEffect(.degrees(48))
            case .root: mark(Root())
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func mark(_ shape: some Shape) -> some View {
        ZStack {
            shape.opacity(isThere ? 1 : 0.12)
            shape.stroke(style: StrokeStyle(lineWidth: 1, lineJoin: .round)).opacity(isThere ? 0 : 0.8)
        }
    }
}

/// What they carry, for as long as there is something new about it.
struct PackView: View {
    let carried: Stock
    let isFull: Bool
    let isLeftHanded: Bool

    var body: some View {
        VStack(alignment: isLeftHanded ? .leading : .trailing, spacing: 9) {
            ForEach(Supply.allCases.filter { carried[$0] > 0 }, id: \.self) { supply in StockRow(Supply.allCases.reduce(into: .none) { $0[$1] = $1 == supply ? carried[$1] : 0 }) }
            if isFull { Text("farshore.pack.full", bundle: .module).lettering(17, .medium, relativeTo: .body).tracking(1).padding(.top, 2) }
        }
        .foregroundStyle(Theme.bone)
        .smoked()
        .accessibilityElement(children: .combine)
    }
}
