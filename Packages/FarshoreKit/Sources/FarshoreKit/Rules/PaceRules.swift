import Foundation

/// How fast a deer goes becomes what its legs do.
///
/// It has four ways of going, and they are not faster and slower ones of the same thing: walking, its feet come down one after the
/// other, trotting, two by two, and in flight all at once. Half of one and half of another is no way of going at all. So it is in one of
/// them at a time, and only goes over from one into the next.
enum PaceRules {
    enum Pace: String, CaseIterable, Sendable { case walk, trot, canter, flight }

    /// How fast each of them was measured, how far it goes in one stride, and when in it the left forehoof lands.
    struct Strides: Sendable {
        let walk, trot, canter, flight: GaitRules.Pace
        var landing: [Pace: Double] = [:]

        subscript(_ pace: Pace) -> GaitRules.Pace {
            switch pace {
            case .walk: return walk
            case .trot: return trot
            case .canter: return canter
            case .flight: return flight
            }
        }
    }

    /// Metres a second up to which it goes in each of them. Above that it is the next one.
    private static let most: [(pace: Pace, speed: Double)] = [(.walk, 2.0), (.trot, 4.1), (.canter, 6.3), (.flight, .infinity)]
    /// How far past that it is before it changes: at the very speed it would change its mind with every step.
    private static let doubt = 0.25
    /// Seconds from one into the next.
    private static let over = 0.28
    /// Turning by one radian it takes as many steps as for that many metres straight on. Its hooves are not far from its middle, so
    /// while one of them stands on the ground it can only go round by so much.
    private static let round = 1.15
    /// Metres that it gets on by, from when a hoof comes down until it is under it.
    private static let under = 0.34

    static func pace(at speed: Double, after last: Pace?) -> Pace {
        func fits(_ speed: Double) -> Pace { most.first { speed <= $0.speed }?.pace ?? .flight }
        guard let last else { return fits(speed) }
        let (slower, faster) = (fits(speed - doubt), fits(speed + doubt))
        return slower == last || faster == last ? last : fits(speed)
    }

    /// Four legs, and how far they are in what they do.
    struct Legs {
        struct Going: Equatable {
            let pace: Pace
            /// Where in the stride, 0…1.
            var phase: Double
            /// How much of it there is to be seen. All of them together are 1.
            var part: Double
        }
        /// What they do now, the latest last. More than one only while they go over from one pace into the next.
        private(set) var mix: [Going] = []
        /// 0 is standing, 1 is under way.
        private(set) var moving = 0.0
        /// How far its legs swing, 0…1: turning on the spot it lifts them and hardly puts them forward.
        private(set) var along = 0.0
        /// Radians that a hoof comes down ahead of where it belongs: the deer is right over it halfway through the time that it stands there.
        private(set) var ahead = 0.0
        /// Metres and radians a second, as they are seen: a step more or less in one picture is not to be seen in the legs.
        private(set) var speed = 0.0, spin = 0.0

        /// - Parameter turning: by how much it has gone round meanwhile.
        mutating func go(_ distance: Double, turning: Double = 0, seconds: Double, _ strides: Strides) {
            guard seconds > 0 else { return }
            let soon = 1 - exp(-seconds * 14)
            speed += (distance / seconds - speed) * soon
            spin += (turning / seconds - spin) * soon
            if distance == 0, speed < 0.02 { speed = 0 }
            if turning == 0, abs(spin) < 0.02 { spin = 0 }
            let fast = hypot(speed, spin * PaceRules.round), t = min(fast / 0.8, 1)
            moving = t * t * (3 - 2 * t)
            guard moving > 0 else { return (mix, along, ahead) = ([], 0, 0) }

            let now = PaceRules.pace(at: speed, after: mix.last?.pace)
            if let last = mix.last, last.pace != now {
                let since = last.phase - (strides.landing[last.pace] ?? 0), phase = (strides.landing[now] ?? 0) + since
                mix.append(Going(pace: now, phase: phase - floor(phase), part: 0))
            } else if mix.isEmpty {
                mix = [Going(pace: now, phase: 0, part: 1)]
            }
            // Only just moving, its steps are as short as it is slow.
            let reach = max(moving, 0.4), steps = hypot(distance, turning * PaceRules.round)
            for i in mix.indices { mix[i].phase = GaitRules.advance(mix[i].phase, by: steps, stride: strides[mix[i].pace].stride * reach) }
            along = moving * speed / fast
            ahead = PaceRules.under * reach * spin / fast
            guard mix.count > 1 else { return }
            // The latest takes over from all of the others.
            let part = min(mix[mix.count - 1].part + seconds / PaceRules.over, 1), others = mix.dropLast().map(\.part).reduce(0, +)
            for i in mix.indices.dropLast() { mix[i].part *= others > 0 ? (1 - part) / others : 0 }
            mix[mix.count - 1].part = part
            if part == 1 { mix = [mix[mix.count - 1]] }
        }
    }
}
