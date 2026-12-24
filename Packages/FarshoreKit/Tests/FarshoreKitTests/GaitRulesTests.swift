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
}
