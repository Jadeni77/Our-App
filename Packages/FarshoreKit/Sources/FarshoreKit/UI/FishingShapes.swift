import SwiftUI

/// A sea bass from the side, as the ones round the island are: with its mouth to the left.
struct Bass: Shape {
    /// Its length by its height, with its fins.
    static let shape: CGFloat = 2.47
    /// With its eye and the edge of its gill let out of it. Too fine to be seen in a small one.
    var hasMarks = false

    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var fish = Path()
        func go(_ places: [(CGFloat, CGFloat)]) { for (x, y) in places { fish.addLine(to: at(x, y)) } }
        fish.move(to: at(0.012, 0.64))
        fish.addQuadCurve(to: at(0.02, 0.54), control: at(-0.012, 0.59))
        fish.addCurve(to: at(0.285, 0.24), control1: at(0.10, 0.41), control2: at(0.18, 0.28))
        // The fin of spines on its back, and the soft one behind it.
        go([(0.308, 0.10), (0.322, 0.15), (0.352, 0.02), (0.368, 0.08)])
        fish.addQuadCurve(to: at(0.50, 0.255), control: at(0.445, -0.06))
        go([(0.535, 0.26), (0.640, 0.185), (0.680, 0.19)])
        fish.addQuadCurve(to: at(0.675, 0.42), control: at(0.700, 0.35))
        fish.addQuadCurve(to: at(0.835, 0.43), control: at(0.750, 0.455))
        // Its tail.
        fish.addQuadCurve(to: at(1, 0.27), control: at(0.920, 0.28))
        fish.addQuadCurve(to: at(1, 0.78), control: at(0.912, 0.53))
        fish.addQuadCurve(to: at(0.835, 0.67), control: at(0.920, 0.77))
        fish.addQuadCurve(to: at(0.690, 0.68), control: at(0.760, 0.655))
        go([(0.708, 0.74), (0.705, 0.93), (0.665, 0.94), (0.570, 0.79), (0.330, 0.79)])
        // The one under its throat.
        go([(0.400, 0.87), (0.405, 0.99), (0.345, 0.93), (0.275, 0.79)])
        fish.addQuadCurve(to: at(0.012, 0.64), control: at(0.120, 0.76))
        fish.closeSubpath()
        guard hasMarks else { return fish }
        let r = box.height * 0.05, eye = at(0.105, 0.49)
        var gill = Path()
        gill.move(to: at(0.215, 0.38))
        gill.addQuadCurve(to: at(0.205, 0.74), control: at(0.262, 0.60))
        return fish.subtracting(Path(ellipseIn: CGRect(x: eye.x - r, y: eye.y - r, width: 2 * r, height: 2 * r)))
            .subtracting(gill.strokedPath(StrokeStyle(lineWidth: box.height * 0.055, lineCap: .round)))
    }
}

/// A fishing rod with its thin end up, and what hangs from that.
struct FishingRod: Shape {
    enum End { case float, fish, nothing }
    var end = End.float

    func path(in box: CGRect) -> Path {
        let side = min(box.width, box.height)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.midX + (x - 0.5) * side, y: box.midY + (y - 0.5) * side) }
        // A fish bends it.
        let isBent = end == .fish, tip = CGPoint(x: isBent ? 0.76 : 0.84, y: isBent ? 0.06 : 0.03), bow = CGPoint(x: isBent ? 0.44 : 0.50, y: isBent ? 0.16 : 0.38)
        var rod = Path()
        rod.move(to: at(0.005, 0.945))
        rod.addQuadCurve(to: at(tip.x - 0.010, tip.y - 0.014), control: at(bow.x - 0.022, bow.y - 0.020))
        rod.addLine(to: at(tip.x + 0.016, tip.y + 0.012))
        rod.addQuadCurve(to: at(0.072, 0.995), control: at(bow.x + 0.024, bow.y + 0.024))
        rod.closeSubpath()
        guard end != .nothing else { return rod }
        var cord = Path()
        cord.move(to: at(tip.x, tip.y))
        cord.addLine(to: at(tip.x, end == .fish ? 0.36 : 0.52))
        rod = rod.union(cord.strokedPath(StrokeStyle(lineWidth: side * 0.028, lineCap: .round)))
        let under = at(tip.x, 0.34)
        if end == .fish {
            // It hangs from it by its mouth.
            let long = side * 0.64, high = long / Bass.shape
            let fish = Bass(hasMarks: true).path(in: CGRect(x: 0, y: -high * 0.59, width: long, height: high))
            return rod.union(fish.applying(CGAffineTransform(translationX: under.x, y: under.y).rotated(by: .pi / 2)))
        }
        // It has a feather in it, and is wider than it is high.
        let wood = Path(ellipseIn: CGRect(x: at(tip.x - 0.085, 0).x, y: at(0, 0.66).y, width: side * 0.17, height: side * 0.20))
        var feather = Path()
        feather.move(to: at(tip.x, 0.72))
        feather.addQuadCurve(to: at(tip.x + 0.055, 0.40), control: at(tip.x - 0.095, 0.56))
        feather.addQuadCurve(to: at(tip.x, 0.72), control: at(tip.x + 0.10, 0.58))
        var line = Path()
        line.move(to: at(tip.x, 0.84))
        line.addLine(to: at(tip.x, 0.985))
        let gap = wood.strokedPath(StrokeStyle(lineWidth: side * 0.05))
        return rod.union(feather.subtracting(gap)).union(wood).union(line.strokedPath(StrokeStyle(lineWidth: side * 0.028, lineCap: .round)))
    }
}

/// The same with an arrow up beside it: what is at the other end of the cord comes out.
struct RodPulledUp: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                FishingRod(end: .nothing).frame(width: side, height: side)
                Image(systemName: "arrow.up").resizable().fontWeight(.bold).scaledToFit().frame(height: side * 0.44).offset(x: side * 0.27, y: side * 0.22)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}
