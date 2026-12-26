import Foundation
import os
import SceneKit
import Testing
@testable import FarshoreKit

/// What is changed on a thread that ends afterwards has to be worked off there: see
/// `SCNTransaction.workOff`.
@MainActor
@Suite(.enabled(if: Leftovers.canBeSeen, "nothing here to listen in on"))
struct LeftoversTests: DrivesAnIsland {
    /// Whoever you become is read somewhere else, a few pictures long.
    @Test func nothingIsLeftWhereSomebodyIsRead() async throws {
        let engine = makeEngine(try island(), camp: try camp(), isDressed: true)
        engine.become(.man)
        #expect(await eventually { Leftovers.queues.contains("farshore.wardrobe") }, "it is read there")
        #expect(await eventually { !Leftovers.areLeft { $0 == "farshore.wardrobe" } }, "and all of it is worked off")
    }

    /// So is the island, while the loading screen is up.
    @Test func nothingIsLeftWhereTheIslandIsBuilt() async throws {
        let game = Game(container: nil, defaults: try #require(UserDefaults(suiteName: "farshore.test.\(UUID())")))
        await game.load()
        #expect(game.engine != nil && Leftovers.queues.contains { $0.contains("cooperative") }, "it is built there")
        #expect(await eventually { !Leftovers.areLeft { $0.contains("cooperative") } }, "and all of it is worked off")
    }

    /// Many work out the ground at once, and none of them makes a shape.
    @Test func whoHelpsWithTheGroundLeavesNothing() throws {
        let ground = TerrainNode(terrain: try island(), material: SCNMaterial())
        #expect(ground.childNodes.contains { $0.geometry != nil })
        #expect(!Leftovers.areLeft { $0.hasPrefix("com.apple.root.") && !$0.contains("cooperative") })
    }
}

/// Which threads have changed something since they last worked everything off themselves.
///
/// SceneKit does not tell. So this listens in on the one message that every change goes through. Apple
/// has not published that one, and where it is gone there is nothing to ask.
enum Leftovers {
    private struct Seen {
        /// Every queue on which anything was ever changed, off the main thread.
        var queues: Set<String> = []
        /// By the number of the thread: for which queues it has changed something since then, and the
        /// last of them. One thread works for many.
        var threads: [UInt64: (left: Set<String>, last: UInt)] = [:]
    }
    private static let seen = OSAllocatedUnfairLock(initialState: Seen())

    static var queues: Set<String> { seen.withLock { $0.queues } }
    static func areLeft(on queue: (String) -> Bool) -> Bool {
        seen.withLock { $0.threads.values.reduce(into: Set()) { $0.formUnion($1.left) } }.contains(where: queue)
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
        guard !Thread.isMainThread else { return }
        var number: UInt64 = 0
        pthread_threadid_np(nil, &number)
        let this = UInt(bitPattern: __dispatch_queue_get_label(nil))
        seen.withLock { [number] seen in
            guard isLeft else { return seen.threads[number] = nil }
            // Thousands of times for an island, and nearly always for the same one.
            guard seen.threads[number]?.last != this else { return }
            let queue = String(cString: __dispatch_queue_get_label(nil))
            seen.queues.insert(queue)
            seen.threads[number, default: ([], 0)].left.insert(queue)
            seen.threads[number]?.last = this
        }
    }
}
