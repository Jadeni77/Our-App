#if DEBUG
import Foundation
import os

/// Posed shots, for looking at the game without playing it.
///
/// `scripts/farshore-shot.sh` runs the app on a simulator with no window and
/// nobody to tap it, so these stand in for the player: what time it is, where
/// they are, which way they face. One launch can hold several, and the script
/// calls for the next with a notification. Not in the build that ships.
///
///     -stage "time 0.3 heading -1.57; time 0.68 x 230 z 250 pitch 0.3"
///
/// time, x, z, heading, pitch, facing, near (metres to the camera), walk (how
/// far the stick is pushed), who (0 or 1), act (1 gathers, 2 lays a fire),
/// forage (stand at that bush or spring), stay (1: they are where the last pose left them, and at what they do there,
/// and only the view turns to that heading), hold (lean on the button), left (1 for
/// left-handed mode, 0 for the other, and it stays as it is set), stats. water,
/// food and warmth say how much of each is left, wood and stone how many of them are
/// carried, axe 1 or 0 whether they have one, and fuel how many seconds are left in every
/// fire. spare 1 says that there is another fire far away, so that this one can be put out,
/// and dropped that what they left behind is lying so many metres in front of them. shelter says
/// of how many logs one stands there, `away` metres ahead of them and turned by `slant`, and log 1 that there is
/// one more that they take on their shoulder: give it a `wait` of 5. As with clearing, only the first pose can say
/// so. deer says how many of them are `away` metres ahead of them, and does what those are at: graze, look, walk, run,
/// or lie there after a spear has hit them. gulls puts them so many metres away from the nearest gull that stands on a beach,
/// looking at it, and crabs, hares and shoal do the same with one of those: with `beside` that is so many metres to the right of where they look.
/// line has them fish there, and the picture waits for the moment: when it waits, bites, pulls or dashes, when it strains or slackens because they
/// do the wrong thing, or when they have a catch.
/// trap 0 stands a trap `away` metres in front of them, turned by `slant`, and trap 1 one with a hare in it.
/// carve 1 has them take the meat of the deer within their reach, and catch 1 the crab, or the hare: give it a `wait`
/// of 1 to 4. roast 1 has them roast a piece of it at the fire that they stand at, and 2 a fish: that takes 9. aim 1 has them aim their
/// spear at whatever is in the middle of the picture, and 2 throw it as well: give it a `wait` of 3, or of 6. reply is what
/// the button has to say: hold, wood, stone or both. screen is what is over it —
/// see `Game.show`, where "bare" is the title with no title on it; hint and
/// moment are the line of text. ef, er, eu, af, ar, au and fov move the title's
/// camera — see `Staging` — and hour is what time it is there. clearing leaves
/// out everything that grows within that many metres of the landing, and only
/// works in the first pose, because that is when the island is planted.
///
/// Sharing takes two, and a file on the Mac that plays the part of iCloud:
///
///     -cloud <that file> -me <who this phone belongs to there> -home <a folder for the islands of this one>
///
/// name is what they want to be called, invite 1 has them invite somebody, link 1 open whatever link there is, join 1 say yes to it and end 1
/// put an end to it. ask 1 is the question before that, and send 1 the phone's own page for sending the link: both only when the page comes up.
/// slow is how many seconds iCloud takes for everything, and trouble what goes wrong there: offline, busy, noAccount, otherAccount or full.
struct Stage: Sendable {
    /// 1 for the first pose, so that 0 can mean "none yet".
    let number: Int
    private let words: [String: String]

    subscript(_ key: String) -> Double? { words[key].flatMap(Double.init) }
    func word(_ key: String) -> String? { words[key] }

    static var current: Stage? {
        guard !poses.isEmpty else { return nil }
        return poses[min(index.withLock { $0 }, poses.count - 1)]
    }

    /// Tells the script that the pose is on the screen.
    static func sayReady() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("farshore.stage.ready" as CFString), nil, nil, true)
    }

    private static let index = OSAllocatedUnfairLock(initialState: 0)

    private static let poses: [Stage] = {
        guard let script = UserDefaults.standard.string(forKey: "stage") else { return [] }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Stage.index.withLock { $0 += 1 }
        }, "farshore.stage.next" as CFString, nil, .deliverImmediately)
        return script.split(separator: ";").enumerated().map { number, line in
            let words = line.split(separator: " ")
            var said: [String: String] = [:]
            for i in stride(from: 0, to: words.count - 1, by: 2) { said[String(words[i])] = String(words[i + 1]) }
            return Stage(number: number + 1, words: said)
        }
    }()
}
#endif
