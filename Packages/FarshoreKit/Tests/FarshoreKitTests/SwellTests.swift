import Foundation
import simd
import Testing
@testable import FarshoreKit

/// What floats goes up and down with the sea that is drawn, and with no other.
struct SwellTests {
    /// The graphics chip is asked for the same places at the same moments.
    @Test(arguments: [0.0, 3.7, 41.2, 900.5]) func whatFloatsIsOnTheSeaThatIsDrawn(clock: Double) throws {
        let spots = (0..<64).map { (n: Int) -> SIMD2<Float> in SIMD2<Float>(Float(n % 8) * 61.3, Float(n / 8) * 57.7) }
        for deep in [0.4, 1.2, 3.0, 9.0] {
            let drawn = try answers(to: "fsSwell(spot, \(deep), \(clock), 1.0).z", at: spots, from: Shaders.swell)
            let worst = zip(spots, drawn).map { abs(Swell.height(at: SIMD2<Double>($0), over: deep, clock: clock) - Double($1)) }.max()!
            #expect(worst < 0.002, "\(worst) m apart over \(deep) m of water")
        }
        #expect(Shaders.seaSwell.contains(Shaders.swell), "the sea is drawn in another way")
    }

    /// In the shallows it hardly moves, and nowhere by more than somebody would see coming.
    @Test func howHighItGoes() {
        func most(_ deep: Double) -> Double {
            (0..<4_000).map { (n: Int) -> Double in
                let place = SIMD2<Double>(Double(n % 50) * 9, Double(n / 50) * 7), high = Swell.height(at: place, over: deep, clock: Double(n) * 0.37)
                return abs(high)
            }.max()!
        }
        let (shallow, open) = (most(1.1), most(20))
        #expect(shallow > 0.08 && shallow < 0.15, "\(shallow)")
        #expect(open > 0.3 && open < 0.48, "\(open)")
    }
}
