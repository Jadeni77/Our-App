import AVFoundation
import Foundation
import simd
import Testing
@testable import FarshoreKit

/// The two bodies of a gull, the one that stands and the one that flies, read from the files that ship.
struct GullFigureTests {
    private static let onItsFeet = ["stand", "alert", "walk", "peck", "call", "spring"], inTheAir = ["flap", "climb", "glide", "brake", "spread"]
    private func stands() throws -> Figure { try #require(Figure(named: "gull-stands", in: .module)) }
    private func flies() throws -> Figure { try #require(Figure(named: "gull-flies", in: .module)) }

    /// Where a skin of it is in a pose, and no other points than those its triangles use.
    private func skin(_ figure: Figure, _ pose: Figure.Pose, part: String = "near") throws -> [SIMD3<Float>] {
        let run = try #require(figure.parts.first { $0.material == part }), joints = figure.joints(of: pose)
        return Set(figure.indices[run.first..<(run.first + run.count)]).sorted().map { figure.skin(Int($0), joints) }
    }
    /// How low its feet are, and how low its bill is.
    private func lowest(_ figure: Figure, _ pose: Figure.Pose) -> (feet: Float, bill: Float) {
        let joints = figure.joints(of: pose)
        func low(_ bones: [String]) -> Float {
            figure.points.indices.reduce(9) { bones.contains(figure.bones[Int(figure.holds[$1][0])].name) ? min($0, figure.skin($1, joints).y) : $0 }
        }
        return (low(["toesL", "toesR"]), low(["head", "jaw"]))
    }
    private func extent(_ points: [SIMD3<Float>]) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        var low = SIMD3<Float>(repeating: 99), high = SIMD3<Float>(repeating: -99)
        for point in points { (low, high) = (simd_min(low, point), simd_max(high, point)) }
        return (low, high)
    }

    @Test func aGullHasEveryMoveTheGameAsksFor() throws {
        let both: [(figure: Figure, moves: [String], near: Int, far: Int)] = [(try stands(), Self.onItsFeet, 5_000, 900), (try flies(), Self.inTheAir, 7_200, 2_900)]
        for (figure, moves, most, fewer) in both {
            for move in moves { #expect(figure.clips[move] != nil, "it cannot \(move)") }
            #expect(figure.clips.count == moves.count)
            func triangles(_ part: String) -> Int { figure.parts.reduce(0) { $0 + ($1.material == part ? $1.count : 0) } / 3 }
            let (near, far) = (triangles("near"), triangles("far"))
            #expect(near > far && near < most, "\(near) triangles")
            #expect(far > 300 && far < fewer, "\(far) triangles from afar")
            #expect(figure.parts.count == 2)
            for bone in ["body", "neck1", "neck2", "head", "tail", "legL", "legR"] { #expect(figure.bone(bone) != nil, "no \(bone)") }
        }
    }

    /// As big as a herring gull: sixty centimetres long, and nearly a metre and a half from tip to tip.
    @Test func itIsAsBigAsAGull() throws {
        let (stands, flies) = (try stands(), try flies())
        let on = extent(try skin(stands, try #require(stands.clips["stand"]).pose(at: 0))), up = extent(try skin(flies, try #require(flies.clips["glide"]).pose(at: 0)))
        #expect((0.55...0.68).contains(on.high.z - on.low.z) && (0.36...0.46).contains(on.high.y), "\(on)")
        #expect((1.32...1.48).contains(up.high.x - up.low.x) && (0.52...0.70).contains(up.high.z - up.low.z), "\(up)")
        #expect(abs(up.high.x + up.low.x) < 0.03, "one wing is longer than the other")
    }

    /// **Its feet are on the ground**, whatever it does down there, and as it walks one of them always is.
    @Test func itsFeetAreOnTheGround() throws {
        let figure = try stands()
        for move in ["stand", "alert", "peck", "call", "walk"] {
            let clip = try #require(figure.clips[move])
            var lows: [Float] = [], bill: Float = 9
            for step in 0..<48 {
                let low = lowest(figure, clip.pose(through: Double(step) / 48))
                lows.append(low.feet)
                bill = min(bill, low.bill)
            }
            #expect((lows.min() ?? -9) > -0.012 && (lows.max() ?? 9) < 0.012, "\(move): from \(lows.min() ?? 0) to \(lows.max() ?? 0) m")
            // What it pecks at lies in the sand.
            #expect(move == "peck" ? bill > -0.03 && bill < 0.005 : bill > 0.08, "\(move): its bill is at \(bill) m")
        }
    }

    /// A foot that stands goes back as fast as the gull gets on: it does not slide.
    @Test func aFootThatStandsStaysWhereItIs() throws {
        let figure = try stands(), walk = try #require(figure.clips["walk"])
        #expect(abs(walk.speed - GullRules.walk) < 0.01, "\(walk.speed) m/s")
        for (side, from) in [("L", 0.04), ("R", 0.54)] {
            let toes = try #require(figure.bone("toes" + side))
            func ahead(_ through: Double) -> Double { Double(figure.joints(of: walk.pose(through: through)).places[toes].z) }
            for step in 0..<10 {
                let at = from + 0.05 * Double(step), gone = ahead(at) - ahead(at + 0.05)
                #expect(abs(gone - walk.stride * 0.05) < 0.003, "\(side) at \(at): \(gone) m and not \(walk.stride * 0.05)")
            }
        }
    }

    /// **It is whole.** Only the sides that face whoever looks are drawn, so where something is missing one looks right
    /// through the bird. From wherever it is seen, along every line through the middle of it there is something to see.
    @Test(arguments: ["stand", "peck", "glide", "flap", "brake"]) func nobodyCanLookThroughIt(does: String) throws {
        let figure = Self.onItsFeet.contains(does) ? try stands() : try flies(), clip = try #require(figure.clips[does])
        let run = try #require(figure.parts.first { $0.material == "near" }), body = try #require(figure.bone("body")), tail = try #require(figure.bone("tail"))
        for through in [0.1, 0.45, 0.8] {
            let joints = figure.joints(of: clip.pose(through: through)), from = joints.places[body], to = joints.places[tail]
            let points = figure.points.indices.map { figure.skin($0, joints) }
            // All but its open wings.
            var sides: [(a: SIMD3<Float>, ab: SIMD3<Float>, ac: SIMD3<Float>)] = []
            for at in stride(from: run.first, to: run.first + run.count, by: 3) {
                let (a, b, c) = (points[Int(figure.indices[at])], points[Int(figure.indices[at + 1])], points[Int(figure.indices[at + 2])])
                if simd_distance((a + b + c) / 3, from) < 0.45, abs(a.x) < 0.25 { sides.append((a, b - a, c - a)) }
            }
            var open: [SIMD3<Float>] = []
            for part in [Float(-0.3), 0, 0.3, 0.6] {
                let middle = from + (to - from) * part
                for n in 0..<80 {
                    // Evenly from all round.
                    let up = 1 - (Float(n) + 0.5) / 40, round = Float(n) * 2.39996, out = SIMD3(sqrt(1 - up * up) * cos(round), up, sqrt(1 - up * up) * sin(round))
                    let isThere = sides.contains { side in
                        let across = simd_cross(out, side.ac), facing = simd_dot(side.ab, across)
                        // Turned towards whoever looks from out there.
                        guard simd_dot(simd_cross(side.ab, side.ac), out) > 0, abs(facing) > 1e-9 else { return false }
                        let way = middle - side.a, u = simd_dot(way, across) / facing, v = simd_dot(out, simd_cross(way, side.ab)) / facing
                        return u >= 0 && v >= 0 && u + v <= 1
                    }
                    if !isThere { open.append(out) }
                }
            }
            // Where a wing is bent far ahead a line in some thousands still goes past two edges of its skin.
            #expect(open.count < 2, "\(through) through it one sees through it from \(open.count) of 320 sides, as \(open)")
        }
    }

    // MARK: - From one body to the other

    /// **Nobody sees that they are two.** Where one takes over, its bill, its back and its tail are where those of the other one are.
    @Test func oneTakesOverWhereTheOtherIs() throws {
        let (stands, flies) = (try stands(), try flies())
        let before = extent(try skin(stands, try #require(stands.clips["spring"]).pose(through: 1))), after = extent(try skin(flies, try #require(flies.clips["spread"]).pose(at: 0)))
        let up = Float(GullRules.leap)
        func bone(_ figure: Figure, _ clip: String, _ name: String, _ through: Double) throws -> SIMD3<Float> {
            figure.joints(of: try #require(figure.clips[clip]).pose(through: through)).places[try #require(figure.bone(name))]
        }
        #expect(abs(before.high.z - after.high.z) < 0.02, "its bill: \(before.high.z) and \(after.high.z)")
        #expect(abs(before.low.y - after.low.y - up) < 0.02, "its feet: \(before.low.y) and \(after.low.y + up)")
        for name in ["head", "tail"] {
            let one = try bone(stands, "spring", name, 1), other = try bone(flies, "spread", name, 0) + SIMD3(0, up, 0)
            #expect(simd_distance(one, other) < 0.07, "its \(name): \(one) and \(other)")
        }
        #expect((before.high.x - before.low.x) < 0.32 && (after.high.x - after.low.x) < 1.15, "its wings are open already: \(after)")
    }

    /// The rules know how long all that takes and how high up its body is, without ever having seen it.
    @Test func theRulesKnowIt() throws {
        let (stands, flies) = (try stands(), try flies())
        for (move, seconds) in [("peck", GullRules.pecking), ("call", GullRules.calling), ("spring", GullRules.springing)] {
            #expect(abs(try #require(stands.clips[move]).seconds - seconds) < 0.05, "\(move)")
        }
        let brake = try #require(flies.clips["brake"])
        for step in 0..<8 {
            let pose = brake.pose(through: Double(step) / 8), low = extent(try skin(flies, pose)).low.y
            #expect(abs(low + Float(GullRules.touch)) < 0.01, "\(-low) m")
            #expect(lowest(flies, pose).feet == low, "something else comes down first")
        }
    }

    // MARK: - What it does up there

    /// On its way its legs lie under its tail. They hung out below it, and stuck out beside it.
    @Test func itsLegsAreUnderItsTail() throws {
        let figure = try flies()
        for move in ["flap", "glide"] {
            let clip = try #require(figure.clips[move])
            for step in 0..<6 {
                let joints = figure.joints(of: clip.pose(through: Double(step) / 6))
                func skin(of bones: [String]) -> [SIMD3<Float>] {
                    figure.points.indices.filter { bones.contains(figure.bones[Int(figure.holds[$0][0])].name) }.map { figure.skin($0, joints) }
                }
                let feet = extent(skin(of: ["toesL", "toesR"])), tail = extent(skin(of: ["tail"]))
                #expect(feet.low.y > tail.low.y - 0.045, "\(move): they hang \(tail.low.y - feet.low.y) m below its tail")
                #expect(feet.high.x < tail.high.x + 0.01 && feet.low.x > tail.low.x - 0.01, "\(move): \(feet) beside \(tail)")
            }
        }
    }

    /// Its wings go up and down when they beat, and hardly at all when it glides.
    @Test func itsWingsBeat() throws {
        let figure = try flies()
        let known: [(String, Float, Float)] = [("flap", 0.45, 1.3), ("climb", 0.6, 1.5), ("brake", 0.3, 1.2), ("glide", 0, 0.1)]
        for (move, far, most) in known {
            let clip = try #require(figure.clips[move])
            var tips: [Float] = []
            for step in 0..<20 {
                let skin = try skin(figure, clip.pose(through: Double(step) / 20))
                tips.append(skin.max { $0.x < $1.x }?.y ?? 0)
            }
            let swing = (tips.max() ?? 0) - (tips.min() ?? 0)
            #expect(swing >= far && swing <= most, "\(move): \(swing) m")
        }
        #expect((0.3...0.45).contains(try #require(figure.clips["flap"]).seconds))
    }

    /// Both ends of everything that goes round and round fit together.
    @Test func whatGoesRoundHasNoSeam() throws {
        for (figure, moves) in [(try stands(), ["stand", "alert", "walk"]), (try flies(), ["flap", "climb", "glide", "brake"])] {
            for move in moves {
                let clip = try #require(figure.clips[move]), steps = 40
                var poses: [[SIMD3<Float>]] = [], changes: [Float] = []
                for step in 0...steps {
                    let at = clip.seconds * (Double(step) / Double(steps) - 0.5)
                    poses.append(try skin(figure, clip.pose(at: at), part: "far"))
                }
                for (one, next) in zip(poses, poses.dropFirst()) {
                    changes.append(zip(one, next).map { simd_distance($0, $1) }.max() ?? 0)
                }
                let seam = max(changes[steps / 2 - 1], changes[steps / 2]), usual = changes.max() ?? 0
                #expect(seam <= usual + 1e-6 && usual < 0.45, "\(move): \(seam) m, and \(usual) at most")
            }
        }
    }

    // MARK: - What it says

    /// **Its bill opens with every cry that is heard**, and closes in between. The recording is of a real one, and so is the time it takes.
    @Test func itsBillOpensWithEveryCry() throws {
        let figure = try stands(), call = try #require(figure.clips["call"]), jaw = try #require(figure.bone("jaw"))
        func open(_ at: Double) -> Float { call.pose(at: at).turns[jaw].angle }
        let file = try AVAudioFile(forReading: try #require(Bundle.module.url(forResource: "sound-gull", withExtension: "m4a")))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let all = Array(UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength))), rate = file.processingFormat.sampleRate
        let take = all.count / Noise.gull.takes, hop = Int(rate / 50)
        for n in 0..<Noise.gull.takes {
            let one = Array(all[(n * take)..<((n + 1) * take)])
            var loud: [Float] = []
            for at in stride(from: 0, to: one.count - 2 * hop, by: hop) {
                var sum: Float = 0
                for i in at..<(at + 2 * hop) { sum += one[i] * one[i] }
                loud.append((sum / Float(2 * hop)).squareRoot())
            }
            let most = loud.max() ?? 0
            // Every moment that is louder than all within a tenth of a second.
            var cries: [Double] = []
            for i in 31..<(loud.count - 5) where loud[i] > most * 0.3 {
                let around = loud[(i - 5)...(i + 5)].max() ?? 0
                if loud[i] == around { cries.append(Double(i) / 50 + 0.02) }
            }
            #expect((10...12).contains(cries.count), "take \(n) has \(cries.count)")
            var widest: Float = 0
            for step in 0..<220 { widest = max(widest, open(Double(step) / 50)) }
            let opened = cries.map(open), least = opened.min() ?? 0
            #expect(least > 0.4 * widest, "take \(n): \(opened), and \(widest) at most")
            let between = zip(cries, cries.dropFirst()).map { one, next in open((one + next) / 2) }, shut = between.max() ?? 1
            #expect(shut < 0.45 * widest, "take \(n): \(between)")
        }
        #expect(open(0) < 0.05 && open(call.seconds) < 0.05)
    }
}
