import Foundation
import os
import SceneKit
import Testing
@testable import FarshoreKit

/// What is changed on a thread that ends afterwards has to be worked off there: see
/// `SCNTransaction.workedOff`.
///
/// What it depends on is asked before the first test of a run begins, and so this is also where the
/// heartbeat starts.
@Suite(.enabled(if: Heartbeat.isOn && Leftovers.canBeSeen, "nothing here to listen in on"))
struct LeftoversTests {
    /// Reading somebody is the most there is to work off, and letting go of them again.
    @Test func nothingIsLeftWhereSomethingWasBuilt() async {
        let before = await Leftovers.areLeft { _ = Person(.man, in: .module) }
        let now = await Leftovers.areLeft { SCNTransaction.workedOff { _ = Person(.man, in: .module) } }
        #expect(before, "or there is nothing to be seen here")
        #expect(!now)
    }

    /// Many threads work out the ground at once, and none of them tells SceneKit anything.
    @Test func workingOutTheGroundChangesNothing() async throws {
        let terrain = Terrain(field: try HeightFieldLoader.load(.farshore02, from: .module), definition: .farshore02)
        let isAnything = await Leftovers.areLeft { _ = TerrainMeshBuilder.mesh(for: ChunkIndex(x: 7, z: 8), in: terrain, everyNth: 2, skirt: 1) }
        #expect(!isAnything)
    }
}

/// The game draws all the time, and every picture works off whatever any thread has changed. A run of
/// all tests can draw nothing for minutes, and threads end meanwhile. Among them are the test library's
/// own, where it lets go of a suite and of all that was in there. So this does what a picture does.
///
/// It also stops a run that takes up far more than any should: that filled a whole disk before anybody noticed, and a machine with little memory
/// stops it without a word. The likeliest reason is a suite with a whole island in each of its tests: see `FewAtATime`.
enum Heartbeat {
    private static let most = 3_000

    static let isOn: Bool = {
        let heart = Thread {
            while true {
                SCNTransaction.workedOff {}
                let taken = Self.taken
                guard taken < most else { fatalError("The tests take up \(taken) MB. Which suite is not .fewAtATime?") }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        heart.name = "farshore.test.heartbeat"
        heart.start()
        return true
    }()

    /// Megabytes, as the system counts them when it has too few.
    static var taken: Int {
        var info = task_vm_info_data_t(), many = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let answer = withUnsafeMutablePointer(to: &info) { info in
            info.withMemoryRebound(to: integer_t.self, capacity: Int(many)) { task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &many) }
        }
        return answer == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }
}

/// Whether a thread has changed something since it last worked everything off itself.
///
/// SceneKit does not tell. So this listens in on the one message that every change goes through. Apple
/// has not published that one, and where it is gone there is nothing to ask.
enum Leftovers {
    /// By the number of the thread, and only while it is being watched.
    private static let watched = OSAllocatedUnfairLock<[UInt64: Bool]>(initialState: [:])
    private static var thisThread: UInt64 { var number: UInt64 = 0; pthread_threadid_np(nil, &number); return number }

    /// Whether `work` leaves something behind on the thread it is done on. What is let go of only
    /// after it, with the pool, counts as well.
    static func areLeft(by work: @escaping @Sendable () -> Void) async -> Bool {
        await withCheckedContinuation { done in
            DispatchQueue(label: "farshore.test.leftovers").async {
                let here = thisThread
                watched.withLock { $0[here] = false }
                autoreleasepool(invoking: work)
                done.resume(returning: watched.withLock { $0.removeValue(forKey: here) } ?? false)
            }
        }
    }

    static let canBeSeen: Bool = {
        typealias Change = @convention(c) (AnyObject, Selector, UnsafeRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?) -> Void
        typealias Flush = @convention(c) (AnyObject, Selector) -> Void
        let change = Selector(("postCommandWithContext:object:applyBlock:")), flush = #selector(SCNTransaction.flush)
        guard let changing = class_getClassMethod(SCNTransaction.self, change), let flushing = class_getClassMethod(SCNTransaction.self, flush) else { return false }
        let changes = unsafeBitCast(method_getImplementation(changing), to: Change.self)
        let flushes = unsafeBitCast(method_getImplementation(flushing), to: Flush.self)
        let changed: @convention(block) (AnyObject, UnsafeRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?) -> Void = {
            note(isLeft: true)
            changes($0, change, $1, $2, $3)
        }
        // Noted before, because working one thing off can leave another.
        let flushed: @convention(block) (AnyObject) -> Void = {
            note(isLeft: false)
            flushes($0, flush)
        }
        method_setImplementation(changing, imp_implementationWithBlock(changed))
        method_setImplementation(flushing, imp_implementationWithBlock(flushed))
        return true
    }()

    private static func note(isLeft: Bool) {
        let here = thisThread
        watched.withLock { if $0[here] != nil { $0[here] = isLeft } }
    }
}
