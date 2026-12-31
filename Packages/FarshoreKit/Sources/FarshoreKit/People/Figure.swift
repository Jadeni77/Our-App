import Foundation
import simd

/// A person or a deer: bones, skin, and every way they can move.
///
/// Read from a `.body` file, which `Tools/farshore-assets/people.py` and `deer/make.py` write.
/// The game drives the bones itself rather than handing clips to SceneKit's
/// animation players, because the two things that make somebody look as if they
/// are really there both need it: a stride exactly as long as the ground
/// covered, and feet that find a hillside.
///
/// The figure stands at its own origin, looks along +z, and has +x on its left.
struct Figure {
    struct Bone: Equatable {
        let name: String
        /// Always earlier in the list than the bone itself; −1 for the hips.
        let parent: Int
        /// From the parent's joint, in the parent's own frame.
        let offset: SIMD3<Float>
        /// Which of `Pose.slides` is how far it is from there, for one that gives. None of a person's does.
        var slide: Int?
    }

    /// How each bone is turned within its parent, where the hips are, and where the ankles
    /// belong.
    struct Pose {
        var hips: SIMD3<Float>
        var turns: [simd_quatf]
        /// The left one and the right one, in the figure's own space, and of a deer all four hooves, those in front first. As recorded they are where
        /// the turns put them. Half way to another pose they belong half way between, and
        /// `Footing` bends the legs until they are there. By the turns alone the feet would slide,
        /// and be up to 15 centimetres in the ground between two poses that are both on it.
        var ankles: [SIMD3<Float>]
        /// How far the joints that give are from where they are as a rule. Empty if none of them is: a deer's neck only stretches
        /// when it gets down to the grass.
        var slides: [SIMD3<Float>] = []

        /// Where a joint is in its parent's own frame.
        func offset(of bone: Int, in bones: [Bone]) -> SIMD3<Float> {
            guard let slide = bones[bone].slide, slides.indices.contains(slide) else { return bones[bone].offset }
            return bones[bone].offset + slides[slide]
        }

        /// On the way to another pose: 0 is here, 1 is there.
        func toward(_ other: Pose, _ t: Float) -> Pose {
            if t <= 0 { return self }
            if t >= 1 { return other }
            var mixed = self
            mixed.hips = simd_mix(hips, other.hips, SIMD3(repeating: t))
            for i in ankles.indices { mixed.ankles[i] = simd_mix(ankles[i], other.ankles[i], SIMD3(repeating: t)) }
            for i in turns.indices { mixed.turns[i] = Figure.between(turns[i], other.turns[i], t) }
            if !slides.isEmpty || !other.slides.isEmpty {
                mixed.slides = (0..<max(slides.count, other.slides.count)).map { i in
                    let (here, there) = (slides.isEmpty ? .zero : slides[i], other.slides.isEmpty ? .zero : other.slides[i])
                    return simd_mix(here, there, SIMD3(repeating: t))
                }
            }
            return mixed
        }
    }

    struct Clip {
        let frames: Int
        let fps: Double
        let loops: Bool
        /// Metres per second this was walked at. Zero for standing still.
        let speed: Double
        var hips: [SIMD3<Float>]
        /// Frame by frame, every bone in order.
        var turns: [simd_quatf]
        let bones: [Bone]
        /// Which of the bones are the feet: `Figure.feet`.
        let feet: [Int]
        /// How far from where the turns put it each of them belongs, frame by frame. Empty if it is
        /// there that they belong.
        var shifts: [[SIMD3<Float>]] = []
        /// `Pose.slides`, frame by frame. Empty if nothing gives.
        var slides: [[SIMD3<Float>]] = []

        var seconds: Double { Double(loops ? frames : max(frames - 1, 1)) / fps }
        /// Metres from one left footfall to the next.
        var stride: Double { speed * seconds }

        /// Round and round if it loops; otherwise it stops at its last frame.
        func pose(at time: Double) -> Pose {
            var at = time * fps
            if loops {
                at = at.truncatingRemainder(dividingBy: Double(frames))
                if at < 0 { at += Double(frames) }
            } else {
                at = min(max(at, 0), Double(frames - 1))
            }
            let first = min(Int(at), frames - 1)
            let next = loops ? (first + 1) % frames : min(first + 1, frames - 1)
            let part = Float(at - Double(first))
            var pose = frame(first).toward(frame(next), part)
            // Out of the turns between two frames as well: a foot goes round its knee in an arc.
            // The straight way is shorter, and running their knees would tremble.
            let places = Figure.joints(of: pose, bones).places
            pose.ankles = feet.map { places[$0] }
            if !shifts.isEmpty {
                for i in feet.indices { pose.ankles[i] += simd_mix(shifts[first][i], shifts[next][i], SIMD3(repeating: part)) }
            }
            return pose
        }

        /// `through` is how far along it is, 0…1.
        func pose(through: Double) -> Pose { pose(at: through * seconds) }

        /// The same, to the other side. That goes for bones that are as even as a deer's: each of them is called what the one across from it is, but for
        /// the last letter, and none of them is turned as the skin was modelled.
        var mirrored: Clip {
            func across(_ at: SIMD3<Float>) -> SIMD3<Float> { SIMD3(-at.x, at.y, at.z) }
            let names = bones.map(\.name), others = names.indices.map { i -> Int in
                let name = names[i], end = name.last == "L" ? "R" : name.last == "R" ? "L" : nil
                return end.flatMap { names.firstIndex(of: name.dropLast() + $0) } ?? i
            }
            var turned: [simd_quatf] = []
            for n in 0..<frames {
                for other in others {
                    let turn = turns[n * bones.count + other].vector
                    turned.append(simd_quatf(vector: SIMD4(turn.x, -turn.y, -turn.z, turn.w)))
                }
            }
            let swapped = feet.map { foot in feet.firstIndex(of: others[foot]) ?? 0 }
            return Clip(frames: frames, fps: fps, loops: loops, speed: speed, hips: hips.map(across), turns: turned, bones: bones, feet: feet,
                        shifts: shifts.map { shift in swapped.map { across(shift[$0]) } }, slides: slides.map { $0.map(across) })
        }

        func frame(_ n: Int) -> Pose {
            Pose(hips: hips[n], turns: Array(turns[(n * bones.count)..<((n + 1) * bones.count)]), ankles: [], slides: slides.isEmpty ? [] : slides[n])
        }
    }

    /// One run of triangles painted from one picture.
    struct Part: Decodable {
        let material: String
        let first: Int
        let count: Int
    }

    let bones: [Bone]
    let clips: [String: Clip]
    let parts: [Part]
    let height: Double

    let points: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let uvs: [SIMD2<Float>]
    let weights: [SIMD4<Float>]
    let holds: [SIMD4<UInt16>]
    let indices: [UInt16]
    /// Undoes the pose the skin was modelled in, bone by bone.
    let unposed: [simd_float4x4]
    /// The other shape that its skin has, and that is how far points of it go for that, as it was modelled. The eyes of a person are
    /// shut in it, and a hare is as round as it is while it sits.
    let other: [(point: Int, off: SIMD3<Float>)]

    func bone(_ name: String) -> Int? { Self.bone(name, in: bones) }

    /// How much another way every point faces once the skin has gone that far, and that is as much as the triangles around it have turned.
    func turns(after off: [SIMD3<Float>]) -> [SIMD3<Float>] {
        // By where they are: along a seam of the picture on the skin there are two points in one place.
        var sums: [SIMD3<Float>: (before: SIMD3<Float>, after: SIMD3<Float>)] = [:]
        func three(_ first: Int) -> [Int] { [Int(indices[first]), Int(indices[first + 1]), Int(indices[first + 2])] }
        for first in stride(from: 0, to: indices.count, by: 3) {
            let corners = three(first)
            if corners.contains(where: { off[$0] != .zero }) { for corner in corners { sums[points[corner]] = (.zero, .zero) } }
        }
        for first in stride(from: 0, to: indices.count, by: 3) {
            let corners = three(first), was = corners.map { points[$0] }
            guard was.contains(where: { sums[$0] != nil }) else { continue }
            let now = zip(was, corners).map { $0 + off[$1] }
            let before = simd_cross(was[1] - was[0], was[2] - was[0]), after = simd_cross(now[1] - now[0], now[2] - now[0])
            for place in was {
                sums[place]?.before += before
                sums[place]?.after += after
            }
        }
        return zip(points, normals).map { point, normal in
            guard let sum = sums[point], simd_length(sum.before) > 0, simd_length(sum.after) > 0 else { return .zero }
            return simd_quatf(from: simd_normalize(sum.before), to: simd_normalize(sum.after)).act(normal) - normal
        }
    }

    /// What anybody stands on: a person has the first two, and a deer the others.
    static let feet = ["L Foot", "R Foot", "forehoofL", "forehoofR", "hindhoofL", "hindhoofR"]

    /// People's are called what the studio called them.
    private static func bone(_ name: String, in bones: [Bone]) -> Int? { bones.firstIndex { $0.name == "Bip01 " + name || $0.name == name } }

    typealias Joints = (turns: [simd_quatf], places: [SIMD3<Float>])

    /// Every joint in the figure's own space.
    func joints(of pose: Pose) -> Joints { Self.joints(of: pose, bones) }

    private static func joints(of pose: Pose, _ bones: [Bone]) -> Joints {
        var turns = pose.turns, places = [SIMD3<Float>](repeating: pose.hips, count: bones.count)
        for (i, bone) in bones.enumerated() where bone.parent >= 0 {
            turns[i] = turns[bone.parent] * pose.turns[i]
            places[i] = places[bone.parent] + turns[bone.parent].act(pose.offset(of: i, in: bones))
        }
        return (turns, places)
    }

    /// The way from the ankle to the toes, of the left foot and of the right one.
    func feet(of pose: Pose) -> [SIMD3<Float>] {
        let places = joints(of: pose).places
        return ["L", "R"].compactMap { side in bone(side + " Foot").flatMap { ankle in bone(side + " Toe0").map { places[$0] - places[ankle] } } }
    }

    /// Where the toes are, seen from above: the left ones and the right ones.
    func toes(of pose: Pose) -> [SIMD3<Float>] {
        let places = joints(of: pose).places
        return ["L Toe0", "R Toe0"].compactMap(bone).map { places[$0] * SIMD3(1, 0, 1) }
    }

    /// Where a point of the skin is, in the same space: every bone that holds it has its say.
    /// - Parameter off: how far it has gone for another shape, as it was modelled.
    func skin(_ point: Int, _ joints: Joints, _ off: SIMD3<Float> = .zero) -> SIMD3<Float> {
        let says = weights[point], bones = holds[point]
        var at = SIMD3<Float>.zero
        for i in 0..<4 where says[i] > 0 { at += says[i] * carried(point, by: Int(bones[i]), joints, off) }
        return at
    }

    /// Where it would be if that bone alone held it.
    func carried(_ point: Int, by bone: Int, _ joints: Joints, _ off: SIMD3<Float> = .zero) -> SIMD3<Float> {
        let at = unposed[bone] * SIMD4(points[point] + off, 1)
        return joints.turns[bone].act(SIMD3(at.x, at.y, at.z)) + joints.places[bone]
    }

    /// The short way round, or the other one. Straight-line mixing and renormalising, which over
    /// the small angles between two frames cannot be told from the arc.
    static func between(_ a: simd_quatf, _ b: simd_quatf, _ t: Float, isLong: Bool = false) -> simd_quatf {
        let other = (simd_dot(a.vector, b.vector) < 0) != isLong ? -b.vector : b.vector
        return simd_quatf(vector: simd_normalize(simd_mix(a.vector, other, SIMD4(repeating: t))))
    }
}

extension Figure {
    /// When each foot comes down, left and then right, as a share of the stride.
    ///
    /// Read off the legs themselves: from the top of its swing, a foot has landed
    /// once the heel or the toe is as low as it ever goes. No two people do it at
    /// the same moment, nor one person walking and running.
    func landing(of clip: Clip) -> SIMD2<Double> {
        let frames = 60, poses = (0..<frames).map { joints(of: clip.pose(through: Double($0) / Double(frames))).places }
        func lands(_ side: String) -> Double {
            let joints = [bone(side + " Foot"), bone(side + " Toe0")].compactMap { $0 }
            guard !joints.isEmpty else { return 0 }
            let lowest = joints.map { joint in poses.map { $0[joint].y }.min()! }
            let height = poses.map { places in zip(joints, lowest).map { places[$0].y - $1 }.min()! }
            let top = height.indices.max { height[$0] < height[$1] }!
            let down = (1...frames).first { height[(top + $0) % frames] < 0.012 } ?? 0
            return Double((top + down) % frames) / Double(frames)
        }
        return SIMD2(lands("L"), lands("R"))
    }

    /// When the left foot swings past the right one, as a share of the stride.
    func passing(of clip: Clip) -> Double {
        let frames = 60, ahead = (0...frames).map { clip.pose(through: Double($0) / Double(frames)).ankles }.map { $0[0].z - $0[1].z }
        return Double((1...frames).first { ahead[$0 - 1] <= 0 && ahead[$0] > 0 } ?? 0) / Double(frames)
    }
}

// MARK: - The file

extension Figure {
    private struct Header: Decodable {
        struct Bone: Decodable { let name: String; let parent: Int; let offset: [Float] }
        struct Clip: Decodable { let name: String; let frames: Int; let fps: Double; let loops: Bool; let speed: Double; let at: Int; let slidesAt: Int? }
        let bones: [Bone]
        /// The other shape of the skin is called lids in there. Those of people were the first.
        let vertices, indices, indicesAt, inverseAt, lids, lidsAt: Int
        let parts: [Part]
        let clips: [Clip]
        let height: Double
        /// The bones that give.
        let slides: [Int]?
    }

    /// Bytes each: a point, a normal, a texture coordinate, four weights, four bones.
    private static let vertexSize = 28
    /// And one of the other shape: which point it is, and how far it goes.
    private static let otherSize = 16

    init?(named name: String, in bundle: Bundle) {
        guard let url = bundle.url(forResource: name, withExtension: "body"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        self.init(data)
    }

    init?(_ data: Data) {
        guard data.count > 8, data.prefix(4) == Data("FSB1".utf8) else { return nil }
        let start = 8 + Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard data.count >= start,
              let head = try? JSONDecoder().decode(Header.self, from: data.subdata(in: 8..<start)) else { return nil }
        // A file cut short must be refused here: past this line every read
        // trusts the header.
        let room = data.count - start, count = head.bones.count, slides = head.slides ?? []
        guard count > 0, head.vertices * Self.vertexSize <= room, head.indicesAt + head.indices * 2 <= room,
              head.inverseAt + count * 64 <= room, head.lidsAt + head.lids * Self.otherSize <= room,
              head.bones.enumerated().allSatisfy({ $0.element.offset.count == 3 && $0.element.parent < $0.offset }),
              head.clips.allSatisfy({ $0.frames > 0 && $0.at + $0.frames * (12 + count * 8) <= room }),
              head.clips.allSatisfy({ clip in clip.slidesAt.map { $0 + clip.frames * slides.count * 12 <= room } ?? true }),
              slides.allSatisfy((0..<count).contains) else { return nil }

        let bones = head.bones.enumerated().map { i, bone in
            Bone(name: bone.name, parent: bone.parent, offset: SIMD3(bone.offset[0], bone.offset[1], bone.offset[2]), slide: slides.firstIndex(of: i))
        }
        self.bones = bones
        parts = head.parts
        height = head.height

        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        var weights: [SIMD4<Float>] = [], holds: [SIMD4<UInt16>] = []
        var indices: [UInt16] = [], unposed: [simd_float4x4] = [], clips: [String: Clip] = [:], other: [(point: Int, off: SIMD3<Float>)] = []
        data.withUnsafeBytes { raw in
            func f32(_ at: Int) -> Float { raw.loadUnaligned(fromByteOffset: start + at, as: Float32.self) }
            func i16(_ at: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: start + at, as: Int16.self)) }
            func i8(_ at: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: start + at, as: Int8.self)) / 127 }
            func u8(_ at: Int) -> UInt8 { raw[start + at] }
            for v in 0..<head.vertices {
                let at = v * Self.vertexSize
                points.append(SIMD3(f32(at), f32(at + 4), f32(at + 8)))
                normals.append(simd_normalize(SIMD3(i8(at + 12), i8(at + 13), i8(at + 14)) + SIMD3(0, 1e-6, 0)))
                uvs.append(SIMD2(i16(at + 16), i16(at + 18)) / 8192)
                weights.append(SIMD4(Float(u8(at + 20)), Float(u8(at + 21)), Float(u8(at + 22)), Float(u8(at + 23))) / 255)
                holds.append(SIMD4(UInt16(u8(at + 24)), UInt16(u8(at + 25)), UInt16(u8(at + 26)), UInt16(u8(at + 27))))
            }
            indices = (0..<head.indices).map { raw.loadUnaligned(fromByteOffset: start + head.indicesAt + $0 * 2, as: UInt16.self) }
            unposed = (0..<count).map { bone in
                let at = head.inverseAt + bone * 64
                func column(_ c: Int) -> SIMD4<Float> { SIMD4(f32(at + c * 16), f32(at + c * 16 + 4), f32(at + c * 16 + 8), f32(at + c * 16 + 12)) }
                return simd_float4x4(column(0), column(1), column(2), column(3))
            }
            other = (0..<head.lids).map { n in
                let at = head.lidsAt + n * Self.otherSize
                return (Int(raw.loadUnaligned(fromByteOffset: start + at, as: UInt32.self)), SIMD3(f32(at + 4), f32(at + 8), f32(at + 12)))
            }.filter { $0.point < head.vertices }
            let feet = Self.feet.compactMap { Self.bone($0, in: bones) }
            for clip in head.clips {
                let turnsAt = clip.at + clip.frames * 12
                clips[clip.name] = Clip(
                    frames: clip.frames, fps: clip.fps, loops: clip.loops, speed: clip.speed,
                    hips: (0..<clip.frames).map { SIMD3(f32(clip.at + $0 * 12), f32(clip.at + $0 * 12 + 4), f32(clip.at + $0 * 12 + 8)) },
                    turns: (0..<(clip.frames * count)).map { i in
                        let at = turnsAt + i * 8
                        return simd_quatf(vector: simd_normalize(SIMD4(i16(at), i16(at + 2), i16(at + 4), i16(at + 6))))
                    },
                    bones: bones, feet: feet,
                    slides: clip.slidesAt.map { at in
                        (0..<clip.frames).map { frame in
                            slides.indices.map { slide in
                                let at = at + (frame * slides.count + slide) * 12
                                return SIMD3(f32(at), f32(at + 4), f32(at + 8))
                            }
                        }
                    } ?? [])
            }
        }
        self.points = points
        self.normals = normals
        self.uvs = uvs
        self.weights = weights
        self.holds = holds
        self.indices = indices
        self.unposed = unposed
        self.other = other
        self.clips = clips
    }
}
