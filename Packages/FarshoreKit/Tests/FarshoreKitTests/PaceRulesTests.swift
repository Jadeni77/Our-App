import Foundation
import Testing
@testable import FarshoreKit

/// How fast a deer goes, and what its legs make of it.
struct PaceRulesTests {
    private let strides = PaceRules.Strides(walk: .init(speed: 1.08, stride: 1.06), trot: .init(speed: 3.6, stride: 2.3),
                                            canter: .init(speed: 4.6, stride: 2.6), flight: .init(speed: 8.5, stride: 5.6))
    /// Goes at that speed for so long, thirty pictures a second.
    private func gone(_ speed: Double, _ seconds: Double, _ legs: inout PaceRules.Legs) {
        for _ in 0..<Int(seconds * 30) { legs.go(speed / 30, seconds: 1.0 / 30, strides) }
    }

    @Test(arguments: [(1.0, PaceRules.Pace.walk), (3.4, .trot), (5.0, .canter), (8.5, .flight)])
    func everySpeedHasItsPace(speed: Double, pace: PaceRules.Pace) {
        var legs = PaceRules.Legs()
        gone(speed, 2, &legs)
        #expect(legs.mix.count == 1 && legs.mix.first?.pace == pace, "\(legs.mix)")
        #expect(legs.moving == 1)
    }

    /// **Hooves do not slide.** A metre covered is a metre of stride, in every pace.
    @Test(arguments: [1.08, 1.6, 3.6, 5.2, 8.5]) func aMetreCoveredIsAMetreOfStride(speed: Double) throws {
        var legs = PaceRules.Legs()
        gone(speed, 2, &legs)
        let before = try #require(legs.mix.first), stride = strides[before.pace].stride
        legs.go(0.25, seconds: 0.25 / speed, strides)
        let after = try #require(legs.mix.first), went: Double = after.phase - before.phase
        let round: Double = went - floor(went), wanted: Double = 0.25 / stride
        #expect(abs(round - wanted) < 1e-9)
    }

    /// Nobody can say where a deer's walk ends. So at a speed between two paces it stays in the one that it has.
    @Test func atASpeedInBetweenItDoesNotChangeItsMind() {
        var legs = PaceRules.Legs(), changes = 0, last: PaceRules.Pace?
        gone(1.0, 1, &legs)
        for step in 0..<300 {
            legs.go((2.0 + 0.12 * sin(Double(step) * 0.7)) / 30, seconds: 1.0 / 30, strides)
            let now = legs.mix.last?.pace
            if let last, now != last { changes += 1 }
            last = now
        }
        #expect(changes <= 1, "\(changes) changes")
    }

    /// From one pace into the next it goes over within a third of a second, and never from one picture to the next.
    @Test func itGoesOverFromOnePaceIntoTheNext() throws {
        var legs = PaceRules.Legs()
        gone(1.0, 2, &legs)
        var parts: [Double] = []
        for _ in 0..<15 {
            legs.go(3.6 / 30, seconds: 1.0 / 30, strides)
            // It takes a moment until it has got faster.
            parts.append(legs.mix.first { $0.pace == .trot }?.part ?? 0)
            var whole = 0.0
            for one in legs.mix { whole += one.part }
            #expect(abs(whole - 1) < 1e-9)
        }
        let last = try #require(parts.last), most = zip(parts, parts.dropFirst()).map { $1 - $0 }.max() ?? 1
        #expect(last == 1 && most < 0.2 && zip(parts, parts.dropFirst()).allSatisfy { $0 <= $1 }, "\(parts)")
    }

    /// Round on the spot is a matter of many short steps: a whole stride takes it round by less than a quarter turn.
    @Test func turningItTakesShortSteps() {
        var legs = PaceRules.Legs(), taken = 0.0, last = 0.0
        for _ in 0..<90 {
            legs.go(0, turning: 1.5 / 30, seconds: 1.0 / 30, strides)
            let phase = legs.mix.last?.phase ?? 0
            taken += phase - last - floor(phase - last)
            last = phase
        }
        let round = 4.5 / taken
        #expect((0.6...1.2).contains(round), "\(round) in one stride")
        #expect(legs.mix.last?.pace == .walk && legs.moving == 1 && legs.along < 0.05, "\(legs)")
        // Straight on they are as long as they were measured.
        for _ in 0..<60 { legs.go(1.08 / 30, seconds: 1.0 / 30, strides) }
        #expect(legs.along > 0.95)
    }

    /// The left forehoof lands when it did in the pace before, or it would have to be in two places while they mix.
    @Test(arguments: [60, 67, 74, 81]) func itGoesOverWithTheSameHoofOnTheGround(walking: Int) throws {
        var paces = strides
        paces.landing = [.walk: 0.2, .trot: 0.7, .canter: 0.45, .flight: 0.1]
        var legs = PaceRules.Legs()
        for _ in 0..<walking { legs.go(1.0 / 30, seconds: 1.0 / 30, paces) }
        for _ in 0..<15 where legs.mix.count < 2 { legs.go(3.6 / 30, seconds: 1.0 / 30, paces) }
        let walk = try #require(legs.mix.first { $0.pace == .walk }), trot = try #require(legs.mix.first { $0.pace == .trot })
        let walked = walk.phase - 0.2, trots = trot.phase - 0.7, apart = trots - walked - (trots - walked).rounded()
        // Since then it has gone a picture's worth of ground, and that is not as much of a trot as of a walk.
        #expect(abs(apart) < 0.08, "\(apart)")
    }

    /// Its first steps are short ones: the same bit of ground is more of a stride than it is later on.
    @Test func itsFirstStepsAreShort() throws {
        func part(of speed: Double) throws -> Double {
            var legs = PaceRules.Legs()
            gone(speed, 2, &legs)
            let before = try #require(legs.mix.first)
            legs.go(speed / 30, seconds: 1.0 / 30, strides)
            let went = try #require(legs.mix.first).phase - before.phase
            return (went - floor(went)) / (speed / 30)
        }
        let (slow, walking) = (try part(of: 0.25), try part(of: 1.08))
        #expect(slow > walking * 1.5, "\(slow) and \(walking) strides a metre")
    }

    @Test func whoStandsHasNoPace() {
        var legs = PaceRules.Legs()
        #expect(legs.moving == 0)
        gone(1.0, 1, &legs)
        #expect(legs.moving > 0.9)
        gone(0, 1, &legs)
        #expect(legs.moving == 0)
        // Three or four steps on the way to the next bit of grass: they are short ones.
        gone(0.25, 1, &legs)
        #expect(legs.moving > 0.05 && legs.moving < 0.8, "\(legs.moving)")
    }
}
