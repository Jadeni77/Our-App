import Foundation

/// A few deer that keep together, and where they are at what time of day.
///
/// Those places are drawn like the landing is, and not looked for: which animals somebody sees first, and where, is no matter
/// for chance.
public struct Herd: Equatable, Sendable {
    let members: [Deer.Kind]
    /// Grass, in the order that they get to it from dawn on.
    let open: [SIMD2<Double>]
    /// And among the trees, for the middle of the day.
    let shade: [SIMD2<Double>]

    init(_ members: [Deer.Kind], open: [SIMD2<Double>], shade: [SIMD2<Double>]) {
        self.members = members
        self.open = open
        self.shade = shade
    }

    /// When they go in among the trees, and when they come out again. As `SessionClock` has the hours.
    private static let midday = 0.17..<0.52

    /// Where they are at that hour. In the afternoon they go back the way they came, and spend the night where the next day begins.
    func place(at hour: Double) -> SIMD2<Double> {
        func one(of places: [SIMD2<Double>], _ share: Double) -> SIMD2<Double> { places[min(max(Int(share * Double(places.count)), 0), places.count - 1)] }
        if hour < Self.midday.lowerBound { return one(of: open, hour / Self.midday.lowerBound) }
        if hour < Self.midday.upperBound { return one(of: shade, (hour - Self.midday.lowerBound) / (Self.midday.upperBound - Self.midday.lowerBound)) }
        // By nightfall they are there.
        return one(of: open.reversed(), (hour - Self.midday.upperBound) / (SessionClock.duskFraction + 0.06 - Self.midday.upperBound))
    }
}
