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

/// Sticks tied together. What somebody was carrying, where they fell.
struct SticksInABundle: View {
    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                Stick().frame(width: side * 0.36, height: side * 0.98).rotationEffect(.degrees(-24)).offset(x: -side * 0.05)
                Stick().scale(x: -1).frame(width: side * 0.36, height: side * 0.98).rotationEffect(.degrees(22)).offset(x: side * 0.05)
                Stick().frame(width: side * 0.36, height: side)
                // The cord, let out of them.
                Rectangle().frame(width: side * 0.6, height: side * 0.075).offset(y: side * 0.17).blendMode(.destinationOut)
            }
            .compositingGroup()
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

/// So many sticks and so many stones, drawn and not counted: one for each that is there, and
/// the outline of one for each that is wanting.
struct StockRow: View {
    let have: Stock
    /// How many there are places for.
    let places: Stock

    /// Everything they have, and no more than could be carried.
    init(_ carried: Stock) {
        have = carried
        places = Stock(wood: min(carried.wood, PackRules.most), stone: min(carried.stone, PackRules.most))
    }

    /// What the button has to show for what it uses up. For something that is built from so
    /// many of each, that many places. For a stick on a fire, all the sticks there are to put
    /// on it, or the one that is missing.
    init?(about action: ContextualAction, carried: Stock) {
        switch action {
        case .buildFire: (have, places) = (carried, action.price)
        case .feed: (have, places) = (Stock(wood: carried.wood), Stock(wood: min(max(carried.wood, action.price.wood), PackRules.most)))
        case .take, .takeBack, .putOut: return nil
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Supply.allCases.filter { places[$0] > 0 }, id: \.self) { supply in
                HStack(alignment: .bottom, spacing: supply == .wood ? 2.5 : 3) {
                    ForEach(0..<places[supply], id: \.self) { i in
                        SupplyMark(supply: supply, isThere: i < have[supply]).transition(.scale(scale: 0.3).combined(with: .opacity))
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

    var body: some View {
        switch supply {
        case .wood: mark(Stick()).frame(width: 7.5, height: 18)
        case .stone: mark(Stone()).frame(width: 14, height: 12)
        }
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
            if carried.wood > 0 { StockRow(Stock(wood: carried.wood)) }
            if carried.stone > 0 { StockRow(Stock(stone: carried.stone)) }
            if isFull { Text("farshore.pack.full", bundle: .module).lettering(17, .medium, relativeTo: .body).tracking(1).padding(.top, 2) }
        }
        .foregroundStyle(Theme.bone)
        .smoked()
        .accessibilityElement(children: .combine)
    }
}
