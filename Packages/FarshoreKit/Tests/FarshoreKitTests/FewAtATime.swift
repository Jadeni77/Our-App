import Testing

/// Only a few of the tests of a suite are under way at any time.
///
/// Tests run side by side: whatever waits for something lets the next one begin. With a whole island in each of them there were some eighty islands
/// before the first test was over, and a machine with little memory stops the whole run then, with nothing failed. They all take turns on the main
/// thread anyway, so this costs next to nothing.
struct FewAtATime: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    func provideScope(for test: Test, testCase: Test.Case?, performing work: @Sendable () async throws -> Void) async throws {
        await Turns.islands.enter()
        do { try await work() } catch {
            await Turns.islands.leave()
            throw error
        }
        await Turns.islands.leave()
    }
}

extension Trait where Self == FewAtATime {
    static var fewAtATime: Self { Self() }
}

/// First come, first served.
private actor Turns {
    static let islands = Turns(4)

    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ most: Int) { free = most }

    func enter() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }
    func leave() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}
