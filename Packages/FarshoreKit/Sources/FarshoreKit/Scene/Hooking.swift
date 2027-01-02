import Foundation
import SceneKit
import simd

/// Their rod, as far as it is the island's business: where the float comes down, what is at the other end of the cord by then, and what there is to be seen and heard of it.
///
/// What their body does for it is in `PlayerNode`, what goes on in the water in `Angling`, and where the cord is in `Cord`. Here it comes together.
final class Hooking {
    /// What has come of it since the last picture.
    enum News: Equatable, Sendable {
        /// The float has come down. One tries it, has taken it, and has let go of it again.
        case isIn, nibbles, goesUnder, isLate
        /// The one that they pull at is off to one side. It has got away: the cord would not have held it, or the hook was loose. They have it out of the water. It is in their sack.
        case dashes, isOff(didTear: Bool), isOut, isTheirs
    }
    /// How far they have got with it, for whoever has a thumb to do something about it.
    enum State: Equatable, Sendable {
        /// The rod is where it always is, or on its way there.
        case none
        /// There is nothing to be done just now.
        case isBusy
        /// The float is in the water, and whether something has it.
        case waits(isUnder: Bool)
        /// There is one on the hook.
        case fights(isDashing: Bool, note: Fight.Note?)
        /// They stand there with the rod, and can swing it out again.
        case isIdle
    }

    let root = SCNNode(), tackle: Tackle?, body: FishBody?
    private(set) var cord = Cord(), angling: Angling?
    private(set) var state = State.none
    /// What there has been to hear of it since the last picture, and where. And where the sea has been hit, and how hard.
    private(set) var noises: [(what: Noise, at: SIMD2<Double>)] = [], splashes: [(at: SIMD2<Double>, hard: Double)] = []
    /// The same of what they were told to do, which is before the picture.
    private var before: (noises: [(what: Noise, at: SIMD2<Double>)], splashes: [(at: SIMD2<Double>, hard: Double)]) = ([], [])
    /// How far the rod was bent in the last picture, and for how many seconds it has not creaked.
    private var creaks = (bent: Float(0), since: 1.0)
    /// Another one for each time that they swing it out. What the fish make of that depends on it.
    private var luck: UInt64
    private var spot = SIMD2<Double>.zero

    /// How much of the view is past them out to the float, how much of it is on one that they pull at, and how much on what they have caught, 0 to 1.
    var views: [(view: FollowCamera.View, part: Double)] {
        [(FollowCamera.float, Double(slides.float.at)), (FollowCamera.fight, Double(slides.fight.at)), (FollowCamera.haul, Double(slides.haul.at))]
    }
    private var slides = (float: Slide(), fight: Slide(), haul: Slide())
    private static let closes = 1.4, opens = 1.1, widens = 0.9, comesRound = 1.2, goesBack = 1.2
    /// How far round to their left that is best looked at, and how far down. They have it in their left hand, and there is the sea behind it.
    private static let round = 1.65, down = 0.12
    /// And how far round to there they turn it.
    private static let aside: Float = 1
    /// Seconds from when it is out of the water until it flaps the most, and from there to the next time. And how long after its beginning what is to be heard of that is loudest.
    static let flaps = 0.32, again = 1.9, slaps = 0.27
    /// Whether the view is on what they have caught, or on its way back from there: the middle of it is not where they would swing it out to.
    var isAside: Bool { slides.haul.at > 0 }
    /// How far under the middle of the picture the float is by then, as there is more to be seen over that than under it, and how far one that they pull at: how hard that is
    /// shows in how far the rod bends, and that goes up out of the picture otherwise.
    private static let under = (float: 0.05, fight: 0.265)
    private var under: Double { simd_mix(Self.under.float, Self.under.fight, Double(slides.fight.at)) }
    /// That much lower than the middle of the picture, all in all.
    var over: Double { under * Double(slides.float.at) }
    /// Where the finger had the view when they were asked to swing it out. What it turns it by from then on it does all the same. And what there still is to be seen of what it had
    /// turned it by before that.
    private var began = (heading: 0.0, pitch: 0.0), rest = (heading: 0.0, pitch: 0.0)
    /// What the view goes to on the sea. It is a bit behind what goes on there.
    private var focus = SIMD2<Double>.zero
    private static let soon = 4.0

    /// One that is out of the water: how it was in there, for how long it has not been, and where in its flapping it is.
    private struct Catch {
        let id: Int, turn: simd_quatf
        var since = 0.0, beat: Double
    }
    private var caught: Catch?
    /// Where they have got hold of the cord, in their own space.
    private var grip: SIMD3<Float>?

    /// - Parameters:
    ///   - stuff: what a float is made of. `nil` where nobody looks.
    init(_ stuff: SCNMaterial?, _ kit: FishKit?, luck: UInt64 = 0) {
        (tackle, body, self.luck) = (stuff.map(Tackle.init), kit.map(FishBody.init), luck)
        for node in [tackle?.root, body?.node].compactMap({ $0 }) { root.addChildNode(node) }
        body?.node.isHidden = true
    }
    /// What has to be lit like anything else outdoors.
    var outdoors: [SCNMaterial] { [tackle?.float.geometry?.firstMaterial, tackle?.paint, body?.paint].compactMap { $0 } }

    /// All of it, small and there, for the pictures that nobody sees.
    func rehearse(at place: SIMD3<Float>) {
        tackle?.rehearse(at: place)
        body?.node.isHidden = false
        body?.rehearse(at: place)
    }

    /// Which way the view goes that the finger has turned there.
    func look(_ heading: Double, _ pitch: Double, past player: PlayerNode, sea: Double) -> (heading: Double, pitch: Double) {
        let (out, haul) = (Double(slides.float.at), Double(slides.haul.at))
        guard out > 0 || haul > 0 else { return (heading, pitch) }
        func short(_ angle: Double) -> Double { atan2(sin(angle), cos(angle)) }
        let way = FollowCamera.way(to: SIMD3(focus.x, sea, focus.y), past: player, in: FollowCamera.float)
        let round = short(way.heading - began.heading) + rest.heading, down = min(way.pitch, FollowCamera.lowestAim) - under - began.pitch + rest.pitch
        let (heading, pitch) = (heading + round * out, pitch + down * out)
        return (heading + short(player.facing - Self.round - heading) * haul, pitch + (Self.down - pitch) * haul)
    }

    /// They are to swing it out to there.
    /// - Parameter looking: where the finger has the view.
    func begin(toward spot: SIMD2<Double>, _ player: PlayerNode, looking: (heading: Double, pitch: Double)) {
        // The view goes on from where it is.
        rest = slides.float.at == 0 ? (0, 0) : (rest.heading + looking.heading - began.heading, rest.pitch + looking.pitch - began.pitch)
        if slides.float.at == 0 { focus = spot }
        (self.spot, luck, began) = (spot, luck &+ 1, looking)
        player.fish(toward: spot)
    }

    /// They pull it up, and see whether there is one on it.
    func strike(_ player: PlayerNode, _ fauna: Fauna) {
        guard angling != nil else { return }
        let isOn = fauna.angle { shoals, shore in angling!.strike(&shoals, on: shore) }
        player.person?.strike(isOn)
        before.noises.append((.swish, SIMD2(player.worldX, player.worldZ)))
        if !isOn {
            before.noises.append((.nibble, angling!.float))
            before.splashes.append((angling!.float, 0.12))
            angling = nil
        }
    }

    /// One picture of it, once they and the fish are where they are in that.
    /// - Parameters:
    ///   - isPulling: whether they are to pull at the one on the hook.
    ///   - isStill: whether the view is not to come round of itself.
    ///   - sea: how high it stands there, and how deep it is.
    func step(_ seconds: Double, _ player: PlayerNode, _ fauna: Fauna, isPulling: Bool, isStill: Bool, eye: SIMD3<Float>, sea: (SIMD2<Double>) -> (high: Double, deep: Double)) -> [News] {
        (noises, splashes, before) = (before.noises, before.splashes, ([], []))
        let here = SIMD2(player.worldX, player.worldZ), isAtIt = player.isToFish, isProud = isAtIt && !isStill && player.person?.hands?.fisher.map { $0.stage == .lands && $0.stows == 0 } == true
        slides.float.go(to: isAtIt ? 1 : 0, in: isAtIt ? Self.closes : Self.opens, on: seconds)
        slides.haul.go(to: isProud ? 1 : 0, in: isProud ? Self.comesRound : Self.goesBack, on: seconds)
        let isFighting = if case .fights? = angling?.stage { true } else { false }, goal = isFighting ? angling!.float : spot
        slides.fight.go(to: isFighting && !isStill ? 1 : 0, in: Self.widens, on: seconds)
        focus += (goal - focus) * (1 - exp(-seconds * Self.soon))
        rest = (rest.heading * exp(-seconds * Self.soon), rest.pitch * exp(-seconds * Self.soon))
        guard let person = player.person, let hands = person.hands, let was = hands.fisher, let rod = hands.angled else { return stop(player, fauna) }
        var news: [News] = []
        func high(_ place: SIMD2<Double>, under: Double = 0) -> SIMD3<Float> { SIMD3(Float(place.x), Float(sea(place).high - under), Float(place.y)) }
        if player.heard.hasThrown { cord.fly(to: high(spot)) }
        if !was.isOut, was.stage != .fights { leave(fauna) }
        let events = angling == nil ? [] : fauna.angle { shoals, shore in angling!.step(seconds, isPulling: isPulling, &shoals, on: shore) }
        for event in events { news += see(to: event, person, fauna, sea) }
        let fisher = hands.fisher ?? was

        // Where the cord is, and what has hold of it. The hand has it from the picture on in which it is there.
        let palm = hands.palms[1], isUnder = if case .under? = angling?.stage { true } else { false }
        let mouth = angling?.fish.map { id in simd_make_float3(fauna.angle { shoals, _ in FishBody.lie(of: shoals.all[id], sea: sea(shoals.all[id].place).high) } * SIMD4(FishBody.mouth, 1)) }
        let end: Cord.End = switch fisher.stage {
        case .puts: .rod
        case .swings where !fisher.isOut && fisher.drawn < 0.6: .rod
        case .swings, .waits, .fights:
            if let angling { if case .fights = angling.stage, let mouth { .fish(mouth) } else { .water(high(angling.float, under: angling.dip), hook: isUnder ? mouth : nil) } }
            else if cord.isFlying { .water(high(spot)) } else { .air }
        case .lands where fisher.stows > 0: .air
        case .lands: fisher.takes == 1 ? .hand(palm) : .over(person.node.simdConvertPosition(Fishing.hangs, to: nil))
        case .lifts, .holds: .air
        }
        let bent = hard(fisher, isPulling)
        if cord.step(Float(seconds), rod: rod, end, hard: bent) {
            angling = Angling(at: spot, from: here, seed: luck)
            hit(spot, 0.25, .plop)
            news.append(.isIn)
        }
        creak(bent, seconds, at: here)
        person.harness?.bent = cord.isBound ? nil : simd_make_float3(rod.inverse * SIMD4(cord.bend, 0))
        tackle?.show(cord, sea: Float(sea(SIMD2(Double(cord.float.x), Double(cord.float.z))).high), eye: eye)

        // It is theirs once it is out of the water, also if they pass out with it in their hand. Nothing is heard of it then.
        if caught != nil, fisher.stage != .lands {
            caught = nil
            news.append(.isTheirs)
            if player.heard.isAtIt { noises.append((.cord, here)) }
        }
        let middle = show(seconds, person, palm, fisher, eye, sea)
        // For the next picture: where they look, and where their other hand gets hold of the cord.
        if fisher.takes == 0 || caught == nil { grip = nil }
        if fisher.takes < 1 || grip == nil { grip = caught == nil ? nil : person.node.simdConvertPosition(cord.hook + up(cord) * Fishing.held, from: nil) }
        var line = Fishing.Line(cord: grip)
        if case .fights(let fight)? = angling?.stage {
            (line.isPulling, line.isDashing) = (isPulling, fight.isDashing)
            line.side = Float(fight.isDashing ? fight.side : min(max(fight.aside / 0.35, -1), 1))
        }
        let isOverThere = fisher.isOut || cord.isFlying || angling != nil
        player.angles = (SIMD3<Double>(middle ?? (isOverThere ? cord.float : high(spot))), line)
        state = switch fisher.stage {
        case .puts: .none
        case .holds: .isIdle
        case .swings, .waits, .fights:
            if let angling { if case .fights(let fight) = angling.stage { .fights(isDashing: fight.isDashing, note: fight.note) } else { .waits(isUnder: isUnder) } } else { .isBusy }
        case .lands, .lifts: .isBusy
        }
        return news
    }

    private func up(_ cord: Cord) -> SIMD3<Float> {
        let way = cord.float - cord.hook
        return simd_length(way) > 1e-3 ? simd_normalize(way) : SIMD3(0, 1, 0)
    }

    /// How far the rod is bent by what it has to do with, in metres.
    private func hard(_ fisher: Fisher, _ isPulling: Bool) -> Float {
        switch angling?.stage {
        case .fights(let fight)?: return fight.isDashing ? (isPulling ? 0.60 : 0.34) : isPulling ? 0.42 : 0.10
        case .under?: return 0.15
        case .waits?, .comes?, .nibbles?: return 0.015 + 1.6 * Float(angling!.dip)
        case .isOut?, nil: return caught != nil && fisher.takes < 1 ? 0.22 : 0
        }
    }

    /// It creaks when it has to bend a good deal further than before, and over and over for as long as that is more than it is made for.
    private func creak(_ bent: Float, _ seconds: Double, at here: SIMD2<Double>) {
        creaks.since += seconds
        if creaks.since > 0.45, bent > creaks.bent + 0.15 || bent > 0.5 {
            noises.append((.creak, here))
            creaks.since = 0
        }
        creaks.bent = bent
    }

    /// Something breaks the water there, and is heard to.
    private func hit(_ place: SIMD2<Double>, _ hard: Double, _ noise: Noise) {
        splashes.append((place, hard))
        noises.append((noise, place))
    }

    private func see(to event: Angling.Event, _ person: Person, _ fauna: Fauna, _ sea: (SIMD2<Double>) -> (high: Double, deep: Double)) -> [News] {
        guard let angling else { return [] }
        let fish = angling.fish.map { id in fauna.angle { shoals, _ in shoals.all[id] } }
        switch event {
        case .nibbles:
            hit(angling.float, 0.07, .nibble)
            return [.nibbles]
        case .goesUnder:
            hit(angling.float, 0.30, .gulp)
            return [.goesUnder]
        case .isLate:
            hit(angling.float, 0.08, .nibble)
            return [.isLate]
        case .dashes:
            fish.map { hit($0.place, 0.5, .thrash) }
            return [.dashes]
        case .tears, .slips:
            // It is off already, and was there until just now.
            hit(angling.float, 0.35, .leap(isDown: true))
            person.lose()
            self.angling = nil
            return [.isOff(didTear: event == .tears)]
        case .lands:
            guard let fish else { return [] }
            // It is not in the sea any more, and goes on from where it was in there.
            hit(fish.place, 0.45, .leap(isDown: true))
            caught = Catch(id: fish.id, turn: simd_quatf(FishBody.lie(of: fish, sea: sea(fish.place).high)), beat: fish.beat)
            fauna.angle { shoals, _ in shoals.take(fish.id) }
            person.land()
            self.angling = nil
            return [.isOut]
        }
    }

    /// The one that they have out of the water. It hangs from the hook by its mouth, and flaps.
    /// - Returns: where the middle of it is. `nil` if there is none.
    private func show(_ seconds: Double, _ person: Person, _ palm: SIMD3<Float>, _ fisher: Fisher, _ eye: SIMD3<Float>, _ sea: (SIMD2<Double>) -> (high: Double, deep: Double)) -> SIMD3<Float>? {
        body?.node.isHidden = caught == nil
        guard var one = caught else { return nil }
        defer { caught = one }
        // One fit after the other, and each of them is heard from its beginning on.
        func fit(_ since: Double) -> Double { ((since - Self.flaps + Self.slaps) / Self.again).rounded(.down) }
        let isNext = fit(one.since + seconds) > fit(one.since)
        one.since += seconds
        let burst = pow(max(cos((one.since - Self.flaps) * 2 * .pi / Self.again), 0), 3) * exp(-one.since / 3.5), turn = Float(0.5 * sin(one.since * 1.9) * exp(-one.since / 2)) - Self.aside
        one.beat += 2 * .pi * (4 + 4 * burst) * seconds
        // Its head is up the cord, and its flat side to them and to whoever looks on from their left.
        let isHeld = fisher.takes == 1, mouth = fisher.stows > 0 ? palm - SIMD3(0, Fishing.held * (1 - fisher.stows), 0) : cord.hook
        let head = isHeld ? simd_normalize(fisher.stows > 0 ? SIMD3(0, 1, 0) : palm - cord.hook + SIMD3(0, 0.02, 0)) : up(cord)
        let right = person.node.simdWorldOrientation.act(SIMD3(-cos(turn), 0, sin(turn))), back = simd_normalize(right - head * simd_dot(right, head))
        let hung = simd_quatf(simd_float3x3(simd_cross(back, head), back, head)), part = simd_smoothstep(0, 0.45, Float(one.since))
        let size: Float = 1 - 0.65 * simd_smoothstep(0.3, 1, fisher.stows), way = simd_slerp(one.turn, hung, part)
        var lie = simd_float4x4(way) * simd_float4x4(diagonal: SIMD4(size, size, size, 1))
        lie.columns.3 = SIMD4(mouth - way.act(FishBody.mouth) * size, 1)
        let middle = simd_make_float3(lie.columns.3), here = SIMD2(Double(middle.x), Double(middle.z))
        if isNext, fisher.stows == 0 { noises.append((.flap, here)) }
        body?.show(lie, sweep: 0.010 + 0.055 * burst, beat: one.beat, bend: 1.2 * burst * sin(one.beat * 0.5), eye: eye, sea: sea(here))
        return middle
    }

    /// Nothing is on the hook any more, and nothing is on its way there.
    func leave(_ fauna: Fauna) {
        guard let angling else { return }
        hit(angling.float, 0.12, .nibble)
        fauna.angle { shoals, shore in self.angling!.leave(&shoals, on: shore) }
        self.angling = nil
    }
    /// The rod is on their back, and what they had out of the water by then is theirs.
    private func stop(_ player: PlayerNode, _ fauna: Fauna) -> [News] {
        leave(fauna)
        let news: [News] = caught == nil ? [] : [.isTheirs]
        (caught, grip, player.angles, state) = (nil, nil, nil, .none)
        if !cord.isBound { cord = Cord() }
        player.person?.harness?.bent = nil
        tackle?.root.isHidden = true
        body?.node.isHidden = true
        return news
    }
}
