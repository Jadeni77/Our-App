import Foundation
import Testing
@testable import FarshoreKit

/// **Feet do not slide.** Everything here is a way of saying that.
struct GaitRulesTests {
    private let walk = GaitRules.Pace(speed: 1.2, stride: 1.45)
    private let run = GaitRules.Pace(speed: 2.8, stride: 2.1)

    @Test func standingStillIsStandingStill() {
        let gait = GaitRules.gait(speed: 0, walk: walk, run: run)
        #expect(gait.moving == 0)
        #expect(gait.running == 0)
    }

    /// At the speed it was recorded, a clip plays exactly as it was recorded:
    /// one stride of ground to one stride of legs.
    @Test func atItsOwnSpeedAWalkIsTheWalkThatWasRecorded() {
        let gait = GaitRules.gait(speed: walk.speed, walk: walk, run: run)
        #expect(gait.moving == 1)
        #expect(gait.running == 0)
        #expect(abs(gait.stride - walk.stride) < 1e-9)
    }

    @Test func atItsOwnSpeedARunIsTheRunThatWasRecorded() {
        let gait = GaitRules.gait(speed: run.speed, walk: walk, run: run)
        #expect(gait.running == 1)
        #expect(abs(gait.stride - run.stride) < 1e-9)
    }

    /// Faster is never fewer metres to a stride, or the legs would blur in
    /// between a walk and a run.
    @Test func strideOnlyGrowsWithSpeed() {
        let strides = stride(from: 0.0, through: 4.0, by: 0.05)
            .map { GaitRules.gait(speed: $0, walk: walk, run: run).stride }
        #expect(zip(strides, strides.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
        #expect(strides.allSatisfy { $0 > 0 })
    }

    /// The promise itself: however the ground is cut into frames, a stride's
    /// worth of it is one trip round the cycle.
    @Test(arguments: [1, 7, 30, 113])
    func aStrideOfGroundIsOneTripRound(frames: Int) {
        let gait = GaitRules.gait(speed: 1.9, walk: walk, run: run)
        var phase = 0.25
        for _ in 0..<frames { phase = GaitRules.advance(phase, by: gait.stride / Double(frames), stride: gait.stride) }
        #expect(abs(phase - 0.25) < 1e-6)
    }

    @Test func phaseStaysInsideTheCycle() {
        var phase = 0.0
        for _ in 0..<500 {
            phase = GaitRules.advance(phase, by: 0.31, stride: 1.4)
            #expect((0..<1).contains(phase))
        }
    }

    // MARK: - Feet coming down

    /// One person puts the left foot down a moment before the stride is over, and
    /// another a moment after it has begun. Half way between the two is both of
    /// those moments, and not the middle of the stride, where the foot is in the air.
    @Test func betweenTwoLandingsIsTheShortWay() {
        let half = GaitRules.between(SIMD2(0.96, 0.44), SIMD2(0.04, 0.54), 0.5)
        #expect(abs(half.x - 1) < 1e-9 || abs(half.x) < 1e-9)
        #expect(abs(half.y - 0.49) < 1e-9)
        #expect(GaitRules.between(SIMD2(0.2, 0.7), SIMD2(0.3, 0.8), 0) == SIMD2(0.2, 0.7))
    }

    private let landing = SIMD2(0.06, 0.58)

    /// How many feet come down over so many strides, cut into so many frames.
    private func landed(strides: Int, frames: Int, landing: (Int) -> SIMD2<Double>) -> Int {
        var feet = GaitRules.Feet(), phase = 0.25, landed = 0
        for frame in 0..<(frames * strides) {
            phase = GaitRules.advance(phase, by: 1.4 / Double(frames), stride: 1.4)
            landed += feet.move(to: phase, landing: landing(frame)).count
        }
        return landed
    }

    @Test(arguments: [7, 30, 113])
    func twoFeetComeDownInEveryStride(frames: Int) {
        #expect(landed(strides: 5, frames: frames) { _ in landing } == 10)
    }

    /// Running, a foot lands later in the stride. On the way from a walk to a run
    /// the moment moves while the foot is on its way to it, and must neither be
    /// heard twice nor missed.
    @Test func aFootIsHeardOnceWhileAWalkBecomesARun() {
        for quick in [3, 5, 9, 14] {
            let count = landed(strides: 6, frames: 30) { frame in
                let run = 0.5 - 0.5 * cos(Double(frame) / Double(quick))
                return landing + SIMD2(0.10, 0.09) * run
            }
            #expect(count == 12, "changing every \(quick) frames")
        }
    }

    /// Setting off, the first sound is the first step, and not the feet that were
    /// on the ground already.
    @Test func feetThatAreDownAlreadyAreNotHeard() {
        var feet = GaitRules.Feet()
        #expect(feet.move(to: 0.07, landing: landing) == [])
        #expect(feet.move(to: 0.12, landing: landing) == [])
        #expect(feet.move(to: 0.60, landing: landing) == [1])
    }
}
