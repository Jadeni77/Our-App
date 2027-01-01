import Foundation
import Testing
@testable import FarshoreKit

/// Something different every time, and the same again on every other day.
struct Chance: RandomNumberGenerator {
    private var dice: SeededRandom
    init(seed: Int) {
        dice = SeededRandom(seed: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1)
        for _ in 0..<8 { _ = dice.next() }
    }
    mutating func next() -> UInt64 { dice.next() }
}

/// Two phones say different things about one and the same thing.
struct WhichCountsTests {
    private static let world = UUID(), id = UUID(), now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    private typealias Placement = SharedRecord.Placement

    private static func record(_ content: SharedRecord.Content) -> SharedRecord { SharedRecord(id: id, worldID: world, content: content) }
    private static func thing(_ kind: String, x: Double = 5, made: Double = 0, moved: Double? = nil, down: Double? = nil) -> SharedRecord {
        record(.placement(Placement(kind: kind, x: x, z: 7, yaw: 0, createdAt: now + made, updatedAt: now + (moved ?? made), deletedAt: down.map { now + $0 })))
    }
    private static func plant(_ planted: Double, pulled: Double? = nil, kind: String = "sweetpotato") -> SharedRecord { record(.crop(.init(x: 5, z: 7, kind: kind, plantedAt: now + planted, updatedAt: now + (pulled ?? planted), pulledAt: pulled.map { now + $0 }))) }
    private static func sums(_ put: Int, _ took: Int, kind: String = "wood") -> SharedRecord { record(.tally(.init(rack: world, kind: kind, put: put, took: took, writtenOff: 0))) }
    private static func ground(_ dug: Double, _ first: UInt8 = 0) -> SharedRecord { record(.ground(.init(x: 5, z: 7, points: Data([first] + [UInt8](repeating: 0, count: 31)), updatedAt: now + dug))) }
    private static func somebody(_ name: String, _ seen: Double, isHere: Bool = false) -> SharedRecord { record(.member(.init(author: "a", name: name, isHost: false, isHere: isHere, seenAt: now + seen))) }

    /// What the island is like for both of them then.
    private static let pairs: [(what: String, counts: SharedRecord, other: SharedRecord)] = [
        ("what is taken down stays down", thing("campfire", down: 50), thing("campfire")),
        ("although somebody moved it afterwards", thing("log", down: 50), thing("log", moved: 90)),
        ("or it was built into something", thing("log", down: 50), thing("built", moved: 90)),
        ("and it was the first time that counts", thing("campfire", moved: 50, down: 50), thing("campfire", moved: 60, down: 60)),
        ("both lit the first fire", thing("campfire", x: 5), thing("campfire", x: 6, made: 3)),
        ("both cut down the same tree", thing("felled", x: 5), thing("felled", x: 6, made: 3)),
        ("and nobody has moved that log", thing("log", x: 5), thing("log", x: 6, made: 3)),
        ("one of them has moved it", thing("log", x: 6, made: 3, moved: 9), thing("log", x: 5)),
        ("both have moved it", thing("log", x: 5, moved: 20), thing("log", x: 6, made: 3, moved: 9)),
        ("it lies somewhere and then it is part of a shelter", thing("built", moved: 20), thing("log", moved: 9)),
        ("it was part of one and then it lies there", thing("log", moved: 20), thing("built", moved: 9)),
        ("a hare has gone into it since", thing("sprung", moved: 20), thing("trap")),
        ("somebody has taken that out since", thing("trap", moved: 30), thing("sprung", moved: 20)),
        ("and another one has gone in", thing("sprung", moved: 40), thing("trap", moved: 30)),
        ("the ground is as it was dug last", ground(20), ground(9, 200)),
        ("at the same moment", ground(9, 200), ground(9, 3)),
        ("the plant that was planted last", plant(20), plant(9)),
        ("although the one before was pulled up later", plant(20), plant(9, pulled: 90)),
        ("somebody has pulled it up", plant(9, pulled: 90), plant(9)),
        ("both have", plant(9, pulled: 80), plant(9, pulled: 90)),
        ("a new one is a new one", plant(200), plant(9, pulled: 90)),
        ("somebody has put more in since", sums(9, 2), sums(4, 2)),
        ("or taken more out", sums(4, 4), sums(4, 2)),
        ("or both", sums(5, 9), sums(4, 2)),
        ("what somebody said of themselves last", somebody("M", 20), somebody("Mei", 9, isHere: true))
    ]

    @Test func ofTwoTheSameOneCountsWhicheverIsHereAlready() {
        for (what, counts, other) in Self.pairs {
            #expect(counts.counts(over: other), "\(what)")
            #expect(!other.counts(over: counts), "\(what)")
            #expect(!counts.counts(over: counts), "\(what): nothing counts more than itself")
        }
    }

    // MARK: - Every order there is

    /// As different as they can be, and as alike: a few moments only, and a few places, so that everything meets everything else at the same moment. Zero is there
    /// twice, because there is a zero with a minus.
    private static func any(_ kind: Int, _ dice: inout Chance) -> SharedRecord {
        func moment() -> Date { now + Double(Int.random(in: 0...3, using: &dice)) }
        func place() -> Double { [0, -0.0, 1, 2].randomElement(using: &dice)! }
        switch kind {
        case 0: return record(.placement(Placement(kind: ["campfire", "log", "built", "trap", "sprung", "raft"].randomElement(using: &dice)!, x: place(), z: place(), yaw: place(), createdAt: moment(), updatedAt: moment(), deletedAt: Bool.random(using: &dice) ? moment() : nil)))
        case 1: return record(.ground(.init(x: 5, z: 7, points: Data((0..<32).map { _ in UInt8.random(in: 0...1, using: &dice) }), updatedAt: moment())))
        case 3: return record(.tally(.init(rack: Bool.random(using: &dice) ? world : id, kind: ["wood", "taro"].randomElement(using: &dice)!, put: Int.random(in: 0...3, using: &dice), took: Int.random(in: 0...3, using: &dice), writtenOff: Int.random(in: 0...1, using: &dice))))
        case 2: return record(.crop(.init(x: 5, z: 7, kind: ["sweetpotato", "taro"].randomElement(using: &dice)!, plantedAt: moment(), updatedAt: moment(), pulledAt: Bool.random(using: &dice) ? moment() : nil)))
        default: return record(.member(.init(author: "a", name: ["", "M", "Mei"].randomElement(using: &dice)!, isHost: Bool.random(using: &dice), isHere: Bool.random(using: &dice), seenAt: moment(), hasLeft: Bool.random(using: &dice))))
        }
    }

    /// **It does not matter in which order they arrive, how often, or who put which of them together before.** That is all that two phones need to agree without
    /// asking each other. Told by what is written into iCloud: of two that are only written differently both would be sent for ever.
    @Test(arguments: 0..<5) func whateverTheOrderItComesToTheSame(_ kind: Int) throws {
        var dice = Chance(seed: kind + 77), wrong = 0, undecided = 0, seen: Set<String> = []
        for _ in 0..<4_000 {
            let all = (0..<5).map { _ in Self.any(kind, &dice) }
            func last(_ order: [SharedRecord]) throws -> String { try order.dropFirst().reduce(order[0]) { $1.counts(over: $0) ? $1 : $0 }.packed().print }
            let one = try last(all)
            seen.insert(one)
            for _ in 0..<4 { if try last((all + all.prefix(2)).shuffled(using: &dice)) != one { wrong += 1 } }
            // In two heaps first, as when each of them had some of it.
            func best(_ some: ArraySlice<SharedRecord>) -> SharedRecord { some.dropFirst().reduce(some.first!) { $1.counts(over: $0) ? $1 : $0 } }
            if try last([best(all.suffix(3)), best(all.prefix(3))]) != one { wrong += 1 }
            let (a, b) = (all[0], all[1]), isSame = try a.packed() == b.packed()
            if isSame == (a.counts(over: b) != b.counts(over: a)) { undecided += 1 }
        }
        #expect(wrong == 0)
        #expect(undecided == 0, "of two that are not the same exactly one counts")
        #expect(seen.count > 20, "there was something to decide")
    }
}
