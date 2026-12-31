import Foundation
import SceneKit
import simd
import Testing
@testable import FarshoreKit

/// What a body does when it is asked for things.
@MainActor
struct PersonTests {
    private static let frame = 1.0 / 30

    /// How high their mouth is after each frame of so many seconds.
    private func heights(_ person: Person, over seconds: Double) throws -> [Float] {
        try (0..<Int((seconds / Self.frame).rounded())).map { _ in
            person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
            return try #require(person.mouth).y
        }
    }

    private func fastest(_ heights: [Float]) -> Float { zip(heights, heights.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }

    /// Pressing the button twice is what people do. Started over from the top,
    /// the second press stands them up between two frames: on the way down, at
    /// it, and on the way up again alike.
    @Test(arguments: Person.Who.allCases, [0.4, 1.1, 1.6, 2.1, 2.4])
    func askedAgainTheyDoNotJump(who: Person.Who, after: Double) throws {
        let once = try #require(Person(who, in: .module)), twice = try #require(Person(who, in: .module))
        _ = try heights(once, over: 1)
        once.perform(.gather)
        let usual = fastest(try heights(once, over: 4))
        #expect(usual > 0.01, "or nobody is kneeling")

        var seen = try heights(twice, over: 1)
        twice.perform(.gather)
        seen += try heights(twice, over: after)
        twice.perform(.gather)
        seen += try heights(twice, over: 4)
        #expect(fastest(seen) < usual * 1.8)
        #expect(abs(try #require(seen.last) - seen[29]) < 0.05, "and on their feet again at the end of it")
    }

    /// At it already, they stay at it, and for as long again.
    @Test func askedAgainTheyStayDown() throws {
        let person = try #require(Person(.woman, in: .module))
        let standing = try #require(try heights(person, over: 1).last)
        person.perform(.gather)
        let down = try #require(try heights(person, over: 1.4).last)
        #expect(down < standing - 0.4)
        person.perform(.gather)
        #expect(try #require(try heights(person, over: 0.8).max()) < down + 0.12)
    }

    /// Out on their feet, they still end up on the ground.
    @Test(arguments: Person.Who.allCases) func whoeverPassesOutWalkingGoesDown(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        func walk(_ speed: Double, _ seconds: Double) throws -> Float {
            for _ in 0..<Int(seconds / Self.frame) { person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 } }
            return try #require(person.mouth).y
        }
        let upright = try walk(2.4, 1)
        person.perform(.fall)
        // The legs go on for a moment, the way they do.
        _ = try walk(1.6, 0.2)
        #expect(try walk(0, 2.5) < upright - 0.4)
    }

    /// **They get up, and do not jump up.** Whoever walks off from their knees starts from rest. At
    /// full speed at once they were ten centimetres higher in the very next picture.
    @Test(arguments: Person.Who.allCases) func whoeverWalksOffFromTheirKneesStartsGently(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module)), frame = 1.0 / 60
        let hips = try #require(person.node.childNode(withName: "Bip01 Pelvis", recursively: true))
        func height(after pictures: Int, at speed: Double = 0) -> [Float] {
            (0..<pictures).map { _ in
                person.live(travelled: speed * frame, seconds: frame, gaze: 0) { _ in 0 }
                return hips.simdWorldPosition.y
            }
        }
        let standing = height(after: 30).last!
        person.perform(.gather)
        let down = height(after: 80)
        person.leave()
        let up = height(after: 40, at: 1.4), steps = zip([down.last!] + up, up).map { $1 - $0 }
        #expect(down.last! < standing - 0.3, "or they are not on their knees")
        #expect(steps[0] < 0.04 && zip(steps, steps.dropFirst()).allSatisfy { $1 - $0 < 0.04 }, "\(steps.prefix(8))")
        #expect(up[17] > standing - 0.08, "and they are not slow about it")
    }

    /// **And at the end of it they are up, without a jerk.** Their ankles stay where they are, and so
    /// the knee of a leg that is all but straight takes up whatever the hips do: when these came up
    /// the last half centimetre at once, it went back by nearly five in one picture.
    @Test(arguments: Person.Who.allCases, [0.05, 0.1, 0.2])
    func noKneeJerksWhenTheyAreUpAgain(who: Person.Who, havingPushedFor push: Double) throws {
        let figure = try #require(Figure(named: "person-\(who.rawValue)", in: .module)), frame = 1.0 / 60
        let knees = try ["L Calf", "R Calf"].map { try #require(figure.bone($0)) }
        for moment in 0..<8 {
            let person = try #require(Person(who, in: .module))
            for _ in 0..<(10 + moment * 3) { person.live(travelled: 0, seconds: 0.1, gaze: 0) { _ in 0 } }
            person.perform(.gather)
            for _ in 0..<(60 + moment * 5) { person.live(travelled: 0, seconds: frame, gaze: 0) { _ in 0 } }
            person.leave()
            var now = 0.0
            let places = try looks(person, (0..<60).map { i in
                now += ((Double(i) * frame < push ? 2.8 : 0) - now) * (1 - exp(-frame / 0.085))
                return now
            }, every: frame).map(\.places)
            for knee in knees {
                // The first quarter of a second is the getting up itself.
                let (aside, jerk) = Self.twitch(places.dropFirst(14).map { $0[knee] })
                #expect(aside < 0.01 && jerk < 0.03, "\(aside) m, \(jerk) m, moment \(moment)")
            }
        }
    }

    /// **Asked again when they are hardly up, they go down from where they are.** From standing, and
    /// held the way they had knelt, they first dropped by a quarter of a metre, came up again, and
    /// only then went down. Nor is anything of them somewhere else in the very next picture, except
    /// for their hands, which go on for a moment the way they were going: see `HandsTests`.
    @Test(arguments: Person.Who.allCases) func onTheWayUpTheyGoDownFromWhereTheyAre(who: Person.Who) throws {
        let frame = 1.0 / 60
        for pictures in stride(from: 1, to: 40, by: 3) {
            let person = try #require(Person(who, in: .module))
            person.perform(.gather)
            _ = try looks(person, Array(repeating: 0, count: 80), every: frame)
            person.leave()
            let off = try looks(person, Array(repeating: 1.4, count: pictures), every: frame)
            person.perform(.gather)
            let seen = try [off.last!] + looks(person, Array(repeating: 0, count: 45), every: frame)
            var lowest = seen[0].hips.y, up: Float = 0
            for height in seen.map(\.hips.y) { (lowest, up) = (min(lowest, height), max(up, height - lowest)) }
            #expect(up < 0.03, "\(up) m up again, asked after \(pictures) pictures")
            #expect(seen.last!.hips.y < 0.6, "or they are not down")
            let body = person.figure.bones.indices.filter { bone in !["Arm", "arm", "Hand", "Finger"].contains { person.figure.bones[bone].name.contains($0) } }
            // A foot in the middle of a step goes on with it, over the ground: they stop, and it does not yet.
            let before = pictures > 1 ? off[off.count - 2] : off[0], ground = SIMD3(0, 0, Float(1.4 * frame))
            let first = body.map { simd_distance(seen[0].places[$0], seen[1].places[$0]) - simd_distance(before.places[$0] - ground, seen[0].places[$0]) }.max()!
            #expect(body.count > 10 && first < 0.01, "\(first) m at once, asked after \(pictures) pictures")
        }
    }

    /// **Nobody springs up with a log.** It takes them a third longer to get up with one than with a stick.
    @Test(arguments: Person.Who.allCases) func itTakesLongerToGetUpWithALog(who: Person.Who) throws {
        /// Seconds from when they are a tenth of the way up until it is nine of them.
        func seconds(_ act: Person.Act) throws -> Double {
            let person = try #require(Person(who, in: .module)), tall = try #require(try heights(person, over: 1).last)
            person.perform(act)
            let seen = try heights(person, over: 4), low = try #require(seen.min()), lowest = try #require(seen.firstIndex(of: low))
            let up = seen[lowest...].filter { $0 > low + (tall - low) * 0.1 && $0 < low + (tall - low) * 0.9 }
            return Double(up.count) * Self.frame
        }
        let log = try seconds(.lift), stick = try seconds(.stick)
        #expect(log > stick * 1.2 && log < stick * 1.6, "\(log) s, and \(stick) s with a stick")
    }

    /// **What they once broke off does not come back.** A second later they kneel the way they did the
    /// first time. Whoever had pressed twice and was off at once started from how they had been held
    /// then, however long ago that was.
    @Test(arguments: Person.Who.allCases, [1.0, 7]) func theNextTimeTheyKneelAsTheyDidTheFirst(who: Person.Who, later: Double) throws {
        func kneels(havingBrokenOneOff hasBrokenOff: Bool) throws -> [Look] {
            let person = try #require(Person(who, in: .module)), frame = 1.0 / 60
            func stand(_ seconds: Double) throws -> [Look] { try looks(person, Array(repeating: 0, count: Int((seconds / frame).rounded())), every: frame) }
            if hasBrokenOff { person.perform(.gather) }
            _ = try stand(1.2)
            if hasBrokenOff { person.perform(.gather) }
            _ = try stand(0.1)
            person.leave()
            _ = try stand(later)
            person.perform(.gather)
            return try stand(1)
        }
        let first = try kneels(havingBrokenOneOff: false), next = try kneels(havingBrokenOneOff: true)
        // Their boots may stand a little otherwise, and with them their legs: less than what is worth a step.
        let figure = try #require(Figure(named: "person-\(who.rawValue)", in: .module)), legs = ["Thigh", "Calf", "Foot", "Toe"]
        let (leg, rest) = Dictionary(grouping: figure.bones.indices) { bone in legs.contains { figure.bones[bone].name.contains($0) } }.reduce(into: ([Int](), [Int]())) { if $1.key { $0.0 = $1.value } else { $0.1 = $1.value } }
        func apart(_ bones: [Int]) -> Float { zip(first, next).map { a, b in bones.map { simd_distance(a.places[$0], b.places[$0]) }.max()! }.max()! }
        #expect(first.last!.hips.y < 0.6 && apart(rest) < 0.01 && apart(leg) < 0.04, "\(apart(rest)) m, \(apart(leg)) m")
    }

    /// Put somewhere else in the middle of getting down, they stand there, and stay standing. Also
    /// when they had only just got up and were on their way down again.
    @Test(arguments: Person.Who.allCases) func whoeverIsPutBackOnTheirFeetStands(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        let standing = try #require(try heights(person, over: 1).last)
        for (down, up, again) in [(0.1, 0, 0), (0.9, 0, 0), (0.9, 0.1, 0.1), (0.9, 0.3, 0.1)] {
            person.perform(.gather)
            _ = try heights(person, over: down)
            if up > 0 {
                person.leave()
                _ = try heights(person, over: up)
                person.perform(.gather)
                _ = try heights(person, over: again)
            }
            person.getUp()
            let after = try heights(person, over: 0.5)
            #expect(after.allSatisfy { abs($0 - standing) < 0.01 }, "\(after.map { $0 - standing }) after \(down), \(up) and \(again) s")
        }
    }

    /// **A step back is one with the left foot, and then one with the right.** Each of them is off the
    /// ground on its way, and the one whose turn it is not stands where it is.
    @Test(arguments: Person.Who.allCases, [0.2, 0.4]) func aStepBackIsAStep(who: Person.Who, far: Double) throws {
        let person = try #require(Person(who, in: .module)), toes = try ["L Toe0", "R Toe0"].map { try #require(person.figure.bone($0)) }
        let stood = try #require(looks(person, [0]).last).places
        // Whoever has to turn round for it is asked, and does not go yet.
        for _ in 0..<8 {
            person.stepBack(by: far)
            person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
        }
        var gone = 0.0, speed = 0.0, last = toes.map { stood[$0] }, moved = [[Float]](repeating: [], count: 2), up = moved, feet = 0
        for _ in 0..<40 {
            speed += ((far - gone > speed * LocomotionRules.answering ? 1 : 0) - speed) * (1 - exp(-Self.frame / LocomotionRules.answering))
            if far - gone > speed * LocomotionRules.answering { person.stepBack(by: far - gone) }
            gone += speed * Self.frame
            feet += person.live(travelled: -speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 }.feet
            for (i, toe) in toes.enumerated() {
                // Over the ground, which goes away under them.
                let at = person.bones[toe].simdWorldPosition - SIMD3(0, 0, Float(gone))
                moved[i].append(simd_distance(at * SIMD3(1, 0, 1), last[i] * SIMD3(1, 0, 1)))
                up[i].append(at.y - stood[toe].y)
                last[i] = at
            }
        }
        func most(_ all: [Float]) -> Int { all.indices.max { all[$0] < all[$1] }! }
        #expect(most(moved[0]) < most(moved[1]) && most(up[0]) < most(up[1]) && feet == 2, "\(moved), \(up), and \(feet) feet heard")
        #expect(min(up[0].max()!, up[1].max()!) > 0.025, "\(up) m off the ground")
        #expect(zip(moved[0], moved[1]).map(min).max()! < 0.004, "both of them at once: \(zip(moved[0], moved[1]).map(min))")
    }

    /// **Both feet of it are heard**, also if they get less far than they thought. The second one came down without a sound.
    @Test(arguments: Person.Who.allCases, [0.6, 0.8, 1]) func bothFeetOfItAreHeard(who: Person.Who, much: Double) throws {
        let person = try #require(Person(who, in: .module))
        _ = try looks(person, [0])
        person.stepBack(by: 0.4)
        var gone = 0.0, feet = 0
        for _ in 0..<90 {
            let by = min(0.8 * Self.frame, 0.4 * much - gone)
            gone += by
            feet += person.live(travelled: -by, seconds: Self.frame, gaze: 0) { _ in 0 }.feet
        }
        // Stopped so early they stand there with one foot far behind the other, and bring that one up to it.
        #expect(feet == 2 || much < 0.7 && feet == 3, "\(feet) feet were heard after \(much) of it")
    }

    /// **And one that they never begin is forgotten**, or given up as they walk off: it held both of their feet on the ground. They dragged them along, and
    /// stood there astride once they had stopped.
    @Test(arguments: Person.Who.allCases, [0.0, 0.1, 0.2, 0.3]) func whoWalksOnFromAStepBackLiftsTheirFeet(who: Person.Who, gone: Double) throws {
        /// How far from them their toes get, how far they are once they have stopped, and how many feet are heard.
        func walk(after back: Double?) throws -> (far: Float, stood: Float, feet: Int) {
            let person = try #require(Person(who, in: .module)), toes = try ["L Toe0", "R Toe0"].map { person.bones[try #require(person.figure.bone($0))] }
            _ = try looks(person, [0])
            if let back {
                person.stepBack(by: 0.4)
                for _ in 0..<Int((back / 0.8 / Self.frame).rounded()) { person.live(travelled: -0.8 * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 } }
            }
            func apart() -> Float { toes.map { abs($0.simdWorldPosition.z) }.max()! }
            var far: Float = 0, feet = 0
            for _ in 0..<120 {
                feet += person.live(travelled: 1.4 * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 }.feet
                far = max(far, apart())
            }
            for _ in 0..<40 { person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 } }
            return (far, apart(), feet)
        }
        let usual = try walk(after: nil), now = try walk(after: gone)
        #expect(now.far < usual.far + 0.02 && abs(now.stood - usual.stood) < 0.05 && abs(now.feet - usual.feet) <= 1, "\(now), and \(usual) without one")
    }

    /// **Whoever cannot take it gets down where they are, like anybody else.** With something behind them they never begin it, and then it held both of
    /// their boots on the ground as they knelt.
    @Test(arguments: Person.Who.allCases) func whoCannotStepBackKneelsLikeAnybodyElse(who: Person.Who) throws {
        func kneel(asked: Bool) throws -> [[SIMD3<Float>]] {
            let person = try #require(Person(who, in: .module)), toes = try ["L Toe0", "R Toe0"].map { person.bones[try #require(person.figure.bone($0))] }
            _ = try looks(person, [0])
            if asked { person.stepBack(by: 0.4) }
            person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
            person.perform(.stoke)
            return (0..<60).map { _ in
                person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 }
                return toes.map(\.simdWorldPosition)
            }
        }
        let usual = try kneel(asked: false), now = try kneel(asked: true)
        let off = zip(usual, now).map { zip($0, $1).map { simd_distance($0, $1) }.max()! }.max()!
        #expect(off < 0.01, "a boot is \(off) m from where it is otherwise")
    }

    /// Kept from it in the middle of one, they soon have both feet under them again. Put somewhere
    /// else they have at once.
    @Test(arguments: Person.Who.allCases, [true, false]) func nobodyStaysInTheMiddleOfAStepBack(who: Person.Who, isPutBack: Bool) throws {
        let person = try #require(Person(who, in: .module)), toes = try ["L Toe0", "R Toe0"].map { try #require(person.figure.bone($0)) }
        let stood = try #require(looks(person, [0]).last).places
        func apart(after speeds: [Double]) throws -> Float {
            let now = try #require(looks(person, speeds).last).places
            return toes.map { simd_distance(stood[$0], now[$0]) }.max()!
        }
        person.stepBack(by: 0.4)
        #expect(try apart(after: Array(repeating: -0.8, count: 9)) > 0.1, "or they are not in the middle of anything")
        if isPutBack { person.getUp() }
        // For that they take a step with either of them.
        #expect(try apart(after: Array(repeating: 0, count: isPutBack ? 1 : 60)) < 0.02)
    }

    // MARK: - Boots and the ground

    /// The lowest point of both boots, where every joint is, and how far the point they stand on
    /// has slid since the picture before. The ground is at zero.
    private struct Look {
        let boots: Float, places: [SIMD3<Float>], slid: Float
        var hips: SIMD3<Float> { places[0] }
    }

    /// How they look after each picture, going at so many metres a second.
    private func looks(_ person: Person, _ speeds: [Double], every frame: Double = Self.frame) throws -> [Look] {
        let figure = try #require(Figure(named: "person-\(person.who.rawValue)", in: .module))
        let bones = try figure.bones.map { try #require(person.node.childNode(withName: $0.name, recursively: true)) }
        let soles = figure.points.indices.filter { figure.points[$0].y < 0.04 }
        var stood: (on: Int, at: SIMD3<Float>)?
        return try speeds.map { speed in
            person.live(travelled: speed * frame, seconds: frame, gaze: 0) { _ in 0 }
            let joints = (turns: bones.map(\.simdWorldOrientation), places: bones.map(\.simdWorldPosition))
            let heights = soles.map { figure.skin($0, joints).y }, lowest = try #require(heights.min())
            // The ground goes back under them as fast as they go on.
            let slid = stood.map { figure.skin($0.on, joints) - $0.at + SIMD3(0, 0, Float(speed * frame)) } ?? .zero
            let on = soles[heights.firstIndex(of: lowest)!]
            stood = lowest < 0.012 ? (on, figure.skin(on, joints)) : nil
            return Look(boots: lowest, places: joints.places, slid: simd_length(SIMD2(slid.x, slid.z)))
        }
    }

    /// Off from standing, on for a while, and to a stop again, as fast as legs get going in the
    /// game. It begins at one of ten moments, because nobody ever stands quite still.
    private func thereAndBack(_ who: Person.Who, _ speed: Double, _ moment: Int) throws -> (going: [Look], stopping: [Look]) {
        let person = try #require(Person(who, in: .module)), frame = 1.0 / 60, letsGo = 60 + moment * 4
        for _ in 0..<(10 + moment * 3) { person.live(travelled: 0, seconds: 0.1, gaze: 0) { _ in 0 } }
        var now = 0.0
        let all = try looks(person, (0..<(letsGo + 100)).map { i in
            now += ((i > 1 && i < letsGo ? speed : 0) - now) * (1 - exp(-frame / 0.085))
            return now
        }, every: frame)
        return (Array(all[..<letsGo]), Array(all[letsGo...]))
    }

    /// **Nobody wades through the ground.** Kneeling they are on it, and walking too, but half
    /// way from one to the other the hips are still low and the legs already long. Whoever
    /// walked off from what they had knelt down for went in up to 15 centimetres.
    @Test(arguments: Person.Who.allCases, [0, 1.4, 2.8])
    func theirBootsStayOutOfTheGround(who: Person.Who, goingOnAt speed: Double) throws {
        for moment in stride(from: 0.1, to: 2.7, by: 0.2) {
            let person = try #require(Person(who, in: .module))
            person.perform(.gather)
            for _ in 0..<Int(moment / Self.frame) { person.live(travelled: 0, seconds: Self.frame, gaze: 0) { _ in 0 } }
            // Off again, or asked for something else before they are done.
            if speed > 0 { person.leave() } else { person.perform(.lay) }
            let lowest = try #require(try looks(person, Array(repeating: speed, count: 30)).map(\.boots).min())
            #expect(lowest > -0.002, "\(lowest) m, \(moment) s after they went down")
        }
    }

    /// Nor does anybody on the way from standing to walking and back: that was up to 4
    /// centimetres. And nobody floats there: who walks slowly always has a foot on the ground.
    @Test(arguments: Person.Who.allCases, [0.42, 1.4, 2.8])
    func settingOffAndStoppingTheyAreOnTheGround(who: Person.Who, at speed: Double) throws {
        for moment in 0..<10 {
            let (going, stopping) = try thereAndBack(who, speed, moment), boots = (going + stopping).map(\.boots)
            #expect(boots.min()! > -0.002, "\(boots.min()!) m, moment \(moment)")
            #expect(speed > 1 || boots.max()! < 0.015, "\(boots.max()!) m, moment \(moment)")
            #expect(boots.last! < 0.003, "\(boots.last!) m when they stand again, moment \(moment)")
        }
    }

    /// **Whoever stops, stops.** The body comes up to where it stands and no higher. To keep the
    /// boots out of the ground by bringing up the hips makes it hop, by 3 centimetres.
    @Test(arguments: Person.Who.allCases, [0.56, 1.4]) func nobodyHopsWhenTheyStop(who: Person.Who, from speed: Double) throws {
        for moment in 0..<10 {
            let hips = try thereAndBack(who, speed, moment).stopping.map(\.hips.y), highest = max(hips[0], hips.last!)
            #expect(hips.max()! < highest + 0.01, "\(hips.max()! - highest) m, moment \(moment)")
        }
    }

    /// **No knee twitches.** Walking slowly and worn out, one of her legs is straight for a moment
    /// in every stride. A knee that is bent another way then than just before is a centimetre
    /// aside for one picture.
    @Test(arguments: Person.Who.allCases, [false, true]) func noKneeTwitchesInASlowWalk(who: Person.Who, isWeary: Bool) throws {
        let person = try #require(Person(who, in: .module)), frame = 1.0 / 60
        person.isWeary = isWeary
        let knees = try ["L Calf", "R Calf"].map { try #require(person.node.childNode(withName: "Bip01 " + $0, recursively: true)) }
        for _ in 0..<60 { person.live(travelled: 0.028, seconds: 0.1, gaze: 0) { _ in 0 } }
        let places = (0..<600).map { _ in
            person.live(travelled: 0.28 * frame, seconds: frame, gaze: 0) { _ in 0 }
            return knees.map(\.simdWorldPosition)
        }
        for knee in knees.indices {
            let (aside, jerk) = Self.twitch(places.map { $0[knee] })
            #expect(aside < 0.005 && jerk < 0.025, "\(aside) m, \(jerk) m")
        }
    }
    /// How far something is aside for one picture and back again in the next, and by how much it goes faster or slower from one to the next at most.
    /// Of that there is up to 3 centimetres in any recorded walk: a knee stops when the leg is straight.
    private static func twitch(_ places: [SIMD3<Float>]) -> (aside: Float, jerk: Float) {
        let steps = zip(places, places.dropFirst()).map { $1 - $0 }, turns = zip(steps, steps.dropFirst()).map { $1 - $0 }
        return (zip(turns, turns.dropFirst()).map { simd_dot($0, $1) < 0 ? min(simd_length($0), simd_length($1)) : 0 }.max()!, turns.map { simd_length($0) }.max()!)
    }

    /// **The foot they stand on stays where it is.** Half way between standing and walking the
    /// joints alone put the feet somewhere else, and in a slow walk she slid along farther than
    /// she went. At a crawl of 0.14 metres a second they still slide nearly all the way: rather
    /// that than tiny quick steps, see `GaitRules`.
    @Test(arguments: Person.Who.allCases, [(0.42, 0.45), (0.56, 0.25), (1.4, 0.07)])
    func nobodySlidesAlong(who: Person.Who, going: (speed: Double, most: Float)) throws {
        let person = try #require(Person(who, in: .module))
        for _ in 0..<60 { person.live(travelled: going.speed * 0.1, seconds: 0.1, gaze: 0) { _ in 0 } }
        let slid = try looks(person, Array(repeating: going.speed, count: 240)).map(\.slid).reduce(0, +)
        let part = slid / Float(going.speed * 240 * Self.frame)
        #expect(part < going.most, "\(part) of the way")
    }

    /// Left alone they look around. Whoever walks off in the middle of that sets off like anybody
    /// else, and does not have their arms down from one picture to the next.
    @Test(arguments: Person.Who.allCases) func whoeverSetsOffWhileLookingAroundDoesNotJump(who: Person.Who) throws {
        /// The farthest any joint goes in one picture.
        func farthest(havingStoodFor stood: Double) throws -> Float {
            let person = try #require(Person(who, in: .module)), frame = 1.0 / 60
            let joints = try #require(Figure(named: "person-\(who.rawValue)", in: .module)).bones.map {
                try #require(person.node.childNode(withName: $0.name, recursively: true))
            }
            for _ in 0..<Int(stood / frame) { person.live(travelled: 0, seconds: frame, gaze: 0) { _ in 0 } }
            var now = 0.0
            let places = (0..<20).map { i in
                now += ((i > 0 ? 1.4 : 0) - now) * (1 - exp(-frame / 0.085))
                person.live(travelled: now * frame, seconds: frame, gaze: 0) { _ in 0 }
                return joints.map(\.simdWorldPosition)
            }
            return zip(places, places.dropFirst()).map { was, now in zip(was, now).map { simd_distance($0, $1) }.max()! }.max()!
        }
        for stood in [7, 9.7, 10.5, 11, 12, 13] {
            let step = try farthest(havingStoodFor: stood)
            // The foot that they set off with goes 6 of them at most.
            #expect(step < 0.1, "\(step) m, having stood for \(stood) s")
        }
    }

    /// And standing still again, they stand like somebody who never looked around.
    @Test(arguments: Person.Who.allCases) func whoeverWasCalledAwayFromLookingAroundIsDoneWithIt(who: Person.Who) throws {
        /// Where their hands and their head are after doing one thing after another.
        func after(_ plan: [(seconds: Double, speed: Double)]) throws -> [SIMD3<Float>] {
            let person = try #require(Person(who, in: .module))
            for (seconds, speed) in plan {
                for _ in 0..<Int((seconds / Self.frame).rounded()) { person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 } }
            }
            return try ["L Hand", "R Hand", "Head"].map { try #require(person.node.childNode(withName: "Bip01 " + $0, recursively: true)).simdWorldPosition }
        }
        func apart(_ one: [SIMD3<Float>], _ other: [SIMD3<Float>]) -> Float { zip(one, other).map { simd_distance($0, $1) }.max()! }
        #expect(apart(try after([(11, 0)]), try after([(6, 0), (0.5, 1.4), (4.5, 0)])) > 0.08, "or nobody is looking around")
        // By then they stand on both feet again.
        let called = apart(try after([(11, 0), (0.5, 1.4), (2, 0)]), try after([(6, 0), (0.5, 1.4), (7, 0)]))
        #expect(called < 0.002, "\(called) m")
    }

    // MARK: - What there is to hear of them

    /// So many frames at a speed, what was heard in each, and how far each foot was
    /// off the ground in it: its heel or its toe, whichever was nearer to as low as
    /// it ever goes.
    private func went(_ person: Person, _ speeds: [Double]) throws -> (heard: [Person.Sounds], up: [SIMD2<Float>]) {
        let joints = try ["L Foot", "L Toe0", "R Foot", "R Toe0"].map { try #require(person.node.childNode(withName: "Bip01 " + $0, recursively: true)) }
        var heard: [Person.Sounds] = [], heights: [[Float]] = []
        for speed in speeds {
            heard.append(person.live(travelled: speed * Self.frame, seconds: Self.frame, gaze: 0) { _ in 0 })
            heights.append(joints.map(\.simdWorldPosition.y))
        }
        let lowest = joints.indices.map { joint in heights.map { $0[joint] }.min()! }
        return (heard, heights.map { SIMD2(min($0[0] - lowest[0], $0[1] - lowest[1]), min($0[2] - lowest[2], $0[3] - lowest[3])) })
    }

    /// **A foot is heard when it is seen to land**, and every one of them is: two to
    /// a stride, walking and running, fresh and worn out, on two bodies that do it
    /// each in their own way.
    @Test(arguments: Person.Who.allCases, [(1.0, false), (1.0, true), (2.8, false)])
    func aFootIsHeardWhenItIsSeenToLand(who: Person.Who, going: (speed: Double, isWeary: Bool)) throws {
        let person = try #require(Person(who, in: .module))
        person.isWeary = going.isWeary
        _ = try went(person, Array(repeating: going.speed, count: 120))
        let (heard, up) = try went(person, Array(repeating: going.speed, count: 300))
        let steps = heard.indices.filter { heard[$0].feet > 0 }
        for step in steps where step > 5 {
            #expect(heard[step].feet == 1)
            let isLanding = [0, 1].contains { foot in up[step][foot] < 0.03 && up[step - 4][foot] > up[step][foot] + 0.01 }
            #expect(isLanding, "frame \(step): \(up[(step - 5)...step])")
        }
        // As many as there were, counted from the other end: each time a foot was
        // well up and then down again.
        let landings = [0, 1].map { foot in
            var isUp = false, count = 0
            for height in up {
                if height[foot] > 0.06 { isUp = true } else if isUp, height[foot] < 0.02 { (isUp, count) = (false, count + 1) }
            }
            return count
        }.reduce(0, +)
        #expect(landings > 10)
        #expect(abs(steps.count - landings) <= 1, "\(steps.count) heard, \(landings) seen")
    }

    /// Breaking into a run and falling back out of it, left and right still take
    /// turns: never two at once, and never a gap where one was missed.
    @Test(arguments: Person.Who.allCases) func noStepIsLostOnTheWayToARun(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        let speeds = (0..<600).map { 1.9 - 0.9 * cos(Double($0) / 40) }
        _ = try went(person, Array(repeating: 1, count: 60))
        let heard = try went(person, speeds).heard
        let steps = heard.indices.filter { heard[$0].feet > 0 }, gaps = zip(steps, steps.dropFirst()).map { $1 - $0 }
        #expect(gaps.min()! >= 8 && gaps.max()! <= 26, "\(gaps)")
        #expect(steps.allSatisfy { heard[$0].feet == 1 })
        #expect(steps.contains { heard[$0].hurry < 0.05 } && steps.contains { heard[$0].hurry > 0.8 })
    }

    @Test func nobodyIsHeardStandingStill() throws {
        let person = try #require(Person(.woman, in: .module))
        #expect(try went(person, Array(repeating: 0, count: 300)).heard.allSatisfy { $0 == Person.Sounds() })
        _ = try went(person, Array(repeating: 1.5, count: 40))
        // Within a second and a half they stand on both feet.
        #expect(try went(person, Array(repeating: 0, count: 300)).heard.dropFirst(45).allSatisfy { $0.feet == 0 })
    }

    /// Whoever stops in the middle of a step puts that foot down as well, and the other one next to it.
    @Test(arguments: Person.Who.allCases) func theLastFootComesDownToo(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        var stops = 0
        for frames in 40..<148 {
            let (_, up) = try went(person, Array(repeating: 1, count: frames) + Array(repeating: 0, count: 1))
            let height = up[up.count - 1], isMidStep = max(height.x, height.y) > 0.03
            let (heard, after) = try went(person, Array(repeating: 0, count: 60))
            let steps = heard.indices.filter { heard[$0].feet > 0 }
            #expect(steps.count <= 3 && steps.allSatisfy { $0 < 45 }, "stopped after \(frames), heard at \(steps)")
            for step in steps { #expect(max(after[step].x, after[step].y) < 0.035, "stopped after \(frames), heard with it \(after[step]) up") }
            guard isMidStep else { continue }
            stops += 1
            #expect(!steps.isEmpty && steps[0] < 18, "stopped after \(frames), heard at \(steps)")
        }
        #expect(stops > 5, "or there is nothing here to hear")
    }

    /// Put down somewhere else in the middle of a run, they stand there. The foot
    /// that was in the air was in the air over there, and is not heard here when they
    /// set off again either.
    @Test(arguments: Person.Who.allCases) func whoeverIsPutBackOnTheirFeetTakesNoStep(who: Person.Who) throws {
        let person = try #require(Person(who, in: .module))
        for frames in 40..<62 {
            _ = try went(person, Array(repeating: 2.8, count: frames))
            person.getUp()
            #expect(try went(person, Array(repeating: 0, count: 30)).heard.allSatisfy { $0 == Person.Sounds() }, "after \(frames)")
            #expect(try went(person, Array(repeating: 1, count: 3)).heard.allSatisfy { $0.feet == 0 }, "setting off after \(frames)")
        }
    }

    /// The frames in which their hands got to it.
    private func reached(_ person: Person, _ seconds: Double, at speed: Double = 0) throws -> [Double] {
        let heard = try went(person, Array(repeating: speed, count: Int(seconds / Self.frame))).heard
        return heard.indices.filter { heard[$0].isAtIt }.map { Double($0) * Self.frame }
    }

    /// Down on one knee first, and only then are they at it.
    @Test(arguments: [Person.Act.stick, .stone, .eat, .stoke, .gather, .lay, .clear, .make(.axe), .make(.spear), .make(.spade)]) func theHandsGetThereOnce(act: Person.Act) throws {
        let person = try #require(Person(.man, in: .module))
        #expect(try reached(person, 1) == [])
        person.perform(act)
        let times = try reached(person, 5)
        #expect(times.count == 1)
        #expect((0.6...1.1).contains(times.first ?? 0), "\(times)")
    }

    /// Asked again while they are at it, they do it again, and it takes no longer than their hands
    /// do.
    @Test func askedAgainTheHandsAreThereAlready() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.gather)
        #expect(try reached(person, 1.3).count == 1)
        person.perform(.gather)
        let again = try reached(person, 3)
        #expect(again.count == 1 && again[0] < Hands.least(for: .gather) + 0.1, "\(again)")
    }

    /// Off again before their hands were there, they never get there. What becomes of it then
    /// is for `PlayerNode` to say.
    @Test func whoWalksOffIsDoneWithIt() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.gather)
        #expect(try reached(person, 0.4) == [])
        person.leave()
        #expect(!person.isBusy && person.hands?.isAtWork == false)
        #expect(try reached(person, 3, at: 1) == [])
    }

    /// Nobody gets up from a fall by leaning on the stick.
    @Test func nobodyWalksOffFromAFall() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.fall)
        _ = try heights(person, over: 0.3)
        person.leave()
        #expect(person.isBusy)
        #expect(try reached(person, 1) == [])
    }

    /// Going down for good is not getting to anything.
    @Test func whoFallsHasNothingInTheirHands() throws {
        let person = try #require(Person(.man, in: .module))
        person.perform(.fall)
        #expect(try reached(person, 4) == [])
    }
}
